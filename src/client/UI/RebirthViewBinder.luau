--!strict
--[[
    RebirthViewBinder.luau
    Binds the RebirthPanel modal and LeftBar.RebirthPanelOpenButton.
    Dynamically renders levels required, gem rewards, multiplier previews,
    and manages the Confirm action button state.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local ModalUtil = require(script.Parent.ModalUtil)
local NotificationBadgeUtil = require(script.Parent.NotificationBadgeUtil)

local localPlayer = Players.LocalPlayer

local RebirthViewBinder = {}
RebirthViewBinder.__index = RebirthViewBinder

function RebirthViewBinder.new(dataController: any, rebirthController: any)
	local self = setmetatable({}, RebirthViewBinder)
	self._dataController = dataController
	self._rebirthController = rebirthController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- Cached UI references
	self._openButton = nil :: GuiButton?
	self._badge = nil :: GuiObject?
	self._modalFrame = nil :: GuiObject?
	self._confirmButton = nil :: GuiButton?
	self._exitButton = nil :: GuiButton?
	self._levelsNeededLabel = nil :: TextLabel?
	self._gemRewardLabel = nil :: TextLabel?
	self._currentMultLabel = nil :: TextLabel?
	self._multiplierRewardLabel = nil :: TextLabel?
	self._newMaxLevelLabel = nil :: TextLabel?

	-- Explicit button connections (to prevent duplicate firing)
	self._openConn = nil :: RBXScriptConnection?
	self._exitConn = nil :: RBXScriptConnection?
	self._confirmConn = nil :: RBXScriptConnection?

	return self
end

function RebirthViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- Descendant added hook for dynamic rebinding
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			if descendant.Name == "RebirthPanel" or descendant.Name == "RebirthPanelOpenButton" then
				task.defer(function()
					self:_attemptBind()
					self:_updateView()
				end)
			end
		end)
	)

	-- Data change listeners
	self._dataController.LevelChanged:Connect(function()
		self:_updateView()
	end)

	self._dataController.RebirthsChanged:Connect(function()
		self:_updateView()
	end)

	self._dataController.ProfileLoaded:Connect(function()
		self:_updateView()
	end)

	self._dataController.DataChanged:Connect(function()
		self:_updateView()
	end)

	self._rebirthController.RebirthCelebration:Connect(function()
		if self._modalFrame then
			ModalUtil.close(self._modalFrame)
		end
	end)
end

function RebirthViewBinder:Start(): ()
	self:_attemptBind()
	self:_updateView()

	-- Ensure starts closed
	if self._modalFrame then
		self._modalFrame.Visible = false
	end
end

function RebirthViewBinder:_attemptBind(): ()
	if not self._playerGui then
		return
	end

	-- 1. Find Open Button in LeftPanel -> LeftBar
	local openBtn = self._playerGui:FindFirstChild("RebirthPanelOpenButton", true) :: GuiButton?
	if openBtn and openBtn ~= self._openButton then
		self._openButton = openBtn
		self._badge = NotificationBadgeUtil.findBadge(openBtn, "Rebirth")
		if self._openConn then
			self._openConn:Disconnect()
			self._openConn = nil
		end
	end

	-- 2. Find RebirthPanel & inner Frame
	local panel = self._playerGui:FindFirstChild("RebirthPanel", true)
	if panel then
		local frame = panel:FindFirstChild("Frame") or (panel:IsA("GuiObject") and panel or nil)
		if frame and frame:IsA("GuiObject") then
			self._modalFrame = frame :: GuiObject

			-- Connect Open Button once
			if self._openButton and not self._openConn then
				self._openConn = self._openButton.Activated:Connect(function()
					if self._modalFrame then
						ModalUtil.toggle(self._modalFrame)
					end
				end)
			end

			-- Confirm button
			local confirm = frame:FindFirstChild("Confirm", true) :: GuiButton?
			if confirm and confirm ~= self._confirmButton then
				self._confirmButton = confirm
				if self._confirmConn then
					self._confirmConn:Disconnect()
				end
				self._confirmConn = confirm.Activated:Connect(function()
					self:_onConfirmClicked()
				end)
			end

			-- Exit button
			local exit = frame:FindFirstChild("Exit", true) :: GuiButton?
			if exit and exit ~= self._exitButton then
				self._exitButton = exit
				if self._exitConn then
					self._exitConn:Disconnect()
				end
				self._exitConn = exit.Activated:Connect(function()
					if self._modalFrame then
						ModalUtil.close(self._modalFrame)
					end
				end)
			end

			-- Levels requirement label
			self._levelsNeededLabel = frame:FindFirstChild("LevelsNeededForRebirth", true) :: TextLabel?

			-- Gem reward label
			self._gemRewardLabel = frame:FindFirstChild("AmountOfGemsYouGet", true) :: TextLabel?

			-- Look for current multiplier and extra reward labels
			for _, descendant in frame:GetDescendants() do
				if descendant:IsA("TextLabel") then
					local text = descendant.Text
					if string.find(text, "Current Rebirth Multiplier") then
						self._currentMultLabel = descendant
					elseif string.find(text, "Multiplier") or string.find(text, "stacks") then
						self._multiplierRewardLabel = descendant
					elseif string.find(text, "New Max Level") then
						self._newMaxLevelLabel = descendant
					end
				end
			end
		end
	end
end

function RebirthViewBinder:_updateView(): ()
	local profile = self._dataController:GetProfile()
	if not profile then
		return
	end

	local currentLevel = profile.Level or 1
	local currentRebirths = profile.Rebirths or 0
	local maxLevel = MathUtil.calculateMaxLevel(currentRebirths)

	local hasDoubleRebirths = (profile.OwnedGamepasses and (profile.OwnedGamepasses["DoubleRebirths"] == true or profile.OwnedGamepasses["1966321575"] == true)) or false
	local hasDoubleGems = (profile.OwnedGamepasses and (profile.OwnedGamepasses["DoubleGems"] == true or profile.OwnedGamepasses["1964083852"] == true)) or false
	local hasVIP = (profile.OwnedGamepasses and (profile.OwnedGamepasses["VIP"] == true or profile.OwnedGamepasses["1966507407"] == true)) or false

	local rebirthGain = if hasDoubleRebirths then 2 else 1
	local nextRebirthCount = currentRebirths + rebirthGain
	local nextMaxLevel = MathUtil.calculateMaxLevel(nextRebirthCount)
	local gemMult = (if hasDoubleGems then 2.0 else 1.0) * (if hasVIP then 1.5 else 1.0)
	local gemReward = math.floor(nextRebirthCount * GameConfig.REBIRTH_GEM_REWARD_BASE * gemMult)
	local currentMult = 1 + (currentRebirths * GameConfig.REBIRTH_MULTIPLIER_STEP)
	local canRebirth = currentLevel >= maxLevel

	-- 1. Levels Needed Text
	if self._levelsNeededLabel then
		if self._levelsNeededLabel.RichText then
			self._levelsNeededLabel.Text = `<font color="#ff6600">{maxLevel} Levels</font>`
		else
			self._levelsNeededLabel.Text = `{maxLevel} Levels`
		end
	end

	-- 2. Gem Reward Text
	if self._gemRewardLabel then
		self._gemRewardLabel.Text = `+{FormatUtil.formatNumber(gemReward)} Gems`
	end

	-- 3. Multipliers & Labels
	if self._currentMultLabel then
		self._currentMultLabel.Text = `Current Rebirth Multiplier: x{currentMult}`
	end

	if self._multiplierRewardLabel then
		self._multiplierRewardLabel.Text = if hasDoubleRebirths then "+2 Rebirths (x2 Boost)" else "+1 Rebirth (stacks)"
	end

	if self._newMaxLevelLabel then
		self._newMaxLevelLabel.Text = "New Max Level"
	end

	-- 4. Confirm Button Visual State
	if self._confirmButton then
		if canRebirth then
			if self._confirmButton:IsA("ImageButton") then
				self._confirmButton.ImageColor3 = Color3.fromRGB(85, 255, 127)
			else
				self._confirmButton.BackgroundColor3 = Color3.fromRGB(85, 255, 127)
			end
			self._confirmButton.AutoButtonColor = true
		else
			if self._confirmButton:IsA("ImageButton") then
				self._confirmButton.ImageColor3 = Color3.fromRGB(160, 160, 160)
			else
				self._confirmButton.BackgroundColor3 = Color3.fromRGB(160, 160, 160)
			end
			self._confirmButton.AutoButtonColor = false
		end
	end

	-- 5. Notification Badge on RebirthPanelOpenButton (Active when at/above Max Level)
	if not self._badge or not self._badge.Parent then
		if self._openButton then
			self._badge = NotificationBadgeUtil.findBadge(self._openButton, "Rebirth")
		end
	end
	NotificationBadgeUtil.update(self._badge, canRebirth)
end

function RebirthViewBinder:_onConfirmClicked(): ()
	local profile = self._dataController:GetProfile()
	if not profile then
		return
	end

	local maxLevel = MathUtil.calculateMaxLevel(profile.Rebirths or 0)
	if profile.Level < maxLevel then
		-- Provide visual feedback (gentle wiggle or brief pulse)
		if self._confirmButton then
			local originalPos = self._confirmButton.Position
			local tween = TweenService:Create(self._confirmButton, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut, 2, true), {
				Position = UDim2.new(originalPos.X.Scale, originalPos.X.Offset + 6, originalPos.Y.Scale, originalPos.Y.Offset),
			})
			tween:Play()
		end
		return
	end

	-- Request Rebirth from Server
	local success, message = self._rebirthController:RequestRebirth()
	if success then
		print(`[RebirthViewBinder] Successfully rebirthed! {message}`)
		if self._modalFrame then
			ModalUtil.close(self._modalFrame)
		end
	else
		warn(`[RebirthViewBinder] Rebirth request rejected: {message}`)
	end
end

function RebirthViewBinder:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	if self._openConn then
		self._openConn:Disconnect()
	end
	if self._exitConn then
		self._exitConn:Disconnect()
	end
	if self._confirmConn then
		self._confirmConn:Disconnect()
	end
end

return RebirthViewBinder
