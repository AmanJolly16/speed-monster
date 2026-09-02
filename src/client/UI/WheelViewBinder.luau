--!strict
--[[
    WheelViewBinder.luau
    Authoritative Fortune Wheel UI controller precisely matching the reference design:
    - 100% Solid, Non-Bleeding Contiguous 6-Wedge Pie Sectors with exact reference colors:
      * Sector 1 (0° / Top): Light Blue (#3498db) -> +5K STEPS
      * Sector 2 (60° / Top-Right): Crimson Red (#e74c3c) -> OP AURA
      * Sector 3 (120° / Bottom-Right): Royal Blue (#2980b9) -> +1K GEMS
      * Sector 4 (180° / Bottom): Medium Blue (#236eb4) -> +500 STEPS
      * Sector 5 (240° / Bottom-Left): Golden Yellow (#f1c40f) -> +35K GEMS
      * Sector 6 (300° / Top-Left): Purple (#9b59b6) -> +5K GEMS
    - 3 full-diameter black spoke lines (30°, 90°, 150°) sitting exactly on sector boundaries
    - Upright, horizontally readable icons & text labels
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

	self._isSpinning = false
	self._currentWheelRotation = 0
	self._lastTickAngle = 0

	return self
end

function WheelViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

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

	self:_buildHUDButton(mainGui)
	self:_buildModalDialog(mainGui)
end

function WheelViewBinder:_buildHUDButton(mainGui: ScreenGui): ()
	local leftBar = mainGui:FindFirstChild("LeftBar", true)
		or mainGui:FindFirstChild("ButtonsContainer", true)
		or mainGui:FindFirstChild("SideBar", true)

	local existingBtn = mainGui:FindFirstChild("FortuneButton", true)
		or mainGui:FindFirstChild("WheelButton", true)
		or mainGui:FindFirstChild("SpinButton", true) :: GuiButton?

	if existingBtn then
		self._openButton = existingBtn
		self._openButton.Activated:Connect(function()
			self:_openModal()
		end)
		return
	end

	local btn = Instance.new("TextButton")
	btn.Name = "FortuneButton"
	btn.Size = UDim2.new(0, 52, 0, 52)
	btn.Position = UDim2.new(0, 15, 0.5, 120)
	btn.BackgroundColor3 = Color3.fromRGB(241, 196, 15)
	btn.Font = Enum.Font.FredokaOne
	btn.Text = "🎡"
	btn.TextScaled = true
	btn.TextColor3 = Color3.fromRGB(255, 255, 255)
	btn.AutoButtonColor = false
	btn.ZIndex = 50

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = btn

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = Color3.fromRGB(255, 240, 150)
	stroke.Parent = btn

	local subLabel = Instance.new("TextLabel")
	subLabel.Name = "SubLabel"
	subLabel.Size = UDim2.new(1, 0, 0, 16)
	subLabel.Position = UDim2.new(0, 0, 1, -14)
	subLabel.BackgroundTransparency = 1
	subLabel.Font = Enum.Font.FredokaOne
	subLabel.Text = "SPIN"
	subLabel.TextScaled = true
	subLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	subLabel.ZIndex = 51
	subLabel.Parent = btn

	local textStroke = Instance.new("UIStroke")
	textStroke.Thickness = 2
	textStroke.Color = Color3.fromRGB(30, 20, 10)
	textStroke.Parent = subLabel

	local badge = Instance.new("Frame")
	badge.Name = "NotificationBadge"
	badge.Size = UDim2.new(0, 20, 0, 20)
	badge.Position = UDim2.new(1, -10, 0, -6)
	badge.BackgroundColor3 = Color3.fromRGB(46, 204, 113)
	badge.ZIndex = 55
	badge.Visible = false
	badge.Parent = btn

	local badgeCorner = Instance.new("UICorner")
	badgeCorner.CornerRadius = UDim.new(1, 0)
	badgeCorner.Parent = badge

	local badgeStroke = Instance.new("UIStroke")
	badgeStroke.Thickness = 2
	badgeStroke.Color = Color3.fromRGB(255, 255, 255)
	badgeStroke.Parent = badge

	local badgeText = Instance.new("TextLabel")
	badgeText.Size = UDim2.new(1, 0, 1, 0)
	badgeText.BackgroundTransparency = 1
	badgeText.Font = Enum.Font.FredokaOne
	badgeText.Text = "!"
	badgeText.TextScaled = true
	badgeText.TextColor3 = Color3.fromRGB(255, 255, 255)
	badgeText.ZIndex = 56
	badgeText.Parent = badge

	self._badge = badge

	if leftBar and leftBar:IsA("GuiObject") then
		btn.Position = UDim2.new(0, 0, 0, 0)
		btn.Parent = leftBar
	else
		btn.Parent = mainGui
	end

	self._openButton = btn
	btn.Activated:Connect(function()
		self:_openModal()
	end)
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
	modal.Size = UDim2.new(0, 480, 0, 520)
	modal.BackgroundTransparency = 1
	modal.Visible = false
	modal.ZIndex = 120
	modal.Parent = mainGui

	-- Circular Wheel Viewport Container
	local wheelFrame = Instance.new("Frame")
	wheelFrame.Name = "WheelContainer"
	wheelFrame.AnchorPoint = Vector2.new(0.5, 0)
	wheelFrame.Position = UDim2.new(0.5, 0, 0, 15)
	wheelFrame.Size = UDim2.new(0, 340, 0, 340)
	wheelFrame.BackgroundTransparency = 1
	wheelFrame.ZIndex = 122
	wheelFrame.Parent = modal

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
	outerStroke.Thickness = 6.5
	outerStroke.Color = Color3.fromRGB(15, 15, 20)
	outerStroke.Parent = outerBorder

	-- Rotating Wheel Disc as CanvasGroup (Ensures 100% circular clipping for the 6 pie slices!)
	local wheelDisc = Instance.new("CanvasGroup")
	wheelDisc.Name = "WheelDisc"
	wheelDisc.AnchorPoint = Vector2.new(0.5, 0.5)
	wheelDisc.Position = UDim2.new(0.5, 0, 0.5, 0)
	wheelDisc.Size = UDim2.new(1, 0, 1, 0)
	wheelDisc.BackgroundColor3 = Color3.fromRGB(35, 115, 175)
	wheelDisc.GroupTransparency = 0
	wheelDisc.ZIndex = 122
	wheelDisc.Parent = wheelFrame

	local discCorner = Instance.new("UICorner")
	discCorner.CornerRadius = UDim.new(1, 0)
	discCorner.Parent = wheelDisc

	-- Construct 6 Solid Pie Sectors and 3 Full-Diameter Spoke Dividers
	self:_buildContiguousPieSectors(wheelDisc)

	-- Center Dark Charcoal Hexagonal Hub Cap
	local hubCap = Instance.new("Frame")
	hubCap.Name = "CenterHubCap"
	hubCap.AnchorPoint = Vector2.new(0.5, 0.5)
	hubCap.Position = UDim2.new(0.5, 0, 0.5, 0)
	hubCap.Size = UDim2.new(0, 74, 0, 74)
	hubCap.BackgroundColor3 = Color3.fromRGB(35, 35, 42)
	hubCap.ZIndex = 140
	hubCap.Parent = wheelFrame

	local hubCorner = Instance.new("UICorner")
	hubCorner.CornerRadius = UDim.new(0, 18)
	hubCorner.Parent = hubCap

	local hubStroke = Instance.new("UIStroke")
	hubStroke.Thickness = 5
	hubStroke.Color = Color3.fromRGB(15, 15, 20)
	hubStroke.Parent = hubCap

	-- 3D Faceted Red Diamond Pointer Needle (Points straight down into the top slice)
	local needleContainer = Instance.new("Frame")
	needleContainer.Name = "PointerNeedle"
	needleContainer.AnchorPoint = Vector2.new(0.5, 0)
	needleContainer.Position = UDim2.new(0.5, 0, 0, -22)
	needleContainer.Size = UDim2.new(0, 44, 0, 56)
	needleContainer.BackgroundTransparency = 1
	needleContainer.ZIndex = 145
	needleContainer.Parent = wheelFrame

	-- Faceted Diamond Upper Body
	local diamondBack = Instance.new("Frame")
	diamondBack.Name = "DiamondBack"
	diamondBack.AnchorPoint = Vector2.new(0.5, 0.5)
	diamondBack.Position = UDim2.new(0.5, 0, 0.42, 0)
	diamondBack.Size = UDim2.new(0, 32, 0, 32)
	diamondBack.BackgroundColor3 = Color3.fromRGB(225, 35, 35)
	diamondBack.Rotation = 45
	diamondBack.ZIndex = 146
	diamondBack.Parent = needleContainer

	local diamondCorner = Instance.new("UICorner")
	diamondCorner.CornerRadius = UDim.new(0, 4)
	diamondCorner.Parent = diamondBack

	local diamondStroke = Instance.new("UIStroke")
	diamondStroke.Thickness = 3.5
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
	pointerTip.Size = UDim2.new(0, 14, 0, 14)
	pointerTip.BackgroundColor3 = Color3.fromRGB(225, 35, 35)
	pointerTip.Rotation = 45
	pointerTip.ZIndex = 148
	pointerTip.Parent = needleContainer

	local tipStroke = Instance.new("UIStroke")
	tipStroke.Thickness = 3
	tipStroke.Color = Color3.fromRGB(15, 15, 20)
	tipStroke.Parent = pointerTip

	-- Top-Right Red Close [X] Button (Square with black outline attached to top-right of wheel)
	local exitBtn = Instance.new("TextButton")
	exitBtn.Name = "ExitButton"
	exitBtn.AnchorPoint = Vector2.new(0.5, 0.5)
	exitBtn.Size = UDim2.new(0, 44, 0, 44)
	exitBtn.Position = UDim2.new(1, -15, 0, 25)
	exitBtn.BackgroundColor3 = Color3.fromRGB(235, 59, 90)
	exitBtn.Rotation = 6
	exitBtn.Font = Enum.Font.FredokaOne
	exitBtn.Text = "X"
	exitBtn.TextScaled = true
	exitBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	exitBtn.ZIndex = 160
	exitBtn.Parent = wheelFrame

	local exitCorner = Instance.new("UICorner")
	exitCorner.CornerRadius = UDim.new(0, 10)
	exitCorner.Parent = exitBtn

	local exitStroke = Instance.new("UIStroke")
	exitStroke.Thickness = 3.5
	exitStroke.Color = Color3.fromRGB(15, 15, 20)
	exitStroke.Parent = exitBtn

	exitBtn.Activated:Connect(function()
		self:_closeModal()
	end)

	-- Info [?] Button on right of wheel
	local infoBtn = Instance.new("TextButton")
	infoBtn.Name = "InfoButton"
	infoBtn.AnchorPoint = Vector2.new(0.5, 0.5)
	infoBtn.Size = UDim2.new(0, 34, 0, 34)
	infoBtn.Position = UDim2.new(1, 16, 0.5, 0)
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
	controls.Position = UDim2.new(0.5, 0, 0, 365)
	controls.Size = UDim2.new(1, 0, 0, 155)
	controls.BackgroundTransparency = 1
	controls.ZIndex = 122
	controls.Parent = modal

	-- Horizontal Buttons Row: [🔥 BUY] [SPIN] [BUY SPINS] [🎁]
	local buttonsRow = Instance.new("Frame")
	buttonsRow.Name = "ButtonsRow"
	buttonsRow.AnchorPoint = Vector2.new(0.5, 0)
	buttonsRow.Position = UDim2.new(0.5, 0, 0, 0)
	buttonsRow.Size = UDim2.new(0, 440, 0, 54)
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
	petBuyBtn.Size = UDim2.new(0, 54, 0, 50)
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
	spinBtn.Size = UDim2.new(0, 145, 0, 52)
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
	buySpinsBtn.Size = UDim2.new(0, 145, 0, 52)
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
	giftBtn.Name = "GiftButton"
	giftBtn.LayoutOrder = 4
	giftBtn.Size = UDim2.new(0, 54, 0, 50)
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
	spinsCountLabel.Position = UDim2.new(0, 0, 0, 60)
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
	cdLabel.Position = UDim2.new(0, 0, 0, 88)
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
	tipLabel.Position = UDim2.new(0, 0, 0, 112)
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
    Populates 6 pure solid non-overlapping pie sectors and 3 full-diameter black spoke lines.
]]
function WheelViewBinder:_buildContiguousPieSectors(wheelDisc: CanvasGroup): ()
	local contentRadius = 105 -- Distance from center to icon/text content

	-- 1. Create the 6 pure solid wedge sectors (Each strictly masked to [-30 deg, +30 deg])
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

		-- Left Half Wedge (Strictly covers [-30 deg, 0 deg])
		local leftClipper = Instance.new("Frame")
		leftClipper.Name = "LeftClipper"
		leftClipper.AnchorPoint = Vector2.new(0.5, 0.5)
		leftClipper.Position = UDim2.new(0.5, 0, 0.5, 0)
		leftClipper.Size = UDim2.new(1, 0, 1, 0)
		leftClipper.BackgroundTransparency = 1
		leftClipper.ClipsDescendants = true
		leftClipper.Rotation = -30
		leftClipper.ZIndex = 124
		leftClipper.Parent = sectorContainer

		local leftHalf = Instance.new("Frame")
		leftHalf.Name = "LeftHalf"
		leftHalf.AnchorPoint = Vector2.new(0, 1)
		leftHalf.Position = UDim2.new(0.5, 0, 0.5, 0)
		leftHalf.Size = UDim2.new(0.55, 0, 0.55, 0)
		leftHalf.BackgroundColor3 = prize.PrimaryColor
		leftHalf.BorderSizePixel = 0
		leftHalf.Rotation = 30
		leftHalf.ZIndex = 124
		leftHalf.Parent = leftClipper

		-- Right Half Wedge (Strictly covers [0 deg, +30 deg])
		local rightClipper = Instance.new("Frame")
		rightClipper.Name = "RightClipper"
		rightClipper.AnchorPoint = Vector2.new(0.5, 0.5)
		rightClipper.Position = UDim2.new(0.5, 0, 0.5, 0)
		rightClipper.Size = UDim2.new(1, 0, 1, 0)
		rightClipper.BackgroundTransparency = 1
		rightClipper.ClipsDescendants = true
		rightClipper.Rotation = 30
		rightClipper.ZIndex = 124
		rightClipper.Parent = sectorContainer

		local rightHalf = Instance.new("Frame")
		rightHalf.Name = "RightHalf"
		rightHalf.AnchorPoint = Vector2.new(1, 1)
		rightHalf.Position = UDim2.new(0.5, 0, 0.5, 0)
		rightHalf.Size = UDim2.new(0.55, 0, 0.55, 0)
		rightHalf.BackgroundColor3 = prize.PrimaryColor
		rightHalf.BorderSizePixel = 0
		rightHalf.Rotation = -30
		rightHalf.ZIndex = 124
		rightHalf.Parent = rightClipper
	end

	-- 2. Create 3 Full-Diameter Black Spoke Lines at 30, 90, 150 deg (Exact Sector Boundaries)
	local spokeAngles = { 30, 90, 150 }
	for i, angle in spokeAngles do
		local spoke = Instance.new("Frame")
		spoke.Name = `Spoke_{i}`
		spoke.AnchorPoint = Vector2.new(0.5, 0.5)
		spoke.Position = UDim2.new(0.5, 0, 0.5, 0)
		spoke.Size = UDim2.new(0, 5, 1, 0) -- Full diameter bar across whole wheel!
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
		contentBox.Size = UDim2.new(0, 88, 0, 68)
		contentBox.BackgroundTransparency = 1
		contentBox.Rotation = 0 -- Upright & readable!
		contentBox.ZIndex = 135
		contentBox.Parent = wheelDisc

		-- Icon
		local icon = Instance.new("TextLabel")
		icon.Name = "PrizeIcon"
		icon.AnchorPoint = Vector2.new(0.5, 0)
		icon.Position = UDim2.new(0.5, 0, 0, 2)
		icon.Size = UDim2.new(1, 0, 0, 38)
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
		label.Size = UDim2.new(1, -2, 0, 24)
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
		textStroke.Thickness = 2.8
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
