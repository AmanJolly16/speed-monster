--!strict
--[[
    ChestService.luau
    Authoritative server service managing Obby Checkpoints, Treasure Chests with 12h cooldowns,
    and Aerial Hoop pass rewards scaled by total player speed multipliers.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local MultiplierUtil = require(ReplicatedStorage.Shared.Utility.MultiplierUtil)
local WorldConfig = require(ReplicatedStorage.Shared.Config.WorldConfig)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local CHEST_TAG = "ObbyChest"
local CHECKPOINT_TAG = "ObbyCheckpoint"
local HOOP_TAG = "AerialHoop"

local ChestService = {}
ChestService.__index = ChestService

function ChestService.new(playerDataService: any, equipmentService: any?, monetizationService: any?)
	local self = setmetatable({}, ChestService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
	self._monetizationService = monetizationService
	self._checkpoints = {} :: { [Player]: { [string]: number } } -- [Player][ObbyId] = highestCheckpoint
	self._hoopCooldowns = {} :: { [Player]: { [Instance]: number } }
	self._connections = {} :: { RBXScriptConnection }

	self.ChestClaimed = Signal.new() :: Signal.Signal<Player, string, number>
	self.HoopPassed = Signal.new() :: Signal.Signal<Player, Instance>

	return self
end

function ChestService:Init(): ()
	WorldRemotes.ClaimChest.OnServerInvoke = function(player: Player, obbyId: unknown)
		if typeof(obbyId) ~= "string" then
			return { success = false, message = "Invalid Obby ID." }
		end
		return self:ClaimChest(player, obbyId :: string)
	end

	WorldRemotes.HoopPassed.OnServerEvent:Connect(function(player: Player, hoopInstance: unknown)
		if typeof(hoopInstance) == "Instance" then
			self:_handleHoopPassed(player, hoopInstance :: Instance)
		end
	end)

	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal(CHECKPOINT_TAG):Connect(function(instance)
			self:_setupCheckpoint(instance)
		end)
	)
	for _, instance in CollectionService:GetTagged(CHECKPOINT_TAG) do
		self:_setupCheckpoint(instance)
	end
end

function ChestService:Start(): ()
	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._checkpoints[player] = nil
			self._hoopCooldowns[player] = nil
		end)
	)
end

function ChestService:ClaimChest(player: Player, obbyId: string): { success: boolean, message: string, gemReward: number? }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	local now = os.time()
	local lastClaim = profile.CompletedObbyChests[obbyId] or 0
	local timeRemaining = (lastClaim + WorldConfig.CHEST_COOLDOWN_SECONDS) - now

	if timeRemaining > 0 then
		local hoursLeft = math.ceil(timeRemaining / 3600)
		return {
			success = false,
			message = `Chest is on cooldown! Available in {hoursLeft} hour(s).`,
		}
	end

	local gemMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0
	local rewardGems = math.floor(WorldConfig.DEFAULT_CHEST_GEM_REWARD * gemMult)

	self._playerDataService:Mutate(player, function(p)
		p.Gems += rewardGems
		p.CompletedObbyChests[obbyId] = now
	end)

	self.ChestClaimed:Fire(player, obbyId, rewardGems)
	return {
		success = true,
		message = `Chest Opened! You received +{rewardGems} Gems!`,
		gemReward = rewardGems,
	}
end

function ChestService:_handleHoopPassed(player: Player, hoop: Instance): ()
	local character = player.Character
	if not character or not character:FindFirstChild("HumanoidRootPart") then
		return
	end

	local rootPart = character.HumanoidRootPart :: BasePart
	local hoopPos: Vector3
	if hoop:IsA("BasePart") then
		hoopPos = hoop.Position
	elseif hoop:IsA("Model") then
		hoopPos = hoop.PrimaryPart and hoop.PrimaryPart.Position or hoop:GetPivot().Position
	else
		return
	end

	local dist = (rootPart.Position - hoopPos).Magnitude
	-- Generous distance threshold (120 studs) to account for high-velocity ramp launches + network latency
	if dist > 120 then
		print(`[ChestService] Hoop claim rejected: distance too far ({string.format("%.1f", dist)} > 120 studs) for {player.Name}`)
		return
	end

	local playerHoops = self._hoopCooldowns[player]
	if not playerHoops then
		playerHoops = {}
		self._hoopCooldowns[player] = playerHoops
	end

	local hasFasterHoops = self._monetizationService and self._monetizationService:HasFasterHoops(player) or false
	local requiredCooldown = if hasFasterHoops then 2.5 else WorldConfig.HOOP_COOLDOWN_PER_PLAYER

	local now = os.clock()
	local lastPass = playerHoops[hoop] or 0
	if (now - lastPass) < requiredCooldown then
		return
	end
	playerHoops[hoop] = now

	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	local baseReward, _ = WorldConfig.getHoopBaseRewardAndTheme(hoop.Parent or hoop, hoop)
	local equipMults = self._equipmentService and self._equipmentService:GetMultipliers(player) or { ShoeMultiplier = 1.0, TrailMultiplier = 1.0, AuraMultiplier = 1.0 }
	local speedPassMult = self._monetizationService and self._monetizationService:GetSpeedMultiplier(player) or 1.0
	local speedGain = MultiplierUtil.calculateSpeedGain(baseReward, {
		Rebirths = profile.Rebirths,
		ShoeMultiplier = equipMults.ShoeMultiplier,
		TrailMultiplier = equipMults.TrailMultiplier,
		AuraMultiplier = equipMults.AuraMultiplier,
		GamepassMultiplier = speedPassMult,
	})

	local gemMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0
	local gemReward = math.floor(WorldConfig.HOOP_BASE_GEM_REWARD * gemMult)

	self._playerDataService:Mutate(player, function(p)
		p.Speed += speedGain
		p.Gems += gemReward

		local hasUnlimitedLevels = self._monetizationService and self._monetizationService:HasUnlimitedLevels(player) or false
		local hasDoubleLevels = self._monetizationService and self._monetizationService:HasDoubleLevels(player) or false
		local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
		local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimitedLevels, hasDoubleLevels)
		if calculatedLevel > p.Level then
			p.Level = calculatedLevel
		end
	end)

	self.HoopPassed:Fire(player, hoop)
end

function ChestService:_setupCheckpoint(part: Instance): ()
	if not part:IsA("BasePart") then
		return
	end

	table.insert(
		self._connections,
		part.Touched:Connect(function(hit)
			local character = hit.Parent
			if not character then
				return
			end
			local player = Players:GetPlayerFromCharacter(character)
			if not player then
				return
			end

			local obbyId = part:GetAttribute("ObbyId") or "Obby_Default"
			local checkpointNum = part:GetAttribute("CheckpointIndex") or 1

			if not self._checkpoints[player] then
				self._checkpoints[player] = {}
			end

			local current = self._checkpoints[player][obbyId] or 0
			if checkpointNum > current then
				self._checkpoints[player][obbyId] = checkpointNum
			end
		end)
	)
end

function ChestService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._checkpoints)
	table.clear(self._hoopCooldowns)
	self.ChestClaimed:Destroy()
	self.HoopPassed:Destroy()
end

return ChestService
