--!strict
--[[
    RebirthService.luau
    Authoritative server service managing Rebirth validation, stat resets,
    level cap increases, gem payouts, permanent multiplier bonuses, and Free Rebirth awards.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local RebirthRemotes = require(ReplicatedStorage.Shared.Utility.Network.RebirthRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local RebirthService = {}
RebirthService.__index = RebirthService

function RebirthService.new(playerDataService: any, monetizationService: any?)
	local self = setmetatable({}, RebirthService)
	self._playerDataService = playerDataService
	self._monetizationService = monetizationService

	self.PlayerRebirthed = Signal.new() :: Signal.Signal<Player, number>

	return self
end

function RebirthService:Init(): ()
	RebirthRemotes.RequestRebirth.OnServerInvoke = function(player: Player)
		return self:ExecuteRebirth(player)
	end
end

function RebirthService:Start(): ()
	-- Runtime lifecycle
end

function RebirthService:ExecuteRebirth(player: Player): { success: boolean, message: string, newRebirths: number? }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	local maxLevel = MathUtil.calculateMaxLevel(profile.Rebirths)
	if profile.Level < maxLevel then
		return {
			success = false,
			message = `You must reach Max Level {maxLevel} to Rebirth! (Current Level: {profile.Level})`,
		}
	end

	local rebirthGain = if self._monetizationService and self._monetizationService:HasDoubleRebirths(player) then 2 else 1
	local newRebirthCount = profile.Rebirths + rebirthGain
	local gemMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0
	local gemReward = math.floor(newRebirthCount * GameConfig.REBIRTH_GEM_REWARD_BASE * gemMult)
	local newMaxLevel = MathUtil.calculateMaxLevel(newRebirthCount)

	self._playerDataService:Mutate(player, function(p)
		p.Rebirths = newRebirthCount
		p.Speed = 0
		p.Level = 1
		p.Gems += gemReward
		p.EquippedShoe = "Default"
		table.clear(p.OwnedShoes)
		p.OwnedShoes["Default"] = true
	end)

	-- Reset character physical movement stats
	if player.Character then
		local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.WalkSpeed = GameConfig.BASE_WALKSPEED
			humanoid.JumpHeight = GameConfig.BASE_JUMP_HEIGHT
			humanoid.JumpPower = GameConfig.BASE_JUMP_POWER
		end
	end

	local EquipmentRemotes = require(ReplicatedStorage.Shared.Utility.Network.EquipmentRemotes)
	EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Shoe", Id = "Default" })

	self.PlayerRebirthed:Fire(player, newRebirthCount)
	RebirthRemotes.RebirthOccurred:FireClient(player, {
		Rebirths = newRebirthCount,
		NewMaxLevel = newMaxLevel,
		GemsAwarded = gemReward,
	})

	print(`[RebirthService] {player.Name} rebirthed! (+{rebirthGain} Rebirths) Total Rebirths: {newRebirthCount}`)

	return {
		success = true,
		message = `Rebirthed successfully! +{rebirthGain} Rebirths, +{gemReward} Gems awarded. New Level Cap: {newMaxLevel}.`,
		newRebirths = newRebirthCount,
	}
end

--[[
    Awards a bonus Free Rebirth (e.g. from 60-minute Timed Playtime Reward)
    Increases Rebirth count, recalculates level cap, and awards base rebirth gems without resetting speed.
]]
function RebirthService:AwardFreeRebirth(player: Player): { success: boolean, message: string, newRebirths: number? }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	local rebirthGain = if self._monetizationService and self._monetizationService:HasDoubleRebirths(player) then 2 else 1
	local newRebirthCount = profile.Rebirths + rebirthGain
	local gemMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0
	local gemReward = math.floor(newRebirthCount * GameConfig.REBIRTH_GEM_REWARD_BASE * gemMult)
	local newMaxLevel = MathUtil.calculateMaxLevel(newRebirthCount)

	self._playerDataService:Mutate(player, function(p)
		p.Rebirths = newRebirthCount
		p.Speed = 0
		p.Level = 1
		p.Gems += gemReward
		p.EquippedShoe = "Default"
		table.clear(p.OwnedShoes)
		p.OwnedShoes["Default"] = true
	end)

	-- Reset character physical movement stats
	if player.Character then
		local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.WalkSpeed = GameConfig.BASE_WALKSPEED
			humanoid.JumpHeight = GameConfig.BASE_JUMP_HEIGHT
			humanoid.JumpPower = GameConfig.BASE_JUMP_POWER
		end
	end

	local EquipmentRemotes = require(ReplicatedStorage.Shared.Utility.Network.EquipmentRemotes)
	EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Shoe", Id = "Default" })

	self.PlayerRebirthed:Fire(player, newRebirthCount)
	RebirthRemotes.RebirthOccurred:FireClient(player, {
		Rebirths = newRebirthCount,
		NewMaxLevel = newMaxLevel,
		GemsAwarded = gemReward,
	})

	print(`[RebirthService] Awarded FREE Rebirth to {player.Name}! (+{rebirthGain} Rebirths) Total Rebirths: {newRebirthCount}`)

	return {
		success = true,
		message = `Free Rebirth Granted! +{rebirthGain} Rebirths (Total: {newRebirthCount}), +{gemReward} Gems awarded! Speed reset to 0.`,
		newRebirths = newRebirthCount,
	}
end

function RebirthService:Destroy(): ()
	self.PlayerRebirthed:Destroy()
end

return RebirthService
