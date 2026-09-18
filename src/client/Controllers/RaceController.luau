--!strict
--[[
    RaceController.luau
    Client controller managing race lifecycle notifications, UI join popups,
    spectator timers, starting countdowns, and celebration podium view signals.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RaceRemotes = require(ReplicatedStorage.Shared.Utility.Network.RaceRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local localPlayer = Players.LocalPlayer

export type PodiumEntry = {
	PlayerName: string,
	DisplayName: string?,
	UserId: number?,
	Placing: number,
	Gems: number,
}

local RaceController = {}
RaceController.__index = RaceController

function RaceController.new()
	local self = setmetatable({}, RaceController)
	self._currentState = "Idle"
	self._isJoined = false
	self._currentMapName = ""

	self.IdleCountdownStarted = Signal.new() :: Signal.Signal<number, string> -- (duration, nextMapName)
	self.InviteStarted = Signal.new() :: Signal.Signal<number, string> -- (duration, mapName)
	self.CountdownStarted = Signal.new() :: Signal.Signal<number, string> -- (duration, mapName)
	self.RaceStarted = Signal.new() :: Signal.Signal<number, string> -- (duration, mapName)
	self.RaceCancelled = Signal.new() :: Signal.Signal<number, string, boolean> -- (duration, mapName, wasJoined)
	self.RaceEnded = Signal.new() :: Signal.Signal<()>
	self.PodiumReceived = Signal.new() :: Signal.Signal<{ PodiumEntry }, string> -- (podium, mapName)

	return self
end

function RaceController:Init(): ()
	print("[RaceController] Initializing RaceController...")

	RaceRemotes.RaceStateChanged.OnClientEvent:Connect(function(payload: unknown)
		print("[RaceController] Received RaceStateChanged event:", payload)
		if typeof(payload) ~= "table" then
			return
		end
		self:_handleStatePayload(payload)
	end)

	RaceRemotes.RaceFinished.OnClientEvent:Connect(function(payload: unknown)
		print("[RaceController] Received RaceFinished event:", payload)
		if typeof(payload) == "table" then
			if (payload :: any).Finished == true then
				self._isJoined = false
				self.RaceEnded:Fire()
			end
			if typeof((payload :: any).Podium) == "table" then
				local mapName = (payload :: any).MapName or self._currentMapName
				self.PodiumReceived:Fire((payload :: any).Podium, mapName)
			end
		end
	end)
end

function RaceController:Start(): ()
	print("[RaceController] Starting RaceController, querying GetRaceState...")
	task.spawn(function()
		task.wait(0.5)
		local success, initialData = pcall(function()
			return RaceRemotes.GetRaceState:InvokeServer()
		end)
		if success and typeof(initialData) == "table" then
			print("[RaceController] Initial server state received:", initialData)
			self:_handleStatePayload(initialData)
		else
			warn("[RaceController] Failed to query GetRaceState:", initialData)
		end
	end)
end

function RaceController:_handleStatePayload(payload: any): ()
	local state = payload.State
	local duration = payload.Duration or 0
	local mapName = payload.MapName or payload.NextMapName or "Race Track"
	self._currentState = state
	self._currentMapName = mapName

	if payload.IsJoined ~= nil then
		self._isJoined = payload.IsJoined
	end

	print(`[RaceController] Processing State -> {state}, Duration: {duration}s, Map: {mapName}, IsJoined: {self._isJoined}`)

	if state == "Idle" then
		self._isJoined = false
		self.RaceEnded:Fire()
		self.IdleCountdownStarted:Fire(duration, mapName)
	elseif state == "Invite" then
		self._isJoined = false
		self.InviteStarted:Fire(duration, mapName)
	elseif state == "Countdown" then
		self.CountdownStarted:Fire(duration, mapName)
	elseif state == "ActiveRace" then
		self.RaceStarted:Fire(duration, mapName)
	elseif state == "Cancelled" then
		local wasJoined = self._isJoined
		self._isJoined = false
		self.RaceEnded:Fire()
		self.RaceCancelled:Fire(duration, mapName, wasJoined)
	elseif state == "Ended" then
		self._isJoined = false
		self.RaceEnded:Fire()
	end
end

function RaceController:JoinRace(): (boolean, string)
	print("[RaceController] Invoking JoinRace on server...")
	local result = RaceRemotes.JoinRace:InvokeServer()
	print("[RaceController] JoinRace response:", result)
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
	self.IdleCountdownStarted:Destroy()
	self.InviteStarted:Destroy()
	self.CountdownStarted:Destroy()
	self.RaceStarted:Destroy()
	self.RaceCancelled:Destroy()
	self.RaceEnded:Destroy()
	self.PodiumReceived:Destroy()
end

return RaceController
