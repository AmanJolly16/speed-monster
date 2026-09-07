--!strict
--[[
    WheelViewBinder.luau
    Authoritative Fortune Wheel UI controller for Studio Static Image Wheel:
    - Full-Screen GUI Isolation: Disables all other ScreenGuis when the wheel opens, and re-enables them when closed via the exit button.
    - Sibling Exit Button Binding: Closes wheel modal and restores all ScreenGuis upon clicking.
    - Silent Continuous Idle Slow Spin (~14 deg/sec): Wheel drifts smoothly without any needle shake or tick sound.
    - Massive Fast Spin Physics with Dynamic Ticker & SFX: High-speed rotation with cubic deceleration, needle spring ticks, and boundary click SFX.
    - Exact 6-sector landing math (0°, 60°, 120°, 180°, 240°, 300°) matching the Studio Wheel Image:
      * 0° (Top / 12 o'clock): +OP AURA
      * 60° (2 o'clock): +5K SPEED
      * 120° (4 o'clock): +1 REBIRTH
      * 180° (6 o'clock): +1K GEMS
      * 240° (8 o'clock): +500 SPEED
      * 300° (10 o'clock): +35K GEMS
    - Automatic server reward payouts (Full Rebirth with speed reset, Auras, Speed, Gems) and victory celebrations.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local MonetizationConfig = require(ReplicatedStorage.Shared.Config.MonetizationConfig)
local NotificationBadgeUtil = require(script.Parent.NotificationBadgeUtil)

local localPlayer = Players.LocalPlayer

type WheelPrize = MonetizationConfig.WheelPrize

local WheelViewBinder = {}
WheelViewBinder.__index = WheelViewBinder

function WheelViewBinder.new(dataController: any, wheelController: any)
	local self = setmetatable({}, WheelViewBinder)
	self._dataController = dataController
	self._wheelController = wheelController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- UI References
	self._openButton = nil :: GuiButton?
	self._openButtonConn = nil :: RBXScriptConnection?
	self._wheelGui = nil :: ScreenGui?
	self._modalFrame = nil :: GuiObject?
	self._wheelImage = nil :: GuiObject?
	self._wheelPointer = nil :: GuiObject?
	self._spinButton = nil :: GuiButton?
	self._spinBtnConn = nil :: RBXScriptConnection?
	self._exitButton = nil :: GuiButton?
	self._exitBtnConn = nil :: RBXScriptConnection?
	self._spinsCountLabel = nil :: TextLabel?
	self._cooldownLabel = nil :: TextLabel?
	self._badge = nil :: GuiObject?

	-- Full-screen isolation cache & active watchers
	self._disabledGuis = {} :: { ScreenGui }
	self._isolationConns = {} :: { RBXScriptConnection }

	-- Modal & Interaction State
	self._isOpen = false
	self._isSpinning = false
	self._currentWheelRotation = 0
	self._lastTickSector = -1

	return self
end

function WheelViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
	self._isOpen = false

	-- Dynamic rebinding on UI reconstruction / respawn
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			if
				descendant.Name == "FortuneButton"
				or descendant.Name == "RightBar"
				or descendant.Name == "RightPanel"
				or descendant.Name == "Wheel"
				or descendant.Name == "WheelImage"
				or descendant.Name == "WheelPointer"
				or descendant.Name == "SpinButton"
				or descendant.Name == "ExitButton"
			then
				task.defer(function()
					self:_bindUI()
					self:_updateControls()
				end)
			end
		end)
	)

	if self._dataController then
		self._dataController.DataChanged:Connect(function()
			self:_updateControls()
		end)
		self._dataController.ProfileLoaded:Connect(function()
			self:_updateControls()
		end)
	end
end

function WheelViewBinder:Start(): ()
	self._isOpen = false
	self:_bindUI()
	self:_updateControls()

	-- 1. Initial State: Enforce closed modal and hidden Wheel ScreenGui on load
	if self._modalFrame then
		self._modalFrame.Visible = false
	end
	if self._wheelGui then
		self._wheelGui.Enabled = false
	end

	-- 2. RenderStepped Animation Loop (Continuous SILENT Idle Slow Spin)
	table.insert(
		self._connections,
		RunService.RenderStepped:Connect(function(dt: number)
			if not self._wheelImage or not self._wheelImage:IsDescendantOf(Workspace.Parent) then
				return
			end

			local isVisible = self._isOpen or (self._wheelGui and self._wheelGui.Enabled) or (self._modalFrame and self._modalFrame.Visible)

			-- Silent idle drift (No needle shake, No tick sound during idle)
			if isVisible and not self._isSpinning then
				self._currentWheelRotation += dt * 14 -- Gentle 14 deg/sec idle drift
				self._wheelImage.Rotation = self._currentWheelRotation
				if self._wheelPointer then
					self._wheelPointer.Rotation = 0
				end
			end
		end)
	)

	-- 3. Live Countdown / Spin Status Loop
	task.spawn(function()
		while true do
			task.wait(1.0)
			if not self._isSpinning then
				self:_updateControls()
			end
		end
	end)
end

--[[
    Discovers and binds to Studio Wheel ScreenGui, WheelImage, WheelPointer, SpinButton, ExitButton, and FortuneButton.
]]
function WheelViewBinder:_bindUI(): ()
	local playerGui = self._playerGui or localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- 1. Find Studio Wheel ScreenGui
	local wheelGui = playerGui:FindFirstChild("Wheel") :: ScreenGui?
	if not wheelGui then
		for _, gui in playerGui:GetChildren() do
			if gui:IsA("ScreenGui") and (gui.Name == "Wheel" or gui.Name == "WheelGui" or gui.Name == "FortuneWheel" or gui.Name == "SpinWheel") then
				wheelGui = gui
				break
			end
		end
	end

	if wheelGui then
		self._wheelGui = wheelGui
		wheelGui.ResetOnSpawn = false
		wheelGui.DisplayOrder = 200

		-- Master modal frame: Frame -> Frame (or top-level container)
		local outerFrame = wheelGui:FindFirstChildOfClass("Frame") or wheelGui:FindFirstChild("Frame")
		local innerFrame = outerFrame and (outerFrame:FindFirstChildOfClass("Frame") or outerFrame:FindFirstChild("Frame")) or outerFrame

		local targetModal = outerFrame or wheelGui:FindFirstChildWhichIsA("GuiObject", true)
		if targetModal and targetModal:IsA("GuiObject") then
			self._modalFrame = targetModal
		end

		-- Enforce closed state unless explicitly opened
		if not self._isOpen then
			wheelGui.Enabled = false
			if targetModal and targetModal:IsA("GuiObject") then
				targetModal.Visible = false
			end
		end

		-- WheelImage (The rotating wheel disc)
		local wheelImg = wheelGui:FindFirstChild("WheelImage", true) :: GuiObject?
			or wheelGui:FindFirstChild("Wheel", true) :: GuiObject?
			or wheelGui:FindFirstChild("WheelDisc", true) :: GuiObject?

		if wheelImg and wheelImg:IsA("GuiObject") then
			self._wheelImage = wheelImg
			if not self._isSpinning then
				self._currentWheelRotation = wheelImg.Rotation
			end
		end

		-- WheelPointer (Top needle)
		local wheelPtr = wheelGui:FindFirstChild("WheelPointer", true) :: GuiObject?
			or wheelGui:FindFirstChild("Pointer", true) :: GuiObject?
			or wheelGui:FindFirstChild("Needle", true) :: GuiObject?
			or wheelGui:FindFirstChild("PointerNeedle", true) :: GuiObject?

		if wheelPtr and wheelPtr:IsA("GuiObject") then
			self._wheelPointer = wheelPtr
		end

		-- SpinButton
		local spinBtn = wheelGui:FindFirstChild("SpinButton", true) :: GuiButton?
			or wheelGui:FindFirstChild("Spin", true) :: GuiButton?

		if spinBtn and spinBtn:IsA("GuiButton") and self._spinButton ~= spinBtn then
			self._spinButton = spinBtn
			if self._spinBtnConn then
				self._spinBtnConn:Disconnect()
			end
			self._spinBtnConn = spinBtn.Activated:Connect(function()
				self:_onSpinClicked()
			end)
		end

		-- ExitButton inside Wheel -> Frame -> Frame
		local exitBtn = wheelGui:FindFirstChild("ExitButton", true) :: GuiButton?
		if not exitBtn and wheelImg and wheelImg.Parent then
			exitBtn = wheelImg.Parent:FindFirstChild("ExitButton") :: GuiButton?
				or wheelImg.Parent:FindFirstChild("CloseButton") :: GuiButton?
		end

		if not exitBtn then
			for _, desc in wheelGui:GetDescendants() do
				if desc:IsA("GuiButton") and desc ~= spinBtn then
					local lowerName = desc.Name:lower()
					local isCloseName = lowerName == "exitbutton"
						or lowerName == "exit"
						or lowerName == "closebutton"
						or lowerName == "close"
						or lowerName == "x"
						or lowerName == "xbutton"

					local isCloseText = (desc:IsA("TextButton") and (desc.Text == "X" or desc.Text == "x"))
					if isCloseName or isCloseText then
						exitBtn = desc
						break
					end
				end
			end
		end

		if exitBtn and exitBtn:IsA("GuiButton") and self._exitButton ~= exitBtn then
			self._exitButton = exitBtn
			if self._exitBtnConn then
				self._exitBtnConn:Disconnect()
			end
			self._exitBtnConn = exitBtn.Activated:Connect(function()
				self:_closeModal()
			end)
		end

		-- Optional Labels (Spins Count & Cooldown)
		for _, desc in wheelGui:GetDescendants() do
			if desc:IsA("TextLabel") then
				local lowerName = desc.Name:lower()
				if string.find(lowerName, "spin") and string.find(lowerName, "count") then
					self._spinsCountLabel = desc
				elseif string.find(lowerName, "cooldown") or string.find(lowerName, "timer") or string.find(lowerName, "time") then
					self._cooldownLabel = desc
				end
			end
		end
	end

	-- 2. Bind to HUD RightPanel -> RightBar -> FortuneButton
	self:_bindHUDButton()
end

--[[
    Binds the FortuneButton in RightPanel -> RightBar and hooks the notification badge (!).
]]
function WheelViewBinder:_bindHUDButton(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	local targetBtn: GuiButton? = nil

	-- 1. Search in RightPanel -> RightBar -> FortuneButton
	local rightPanel = playerGui:FindFirstChild("RightPanel", true)
	if rightPanel then
		local rightBar = rightPanel:FindFirstChild("RightBar", true) or rightPanel
		local fortuneBtn = rightBar:FindFirstChild("FortuneButton", true)
			or rightBar:FindFirstChild("WheelButton", true)
			or rightBar:FindFirstChild("SpinButton", true)
		if fortuneBtn and fortuneBtn:IsA("GuiButton") then
			targetBtn = fortuneBtn
		else
			for _, desc in rightPanel:GetDescendants() do
				if
					desc:IsA("GuiButton")
					and (
						string.find(desc.Name:lower(), "fortune")
						or string.find(desc.Name:lower(), "wheel")
						or string.find(desc.Name:lower(), "spin")
					)
				then
					targetBtn = desc
					break
				end
			end
		end
	end

	-- 2. Fallback search anywhere in PlayerGui
	if not targetBtn then
		local anyFortune = playerGui:FindFirstChild("FortuneButton", true)
		if anyFortune and anyFortune:IsA("GuiButton") then
			targetBtn = anyFortune
		end
	end

	if not targetBtn then
		return
	end

	if self._openButton ~= targetBtn then
		self._openButton = targetBtn

		if self._openButtonConn then
			self._openButtonConn:Disconnect()
		end

		self._openButtonConn = targetBtn.Activated:Connect(function()
			if self._isOpen then
				self:_closeModal()
			else
				self:_openModal()
			end
		end)
	end

	-- Bind notification badge (!)
	self._badge = NotificationBadgeUtil.findBadge(targetBtn, "Fortune")
end

--[[
    Opens the Fortune Wheel and isolates the screen by disabling all other ScreenGuis.
    Actively intercepts and suppresses any background events from re-enabling other ScreenGuis.
]]
function WheelViewBinder:_openModal(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	self._isOpen = true

	-- Disconnect any old isolation listeners
	for _, conn in ipairs(self._isolationConns) do
		conn:Disconnect()
	end
	table.clear(self._isolationConns)

	-- 1. Disable all other ScreenGuis on the player and actively prevent re-enabling
	table.clear(self._disabledGuis)
	local function isolateGui(gui: Instance)
		if gui:IsA("ScreenGui") and gui ~= self._wheelGui and gui.Name ~= "SpeedMonsterFeedbackGui" then
			if gui.Enabled == true then
				if not table.find(self._disabledGuis, gui) then
					table.insert(self._disabledGuis, gui)
				end
				gui.Enabled = false
			end

			-- Intercept any other script/event attempting to set gui.Enabled = true while Wheel is open
			local conn = gui:GetPropertyChangedSignal("Enabled"):Connect(function()
				if self._isOpen and gui.Enabled == true then
					if not table.find(self._disabledGuis, gui) then
						table.insert(self._disabledGuis, gui)
					end
					gui.Enabled = false
				end
			end)
			table.insert(self._isolationConns, conn)
		end
	end

	for _, gui in ipairs(playerGui:GetChildren()) do
		isolateGui(gui)
	end

	-- Watch for dynamically created ScreenGuis while modal is open
	table.insert(
		self._isolationConns,
		playerGui.ChildAdded:Connect(function(child)
			if self._isOpen and child:IsA("ScreenGui") then
				isolateGui(child)
			end
		end)
	)

	-- 2. Enable Wheel ScreenGui & make modal frame visible
	if self._wheelGui then
		self._wheelGui.Enabled = true
	end
	if self._modalFrame then
		self._modalFrame.Visible = true
	end

	self:_updateControls()
	SoundUtil.playSound("ClickOnUi")
end

--[[
    Closes the Fortune Wheel and re-enables all previously disabled ScreenGuis.
]]
function WheelViewBinder:_closeModal(): ()
	if self._isSpinning then
		return
	end

	self._isOpen = false

	-- Disconnect active isolation watchers
	for _, conn in ipairs(self._isolationConns) do
		conn:Disconnect()
	end
	table.clear(self._isolationConns)

	if self._modalFrame then
		self._modalFrame.Visible = false
	end
	if self._wheelGui then
		self._wheelGui.Enabled = false
	end

	-- Restore all other ScreenGuis
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	for _, gui in ipairs(self._disabledGuis) do
		if gui and gui.Parent == playerGui then
			gui.Enabled = true
		end
	end
	table.clear(self._disabledGuis)

	SoundUtil.playSound("ClickOnUi")
end

--[[
    Performs dynamic spring-tilt needle kick animation & tick SFX during massive spin.
]]
function WheelViewBinder:_animateNeedleTick(): ()
	SoundUtil.playSound("ClickOnUi", 0.45)

	if self._wheelPointer then
		self._wheelPointer.Rotation = -14
		TweenService:Create(self._wheelPointer, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Rotation = 0,
		}):Play()
	end
end

function WheelViewBinder:_updateControls(): ()
	if not self._wheelController then
		return
	end

	local isFree = self._wheelController:IsFreeSpinReady()
	local timeLeft = self._wheelController:GetTimeUntilFreeSpin()
	local paidSpins = self._wheelController:GetAvailablePaidSpins()
	local totalAvailableSpins = (if isFree then 1 else 0) + paidSpins

	-- Update the "!" badge on FortuneButton
	if not self._badge or not self._badge.Parent then
		self._badge = NotificationBadgeUtil.findBadge(self._openButton, "Fortune")
	end
	NotificationBadgeUtil.update(self._badge, totalAvailableSpins > 0)

	if self._spinsCountLabel then
		self._spinsCountLabel.Text = `You have: <font color="#f39c12"><b>{totalAvailableSpins} Spins</b></font>`
	end

	if self._isSpinning then
		return
	end

	if self._cooldownLabel then
		if totalAvailableSpins > 0 then
			self._cooldownLabel.Text = "Free Spin Ready!"
			self._cooldownLabel.TextColor3 = Color3.fromRGB(85, 230, 25)
		else
			self._cooldownLabel.Text = `Next Free Spin: {FormatUtil.formatTime(timeLeft)}`
			self._cooldownLabel.TextColor3 = Color3.fromRGB(255, 220, 100)
		end
	end
end

function WheelViewBinder:_onSpinClicked(): ()
	if self._isSpinning then
		return
	end

	local isFree = self._wheelController and self._wheelController:IsFreeSpinReady() or false
	local paidSpins = self._wheelController and self._wheelController:GetAvailablePaidSpins() or 0

	if not isFree and paidSpins <= 0 then
		SoundUtil.playSound("ClickOnUi")
		return
	end

	self._isSpinning = true
	SoundUtil.playSound("ClickOnUi")

	local success, message, wonPrize, slotIndex = self._wheelController:SpinWheel()
	if not success or not wonPrize then
		self._isSpinning = false
		self:_updateControls()
		return
	end

	self:_executeWheelSpin(wonPrize)
end

--[[
    Executes high-speed massive spin and realistic cubic deceleration to the exact prize sector.
    Activates dynamic needle ticking and SFX during the spin.
]]
function WheelViewBinder:_executeWheelSpin(wonPrize: WheelPrize): ()
	if not self._wheelImage then
		self._isSpinning = false
		self:_updateControls()
		return
	end

	local targetSliceAngle = wonPrize.Angle -- 0, 60, 120, 180, 240, 300
	local targetStopAngle = (360 - targetSliceAngle) % 360
	local jitter = (math.random() - 0.5) * 26 -- Safe +/- 13 deg jitter inside the 60 deg wedge
	local desiredFinalAngle = (targetStopAngle + jitter) % 360

	local numSpins = 6
	local currentRotation = self._wheelImage.Rotation
	local currentModulo = currentRotation % 360
	local deltaAngle = ((desiredFinalAngle - currentModulo) % 360)
	if deltaAngle < 0 then
		deltaAngle += 360
	end

	local totalTargetRotation = currentRotation + (numSpins * 360) + deltaAngle
	local spinDuration = 4.8

	-- Hook ticker listener only during active spin
	self._lastTickSector = math.floor((currentRotation + 30) / 60)
	local spinTickerConn: RBXScriptConnection? = nil
	spinTickerConn = RunService.RenderStepped:Connect(function()
		if not self._wheelImage then
			return
		end
		local rot = self._wheelImage.Rotation
		local sectorIndex = math.floor((rot + 30) / 60)
		if sectorIndex ~= self._lastTickSector then
			self._lastTickSector = sectorIndex
			self:_animateNeedleTick()
		end
	end)

	local spinTween = TweenService:Create(
		self._wheelImage,
		TweenInfo.new(spinDuration, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out),
		{ Rotation = totalTargetRotation }
	)

	spinTween:Play()
	spinTween.Completed:Once(function()
		if spinTickerConn then
			spinTickerConn:Disconnect()
		end

		self._currentWheelRotation = totalTargetRotation
		if self._wheelPointer then
			self._wheelPointer.Rotation = 0
		end

		self:_celebrateWin(wonPrize)
		self:_updateControls()

		task.delay(1.5, function()
			self._isSpinning = false
		end)
	end)
end

--[[
    Displays winning celebration banner, plays audio fanfare, and claims the prize on the server.
]]
function WheelViewBinder:_celebrateWin(prize: WheelPrize): ()
	if self._wheelController then
		self._wheelController:ClaimPrize(prize)
	end

	SoundUtil.playSound("ClaimingHoop", 1.0)

	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	local feedbackGui = playerGui:FindFirstChild("SpeedMonsterFeedbackGui") :: ScreenGui?
	if not feedbackGui then
		return
	end

	local container = feedbackGui:FindFirstChild("StepFeedbackContainer") :: Frame?
	if not container then
		return
	end

	local banner = Instance.new("Frame")
	banner.Name = "WinBanner"
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Position = UDim2.new(0.5, 0, 0.42, 0)
	banner.Size = UDim2.new(0, 320, 0, 90)
	banner.BackgroundColor3 = Color3.fromRGB(20, 20, 32)
	banner.ZIndex = 260
	banner.Parent = container

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 20)
	corner.Parent = banner

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 4
	stroke.Color = prize.PrimaryColor
	stroke.Parent = banner

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Size = UDim2.new(1, 0, 0, 30)
	titleLabel.Position = UDim2.new(0, 0, 0, 10)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Enum.Font.FredokaOne
	titleLabel.Text = "🎉 YOU WON!"
	titleLabel.TextScaled = true
	titleLabel.TextColor3 = Color3.fromRGB(255, 215, 0)
	titleLabel.ZIndex = 261
	titleLabel.Parent = banner

	local prizeLabel = Instance.new("TextLabel")
	prizeLabel.Size = UDim2.new(1, 0, 0, 36)
	prizeLabel.Position = UDim2.new(0, 0, 0, 44)
	prizeLabel.BackgroundTransparency = 1
	prizeLabel.Font = Enum.Font.FredokaOne
	prizeLabel.Text = `{prize.Icon} {prize.DisplayName}`
	prizeLabel.TextScaled = true
	prizeLabel.TextColor3 = prize.PrimaryColor
	prizeLabel.ZIndex = 261
	prizeLabel.Parent = banner

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 0.2
	uiScale.Parent = banner

	TweenService:Create(uiScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1.25,
	}):Play()

	task.delay(2.5, function()
		if not banner or not banner.Parent then
			return
		end
		local fadeTween = TweenService:Create(banner, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			BackgroundTransparency = 1,
		})
		TweenService:Create(stroke, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 }):Play()
		TweenService:Create(titleLabel, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1 }):Play()
		TweenService:Create(prizeLabel, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1 }):Play()

		fadeTween:Play()
		fadeTween.Completed:Once(function()
			banner:Destroy()
		end)
	end)
end

function WheelViewBinder:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	if self._spinBtnConn then
		self._spinBtnConn:Disconnect()
	end
	if self._exitBtnConn then
		self._exitBtnConn:Disconnect()
	end
	if self._openButtonConn then
		self._openButtonConn:Disconnect()
	end
end

return WheelViewBinder
