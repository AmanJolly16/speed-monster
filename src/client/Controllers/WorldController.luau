--!strict
--[[
    WorldController.luau
    Manages client world navigation, portal requests, and treadmill AFK zone detection.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local TREADMILL_PAD_TAG = "TreadmillPad"
local localPlayer = Players.LocalPlayer

local WorldController = {}
WorldController.__index = WorldController

function WorldController.new(dataController: any, zoneController: any?)
	local self = setmetatable({}, WorldController)
	self._dataController = dataController
	self._zoneController = zoneController
	self._currentTreadmillTier = nil :: number?
	self._connections = {} :: { RBXScriptConnection }

	self.TreadmillStateChanged = Signal.new() :: Signal.Signal<boolean, number?>

	return self
end

function WorldController:Init(): ()
	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal(TREADMILL_PAD_TAG):Connect(function(pad)
			self:_setupTreadmillPad(pad)
		end)
	)

	for _, pad in CollectionService:GetTagged(TREADMILL_PAD_TAG) do
		self:_setupTreadmillPad(pad)
	end
end

function WorldController:Start(): ()
	-- Runtime lifecycle
end

function WorldController:TeleportToWorld(worldId: string): (boolean, string)
	local result = WorldRemotes.TeleportWorld:InvokeServer(worldId)
	if typeof(result) == "table" then
		return result.success == true, result.message or ""
	end
	return false, "Network error."
end

function WorldController:ClaimChest(obbyId: string): (boolean, string, number?)
	local result = WorldRemotes.ClaimChest:InvokeServer(obbyId)
	if typeof(result) == "table" then
		return result.success == true, result.message or "", result.gemReward
	end
	return false, "Network error.", nil
end

function WorldController:_setupTreadmillPad(pad: Instance): ()
	if not pad:IsA("BasePart") then
		return
	end

	local tier = pad:GetAttribute("Tier")
	if typeof(tier) ~= "number" then
		tier = 1
	end

	table.insert(
		self._connections,
		pad.Touched:Connect(function(hit)
			if hit.Parent ~= localPlayer.Character then
				return
			end
			if self._currentTreadmillTier ~= tier then
				self._currentTreadmillTier = tier
				WorldRemotes.TreadmillState:FireServer(tier, true)
				self.TreadmillStateChanged:Fire(true, tier)
			end
		end)
	)

	table.insert(
		self._connections,
		pad.TouchEnded:Connect(function(hit)
			if hit.Parent ~= localPlayer.Character then
				return
			end
			if self._currentTreadmillTier == tier then
				self._currentTreadmillTier = nil
				WorldRemotes.TreadmillState:FireServer(tier, false)
				self.TreadmillStateChanged:Fire(false, nil)
			end
		end)
	)
end

function WorldController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	self.TreadmillStateChanged:Destroy()
end

return WorldController
