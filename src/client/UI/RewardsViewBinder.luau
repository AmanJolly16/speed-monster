--!strict
--[[
    RewardsViewBinder.luau
    Authoritative UI View Binder for:
    - Studio-designed Daily Rewards Modal (DailyAndTimedRewards.DailyRewards)
        * 7-Day First-Time Sequence Cards (1stDailyReward .. 7thDailyReward)
        * State-driven Visibility:
            - Claimed: AfterClaimed = true, ClaimButton = false
            - Claimable: AfterClaimed = false, ClaimButton = true
            - Locked / Cooldown: AfterClaimed = false, ClaimButton = false
    - Studio-designed Timed Rewards Modal (DailyAndTimedRewards.TimedRewards)
        * 8 Timed Reward Cards (1stTimedReward .. 8thTimedReward)
        * State-driven Visibility:
            - Pending / Counting Down: RedGiftImage = true, TimerToGetTimedGift = true (MM:SS), ClaimButton = false, RewardIcon = false
            - Claimable: RedGiftImage = true, TimerToGetTimedGift = false, ClaimButton = true, RewardIcon = false
            - Claimed: RewardIcon = true, RedGiftImage = false, TimerToGetTimedGift = false, ClaimButton = false
    - RightBar HUD Buttons & Dynamic Notification Badges (!)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local RewardData = require(ReplicatedStorage.Shared.Config.RewardData)
local ModalUtil = require(script.Parent.ModalUtil)
local NotificationBadgeUtil = require(script.Parent.NotificationBadgeUtil)

local localPlayer = Players.LocalPlayer

type DailyRewardCard = {
	Frame: GuiObject,
	AfterClaimed: GuiObject?,
	ClaimButton: GuiObject?,
	ClaimConn: RBXScriptConnection?,
	FrameConn: RBXScriptConnection?,
	DayLabel: TextLabel?,
	RewardLabel: TextLabel?,
}

type TimedRewardCard = {
	Frame: GuiObject,
	RedGiftImage: GuiObject?,
	RewardIcon: GuiObject?,
	TimerToGetTimedGift: TextLabel?,
	ClaimButton: GuiButton?,
	ClaimLabel: TextLabel?,
	ClaimConn: RBXScriptConnection?,
	FrameConn: RBXScriptConnection?,
}

local function findFlexibleChild(parent: Instance, patterns: { string }): GuiObject?
	for _, pattern in ipairs(patterns) do
		local exact = parent:FindFirstChild(pattern, true)
		if exact and exact:IsA("GuiObject") then
			return exact
		end
	end

	for _, desc in ipairs(parent:GetDescendants()) do
		if desc:IsA("GuiObject") then
			local nameLower = string.lower(desc.Name)
			for _, pattern in ipairs(patterns) do
				local pLower = string.lower(pattern)
				if nameLower == pLower or string.find(nameLower, pLower) then
					return desc
				end
			end
		end
	end

	return nil
end

--[[
    Re-anchors a GuiObject to center (0.5, 0.5) while preserving its exact absolute visual position on screen.
    This ensures that UIScale expansion scales symmetrically outward on the Z-axis without drifting downwards or sideways.
]]
local function centerAnchorPoint(guiObj: GuiObject): ()
	if guiObj:GetAttribute("AnchorCentered") then
		return
	end
	guiObj:SetAttribute("AnchorCentered", true)

	local currentAnchor = guiObj.AnchorPoint
	if currentAnchor.X == 0.5 and currentAnchor.Y == 0.5 then
		return
	end

	local currentPos = guiObj.Position
	local currentSize = guiObj.Size

	local deltaX = 0.5 - currentAnchor.X
	local deltaY = 0.5 - currentAnchor.Y

	guiObj.AnchorPoint = Vector2.new(0.5, 0.5)
	guiObj.Position = UDim2.new(
		currentPos.X.Scale + deltaX * currentSize.X.Scale,
		currentPos.X.Offset + deltaX * currentSize.X.Offset,
		currentPos.Y.Scale + deltaY * currentSize.Y.Scale,
		currentPos.Y.Offset + deltaY * currentSize.Y.Offset
	)
end

local RewardsViewBinder = {}
RewardsViewBinder.__index = RewardsViewBinder

function RewardsViewBinder.new(dataController: any, rewardController: any)
	local self = setmetatable({}, RewardsViewBinder)
	self._dataController = dataController
	self._rewardController = rewardController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- HUD Buttons & Badges (in RightPanel.RightBar)
	self._dailyOpenBtn = nil :: GuiButton?
	self._dailyOpenConn = nil :: RBXScriptConnection?
	self._dailyBadge = nil :: GuiObject?

	self._timedOpenBtn = nil :: GuiButton?
	self._timedOpenConn = nil :: RBXScriptConnection?
	self._timedBadge = nil :: GuiObject?
	self._timedHudTimerLabel = nil :: TextLabel?

	-- Studio Daily Rewards Modal references
	self._dailyModalFrame = nil :: GuiObject?
	self._dailyExitBtn = nil :: GuiButton?
	self._dailyExitConn = nil :: RBXScriptConnection?
	self._dailyTimerLabel = nil :: TextLabel?
	self._dailyCards = {} :: { [number]: DailyRewardCard }

	-- Studio Timed Rewards Modal references
	self._timedModalFrame = nil :: GuiObject?
	self._timedExitBtn = nil :: GuiButton?
	self._timedExitConn = nil :: RBXScriptConnection?
	self._timedTimerLabel = nil :: TextLabel?
	self._timedCards = {} :: { [number]: TimedRewardCard }
	self._buttonShakeThreads = {} :: { [number]: thread }
	self._buttonShakeTweens = {} :: { [number]: Tween }

	return self
end

function RewardsViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- Re-bind when GUI is reconstructed or respawn occurs
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			if
				descendant:IsA("GuiButton")
				or descendant:IsA("ScreenGui")
				or descendant.Name == "DailyAndTimedRewards"
				or descendant.Name == "DailyRewards"
				or descendant.Name == "TimedRewards"
				or descendant.Name == "RightBar"
				or descendant.Name == "RightPanel"
			then
				task.defer(function()
					self:_bindStudioRewards()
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
			local msg = if reward.GemsAmount > 0
				then `+{FormatUtil.formatNumber(reward.GemsAmount)} Gems`
				else reward.Description
			self:_celebrateClaim(`🎉 Claimed Day {reward.Day}!`, msg)
		end)

		self._rewardController.PlaytimeClaimed:Connect(function(tierNumber: number, awardedSpeed: number?, awardedGems: number?)
			local tier = RewardData.PlaytimeTiers[tierNumber]
			if tier then
				local speed = awardedSpeed or tier.SpeedAmount
				local gems = awardedGems or tier.GemsAmount
				local rewardParts = {}
				if speed > 0 then
					table.insert(rewardParts, `+{FormatUtil.formatNumber(speed)} Speed`)
				end
				if gems > 0 then
					table.insert(rewardParts, `+{FormatUtil.formatNumber(gems)} Gems`)
				end
				local subText = if #rewardParts > 0 then table.concat(rewardParts, " & ") else "Reward Unlocked!"
				self:_celebrateClaim(`🎉 Claimed {tier.DisplayName}!`, subText)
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
	self:_bindStudioRewards()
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

--[[
    Discovers and binds the Studio-designed DailyAndTimedRewards ScreenGui modals.
]]
function RewardsViewBinder:_bindStudioRewards(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	local containerGui = playerGui:FindFirstChild("DailyAndTimedRewards") :: ScreenGui?
	if not containerGui then
		local dailyObj = playerGui:FindFirstChild("DailyRewards", true)
			or playerGui:FindFirstChild("TimedRewards", true)
		if dailyObj then
			containerGui = dailyObj:FindFirstAncestorOfClass("ScreenGui")
		end
	end

	if not containerGui then
		return
	end

	-- =========================================================
	-- 1. DailyRewards Modal Frame
	-- =========================================================
	local dailyRewardsFrame = containerGui:FindFirstChild("DailyRewards", true) :: GuiObject?
	if dailyRewardsFrame and dailyRewardsFrame:IsA("GuiObject") then
		if self._dailyModalFrame ~= dailyRewardsFrame then
			self._dailyModalFrame = dailyRewardsFrame
			dailyRewardsFrame.Visible = false
		end

		-- Exit button
		local exitBtn = dailyRewardsFrame:FindFirstChild("Exit", true) :: GuiButton?
		if exitBtn and exitBtn:IsA("GuiButton") and exitBtn ~= self._dailyExitBtn then
			self._dailyExitBtn = exitBtn
			if self._dailyExitConn then
				self._dailyExitConn:Disconnect()
			end
			self._dailyExitConn = exitBtn.Activated:Connect(function()
				if self._dailyModalFrame then
					ModalUtil.close(self._dailyModalFrame)
					SoundUtil.playSound("ClickOnUi")
				end
			end)
		end

		-- Timer Label
		local timerLabel = dailyRewardsFrame:FindFirstChild("DailyRewardTimer", true) :: TextLabel?
		if timerLabel and timerLabel:IsA("TextLabel") then
			self._dailyTimerLabel = timerLabel
		end

		-- Locate first six container and day cards
		local firstSix = dailyRewardsFrame:FindFirstChild("FirstSixRewards", true)
		local cardNames = {
			[1] = "1stDailyReward",
			[2] = "2ndDailyReward",
			[3] = "3rdDailyReward",
			[4] = "4thDailyReward",
			[5] = "5thDailyReward",
			[6] = "6thDailyReward",
		}

		-- Step A: Find existing template ClaimButton and AfterClaimed from any day card
		local templateClaimBtn: GuiObject? = nil
		local templateAfterClaimed: GuiObject? = nil

		for day = 1, 6 do
			local name = cardNames[day]
			local cardObj = (firstSix and firstSix:FindFirstChild(name, true))
				or dailyRewardsFrame:FindFirstChild(name, true) :: GuiObject?
			if cardObj then
				if not templateClaimBtn then
					templateClaimBtn = findFlexibleChild(cardObj, { "ClaimButton", "Claim", "ClaimBtn", "Button" })
				end
				if not templateAfterClaimed then
					templateAfterClaimed = findFlexibleChild(cardObj, { "AfterClaimed", "Claimed", "After_Claimed" })
				end
			end
		end

		local seventhCard = dailyRewardsFrame:FindFirstChild("7thDailyReward", true) :: GuiObject?
		if not templateClaimBtn and seventhCard then
			templateClaimBtn = findFlexibleChild(seventhCard, { "ClaimButton", "Claim", "ClaimBtn", "Button" })
		end
		if not templateAfterClaimed and seventhCard then
			templateAfterClaimed = findFlexibleChild(seventhCard, { "AfterClaimed", "Claimed", "After_Claimed" })
		end

		-- Step B: Bind days 1 to 6
		for day = 1, 6 do
			local name = cardNames[day]
			local cardObj = (firstSix and firstSix:FindFirstChild(name, true))
				or dailyRewardsFrame:FindFirstChild(name, true) :: GuiObject?

			if cardObj and cardObj:IsA("GuiObject") then
				local afterClaimed = findFlexibleChild(cardObj, { "AfterClaimed", "Claimed", "After_Claimed" })
				local claimBtn = findFlexibleChild(cardObj, { "ClaimButton", "Claim", "ClaimBtn", "Button" })

				-- Auto-fallback clone if missing from this card
				if not afterClaimed and templateAfterClaimed then
					local cloned = templateAfterClaimed:Clone()
					cloned.Name = "AfterClaimed"
					cloned.Visible = false
					cloned.ZIndex = 30
					cloned.Parent = cardObj
					afterClaimed = cloned
				end

				if not claimBtn and templateClaimBtn then
					local cloned = templateClaimBtn:Clone()
					cloned.Name = "ClaimButton"
					cloned.Visible = false
					cloned.ZIndex = 30
					cloned.Parent = cardObj
					claimBtn = cloned
				end

				if claimBtn then
					centerAnchorPoint(claimBtn)
				end

				local dayLabel = cardObj:FindFirstChild("Day", true) :: TextLabel?
				local rewardLabel = cardObj:FindFirstChild("Reward", true) :: TextLabel?

				local prevCard = self._dailyCards[day]
				if prevCard then
					if prevCard.ClaimConn then
						prevCard.ClaimConn:Disconnect()
					end
					if prevCard.FrameConn then
						prevCard.FrameConn:Disconnect()
					end
				end

				local function triggerDailyClaim()
					if self._rewardController then
						local dailyStatus = self._rewardController:GetDailyStatus()
						if day == dailyStatus.currentDay and dailyStatus.isReady and not dailyStatus.completed then
							SoundUtil.playSound("ClickOnUi")
							self._rewardController:ClaimDailyReward()
						end
					end
				end

				local claimConn: RBXScriptConnection? = nil
				if claimBtn then
					claimBtn.ZIndex = 30
					if claimBtn:IsA("GuiButton") then
						claimConn = claimBtn.Activated:Connect(triggerDailyClaim)
					else
						claimConn = claimBtn.InputBegan:Connect(function(input)
							if
								input.UserInputType == Enum.UserInputType.MouseButton1
								or input.UserInputType == Enum.UserInputType.Touch
							then
								triggerDailyClaim()
							end
						end)
					end
				end

				-- Dual-bind on card frame for effortless mobile & desktop touch/click
				local frameConn: RBXScriptConnection? = nil
				if cardObj:IsA("GuiButton") then
					frameConn = cardObj.Activated:Connect(triggerDailyClaim)
				else
					frameConn = cardObj.InputBegan:Connect(function(input)
						if
							input.UserInputType == Enum.UserInputType.MouseButton1
							or input.UserInputType == Enum.UserInputType.Touch
						then
							triggerDailyClaim()
						end
					end)
				end

				self._dailyCards[day] = {
					Frame = cardObj,
					AfterClaimed = afterClaimed,
					ClaimButton = claimBtn,
					ClaimConn = claimConn,
					FrameConn = frameConn,
					DayLabel = dayLabel,
					RewardLabel = rewardLabel,
				}
			end
		end

		-- Step C: Bind 7th Daily Reward (Under MainDailyRewardsBox)
		if seventhCard and seventhCard:IsA("GuiObject") then
			local afterClaimed = findFlexibleChild(seventhCard, { "AfterClaimed", "Claimed", "After_Claimed" })
			local claimBtn = findFlexibleChild(seventhCard, { "ClaimButton", "Claim", "ClaimBtn", "Button" })

			if not afterClaimed and templateAfterClaimed then
				local cloned = templateAfterClaimed:Clone()
				cloned.Name = "AfterClaimed"
				cloned.Visible = false
				cloned.ZIndex = 30
				cloned.Parent = seventhCard
				afterClaimed = cloned
			end

			if not claimBtn and templateClaimBtn then
				local cloned = templateClaimBtn:Clone()
				cloned.Name = "ClaimButton"
				cloned.Visible = false
				cloned.ZIndex = 30
				cloned.Parent = seventhCard
				claimBtn = cloned
			end

			if claimBtn then
				centerAnchorPoint(claimBtn)
			end

			local dayLabel = seventhCard:FindFirstChild("Day", true) :: TextLabel?
			local rewardLabel = seventhCard:FindFirstChild("Reward", true) :: TextLabel?

			local prevCard = self._dailyCards[7]
			if prevCard then
				if prevCard.ClaimConn then
					prevCard.ClaimConn:Disconnect()
				end
				if prevCard.FrameConn then
					prevCard.FrameConn:Disconnect()
				end
			end

			local function triggerDailyClaim7()
				if self._rewardController then
					local dailyStatus = self._rewardController:GetDailyStatus()
					if dailyStatus.currentDay == 7 and dailyStatus.isReady and not dailyStatus.completed then
						SoundUtil.playSound("ClickOnUi")
						self._rewardController:ClaimDailyReward()
					end
				end
			end

			local claimConn: RBXScriptConnection? = nil
			if claimBtn then
				claimBtn.ZIndex = 30
				if claimBtn:IsA("GuiButton") then
					claimConn = claimBtn.Activated:Connect(triggerDailyClaim7)
				else
					claimConn = claimBtn.InputBegan:Connect(function(input)
						if
							input.UserInputType == Enum.UserInputType.MouseButton1
							or input.UserInputType == Enum.UserInputType.Touch
						then
							triggerDailyClaim7()
						end
					end)
				end
			end

			local frameConn: RBXScriptConnection? = nil
			if seventhCard:IsA("GuiButton") then
				frameConn = seventhCard.Activated:Connect(triggerDailyClaim7)
			else
				frameConn = seventhCard.InputBegan:Connect(function(input)
					if
						input.UserInputType == Enum.UserInputType.MouseButton1
						or input.UserInputType == Enum.UserInputType.Touch
					then
						triggerDailyClaim7()
					end
				end)
			end

			self._dailyCards[7] = {
				Frame = seventhCard,
				AfterClaimed = afterClaimed,
				ClaimButton = claimBtn,
				ClaimConn = claimConn,
				FrameConn = frameConn,
				DayLabel = dayLabel,
				RewardLabel = rewardLabel,
			}
		end
	end

	-- =========================================================
	-- 2. TimedRewards Modal Frame
	-- =========================================================
	local timedRewardsFrame = containerGui:FindFirstChild("TimedRewards", true) :: GuiObject?
	if timedRewardsFrame and timedRewardsFrame:IsA("GuiObject") then
		if self._timedModalFrame ~= timedRewardsFrame then
			self._timedModalFrame = timedRewardsFrame
			timedRewardsFrame.Visible = false
		end

		-- Exit button
		local exitBtn = timedRewardsFrame:FindFirstChild("Exit", true) :: GuiButton?
		if exitBtn and exitBtn:IsA("GuiButton") and exitBtn ~= self._timedExitBtn then
			self._timedExitBtn = exitBtn
			if self._timedExitConn then
				self._timedExitConn:Disconnect()
			end
			self._timedExitConn = exitBtn.Activated:Connect(function()
				if self._timedModalFrame then
					ModalUtil.close(self._timedModalFrame)
					SoundUtil.playSound("ClickOnUi")
				end
			end)
		end

		-- Header Timer Label
		local headerTimer = timedRewardsFrame:FindFirstChild("TimedRewardTimer", true) :: TextLabel?
		if headerTimer and headerTimer:IsA("TextLabel") then
			self._timedTimerLabel = headerTimer
		end

		-- FirstEightRewards Container
		local firstEight = timedRewardsFrame:FindFirstChild("FirstEightRewards", true)
		local timedCardNames = {
			[1] = "1stTimedReward",
			[2] = "2ndTimedReward",
			[3] = "3rdTimedReward",
			[4] = "4thTimedReward",
			[5] = "5thTimedReward",
			[6] = "6thTimedReward",
			[7] = "7thTimedReward",
			[8] = "8thTimedReward",
		}

		-- Find templates from 1st card or any available card
		local templateTimedBtn: GuiButton? = nil
		local templateRedGift: GuiObject? = nil
		local templateRewardIcon: GuiObject? = nil
		local templateTimerLabel: TextLabel? = nil

		for tierIndex = 1, 8 do
			local name = timedCardNames[tierIndex]
			local cardObj = (firstEight and firstEight:FindFirstChild(name, true))
				or timedRewardsFrame:FindFirstChild(name, true) :: GuiObject?
			if cardObj then
				if not templateTimedBtn then
					local b = findFlexibleChild(cardObj, { "ClaimButton", "Claim", "Button" })
					if b and b:IsA("GuiButton") then
						templateTimedBtn = b
					end
				end
				if not templateRedGift then
					templateRedGift = findFlexibleChild(cardObj, { "RedGiftImage", "RedGift", "GiftImage", "Gift" })
				end
				if not templateRewardIcon then
					templateRewardIcon = findFlexibleChild(cardObj, { "RewardIcon", "RewardImage", "Icon" })
				end
				if not templateTimerLabel then
					local t = findFlexibleChild(cardObj, { "TimerToGetTimedGift", "Timer", "Time" })
					if t and t:IsA("TextLabel") then
						templateTimerLabel = t
					end
				end
			end
		end

		for tierIndex = 1, 8 do
			local name = timedCardNames[tierIndex]
			local cardObj = (firstEight and firstEight:FindFirstChild(name, true))
				or timedRewardsFrame:FindFirstChild(name, true) :: GuiObject?

			if cardObj and cardObj:IsA("GuiObject") then
				local claimBtn = findFlexibleChild(cardObj, { "ClaimButton", "Claim", "Button" }) :: GuiButton?
				local redGift = findFlexibleChild(cardObj, { "RedGiftImage", "RedGift", "GiftImage", "Gift" })
				local rewardIcon = findFlexibleChild(cardObj, { "RewardIcon", "RewardImage", "Icon" })
				local timerLabel = findFlexibleChild(cardObj, { "TimerToGetTimedGift", "Timer", "Time" }) :: TextLabel?

				-- Clone missing templates
				if not claimBtn and templateTimedBtn then
					local cloned = templateTimedBtn:Clone()
					cloned.Name = "ClaimButton"
					cloned.Visible = false
					cloned.ZIndex = 35
					cloned.Parent = cardObj
					claimBtn = cloned
				end
				if not redGift and templateRedGift then
					local cloned = templateRedGift:Clone()
					cloned.Name = "RedGiftImage"
					cloned.Visible = true
					cloned.Parent = cardObj
					redGift = cloned
				end
				if not rewardIcon and templateRewardIcon then
					local cloned = templateRewardIcon:Clone()
					cloned.Name = "RewardIcon"
					cloned.Visible = false
					cloned.Parent = cardObj
					rewardIcon = cloned
				end
				if not timerLabel and templateTimerLabel then
					local cloned = templateTimerLabel:Clone()
					cloned.Name = "TimerToGetTimedGift"
					cloned.Visible = true
					cloned.Parent = cardObj
					timerLabel = cloned
				end

				cardObj.ClipsDescendants = false

				local claimLabel: TextLabel? = nil
				if claimBtn then
					claimBtn.ZIndex = 35
					centerAnchorPoint(claimBtn)
					claimLabel = (claimBtn:FindFirstChild("ClaimAndClaimed", true)
						or claimBtn:FindFirstChildOfClass("TextLabel")) :: TextLabel?
				end

				local prevCard = self._timedCards[tierIndex]
				if prevCard then
					if prevCard.ClaimConn then
						prevCard.ClaimConn:Disconnect()
					end
					if prevCard.FrameConn then
						prevCard.FrameConn:Disconnect()
					end
				end

				local function triggerTimedClaim()
					if
						self._rewardController
						and self._rewardController:IsPlaytimeTierReady(tierIndex)
						and not self._rewardController:IsPlaytimeTierClaimed(tierIndex)
					then
						SoundUtil.playSound("ClickOnUi")
						self._rewardController:ClaimPlaytimeReward(tierIndex)
					end
				end

				local claimConn: RBXScriptConnection? = nil
				if claimBtn and claimBtn:IsA("GuiButton") then
					claimConn = claimBtn.Activated:Connect(triggerTimedClaim)
				end

				local frameConn: RBXScriptConnection? = nil
				if cardObj:IsA("GuiButton") then
					frameConn = cardObj.Activated:Connect(triggerTimedClaim)
				else
					frameConn = cardObj.InputBegan:Connect(function(input)
						if
							input.UserInputType == Enum.UserInputType.MouseButton1
							or input.UserInputType == Enum.UserInputType.Touch
						then
							triggerTimedClaim()
						end
					end)
				end

				self._timedCards[tierIndex] = {
					Frame = cardObj,
					ClaimButton = claimBtn,
					ClaimLabel = claimLabel,
					ClaimConn = claimConn,
					FrameConn = frameConn,
					RedGiftImage = redGift,
					RewardIcon = rewardIcon,
					TimerToGetTimedGift = timerLabel,
				}
			end
		end
	end
end

--[[
    Binds the RightPanel.RightBar Daily and Timed buttons to open the respective Studio modals.
]]
function RewardsViewBinder:_bindHUDButton(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	-- 1. DailyRewardsButton in RightPanel -> RightBar
	local dailyBtn = playerGui:FindFirstChild("DailyRewardsButton", true)
		or playerGui:FindFirstChild("DailyButton", true)
	if dailyBtn and dailyBtn:IsA("GuiButton") then
		self._dailyOpenBtn = dailyBtn
		self._dailyBadge = NotificationBadgeUtil.findBadge(dailyBtn, "DailyRewards")

		if self._dailyOpenConn then
			self._dailyOpenConn:Disconnect()
		end
		self._dailyOpenConn = dailyBtn.Activated:Connect(function()
			if self._dailyModalFrame then
				ModalUtil.toggle(self._dailyModalFrame)
				if self._dailyModalFrame.Visible and self._timedModalFrame then
					self._timedModalFrame.Visible = false
				end
				self:_updateUI()
			end
		end)
	end

	-- 2. TimedRewardsButton in RightPanel -> RightBar
	local timedBtn = playerGui:FindFirstChild("TimedRewardsButton", true)
		or playerGui:FindFirstChild("TimedButton", true)
		or playerGui:FindFirstChild("RewardsButton", true)
	if timedBtn and timedBtn:IsA("GuiButton") then
		self._timedOpenBtn = timedBtn
		self._timedBadge = NotificationBadgeUtil.findBadge(timedBtn, "TimedRewards")

		local hudTimer = (timedBtn:FindFirstChild("TimerForTimedUiButton", true)
			or timedBtn:FindFirstChildOfClass("TextLabel")) :: TextLabel?
		self._timedHudTimerLabel = hudTimer

		if self._timedOpenConn then
			self._timedOpenConn:Disconnect()
		end
		self._timedOpenConn = timedBtn.Activated:Connect(function()
			if self._timedModalFrame then
				ModalUtil.toggle(self._timedModalFrame)
				if self._timedModalFrame.Visible and self._dailyModalFrame then
					self._dailyModalFrame.Visible = false
				end
				self:_updateUI()
			end
		end)
	end
end

--[[
    Stops any active shake animation on a timed reward ClaimButton and restores Rotation to 0.
]]
function RewardsViewBinder:_stopButtonShake(tierIndex: number): ()
	local thread = self._buttonShakeThreads[tierIndex]
	if thread then
		task.cancel(thread)
		self._buttonShakeThreads[tierIndex] = nil
	end
	local activeTween = self._buttonShakeTweens[tierIndex]
	if activeTween then
		activeTween:Cancel()
		self._buttonShakeTweens[tierIndex] = nil
	end
	local card = self._timedCards[tierIndex]
	if card and card.ClaimButton then
		card.ClaimButton.Rotation = 0
		local uiScale = card.ClaimButton:FindFirstChild("ClaimButtonPulseScale") :: UIScale?
		if uiScale then
			uiScale.Scale = 1.0
		end
	end
end

--[[
    Starts periodic shake/wiggle animation on the currently ready ClaimButton.
    Shakes 2-3 times back and forth every ~2.5 seconds until claimed or state changes.
]]
function RewardsViewBinder:_startButtonShake(tierIndex: number, button: GuiObject): ()
	if self._buttonShakeThreads[tierIndex] then
		return
	end

	local uiScale = button:FindFirstChild("ClaimButtonPulseScale") :: UIScale?
	if uiScale then
		uiScale.Scale = 1.0
	end

	self._buttonShakeThreads[tierIndex] = task.spawn(function()
		local shakeTweenInfo = TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		local angles = { -7, 7, -6, 6, -3, 3, 0 }

		while true do
			if not button or not button.Parent then
				break
			end

			-- Play rapid tilt shakes
			for _, angle in ipairs(angles) do
				local tw = TweenService:Create(button, shakeTweenInfo, { Rotation = angle })
				self._buttonShakeTweens[tierIndex] = tw
				tw:Play()
				tw.Completed:Wait()
			end
			self._buttonShakeTweens[tierIndex] = nil
			button.Rotation = 0

			-- Pause for 2.2 seconds before the next shake burst
			task.wait(2.2)
		end
	end)
end

--[[
    Updates Daily and Timed Rewards UI elements:
    - Daily:
        * Claimed: AfterClaimed = true, ClaimButton = false
        * Claimable: AfterClaimed = false, ClaimButton = true
        * Locked / Cooldown: AfterClaimed = false, ClaimButton = false
    - Timed:
        * Pending / Counting Down: RedGiftImage = true, TimerToGetTimedGift = true (MM:SS), ClaimButton = false, RewardIcon = false
        * Claimable: RedGiftImage = true, TimerToGetTimedGift = false, ClaimButton = true, RewardIcon = false
        * Claimed: RewardIcon = true, RedGiftImage = false, TimerToGetTimedGift = false, ClaimButton = false
]]
function RewardsViewBinder:_updateUI(): ()
	if not self._rewardController then
		return
	end

	-- Ensure Studio UI is bound
	if not self._dailyModalFrame or not self._dailyModalFrame.Parent or not self._timedModalFrame or not self._timedModalFrame.Parent then
		self:_bindStudioRewards()
	end

	-- 1. Update Daily Notification Badge on RightBar -> DailyRewardsButton
	local dailyStatus = self._rewardController:GetDailyStatus()
	local dailyReady = (dailyStatus.completed == false and dailyStatus.isReady == true)
	if not self._dailyBadge or not self._dailyBadge.Parent then
		if self._dailyOpenBtn then
			self._dailyBadge = NotificationBadgeUtil.findBadge(self._dailyOpenBtn, "DailyRewards")
		end
	end
	NotificationBadgeUtil.update(self._dailyBadge, dailyReady)

	-- 2. Update Timed Notification Badge on RightBar -> TimedRewardsButton
	local timedReady = false
	for _, tier in ipairs(RewardData.PlaytimeTiers) do
		if self._rewardController:IsPlaytimeTierReady(tier.Tier) then
			timedReady = true
			break
		end
	end
	if not self._timedBadge or not self._timedBadge.Parent then
		if self._timedOpenBtn then
			self._timedBadge = NotificationBadgeUtil.findBadge(self._timedOpenBtn, "TimedRewards")
		end
	end
	NotificationBadgeUtil.update(self._timedBadge, timedReady)

	-- 3. Update Daily Reward Timer Header
	if self._dailyTimerLabel then
		if dailyStatus.completed then
			self._dailyTimerLabel.Text = "All Daily Rewards Claimed!"
		elseif dailyStatus.isReady then
			self._dailyTimerLabel.Text = "Daily Reward Ready to Claim!"
		else
			self._dailyTimerLabel.Text = `Next Daily Reward in: {FormatUtil.formatTime(dailyStatus.secondsRemaining)}`
		end
	end

	-- 4. Update 7 Daily Reward Cards Visibility
	for day = 1, 7 do
		local card = self._dailyCards[day]
		if card then
			if dailyStatus.completed or day < dailyStatus.currentDay then
				-- 1. Already Claimed
				if card.AfterClaimed then
					card.AfterClaimed.Visible = true
					card.AfterClaimed.ZIndex = 30
					for _, desc in ipairs(card.AfterClaimed:GetDescendants()) do
						if desc:IsA("GuiObject") then
							desc.Visible = true
							desc.ZIndex = math.max(desc.ZIndex, 30)
						end
					end
				end
				if card.ClaimButton then
					card.ClaimButton.Visible = false
				end
			elseif day == dailyStatus.currentDay and dailyStatus.isReady then
				-- 2. Claimable Right Now
				if card.AfterClaimed then
					card.AfterClaimed.Visible = false
				end
				if card.ClaimButton then
					card.ClaimButton.Visible = true
					card.ClaimButton.ZIndex = 30
					for _, desc in ipairs(card.ClaimButton:GetDescendants()) do
						if desc:IsA("GuiObject") then
							desc.Visible = true
							desc.ZIndex = math.max(desc.ZIndex, 30)
						end
					end
				end
			else
				-- 3. Not Claimed & Not Claimable (Locked future day or current day on cooldown)
				if card.AfterClaimed then
					card.AfterClaimed.Visible = false
				end
				if card.ClaimButton then
					card.ClaimButton.Visible = false
				end
			end
		end
	end

	-- 5. Update Timed Playtime Cards (8 Tiers)
	local elapsed, cooldownRemaining = self._rewardController:GetCycleElapsedSeconds()
	local nextUpcomingTier: RewardData.PlaytimeTier? = nil

	for tierIndex = 1, 8 do
		local card = self._timedCards[tierIndex]
		local tierDef = RewardData.PlaytimeTiers[tierIndex]
		local isClaimed = self._rewardController:IsPlaytimeTierClaimed(tierIndex)
		local isTimeElapsed = self._rewardController:IsPlaytimeTierTimeElapsed(tierIndex)
		local isReady = self._rewardController:IsPlaytimeTierReady(tierIndex)

		if not isClaimed and not isTimeElapsed and not nextUpcomingTier and tierDef and cooldownRemaining == 0 then
			nextUpcomingTier = tierDef
		end

		if card then
			if card.ClaimButton then
				centerAnchorPoint(card.ClaimButton)
			end

			if isClaimed then
				-- Stop shake animation
				self:_stopButtonShake(tierIndex)

				-- State 3: Claimed -> Show RewardIcon + ClaimButton with "Claimed!" text
				if card.RewardIcon then
					card.RewardIcon.Visible = true
				end
				if card.RedGiftImage then
					card.RedGiftImage.Visible = false
				end
				if card.TimerToGetTimedGift then
					card.TimerToGetTimedGift.Visible = false
				end
				if card.ClaimButton then
					card.ClaimButton.Visible = true
					if card.ClaimButton:IsA("TextButton") then
						card.ClaimButton.Text = "Claimed!"
					end
				end
				if card.ClaimLabel then
					card.ClaimLabel.Text = "Claimed!"
				end
			elseif isTimeElapsed then
				-- State 2: Time reached -> Show RedGiftImage + ClaimButton with "Claim!" text
				-- (If previous reward is not claimed yet, button displays "Claim!" but clicking it does nothing until order is satisfied)
				if card.RedGiftImage then
					card.RedGiftImage.Visible = true
				end
				if card.RewardIcon then
					card.RewardIcon.Visible = false
				end
				if card.TimerToGetTimedGift then
					card.TimerToGetTimedGift.Visible = false
				end

				if card.ClaimButton then
					card.ClaimButton.Visible = true
					if card.ClaimButton:IsA("TextButton") then
						card.ClaimButton.Text = "Claim!"
					end

					if isReady then
						-- ONLY the currently claimable reward (isReady == true) shakes periodically every 2-3s
						self:_startButtonShake(tierIndex, card.ClaimButton)
					else
						-- Other completed-by-time rewards (isReady == false) display static "Claim!" with NO animation
						self:_stopButtonShake(tierIndex)
					end
				end
				if card.ClaimLabel then
					card.ClaimLabel.Text = "Claim!"
				end
			else
				-- Stop shake animation
				self:_stopButtonShake(tierIndex)

				-- State 1: Pending / Locked (Time not reached or in cycle reset cooldown)
				if card.RedGiftImage then
					card.RedGiftImage.Visible = true
				end
				if card.TimerToGetTimedGift then
					card.TimerToGetTimedGift.Visible = true
					if tierDef then
						if cooldownRemaining > 0 then
							card.TimerToGetTimedGift.Text = `Reset in: {cooldownRemaining}s`
						else
							local remaining = math.max(0, tierDef.RequiredSeconds - elapsed)
							card.TimerToGetTimedGift.Text = FormatUtil.formatTime(remaining)
						end
					end
				end
				if card.ClaimButton then
					card.ClaimButton.Visible = false
				end
				if card.RewardIcon then
					card.RewardIcon.Visible = false
				end
			end
		end
	end

	-- 6. Update Timed Rewards Header Timer
	if self._timedTimerLabel then
		if cooldownRemaining > 0 then
			self._timedTimerLabel.Text = string.format("Next Cycle in: %02d:%02d", math.floor(cooldownRemaining / 60), cooldownRemaining % 60)
		elseif timedReady then
			self._timedTimerLabel.Text = "Free Gift Ready to Claim!"
		elseif nextUpcomingTier then
			local remaining = math.max(0, nextUpcomingTier.RequiredSeconds - elapsed)
			self._timedTimerLabel.Text = `Next Gift in: {FormatUtil.formatTime(remaining)}`
		else
			self._timedTimerLabel.Text = "All Gifts Claimed!"
		end
	end

	-- 7. Update RightPanel.RightBar.TimedRewardsButton.TimerForTimedUiButton
	if self._timedHudTimerLabel then
		if cooldownRemaining > 0 then
			self._timedHudTimerLabel.Text = string.format("%d:%02d", math.floor(cooldownRemaining / 60), cooldownRemaining % 60)
		elseif timedReady then
			self._timedHudTimerLabel.Text = "CLAIM!"
		elseif nextUpcomingTier then
			local remaining = math.max(0, nextUpcomingTier.RequiredSeconds - elapsed)
			self._timedHudTimerLabel.Text = FormatUtil.formatTime(remaining)
		else
			self._timedHudTimerLabel.Text = "CLAIMED"
		end
	end
end

--[[
    Plays reward toast celebration animation.
]]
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

	if self._dailyOpenConn then
		self._dailyOpenConn:Disconnect()
	end
	if self._timedOpenConn then
		self._timedOpenConn:Disconnect()
	end
	if self._dailyExitConn then
		self._dailyExitConn:Disconnect()
	end
	if self._timedExitConn then
		self._timedExitConn:Disconnect()
	end

	for _, card in pairs(self._dailyCards) do
		if card.ClaimConn then
			card.ClaimConn:Disconnect()
		end
		if card.FrameConn then
			card.FrameConn:Disconnect()
		end
	end

	for _, card in pairs(self._timedCards) do
		if card.ClaimConn then
			card.ClaimConn:Disconnect()
		end
		if card.FrameConn then
			card.FrameConn:Disconnect()
		end
	end

	for tierIndex = 1, 8 do
		self:_stopButtonShake(tierIndex)
	end
end

return RewardsViewBinder
