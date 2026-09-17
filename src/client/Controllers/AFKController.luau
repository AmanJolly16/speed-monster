--!strict
--[[
    AFKController.luau
    Client-side inactivity monitor and Anti-AFK Rejoin Engine for SpeedMonster:
    - Tracks player input across Keyboard, Mouse, Touch, and Gamepad.
    - If no input is received for 14 minutes (840s) — well before Roblox's 20-minute AFK kick threshold:
      1. Detects whether the player is currently grinding on a Treadmill.
      2. Records active treadmill ID and session state into TeleportData.
      3. Displays an elegant AFK Session Refresh notification overlay.
      4. Initiates a seamless TeleportService reconnect to the same Place/JobId.
    - Includes developer chat command (;afktest / ;rejointest) for instant 10s testing in Studio/Live games.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local UserInputService = game:GetService("UserInputService")

local AFKRemotes = require(ReplicatedStorage.Shared.Utility.Network.AFKRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local localPlayer = Players.LocalPlayer

-- Inactivity threshold before auto-reconnect (14 minutes = 840 seconds)
local AFK_TIMEOUT_SECONDS = 14 * 60

local AFKController = {}
AFKController.__index = AFKController

function AFKController.new(treadmillController: any?)
	local self = setmetatable({}, AFKController)
	self._treadmillController = treadmillController
	self._lastInputTimestamp = os.clock()
	self._isTeleporting = false
	self._connections = {} :: { RBXScriptConnection }

	self.AFKRejoinTriggered = Signal.new() :: Signal.Signal<string?>

	return self
end

function AFKController:Init(): ()
	print("[AFKController] Initializing Anti-AFK Auto-Rejoin Engine (14-minute threshold)...")

	-- Track all user inputs to refresh active activity timestamp
	local function onUserActivity()
		self._lastInputTimestamp = os.clock()
	end

	table.insert(self._connections, UserInputService.InputBegan:Connect(onUserActivity))
	table.insert(self._connections, UserInputService.InputChanged:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch
			or input.UserInputType == Enum.UserInputType.Gamepad1
		then
			onUserActivity()
		end
	end))

	-- Developer Chat Command for instant verification (;afktest or ;rejointest)
	table.insert(
		self._connections,
		localPlayer.Chatted:Connect(function(msg: string)
			local lower = string.lower(msg)
			if lower == ";afktest" or lower == "/afktest" or lower == ";rejointest" or lower == "/rejointest" then
				print("[AFKController] Dev Command: Triggering AFK Rejoin in 3 seconds...")
				task.delay(3, function()
					self:TriggerAFKRejoin()
				end)
			end
		end)
	)
end

function AFKController:Start(): ()
	-- Monitor inactivity every 10 seconds
	task.spawn(function()
		while true do
			task.wait(10)
			if self._isTeleporting then
				break
			end

			local elapsed = os.clock() - self._lastInputTimestamp
			if elapsed >= AFK_TIMEOUT_SECONDS then
				print(`[AFKController] Inactivity detected for {math.floor(elapsed)}s (>= {AFK_TIMEOUT_SECONDS}s). Triggering silent AFK Auto-Rejoin...`)
				self:TriggerAFKRejoin()
				break
			end
		end
	end)

	-- Teleport error handler
	table.insert(
		self._connections,
		TeleportService.TeleportInitFailed:Connect(function(_player, teleportResult, errorMessage)
			if self._isTeleporting then
				warn(`[AFKController] Teleport failed ({tostring(teleportResult)}): {tostring(errorMessage)}. Retrying in 5 seconds...`)
				task.wait(5)
				self._isTeleporting = false
				self:TriggerAFKRejoin()
			end
		end)
	)
end

--[[
    Triggers the silent AFK Reconnect procedure.
    Preserves active treadmill grind session across the reconnect without any popups.
]]
function AFKController:TriggerAFKRejoin(): ()
	if self._isTeleporting then
		return
	end
	self._isTeleporting = true

	local mountedTreadmillId: string? = nil
	if self._treadmillController and typeof(self._treadmillController.GetMountedTreadmillId) == "function" then
		mountedTreadmillId = self._treadmillController:GetMountedTreadmillId()
	end

	print(`[AFKController] Preparing silent AFK Rejoin. Active Treadmill: {tostring(mountedTreadmillId)}`)

	-- Notify server
	pcall(function()
		AFKRemotes.AFKRejoinNotification:FireServer(mountedTreadmillId)
	end)

	self.AFKRejoinTriggered:Fire(mountedTreadmillId)

	local teleportData = {
		isAfkRejoin = true,
		autoResumeTreadmillId = mountedTreadmillId,
		timestamp = os.time(),
	}

	-- Execute Reconnect silently
	task.spawn(function()
		local placeId = game.PlaceId
		local jobId = game.JobId

		-- Studio guard: TeleportService cannot teleport inside local Studio play solo
		if RunService:IsStudio() then
			print("[AFKController] Running in Roblox Studio. Simulated AFK TeleportData payload:", teleportData)
			task.wait(2)
			self._isTeleporting = false
			self._lastInputTimestamp = os.clock()
			return
		end

		-- 1. Attempt to rejoin the exact same place instance
		local success, err = pcall(function()
			if jobId and jobId ~= "" then
				TeleportService:TeleportToPlaceInstance(placeId, jobId, localPlayer, nil, teleportData)
			else
				TeleportService:Teleport(placeId, localPlayer, teleportData)
			end
		end)

		if not success then
			warn("[AFKController] Primary teleport failed, attempting fallback Teleport:", err)
			task.wait(2)
			pcall(function()
				TeleportService:Teleport(placeId, localPlayer, teleportData)
			end)
		end
	end)
end

function AFKController:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	self.AFKRejoinTriggered:Destroy()
end

return AFKController
