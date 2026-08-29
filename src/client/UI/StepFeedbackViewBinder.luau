--!strict
--[[
    StepFeedbackViewBinder.luau
    Spawns and animates the GetSpeedUi element from ReplicatedStorage.UiElements
    on every 2-3 steps randomly with a wide horizontal spread across the screen.
    Guarantees 100% solid opacity during the pop/float animation, and only fades out
    at the very end of its lifespan.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)

local localPlayer = Players.LocalPlayer

local StepFeedbackViewBinder = {}
StepFeedbackViewBinder.__index = StepFeedbackViewBinder

function StepFeedbackViewBinder.new(dataController: any)
	local self = setmetatable({}, StepFeedbackViewBinder)
	self._dataController = dataController
	self._playerGui = nil :: PlayerGui?
	self._screenGui = nil :: ScreenGui?
	self._container = nil :: Frame?
	self._template = nil :: GuiObject?
	self._connections = {} :: { RBXScriptConnection }
	self._stepCounter = 0
	self._nextTrigger = math.random(2, 3)

	return self
end

function StepFeedbackViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- Locate GetSpeedUi template in ReplicatedStorage.UiElements
	task.spawn(function()
		local uiElements = ReplicatedStorage:FindFirstChild("UiElements") or ReplicatedStorage:WaitForChild("UiElements", 5) :: Folder?
		if uiElements then
			local template = uiElements:FindFirstChild("GetSpeedUi") or uiElements:WaitForChild("GetSpeedUi", 5) :: GuiObject?
			self._template = template
		end
	end)

	-- Listen for Speed gains on 2-3 step cadence
	self._dataController.SpeedChanged:Connect(function(newSpeed: number, delta: number?)
		local gain = delta or 0
		if gain > 0 then
			self._stepCounter += 1
			if self._stepCounter >= self._nextTrigger then
				self._stepCounter = 0
				self._nextTrigger = math.random(2, 3)
				self:ShowFeedback(gain)
			end
		end
	end)
end

function StepFeedbackViewBinder:Start(): ()
	self:_ensureContainer()
end

function StepFeedbackViewBinder:_ensureContainer(): ()
	if not self._playerGui then
		return
	end

	local screenGui = (self._playerGui:FindFirstChild("ScreenGui") or self._playerGui:FindFirstChildOfClass("ScreenGui")) :: ScreenGui?
	self._screenGui = screenGui

	if screenGui and not self._container then
		local container = screenGui:FindFirstChild("StepFeedbackContainer") :: Frame?
		if not container then
			container = Instance.new("Frame")
			container.Name = "StepFeedbackContainer"
			container.Size = UDim2.new(1, 0, 1, 0)
			container.Position = UDim2.new(0, 0, 0, 0)
			container.BackgroundTransparency = 1
			container.ZIndex = 150
			container.Parent = screenGui
		end
		self._container = container
	end
end

function StepFeedbackViewBinder:ShowFeedback(amount: number): ()
	self:_ensureContainer()
	if not self._container then
		return
	end

	-- Clone template or create procedural fallback
	local element: GuiObject
	local textLabel: TextLabel?
	local imageLabel: ImageLabel?
	local stroke: UIStroke?

	if self._template then
		element = self._template:Clone()
		textLabel = element:FindFirstChild("TextLabel", true) :: TextLabel?
		imageLabel = element:FindFirstChild("ImageLabel", true) :: ImageLabel?
		if textLabel then
			stroke = textLabel:FindFirstChildOfClass("UIStroke")
		end
	else
		-- Fallback if template is still loading
		local frame = Instance.new("Frame")
		frame.Size = UDim2.new(0, 180, 0, 60)
		frame.BackgroundTransparency = 1

		local txt = Instance.new("TextLabel")
		txt.Size = UDim2.new(1, 0, 1, 0)
		txt.BackgroundTransparency = 1
		txt.Font = Enum.Font.FredokaOne
		txt.TextScaled = true
		txt.TextColor3 = Color3.fromRGB(255, 220, 0)
		txt.Parent = frame

		local s = Instance.new("UIStroke")
		s.Thickness = 3.0
		s.Color = Color3.fromRGB(15, 15, 20)
		s.Parent = txt

		textLabel = txt
		stroke = s
		element = frame
	end

	-- Explicitly enforce 100% solid opacity on spawn
	if textLabel then
		local textConstraint = textLabel:FindFirstChildOfClass("UITextSizeConstraint")
		if textConstraint then
			textConstraint.MaxTextSize = 150
		end
		textLabel.TextScaled = true
		textLabel.Text = `+{FormatUtil.formatNumber(amount)}`
		textLabel.TextTransparency = 0
	end

	if imageLabel then
		imageLabel.ImageTransparency = 0
	end

	if stroke then
		stroke.Transparency = 0
	end

	element.AnchorPoint = Vector2.new(0.5, 0.5)

	-- Wide horizontal random spread across screen
	local randOffsetX = (math.random() - 0.5) * 360
	local startY = 0.52
	element.Position = UDim2.new(0.5, randOffsetX, startY, 0)
	element.Visible = true

	-- Attach UIScale to uniformly scale all sub-elements and maintain exact spacing
	local uiScale = element:FindFirstChildOfClass("UIScale")
	if not uiScale then
		uiScale = Instance.new("UIScale")
		uiScale.Parent = element
	end
	uiScale.Scale = 0.85

	element.Parent = self._container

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

	-- 2. Fade Out Phase: Stays completely solid for 0.60s, then fades out over the remaining 0.35s
	task.delay(0.60, function()
		if not element.Parent then
			return
		end

		local fadeTweenInfo = TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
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

		for _, t in ipairs(fadeTweens) do
			t:Play()
		end

		if #fadeTweens > 0 then
			fadeTweens[1].Completed:Once(function()
				element:Destroy()
			end)
		else
			task.delay(0.35, function()
				element:Destroy()
			end)
		end
	end)
end

function StepFeedbackViewBinder:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	if self._container then
		self._container:Destroy()
	end
end

return StepFeedbackViewBinder
