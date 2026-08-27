--!strict
--[[
    RebirthController.luau
    Handles client-side Rebirth requests, eligibility verification, and celebration events.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local RebirthRemotes = require(ReplicatedStorage.Shared.Utility.Network.RebirthRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

export type RebirthCelebrationPayload = {
	Rebirths: number,
	NewMaxLevel: number,
	GemsAwarded: number,
}

local RebirthController = {}
RebirthController.__index = RebirthController

function RebirthController.new(dataController: any)
	local self = setmetatable({}, RebirthController)
	self._dataController = dataController

	self.RebirthCelebration = Signal.new() :: Signal.Signal<RebirthCelebrationPayload>

	return self
end

function RebirthController:Init(): ()
	RebirthRemotes.RebirthOccurred.OnClientEvent:Connect(function(payload: unknown)
		if typeof(payload) == "table" then
			local data = payload :: RebirthCelebrationPayload
			self.RebirthCelebration:Fire(data)
		end
	end)
end

function RebirthController:Start(): ()
	-- Runtime lifecycle
end

function RebirthController:CanRebirth(): boolean
	local profile = self._dataController:GetProfile()
	if not profile then
		return false
	end

	local maxLevel = MathUtil.calculateMaxLevel(profile.Rebirths)
	return profile.Level >= maxLevel
end

function RebirthController:GetRebirthDetails(): {
	CurrentRebirths: number,
	CurrentLevel: number,
	MaxLevel: number,
	NextMaxLevel: number,
	GemReward: number,
	CanRebirth: boolean,
}?
	local profile = self._dataController:GetProfile()
	if not profile then
		return nil
	end

	local maxLevel = MathUtil.calculateMaxLevel(profile.Rebirths)
	local nextRebirthCount = profile.Rebirths + 1
	local nextMaxLevel = MathUtil.calculateMaxLevel(nextRebirthCount)
	local gemReward = nextRebirthCount * GameConfig.REBIRTH_GEM_REWARD_BASE

	return {
		CurrentRebirths = profile.Rebirths,
		CurrentLevel = profile.Level,
		MaxLevel = maxLevel,
		NextMaxLevel = nextMaxLevel,
		GemReward = gemReward,
		CanRebirth = profile.Level >= maxLevel,
	}
end

function RebirthController:RequestRebirth(): (boolean, string)
	local result = RebirthRemotes.RequestRebirth:InvokeServer()
	if typeof(result) == "table" then
		return result.success == true, result.message or ""
	end
	return false, "Network error."
end

function RebirthController:Destroy(): ()
	self.RebirthCelebration:Destroy()
end

return RebirthController
