--!strict
--[[
    DataController.luau
    Client-side reactive data store that caches the player's profile data
    and fires signals when stats, inventory, or settings change.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types.PlayerTypes)
local PlayerRemotes = require(ReplicatedStorage.Shared.Utility.Network.PlayerRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

export type PlayerProfile = Types.PlayerProfile
export type PlayerSettings = Types.PlayerSettings

local DataController = {}
DataController.__index = DataController

function DataController.new()
	local self = setmetatable({}, DataController)
	self._profile = nil :: PlayerProfile?
	self._connections = {} :: { RBXScriptConnection }

	self.ProfileLoaded = Signal.new() :: Signal.Signal<PlayerProfile>
	self.DataChanged = Signal.new() :: Signal.Signal<PlayerProfile>
	self.SpeedChanged = Signal.new() :: Signal.Signal<number>
	self.GemsChanged = Signal.new() :: Signal.Signal<number>
	self.LevelChanged = Signal.new() :: Signal.Signal<number>
	self.RebirthsChanged = Signal.new() :: Signal.Signal<number>

	return self
end

function DataController:Init(): ()
	PlayerRemotes.SyncData.OnClientEvent:Connect(function(payload: unknown)
		if typeof(payload) ~= "table" or typeof((payload :: any).Data) ~= "table" then
			return
		end

		local newData = (payload :: any).Data :: PlayerProfile
		local oldData = self._profile
		self._profile = newData

		if oldData == nil then
			self.ProfileLoaded:Fire(newData)
		else
			if oldData.Speed ~= newData.Speed then
				local delta = math.max(0, newData.Speed - oldData.Speed)
				self.SpeedChanged:Fire(newData.Speed, delta)
			end
			if oldData.Gems ~= newData.Gems then
				self.GemsChanged:Fire(newData.Gems)
			end
			if oldData.Level ~= newData.Level then
				self.LevelChanged:Fire(newData.Level, oldData.Level)
			end
			if oldData.Rebirths ~= newData.Rebirths then
				self.RebirthsChanged:Fire(newData.Rebirths)
			end
		end

		self.DataChanged:Fire(newData)
	end)
end

function DataController:Start(): ()
	task.spawn(function()
		local initialData = PlayerRemotes.RequestProfile:InvokeServer()
		if initialData and typeof(initialData) == "table" and not self._profile then
			self._profile = initialData :: PlayerProfile
			self.ProfileLoaded:Fire(self._profile)
			self.DataChanged:Fire(self._profile)
		end
	end)
end

function DataController:GetProfile(): PlayerProfile?
	return self._profile
end

function DataController:GetSpeed(): number
	return self._profile and self._profile.Speed or 0
end

function DataController:GetGems(): number
	return self._profile and self._profile.Gems or 0
end

function DataController:GetLevel(): number
	return self._profile and self._profile.Level or 1
end

function DataController:GetSettings(): PlayerSettings?
	return self._profile and self._profile.Settings or nil
end

function DataController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	self.ProfileLoaded:Destroy()
	self.DataChanged:Destroy()
	self.SpeedChanged:Destroy()
	self.GemsChanged:Destroy()
	self.LevelChanged:Destroy()
	self.RebirthsChanged:Destroy()
end

return DataController
