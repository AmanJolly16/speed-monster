--!strict
--[[
    CollectibleService.luau
    Authoritative server service managing Speed Orbs and Gem Crystals:
    spawning, proximity-verified touch claims, cooldown tracking, and rewards.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local WorldConfig = require(ReplicatedStorage.Shared.Config.WorldConfig)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local COLLECTIBLE_TAG = "Collectible"
local MAX_CLAIM_DISTANCE = 15

type CollectibleNode = {
	InstanceId: string,
	TypeId: string,
	Position: Vector3,
	IsAvailable: boolean,
	RespawnTime: number,
	RespawnTimestamp: number,
}

local CollectibleService = {}
CollectibleService.__index = CollectibleService

function CollectibleService.new(playerDataService: any, equipmentService: any)
	local self = setmetatable({}, CollectibleService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
	self._nodes = {} :: { [string]: CollectibleNode }
	self._connections = {} :: { RBXScriptConnection }

	self.CollectibleClaimed = Signal.new() :: Signal.Signal<Player, string, number> -- (player, type, amount)

	return self
end

function CollectibleService:Init(): ()
	WorldRemotes.ClaimCollectible.OnServerInvoke = function(player: Player, nodeId: unknown)
		if typeof(nodeId) ~= "string" then
			return { success = false, message = "Invalid node ID." }
		end
		return self:ClaimCollectible(player, nodeId :: string)
	end

	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal(COLLECTIBLE_TAG):Connect(function(instance)
			self:_registerNode(instance)
		end)
	)

	for _, instance in CollectionService:GetTagged(COLLECTIBLE_TAG) do
		self:_registerNode(instance)
	end
end

function CollectibleService:Start(): ()
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function()
			self:_checkRespawns()
		end)
	)
end

function CollectibleService:ClaimCollectible(player: Player, nodeId: string): { success: boolean, reward: number?, type: string? }
	local node = self._nodes[nodeId]
	if not node or not node.IsAvailable then
		return { success = false }
	end

	local character = player.Character
	if not character then
		return { success = false }
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		return { success = false }
	end

	-- Distance validation
	local distance = (rootPart.Position - node.Position).Magnitude
	if distance > MAX_CLAIM_DISTANCE then
		return { success = false }
	end

	local def = WorldConfig.getCollectible(node.TypeId)
	if not def then
		return { success = false }
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false }
	end

	-- Mark on cooldown
	node.IsAvailable = false
	node.RespawnTimestamp = os.clock() + node.RespawnTime

	-- Calculate reward
	local rewardAmount = def.BaseReward
	if def.Type == "Speed" then
		local rebirthMult = 1 + (profile.Rebirths * GameConfig.REBIRTH_MULTIPLIER_STEP)
		local equipMults = self._equipmentService:GetMultipliers(player)
		rewardAmount = math.floor(def.BaseReward * rebirthMult * (equipMults.ShoeMultiplier or 1))

		self._playerDataService:Mutate(player, function(p)
			p.Speed += rewardAmount
			local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
			local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel)
			if calculatedLevel > p.Level then
				p.Level = calculatedLevel
			end
		end)
	elseif def.Type == "Gem" then
		self._playerDataService:Mutate(player, function(p)
			p.Gems += rewardAmount
		end)
	end

	self.CollectibleClaimed:Fire(player, def.Type, rewardAmount)
	WorldRemotes.CollectibleCollected:FireAllClients(nodeId, node.RespawnTime)

	return { success = true, reward = rewardAmount, type = def.Type }
end

function CollectibleService:_registerNode(instance: Instance): ()
	if not instance:IsA("BasePart") then
		return
	end

	local typeId = instance:GetAttribute("CollectibleType")
	if typeof(typeId) ~= "string" then
		typeId = "SpeedOrb_Small"
	end

	local def = WorldConfig.getCollectible(typeId)
	local respawnTime = def and def.RespawnTime or 5.0

	local nodeId = instance.Name .. "_" .. tostring(instance:GetDebugId(0))
	self._nodes[nodeId] = {
		InstanceId = nodeId,
		TypeId = typeId,
		Position = instance.Position,
		IsAvailable = true,
		RespawnTime = respawnTime,
		RespawnTimestamp = 0,
	}

	instance:SetAttribute("NodeId", nodeId)
end

function CollectibleService:_checkRespawns(): ()
	local now = os.clock()
	for nodeId, node in self._nodes do
		if not node.IsAvailable and now >= node.RespawnTimestamp then
			node.IsAvailable = true
			WorldRemotes.CollectibleSpawned:FireAllClients(nodeId)
		end
	end
end

function CollectibleService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._nodes)
	self.CollectibleClaimed:Destroy()
end

return CollectibleService
