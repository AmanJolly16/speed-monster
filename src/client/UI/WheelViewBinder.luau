--!strict
--[[
    WheelViewBinder.luau
    Authoritative Fortune Wheel UI controller precisely matching the reference design:
    - Binds to RightPanel -> RightBar -> FortuneButton with dynamic notification badge (!)
    - Fully Responsive across Mobile, Tablet, and Desktop with dynamic UIScale and safe-area scaling
    - Enlarged 390px Wheel Disc with 100% Smooth Straight-Line Pie Sector Boundaries (Zero Jagged Steps)
    - 6 Distinct Solid Vibrant Pie Sectors:
      * Sector 1 (0° / Top): Light Sky Blue (#3498db) -> +5K STEPS
      * Sector 2 (60° / Top-Right): Crimson Red (#e74c3c) -> OP AURA
      * Sector 3 (120° / Bottom-Right): Royal Blue (#2980b9) -> +1K GEMS
      * Sector 4 (180° / Bottom): Medium Blue (#1e82be) -> +500 STEPS
      * Sector 5 (240° / Bottom-Left): Vibrant Golden Yellow (#f1c40f) -> +35K GEMS
      * Sector 6 (300° / Top-Left): Purple (#9b59b6) -> +5K GEMS
    - 3 heavy full-diameter black spoke divider lines (30°, 90°, 150°) creating crisp straight borders
    - Symmetrically centered upright icons & bold reward text labels
    - 3D Faceted Red Diamond pointer needle pointing down at top rim
    - Square red [X] close button with thick black stroke attached to top-right of wheel
    - Exact horizontal button row: [🔥 BUY] [SPIN] [BUY SPINS] [🎁]
    - RichText spin counter: "You have: X Spins", live cooldown status, and group subtext
    - Realistic angular cubic deceleration physics & needle ticking
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local MonetizationConfig = require(ReplicatedStorage.Shared.Config.MonetizationConfig)
local ModalUtil = require(script.Parent.ModalUtil)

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
	self._modalFrame = nil :: GuiObject?
	self._exitButton = nil :: GuiButton?
	self._wheelDisc = nil :: CanvasGroup?
	self._needle = nil :: GuiObject?
	self._spinButton = nil :: GuiButton?
	self._buySpinsButton = nil :: GuiButton?
	self._giftButton = nil :: GuiButton?
	self._spinsCountLabel = nil :: TextLabel?
	self._cooldownLabel = nil :: TextLabel?
	self._badge = nil :: GuiObject?
	self._responsiveScale = nil :: UIScale?

	self._isSpinning = false
	self._currentWheelRotation = 0
	self._lastTickAngle = 0

	return self
end

function WheelViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- Dynamic rebinding on UI reconstruction / respawn
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			if descendant.Name == "FortuneButton" or descendant.Name == "RightBar" or descendant.Name == "RightPanel" then
				task.defer(function()
					self:_bindHUDButton()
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
	self:_buildUI()
	self:_bindHUDButton()
	self:_updateControls()

	-- Live countdown loop
	task.spawn(function()
		while true do
			task.wait(1.0)
			if not self._isSpinning then
				self:_updateControls()
			end
		end
	end)
end

function WheelViewBinder:_buildUI(): ()
	local playerGui = self._playerGui or localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	local mainGui = playerGui:FindFirstChild("MainScreenGui")
		or playerGui:FindFirstChild("HUDGui")
		or playerGui:FindFirstChild("MainGui") :: ScreenGui?

	if not mainGui then
		local newGui = Instance.new("ScreenGui")
		newGui.Name = "MainScreenGui"
		newGui.ResetOnSpawn = false
		newGui.DisplayOrder = 10
		newGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		newGui.Parent = playerGui
		mainGui = newGui
	end

	self:_bindHUDButton()
	self:_buildModalDialog(mainGui)
end

--[[
    Finds and binds the official FortuneButton in RightPanel -> RightBar,
    and attaches the notification badge (!).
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
				if desc:IsA("GuiButton") and (string.find(desc.Name:lower(), "fortune") or string.find(desc.Name:lower(), "wheel") or string.find(desc.Name:lower(), "spin")) then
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
			if self._modalFrame then
				ModalUtil.toggle(self._modalFrame)
				self:_updateControls()
			end
		end)
	end

	-- Attach Notification Badge (!) to FortuneButton
	local badge = targetBtn:FindFirstChild("NotificationBadge") :: Frame?
	if not badge then
		badge = Instance.new("Frame")
		badge.Name = "NotificationBadge"
		badge.AnchorPoint = Vector2.new(1, 0)
		badge.Position = UDim2.new(1, 4, 0, -4)
		badge.Size = UDim2.new(0, 22, 0, 22)
		badge.BackgroundColor3 = Color3.fromRGB(235, 59, 90) -- Vibrant Red
		badge.ZIndex = math.max(targetBtn.ZIndex + 5, 60)
		badge.Visible = false
		badge.Parent = targetBtn

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = badge

		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 2
		stroke.Color = Color3.fromRGB(255, 255, 255)
		stroke.Parent = badge

		local textLabel = Instance.new("TextLabel")
		textLabel.Name = "Exclamation"
		textLabel.Size = UDim2.new(1, 0, 1, 0)
		textLabel.BackgroundTransparency = 1
		textLabel.Font = Enum.Font.FredokaOne
		textLabel.Text = "!"
		textLabel.TextScaled = true
		textLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
		textLabel.ZIndex = badge.ZIndex + 1
		textLabel.Parent = badge
	end

	self._badge = badge
end

function WheelViewBinder:_buildModalDialog(mainGui: ScreenGui): ()
	local existingModal = mainGui:FindFirstChild("FortuneModal", true)
		or mainGui:FindFirstChild("WheelModal", true)
		or mainGui:FindFirstChild("SpinModal", true) :: GuiObject?

	if existingModal then
		existingModal:Destroy()
	end

	-- Master Transparent Floating Modal Container (Centered between top HUD and bottom XP bar)
	local modal = Instance.new("Frame")
	modal.Name = "FortuneModal"
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.new(0.5, 0, 0.48, 0)
	modal.Size = UDim2.new(0, 520, 0, 570)
	modal.BackgroundTransparency = 1
	modal.Visible = false
	modal.ZIndex = 120
	modal.Parent = mainGui

	-- Dynamic Responsive Scaling: Adjusts automatically for phones, tablets, and large monitors
	local uiScale = Instance.new("UIScale")
	uiScale.Name = "ResponsiveScale"
	uiScale.Parent = modal
	self._responsiveScale = uiScale

	local function updateScale()
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local viewport = camera.ViewportSize
		local referenceHeight = 720
		local referenceWidth = 540

		local scaleH = viewport.Y / referenceHeight
		local scaleW = viewport.X / referenceWidth

		-- Scale down on small mobile screens, clamp within safe readable bounds
		local finalScale = math.clamp(math.min(scaleH, scaleW), 0.52, 1.15)
		uiScale.Scale = finalScale
	end

	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end
	updateScale()

	-- Enlarged Circular Wheel Viewport Container (390px diameter)
	local wheelFrame = Instance.new("Frame")
	wheelFrame.Name = "WheelContainer"
	wheelFrame.AnchorPoint = Vector2.new(0.5, 0)
	wheelFrame.Position = UDim2.new(0.5, 0, 0, 10)
	wheelFrame.Size = UDim2.new(0, 390, 0, 390)
	wheelFrame.BackgroundTransparency = 1
	wheelFrame.ZIndex = 122
	wheelFrame.Parent = modal

	local aspectConstraint = Instance.new("UIAspectRatioConstraint")
	aspectConstraint.AspectRatio = 1.0
	aspectConstraint.DominantAxis = Enum.DominantAxis.Width
	aspectConstraint.Parent = wheelFrame

	-- Solid Black Outer Ring Border
	local outerBorder = Instance.new("Frame")
	outerBorder.Name = "OuterRingBorder"
	outerBorder.AnchorPoint = Vector2.new(0.5, 0.5)
	outerBorder.Position = UDim2.new(0.5, 0, 0.5, 0)
	outerBorder.Size = UDim2.new(1, 10, 1, 10)
	outerBorder.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
	outerBorder.ZIndex = 121
	outerBorder.Parent = wheelFrame

	local outerCorner = Instance.new("UICorner")
	outerCorner.CornerRadius = UDim.new(1, 0)
	outerCorner.Parent = outerBorder

	local outerStroke = Instance.new("UIStroke")
	outerStroke.Thickness = 7
	outerStroke.Color = Color3.fromRGB(15, 15, 20)
	outerStroke.Parent = outerBorder

	-- Rotating Wheel Disc as CanvasGroup (Ensures 100% circular clipping for the 6 pie slices!)
	local wheelDisc = Instance.new("CanvasGroup")
	wheelDisc.Name = "WheelDisc"
	wheelDisc.AnchorPoint = Vector2.new(0.5, 0.5)
	wheelDisc.Position = UDim2.new(0.5, 0, 0.5, 0)
	wheelDisc.Size = UDim2.new(1, 0, 1, 0)
	wheelDisc.BackgroundColor3 = Color3.fromRGB(25, 25, 32)
	wheelDisc.GroupTransparency = 0
	wheelDisc.ZIndex = 122
	wheelDisc.Parent = wheelFrame

	local discCorner = Instance.new("UICorner")
	discCorner.CornerRadius = UDim.new(1, 0)
	discCorner.Parent = wheelDisc

	-- Construct 6 Solid Pie Sectors and 3 Full-Diameter Spoke Dividers
	self:_buildContiguousPieSectors(wheelDisc)

	-- Center Dark Charcoal Hexagonal Hub Cap (82px)
	local hubCap = Instance.new("Frame")
	hubCap.Name = "CenterHubCap"
	hubCap.AnchorPoint = Vector2.new(0.5, 0.5)
	hubCap.Position = UDim2.new(0.5, 0, 0.5, 0)
	hubCap.Size = UDim2.new(0, 82, 0, 82)
	hubCap.BackgroundColor3 = Color3.fromRGB(35, 35, 42)
	hubCap.ZIndex = 140
	hubCap.Parent = wheelFrame

	local hubCorner = Instance.new("UICorner")
	hubCorner.CornerRadius = UDim.new(0, 20)
	hubCorner.Parent = hubCap

	local hubStroke = Instance.new("UIStroke")
	hubStroke.Thickness = 5.5
	hubStroke.Color = Color3.fromRGB(15, 15, 20)
	hubStroke.Parent = hubCap

	-- 3D Faceted Red Diamond Pointer Needle (Points straight down into the top slice)
	local needleContainer = Instance.new("Frame")
	needleContainer.Name = "PointerNeedle"
	needleContainer.AnchorPoint = Vector2.new(0.5, 0)
	needleContainer.Position = UDim2.new(0.5, 0, 0, -25)
	needleContainer.Size = UDim2.new(0, 48, 0, 62)
	needleContainer.BackgroundTransparency = 1
	needleContainer.ZIndex = 145
	needleContainer.Parent = wheelFrame

	-- Faceted Diamond Upper Body
	local diamondBack = Instance.new("Frame")
	diamondBack.Name = "DiamondBack"
	diamondBack.AnchorPoint = Vector2.new(0.5, 0.5)
	diamondBack.Position = UDim2.new(0.5, 0, 0.42, 0)
	diamondBack.Size = UDim2.new(0, 36, 0, 36)
	diamondBack.BackgroundColor3 = Color3.fromRGB(225, 35, 35)
	diamondBack.Rotation = 45
	diamondBack.ZIndex = 146
	diamondBack.Parent = needleContainer

	local diamondCorner = Instance.new("UICorner")
	diamondCorner.CornerRadius = UDim.new(0, 5)
	diamondCorner.Parent = diamondBack

	local diamondStroke = Instance.new("UIStroke")
	diamondStroke.Thickness = 3.8
	diamondStroke.Color = Color3.fromRGB(15, 15, 20)
	diamondStroke.Parent = diamondBack

	-- Left Darker Facet Shadow
	local leftFacet = Instance.new("Frame")
	leftFacet.Name = "LeftFacet"
	leftFacet.Size = UDim2.new(0.5, 0, 1, 0)
	leftFacet.Position = UDim2.new(0, 0, 0, 0)
	leftFacet.BackgroundColor3 = Color3.fromRGB(150, 18, 18)
	leftFacet.BackgroundTransparency = 0.35
	leftFacet.BorderSizePixel = 0
	leftFacet.ZIndex = 147
	leftFacet.Parent = diamondBack

	-- Pointer Arrow Tip
	local pointerTip = Instance.new("Frame")
	pointerTip.Name = "PointerTip"
	pointerTip.AnchorPoint = Vector2.new(0.5, 1)
	pointerTip.Position = UDim2.new(0.5, 0, 1, 4)
	pointerTip.Size = UDim2.new(0, 16, 0, 16)
	pointerTip.BackgroundColor3 = Color3.fromRGB(225, 35, 35)
	pointerTip.Rotation = 45
	pointerTip.ZIndex = 148
	pointerTip.Parent = needleContainer

	local tipStroke = Instance.new("UIStroke")
	tipStroke.Thickness = 3.2
	tipStroke.Color = Color3.fromRGB(15, 15, 20)
	tipStroke.Parent = pointerTip

	-- Top-Right Red Close [X] Button (Square with black outline attached to top-right of wheel)
	local exitBtn = Instance.new("TextButton")
	exitBtn.Name = "ExitButton"
	exitBtn.AnchorPoint = Vector2.new(0.5, 0.5)
	exitBtn.Size = UDim2.new(0, 48, 0, 48)
	exitBtn.Position = UDim2.new(1, -12, 0, 24)
	exitBtn.BackgroundColor3 = Color3.fromRGB(235, 59, 90)
	exitBtn.Rotation = 6
	exitBtn.Font = Enum.Font.FredokaOne
	exitBtn.Text = "X"
	exitBtn.TextScaled = true
	exitBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	exitBtn.ZIndex = 160
	exitBtn.Parent = wheelFrame

	local exitCorner = Instance.new("UICorner")
	exitCorner.CornerRadius = UDim.new(0, 12)
	exitCorner.Parent = exitBtn

	local exitStroke = Instance.new("UIStroke")
	exitStroke.Thickness = 3.8
	exitStroke.Color = Color3.fromRGB(15, 15, 20)
	exitStroke.Parent = exitBtn

	exitBtn.Activated:Connect(function()
		self:_closeModal()
	end)

	-- Info [?] Button on right of wheel
	local infoBtn = Instance.new("TextButton")
	infoBtn.Name = "InfoButton"
	infoBtn.AnchorPoint = Vector2.new(0.5, 0.5)
	infoBtn.Size = UDim2.new(0, 36, 0, 36)
	infoBtn.Position = UDim2.new(1, 18, 0.5, 0)
	infoBtn.BackgroundColor3 = Color3.fromRGB(30, 30, 35)
	infoBtn.Font = Enum.Font.FredokaOne
	infoBtn.Text = "?"
	infoBtn.TextScaled = true
	infoBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	infoBtn.ZIndex = 145
	infoBtn.Parent = wheelFrame

	local infoCorner = Instance.new("UICorner")
	infoCorner.CornerRadius = UDim.new(1, 0)
	infoCorner.Parent = infoBtn

	local infoStroke = Instance.new("UIStroke")
	infoStroke.Thickness = 2.5
	infoStroke.Color = Color3.fromRGB(255, 255, 255)
	infoStroke.Parent = infoBtn

	-- 5. Bottom Controls Section (Buttons Row & Spin Status)
	local controls = Instance.new("Frame")
	controls.Name = "ControlsSection"
	controls.AnchorPoint = Vector2.new(0.5, 0)
	controls.Position = UDim2.new(0.5, 0, 0, 415)
	controls.Size = UDim2.new(1, 0, 0, 150)
	controls.BackgroundTransparency = 1
	controls.ZIndex = 122
	controls.Parent = modal

	-- Horizontal Buttons Row: [🔥 BUY] [SPIN] [BUY SPINS] [🎁]
	local buttonsRow = Instance.new("Frame")
	buttonsRow.Name = "ButtonsRow"
	buttonsRow.AnchorPoint = Vector2.new(0.5, 0)
	buttonsRow.Position = UDim2.new(0.5, 0, 0, 0)
	buttonsRow.Size = UDim2.new(0, 460, 0, 56)
	buttonsRow.BackgroundTransparency = 1
	buttonsRow.ZIndex = 125
	buttonsRow.Parent = controls

	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	rowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	rowLayout.Padding = UDim.new(0, 10)
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Parent = buttonsRow

	-- 1. [🔥 BUY] Pet/Aura Button
	local petBuyBtn = Instance.new("TextButton")
	petBuyBtn.Name = "PetBuyButton"
	petBuyBtn.LayoutOrder = 1
	petBuyBtn.Size = UDim2.new(0, 56, 0, 52)
	petBuyBtn.BackgroundColor3 = Color3.fromRGB(241, 196, 15)
	petBuyBtn.Font = Enum.Font.FredokaOne
	petBuyBtn.Text = "🔥"
	petBuyBtn.TextScaled = true
	petBuyBtn.AutoButtonColor = false
	petBuyBtn.ZIndex = 126
	petBuyBtn.Parent = buttonsRow

	local petBuyCorner = Instance.new("UICorner")
	petBuyCorner.CornerRadius = UDim.new(0, 14)
	petBuyCorner.Parent = petBuyBtn

	local petBuyStroke = Instance.new("UIStroke")
	petBuyStroke.Thickness = 3.5
	petBuyStroke.Color = Color3.fromRGB(15, 15, 20)
	petBuyStroke.Parent = petBuyBtn

	local petBuyBadge = Instance.new("TextLabel")
	petBuyBadge.Size = UDim2.new(1, 0, 0, 15)
	petBuyBadge.Position = UDim2.new(0, 0, 1, -14)
	petBuyBadge.BackgroundColor3 = Color3.fromRGB(41, 128, 185)
	petBuyBadge.Font = Enum.Font.FredokaOne
	petBuyBadge.Text = "BUY"
	petBuyBadge.TextScaled = true
	petBuyBadge.TextColor3 = Color3.fromRGB(255, 255, 255)
	petBuyBadge.ZIndex = 127
	petBuyBadge.Parent = petBuyBtn

	local petBadgeCorner = Instance.new("UICorner")
	petBadgeCorner.CornerRadius = UDim.new(0, 4)
	petBadgeCorner.Parent = petBuyBadge

	-- 2. [SPIN] Button (Large Lime Green)
	local spinBtn = Instance.new("TextButton")
	spinBtn.Name = "SpinButton"
	spinBtn.LayoutOrder = 2
	spinBtn.Size = UDim2.new(0, 155, 0, 54)
	spinBtn.BackgroundColor3 = Color3.fromRGB(85, 230, 25)
	spinBtn.AutoButtonColor = false
	spinBtn.Font = Enum.Font.FredokaOne
	spinBtn.Text = "SPIN"
	spinBtn.TextScaled = true
	spinBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	spinBtn.ZIndex = 126
	spinBtn.Parent = buttonsRow

	local spinCorner = Instance.new("UICorner")
	spinCorner.CornerRadius = UDim.new(0, 16)
	spinCorner.Parent = spinBtn

	local spinStroke = Instance.new("UIStroke")
	spinStroke.Thickness = 4
	spinStroke.Color = Color3.fromRGB(20, 60, 15)
	spinStroke.Parent = spinBtn

	-- 3. [BUY SPINS] Button (Soft Pastel Purple)
	local buySpinsBtn = Instance.new("TextButton")
	buySpinsBtn.Name = "BuySpinsButton"
	buySpinsBtn.LayoutOrder = 3
	buySpinsBtn.Size = UDim2.new(0, 155, 0, 54)
	buySpinsBtn.BackgroundColor3 = Color3.fromRGB(210, 153, 255)
	buySpinsBtn.AutoButtonColor = false
	buySpinsBtn.Font = Enum.Font.FredokaOne
	buySpinsBtn.Text = "BUY SPINS"
	buySpinsBtn.TextScaled = true
	buySpinsBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	buySpinsBtn.ZIndex = 126
	buySpinsBtn.Parent = buttonsRow

	local buyCorner = Instance.new("UICorner")
	buyCorner.CornerRadius = UDim.new(0, 16)
	buyCorner.Parent = buySpinsBtn

	local buyStroke = Instance.new("UIStroke")
	buyStroke.Thickness = 4
	buyStroke.Color = Color3.fromRGB(50, 20, 70)
	buyStroke.Parent = buySpinsBtn

	-- 4. [🎁 GIFT] Button (Blue Square)
	local giftBtn = Instance.new("TextButton")
	giftBtn.Name = "WheelGiftButton"
	giftBtn.LayoutOrder = 4
	giftBtn.Size = UDim2.new(0, 56, 0, 52)
	giftBtn.BackgroundColor3 = Color3.fromRGB(41, 182, 246)
	giftBtn.Font = Enum.Font.FredokaOne
	giftBtn.Text = "🎁"
	giftBtn.TextScaled = true
	giftBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	giftBtn.ZIndex = 126
	giftBtn.Parent = buttonsRow

	local giftCorner = Instance.new("UICorner")
	giftCorner.CornerRadius = UDim.new(0, 14)
	giftCorner.Parent = giftBtn

	local giftStroke = Instance.new("UIStroke")
	giftStroke.Thickness = 3.5
	giftStroke.Color = Color3.fromRGB(15, 15, 20)
	giftStroke.Parent = giftBtn

	-- Spins Count Label: "You have: 3 Spins"
	local spinsCountLabel = Instance.new("TextLabel")
	spinsCountLabel.Name = "SpinsCountLabel"
	spinsCountLabel.Size = UDim2.new(1, 0, 0, 28)
	spinsCountLabel.Position = UDim2.new(0, 0, 0, 62)
	spinsCountLabel.BackgroundTransparency = 1
	spinsCountLabel.Font = Enum.Font.FredokaOne
	spinsCountLabel.RichText = true
	spinsCountLabel.Text = 'You have: <font color="#f39c12"><b>3 Spins</b></font>'
	spinsCountLabel.TextScaled = true
	spinsCountLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	spinsCountLabel.ZIndex = 123
	spinsCountLabel.Parent = controls

	local countStroke = Instance.new("UIStroke")
	countStroke.Thickness = 2.5
	countStroke.Color = Color3.fromRGB(15, 15, 20)
	countStroke.Parent = spinsCountLabel

	-- Cooldown / Status Subtext Label
	local cdLabel = Instance.new("TextLabel")
	cdLabel.Name = "CooldownLabel"
	cdLabel.Size = UDim2.new(1, 0, 0, 20)
	cdLabel.Position = UDim2.new(0, 0, 0, 90)
	cdLabel.BackgroundTransparency = 1
	cdLabel.Font = Enum.Font.FredokaOne
	cdLabel.Text = "You have max Spins!"
	cdLabel.TextScaled = true
	cdLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	cdLabel.ZIndex = 123
	cdLabel.Parent = controls

	local cdStroke = Instance.new("UIStroke")
	cdStroke.Thickness = 2
	cdStroke.Color = Color3.fromRGB(15, 15, 20)
	cdStroke.Parent = cdLabel

	-- Group / Bonus Subtext
	local tipLabel = Instance.new("TextLabel")
	tipLabel.Name = "TipLabel"
	tipLabel.Size = UDim2.new(1, 0, 0, 16)
	tipLabel.Position = UDim2.new(0, 0, 0, 114)
	tipLabel.BackgroundTransparency = 1
	tipLabel.Font = Enum.Font.FredokaOne
	tipLabel.Text = "Join the group to get +1 Daily Spin!"
	tipLabel.TextScaled = true
	tipLabel.TextColor3 = Color3.fromRGB(240, 240, 240)
	tipLabel.ZIndex = 123
	tipLabel.Parent = controls

	local tipStroke = Instance.new("UIStroke")
	tipStroke.Thickness = 1.5
	tipStroke.Color = Color3.fromRGB(15, 15, 20)
	tipStroke.Parent = tipLabel

	self._modalFrame = modal
	self._exitButton = exitBtn
	self._wheelDisc = wheelDisc
	self._needle = needleContainer
	self._spinButton = spinBtn
	self._buySpinsButton = buySpinsBtn
	self._giftButton = giftBtn
	self._spinsCountLabel = spinsCountLabel
	self._cooldownLabel = cdLabel

	spinBtn.Activated:Connect(function()
		self:_onSpinClicked()
	end)

	buySpinsBtn.Activated:Connect(function()
		SoundUtil.playSound("ClickOnUi")
		MarketplaceService:PromptProductPurchase(localPlayer, 0)
	end)

	giftBtn.Activated:Connect(function()
		SoundUtil.playSound("ClickOnUi")
	end)
end

--[[
    Populates 6 pure solid non-overlapping pie sectors using high-density micro-strips for 100% straight-line boundaries.
]]
function WheelViewBinder:_buildContiguousPieSectors(wheelDisc: CanvasGroup): ()
	local contentRadius = 120 -- Distance from center to icon/text content (for 390px wheel)
	local numStrips = 30 -- High density strips to create perfectly straight diagonal edges under spokes
	local minRadius = 38 -- Hub boundary
	local maxRadius = 195 -- Outer rim boundary
	local step = (maxRadius - minRadius) / numStrips

	-- 1. Create the 6 pure solid non-overlapping wedge sectors using micro-strips
	for idx, prize in MonetizationConfig.WheelPrizes do
		local angleDeg = prize.Angle

		-- Master Container centered at (0.5, 0.5) and rotated to sector angle
		local sectorContainer = Instance.new("Frame")
		sectorContainer.Name = `SectorContainer_{idx}`
		sectorContainer.AnchorPoint = Vector2.new(0.5, 0.5)
		sectorContainer.Position = UDim2.new(0.5, 0, 0.5, 0)
		sectorContainer.Size = UDim2.new(1, 0, 1, 0)
		sectorContainer.BackgroundTransparency = 1
		sectorContainer.Rotation = angleDeg
		sectorContainer.ZIndex = 123
		sectorContainer.Parent = wheelDisc

		-- Micro-strip radial generator for smooth straight-line wedge
		for s = 1, numStrips do
			local r = minRadius + (s - 0.5) * step
			local stripWidth = math.floor(2 * r * math.tan(math.rad(30))) - 2
			local stripHeight = math.ceil(step) + 1

			local strip = Instance.new("Frame")
			strip.Name = `Strip_{s}`
			strip.AnchorPoint = Vector2.new(0.5, 0.5)
			strip.Position = UDim2.new(0.5, 0, 0.5, -r)
			strip.Size = UDim2.new(0, stripWidth, 0, stripHeight)
			strip.BackgroundColor3 = prize.PrimaryColor
			strip.BorderSizePixel = 0
			strip.ZIndex = 124
			strip.Parent = sectorContainer
		end
	end

	-- 2. Create 3 Full-Diameter Black Spoke Lines at 30, 90, 150 deg (7px thick crisp straight lines)
	local spokeAngles = { 30, 90, 150 }
	for i, angle in spokeAngles do
		local spoke = Instance.new("Frame")
		spoke.Name = `Spoke_{i}`
		spoke.AnchorPoint = Vector2.new(0.5, 0.5)
		spoke.Position = UDim2.new(0.5, 0, 0.5, 0)
		spoke.Size = UDim2.new(0, 7, 1, 0) -- 7px heavy full-diameter straight bar
		spoke.BackgroundColor3 = Color3.fromRGB(15, 15, 20)
		spoke.Rotation = angle
		spoke.BorderSizePixel = 0
		spoke.ZIndex = 130
		spoke.Parent = wheelDisc
	end

	-- 3. Populate upright readable content inside each sector
	for idx, prize in MonetizationConfig.WheelPrizes do
		local angleDeg = prize.Angle
		local angleRad = math.rad(angleDeg)

		local offsetX = math.sin(angleRad) * contentRadius
		local offsetY = -math.cos(angleRad) * contentRadius

		local contentBox = Instance.new("Frame")
		contentBox.Name = `ContentBox_{idx}`
		contentBox.AnchorPoint = Vector2.new(0.5, 0.5)
		contentBox.Position = UDim2.new(0.5, offsetX, 0.5, offsetY)
		contentBox.Size = UDim2.new(0, 96, 0, 74)
		contentBox.BackgroundTransparency = 1
		contentBox.Rotation = 0 -- Upright & readable!
		contentBox.ZIndex = 135
		contentBox.Parent = wheelDisc

		-- Icon
		local icon = Instance.new("TextLabel")
		icon.Name = "PrizeIcon"
		icon.AnchorPoint = Vector2.new(0.5, 0)
		icon.Position = UDim2.new(0.5, 0, 0, 2)
		icon.Size = UDim2.new(1, 0, 0, 42)
		icon.BackgroundTransparency = 1
		icon.Font = Enum.Font.FredokaOne
		icon.Text = prize.Icon
		icon.TextScaled = true
		icon.TextColor3 = if prize.Id == "speed_5000" then Color3.fromRGB(120, 255, 30)
			elseif prize.Id == "speed_500" then Color3.fromRGB(255, 170, 0)
			else Color3.fromRGB(255, 255, 255)
		icon.ZIndex = 136
		icon.Parent = contentBox

		-- Text label
		local label = Instance.new("TextLabel")
		label.Name = "PrizeLabel"
		label.AnchorPoint = Vector2.new(0.5, 1)
		label.Position = UDim2.new(0.5, 0, 1, -2)
		label.Size = UDim2.new(1, -2, 0, 26)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.FredokaOne
		label.Text = prize.DisplayName
		label.TextScaled = true
		label.TextColor3 = if prize.Id == "speed_5000" then Color3.fromRGB(140, 255, 40)
			elseif prize.Id == "op_aura" then Color3.fromRGB(255, 235, 50)
			elseif prize.Id == "gems_35000" then Color3.fromRGB(30, 90, 210)
			else Color3.fromRGB(255, 255, 255)
		label.ZIndex = 136
		label.Parent = contentBox

		local textStroke = Instance.new("UIStroke")
		textStroke.Thickness = 3
		textStroke.Color = Color3.fromRGB(15, 15, 20)
		textStroke.Parent = label
	end
end

function WheelViewBinder:_openModal(): ()
	if self._modalFrame then
		ModalUtil.open(self._modalFrame)
		self:_updateControls()
		SoundUtil.playSound("ClickOnUi")
	end
end

function WheelViewBinder:_closeModal(): ()
	if not self._isSpinning and self._modalFrame then
		ModalUtil.close(self._modalFrame)
		SoundUtil.playSound("ClickOnUi")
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

	-- Update the "!" badge on RightPanel -> RightBar -> FortuneButton
	if self._badge then
		self._badge.Visible = totalAvailableSpins > 0
	end

	if self._spinsCountLabel then
		self._spinsCountLabel.Text = `You have: <font color="#f39c12"><b>{totalAvailableSpins} Spins</b></font>`
	end

	if self._isSpinning then
		return
	end

	if totalAvailableSpins > 0 then
		if self._spinButton then
			self._spinButton.BackgroundColor3 = Color3.fromRGB(85, 230, 25)
			self._spinButton.Text = "SPIN"
		end
		if self._cooldownLabel then
			self._cooldownLabel.Text = "You have max Spins!"
			self._cooldownLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
		end
	else
		if self._spinButton then
			self._spinButton.BackgroundColor3 = Color3.fromRGB(120, 125, 135)
			self._spinButton.Text = "SPIN"
		end
		if self._cooldownLabel then
			self._cooldownLabel.Text = `Next Free Spin in: {FormatUtil.formatTime(timeLeft)}`
			self._cooldownLabel.TextColor3 = Color3.fromRGB(255, 220, 100)
		end
	end
end

function WheelViewBinder:_onSpinClicked(): ()
	if self._isSpinning then
		return
	end

	local isFree = self._wheelController:IsFreeSpinReady()
	local paidSpins = self._wheelController:GetAvailablePaidSpins()

	if not isFree and paidSpins <= 0 then
		SoundUtil.playSound("ClickOnUi")
		return
	end

	self._isSpinning = true
	SoundUtil.playSound("ClickOnUi")

	if self._spinButton then
		self._spinButton.Text = "..."
		self._spinButton.BackgroundColor3 = Color3.fromRGB(100, 100, 110)
	end

	local success, message, wonPrize, slotIndex = self._wheelController:SpinWheel()
	if not success or not wonPrize or not slotIndex then
		self._isSpinning = false
		self:_updateControls()
		return
	end

	self:_executeWheelSpin(wonPrize, slotIndex)
end

function WheelViewBinder:_executeWheelSpin(wonPrize: WheelPrize, slotIndex: number): ()
	if not self._wheelDisc then
		self._isSpinning = false
		self:_updateControls()
		return
	end

	local targetPrize = MonetizationConfig.WheelPrizes[slotIndex] or wonPrize
	local targetSliceAngle = targetPrize.Angle

	local targetStopAngle = (360 - targetSliceAngle) % 360
	local jitter = (math.random() - 0.5) * 12
	local desiredFinalAngle = targetStopAngle + jitter

	local numSpins = 6
	local currentRotation = self._currentWheelRotation
	local currentModulo = currentRotation % 360
	local deltaAngle = ((desiredFinalAngle - currentModulo) % 360)
	if deltaAngle < 0 then
		deltaAngle += 360
	end

	local totalTargetRotation = currentRotation + (numSpins * 360) + deltaAngle
	local spinDuration = 5.0

	self._lastTickAngle = currentRotation
	local needleConnection: RBXScriptConnection? = nil

	needleConnection = RunService.RenderStepped:Connect(function()
		if not self._wheelDisc then
			return
		end
		local rot = self._wheelDisc.Rotation
		local diff = rot - self._lastTickAngle

		if diff >= 60 then
			self._lastTickAngle = rot
			SoundUtil.playSound("ClickOnUi", 0.5)

			if self._needle then
				self._needle.Rotation = -18
				TweenService:Create(self._needle, TweenInfo.new(0.07, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Rotation = 0,
				}):Play()
			end
		end
	end)

	local spinTween = TweenService:Create(
		self._wheelDisc,
		TweenInfo.new(spinDuration, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out),
		{ Rotation = totalTargetRotation }
	)

	spinTween:Play()
	spinTween.Completed:Once(function()
		if needleConnection then
			needleConnection:Disconnect()
		end

		self._currentWheelRotation = totalTargetRotation
		self._isSpinning = false

		if self._needle then
			self._needle.Rotation = 0
		end

		self:_celebrateWin(wonPrize)
		self:_updateControls()
	end)
end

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
end

return WheelViewBinder
