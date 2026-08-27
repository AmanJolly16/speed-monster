--!strict
--[[
    ChestService.luau
    Authoritative server service managing Obby Checkpoints, Treasure Chests with 12h cooldowns,
    and Aerial Hoop pass rewards.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WorldConfig = require(ReplicatedStorage.Shared.Config.WorldConfig)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local CHEST_TAG = "ObbyChest"
local CHECKPOINT_TAG = "ObbyCheckpoint"
local HOOP_TAG = "AerialHoop"

local ChestService = {}
ChestService.__index = ChestService

function ChestService.new(playerDataService: any)
	local self = setmetatable({}, ChestService)
	self._playerDataService = playerDataService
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
		if typeof(hoopInstance) == "Instance" and (hoopInstance :: Instance):IsA("BasePart") then
			self:_handleHoopPassed(player, hoopInstance :: BasePart)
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

	local rewardGems = WorldConfig.DEFAULT_CHEST_GEM_REWARD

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

function ChestService:_handleHoopPassed(player: Player, hoop: BasePart): ()
	local character = player.Character
	if not character or not character:FindFirstChild("HumanoidRootPart") then
		return
	end

	local rootPart = character.HumanoidRootPart :: BasePart
	if (rootPart.Position - hoop.Position).Magnitude > 25 then
		return
	end

	local playerHoops = self._hoopCooldowns[player]
	if not playerHoops then
		playerHoops = {}
		self._hoopCooldowns[player] = playerHoops
	end

	local now = os.clock()
	local lastPass = playerHoops[hoop] or 0
	if (now - lastPass) < 3.0 then
		return
	end
	playerHoops[hoop] = now

	local speedReward = WorldConfig.HOOP_BASE_SPEED_REWARD
	local gemReward = WorldConfig.HOOP_BASE_GEM_REWARD

	self._playerDataService:Mutate(player, function(p)
		p.Speed += speedReward
		p.Gems += gemReward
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

			local obbyId = part:GetAttribute("ObbyId")
			local index = part:GetAttribute("CheckpointIndex")
			if typeof(obbyId) == "string" and typeof(index) == "number" then
				if not self._checkpoints[player] then
					self._checkpoints[player] = {}
				end
				self._checkpoints[player][obbyId] = math.max(self._checkpoints[player][obbyId] or 0, index)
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
