--!strict
--[[
    RampAndHoopController.luau
    Handles physical Speed Ramps (sustained LinearVelocity launch propulsion)
    and Aerial Hoops (swept-trajectory proximity + touch collection, Stepped Motor6D 360°
    front flip acrobatic somersaults, PlayerGui BillboardGui color-matched live 5:00 ms
    countdown timers visible only in close proximity, and 5-second cooldowns).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local WorldConfig = require(ReplicatedStorage.Shared.Config.WorldConfig)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local localPlayer = Players.LocalPlayer

local RAMP_TAGS = { "SpeedRamp", "Ramp" }
local HOOP_TAGS = { "AerialHoop", "Hoop" }

type HoopData = {
	center: Vector3,
	radius: number,
	primaryPart: BasePart,
	model: Instance,
	color: Color3,
}

local RampAndHoopController = {}
RampAndHoopController.__index = RampAndHoopController

local function distanceToSegment(point: Vector3, segA: Vector3, segB: Vector3): number
	local ab = segB - segA
	local abLenSq = ab.X * ab.X + ab.Y * ab.Y + ab.Z * ab.Z
	if abLenSq < 0.0001 then
		return (point - segA).Magnitude
	end
	local ap = point - segA
	local t = math.clamp((ap.X * ab.X + ap.Y * ab.Y + ap.Z * ab.Z) / abLenSq, 0, 1)
	local closest = segA + (ab * t)
	return (point - closest).Magnitude
end

local function extractHoopColor(inst: Instance, primaryPart: BasePart?): Color3
	if primaryPart and primaryPart.Color ~= Color3.fromRGB(163, 162, 165) and primaryPart.Color ~= Color3.fromRGB(255, 255, 255) then
		return primaryPart.Color
	end

	if inst:IsA("Model") then
		for _, desc in inst:GetDescendants() do
			if desc:IsA("BasePart") and desc.Name ~= "HoopCenterTrigger" then
				local c = desc.Color
				-- Skip plain greys / default dark bases
				if not (math.abs(c.R - c.G) < 0.05 and math.abs(c.G - c.B) < 0.05) then
					return c
				end
			end
		end
	end

	return primaryPart and primaryPart.Color or Color3.fromRGB(255, 200, 40)
end

function RampAndHoopController.new()
	local self = setmetatable({}, RampAndHoopController)
	self._connections = {} :: { RBXScriptConnection }
	self._lastJumpTime = 0
	self._rampDebounce = 0
	self._hoopDebounces = {} :: { [Instance]: number }
	self._registeredRamps = {} :: { [Instance]: boolean }
	self._registeredHoops = {} :: { [Instance]: boolean }
	self._hoopRegistry = {} :: { [Instance]: HoopData }
	self._hoopBillboards = {} :: { [Instance]: BillboardGui }
	self._lastRootPos = nil :: Vector3?
	self._isFlipping = false

	self.RampLaunched = Signal.new() :: Signal.Signal<boolean> -- (isSuperBoost)
	self.HoopPassed = Signal.new() :: Signal.Signal<BasePart>

	return self
end

function RampAndHoopController:Init(): ()
	-- Track jump timing for super-boost jumps off the ramp lip
	table.insert(
		self._connections,
		UserInputService.JumpRequest:Connect(function()
			self._lastJumpTime = os.clock()
		end)
	)

	-- Tag-based registration
	for _, tag in ipairs(RAMP_TAGS) do
		table.insert(
			self._connections,
			CollectionService:GetInstanceAddedSignal(tag):Connect(function(ramp)
				self:_handleTaggedInstance(ramp, "Ramp")
			end)
		)
		for _, ramp in CollectionService:GetTagged(tag) do
			self:_handleTaggedInstance(ramp, "Ramp")
		end
	end

	for _, tag in ipairs(HOOP_TAGS) do
		table.insert(
			self._connections,
			CollectionService:GetInstanceAddedSignal(tag):Connect(function(hoop)
				self:_handleTaggedInstance(hoop, "Hoop")
			end)
		)
		for _, hoop in CollectionService:GetTagged(tag) do
			self:_handleTaggedInstance(hoop, "Hoop")
		end
	end

	-- Auto-discovery by name in Workspace & "MAIN MAP"
	self:_scanWorkspaceForRampsAndHoops()

	table.insert(
		self._connections,
		Workspace.DescendantAdded:Connect(function(descendant)
			self:_checkInstanceForRampOrHoop(descendant)
		end)
	)

	-- High-speed continuous swept trajectory flight check
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function()
			self:_onHeartbeat()
		end)
	)
end

function RampAndHoopController:Start(): ()
	-- Runtime lifecycle
end

function RampAndHoopController:_handleTaggedInstance(inst: Instance, category: "Ramp" | "Hoop"): ()
	if category == "Ramp" then
		if inst:IsA("BasePart") then
			self:_setupRamp(inst)
		elseif inst:IsA("Model") or inst:IsA("Folder") then
			for _, desc in inst:GetDescendants() do
				if desc:IsA("BasePart") then
					self:_setupRamp(desc)
				end
			end
		end
	else
		self:_setupHoop(inst)
	end
end

function RampAndHoopController:_scanWorkspaceForRampsAndHoops(): ()
	for _, desc in Workspace:GetDescendants() do
		self:_checkInstanceForRampOrHoop(desc)
	end
end

function RampAndHoopController:_checkInstanceForRampOrHoop(inst: Instance): ()
	if inst:IsA("Model") or inst:IsA("Folder") then
		local name = string.lower(inst.Name)
		if string.find(name, "ramp") or string.find(name, "speedramp") then
			for _, desc in inst:GetDescendants() do
				if desc:IsA("BasePart") then
					self:_setupRamp(desc)
				end
			end
		elseif string.find(name, "hoop") or string.find(name, "aerialhoop") or string.find(name, "ring") then
			for _, desc in inst:GetDescendants() do
				if desc:IsA("BasePart") then
					self:_setupHoop(desc)
				end
			end
		end
	elseif inst:IsA("BasePart") then
		local name = string.lower(inst.Name)
		local parent = inst.Parent
		local parentName = parent and string.lower(parent.Name) or ""

		if string.find(name, "ramp") or string.find(parentName, "ramp") then
			self:_setupRamp(inst)
		elseif string.find(name, "hoop") or string.find(name, "ring") or string.find(parentName, "hoop") or string.find(parentName, "ring") then
			self:_setupHoop(inst)
		end
	end
end

function RampAndHoopController:_setupRamp(ramp: Instance): ()
	if not ramp:IsA("BasePart") or self._registeredRamps[ramp] then
		return
	end
	self._registeredRamps[ramp] = true

	table.insert(
		self._connections,
		ramp.Touched:Connect(function(hit)
			local character = hit:FindFirstAncestorOfClass("Model")
			if character ~= localPlayer.Character then
				return
			end

			local now = os.clock()
			if (now - self._rampDebounce) < 0.35 then
				return
			end

			local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if not rootPart or not humanoid then
				return
			end

			-- HIGH SPEED SAFETY CLAMP
			local currentSpeed = rootPart.AssemblyLinearVelocity.Magnitude
			if currentSpeed > 220 then
				return
			end

			self._rampDebounce = now

			local isSuperBoost = (now - self._lastJumpTime) <= 0.45
			local multiplier = isSuperBoost and WorldConfig.RAMP_SUPER_BOOST_MULTIPLIER or 1.0

			-- Determine launch direction: forward movement vector of player
			local moveDir = humanoid.MoveDirection
			local forwardDir: Vector3
			if moveDir.Magnitude > 0.1 then
				forwardDir = Vector3.new(moveDir.X, 0, moveDir.Z).Unit
			else
				forwardDir = Vector3.new(rootPart.CFrame.LookVector.X, 0, rootPart.CFrame.LookVector.Z).Unit
			end

			local launchSpeed = 135 * multiplier
			local upwardSpeed = 56 * multiplier
			local launchVector = (forwardDir * launchSpeed) + Vector3.new(0, upwardSpeed, 0)

			-- Attach sustained LinearVelocity so friction does not stop player before ramp lip
			local attach = rootPart:FindFirstChild("RampLaunchAttachment") :: Attachment?
			if not attach then
				attach = Instance.new("Attachment")
				attach.Name = "RampLaunchAttachment"
				attach.Parent = rootPart
			end

			local linVel = rootPart:FindFirstChild("RampLinearVelocity") :: LinearVelocity?
			if not linVel then
				linVel = Instance.new("LinearVelocity")
				linVel.Name = "RampLinearVelocity"
				linVel.Attachment0 = attach
				linVel.MaxForce = 450000
				linVel.RelativeTo = Enum.ActuatorRelativeTo.World
				linVel.Parent = rootPart
			end
			linVel.VectorVelocity = launchVector

			humanoid:ChangeState(Enum.HumanoidStateType.Freefall)

			-- Sustained propulsion lasts for 0.55s to ensure clean launch off lip
			task.delay(0.55, function()
				if linVel and linVel.Parent then
					linVel:Destroy()
				end
			end)

			-- Give temporary jump lift boost
			task.spawn(function()
				local origJump = humanoid.JumpHeight
				humanoid.JumpHeight = math.min(origJump + 25, 80)
				task.wait(WorldConfig.RAMP_JUMP_BOOST_DURATION)
				if humanoid and humanoid.Parent then
					humanoid.JumpHeight = origJump
				end
			end)

			-- Play whoosh SFX
			task.spawn(function()
				local sound = Instance.new("Sound")
				sound.SoundId = "rbxassetid://9114223170"
				sound.Volume = 0.7
				sound.PlaybackSpeed = 0.8
				sound.Parent = SoundService
				sound:Play()
				sound.Ended:Once(function()
					sound:Destroy()
				end)
			end)

			self.RampLaunched:Fire(isSuperBoost)
		end)
	)
end

function RampAndHoopController:_setupHoop(inst: Instance): ()
	if self._registeredHoops[inst] then
		return
	end
	self._registeredHoops[inst] = true

	local center: Vector3
	local primaryPart: BasePart?
	local radius = 8.5

	if inst:IsA("Model") then
		local cf, size = inst:GetBoundingBox()
		center = cf.Position
		primaryPart = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")
		radius = math.max(size.X, size.Y) * 0.5
		if radius < 6 then
			radius = 8.5
		end

		for _, part in inst:GetDescendants() do
			if part:IsA("BasePart") then
				table.insert(
					self._connections,
					part.Touched:Connect(function(hit)
						self:_handleHoopHit(inst, primaryPart or part, hit)
					end)
				)
			end
		end
	elseif inst:IsA("BasePart") then
		center = inst.Position
		primaryPart = inst
		radius = math.max(inst.Size.X, inst.Size.Y) * 0.5
		if radius < 6 then
			radius = 8.5
		end

		table.insert(
			self._connections,
			inst.Touched:Connect(function(hit)
				self:_handleHoopHit(inst, inst, hit)
			end)
		)
	else
		return
	end

	if primaryPart then
		local color = extractHoopColor(inst, primaryPart)
		self._hoopRegistry[inst] = {
			center = center,
			radius = radius,
			primaryPart = primaryPart,
			model = inst,
			color = color,
		}

		-- Setup center BillboardGui countdown timer inside PlayerGui
		self:_setupHoopBillboard(inst, primaryPart, color)
	end
end

function RampAndHoopController:_setupHoopBillboard(inst: Instance, primaryPart: BasePart, color: Color3?): BillboardGui?
	if self._hoopBillboards[inst] then
		return self._hoopBillboards[inst]
	end

	local playerGui = localPlayer:FindFirstChild("PlayerGui") or localPlayer:WaitForChild("PlayerGui", 5) :: PlayerGui?
	if not playerGui then
		return nil
	end

	local hoopColor = color or extractHoopColor(inst, primaryPart)

	local billboard = Instance.new("BillboardGui")
	billboard.Name = `HoopCooldown_{inst.Name}`
	billboard.Size = UDim2.new(0, 160, 0, 55)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 75 -- Only visible when close/around the hoop
	billboard.Adornee = primaryPart
	billboard.LightInfluence = 0
	billboard.Enabled = false

	local label = Instance.new("TextLabel")
	label.Name = "TimerLabel"
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = hoopColor -- Matches the hoop's theme color
	label.Text = "5:00"

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 4.0
	stroke.Color = Color3.fromRGB(10, 10, 15)
	stroke.Parent = label

	label.Parent = billboard
	billboard.Parent = playerGui

	self._hoopBillboards[inst] = billboard
	return billboard
end

function RampAndHoopController:_onHeartbeat(): ()
	local character = localPlayer.Character
	if not character then
		self._lastRootPos = nil
		return
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		self._lastRootPos = nil
		return
	end

	local currentPos = rootPart.Position
	local lastPos = self._lastRootPos or currentPos
	self._lastRootPos = currentPos

	local now = os.clock()

	-- Swept trajectory distance check (detects high-speed flight straight through hollow hole)
	for inst, hoopData in pairs(self._hoopRegistry) do
		local lastPass = self._hoopDebounces[inst] or 0
		if (now - lastPass) >= WorldConfig.HOOP_COOLDOWN_PER_PLAYER then
			local dist = distanceToSegment(hoopData.center, lastPos, currentPos)
			if dist <= hoopData.radius then
				self._hoopDebounces[inst] = now
				self:_triggerHoopSuccess(inst, hoopData.primaryPart, character, hoopData.center, hoopData.color)
			end
		end
	end
end

function RampAndHoopController:_handleHoopHit(inst: Instance, primaryPart: BasePart, hit: Instance): ()
	local character = hit:FindFirstAncestorOfClass("Model")
	if character ~= localPlayer.Character then
		return
	end

	local now = os.clock()
	local lastPass = self._hoopDebounces[inst] or 0
	if (now - lastPass) < WorldConfig.HOOP_COOLDOWN_PER_PLAYER then
		return
	end
	self._hoopDebounces[inst] = now

	local center = primaryPart.Position
	local color = Color3.fromRGB(255, 200, 40)
	local hoopData = self._hoopRegistry[inst]
	if hoopData then
		center = hoopData.center
		color = hoopData.color
	end

	self:_triggerHoopSuccess(inst, primaryPart, character, center, color)
end

function RampAndHoopController:_triggerHoopSuccess(inst: Instance, primaryPart: BasePart, character: Model, center: Vector3, color: Color3): ()
	-- Notify Server to award scaled speed
	WorldRemotes.HoopPassed:FireServer(primaryPart)
	self.HoopPassed:Fire(primaryPart)

	-- Trigger 360-degree front flip acrobatic somersault
	self:_playFrontFlip(character)

	-- Play cheerful chime & show floating toast matching hoop color
	self:_onHoopCollected(center, color)

	-- Visually dim hoop and start live 5:00 millisecond countdown timer
	self:_startHoopCooldownCountdown(inst, primaryPart, color)
end

function RampAndHoopController:_playFrontFlip(character: Model): ()
	local torso = character:FindFirstChild("LowerTorso") or character:FindFirstChild("Torso")
	local rootJoint = torso and (torso:FindFirstChild("RootJoint") or torso:FindFirstChild("Root")) :: Motor6D?
	local humanoid = character:FindFirstChildOfClass("Humanoid")

	if not rootJoint then
		return
	end

	if humanoid then
		humanoid:ChangeState(Enum.HumanoidStateType.Freefall)
	end

	task.spawn(function()
		local duration = 0.50
		local elapsed = 0
		local conn: RBXScriptConnection?

		conn = RunService.Stepped:Connect(function(_, step)
			elapsed += step
			local progress = math.clamp(elapsed / duration, 0, 1)

			-- Smooth 360-degree pitch forward rotation (front flip)
			local angle = progress * (math.pi * 2)
			if rootJoint and rootJoint.Parent then
				rootJoint.Transform = rootJoint.Transform * CFrame.Angles(-angle, 0, 0)
			end

			if progress >= 1 then
				if conn then
					conn:Disconnect()
				end
			end
		end)

		task.delay(duration + 0.05, function()
			if conn then
				conn:Disconnect()
			end
		end)
	end)
end

function RampAndHoopController:_startHoopCooldownCountdown(inst: Instance, primaryPart: BasePart, color: Color3?): ()
	local partsToDim: { BasePart } = {}

	if inst:IsA("Model") then
		for _, desc in inst:GetDescendants() do
			if desc:IsA("BasePart") and desc.Name ~= "HoopCenterTrigger" then
				table.insert(partsToDim, desc)
			end
		end
	elseif inst:IsA("BasePart") and inst.Name ~= "HoopCenterTrigger" then
		table.insert(partsToDim, inst)
	end

	-- Dim hoop parts
	for _, part in partsToDim do
		part.Transparency = math.clamp(part.Transparency + 0.45, 0.45, 0.85)
	end

	local hoopColor = color or extractHoopColor(inst, primaryPart)

	-- Activate Billboard countdown timer from PlayerGui
	local billboard = self._hoopBillboards[inst]
	if not billboard then
		billboard = self:_setupHoopBillboard(inst, primaryPart, hoopColor)
	end

	if billboard then
		local timerLabel = billboard:FindFirstChild("TimerLabel") :: TextLabel?
		if timerLabel then
			timerLabel.TextColor3 = hoopColor
		end
		billboard.Enabled = true

		local duration = WorldConfig.HOOP_COOLDOWN_PER_PLAYER
		local startTime = os.clock()

		task.spawn(function()
			while true do
				local elapsed = os.clock() - startTime
				local remaining = math.max(0, duration - elapsed)

				if remaining <= 0 or not billboard.Parent then
					break
				end

				local seconds = math.floor(remaining)
				local centis = math.floor((remaining - seconds) * 100)
				if timerLabel then
					timerLabel.Text = string.format("%d:%02d", seconds, centis)
				end

				task.wait(0.03) -- 30 FPS update for live millisecond precision (5:00, 4:99...)
			end

			if timerLabel then
				timerLabel.Text = "0:00"
			end
			billboard.Enabled = false

			-- Restore hoop visual transparency
			for _, part in partsToDim do
				if part and part.Parent then
					part.Transparency = math.max(0, part.Transparency - 0.45)
				end
			end
		end)
	else
		-- Fallback timer without billboard
		task.delay(WorldConfig.HOOP_COOLDOWN_PER_PLAYER, function()
			for _, part in partsToDim do
				if part and part.Parent then
					part.Transparency = math.max(0, part.Transparency - 0.45)
				end
			end
		end)
	end
end

function RampAndHoopController:_onHoopCollected(position: Vector3, color: Color3?): ()
	-- Pop sound effect
	task.spawn(function()
		local sound = Instance.new("Sound")
		sound.SoundId = "rbxassetid://9114223170"
		sound.Volume = 0.8
		sound.PlaybackSpeed = 1.25
		sound.Parent = SoundService
		sound:Play()
		sound.Ended:Once(function()
			sound:Destroy()
		end)
	end)

	-- Show floating toast on screen with matching hoop color
	self:_showFloatingToast("+Speed! 🎯", color or Color3.fromRGB(255, 220, 50))
end

function RampAndHoopController:_showFloatingToast(text: string, color: Color3): ()
	local playerGui = localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	local screenGui = (playerGui:FindFirstChild("ScreenGui") or playerGui:FindFirstChildOfClass("ScreenGui")) :: ScreenGui?
	if not screenGui then
		return
	end

	local container = screenGui:FindFirstChild("FloatingRewards") :: Frame?
	if not container then
		local newContainer = Instance.new("Frame")
		newContainer.Name = "FloatingRewards"
		newContainer.Size = UDim2.new(1, 0, 1, 0)
		newContainer.Position = UDim2.new(0, 0, 0, 0)
		newContainer.BackgroundTransparency = 1
		newContainer.ZIndex = 200
		newContainer.Parent = screenGui
		container = newContainer
	end

	local label = Instance.new("TextLabel")
	label.Name = "HoopToast"
	label.AnchorPoint = Vector2.new(0.5, 0.5)

	local randOffsetX = (math.random() - 0.5) * 80
	local startY = 0.52
	label.Position = UDim2.new(0.5, randOffsetX, startY, 0)
	label.Size = UDim2.new(0, 240, 0, 48)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = color
	label.Text = text
	label.ZIndex = 201

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = Color3.fromRGB(15, 15, 20)
	stroke.Parent = label

	label.Parent = container

	local targetY = startY - 0.12
	local tweenInfo = TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	local moveTween = TweenService:Create(label, tweenInfo, {
		Position = UDim2.new(0.5, randOffsetX, targetY, 0),
		TextTransparency = 1,
	})
	local strokeTween = TweenService:Create(stroke, tweenInfo, {
		Transparency = 1,
	})

	moveTween:Play()
	strokeTween:Play()

	moveTween.Completed:Once(function()
		label:Destroy()
	end)
end

function RampAndHoopController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._hoopDebounces)
	table.clear(self._registeredRamps)
	table.clear(self._registeredHoops)
	table.clear(self._hoopRegistry)
	for _, bb in pairs(self._hoopBillboards) do
		bb:Destroy()
	end
	table.clear(self._hoopBillboards)
	self.RampLaunched:Destroy()
	self.HoopPassed:Destroy()
end

return RampAndHoopController
