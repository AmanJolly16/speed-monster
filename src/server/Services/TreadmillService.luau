--!strict
--[[
    TreadmillService.luau
    Authoritative server service managing TreadmillIsland AFK Speed Grinding stations:
    - Scans Workspace.TreadMillIsland.FullTreadMillArea.AllTreadmills for all treadmill models
    - Maps conveyor belts ("ConveyorBelt") to TreadmillConfig definitions
    - Authoritative single-player occupancy tracking (blocks multiple players from using the same treadmill)
    - Rebirth requirements and persistent Robux DevProduct unlock validation
    - Multiplier-scaled AFK speed generation loop (Rebirths + Shoes + Trails + Gamepasses)
    - Fires step events to client for real-time floating toast feedback (GetSpeedUi)
]]

local CollectionService = game:GetService("CollectionService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local TreadmillConfig = require(ReplicatedStorage.Shared.Config.TreadmillConfig)
local MultiplierUtil = require(ReplicatedStorage.Shared.Utility.MultiplierUtil)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

type TreadmillDefinition = TreadmillConfig.TreadmillDefinition

type RegisteredTreadmill = {
	Id: string,
	Model: Instance,
	BeltPart: BasePart,
	Config: TreadmillDefinition,
	Occupant: Player?,
}

type ActivePlayerState = {
	TreadmillId: string,
	BeltPart: BasePart,
	Config: TreadmillDefinition,
	LastTickTime: number,
	Accumulator: number,
}

local TreadmillService = {}
TreadmillService.__index = TreadmillService

function TreadmillService.new(playerDataService: any, equipmentService: any, monetizationService: any?)
	local self = setmetatable({}, TreadmillService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
	self._monetizationService = monetizationService

	self._treadmills = {} :: { [string]: RegisteredTreadmill }
	self._activePlayers = {} :: { [Player]: ActivePlayerState }
	self._connections = {} :: { RBXScriptConnection }

	self.PlayerMounted = Signal.new() :: Signal.Signal<Player, string>
	self.PlayerDismounted = Signal.new() :: Signal.Signal<Player, string>

	return self
end

function TreadmillService:Init(): ()
	-- RemoteFunction: Request to mount a treadmill
	WorldRemotes.RequestTreadmillMount.OnServerInvoke = function(player: Player, treadmillId: unknown)
		if typeof(treadmillId) ~= "string" then
			return { success = false, message = "Invalid treadmill ID." }
		end
		return self:MountPlayer(player, treadmillId :: string)
	end

	-- RemoteEvent: Request to dismount
	WorldRemotes.RequestTreadmillDismount.OnServerEvent:Connect(function(player: Player)
		self:DismountPlayer(player)
	end)

	-- Legacy compatibility
	WorldRemotes.TreadmillState.OnServerEvent:Connect(function(player: Player, treadmillId: unknown, isEntering: unknown)
		if isEntering == true and typeof(treadmillId) == "string" then
			self:MountPlayer(player, treadmillId :: string)
		else
			self:DismountPlayer(player)
		end
	end)

	-- Disconnect and character cleanup
	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self:DismountPlayer(player)
		end)
	)
end

function TreadmillService:Start(): ()
	-- Scan and bind all treadmills in Workspace
	self:_discoverTreadmills()

	-- Watch for dynamically replicated treadmill models
	table.insert(
		self._connections,
		Workspace.DescendantAdded:Connect(function(descendant)
			if descendant.Name == "AllTreadmills" or descendant.Name == "FullTreadMillArea" or descendant.Name == "TreadMillIsland" then
				task.defer(function()
					self:_discoverTreadmills()
				end)
			end
		end)
	)

	-- AFK Speed generation tick loop
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function(dt: number)
			self:_processHeartbeatTicks(dt)
		end)
	)

	print("[TreadmillService] Initialized TreadmillIsland AFK speed grinding service.")
end

--[[
    Discovers all treadmill models under Workspace.TreadMillIsland.FullTreadMillArea.AllTreadmills
]]
function TreadmillService:_discoverTreadmills(): ()
	local allTreadmillsFolder: Instance? = nil

	-- 1. Direct path lookup
	local treadmillIsland = Workspace:FindFirstChild("TreadMillIsland", true)
		or Workspace:FindFirstChild("TreadmillIsland", true)
	if treadmillIsland then
		local fullArea = treadmillIsland:FindFirstChild("FullTreadMillArea", true)
			or treadmillIsland:FindFirstChild("FullTreadmillArea", true)
		if fullArea then
			allTreadmillsFolder = fullArea:FindFirstChild("AllTreadmills", true) or fullArea
		else
			allTreadmillsFolder = treadmillIsland:FindFirstChild("AllTreadmills", true)
		end
	end

	-- Fallback search anywhere in Workspace
	if not allTreadmillsFolder then
		allTreadmillsFolder = Workspace:FindFirstChild("AllTreadmills", true)
	end

	if not allTreadmillsFolder then
		return
	end

	local count = 0
	for _, child in allTreadmillsFolder:GetChildren() do
		if child:IsA("Model") or child:IsA("Folder") or child:IsA("BasePart") then
			self:_registerTreadmill(child)
			count += 1
		end
	end

	if count > 0 then
		print(`[TreadmillService] Successfully discovered and bound {count} treadmills under '{allTreadmillsFolder:GetFullName()}'.`)
	end
end

--[[
    Registers a single treadmill model and binds its ConveyorBelt.
]]
function TreadmillService:_registerTreadmill(treadmillModel: Instance): ()
	local treadmillId = treadmillModel:GetAttribute("TreadmillId") or treadmillModel.Name
	local config = TreadmillConfig.getTreadmillConfig(treadmillModel.Name)

	-- Locate ConveyorBelt part
	local beltPart: BasePart? = nil

	-- Priority 1: Exact ConveyorBelt name
	beltPart = treadmillModel:FindFirstChild("ConveyorBelt", true) :: BasePart?

	-- Priority 2: Case-insensitive / alternative belt names
	if not beltPart then
		for _, desc in treadmillModel:GetDescendants() do
			if desc:IsA("BasePart") then
				local name = string.lower(desc.Name)
				if name == "conveyorbelt" or name == "belt" or name == "conveyor" or name == "pad" or name == "step" then
					beltPart = desc
					break
				end
			end
		end
	end

	-- Priority 3: PrimaryPart or Largest horizontal part
	if not beltPart then
		if treadmillModel:IsA("Model") and treadmillModel.PrimaryPart then
			beltPart = treadmillModel.PrimaryPart
		elseif treadmillModel:IsA("BasePart") then
			beltPart = treadmillModel
		else
			local largestPart: BasePart? = nil
			local largestArea = 0
			for _, desc in treadmillModel:GetDescendants() do
				if desc:IsA("BasePart") then
					local area = desc.Size.X * desc.Size.Z
					if area > largestArea then
						largestArea = area
						largestPart = desc
					end
				end
			end
			beltPart = largestPart
		end
	end

	if not beltPart then
		warn(`[TreadmillService] Could not locate ConveyorBelt part for '{treadmillModel:GetFullName()}'.`)
		return
	end

	-- Apply metadata attributes for client/server replication
	treadmillModel:SetAttribute("TreadmillId", treadmillId)
	treadmillModel:SetAttribute("DisplayName", config.DisplayName)
	treadmillModel:SetAttribute("StepsPerSecond", config.StepsPerSecond)
	treadmillModel:SetAttribute("RequiredRebirths", config.RequiredRebirths)
	treadmillModel:SetAttribute("IsRobux", config.IsRobux)
	treadmillModel:SetAttribute("DevProductId", config.DevProductId)
	treadmillModel:SetAttribute("IsOccupied", false)
	treadmillModel:SetAttribute("OccupantName", "")

	beltPart.Name = "ConveyorBelt"
	beltPart:SetAttribute("TreadmillId", treadmillId)
	beltPart.Anchored = true
	beltPart.CanCollide = true
	CollectionService:AddTag(beltPart, "TreadmillBelt")

	self._treadmills[treadmillId] = {
		Id = treadmillId,
		Model = treadmillModel,
		BeltPart = beltPart,
		Config = config,
		Occupant = nil,
	}
end

--[[
    Attempts to mount a player onto a treadmill with rebirth and Robux validation (supports multiple concurrent players).
]]
function TreadmillService:MountPlayer(player: Player, treadmillId: string): { success: boolean, message: string, stepsPerSecond: number?, beltCFrame: CFrame?, isRobux: boolean? }
	local treadmill = self._treadmills[treadmillId]
	if not treadmill then
		-- Re-scan fallback
		self:_discoverTreadmills()
		treadmill = self._treadmills[treadmillId]
	end

	if not treadmill then
		return { success = false, message = "Treadmill not found." }
	end

	-- 1. Character check
	local character = player.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not rootPart or not humanoid or humanoid.Health <= 0 then
		return { success = false, message = "Character not available." }
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile still loading." }
	end

	local config = treadmill.Config

	-- 2. Robux DevProduct check
	if config.IsRobux then
		local isUnlocked = profile.UnlockedTreadmills and profile.UnlockedTreadmills[config.Id] == true
		if not isUnlocked then
			-- Prompt Robux DevProduct purchase if ID is configured
			if config.DevProductId and config.DevProductId > 0 then
				task.spawn(function()
					MarketplaceService:PromptProductPurchase(player, config.DevProductId)
				end)
			end
			return {
				success = false,
				isRobux = true,
				devProductId = config.DevProductId,
				robuxPrice = config.RobuxPrice or 99,
				treadmillId = config.Id,
				displayName = config.DisplayName,
				message = if config.DevProductId > 0
					then `Opening purchase prompt for {config.DisplayName}...`
					else `{config.DisplayName} (Robux) — Please set DevProductId in TreadmillConfig.luau!`,
			}
		end
	end

	-- 3. Rebirths requirement check (for free progression treadmills)
	if profile.Rebirths < config.RequiredRebirths then
		return {
			success = false,
			message = `Requires {config.RequiredRebirths} Rebirths to use {config.DisplayName}! (You have {profile.Rebirths})`,
		}
	end

	-- 4. Clear any previous treadmill occupied by this player
	self:DismountPlayer(player)

	-- 5. Register active player state
	self._activePlayers[player] = {
		TreadmillId = treadmillId,
		BeltPart = treadmill.BeltPart,
		Config = config,
		LastTickTime = os.clock(),
		Accumulator = 0,
	}

	self.PlayerMounted:Fire(player, treadmillId)

	print(`[TreadmillService] Player '{player.Name}' mounted '{config.DisplayName}' ({config.StepsPerSecond} steps/sec).`)

	return {
		success = true,
		message = `Started AFK Grind on {config.DisplayName}!`,
		stepsPerSecond = config.StepsPerSecond,
		beltCFrame = treadmill.BeltPart.CFrame,
	}
end

--[[
    Dismounts a player from their current treadmill.
]]
function TreadmillService:DismountPlayer(player: Player): ()
	local active = self._activePlayers[player]
	if active then
		self._activePlayers[player] = nil
		self.PlayerDismounted:Fire(player, active.TreadmillId)
		print(`[TreadmillService] Player '{player.Name}' dismounted treadmill '{active.TreadmillId}'.`)
	end
end

--[[
    High-frequency heartbeat tick loop awarding multiplier-scaled steps.
]]
function TreadmillService:_processHeartbeatTicks(dt: number): ()
	for player, active in pairs(self._activePlayers) do
		-- Validation: Player left or character died
		local character = player.Character
		local rootPart = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")

		if not character or not rootPart or not humanoid or humanoid.Health <= 0 then
			self:DismountPlayer(player)
			continue
		end

		-- Validation: Player walked far off the conveyor belt
		local distToBelt = (rootPart.Position - active.BeltPart.Position).Magnitude
		local maxAllowedDist = math.max(active.BeltPart.Size.Magnitude * 0.75, 14)
		if distToBelt > maxAllowedDist then
			self:DismountPlayer(player)
			continue
		end

		local config = active.Config
		local stepInterval = 1.0 / math.max(1, config.StepsPerSecond)

		active.Accumulator += dt

		-- Process all accumulated step ticks
		while active.Accumulator >= stepInterval do
			active.Accumulator -= stepInterval
			self:_awardStepTick(player, config)
		end
	end
end

--[[
    Awards a single multiplier-scaled step and notifies client for floating toast.
]]
function TreadmillService:_awardStepTick(player: Player, config: TreadmillDefinition): ()
	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	local equipMults = self._equipmentService and self._equipmentService:GetMultipliers(player)
		or { ShoeMultiplier = 1.0, TrailMultiplier = 0.0 }
	local gamepassMult = self._monetizationService and self._monetizationService:GetSpeedMultiplier(player) or 1.0

	-- Multiplier scaling: Rebirths + Shoes + Trails + Gamepasses
	local speedGain = MultiplierUtil.calculateSpeedGain(config.BaseSpeedPerStep, {
		Rebirths = profile.Rebirths,
		ShoeMultiplier = equipMults.ShoeMultiplier,
		TrailMultiplier = equipMults.TrailMultiplier,
		GamepassMultiplier = gamepassMult,
	})

	local leveledUp = false
	local newLevel = profile.Level

	self._playerDataService:Mutate(player, function(p)
		p.Speed += speedGain

		local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
		local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel)
		if calculatedLevel > p.Level then
			p.Level = calculatedLevel
			newLevel = calculatedLevel
			leveledUp = true
		end
	end)

	-- Fire event to client so StepFeedbackViewBinder displays floating GetSpeedUi
	WorldRemotes.TreadmillStep:FireClient(player, speedGain, config.DisplayName)
end

function TreadmillService:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._treadmills)
	table.clear(self._activePlayers)
	self.PlayerMounted:Destroy()
	self.PlayerDismounted:Destroy()
end

return TreadmillService
