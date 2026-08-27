--!strict
--[[
    RaceController.luau
    Client controller managing race lifecycle notifications, UI join popups,
    lobby countdown timers, and podium celebration results.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RaceRemotes = require(ReplicatedStorage.Shared.Utility.Network.RaceRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

export type PodiumEntry = {
	PlayerName: string,
	Placing: number,
	Gems: number,
}

local RaceController = {}
RaceController.__index = RaceController

function RaceController.new()
	local self = setmetatable({}, RaceController)
	self._currentState = "Idle"
	self._isJoined = false

	self.JoinWindowStarted = Signal.new() :: Signal.Signal<number> -- duration
	self.LobbyCountdownStarted = Signal.new() :: Signal.Signal<number> -- duration
	self.RaceStarted = Signal.new() :: Signal.Signal<number> -- duration
	self.RaceEnded = Signal.new() :: Signal.Signal<void>
	self.PodiumResultsReceived = Signal.new() :: Signal.Signal<{ PodiumEntry }>

	return self
end

function RaceController:Init(): ()
	RaceRemotes.RaceStateChanged.OnClientEvent:Connect(function(payload: unknown)
		if typeof(payload) ~= "table" then
			return
		end

		local state = (payload :: any).State
		local duration = (payload :: any).Duration or 0
		self._currentState = state

		if state == "JoinWindow" then
			self._isJoined = false
			self.JoinWindowStarted:Fire(duration)
		elseif state == "LobbyCountdown" then
			self.LobbyCountdownStarted:Fire(duration)
		elseif state == "ActiveRace" then
			self.RaceStarted:Fire(duration)
		elseif state == "Idle" or state == "Ended" then
			self._isJoined = false
			self.RaceEnded:Fire()
		end
	end)

	RaceRemotes.RaceFinished.OnClientEvent:Connect(function(payload: unknown)
		if typeof(payload) == "table" and typeof((payload :: any).Podium) == "table" then
			self.PodiumResultsReceived:Fire((payload :: any).Podium)
		end
	end)
end

function RaceController:Start(): ()
	-- Runtime lifecycle
end

function RaceController:JoinRace(): (boolean, string)
	local result = RaceRemotes.JoinRace:InvokeServer()
	if typeof(result) == "table" then
		if result.success == true then
			self._isJoined = true
		end
		return result.success == true, result.message or ""
	end
	return false, "Network error."
end

function RaceController:GetCurrentState(): string
	return self._currentState
end

function RaceController:IsJoined(): boolean
	return self._isJoined
end

function RaceController:Destroy(): ()
	self.JoinWindowStarted:Destroy()
	self.LobbyCountdownStarted:Destroy()
	self.RaceStarted:Destroy()
	self.RaceEnded:Destroy()
	self.PodiumResultsReceived:Destroy()
end

return RaceController
