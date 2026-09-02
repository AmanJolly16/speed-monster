--!strict
--[[
    WheelController.luau
    Client controller managing Fortune Wheel spin requests and prize celebration signals.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MonetizationConfig = require(ReplicatedStorage.Shared.Config.MonetizationConfig)
local RetentionRemotes = require(ReplicatedStorage.Shared.Utility.Network.RetentionRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

type WheelPrize = MonetizationConfig.WheelPrize

local WheelController = {}
WheelController.__index = WheelController

function WheelController.new(dataController: any)
	local self = setmetatable({}, WheelController)
	self._dataController = dataController

	self.PrizeWon = Signal.new() :: Signal.Signal<WheelPrize>

	return self
end

function WheelController:Init(): ()
	-- Initialization
end

function WheelController:Start(): ()
	-- Runtime lifecycle
end

function WheelController:IsFreeSpinReady(): boolean
	if not self._dataController then
		return false
	end
	local profile = self._dataController:GetProfile()
	if not profile or not profile.Wheel then
		return true
	end
	local now = os.time()
	local lastFree = profile.Wheel.LastFreeSpinTimestamp or 0
	return (now - lastFree) >= MonetizationConfig.FREE_SPIN_COOLDOWN
end

function WheelController:GetTimeUntilFreeSpin(): number
	if not self._dataController then
		return 0
	end
	local profile = self._dataController:GetProfile()
	if not profile or not profile.Wheel then
		return 0
	end
	local now = os.time()
	local lastFree = profile.Wheel.LastFreeSpinTimestamp or 0
	local elapsed = now - lastFree
	local remaining = MonetizationConfig.FREE_SPIN_COOLDOWN - elapsed
	return math.max(0, remaining)
end

function WheelController:GetAvailablePaidSpins(): number
	if not self._dataController then
		return 0
	end
	local profile = self._dataController:GetProfile()
	if not profile or not profile.Wheel then
		return 0
	end
	return profile.Wheel.AvailablePaidSpins or 0
end

function WheelController:SpinWheel(): (boolean, string, WheelPrize?, number?)
	local result = RetentionRemotes.SpinWheel:InvokeServer()
	if typeof(result) == "table" then
		return result.success == true, result.message or "", result.prize, result.slotIndex
	end
	return false, "Network error.", nil, nil
end

function WheelController:ClaimPrize(prize: WheelPrize?): ()
	RetentionRemotes.ClaimWheelPrize:FireServer()
	if prize then
		self.PrizeWon:Fire(prize)
	end
end

function WheelController:Destroy(): ()
	self.PrizeWon:Destroy()
end

return WheelController
