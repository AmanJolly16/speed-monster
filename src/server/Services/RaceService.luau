--!strict
--[[
    RaceService.luau
    Authoritative server engine for the Multiplayer Race Minigame:
    - Runs automated 60-second race cycles
    - Round-robin map rotation across DesertRaceMap, GrasslandRaceMap, MagmaRaceMap
    - Synchronized countdowns (Idle countdown for spectators, Invite window, Pre-race countdown, Active race)
    - Automatically binds to custom StartBarrier, CheckeredFlagStart, and FinishLine parts in workspace maps
    - Instant return teleport upon crossing finish line so finished racers cannot roam the course
    - Preserves exact author transparency (invisible StartBarriers remain 100% invisible)
    - Full deterministic reset of barrier collision and visibility between every race cycle
    - 30-second active race (or until first 3 racers cross the finish line)
    - Tiered gem payouts for winners (1st: 500, 2nd: 250, 3rd: 125, Participation: 50)
    - 5-second celebration winners podium broadcast
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local RaceConfig = require(ReplicatedStorage.Shared.Config.RaceConfig)
local RaceRemotes = require(ReplicatedStorage.Shared.Utility.Network.RaceRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

export type PodiumResult = {
	PlayerName: string,
	DisplayName: string,
	UserId: number,
	Placing: number,
	Gems: number,
}

type RaceState = "Idle" | "Invite" | "Countdown" | "ActiveRace" | "Podium" | "Ended" | "Cancelled"

local CHECKERED_TEXTURE_ID = "rbxassetid://9068037389" -- Black & white checkered pattern

local function applyCheckeredTexture(part: BasePart, studsPerTile: number?)
	local tile = studsPerTile or 2
	local faces = {
		Enum.NormalId.Front,
		Enum.NormalId.Back,
		Enum.NormalId.Top,
		Enum.NormalId.Bottom,
		Enum.NormalId.Left,
		Enum.NormalId.Right,
	}
	for _, face in faces do
		local tex = Instance.new("Texture")
		tex.Name = "CheckeredPattern"
		tex.Texture = CHECKERED_TEXTURE_ID
		tex.Face = face
		tex.StudsPerTileU = tile
		tex.StudsPerTileV = tile
		tex.Parent = part
	end
end

local RaceService = {}
RaceService.__index = RaceService

function RaceService.new(playerDataService: any, monetizationService: any?)
	local self = setmetatable({}, RaceService)
	self._playerDataService = playerDataService
	self._monetizationService = monetizationService
	self._state = "Idle" :: RaceState
	self._currentMapIndex = 1
	self._currentMapName = ""
	self._stateStartTime = os.clock()
	self._stateDuration = RaceConfig.RACE_INTERVAL_SECONDS

	self._participants = {} :: { [Player]: boolean }
	self._savedPositions = {} :: { [Player]: CFrame }
	self._finishers = {} :: { Player }
	self._finisherData = {} :: { [Player]: PodiumResult }
	self._connections = {} :: { RBXScriptConnection }
	self._activeRaceConns = {} :: { RBXScriptConnection }
	self._activeBarrierParts = {} :: { BasePart }

	self.RaceCompleted = Signal.new() :: Signal.Signal<{ PodiumResult }>
	self.PlayerParticipatedInRace = Signal.new() :: Signal.Signal<Player>

	return self
end

function RaceService:Init(): ()
	RaceRemotes.JoinRace.OnServerInvoke = function(player: Player)
		return self:JoinRace(player)
	end

	RaceRemotes.GetRaceState.OnServerInvoke = function(player: Player)
		local elapsed = os.clock() - self._stateStartTime
		local remaining = math.max(0, math.ceil(self._stateDuration - elapsed))
		print(`[RaceService] Player '{player.Name}' requested GetRaceState: State={self._state}, Remaining={remaining}s`)
		return {
			State = self._state,
			Duration = remaining,
			MapName = self._currentMapName,
			IsJoined = self._participants[player] == true,
		}
	end

	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._participants[player] = nil
			self._savedPositions[player] = nil
			self._finisherData[player] = nil
		end)
	)
end

function RaceService:Start(): ()
	-- Initial barrier reset across all maps
	self:_resetAllMapBarriers()

	-- Automated Matchmaking Scheduler
	task.spawn(function()
		task.wait(2)
		while true do
			-- 1. Idle Cooldown Phase between races (60s countdown on spectators' screens)
			local nextMap = RaceConfig.MAPS[self._currentMapIndex]
			print(`[RaceService] Starting 60s Idle Cooldown for next map: {nextMap.Name}`)
			self:_broadcastState("Idle", RaceConfig.RACE_INTERVAL_SECONDS, nextMap.Name, nextMap.Id)

			local idleStart = os.clock()
			while (os.clock() - idleStart) < RaceConfig.RACE_INTERVAL_SECONDS do
				task.wait(0.1)
			end

			-- 2. Run the Race Cycle
			self:_runRaceCycle()
		end
	end)

	print("[RaceService] Initialized automated multiplayer race scheduler with CheckeredFlagStart & StartBarrier support.")
end

function RaceService:JoinRace(player: Player): { success: boolean, message: string }
	if self._state ~= "Invite" then
		return { success = false, message = "No race is currently accepting participants." }
	end

	if self._participants[player] then
		return { success = false, message = "You have already joined this race!" }
	end

	local character = player.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not rootPart then
		return { success = false, message = "Character not available." }
	end

	-- Save exact pre-race position so player can be teleported back at the end
	self._savedPositions[player] = rootPart.CFrame
	self._participants[player] = true
	print(`[RaceService] Player '{player.Name}' successfully joined race!`)

	return { success = true, message = "You joined the race! Get ready for teleport." }
end

function RaceService:_broadcastState(state: RaceState, duration: number, mapName: string, mapId: string?): ()
	self._state = state
	self._currentMapName = mapName
	self._stateStartTime = os.clock()
	self._stateDuration = duration

	print(`[RaceService] State broadcast -> State: {state}, Duration: {duration}s, Map: {mapName}`)

	RaceRemotes.RaceStateChanged:FireAllClients({
		State = state,
		Duration = duration,
		MapName = mapName,
		MapId = mapId,
	})
end

function RaceService:_runRaceCycle(): ()
	-- 1. Select Round-Robin Map
	local mapInfo = RaceConfig.MAPS[self._currentMapIndex]
	self._currentMapIndex = (self._currentMapIndex % #RaceConfig.MAPS) + 1

	local mapModel = self:_findRaceMap(mapInfo.Id)
	if not mapModel then
		warn(`[RaceService] Race map model '{mapInfo.Id}' not found in Workspace! Skipping cycle.`)
		return
	end

	local startCFrame, finishTriggers, barrierParts = self:_setupTrackBarriers(mapModel)
	self._activeBarrierParts = barrierParts

	-- Ensure barriers are active & ready
	self:_setBarrierActive(true)

	-- 2. Phase 1: Invite Window (10 seconds)
	table.clear(self._participants)
	table.clear(self._savedPositions)
	table.clear(self._finishers)
	table.clear(self._finisherData)

	self:_broadcastState("Invite", RaceConfig.INVITE_DURATION_SECONDS, mapInfo.Name, mapInfo.Id)

	local inviteStart = os.clock()
	while (os.clock() - inviteStart) < RaceConfig.INVITE_DURATION_SECONDS do
		task.wait(0.2)
	end

	-- Collect confirmed active participants
	local activeRacers: { Player } = {}
	for player, isJoined in pairs(self._participants) do
		if isJoined and player.Parent == Players and player.Character and player.Character:FindFirstChild("HumanoidRootPart") then
			table.insert(activeRacers, player)
			if not self._savedPositions[player] then
				local root = player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
				if root then
					self._savedPositions[player] = root.CFrame
				end
			end
		end
	end

	print(`[RaceService] Invite phase ended. Active racers count: {#activeRacers}`)

	local minRequired = if RaceConfig.ALLOW_SOLO_RACE then 1 else (RaceConfig.MIN_PARTICIPANTS or 2)

	if #activeRacers < minRequired then
		print(`[RaceService] Insufficient participants ({#activeRacers}/{minRequired}). Race cancelled.`)
		self:_resetAllMapBarriers()

		-- If at least 1 player joined, broadcast Cancelled state so they see "No one else joined" for 3 seconds
		if #activeRacers > 0 then
			self:_broadcastState("Cancelled", 3, mapInfo.Name, mapInfo.Id)
			task.wait(3)
		end

		return
	end

	-- 3. Phase 2: Starting Grid Teleport (5 seconds countdown)
	self:_setBarrierActive(true)

	for i, player in ipairs(activeRacers) do
		local character = player.Character
		if character then
			local offsetIndex = ((i - 1) % #RaceConfig.START_GRID_OFFSETS) + 1
			local gridOffset = RaceConfig.START_GRID_OFFSETS[offsetIndex]
			local spawnCFrame = startCFrame * CFrame.new(gridOffset.X, 2.5, 6 + gridOffset.Z)

			character:PivotTo(spawnCFrame)
			self:_restorePlayerSpeed(player)
		end
	end

	self:_broadcastState("Countdown", RaceConfig.COUNTDOWN_DURATION_SECONDS, mapInfo.Name, mapInfo.Id)

	local countdownStart = os.clock()
	while (os.clock() - countdownStart) < RaceConfig.COUNTDOWN_DURATION_SECONDS do
		task.wait(0.1)
	end

	-- 4. Phase 3: Active Race (30 seconds or until all racers finish)
	-- Drop physical barrier and make CheckeredFlagStart invisible on GO!
	self:_setBarrierActive(false)
	for _, player in ipairs(activeRacers) do
		self:_restorePlayerSpeed(player)
		self.PlayerParticipatedInRace:Fire(player)
	end

	self:_broadcastState("ActiveRace", RaceConfig.RACE_MAX_DURATION_SECONDS, mapInfo.Name, mapInfo.Id)

	-- Wire touch finish triggers (with instant return teleport upon finishing)
	self:_wireFinishLine(finishTriggers, activeRacers, mapInfo.Name)

	local maxFinishers = math.min(RaceConfig.MAX_FINISHERS, #activeRacers)
	local raceStart = os.clock()

	while (os.clock() - raceStart) < RaceConfig.RACE_MAX_DURATION_SECONDS do
		if #self._finishers >= maxFinishers then
			break
		end

		-- Spatial proximity sweep (fallback for supersonic racers >150 walkspeed)
		for _, player in ipairs(activeRacers) do
			if not table.find(self._finishers, player) then
				local char = player.Character
				local root = char and (char:FindFirstChild("HumanoidRootPart") or char.PrimaryPart) :: BasePart?
				if root and finishTriggers then
					for _, trigger in ipairs(finishTriggers) do
						if (root.Position - trigger.Position).Magnitude <= 24 then
							self:_onRacerFinished(player, mapInfo.Name)
							break
						end
					end
				end
			end
		end

		task.wait(0.1)
	end

	-- Clean up active finish line connections
	for _, conn in self._activeRaceConns do
		conn:Disconnect()
	end
	table.clear(self._activeRaceConns)

	-- 5. Phase 4: INSTANTLY Return Any Remaining Non-Finishers Back to Main Map (ZERO delay!)
	self:_returnRacers(activeRacers, mapInfo.Name)
	self:_resetAllMapBarriers()

	-- 6. Phase 5: Winners Podium & Rewards (5-second celebration broadcast)
	self:_handlePodiumAndRewards(mapInfo.Name, activeRacers)
end

function RaceService:_findRaceMap(mapId: string): Instance?
	local direct = Workspace:FindFirstChild(mapId)
	if direct then
		return direct
	end

	for _, child in Workspace:GetChildren() do
		if string.lower(child.Name) == string.lower(mapId) then
			return child
		end
	end

	return nil
end

function RaceService:_setupTrackBarriers(mapModel: Instance): (CFrame, { BasePart }, { BasePart })
	local startPole1: BasePart?
	local startPole2: BasePart?
	local endPole1: BasePart?
	local endPole2: BasePart?

	local userStartBarriers: { BasePart } = {}
	local userFinishLines: { BasePart } = {}

	-- Search for poles and user custom barrier, checkered flag, and finish parts
	for _, desc in mapModel:GetDescendants() do
		if desc:IsA("BasePart") then
			local name = string.lower(desc.Name)
			if name == "startpole1" then
				startPole1 = desc
			elseif name == "startpole2" then
				startPole2 = desc
			elseif name == "endpole1" or name == "finishpole1" then
				endPole1 = desc
			elseif name == "endpole2" or name == "finishpole2" then
				endPole2 = desc
			elseif string.find(name, "startbarrier") or string.find(name, "checkeredflagstart") or string.find(name, "startflag") then
				if not desc:GetAttribute("DefaultTransparency") then
					desc:SetAttribute("DefaultTransparency", desc.Transparency)
				end
				table.insert(userStartBarriers, desc)
			elseif string.find(name, "finishline") or string.find(name, "finishpart") then
				table.insert(userFinishLines, desc)
			end
		end
	end

	-- Fallback bounding box calculations if explicit poles are absent
	local cf: CFrame
	local size: Vector3

	if mapModel:IsA("Model") then
		local mcf, msize = (mapModel :: Model):GetBoundingBox()
		cf = mcf
		size = msize
	else
		cf = CFrame.new(0, 5, 0)
		size = Vector3.new(50, 10, 200)
	end

	local barrierFolder = mapModel:FindFirstChild("ProceduralTrackBarriers") :: Folder?
	if not barrierFolder then
		barrierFolder = Instance.new("Folder")
		barrierFolder.Name = "ProceduralTrackBarriers"
		barrierFolder.Parent = mapModel
	end

	-- Calculate track direction and Start / Finish CFrames
	local startCenter: Vector3
	local endCenter: Vector3
	local startWidth: number
	local endWidth: number
	local startHeight: number
	local endHeight: number

	if startPole1 and startPole2 then
		local pA = startPole1.Position
		local pB = startPole2.Position
		startCenter = (pA + pB) * 0.5
		startWidth = (pB - pA).Magnitude
		startHeight = math.max(startPole1.Size.Y, startPole2.Size.Y, 14)
	else
		startCenter = (cf * CFrame.new(0, 0, (size.Z * 0.45))).Position
		startWidth = math.clamp(size.X, 35, 120)
		startHeight = 14
	end

	if endPole1 and endPole2 then
		local pA = endPole1.Position
		local pB = endPole2.Position
		endCenter = (pA + pB) * 0.5
		endWidth = (pB - pA).Magnitude
		endHeight = math.max(endPole1.Size.Y, endPole2.Size.Y, 14)
	else
		endCenter = (cf * CFrame.new(0, 0, -(size.Z * 0.45))).Position
		endWidth = math.clamp(size.X, 35, 120)
		endHeight = 14
	end

	local trackDelta = endCenter - startCenter
	local forwardDir: Vector3
	if trackDelta.Magnitude > 1 then
		forwardDir = Vector3.new(trackDelta.X, 0, trackDelta.Z).Unit
	else
		forwardDir = Vector3.new(0, 0, -1)
	end

	local startCFrame = CFrame.lookAt(startCenter, startCenter + forwardDir)
	local finishCFrame = CFrame.lookAt(endCenter, endCenter + forwardDir)

	local barrierParts: { BasePart } = {}
	local finishTriggers: { BasePart } = {}

	-- 1. Setup Start Barrier & Checkered Flag Parts
	if #userStartBarriers > 0 then
		for _, part in userStartBarriers do
			part.Anchored = true
			table.insert(barrierParts, part)
		end
		print(`[RaceService] Bound {#userStartBarriers} custom StartBarrier/CheckeredFlagStart part(s) in {mapModel.Name}`)
	else
		local barrierWall = barrierFolder:FindFirstChild("StartBarrierWall") :: BasePart?
		if not barrierWall then
			local wall = Instance.new("Part")
			wall.Name = "StartBarrierWall"
			wall.Size = Vector3.new(startWidth, startHeight + 12, 6)
			wall.CFrame = startCFrame * CFrame.new(0, (startHeight + 12) * 0.5 - 2, 0)
			wall.Material = Enum.Material.ForceField
			wall.Color = Color3.fromRGB(0, 210, 255)
			wall.Transparency = 0.45
			wall.CanCollide = true
			wall.Anchored = true
			wall.Parent = barrierFolder
			barrierWall = wall
		else
			barrierWall.Size = Vector3.new(startWidth, startHeight + 12, 6)
			barrierWall.CFrame = startCFrame * CFrame.new(0, (startHeight + 12) * 0.5 - 2, 0)
		end
		table.insert(barrierParts, barrierWall)
	end

	-- 2. Setup Finish Line
	if #userFinishLines > 0 then
		for _, part in userFinishLines do
			part.Anchored = true
			part.CanCollide = false
			table.insert(finishTriggers, part)
		end
		print(`[RaceService] Bound {#userFinishLines} custom FinishLine part(s) in {mapModel.Name}`)
	else
		local finishTrigger = barrierFolder:FindFirstChild("FinishTrigger") :: BasePart?
		if not finishTrigger then
			local trigger = Instance.new("Part")
			trigger.Name = "FinishTrigger"
			trigger.Size = Vector3.new(endWidth, endHeight + 6, 8)
			trigger.CFrame = finishCFrame * CFrame.new(0, endHeight * 0.5, 0)
			trigger.Transparency = 1
			trigger.CanCollide = false
			trigger.Anchored = true
			trigger.Parent = barrierFolder
			finishTrigger = trigger
		else
			finishTrigger.Size = Vector3.new(endWidth, endHeight + 6, 8)
			finishTrigger.CFrame = finishCFrame * CFrame.new(0, endHeight * 0.5, 0)
		end
		table.insert(finishTriggers, finishTrigger)
	end

	return startCFrame, finishTriggers, barrierParts
end

function RaceService:_setBarrierActive(isActive: boolean): ()
	for _, part in self._activeBarrierParts do
		if part and part.Parent then
			local isSolidBarrier = string.find(string.lower(part.Name), "barrier") ~= nil or string.find(string.lower(part.Name), "wall") ~= nil
			part.CanCollide = isActive and isSolidBarrier
			if isActive then
				part.Transparency = part:GetAttribute("DefaultTransparency") or part.Transparency
			else
				part.Transparency = 1.0
			end
		end
	end
end

-- Resets all start barriers, checkered flags, and finish lines across all race maps
function RaceService:_resetAllMapBarriers(): ()
	for _, mapInfo in ipairs(RaceConfig.MAPS) do
		local mapModel = self:_findRaceMap(mapInfo.Id)
		if mapModel then
			for _, desc in mapModel:GetDescendants() do
				if desc:IsA("BasePart") then
					local name = string.lower(desc.Name)
					if string.find(name, "startbarrier") or string.find(name, "checkeredflagstart") or string.find(name, "startflag") then
						if not desc:GetAttribute("DefaultTransparency") then
							desc:SetAttribute("DefaultTransparency", desc.Transparency)
						end
						local isSolidBarrier = string.find(name, "barrier") ~= nil
						desc.CanCollide = isSolidBarrier
						desc.Transparency = desc:GetAttribute("DefaultTransparency") or desc.Transparency
						desc.Anchored = true
					elseif string.find(name, "finishline") or string.find(name, "finishpart") or string.find(name, "finishtrigger") then
						desc.CanCollide = false
						desc.Anchored = true
					end
				end
			end
		end
	end
	print("[RaceService] All race map barriers and checkered flags successfully reset.")
end

function RaceService:_wireFinishLine(finishTriggers: { BasePart }, activeRacers: { Player }, mapName: string): ()
	for _, trigger in finishTriggers do
		table.insert(
			self._activeRaceConns,
			trigger.Touched:Connect(function(hit)
				if self._state ~= "ActiveRace" then
					return
				end

				local character = hit:FindFirstAncestorOfClass("Model")
				if not character then
					return
				end

				local player = Players:GetPlayerFromCharacter(character)
				if not player or not self._participants[player] then
					return
				end

				self:_onRacerFinished(player, mapName)
			end)
		)
	end
end

--[[
    Instantly awards rewards and teleports a finisher back to MAIN MAP with ZERO delay!
]]
function RaceService:_onRacerFinished(player: Player, mapName: string): ()
	if self._state ~= "ActiveRace" then
		return
	end

	if table.find(self._finishers, player) then
		return
	end

	local placing = #self._finishers + 1
	table.insert(self._finishers, player)
	print(`[RaceService] 🏁 Racer '{player.Name}' crossed finish line! Placing: {placing}`)

	-- 1. Calculate and immediately award rewards
	local reward = RaceConfig.PODIUM_REWARDS[placing]
	local baseGems = reward and reward.Gems or RaceConfig.PARTICIPATION_GEMS
	local baseGemMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0
	local isPodium = placing <= 3
	local racePassMult = if (isPodium and self._monetizationService and self._monetizationService:HasDoubleRaces(player)) then 2.0 else 1.0
	local totalGemMult = baseGemMult * racePassMult
	local gemsAwarded = math.floor(baseGems * totalGemMult)
	local racesWonGain = if placing == 1 then (if (self._monetizationService and self._monetizationService:HasDoubleRaces(player)) then 2 else 1) else 0

	self._playerDataService:Mutate(player, function(p)
		p.Gems += gemsAwarded
		if placing == 1 then
			p.RacesWon = (p.RacesWon or 0) + racesWonGain
		end
	end)

	self._finisherData[player] = {
		PlayerName = player.Name,
		DisplayName = player.DisplayName,
		UserId = player.UserId,
		Placing = placing,
		Gems = gemsAwarded,
	}

	-- 2. Teleport racer back to the MAIN MAP immediately (ZERO delay!)
	local character = player.Character
	local rootPart = character and (character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart) :: BasePart?
	local savedPos = self._savedPositions[player]

	if character and rootPart then
		if savedPos then
			character:PivotTo(savedPos + Vector3.new(0, 3.5, 0))
		else
			local spawnLoc = Workspace:FindFirstChildOfClass("SpawnLocation") or Workspace:FindFirstChild("SpawnLocation", true) :: BasePart?
			if spawnLoc and spawnLoc:IsA("BasePart") then
				character:PivotTo(spawnLoc.CFrame + Vector3.new(0, 4.0, 0))
			else
				character:PivotTo(CFrame.new(0, 50, 0))
			end
		end
	end
	self:_restorePlayerSpeed(player)

	-- 3. Notify finisher's client immediately so ZoneController and HUD switch back to Main Map
	RaceRemotes.RaceFinished:FireClient(player, {
		Finished = true,
		Placing = placing,
		Gems = gemsAwarded,
		MapName = mapName,
	})
end

function RaceService:_handlePodiumAndRewards(mapName: string, activeRacers: { Player }): ()
	self:_broadcastState("Podium", RaceConfig.PODIUM_DURATION_SECONDS, mapName)

	local podiumResults: { PodiumResult } = {}

	-- 1. Gather finishers (already awarded on crossing)
	for placing, player in ipairs(self._finishers) do
		local data = self._finisherData[player]
		if data then
			table.insert(podiumResults, data)
		else
			table.insert(podiumResults, {
				PlayerName = player.Name,
				DisplayName = player.DisplayName,
				UserId = player.UserId,
				Placing = placing,
				Gems = 50,
			})
		end
	end

	-- 2. Award Non-Finishing Participants (DNF)
	for _, player in ipairs(activeRacers) do
		if not table.find(self._finishers, player) then
			local gemMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0
			local participantGems = math.floor(RaceConfig.PARTICIPATION_GEMS * gemMult)

			self._playerDataService:Mutate(player, function(p)
				p.Gems += participantGems
			end)

			table.insert(podiumResults, {
				PlayerName = player.Name,
				DisplayName = player.DisplayName,
				UserId = player.UserId,
				Placing = 0, -- DNF / Participant
				Gems = participantGems,
			})
		end
	end

	-- Broadcast results to all clients for 5s podium celebration
	RaceRemotes.RaceFinished:FireAllClients({
		Podium = podiumResults,
		MapName = mapName,
	})
	self.RaceCompleted:Fire(podiumResults)

	local podiumStart = os.clock()
	while (os.clock() - podiumStart) < RaceConfig.PODIUM_DURATION_SECONDS do
		task.wait(0.2)
	end
end

function RaceService:_returnRacers(activeRacers: { Player }, mapName: string?): ()
	for _, player in ipairs(activeRacers) do
		if not table.find(self._finishers, player) then
			local character = player.Character
			local rootPart = character and (character:FindFirstChild("HumanoidRootPart") or character.PrimaryPart) :: BasePart?
			if character and rootPart then
				local savedPos = self._savedPositions[player]
				if savedPos then
					character:PivotTo(savedPos + Vector3.new(0, 3.5, 0))
				else
					local spawnLoc = Workspace:FindFirstChildOfClass("SpawnLocation") or Workspace:FindFirstChild("SpawnLocation", true) :: BasePart?
					if spawnLoc and spawnLoc:IsA("BasePart") then
						character:PivotTo(spawnLoc.CFrame + Vector3.new(0, 4.0, 0))
					else
						character:PivotTo(CFrame.new(0, 50, 0))
					end
				end
			end
			self:_restorePlayerSpeed(player)

			-- Instantly notify non-finisher client to restore Main Map zone and HUD
			local gemMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0
			local participantGems = math.floor(RaceConfig.PARTICIPATION_GEMS * gemMult)
			RaceRemotes.RaceFinished:FireClient(player, {
				Finished = true,
				Placing = 0,
				Gems = participantGems,
				MapName = mapName or self._currentMapName,
			})
		end
	end
end

function RaceService:_restorePlayerSpeed(player: Player): ()
	local character = player.Character
	if not character then
		return
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	local damping = (profile.Settings and profile.Settings.SpeedScalePercent) or 100
	humanoid.WalkSpeed = MathUtil.calculateWalkSpeed(profile.Speed or 0, damping)
	humanoid.JumpHeight = MathUtil.calculateJumpHeight(profile.Speed or 0, damping)
end

function RaceService:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	for _, conn in self._activeRaceConns do
		conn:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._activeRaceConns)
	table.clear(self._participants)
	table.clear(self._savedPositions)
	table.clear(self._finishers)
	table.clear(self._activeBarrierParts)
	self.RaceCompleted:Destroy()
end

return RaceService
