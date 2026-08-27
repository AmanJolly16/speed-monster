--!strict
--[[
    RaceService.luau
    Authoritative server state machine for the Multiplayer Race Minigame:
    automated matchmaking, join countdown, start barrier, checkpoint anti-cheat,
    instant finisher returns, DNF teleports, and tiered gem payouts.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local RaceConfig = require(ReplicatedStorage.Shared.Config.RaceConfig)
local RaceRemotes = require(ReplicatedStorage.Shared.Utility.Network.RaceRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local BARRIER_TAG = "RaceBarrier"
local CHECKPOINT_TAG = "RaceCheckpoint"
local FINISH_TAG = "RaceFinish"

type RaceState = "Idle" | "JoinWindow" | "LobbyCountdown" | "ActiveRace" | "Ended"

local RaceService = {}
RaceService.__index = RaceService

function RaceService.new(playerDataService: any)
	local self = setmetatable({}, RaceService)
	self._playerDataService = playerDataService
	self._state = "Idle" :: RaceState
	self._participants = {} :: { [Player]: boolean }
	self._preJoinPositions = {} :: { [Player]: Vector3 }
	self._checkpoints = {} :: { [Player]: number }
	self._finishers = {} :: { Player }
	self._totalCheckpoints = 0
	self._barrier = nil :: BasePart?
	self._connections = {} :: { RBXScriptConnection }

	self.RaceCompleted = Signal.new() :: Signal.Signal<{ { PlayerName: string, Placing: number, Gems: number } }>

	return self
end

function RaceService:Init(): ()
	RaceRemotes.JoinRace.OnServerInvoke = function(player: Player)
		return self:JoinRace(player)
	end

	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal(BARRIER_TAG):Connect(function(part)
			if part:IsA("BasePart") then
				self._barrier = part
			end
		end)
	)
	for _, part in CollectionService:GetTagged(BARRIER_TAG) do
		if part:IsA("BasePart") then
			self._barrier = part
		end
	end

	self:_setupTrackElements()
end

function RaceService:Start(): ()
	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._participants[player] = nil
			self._preJoinPositions[player] = nil
			self._checkpoints[player] = nil
		end)
	)

	-- Main Race Matchmaking Loop
	task.spawn(function()
		while true do
			task.wait(RaceConfig.RACE_INTERVAL_SECONDS)
			self:_runRaceCycle()
		end
	end)
end

function RaceService:JoinRace(player: Player): { success: boolean, message: string }
	if self._state ~= "JoinWindow" then
		return { success = false, message = "No race is currently accepting participants." }
	end

	if self._participants[player] then
		return { success = false, message = "You have already joined this race!" }
	end

	local character = player.Character
	if not character or not character:FindFirstChild("HumanoidRootPart") then
		return { success = false, message = "Character not available." }
	end

	self._preJoinPositions[player] = character.HumanoidRootPart.Position
	self._participants[player] = true
	self._checkpoints[player] = 0

	return { success = true, message = "You joined the race! Get ready for teleport." }
end

function RaceService:_runRaceCycle(): ()
	-- 1. Join Window Phase (30s)
	self._state = "JoinWindow"
	table.clear(self._participants)
	table.clear(self._preJoinPositions)
	table.clear(self._checkpoints)
	table.clear(self._finishers)

	RaceRemotes.RaceStateChanged:FireAllClients({
		State = "JoinWindow",
		Duration = RaceConfig.JOIN_WINDOW_SECONDS,
	})

	task.wait(RaceConfig.JOIN_WINDOW_SECONDS)

	-- Check participant count
	local activeRacers: { Player } = {}
	for player, isJoined in self._participants do
		if isJoined and player.Parent == Players and player.Character then
			table.insert(activeRacers, player)
		end
	end

	if #activeRacers < RaceConfig.MIN_PARTICIPANTS then
		self._state = "Idle"
		RaceRemotes.RaceStateChanged:FireAllClients({ State = "Idle" })
		return
	end

	-- 2. Lobby Countdown Phase (10s)
	self._state = "LobbyCountdown"
	self:_setBarrier(true)

	-- Teleport racers to starting grid
	for i, player in ipairs(activeRacers) do
		local character = player.Character
		if character and character:FindFirstChild("HumanoidRootPart") then
			local offsetIndex = ((i - 1) % #RaceConfig.START_GRID_OFFSETS) + 1
			local spawnOffset = RaceConfig.START_GRID_OFFSETS[offsetIndex]
			character.HumanoidRootPart.CFrame = CFrame.new(RaceConfig.RACE_LOBBY_SPAWN + spawnOffset)
		end
	end

	RaceRemotes.RaceStateChanged:FireAllClients({
		State = "LobbyCountdown",
		Duration = RaceConfig.LOBBY_COUNTDOWN_SECONDS,
	})

	task.wait(RaceConfig.LOBBY_COUNTDOWN_SECONDS)

	-- 3. Active Race Phase (60s)
	self._state = "ActiveRace"
	self:_setBarrier(false)

	RaceRemotes.RaceStateChanged:FireAllClients({
		State = "ActiveRace",
		Duration = RaceConfig.RACE_DURATION_SECONDS,
	})

	local raceStartTime = os.clock()
	while (os.clock() - raceStartTime) < RaceConfig.RACE_DURATION_SECONDS do
		if #self._finishers >= #activeRacers then
			break
		end
		task.wait(0.5)
	end

	-- 4. Cleanup & Payouts
	self:_endRace(activeRacers)
end

function RaceService:_endRace(activeRacers: { Player }): ()
	self._state = "Ended"

	local podiumResults: { { PlayerName: string, Placing: number, Gems: number } } = {}

	-- Process Finishers
	for placing, player in ipairs(self._finishers) do
		local reward = RaceConfig.PODIUM_REWARDS[placing]
		local gemsAwarded = reward and reward.Gems or RaceConfig.PARTICIPATION_GEMS

		self._playerDataService:Mutate(player, function(p)
			p.Gems += gemsAwarded
		end)

		table.insert(podiumResults, {
			PlayerName = player.Name,
			Placing = placing,
			Gems = gemsAwarded,
		})
	end

	-- Process DNF Racers (teleport back to pre-join location)
	for _, player in ipairs(activeRacers) do
		if not table.find(self._finishers, player) then
			-- Teleport back to where they were when they clicked Join
			local returnPos = self._preJoinPositions[player] or RaceConfig.MAIN_ISLAND_RETURN
			if player.Character and player.Character:FindFirstChild("HumanoidRootPart") then
				player.Character.HumanoidRootPart.CFrame = CFrame.new(returnPos)
			end

			-- Award participation gems
			self._playerDataService:Mutate(player, function(p)
				p.Gems += RaceConfig.PARTICIPATION_GEMS
			end)

			table.insert(podiumResults, {
				PlayerName = player.Name,
				Placing = 0, -- DNF
				Gems = RaceConfig.PARTICIPATION_GEMS,
			})
		end
	end

	RaceRemotes.RaceFinished:FireAllClients({ Podium = podiumResults })
	self.RaceCompleted:Fire(podiumResults)

	task.wait(5.0)
	self._state = "Idle"
	RaceRemotes.RaceStateChanged:FireAllClients({ State = "Idle" })
end

function RaceService:_setupTrackElements(): ()
	-- Count checkpoints
	local count = 0
	for _, part in CollectionService:GetTagged(CHECKPOINT_TAG) do
		if part:IsA("BasePart") then
			count += 1
			self:_setupCheckpoint(part)
		end
	end
	self._totalCheckpoints = count

	CollectionService:GetInstanceAddedSignal(CHECKPOINT_TAG):Connect(function(part)
		if part:IsA("BasePart") then
			self._totalCheckpoints += 1
			self:_setupCheckpoint(part)
		end
	end)

	-- Finish Line setup
	for _, part in CollectionService:GetTagged(FINISH_TAG) do
		if part:IsA("BasePart") then
			self:_setupFinishLine(part)
		end
	end

	CollectionService:GetInstanceAddedSignal(FINISH_TAG):Connect(function(part)
		if part:IsA("BasePart") then
			self:_setupFinishLine(part)
		end
	end)
end

function RaceService:_setupCheckpoint(part: BasePart): ()
	table.insert(
		self._connections,
		part.Touched:Connect(function(hit)
			if self._state ~= "ActiveRace" then
				return
			end
			local character = hit.Parent
			if not character then
				return
			end
			local player = Players:GetPlayerFromCharacter(character)
			if not player or not self._participants[player] then
				return
			end

			local index = part:GetAttribute("Index")
			if typeof(index) == "number" then
				local currentIndex = self._checkpoints[player] or 0
				if index == (currentIndex + 1) then
					self._checkpoints[player] = index
				end
			end
		end)
	)
end

function RaceService:_setupFinishLine(finishPart: BasePart): ()
	table.insert(
		self._connections,
		finishPart.Touched:Connect(function(hit)
			if self._state ~= "ActiveRace" then
				return
			end
			local character = hit.Parent
			if not character then
				return
			end
			local player = Players:GetPlayerFromCharacter(character)
			if not player or not self._participants[player] then
				return
			end

			if table.find(self._finishers, player) then
				return
			end

			-- Checkpoint verification (must hit at least total checkpoints - 1 if track has checkpoints)
			local playerProgress = self._checkpoints[player] or 0
			if self._totalCheckpoints > 0 and playerProgress < (self._totalCheckpoints - 1) then
				return
			end

			table.insert(self._finishers, player)

			-- Instant teleport back to Main Island for finisher
			if character:FindFirstChild("HumanoidRootPart") then
				character.HumanoidRootPart.CFrame = CFrame.new(RaceConfig.MAIN_ISLAND_RETURN)
			end
		end)
	)
end

function RaceService:_setBarrier(isEnabled: boolean): ()
	if self._barrier then
		self._barrier.CanCollide = isEnabled
		self._barrier.Transparency = isEnabled and 0.4 or 1.0
	end
end

function RaceService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._participants)
	table.clear(self._preJoinPositions)
	table.clear(self._checkpoints)
	table.clear(self._finishers)
	self.RaceCompleted:Destroy()
end

return RaceService
