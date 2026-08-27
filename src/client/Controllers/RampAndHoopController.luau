--!strict
--[[
    RampAndHoopController.luau
    Handles physical Speed Ramps (directional impulse vectors & super-boost jump timing)
    and Aerial Hoops collision detection with particle FX.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local WorldConfig = require(ReplicatedStorage.Shared.Config.WorldConfig)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local RAMP_TAG = "SpeedRamp"
local HOOP_TAG = "AerialHoop"
local localPlayer = Players.LocalPlayer

local RampAndHoopController = {}
RampAndHoopController.__index = RampAndHoopController

function RampAndHoopController.new()
	local self = setmetatable({}, RampAndHoopController)
	self._connections = {} :: { RBXScriptConnection }
	self._lastJumpTime = 0
	self._rampDebounce = 0
	self._hoopDebounces = {} :: { [Instance]: number }

	self.RampLaunched = Signal.new() :: Signal.Signal<boolean> -- (isSuperBoost)
	self.HoopPassed = Signal.new() :: Signal.Signal<BasePart>

	return self
end

function RampAndHoopController:Init(): ()
	table.insert(
		self._connections,
		UserInputService.JumpRequest:Connect(function()
			self._lastJumpTime = os.clock()
		end)
	)

	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal(RAMP_TAG):Connect(function(ramp)
			self:_setupRamp(ramp)
		end)
	)
	for _, ramp in CollectionService:GetTagged(RAMP_TAG) do
		self:_setupRamp(ramp)
	end

	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal(HOOP_TAG):Connect(function(hoop)
			self:_setupHoop(hoop)
		end)
	)
	for _, hoop in CollectionService:GetTagged(HOOP_TAG) do
		self:_setupHoop(hoop)
	end
end

function RampAndHoopController:Start(): ()
	-- Runtime lifecycle
end

function RampAndHoopController:_setupRamp(ramp: Instance): ()
	if not ramp:IsA("BasePart") then
		return
	end

	table.insert(
		self._connections,
		ramp.Touched:Connect(function(hit)
			if hit.Parent ~= localPlayer.Character then
				return
			end

			local now = os.clock()
			if (now - self._rampDebounce) < 0.5 then
				return
			end
			self._rampDebounce = now

			local character = localPlayer.Character
			if not character or not character:FindFirstChild("HumanoidRootPart") then
				return
			end

			local rootPart = character.HumanoidRootPart :: BasePart
			local isSuperBoost = (now - self._lastJumpTime) <= 0.35
			local multiplier = isSuperBoost and WorldConfig.RAMP_SUPER_BOOST_MULTIPLIER or 1.0

			local launchSpeed = WorldConfig.RAMP_BASE_LAUNCH_SPEED * multiplier
			local launchVector = (ramp.CFrame.LookVector * launchSpeed) + Vector3.new(0, 45 * multiplier, 0)

			rootPart.AssemblyLinearVelocity = launchVector
			self.RampLaunched:Fire(isSuperBoost)
		end)
	)
end

function RampAndHoopController:_setupHoop(hoop: Instance): ()
	if not hoop:IsA("BasePart") then
		return
	end

	table.insert(
		self._connections,
		hoop.Touched:Connect(function(hit)
			if hit.Parent ~= localPlayer.Character then
				return
			end

			local now = os.clock()
			local lastPass = self._hoopDebounces[hoop] or 0
			if (now - lastPass) < 2.0 then
				return
			end
			self._hoopDebounces[hoop] = now

			WorldRemotes.HoopPassed:FireServer(hoop)
			self.HoopPassed:Fire(hoop)
		end)
	)
end

function RampAndHoopController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._hoopDebounces)
	self.RampLaunched:Destroy()
	self.HoopPassed:Destroy()
end

return RampAndHoopController
