--!strict
--[[
    QuestsViewBinder.luau
    Full modal view binder for QuestsPanel:
    - Binds HUD Quests open button and Exit button via ModalUtil
    - Interactive Daily (Orange) / Weekly (Purple) tab switching
    - Live countdown timers (23:59:59 for Daily / 6d 23h 59m for Weekly)
    - Dynamic quest card instantiation into QuestContainer and RewardCotainer using ReplicatedStorage.UiElements
    - Visual progress bar fills, unit formatting, and 3-state Collect buttons (Disabled, Ready, Claimed)
    - Seamless celebration SFX and floating +Gems feedback upon collection
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local ModalUtil = require(script.Parent.ModalUtil)
local NotificationBadgeUtil = require(script.Parent.NotificationBadgeUtil)
local QuestData = require(ReplicatedStorage.Shared.Config.QuestData)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local StepFeedbackViewBinder = require(script.Parent.StepFeedbackViewBinder)

local localPlayer = Players.LocalPlayer

type QuestIconConfig = {
	AssetId: string,
	Size: UDim2,
	Position: UDim2,
}

local QUEST_ICONS: { [string]: QuestIconConfig } = {
	["Ramps"] = {
		AssetId = "rbxassetid://139677123216321",
		Size = UDim2.new(0.222, 0, 0.391, 0),
		Position = UDim2.new(0.028, 0, 0.09, 0),
	},
	["Hoops"] = {
		AssetId = "rbxassetid://122153682917865",
		Size = UDim2.new(0.192, 0, 0.4, 0),
		Position = UDim2.new(0.055, 0, 0.076, 0),
	},
	["Playtime"] = {
		AssetId = "rbxassetid://139861420653800",
		Size = UDim2.new(0.208, 0, 0.454, 0),
		Position = UDim2.new(0.028, 0, 0.029, 0),
	},
	["Speed"] = {
		AssetId = "rbxassetid://99216454320853",
		Size = UDim2.new(0.235, 0, 0.489, 0),
		Position = UDim2.new(0.003, 0, 0.04, 0),
	},
	["Races"] = {
		AssetId = "rbxassetid://72566372852000",
		Size = UDim2.new(0.235, 0, 0.489, 0),
		Position = UDim2.new(0.019, 0, 0.026, 0),
	},
}

type QuestDisplayItem = {
	Definition: QuestData.QuestDefinition,
	Progress: number,
	Target: number,
	Claimed: boolean,
	IsCompleted: boolean,
}

local QuestsViewBinder = {}
QuestsViewBinder.__index = QuestsViewBinder

function QuestsViewBinder.new(dataController: any, questController: any)
	local self = setmetatable({}, QuestsViewBinder)
	self._dataController = dataController
	self._questController = questController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- Cached UI references
	self._openButton = nil :: GuiButton?
	self._badge = nil :: GuiObject?
	self._modalFrame = nil :: GuiObject?
	self._exitButton = nil :: GuiButton?
	self._dailyTabButton = nil :: GuiButton?
	self._weeklyTabButton = nil :: GuiButton?
	self._dailyTabContainer = nil :: GuiObject?
	self._weeklyTabContainer = nil :: GuiObject?
	self._headingLabel = nil :: TextLabel?
	self._timerLabel = nil :: TextLabel?
	self._questContainer = nil :: GuiObject?
	self._rewardContainer = nil :: GuiObject?

	-- Templates
	self._questTemplate = nil :: GuiObject?
	self._rewardTemplate = nil :: GuiObject?

	-- State
	self._activeCategory = "Daily" :: "Daily" | "Weekly"
	self._openConn = nil :: RBXScriptConnection?
	self._exitConn = nil :: RBXScriptConnection?
	self._dailyTabConn = nil :: RBXScriptConnection?
	self._weeklyTabConn = nil :: RBXScriptConnection?
	self._cardButtons = {} :: { [GuiButton]: RBXScriptConnection }

	return self
end

function QuestsViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- Dynamic rebinding on GUI rebuild
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			if descendant.Name == "QuestsPanel" or descendant.Name == "QuestsPanelOpenButton" or descendant.Name == "QuestsButton" then
				task.defer(function()
					self:_attemptBind()
					self:_renderActiveQuests()
				end)
			end
		end)
	)

	-- Event listeners
	self._questController.QuestsUpdated:Connect(function()
		self:_renderActiveQuests()
	end)

	self._questController.QuestClaimed:Connect(function(questId, gemsAwarded)
		self:_playClaimFeedback(questId, gemsAwarded)
		self:_renderActiveQuests()
	end)

	self._dataController.ProfileLoaded:Connect(function()
		self:_renderActiveQuests()
	end)
end

function QuestsViewBinder:Start(): ()
	self:_attemptBind()
	self:_renderActiveQuests()

	-- Ensure modal starts closed
	if self._modalFrame then
		self._modalFrame.Visible = false
	end

	-- Live countdown ticker & badge refresh loop
	local lastTicker = 0
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function()
			local now = os.clock()
			if (now - lastTicker) >= 0.5 then
				lastTicker = now
				self:_updateTimer()
				self:_updateBadge()
			end
		end)
	)
end

--[[
    Finds and binds all elements inside QuestsPanel and HUD buttons.
]]
function QuestsViewBinder:_attemptBind(): ()
	if not self._playerGui then
		return
	end

	-- 1. Find HUD Open Button
	if not self._openButton or not self._openButton:IsDescendantOf(self._playerGui) then
		local hudOpen = self._playerGui:FindFirstChild("QuestsOpenButton", true)
			or self._playerGui:FindFirstChild("QuestsPanelOpenButton", true)
			or self._playerGui:FindFirstChild("QuestsButton", true)
			or self._playerGui:FindFirstChild("QuestButton", true)

		if not hudOpen then
			-- Search in RightPanel / RightBar
			local rightPanel = self._playerGui:FindFirstChild("RightPanel", true)
			if rightPanel then
				for _, desc in ipairs(rightPanel:GetDescendants()) do
					if desc:IsA("GuiButton") and (string.find(desc.Name:lower(), "quest") or string.find(desc.Name:lower(), "quests")) then
						hudOpen = desc
						break
					end
				end
			end
		end

		if hudOpen and hudOpen:IsA("GuiButton") then
			self._openButton = hudOpen
			self._badge = NotificationBadgeUtil.findBadge(hudOpen, "Quests")

			if self._openConn then
				self._openConn:Disconnect()
			end
			self._openConn = hudOpen.Activated:Connect(function()
				if self._modalFrame then
					ModalUtil.toggle(self._modalFrame)
					if self._modalFrame.Visible then
						self:_renderActiveQuests()
						self:_updateTimer()
					end
				end
			end)
		end
	end

	-- 2. Find QuestsPanel
	local panel = self._playerGui:FindFirstChild("QuestsPanel", true)
	if not panel then
		return
	end

	local frame = panel:FindFirstChild("Frame") or panel :: Instance
	self._modalFrame = panel:IsA("GuiObject") and panel or (frame:IsA("GuiObject") and frame or nil)

	-- 3. Exit Button
	local exitBtn = frame:FindFirstChild("Exit", true) :: GuiButton?
	if exitBtn and exitBtn ~= self._exitButton then
		self._exitButton = exitBtn
		if self._exitConn then
			self._exitConn:Disconnect()
		end
		self._exitConn = exitBtn.Activated:Connect(function()
			if self._modalFrame then
				ModalUtil.close(self._modalFrame)
			end
		end)
	end

	-- 4. Daily and Weekly Tab Buttons
	local dailyTab = frame:FindFirstChild("DailyQuests", true)
	if dailyTab then
		self._dailyTabContainer = dailyTab:IsA("GuiObject") and dailyTab or nil
		local dailyBtn = dailyTab:IsA("GuiButton") and dailyTab or dailyTab:FindFirstChildWhichIsA("GuiButton", true)
		if dailyBtn and dailyBtn ~= self._dailyTabButton then
			self._dailyTabButton = dailyBtn
			if self._dailyTabConn then
				self._dailyTabConn:Disconnect()
			end
			self._dailyTabConn = dailyBtn.Activated:Connect(function()
				self:_switchCategory("Daily")
			end)
		end
	end

	local weeklyTab = frame:FindFirstChild("WeeklyQuests", true)
	if weeklyTab then
		self._weeklyTabContainer = weeklyTab:IsA("GuiObject") and weeklyTab or nil
		local weeklyBtn = weeklyTab:IsA("GuiButton") and weeklyTab or weeklyTab:FindFirstChildWhichIsA("GuiButton", true)
		if weeklyBtn and weeklyBtn ~= self._weeklyTabButton then
			self._weeklyTabButton = weeklyBtn
			if self._weeklyTabConn then
				self._weeklyTabConn:Disconnect()
			end
			self._weeklyTabConn = weeklyBtn.Activated:Connect(function()
				self:_switchCategory("Weekly")
			end)
		end
	end

	-- 5. Heading and Timer TextLabels
	local questsBg = frame:FindFirstChild("QuestsBackground", true) or frame
	local heading = questsBg:FindFirstChild("Heading", true) :: TextLabel?
	if heading then
		self._headingLabel = heading
	end

	local timer = questsBg:FindFirstChild("Timer", true) :: TextLabel?
	if timer then
		self._timerLabel = timer
	end

	-- 6. QuestContainer and RewardContainer
	local scrollingFrame = frame:FindFirstChild("ScrollingFrame", true)
	if scrollingFrame then
		local qCont = scrollingFrame:FindFirstChild("QuestContainer") :: GuiObject?
		local rCont = (scrollingFrame:FindFirstChild("RewardCotainer") or scrollingFrame:FindFirstChild("RewardContainer")) :: GuiObject?

		if qCont then
			self._questContainer = qCont
		end
		if rCont then
			self._rewardContainer = rCont
		end
	end

	-- 7. Resolve Card Templates (from ReplicatedStorage.UiElements or existing container items)
	self:_resolveTemplates()
end

--[[
    Resolves or caches templates for Quest and Reward cards, and cleans up static preview cards.
]]
function QuestsViewBinder:_resolveTemplates(): ()
	-- Check ReplicatedStorage.UiElements
	local uiElements = ReplicatedStorage:FindFirstChild("UiElements")
	if uiElements then
		local qElem = uiElements:FindFirstChild("Quest") or uiElements:FindFirstChild("QuestCard")
		if qElem and qElem:IsA("GuiObject") then
			self._questTemplate = qElem:Clone()
		end

		local rElem = uiElements:FindFirstChild("Reward") or uiElements:FindFirstChild("RewardCard")
		if rElem and rElem:IsA("GuiObject") then
			self._rewardTemplate = rElem:Clone()
		end
	end

	-- Fallback to existing preview items in containers if not found in ReplicatedStorage
	if not self._questTemplate and self._questContainer then
		for _, child in ipairs(self._questContainer:GetChildren()) do
			if child:IsA("GuiObject") and not child:IsA("UIListLayout") and not child:IsA("UIPadding") and not child:IsA("UIAspectRatioConstraint") then
				if string.sub(child.Name, 1, 6) ~= "Quest_" then
					local clone = child:Clone()
					clone.Visible = true
					self._questTemplate = clone
					break
				end
			end
		end
	end

	if not self._rewardTemplate and self._rewardContainer then
		for _, child in ipairs(self._rewardContainer:GetChildren()) do
			if child:IsA("GuiObject") and not child:IsA("UIListLayout") and not child:IsA("UIPadding") and not child:IsA("UIAspectRatioConstraint") then
				if string.sub(child.Name, 1, 7) ~= "Reward_" then
					local clone = child:Clone()
					clone.Visible = true
					self._rewardTemplate = clone
					break
				end
			end
		end
	end

	-- Immediately remove any static preview dummy cards from containers
	self:_cleanupPreviewCards()
end

--[[
    Deletes any static design preview cards that do not belong to dynamic quest generation.
]]
function QuestsViewBinder:_cleanupPreviewCards(): ()
	if self._questContainer then
		for _, child in ipairs(self._questContainer:GetChildren()) do
			if child:IsA("GuiObject") and not child:IsA("UIListLayout") and not child:IsA("UIPadding") and not child:IsA("UIAspectRatioConstraint") then
				if string.sub(child.Name, 1, 6) ~= "Quest_" then
					child:Destroy()
				end
			end
		end
	end

	if self._rewardContainer then
		for _, child in ipairs(self._rewardContainer:GetChildren()) do
			if child:IsA("GuiObject") and not child:IsA("UIListLayout") and not child:IsA("UIPadding") and not child:IsA("UIAspectRatioConstraint") then
				if string.sub(child.Name, 1, 7) ~= "Reward_" then
					child:Destroy()
				end
			end
		end
	end
end

--[[
    Switches between Daily and Weekly categories.
]]
function QuestsViewBinder:_switchCategory(category: "Daily" | "Weekly"): ()
	if self._activeCategory == category then
		return
	end
	self._activeCategory = category

	-- Sound feedback
	SoundUtil.playClick()

	self:_updateTabVisuals()
	self:_renderActiveQuests()
	self:_updateTimer()
end

local TAB_COLOR_DARK_ORANGE = Color3.fromRGB(204, 85, 0)
local TAB_COLOR_DARK_PURPLE = Color3.fromRGB(110, 30, 165)
local TAB_COLOR_UNSELECTED = Color3.fromRGB(80, 80, 80)

--[[
    Updates visual highlight / selection styling on Daily & Weekly tabs.
]]
function QuestsViewBinder:_updateTabVisuals(): ()
	-- Always ensure heading label is fresh
	local heading = self._headingLabel
	if not heading or not heading:IsDescendantOf(self._playerGui :: PlayerGui) then
		local panel = self._playerGui and self._playerGui:FindFirstChild("QuestsPanel", true)
		if panel then
			local questsBg = panel:FindFirstChild("QuestsBackground", true) or panel
			heading = questsBg:FindFirstChild("Heading", true) :: TextLabel?
			if heading then
				self._headingLabel = heading
			end
		end
	end

	if heading and heading:IsA("TextLabel") then
		if self._activeCategory == "Daily" then
			heading.Text = "New Daily Quests:"
		else
			heading.Text = "New Weekly Quests:"
		end
	end

	local function applyTabStroke(guiObj: GuiObject?, isSelected: boolean, activeColor: Color3)
		if not guiObj then
			return
		end
		local stroke = guiObj:FindFirstChildWhichIsA("UIStroke")
		if not stroke and isSelected then
			stroke = Instance.new("UIStroke")
			stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			stroke.Parent = guiObj
		end
		if stroke then
			stroke.Color = isSelected and activeColor or TAB_COLOR_UNSELECTED
			stroke.Thickness = isSelected and 3 or 1
			stroke.Transparency = isSelected and 0 or 0.4
		end
	end

	local isDaily = self._activeCategory == "Daily"
	local isWeekly = self._activeCategory == "Weekly"

	-- Visual highlight on Daily tab container & button (Dark Orange when selected)
	applyTabStroke(self._dailyTabContainer, isDaily, TAB_COLOR_DARK_ORANGE)
	if self._dailyTabButton and self._dailyTabButton ~= self._dailyTabContainer then
		applyTabStroke(self._dailyTabButton, isDaily, TAB_COLOR_DARK_ORANGE)
	end

	-- Visual highlight on Weekly tab container & button (Dark Purple when selected)
	applyTabStroke(self._weeklyTabContainer, isWeekly, TAB_COLOR_DARK_PURPLE)
	if self._weeklyTabButton and self._weeklyTabButton ~= self._weeklyTabContainer then
		applyTabStroke(self._weeklyTabButton, isWeekly, TAB_COLOR_DARK_PURPLE)
	end
end

--[[
    Updates live countdown timer string.
]]
function QuestsViewBinder:_updateTimer(): ()
	if not self._timerLabel then
		return
	end

	local seconds = self._questController:GetRemainingSeconds(self._activeCategory)
	if self._activeCategory == "Daily" then
		-- Format as HH:MM:SS
		local hours = math.floor(seconds / 3600)
		local mins = math.floor((seconds % 3600) / 60)
		local secs = math.floor(seconds % 60)
		self._timerLabel.Text = string.format("%02d:%02d:%02d", hours, mins, secs)
	else
		-- Format as Xd Xh Xm Xs
		local days = math.floor(seconds / 86400)
		local hours = math.floor((seconds % 86400) / 3600)
		local mins = math.floor((seconds % 3600) / 60)
		local secs = math.floor(seconds % 60)
		if days > 0 then
			self._timerLabel.Text = string.format("%dd %02dh %02dm", days, hours, mins)
		else
			self._timerLabel.Text = string.format("%02d:%02d:%02d", hours, mins, secs)
		end
	end
end

--[[
    Dynamically renders or updates all quest progress cards and reward claim cards in-place.
]]
function QuestsViewBinder:_renderActiveQuests(): ()
	self:_attemptBind()
	self:_updateTabVisuals()
	self:_updateBadge()

	if not self._questContainer or not self._rewardContainer then
		return
	end

	if not self._questTemplate or not self._rewardTemplate then
		return
	end

	-- Remove any rogue static preview dummy items
	self:_cleanupPreviewCards()

	local quests = self._questController:GetQuests(self._activeCategory)
	local activeQuestIds: { [string]: boolean } = {}

	for i, qItem in ipairs(quests) do
		local def = qItem.Definition
		activeQuestIds[def.Id] = true

		-- 1. Get or Create Left Quest Card
		local cardName = `Quest_{def.Id}`
		local questCard = self._questContainer:FindFirstChild(cardName) :: GuiObject?
		if not questCard then
			questCard = self._questTemplate:Clone()
			questCard.Name = cardName
			questCard.Parent = self._questContainer
		end
		questCard.LayoutOrder = i
		questCard.Visible = true

		self:_populateQuestCard(questCard, qItem)

		-- 2. Get or Create Right Reward Card
		local rewardName = `Reward_{def.Id}`
		local rewardCard = self._rewardContainer:FindFirstChild(rewardName) :: GuiObject?
		if not rewardCard then
			rewardCard = self._rewardTemplate:Clone()
			rewardCard.Name = rewardName
			rewardCard.Parent = self._rewardContainer
		end
		rewardCard.LayoutOrder = i
		rewardCard.Visible = true

		self:_populateRewardCard(rewardCard, qItem)
	end

	-- Hide cards from inactive tab
	for _, child in ipairs(self._questContainer:GetChildren()) do
		if child:IsA("GuiObject") and string.sub(child.Name, 1, 6) == "Quest_" then
			local id = string.sub(child.Name, 7)
			if not activeQuestIds[id] then
				child.Visible = false
			end
		end
	end

	for _, child in ipairs(self._rewardContainer:GetChildren()) do
		if child:IsA("GuiObject") and string.sub(child.Name, 1, 7) == "Reward_" then
			local id = string.sub(child.Name, 8)
			if not activeQuestIds[id] then
				child.Visible = false
			end
		end
	end
end

--[[
    Populates visual progress, title, goal text, and fill bar on a Left Quest card.
]]
function QuestsViewBinder:_populateQuestCard(card: GuiObject, qItem: QuestDisplayItem): ()
	local def = qItem.Definition
	local progress = qItem.Progress
	local target = qItem.Target

	-- 1. Resolve direct TextLabels for Title and GoalText
	local directLabels: { TextLabel } = {}
	for _, child in ipairs(card:GetChildren()) do
		if child:IsA("TextLabel") then
			table.insert(directLabels, child)
		end
	end

	-- Sort by vertical position (Top is Title, Bottom is GoalText)
	table.sort(directLabels, function(a, b)
		return a.Position.Y.Scale < b.Position.Y.Scale
	end)

	if #directLabels >= 2 then
		directLabels[1].Text = def.Title
		directLabels[2].Text = def.GoalText
	elseif #directLabels == 1 then
		directLabels[1].Text = def.Title
	end

	-- 2. Resolve QuestProgressBar and Fill Image
	local progressBar = card:FindFirstChild("QuestProgressBar", true) :: GuiObject?
	if progressBar then
		-- Ensure bar clips descendants so rounded corners stay clean
		progressBar.ClipsDescendants = true

		local fillImage = progressBar:FindFirstChildOfClass("ImageLabel") :: ImageLabel?
		local ratio = math.clamp(progress / math.max(1, target), 0, 1)

		if fillImage then
			fillImage.ZIndex = 2
			-- Tween fill smoothly to new ratio
			TweenService:Create(fillImage, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = UDim2.new(ratio, 0, 1, 0),
			}):Play()
			fillImage.Visible = ratio > 0.001
		end

		-- Format progress string e.g. "12k / 50k Speed" or "4 / 30 Hoops"
		local formattedProgress = FormatUtil.formatNumber(progress)
		local formattedTarget = FormatUtil.formatNumber(target)
		local progressStr = `{formattedProgress} / {formattedTarget} {def.UnitLabel}`

		-- Resolve inner TextLabel inside progress bar (single centered label)
		local innerLabels: { TextLabel } = {}
		for _, child in ipairs(progressBar:GetChildren()) do
			if child:IsA("TextLabel") then
				table.insert(innerLabels, child)
			end
		end

		if #innerLabels == 1 then
			innerLabels[1].Text = progressStr
			innerLabels[1].Visible = true
			innerLabels[1].ZIndex = 3
		elseif #innerLabels >= 2 then
			-- Sort and hide secondary label if extra exists
			table.sort(innerLabels, function(a, b)
				return a.Position.X.Scale < b.Position.X.Scale
			end)
			innerLabels[1].Visible = false
			innerLabels[2].Text = progressStr
			innerLabels[2].Visible = true
			innerLabels[2].ZIndex = 3
		end
	end

	-- 3. Resolve and configure QuestImage (exact name match)
	local questImage = card:FindFirstChild("QuestImage", true)
	if questImage then
		local iconConfig = QUEST_ICONS[def.EventType]
		if iconConfig then
			if questImage:IsA("ImageLabel") or questImage:IsA("ImageButton") then
				questImage.Image = iconConfig.AssetId
			end
			if questImage:IsA("GuiObject") then
				questImage.Size = iconConfig.Size
				questImage.Position = iconConfig.Position
				questImage.Visible = true
			end
		end
	end
end

--[[
    Populates reward gems label and wires 3-state Collect button on a Right Reward card.
]]
function QuestsViewBinder:_populateRewardCard(card: GuiObject, qItem: QuestDisplayItem): ()
	local def = qItem.Definition
	local isCompleted = qItem.IsCompleted
	local isClaimed = qItem.Claimed

	-- 1. Reward Gems Label
	local gemsRewardLabel = card:FindFirstChild("GemsReward", true) :: TextLabel?

	-- Check if there's already a static label displaying "Gems"
	local hasStaticGems = false
	for _, child in ipairs(card:GetChildren()) do
		if child:IsA("TextLabel") and child ~= gemsRewardLabel and string.lower(child.Text) == "gems" then
			hasStaticGems = true
			break
		end
	end

	if gemsRewardLabel then
		if hasStaticGems then
			gemsRewardLabel.Text = `+{FormatUtil.formatNumber(def.RewardGems)}`
		else
			gemsRewardLabel.Text = `+{FormatUtil.formatNumber(def.RewardGems)} Gems`
		end
	else
		-- Fallback search across descendants
		for _, desc in ipairs(card:GetDescendants()) do
			if desc:IsA("TextLabel") and desc.Name ~= "CollectButton" and desc.Name ~= "Collect" then
				if string.find(desc.Text, "%+") or string.find(desc.Name:lower(), "gem") then
					desc.Text = `+{FormatUtil.formatNumber(def.RewardGems)}`
					break
				end
			end
		end
	end

	-- 2. Collect Button
	local collectBtn = card:FindFirstChild("CollectButton", true)
		or card:FindFirstChild("Collect", true)
		or card:FindFirstChild("ClaimButton", true)
		or card:FindFirstChildWhichIsA("GuiButton", true)

	if not collectBtn or not collectBtn:IsA("GuiButton") then
		return
	end

	local btnText = collectBtn:FindFirstChildWhichIsA("TextLabel", true)

	if isClaimed then
		-- State A: CLAIMED
		collectBtn.AutoButtonColor = false
		collectBtn.Active = false
		if collectBtn:IsA("ImageButton") or collectBtn:IsA("TextButton") then
			collectBtn.BackgroundColor3 = Color3.fromRGB(100, 100, 100)
		end
		if btnText then
			btnText.Text = "Claimed"
			btnText.TextColor3 = Color3.fromRGB(200, 200, 200)
		elseif collectBtn:IsA("TextButton") then
			collectBtn.Text = "Claimed"
		end
	elseif isCompleted then
		-- State B: READY TO COLLECT (Vibrant Green)
		collectBtn.AutoButtonColor = true
		collectBtn.Active = true
		if collectBtn:IsA("ImageButton") or collectBtn:IsA("TextButton") then
			collectBtn.BackgroundColor3 = Color3.fromRGB(46, 204, 113)
		end
		if btnText then
			btnText.Text = "Collect"
			btnText.TextColor3 = Color3.fromRGB(255, 255, 255)
		elseif collectBtn:IsA("TextButton") then
			collectBtn.Text = "Collect"
		end

		if self._cardButtons[collectBtn] then
			self._cardButtons[collectBtn]:Disconnect()
			self._cardButtons[collectBtn] = nil
		end

		-- Connect claim click
		local conn = collectBtn.Activated:Connect(function()
			collectBtn.Active = false
			SoundUtil.playClick()

			-- Bounce button tween
			local originalSize = collectBtn.Size
			TweenService:Create(collectBtn, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = UDim2.new(originalSize.X.Scale * 1.08, 0, originalSize.Y.Scale * 1.08, 0),
			}):Play()

			task.delay(0.08, function()
				TweenService:Create(collectBtn, TweenInfo.new(0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
					Size = originalSize,
				}):Play()
			end)

			local success, message, reward = self._questController:ClaimQuest(def.Id)
			if not success then
				collectBtn.Active = true
				print(`[QuestsViewBinder] Claim failed: {message}`)
			end
		end)

		self._cardButtons[collectBtn] = conn
	else
		if self._cardButtons[collectBtn] then
			self._cardButtons[collectBtn]:Disconnect()
			self._cardButtons[collectBtn] = nil
		end
		-- State C: IN PROGRESS (Disabled)
		collectBtn.AutoButtonColor = false
		collectBtn.Active = false
		if collectBtn:IsA("ImageButton") or collectBtn:IsA("TextButton") then
			collectBtn.BackgroundColor3 = Color3.fromRGB(150, 150, 150)
		end
		if btnText then
			btnText.Text = "Collect"
			btnText.TextColor3 = Color3.fromRGB(220, 220, 220)
		elseif collectBtn:IsA("TextButton") then
			collectBtn.Text = "Collect"
		end
	end
end

--[[
    Plays celebration sound and displays persistent floating +Gems toast upon collection.
]]
function QuestsViewBinder:_playClaimFeedback(questId: string, gemsAwarded: number): ()
	local def = QuestData.getQuest(questId)
	local questTitle = def and def.Title or "Quest"

	-- Play celebration SFX
	task.spawn(function()
		local sound = Instance.new("Sound")
		sound.SoundId = "rbxassetid://9114223170"
		sound.Volume = 1.0
		sound.PlaybackSpeed = 1.2
		sound.Parent = SoundService
		sound:Play()
		sound.Ended:Once(function()
			sound:Destroy()
		end)
	end)

	-- Show floating notification
	local feedbackBinder = StepFeedbackViewBinder.getInstance()
	if feedbackBinder and feedbackBinder.DisplayGradientPillToast then
		feedbackBinder:DisplayGradientPillToast(
			`🎯 {questTitle} Complete! +{FormatUtil.formatNumber(gemsAwarded)} Gems 💎`,
			Color3.fromRGB(0, 220, 255),
			Color3.fromRGB(0, 150, 255)
		)
	end
end

function QuestsViewBinder:_updateBadge(): ()
	if not self._badge or not self._badge.Parent then
		if self._openButton then
			self._badge = NotificationBadgeUtil.findBadge(self._openButton, "Quests")
		end
	end
	local hasUnclaimed = self._questController and self._questController:HasUnclaimedCompletedQuests()
	NotificationBadgeUtil.update(self._badge, hasUnclaimed == true)
end

function QuestsViewBinder:Destroy(): ()
	for _, conn in ipairs(self._connections) do
		conn:Disconnect()
	end
	table.clear(self._connections)

	for _, conn in pairs(self._cardButtons) do
		conn:Disconnect()
	end
	table.clear(self._cardButtons)

	if self._openConn then
		self._openConn:Disconnect()
	end
	if self._exitConn then
		self._exitConn:Disconnect()
	end
	if self._dailyTabConn then
		self._dailyTabConn:Disconnect()
	end
	if self._weeklyTabConn then
		self._weeklyTabConn:Disconnect()
	end
end

return QuestsViewBinder
