--!strict
--[[
    MovementController.luau
    Handles client-side step detection, WalkSpeed physical scaling,
    and dynamic camera FOV adjustments based on velocity and damping settings.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local PlayerRemotes = require(ReplicatedStorage.Shared.Utility.Network.PlayerRemotes)

local localPlayer = Players.LocalPlayer
local camera = Workspace.CurrentCamera

local MovementController = {}
MovementController.__index = MovementController

function MovementController.new(dataController: any, settingsController: any)
	local self = setmetatable({}, MovementController)
	self._dataController = dataController
	self._settingsController = settingsController
	self._character = nil :: Model?
	self._humanoid = nil :: Humanoid?
	self._rootPart = nil :: BasePart?
	self._lastPosition = nil :: Vector3?
	self._lastTickTime = 0
	self._connections = {} :: { RBXScriptConnection }

	return self
end

function MovementController:Init(): ()
	self._dataController.SpeedChanged:Connect(function()
		self:_updateWalkSpeed()
	end)

	self._settingsController.SettingChanged:Connect(function(settingName)
		if settingName == "SpeedScalePercent" then
			self:_updateWalkSpeed()
		end
	end)
end

function MovementController:Start(): ()
	local function onCharacterAdded(character: Model)
		self._character = character
		self._humanoid = character:WaitForChild("Humanoid") :: Humanoid
		self._rootPart = character:WaitForChild("HumanoidRootPart") :: BasePart
		self._lastPosition = self._rootPart.Position
		self._lastTickTime = os.clock()

		self:_updateWalkSpeed()
	end

	table.insert(self._connections, localPlayer.CharacterAdded:Connect(onCharacterAdded))
	if localPlayer.Character then
		onCharacterAdded(localPlayer.Character)
	end

	-- Heartbeat loop for step detection and camera FOV
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function()
			self:_onHeartbeat()
		end)
	)
end

function MovementController:_onHeartbeat(): ()
	if not self._rootPart or not self._humanoid or self._humanoid.Health <= 0 then
		return
	end

	local currentPos = self._rootPart.Position
	local lastPos = self._lastPosition or currentPos
	local distance = (currentPos - lastPos).Magnitude
	local now = os.clock()

	-- Step Heartbeat Dispatch
	if distance > 0.25 and (now - self._lastTickTime) >= GameConfig.TICK_INTERVAL_MIN then
		self._lastTickTime = now
		self._lastPosition = currentPos

		PlayerRemotes.SpeedTick:FireServer({
			Position = currentPos,
			ClientTimestamp = now,
		})
	elseif (now - self._lastTickTime) >= 0.5 then
		self._lastPosition = currentPos
	end

	-- Dynamic Camera FOV
	if self._settingsController:GetFOVToggle() and camera then
		local horizontalVelocity = Vector3.new(self._rootPart.AssemblyLinearVelocity.X, 0, self._rootPart.AssemblyLinearVelocity.Z).Magnitude
		local targetFOV = MathUtil.calculateFOV(horizontalVelocity)

		if math.abs(camera.FieldOfView - targetFOV) > 0.5 then
			TweenService:Create(camera, TweenInfo.new(GameConfig.FOV_TWEEN_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				FieldOfView = targetFOV,
			}):Play()
		end
	end
end

function MovementController:_updateWalkSpeed(): ()
	if not self._humanoid then
		return
	end

	local speedStat = self._dataController:GetSpeed()
	local damping = self._settingsController:GetSpeedScale()
	local targetWalkSpeed = MathUtil.calculateWalkSpeed(speedStat, damping)

	self._humanoid.WalkSpeed = targetWalkSpeed
end

function MovementController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
end

return MovementController
