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

function WheelController:SpinWheel(): (boolean, string, WheelPrize?)
	local result = RetentionRemotes.SpinWheel:InvokeServer()
	if typeof(result) == "table" then
		if result.success == true and result.prize then
			self.PrizeWon:Fire(result.prize)
		end
		return result.success == true, result.message or "", result.prize
	end
	return false, "Network error.", nil
end

function WheelController:Destroy(): ()
	self.PrizeWon:Destroy()
end

return WheelController
