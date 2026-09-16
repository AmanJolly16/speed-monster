--!strict
--[[
    MovementController.luau
    Handles client-side step detection, WalkSpeed physical scaling,
    and dynamic camera FOV adjustments based on velocity and damping settings.
]]

local PhysicsService = game:GetService("PhysicsService")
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

	self._dataController.ProfileLoaded:Connect(function()
		self:_updateWalkSpeed()
	end)

	self._dataController.DataChanged:Connect(function()
		self:_updateWalkSpeed()
	end)

	self._settingsController.SettingChanged:Connect(function(settingName)
		if settingName == "SpeedScalePercent" or settingName == "SpeedLimit" or settingName == "JumpLimit" then
			self:_updateWalkSpeed()
		end
	end)
end

function MovementController:Start(): ()
	-- 1. Initialize client-side collision group and non-collision bindings
	pcall(function()
		PhysicsService:RegisterCollisionGroup("Players")
	end)
	pcall(function()
		PhysicsService:CollisionGroupSetCollidable("Players", "Players", false)
	end)

	local function applyNoCollision(character: Model)
		local function apply(part: Instance)
			if part:IsA("BasePart") then
				pcall(function()
					part.CollisionGroup = "Players"
				end)
				if part.Name ~= "HumanoidRootPart" then
					part.CanCollide = false
				end
			end
		end

		for _, desc in character:GetDescendants() do
			apply(desc)
		end
		character.DescendantAdded:Connect(apply)
	end

	local function bindPlayerCollision(player: Player)
		if player.Character then
			applyNoCollision(player.Character)
		end
		table.insert(self._connections, player.CharacterAdded:Connect(applyNoCollision))
	end

	for _, p in Players:GetPlayers() do
		bindPlayerCollision(p)
	end
	table.insert(self._connections, Players.PlayerAdded:Connect(bindPlayerCollision))

	local function onCharacterAdded(character: Model)
		self._character = character
		self._humanoid = character:WaitForChild("Humanoid") :: Humanoid
		self._rootPart = character:WaitForChild("HumanoidRootPart") :: BasePart
		self._lastPosition = self._rootPart.Position
		self._lastTickTime = os.clock()

		applyNoCollision(character)
		self:_updateWalkSpeed()
	end

	table.insert(self._connections, localPlayer.CharacterAdded:Connect(onCharacterAdded))
	if localPlayer.Character then
		onCharacterAdded(localPlayer.Character)
	end

	-- Heartbeat loop for step detection
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function()
			self:_onHeartbeat()
		end)
	)

	-- RenderStepped loop for smooth, responsive camera FOV zoom
	table.insert(
		self._connections,
		RunService.RenderStepped:Connect(function(deltaTime)
			self:_updateCameraFOV(deltaTime)
		end)
	)
end

function MovementController:_onHeartbeat(): ()
	if not self._rootPart or not self._humanoid or self._humanoid.Health <= 0 then
		return
	end

	local currentPos = self._rootPart.Position
	if not self._lastPosition then
		self._lastPosition = currentPos
		self._lastTickTime = os.clock()
		return
	end

	local isMoving = self._humanoid.MoveDirection.Magnitude > 0.05
	local distance = (currentPos - self._lastPosition).Magnitude
	local now = os.clock()
	local timeSinceTick = now - self._lastTickTime

	-- Step threshold scaled dynamically to WalkSpeed (calibrated for slow WalkSpeed 6 up to high sprint)
	local minDistanceForStep = math.clamp(self._humanoid.WalkSpeed * 0.08, 0.30, 2.5)

	if isMoving and (distance >= minDistanceForStep or (distance >= 0.20 and timeSinceTick >= 0.20)) and timeSinceTick >= GameConfig.TICK_INTERVAL_MIN then
		self._lastTickTime = now
		self._lastPosition = currentPos

		PlayerRemotes.SpeedTick:FireServer({
			Position = currentPos,
			ClientTimestamp = now,
		})
	elseif not isMoving and timeSinceTick >= 1.0 then
		self._lastPosition = currentPos
	end
end

function MovementController:_updateCameraFOV(deltaTime: number): ()
	local currentCamera = Workspace.CurrentCamera
	if not currentCamera then
		return
	end

	local targetFOV = GameConfig.MIN_FOV
	if self._settingsController:GetFOVToggle() and self._rootPart and self._humanoid and self._humanoid.Health > 0 then
		local horizontalVelocity = Vector3.new(self._rootPart.AssemblyLinearVelocity.X, 0, self._rootPart.AssemblyLinearVelocity.Z).Magnitude
		targetFOV = MathUtil.calculateFOV(horizontalVelocity)
	end

	-- Smooth frame-rate independent lerp towards target FOV
	local lerpFactor = math.clamp(deltaTime * 6, 0, 1)
	currentCamera.FieldOfView = MathUtil.lerp(currentCamera.FieldOfView, targetFOV, lerpFactor)
end

function MovementController:_updateWalkSpeed(): ()
	if not self._humanoid then
		return
	end

	local speedStat = self._dataController:GetSpeed()
	local speedLimit = self._settingsController:GetSpeedLimit() -- Physical WalkSpeed limit
	local jumpLimit = self._settingsController:GetJumpLimit() -- Physical JumpPower limit
	local damping = self._settingsController:GetSpeedScale()

	local maxWalkSpeed = MathUtil.calculateWalkSpeed(speedStat, damping)
	local effectiveWalkSpeed = maxWalkSpeed
	if speedLimit ~= nil then
		effectiveWalkSpeed = math.min(maxWalkSpeed, math.max(GameConfig.BASE_WALKSPEED, speedLimit))
	end

	local maxJumpPower = MathUtil.calculateJumpPower(speedStat, damping)
	local effectiveJumpPower = maxJumpPower
	if jumpLimit ~= nil then
		effectiveJumpPower = math.min(maxJumpPower, math.max(GameConfig.BASE_JUMP_POWER, jumpLimit))
	end

	-- Synchronize JumpHeight in studs to match effective JumpPower
	local jumpRatio = (effectiveJumpPower - GameConfig.BASE_JUMP_POWER) / math.max(1, GameConfig.MAX_JUMP_POWER - GameConfig.BASE_JUMP_POWER)
	local effectiveJumpHeight = MathUtil.lerp(GameConfig.BASE_JUMP_HEIGHT, GameConfig.MAX_JUMP_HEIGHT, jumpRatio)

	self._humanoid.WalkSpeed = effectiveWalkSpeed
	self._humanoid.JumpPower = effectiveJumpPower
	self._humanoid.JumpHeight = effectiveJumpHeight
end

function MovementController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
end

return MovementController
