--!strict
--[[
    RewardsViewBinder.luau
    Authoritative UI View Binder for:
    - 7-Day First-Time Daily Login Rewards Calendar
    - Continuous Playtime Timed Rewards (1m, 5m, 10m, 15m, 30m, 45m, 60m with Tier 7 Daily Free Rebirth)
    - Full Mobile/Tablet/Desktop Responsive Scaling via UIScale
    - Injects matching REWARDS button into RightBar below FORTUNE & QUESTS
    - Dynamic Notification Badge (!) on HUD button
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local RewardData = require(ReplicatedStorage.Shared.Config.RewardData)
local ModalUtil = require(script.Parent.ModalUtil)

local localPlayer = Players.LocalPlayer

type DailyReward = RewardData.DailyReward
type PlaytimeTier = RewardData.PlaytimeTier

local RewardsViewBinder = {}
RewardsViewBinder.__index = RewardsViewBinder

function RewardsViewBinder.new(dataController: any, rewardController: any)
	local self = setmetatable({}, RewardsViewBinder)
	self._dataController = dataController
	self._rewardController = rewardController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- UI References
	self._openButton = nil :: GuiButton?
	self._openButtonConn = nil :: RBXScriptConnection?
	self._modalFrame = nil :: GuiObject?
	self._exitButton = nil :: GuiButton?
	self._badge = nil :: GuiObject?
	self._responsiveScale = nil :: UIScale?

	-- Tab references
	self._activeTab = "Daily" :: "Daily" | "Timed"
	self._dailyTabBtn = nil :: GuiButton?
	self._timedTabBtn = nil :: GuiButton?
	self._dailyContent = nil :: GuiObject?
	self._timedContent = nil :: GuiObject?

	-- Timed controls
	self._playtimeHeaderLabel = nil :: TextLabel?
	self._cycleBadgeLabel = nil :: TextLabel?

	-- Dynamic Cards Cache
	self._dailyCardButtons = {} :: { [number]: GuiButton }
	self._timedCardButtons = {} :: { [number]: GuiButton }

	return self
end

function RewardsViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- Re-bind when GUI is reconstructed or respawn occurs
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("GuiButton") or descendant:IsA("ScreenGui") or descendant.Name == "RightBar" or descendant.Name == "RightPanel" then
				task.defer(function()
					self:_bindHUDButton()
					self:_updateUI()
				end)
			end
		end)
	)

	if self._rewardController then
		self._rewardController.RewardsStateChanged:Connect(function()
			self:_updateUI()
		end)
		self._rewardController.DailyClaimed:Connect(function(reward)
			self:_celebrateClaim(`🎉 Claimed {reward.DisplayName}!`, `+{FormatUtil.formatNumber(reward.SpeedAmount)} Speed & +{FormatUtil.formatNumber(reward.GemsAmount)} Gems`)
		end)
		self._rewardController.PlaytimeClaimed:Connect(function(tierNumber)
			local tier = RewardData.PlaytimeTiers[tierNumber]
			if tier then
				if tier.IsRebirthTier then
					self:_celebrateClaim("🎉 60-MINUTE MILESTONE!", "+1 FREE REBIRTH AWARDED!")
				else
					self:_celebrateClaim(`🎉 Claimed {tier.DisplayName}!`, `+{FormatUtil.formatNumber(tier.SpeedAmount)} Speed & +{FormatUtil.formatNumber(tier.GemsAmount)} Gems`)
				end
			end
		end)
	end

	if self._dataController then
		self._dataController.DataChanged:Connect(function()
			self:_updateUI()
		end)
	end
end

function RewardsViewBinder:Start(): ()
	self:_buildUI()
	self:_bindHUDButton()
	self:_updateUI()

	-- Live countdown ticker loop
	task.spawn(function()
		while true do
			task.wait(1.0)
			self:_updateUI()
		end
	end)
end

function RewardsViewBinder:_buildUI(): ()
	local playerGui = self._playerGui or localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	local mainGui = playerGui:FindFirstChild("MainScreenGui")
		or playerGui:FindFirstChild("HUDGui")
		or playerGui:FindFirstChild("MainGui")
		or playerGui:FindFirstChildOfClass("ScreenGui") :: ScreenGui?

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

function RewardsViewBinder:_bindHUDButton(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	local targetBtn: GuiButton? = nil

	-- 1. Look for existing RewardsButton outside of any modal
	for _, candidate in playerGui:GetDescendants() do
		if candidate:IsA("GuiButton") and (candidate.Name == "RewardsButton" or candidate.Name == "DailyButton" or candidate.Name == "RewardsOpenButton") then
			if not candidate:FindFirstAncestor("FortuneModal") and not candidate:FindFirstAncestor("WheelContainer") and not candidate:FindFirstAncestor("RewardsModal") then
				targetBtn = candidate
				break
			end
		end
	end

	-- 2. If no RewardsButton exists, clone FortuneButton / QuestsButton in RightBar
	if not targetBtn then
		local fortuneBtn = playerGui:FindFirstChild("FortuneButton", true)
			or playerGui:FindFirstChild("QuestsButton", true)
			or playerGui:FindFirstChild("QuestsPanelOpenButton", true)
			or playerGui:FindFirstChild("RebirthPanelOpenButton", true)

		if fortuneBtn and fortuneBtn:IsA("GuiButton") and fortuneBtn.Parent then
			local parentObj = fortuneBtn.Parent
			local listLayout = parentObj:FindFirstChildOfClass("UIListLayout")

			-- Find lowest existing button and max LayoutOrder in the container
			local maxLayoutOrder = 0
			local lowestBtn: GuiObject = fortuneBtn
			local maxPosY = fortuneBtn.Position.Y.Offset

			for _, child in parentObj:GetChildren() do
				if child:IsA("GuiObject") and child ~= fortuneBtn then
					if child.LayoutOrder > maxLayoutOrder then
						maxLayoutOrder = child.LayoutOrder
					end
					if child.Position.Y.Offset > maxPosY then
						maxPosY = child.Position.Y.Offset
						lowestBtn = child
					end
				end
			end
			if fortuneBtn.LayoutOrder > maxLayoutOrder then
				maxLayoutOrder = fortuneBtn.LayoutOrder
			end

			local clonedBtn = fortuneBtn:Clone()
			clonedBtn.Name = "RewardsButton"
			clonedBtn.Visible = true

			-- Position below lowest button if manually positioned
			local btnHeight = lowestBtn.Size.Y.Offset > 0 and lowestBtn.Size.Y.Offset or 50
			local btnGap = 8
			if not listLayout then
				clonedBtn.Position = UDim2.new(
					lowestBtn.Position.X.Scale,
					lowestBtn.Position.X.Offset,
					lowestBtn.Position.Y.Scale,
					lowestBtn.Position.Y.Offset + btnHeight + btnGap
				)
			end
			clonedBtn.LayoutOrder = maxLayoutOrder + 1

			-- Remove any cloned notification badge
			local oldBadge = clonedBtn:FindFirstChild("NotificationBadge") or clonedBtn:FindFirstChild("Badge")
			if oldBadge then
				oldBadge:Destroy()
			end

			-- Update text to "REWARDS"
			if clonedBtn:IsA("TextButton") then
				clonedBtn.Text = "REWARDS"
			end
			for _, desc in clonedBtn:GetDescendants() do
				if desc:IsA("TextLabel") then
					desc.Text = "REWARDS"
				end
			end

			-- Apply vibrant amber/gold gradient if present
			local gradient = clonedBtn:FindFirstChildOfClass("UIGradient")
			if gradient then
				gradient.Color = ColorSequence.new({
					ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 210, 60)),
					ColorSequenceKeypoint.new(1, Color3.fromRGB(230, 130, 15)),
				})
			else
				clonedBtn.BackgroundColor3 = Color3.fromRGB(243, 156, 18)
			end

			-- Ensure parent container expands and doesn't clip
			if parentObj:IsA("GuiObject") then
				parentObj.ClipsDescendants = false
				if listLayout and parentObj.AutomaticSize == Enum.AutomaticSize.None then
					parentObj.AutomaticSize = Enum.AutomaticSize.Y
				elseif not listLayout and parentObj.Size.Y.Offset > 0 then
					parentObj.Size = UDim2.new(parentObj.Size.X.Scale, parentObj.Size.X.Offset, parentObj.Size.Y.Scale, parentObj.Size.Y.Offset + btnHeight + btnGap)
				end
			end

			clonedBtn.Parent = parentObj
			targetBtn = clonedBtn
		end
	end

	-- 3. Ultimate fallback: Create standalone button
	if not targetBtn then
		local screenGui = playerGui:FindFirstChildOfClass("ScreenGui")
		if screenGui then
			local btn = Instance.new("TextButton")
			btn.Name = "RewardsButton"
			btn.Size = UDim2.new(0, 110, 0, 44)
			btn.Position = UDim2.new(1, -125, 0.5, 90)
			btn.BackgroundColor3 = Color3.fromRGB(243, 156, 18)
			btn.Font = Enum.Font.FredokaOne
			btn.Text = "REWARDS"
			btn.TextScaled = true
			btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			btn.ZIndex = 50
			btn.Parent = screenGui

			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 12)
			corner.Parent = btn

			local stroke = Instance.new("UIStroke")
			stroke.Thickness = 3
			stroke.Color = Color3.fromRGB(15, 15, 20)
			stroke.Parent = btn

			targetBtn = btn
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
				self:_updateUI()
			end
		end)
	end

	-- Attach Notification Badge (!) to HUD button
	local badge = targetBtn:FindFirstChild("NotificationBadge") :: Frame?
	if not badge then
		badge = Instance.new("Frame")
		badge.Name = "NotificationBadge"
		badge.AnchorPoint = Vector2.new(1, 0)
		badge.Position = UDim2.new(1, 6, 0, -6)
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

function RewardsViewBinder:_buildModalDialog(mainGui: ScreenGui): ()
	local targetGui: Instance = (self._openButton and self._openButton:FindFirstAncestorOfClass("ScreenGui")) or mainGui

	local existing = targetGui:FindFirstChild("RewardsModal", true)
		or (self._playerGui and self._playerGui:FindFirstChild("RewardsModal", true)) :: GuiObject?
	if existing then
		existing:Destroy()
	end

	-- Master Modal Container
	local modal = Instance.new("Frame")
	modal.Name = "RewardsModal"
	modal.AnchorPoint = Vector2.new(0.5, 0.5)
	modal.Position = UDim2.new(0.5, 0, 0.5, 0)
	modal.Size = UDim2.new(0, 560, 0, 500)
	modal.BackgroundColor3 = Color3.fromRGB(24, 26, 36)
	modal.Visible = false
	modal.ZIndex = 110
	modal.Parent = targetGui

	local modalCorner = Instance.new("UICorner")
	modalCorner.CornerRadius = UDim.new(0, 20)
	modalCorner.Parent = modal

	local modalStroke = Instance.new("UIStroke")
	modalStroke.Thickness = 5
	modalStroke.Color = Color3.fromRGB(15, 15, 22)
	modalStroke.Parent = modal

	-- Dynamic Responsive Scaling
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
		local scaleH = viewport.Y / 720
		local scaleW = viewport.X / 580
		uiScale.Scale = math.clamp(math.min(scaleH, scaleW), 0.54, 1.15)
	end

	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end
	updateScale()

	-- Header Banner
	local header = Instance.new("Frame")
	header.Name = "Header"
	header.Size = UDim2.new(1, 0, 0, 55)
	header.BackgroundColor3 = Color3.fromRGB(32, 35, 50)
	header.BorderSizePixel = 0
	header.ZIndex = 112
	header.Parent = modal

	local headerCorner = Instance.new("UICorner")
	headerCorner.CornerRadius = UDim.new(0, 20)
	headerCorner.Parent = header

	-- Square red [X] close button
	local exitBtn = Instance.new("TextButton")
	exitBtn.Name = "ExitButton"
	exitBtn.AnchorPoint = Vector2.new(1, 0)
	exitBtn.Position = UDim2.new(1, -12, 0, 8)
	exitBtn.Size = UDim2.new(0, 40, 0, 40)
	exitBtn.BackgroundColor3 = Color3.fromRGB(235, 59, 90)
	exitBtn.Font = Enum.Font.FredokaOne
	exitBtn.Text = "X"
	exitBtn.TextScaled = true
	exitBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	exitBtn.ZIndex = 115
	exitBtn.Parent = header

	local exitCorner = Instance.new("UICorner")
	exitCorner.CornerRadius = UDim.new(0, 10)
	exitCorner.Parent = exitBtn

	local exitStroke = Instance.new("UIStroke")
	exitStroke.Thickness = 3
	exitStroke.Color = Color3.fromRGB(15, 15, 22)
	exitStroke.Parent = exitBtn

	exitBtn.Activated:Connect(function()
		self:_closeModal()
	end)

	-- Title Label
	local title = Instance.new("TextLabel")
	title.Name = "TitleLabel"
	title.AnchorPoint = Vector2.new(0.5, 0.5)
	title.Position = UDim2.new(0.5, 0, 0.5, 0)
	title.Size = UDim2.new(0.6, 0, 0, 36)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.FredokaOne
	title.Text = "🎁 REWARDS & GIFTS"
	title.TextScaled = true
	title.TextColor3 = Color3.fromRGB(255, 215, 0)
	title.ZIndex = 113
	title.Parent = header

	local titleStroke = Instance.new("UIStroke")
	titleStroke.Thickness = 2.5
	titleStroke.Color = Color3.fromRGB(20, 20, 30)
	titleStroke.Parent = title

	-- Tab Switcher Bar
	local tabsRow = Instance.new("Frame")
	tabsRow.Name = "TabsRow"
	tabsRow.Position = UDim2.new(0, 16, 0, 62)
	tabsRow.Size = UDim2.new(1, -32, 0, 42)
	tabsRow.BackgroundTransparency = 1
	tabsRow.ZIndex = 114
	tabsRow.Parent = modal

	local tabsLayout = Instance.new("UIListLayout")
	tabsLayout.FillDirection = Enum.FillDirection.Horizontal
	tabsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	tabsLayout.Padding = UDim.new(0, 14)
	tabsLayout.Parent = tabsRow

	-- Tab 1: [📅 DAILY LOGIN (7 DAYS)]
	local dailyTabBtn = Instance.new("TextButton")
	dailyTabBtn.Name = "DailyTabBtn"
	dailyTabBtn.Size = UDim2.new(0.48, 0, 1, 0)
	dailyTabBtn.BackgroundColor3 = Color3.fromRGB(243, 156, 18)
	dailyTabBtn.Font = Enum.Font.FredokaOne
	dailyTabBtn.Text = "📅 DAILY (7 DAYS)"
	dailyTabBtn.TextScaled = true
	dailyTabBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	dailyTabBtn.ZIndex = 115
	dailyTabBtn.Parent = tabsRow

	local dailyTabCorner = Instance.new("UICorner")
	dailyTabCorner.CornerRadius = UDim.new(0, 12)
	dailyTabCorner.Parent = dailyTabBtn

	local dailyTabStroke = Instance.new("UIStroke")
	dailyTabStroke.Thickness = 3
	dailyTabStroke.Color = Color3.fromRGB(15, 15, 22)
	dailyTabStroke.Parent = dailyTabBtn

	-- Tab 2: [⏱️ TIMED REWARDS]
	local timedTabBtn = Instance.new("TextButton")
	timedTabBtn.Name = "TimedTabBtn"
	timedTabBtn.Size = UDim2.new(0.48, 0, 1, 0)
	timedTabBtn.BackgroundColor3 = Color3.fromRGB(41, 128, 185)
	timedTabBtn.Font = Enum.Font.FredokaOne
	timedTabBtn.Text = "⏱️ TIMED REWARDS"
	timedTabBtn.TextScaled = true
	timedTabBtn.TextColor3 = Color3.fromRGB(200, 220, 255)
	timedTabBtn.ZIndex = 115
	timedTabBtn.Parent = tabsRow

	local timedTabCorner = Instance.new("UICorner")
	timedTabCorner.CornerRadius = UDim.new(0, 12)
	timedTabCorner.Parent = timedTabBtn

	local timedTabStroke = Instance.new("UIStroke")
	timedTabStroke.Thickness = 3
	timedTabStroke.Color = Color3.fromRGB(15, 15, 22)
	timedTabStroke.Parent = timedTabBtn

	dailyTabBtn.Activated:Connect(function()
		self:_switchTab("Daily")
	end)

	timedTabBtn.Activated:Connect(function()
		self:_switchTab("Timed")
	end)

	-- Tab 1 Content Container (7-Day Daily Calendar)
	local dailyContent = Instance.new("Frame")
	dailyContent.Name = "DailyContent"
	dailyContent.Position = UDim2.new(0, 16, 0, 112)
	dailyContent.Size = UDim2.new(1, -32, 1, -124)
	dailyContent.BackgroundTransparency = 1
	dailyContent.Visible = true
	dailyContent.ZIndex = 114
	dailyContent.Parent = modal

	self:_buildDailyCalendarCards(dailyContent)

	-- Tab 2 Content Container (Timed Playtime Rewards)
	local timedContent = Instance.new("Frame")
	timedContent.Name = "TimedContent"
	timedContent.Position = UDim2.new(0, 16, 0, 112)
	timedContent.Size = UDim2.new(1, -32, 1, -124)
	timedContent.BackgroundTransparency = 1
	timedContent.Visible = false
	timedContent.ZIndex = 114
	timedContent.Parent = modal

	self:_buildTimedRewardsContent(timedContent)

	self._modalFrame = modal
	self._exitButton = exitBtn
	self._dailyTabBtn = dailyTabBtn
	self._timedTabBtn = timedTabBtn
	self._dailyContent = dailyContent
	self._timedContent = timedContent
end

--[[
    Builds the 7 Daily Reward cards (Days 1-4 on row 1, Days 5-7 on row 2).
]]
function RewardsViewBinder:_buildDailyCalendarCards(parent: GuiObject): ()
	local cardsContainer = Instance.new("Frame")
	cardsContainer.Name = "CardsGrid"
	cardsContainer.Size = UDim2.new(1, 0, 1, 0)
	cardsContainer.BackgroundTransparency = 1
	cardsContainer.Parent = parent

	-- Row 1: Days 1 to 4 (4 Cards)
	local row1 = Instance.new("Frame")
	row1.Name = "Row1"
	row1.Position = UDim2.new(0, 0, 0, 0)
	row1.Size = UDim2.new(1, 0, 0.48, 0)
	row1.BackgroundTransparency = 1
	row1.Parent = cardsContainer

	local row1Layout = Instance.new("UIListLayout")
	row1Layout.FillDirection = Enum.FillDirection.Horizontal
	row1Layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	row1Layout.Padding = UDim.new(0, 8)
	row1Layout.Parent = row1

	-- Row 2: Days 5 to 7 (3 Cards, with Day 7 being Grand Finale)
	local row2 = Instance.new("Frame")
	row2.Name = "Row2"
	row2.Position = UDim2.new(0, 0, 0.52, 0)
	row2.Size = UDim2.new(1, 0, 0.48, 0)
	row2.BackgroundTransparency = 1
	row2.Parent = cardsContainer

	local row2Layout = Instance.new("UIListLayout")
	row2Layout.FillDirection = Enum.FillDirection.Horizontal
	row2Layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	row2Layout.Padding = UDim.new(0, 10)
	row2Layout.Parent = row2

	for idx, reward in RewardData.DailyRewards do
		local card = Instance.new("Frame")
		card.Name = `DayCard_{reward.Day}`
		card.BackgroundColor3 = if reward.Day == 7 then Color3.fromRGB(45, 32, 60) else Color3.fromRGB(32, 35, 48)
		card.ZIndex = 116

		if reward.Day <= 4 then
			card.Size = UDim2.new(0.235, -2, 1, 0)
			card.Parent = row1
		else
			card.Size = if reward.Day == 7 then UDim2.new(0.38, 0, 1, 0) else UDim2.new(0.28, 0, 1, 0)
			card.Parent = row2
		end

		local cardCorner = Instance.new("UICorner")
		cardCorner.CornerRadius = UDim.new(0, 14)
		cardCorner.Parent = card

		local cardStroke = Instance.new("UIStroke")
		cardStroke.Thickness = if reward.Day == 7 then 3.5 else 2.5
		cardStroke.Color = if reward.Day == 7 then Color3.fromRGB(241, 196, 15) else Color3.fromRGB(48, 52, 70)
		cardStroke.Parent = card

		-- Day Header
		local dayHeader = Instance.new("TextLabel")
		dayHeader.Name = "DayHeader"
		dayHeader.Size = UDim2.new(1, 0, 0, 24)
		dayHeader.Position = UDim2.new(0, 0, 0, 4)
		dayHeader.BackgroundTransparency = 1
		dayHeader.Font = Enum.Font.FredokaOne
		dayHeader.Text = if reward.Day == 7 then "⭐ DAY 7 FINALE ⭐" else `DAY {reward.Day}`
		dayHeader.TextScaled = true
		dayHeader.TextColor3 = if reward.Day == 7 then Color3.fromRGB(255, 220, 50) else Color3.fromRGB(240, 240, 240)
		dayHeader.ZIndex = 117
		dayHeader.Parent = card

		-- Speed Label
		local speedLabel = Instance.new("TextLabel")
		speedLabel.Name = "SpeedLabel"
		speedLabel.Size = UDim2.new(1, -6, 0, 22)
		speedLabel.Position = UDim2.new(0, 3, 0, 32)
		speedLabel.BackgroundTransparency = 1
		speedLabel.Font = Enum.Font.FredokaOne
		speedLabel.Text = `🏃 +{FormatUtil.formatNumber(reward.SpeedAmount)}`
		speedLabel.TextScaled = true
		speedLabel.TextColor3 = Color3.fromRGB(46, 204, 113)
		speedLabel.ZIndex = 117
		speedLabel.Parent = card

		-- Gems Label
		local gemsLabel = Instance.new("TextLabel")
		gemsLabel.Name = "GemsLabel"
		gemsLabel.Size = UDim2.new(1, -6, 0, 22)
		gemsLabel.Position = UDim2.new(0, 3, 0, 56)
		gemsLabel.BackgroundTransparency = 1
		gemsLabel.Font = Enum.Font.FredokaOne
		gemsLabel.Text = `💎 +{FormatUtil.formatNumber(reward.GemsAmount)}`
		gemsLabel.TextScaled = true
		gemsLabel.TextColor3 = Color3.fromRGB(52, 152, 219)
		gemsLabel.ZIndex = 117
		gemsLabel.Parent = card

		-- Action / Status Button
		local actionBtn = Instance.new("TextButton")
		actionBtn.Name = "ActionBtn"
		actionBtn.AnchorPoint = Vector2.new(0.5, 1)
		actionBtn.Position = UDim2.new(0.5, 0, 1, -8)
		actionBtn.Size = UDim2.new(1, -12, 0, 32)
		actionBtn.BackgroundColor3 = Color3.fromRGB(85, 230, 25)
		actionBtn.Font = Enum.Font.FredokaOne
		actionBtn.Text = "CLAIM!"
		actionBtn.TextScaled = true
		actionBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
		actionBtn.AutoButtonColor = false
		actionBtn.ZIndex = 118
		actionBtn.Parent = card

		local btnCorner = Instance.new("UICorner")
		btnCorner.CornerRadius = UDim.new(0, 10)
		btnCorner.Parent = actionBtn

		local btnStroke = Instance.new("UIStroke")
		btnStroke.Thickness = 2.5
		btnStroke.Color = Color3.fromRGB(15, 15, 22)
		btnStroke.Parent = actionBtn

		self._dailyCardButtons[reward.Day] = actionBtn

		actionBtn.Activated:Connect(function()
			self:_onDailyClaimClicked(reward.Day)
		end)
	end
end

--[[
    Builds the Timed Playtime Rewards list and top status banner.
]]
function RewardsViewBinder:_buildTimedRewardsContent(parent: GuiObject): ()
	-- Top Status Banner (Live Session Playtime + Cycle Info)
	local banner = Instance.new("Frame")
	banner.Name = "StatusBanner"
	banner.Size = UDim2.new(1, 0, 0, 48)
	banner.Position = UDim2.new(0, 0, 0, 0)
	banner.BackgroundColor3 = Color3.fromRGB(32, 35, 50)
	banner.ZIndex = 116
	banner.Parent = parent

	local bannerCorner = Instance.new("UICorner")
	bannerCorner.CornerRadius = UDim.new(0, 14)
	bannerCorner.Parent = banner

	local bannerStroke = Instance.new("UIStroke")
	bannerStroke.Thickness = 2.5
	bannerStroke.Color = Color3.fromRGB(48, 52, 70)
	bannerStroke.Parent = banner

	local playLabel = Instance.new("TextLabel")
	playLabel.Name = "PlaytimeLabel"
	playLabel.Size = UDim2.new(0.55, 0, 1, 0)
	playLabel.Position = UDim2.new(0, 12, 0, 0)
	playLabel.BackgroundTransparency = 1
	playLabel.Font = Enum.Font.FredokaOne
	playLabel.Text = "⏱️ Playtime: 0m 00s"
	playLabel.TextScaled = true
	playLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	playLabel.TextXAlignment = Enum.TextXAlignment.Left
	playLabel.ZIndex = 117
	playLabel.Parent = banner

	local cycleLabel = Instance.new("TextLabel")
	cycleLabel.Name = "CycleLabel"
	cycleLabel.Size = UDim2.new(0.4, -12, 1, 0)
	cycleLabel.Position = UDim2.new(0.6, 0, 0, 0)
	cycleLabel.BackgroundTransparency = 1
	cycleLabel.Font = Enum.Font.FredokaOne
	cycleLabel.Text = "🌟 Cycle: 1 (Free Rebirth!)"
	cycleLabel.TextScaled = true
	cycleLabel.TextColor3 = Color3.fromRGB(255, 215, 0)
	cycleLabel.TextXAlignment = Enum.TextXAlignment.Right
	cycleLabel.ZIndex = 117
	cycleLabel.Parent = banner

	self._playtimeHeaderLabel = playLabel
	self._cycleBadgeLabel = cycleLabel

	-- Scrollable Tiers List Container
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "TiersScroll"
	scroll.Position = UDim2.new(0, 0, 0, 56)
	scroll.Size = UDim2.new(1, 0, 1, -56)
	scroll.BackgroundTransparency = 1
	scroll.ScrollBarThickness = 6
	scroll.ScrollBarImageColor3 = Color3.fromRGB(243, 156, 18)
	scroll.CanvasSize = UDim2.new(0, 0, 0, (#RewardData.PlaytimeTiers * 48) + 10)
	scroll.ZIndex = 116
	scroll.Parent = parent

	local scrollLayout = Instance.new("UIListLayout")
	scrollLayout.Padding = UDim.new(0, 6)
	scrollLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	scrollLayout.Parent = scroll

	for _, tier in RewardData.PlaytimeTiers do
		local card = Instance.new("Frame")
		card.Name = `TierCard_{tier.Tier}`
		card.Size = UDim2.new(1, -10, 0, 44)
		card.BackgroundColor3 = if tier.IsRebirthTier then Color3.fromRGB(48, 34, 65) else Color3.fromRGB(32, 35, 48)
		card.ZIndex = 117
		card.Parent = scroll

		local cardCorner = Instance.new("UICorner")
		cardCorner.CornerRadius = UDim.new(0, 10)
		cardCorner.Parent = card

		local cardStroke = Instance.new("UIStroke")
		cardStroke.Thickness = if tier.IsRebirthTier then 3 else 2
		cardStroke.Color = if tier.IsRebirthTier then Color3.fromRGB(241, 196, 15) else Color3.fromRGB(48, 52, 70)
		cardStroke.Parent = card

		-- Time Badge
		local badge = Instance.new("TextLabel")
		badge.Name = "TimeBadge"
		badge.Size = UDim2.new(0.24, 0, 1, 0)
		badge.Position = UDim2.new(0, 8, 0, 0)
		badge.BackgroundTransparency = 1
		badge.Font = Enum.Font.FredokaOne
		badge.Text = `⏱️ {tier.DisplayName}`
		badge.TextScaled = true
		badge.TextColor3 = Color3.fromRGB(255, 230, 100)
		badge.TextXAlignment = Enum.TextXAlignment.Left
		badge.ZIndex = 118
		badge.Parent = card

		-- Reward Preview Label
		local rewardLabel = Instance.new("TextLabel")
		rewardLabel.Name = "RewardPreview"
		rewardLabel.Size = UDim2.new(0.48, 0, 1, 0)
		rewardLabel.Position = UDim2.new(0.25, 0, 0, 0)
		rewardLabel.BackgroundTransparency = 1
		rewardLabel.Font = Enum.Font.FredokaOne
		if tier.IsRebirthTier then
			rewardLabel.Text = "🌟 +1 FREE REBIRTH (or 💎 5K)"
			rewardLabel.TextColor3 = Color3.fromRGB(255, 215, 0)
		else
			rewardLabel.Text = `🏃 +{FormatUtil.formatNumber(tier.SpeedAmount)}  💎 +{FormatUtil.formatNumber(tier.GemsAmount)}`
			rewardLabel.TextColor3 = Color3.fromRGB(240, 240, 240)
		end
		rewardLabel.TextScaled = true
		rewardLabel.ZIndex = 118
		rewardLabel.Parent = card

		-- Action / Claim Button
		local btn = Instance.new("TextButton")
		btn.Name = "ActionBtn"
		btn.AnchorPoint = Vector2.new(1, 0.5)
		btn.Position = UDim2.new(1, -8, 0.5, 0)
		btn.Size = UDim2.new(0.24, 0, 0, 32)
		btn.BackgroundColor3 = Color3.fromRGB(85, 230, 25)
		btn.Font = Enum.Font.FredokaOne
		btn.Text = "CLAIM"
		btn.TextScaled = true
		btn.TextColor3 = Color3.fromRGB(255, 255, 255)
		btn.AutoButtonColor = false
		btn.ZIndex = 118
		btn.Parent = card

		local btnCorner = Instance.new("UICorner")
		btnCorner.CornerRadius = UDim.new(0, 8)
		btnCorner.Parent = btn

		local btnStroke = Instance.new("UIStroke")
		btnStroke.Thickness = 2
		btnStroke.Color = Color3.fromRGB(15, 15, 22)
		btnStroke.Parent = btn

		self._timedCardButtons[tier.Tier] = btn

		btn.Activated:Connect(function()
			self:_onPlaytimeClaimClicked(tier.Tier)
		end)
	end
end

function RewardsViewBinder:_switchTab(tab: "Daily" | "Timed"): ()
	self._activeTab = tab
	SoundUtil.playSound("ClickOnUi")

	if self._dailyTabBtn and self._timedTabBtn then
		if tab == "Daily" then
			self._dailyTabBtn.BackgroundColor3 = Color3.fromRGB(243, 156, 18)
			self._dailyTabBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
			self._timedTabBtn.BackgroundColor3 = Color3.fromRGB(41, 128, 185)
			self._timedTabBtn.TextColor3 = Color3.fromRGB(200, 220, 255)

			if self._dailyContent then
				self._dailyContent.Visible = true
			end
			if self._timedContent then
				self._timedContent.Visible = false
			end
		else
			self._timedTabBtn.BackgroundColor3 = Color3.fromRGB(41, 128, 185)
			self._timedTabBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
			self._dailyTabBtn.BackgroundColor3 = Color3.fromRGB(180, 110, 15)
			self._dailyTabBtn.TextColor3 = Color3.fromRGB(230, 210, 180)

			if self._dailyContent then
				self._dailyContent.Visible = false
			end
			if self._timedContent then
				self._timedContent.Visible = true
			end
		end
	end

	self:_updateUI()
end

function RewardsViewBinder:_updateUI(): ()
	if not self._rewardController then
		return
	end

	-- 1. Update Notification Badge on HUD Button
	local hasPending = self._rewardController:HasAnyPendingReward()
	if self._badge then
		self._badge.Visible = hasPending
	end

	-- 2. Update Daily Login Cards
	local dailyStatus = self._rewardController:GetDailyStatus()
	for day = 1, 7 do
		local btn = self._dailyCardButtons[day]
		if btn then
			if dailyStatus.completed or day < dailyStatus.currentDay then
				-- Already claimed
				btn.BackgroundColor3 = Color3.fromRGB(40, 45, 55)
				btn.Text = "CLAIMED"
				btn.TextColor3 = Color3.fromRGB(46, 204, 113)
			elseif day == dailyStatus.currentDay then
				if dailyStatus.isReady then
					btn.BackgroundColor3 = Color3.fromRGB(85, 230, 25)
					btn.Text = "CLAIM!"
					btn.TextColor3 = Color3.fromRGB(255, 255, 255)
				else
					btn.BackgroundColor3 = Color3.fromRGB(60, 65, 80)
					btn.Text = FormatUtil.formatTime(dailyStatus.secondsRemaining)
					btn.TextColor3 = Color3.fromRGB(241, 196, 15)
				end
			else
				-- Locked future day
				btn.BackgroundColor3 = Color3.fromRGB(40, 45, 55)
				btn.Text = "LOCKED"
				btn.TextColor3 = Color3.fromRGB(140, 145, 160)
			end
		end
	end

	-- 3. Update Timed Playtime Tiers
	local elapsed = self._rewardController:GetCycleElapsedSeconds()
	local cycleCount = self._rewardController:GetCycleCount()

	if self._playtimeHeaderLabel then
		self._playtimeHeaderLabel.Text = `⏱️ Playtime: {FormatUtil.formatTime(elapsed)}`
	end

	if self._cycleBadgeLabel then
		if cycleCount == 0 then
			self._cycleBadgeLabel.Text = "🌟 Cycle #1 (Free Rebirth!)"
			self._cycleBadgeLabel.TextColor3 = Color3.fromRGB(255, 215, 0)
		else
			self._cycleBadgeLabel.Text = `Cycle #{cycleCount + 1} (5K Gems)`
			self._cycleBadgeLabel.TextColor3 = Color3.fromRGB(52, 152, 219)
		end
	end

	for _, tier in RewardData.PlaytimeTiers do
		local btn = self._timedCardButtons[tier.Tier]
		if btn then
			local claimed = self._rewardController:IsPlaytimeTierClaimed(tier.Tier)
			if claimed then
				btn.BackgroundColor3 = Color3.fromRGB(40, 45, 55)
				btn.Text = "CLAIMED"
				btn.TextColor3 = Color3.fromRGB(46, 204, 113)
			elseif elapsed >= tier.RequiredSeconds then
				btn.BackgroundColor3 = Color3.fromRGB(85, 230, 25)
				btn.Text = "CLAIM!"
				btn.TextColor3 = Color3.fromRGB(255, 255, 255)
			else
				local remaining = tier.RequiredSeconds - elapsed
				btn.BackgroundColor3 = Color3.fromRGB(60, 65, 80)
				btn.Text = FormatUtil.formatTime(remaining)
				btn.TextColor3 = Color3.fromRGB(241, 196, 15)
			end
		end
	end
end

function RewardsViewBinder:_onDailyClaimClicked(day: number): ()
	local dailyStatus = self._rewardController:GetDailyStatus()
	if day ~= dailyStatus.currentDay or not dailyStatus.isReady then
		SoundUtil.playSound("ClickOnUi")
		return
	end

	SoundUtil.playSound("ClickOnUi")
	self._rewardController:ClaimDailyReward()
end

function RewardsViewBinder:_onPlaytimeClaimClicked(tierNumber: number): ()
	if not self._rewardController:IsPlaytimeTierReady(tierNumber) then
		SoundUtil.playSound("ClickOnUi")
		return
	end

	SoundUtil.playSound("ClickOnUi")
	self._rewardController:ClaimPlaytimeReward(tierNumber)
end

function RewardsViewBinder:_openModal(): ()
	if self._modalFrame then
		ModalUtil.open(self._modalFrame)
		self:_updateUI()
		SoundUtil.playSound("ClickOnUi")
	end
end

function RewardsViewBinder:_closeModal(): ()
	if self._modalFrame then
		ModalUtil.close(self._modalFrame)
		SoundUtil.playSound("ClickOnUi")
	end
end

function RewardsViewBinder:_celebrateClaim(titleText: string, subText: string): ()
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
	banner.Name = "RewardWinBanner"
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Position = UDim2.new(0.5, 0, 0.42, 0)
	banner.Size = UDim2.new(0, 360, 0, 95)
	banner.BackgroundColor3 = Color3.fromRGB(20, 20, 32)
	banner.ZIndex = 260
	banner.Parent = container

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 20)
	corner.Parent = banner

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 4
	stroke.Color = Color3.fromRGB(241, 196, 15)
	stroke.Parent = banner

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Size = UDim2.new(1, 0, 0, 32)
	titleLabel.Position = UDim2.new(0, 0, 0, 10)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Enum.Font.FredokaOne
	titleLabel.Text = titleText
	titleLabel.TextScaled = true
	titleLabel.TextColor3 = Color3.fromRGB(255, 215, 0)
	titleLabel.ZIndex = 261
	titleLabel.Parent = banner

	local subLabel = Instance.new("TextLabel")
	subLabel.Size = UDim2.new(1, 0, 0, 36)
	subLabel.Position = UDim2.new(0, 0, 0, 46)
	subLabel.BackgroundTransparency = 1
	subLabel.Font = Enum.Font.FredokaOne
	subLabel.Text = subText
	subLabel.TextScaled = true
	subLabel.TextColor3 = Color3.fromRGB(46, 204, 113)
	subLabel.ZIndex = 261
	subLabel.Parent = banner

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 0.2
	uiScale.Parent = banner

	TweenService:Create(uiScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1.2,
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
		TweenService:Create(subLabel, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1 }):Play()

		fadeTween:Play()
		fadeTween.Completed:Once(function()
			banner:Destroy()
		end)
	end)
end

function RewardsViewBinder:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
end

return RewardsViewBinder
