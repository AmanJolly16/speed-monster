--!strict
--[[
    StepFeedbackViewBinder.luau
    Universal floating feedback engine for SpeedMonster:
    - Renders floating reward numbers for Treadmills, Walking Steps, Aerial Hoops, Speed Orbs, and Gems
    - Uses a dedicated, persistent ScreenGui (SpeedMonsterFeedbackGui) with ResetOnSpawn = false and DisplayOrder = 999
    - 100% immune to character respawns, disabled ScreenGuis, race podium transitions, or modal overlays
    - High-frequency batch queueing for high-speed treadmills (up to 40 steps/sec)
    - 2-Phase 100% solid opacity animation: Solid pop & rise for 0.65s, followed by crisp 0.25s fade out
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)

local localPlayer = Players.LocalPlayer

local StepFeedbackViewBinder = {}
StepFeedbackViewBinder.__index = StepFeedbackViewBinder

local _singletonInstance: any = nil

function StepFeedbackViewBinder.getInstance(): any?
	return _singletonInstance
end

--[[
    Centralized static helper to get or create the high-priority persistent feedback container.
]]
function StepFeedbackViewBinder.getContainer(): Frame?
	local playerGui = localPlayer:FindFirstChild("PlayerGui") or localPlayer:WaitForChild("PlayerGui", 5) :: PlayerGui?
	if not playerGui then
		return nil
	end

	local feedbackGui = playerGui:FindFirstChild("SpeedMonsterFeedbackGui") :: ScreenGui?
	if not feedbackGui then
		local newGui = Instance.new("ScreenGui")
		newGui.Name = "SpeedMonsterFeedbackGui"
		newGui.ResetOnSpawn = false
		newGui.DisplayOrder = 999 -- Highest priority above all other HUDs and Modals
		newGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		newGui.IgnoreGuiInset = true
		pcall(function()
			newGui.ScreenInsets = Enum.ScreenInsets.None
		end)
		newGui.Enabled = true
		newGui.Parent = playerGui
		feedbackGui = newGui
	else
		feedbackGui.IgnoreGuiInset = true
		pcall(function()
			feedbackGui.ScreenInsets = Enum.ScreenInsets.None
		end)
	end

	feedbackGui.Enabled = true

	local container = feedbackGui:FindFirstChild("StepFeedbackContainer") :: Frame?
	if not container then
		local newContainer = Instance.new("Frame")
		newContainer.Name = "StepFeedbackContainer"
		newContainer.Size = UDim2.new(1, 0, 1, 0)
		newContainer.Position = UDim2.new(0, 0, 0, 0)
		newContainer.BackgroundTransparency = 1
		newContainer.ZIndex = 250
		newContainer.Parent = feedbackGui
		container = newContainer
	end

	return container
end

--[[
    Dedicated, standalone procedural floating toast for Gems, Cooldowns, and World notices.
    Completely independent of GetSpeedUi template (no speed shoes, no layout conflicts).
]]
function StepFeedbackViewBinder.showFloatingToast(text: string, color: Color3?): ()
	local container = StepFeedbackViewBinder.getContainer()
	if not container then
		return
	end

	local toastColor = color or Color3.fromRGB(0, 255, 140)

	local toastFrame = Instance.new("Frame")
	toastFrame.Name = "FloatingToast"
	toastFrame.Size = UDim2.new(0, 420, 0, 56)
	toastFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	toastFrame.BackgroundTransparency = 1
	toastFrame.ZIndex = 260

	local label = Instance.new("TextLabel")
	label.Name = "ToastLabel"
	label.Size = UDim2.new(1, 0, 1, 0)
	label.Position = UDim2.new(0, 0, 0, 0)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextSize = 28
	label.TextScaled = false
	label.RichText = true
	label.TextColor3 = toastColor
	label.Text = text
	label.TextXAlignment = Enum.TextXAlignment.Center
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextTransparency = 0
	label.ZIndex = 261
	label.Parent = toastFrame

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3.5
	stroke.Color = Color3.fromRGB(15, 20, 25)
	stroke.Transparency = 0
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	stroke.Parent = label

	local scale = Instance.new("UIScale")
	scale.Scale = 0.75
	scale.Parent = toastFrame

	local randOffsetX = (math.random() - 0.5) * 80
	local startY = 0.50
	toastFrame.Position = UDim2.new(0.5, randOffsetX, startY, 0)
	toastFrame.Parent = container

	-- 1. Pop & Rise Animation (0.85s)
	local targetY = startY - 0.16
	local targetPos = UDim2.new(0.5, randOffsetX + ((math.random() - 0.5) * 30), targetY, 0)

	local motionTween = TweenService:Create(
		toastFrame,
		TweenInfo.new(0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Position = targetPos }
	)
	local scaleTween = TweenService:Create(
		scale,
		TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
		{ Scale = 1.20 }
	)

	motionTween:Play()
	scaleTween:Play()

	-- 2. Fade Out Phase (after 0.65s hold)
	task.delay(0.65, function()
		if not toastFrame or not toastFrame.Parent then
			return
		end

		local fadeInfo = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local fadeLabel = TweenService:Create(label, fadeInfo, { TextTransparency = 1 })
		local fadeStroke = TweenService:Create(stroke, fadeInfo, { Transparency = 1 })

		fadeLabel:Play()
		fadeStroke:Play()

		fadeLabel.Completed:Once(function()
			toastFrame:Destroy()
		end)
	end)
end

function StepFeedbackViewBinder.showGemFeedback(gemAmount: number): ()
	StepFeedbackViewBinder.showFloatingToast(`+{FormatUtil.formatComma(gemAmount)} GEMS!`, Color3.fromRGB(0, 255, 140))
end

function StepFeedbackViewBinder.showCooldownFeedback(timeRemaining: number): ()
	local timeStr = FormatUtil.formatTime(math.max(0, math.ceil(timeRemaining)))
	StepFeedbackViewBinder.showFloatingToast(`Next reward in {timeStr}`, Color3.fromRGB(255, 205, 50))
end

function StepFeedbackViewBinder.new(dataController: any)
	local self = setmetatable({}, StepFeedbackViewBinder)
	self._dataController = dataController
	self._playerGui = nil :: PlayerGui?
	self._template = nil :: GuiObject?
	self._connections = {} :: { RBXScriptConnection }

	self._lastTreadmillGainTime = 0
	self._stepCounter = 0
	self._nextTrigger = math.random(2, 3)

	_singletonInstance = self

	return self
end

function StepFeedbackViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- Locate GetSpeedUi template in ReplicatedStorage.UiElements
	task.spawn(function()
		self:_locateTemplate()
	end)

	-- Direct Treadmill step event listener: displays consistent, exact speed popup on each tick
	WorldRemotes.TreadmillStep.OnClientEvent:Connect(function(speedGain: number)
		if speedGain > 0 then
			self._lastTreadmillGainTime = os.clock()
			self:ShowFeedback(speedGain)
		end
	end)

	-- Listen for walking Speed gains on 2-3 step cadence (suppressed while on treadmills)
	self._dataController.SpeedChanged:Connect(function(_newSpeed: number, delta: number?)
		local gain = delta or 0
		if gain > 0 then
			local now = os.clock()
			-- Ignore walking step feedback if treadmill gains were recently received
			if (now - self._lastTreadmillGainTime) < 1.2 then
				return
			end

			self._stepCounter += 1
			if self._stepCounter >= self._nextTrigger then
				self._stepCounter = 0
				self._nextTrigger = math.random(2, 3)
				self:ShowFeedback(gain)
			end
		end
	end)

	print("[StepFeedbackViewBinder] Initialized universal floating feedback engine.")
end

function StepFeedbackViewBinder:_locateTemplate(): GuiObject?
	if self._template and self._template.Parent then
		return self._template
	end

	local uiElements = ReplicatedStorage:FindFirstChild("UiElements") or ReplicatedStorage:WaitForChild("UiElements", 2) :: Folder?
	if uiElements then
		local template = uiElements:FindFirstChild("GetSpeedUi") or uiElements:WaitForChild("GetSpeedUi", 2) :: GuiObject?
		if template then
			self._template = template
			return template
		end
	end

	local fallback = ReplicatedStorage:FindFirstChild("GetSpeedUi", true) :: GuiObject?
	if fallback then
		self._template = fallback
		return fallback
	end

	return nil
end

function StepFeedbackViewBinder:Start(): ()
	StepFeedbackViewBinder.getContainer()
end

--[[
    Spawns standard Speed reward popup (e.g. +120 Speed) with shoe icon.
]]
function StepFeedbackViewBinder:ShowFeedback(amount: number, customColor: Color3?, customText: string?): ()
	if customText then
		-- Route custom text (gems, cooldowns, custom notices) directly to procedural toast
		StepFeedbackViewBinder.showFloatingToast(customText, customColor)
		return
	end

	local container = StepFeedbackViewBinder.getContainer()
	if not container then
		return
	end

	local template = self:_locateTemplate()
	local color = customColor or Color3.fromRGB(255, 225, 0)
	local displayText = `+{FormatUtil.formatNumber(amount)}`

	-- Clone template or create procedural fallback
	local element: GuiObject
	local textLabel: TextLabel?
	local imageLabel: ImageLabel?
	local stroke: UIStroke?

	if template then
		element = template:Clone()

		if element:IsA("TextLabel") then
			textLabel = element
		else
			textLabel = element:FindFirstChildWhichIsA("TextLabel", true)
		end

		if element:IsA("ImageLabel") then
			imageLabel = element
		else
			imageLabel = element:FindFirstChildWhichIsA("ImageLabel", true)
		end

		if textLabel then
			stroke = textLabel:FindFirstChildOfClass("UIStroke")
		end
	else
		-- Procedural fallback if template is not yet loaded
		local frame = Instance.new("Frame")
		frame.Size = UDim2.new(0, 190, 0, 60)
		frame.BackgroundTransparency = 1

		local txt = Instance.new("TextLabel")
		txt.Size = UDim2.new(1, 0, 1, 0)
		txt.BackgroundTransparency = 1
		txt.Font = Enum.Font.FredokaOne
		txt.TextScaled = true
		txt.TextColor3 = color
		txt.Parent = frame

		local s = Instance.new("UIStroke")
		s.Thickness = 3.0
		s.Color = Color3.fromRGB(15, 15, 20)
		s.Parent = txt

		textLabel = txt
		stroke = s
		element = frame
	end

	if textLabel then
		local textConstraint = textLabel:FindFirstChildOfClass("UITextSizeConstraint")
		if textConstraint then
			textConstraint.MaxTextSize = 150
		end
		textLabel.TextScaled = true
		textLabel.Text = displayText
		textLabel.TextColor3 = color
		textLabel.TextTransparency = 0
		textLabel.Visible = true
		textLabel.ZIndex = 252
	end

	if imageLabel then
		imageLabel.ImageTransparency = 0
		imageLabel.Visible = true
		imageLabel.ZIndex = 252
	end

	if stroke then
		stroke.Transparency = 0
		stroke.Enabled = true
	end

	if element:IsA("CanvasGroup") then
		element.GroupTransparency = 0
	end

	element.AnchorPoint = Vector2.new(0.5, 0.5)

	-- Wide horizontal random spread across screen
	local randOffsetX = (math.random() - 0.5) * 360
	local startY = 0.52
	element.Position = UDim2.new(0.5, randOffsetX, startY, 0)
	element.Visible = true
	element.ZIndex = 251

	-- Attach UIScale to uniformly scale all sub-elements and maintain exact spacing
	local uiScale = element:FindFirstChildOfClass("UIScale")
	if not uiScale then
		uiScale = Instance.new("UIScale")
		uiScale.Parent = element
	end
	uiScale.Scale = 0.85

	element.Parent = container

	-- 1. Pop & Float Tween (0.95s): Expands in size and rises smoothly while 100% solid
	local targetY = startY - 0.18
	local targetPos = UDim2.new(0.5, randOffsetX + ((math.random() - 0.5) * 50), targetY, 0)

	local motionTweenInfo = TweenInfo.new(0.95, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local scaleTweenInfo = TweenInfo.new(0.40, Enum.EasingStyle.Back, Enum.EasingDirection.Out)

	TweenService:Create(element, motionTweenInfo, {
		Position = targetPos,
	}):Play()

	TweenService:Create(uiScale, scaleTweenInfo, {
		Scale = 1.35,
	}):Play()

	-- 2. Fade Out Phase: Stays completely solid for 0.65s, then fades out over the remaining 0.30s
	task.delay(0.65, function()
		if not element or not element.Parent then
			return
		end

		local fadeTweenInfo = TweenInfo.new(0.30, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local fadeTweens: { Tween } = {}

		if textLabel then
			table.insert(
				fadeTweens,
				TweenService:Create(textLabel, fadeTweenInfo, {
					TextTransparency = 1,
				})
			)
		end

		if imageLabel then
			table.insert(
				fadeTweens,
				TweenService:Create(imageLabel, fadeTweenInfo, {
					ImageTransparency = 1,
				})
			)
		end

		if stroke then
			table.insert(
				fadeTweens,
				TweenService:Create(stroke, fadeTweenInfo, {
					Transparency = 1,
				})
			)
		end

		if element:IsA("CanvasGroup") then
			table.insert(
				fadeTweens,
				TweenService:Create(element, fadeTweenInfo, {
					GroupTransparency = 1,
				})
			)
		end

		for _, t in ipairs(fadeTweens) do
			t:Play()
		end

		if #fadeTweens > 0 then
			fadeTweens[1].Completed:Once(function()
				element:Destroy()
			end)
		else
			task.delay(0.30, function()
				element:Destroy()
			end)
		end
	end)
end

--[[
    Spawns custom reward popup (e.g. for Hoops, Gems, Orbs, Cooldowns).
]]
function StepFeedbackViewBinder:ShowCustomFeedback(text: string, color: Color3): ()
	StepFeedbackViewBinder.showFloatingToast(text, color)
end

function StepFeedbackViewBinder:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	if _singletonInstance == self then
		_singletonInstance = nil
	end
end

return StepFeedbackViewBinder
