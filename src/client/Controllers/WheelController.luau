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
	self._clientNextSpinAnchor = nil :: number?

	self.PrizeWon = Signal.new() :: Signal.Signal<WheelPrize>

	return self
end

function WheelController:Init(): ()
	-- Initialization
end

function WheelController:Start(): ()
	-- Runtime lifecycle
end

function WheelController:GetAvailableSpins(): number
	if not self._dataController then
		return 0
	end
	local profile = self._dataController:GetProfile()
	if not profile or not profile.Wheel then
		return 0
	end
	return profile.Wheel.AvailableSpins or profile.Wheel.AvailablePaidSpins or 0
end

function WheelController:IsFreeSpinReady(): boolean
	return self:GetAvailableSpins() > 0
end

function WheelController:GetTimeUntilFreeSpin(): number
	if not self._dataController then
		return 0
	end
	local profile = self._dataController:GetProfile()
	if not profile or not profile.Wheel then
		if not self._clientNextSpinAnchor then
			self._clientNextSpinAnchor = os.time() + MonetizationConfig.FREE_SPIN_COOLDOWN
		end
		return math.max(0, self._clientNextSpinAnchor - os.time())
	end

	local now = os.time()
	local nextTime = profile.Wheel.NextFreeSpinTimestamp or 0

	if nextTime == 0 then
		local lastFree = profile.Wheel.LastFreeSpinTimestamp or 0
		if lastFree > 0 then
			nextTime = lastFree + MonetizationConfig.FREE_SPIN_COOLDOWN
		else
			if not self._clientNextSpinAnchor then
				self._clientNextSpinAnchor = now + MonetizationConfig.FREE_SPIN_COOLDOWN
			end
			nextTime = self._clientNextSpinAnchor
		end
	else
		self._clientNextSpinAnchor = nil
	end

	return math.max(0, nextTime - now)
end

function WheelController:GetAvailablePaidSpins(): number
	return self:GetAvailableSpins()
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
