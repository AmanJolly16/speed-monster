--!strict
--[[
    HUDViewBinder.luau
    Binds the TopBar (Speed, Gems) and BottomPanel (Level, XP Bar fill, XP counters)
    to real-time DataController signals with smooth tweening and smart number formatting.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)

local localPlayer = Players.LocalPlayer

local HUDViewBinder = {}
HUDViewBinder.__index = HUDViewBinder

function HUDViewBinder.new(dataController: any)
	local self = setmetatable({}, HUDViewBinder)
	self._dataController = dataController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- Cached Top elements
	self._speedLabel = nil :: TextLabel?
	self._gemsLabel = nil :: TextLabel?

	-- Cached Bottom elements
	self._xpBar = nil :: GuiObject?
	self._levelNumber = nil :: TextLabel?
	self._levelText = nil :: TextLabel?
	self._xpNeeded = nil :: TextLabel?
	self._xpYouHave = nil :: TextLabel?

	return self
end

function HUDViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- Re-bind whenever PlayerGui elements are added or reset on character spawn
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("TextLabel") or descendant:IsA("GuiObject") then
				self:_attemptBind()
			end
		end)
	)

	-- Data change listeners
	self._dataController.SpeedChanged:Connect(function()
		self:_updateHUD()
	end)

	self._dataController.GemsChanged:Connect(function()
		self:_updateHUD()
	end)

	self._dataController.LevelChanged:Connect(function()
		self:_updateHUD()
	end)

	self._dataController.ProfileLoaded:Connect(function()
		self:_updateHUD()
	end)

	self._dataController.DataChanged:Connect(function()
		self:_updateHUD()
	end)
end

function HUDViewBinder:Start(): ()
	self:_attemptBind()
	self:_updateHUD()
end

function HUDViewBinder:_findFirstTextLabel(parent: Instance?): TextLabel?
	if not parent then
		return nil
	end
	if parent:IsA("TextLabel") then
		return parent
	end
	local label = parent:FindFirstChildOfClass("TextLabel")
	if label then
		return label
	end
	for _, child in parent:GetChildren() do
		local found = self:_findFirstTextLabel(child)
		if found then
			return found
		end
	end
	return nil
end

function HUDViewBinder:_attemptBind(): ()
	if not self._playerGui then
		return
	end

	-- 1. Bind TopBar: TopPanel -> TopBar -> Speed / Gems
	local topBar = self._playerGui:FindFirstChild("TopBar", true)
	if topBar then
		local speedNode = topBar:FindFirstChild("Speed")
		if speedNode then
			self._speedLabel = self:_findFirstTextLabel(speedNode)
		end

		local gemsNode = topBar:FindFirstChild("Gems")
		if gemsNode then
			self._gemsLabel = self:_findFirstTextLabel(gemsNode)
		end
	else
		-- Fallback top lookups
		local speedNode = self._playerGui:FindFirstChild("Speed", true)
		if speedNode then
			self._speedLabel = self:_findFirstTextLabel(speedNode)
		end

		local gemsNode = self._playerGui:FindFirstChild("Gems", true)
		if gemsNode then
			self._gemsLabel = self:_findFirstTextLabel(gemsNode)
		end
	end

	-- 2. Bind BottomPanel: BottomPanel -> Bottom -> LevelBar
	local levelBar = self._playerGui:FindFirstChild("LevelBar", true)
	if levelBar then
		self._xpBar = levelBar:FindFirstChild("XpBar") :: GuiObject?
		self._levelNumber = levelBar:FindFirstChild("LevelNumber") :: TextLabel?
		self._levelText = (levelBar:FindFirstChild("LevelText") or levelBar:FindFirstChild("Level")) :: TextLabel?
		self._xpNeeded = levelBar:FindFirstChild("XpNeeded") :: TextLabel?
		self._xpYouHave = levelBar:FindFirstChild("XpYouHave") :: TextLabel?
	end
end

function HUDViewBinder:_updateHUD(): ()
	self:_attemptBind()

	local profile = self._dataController:GetProfile()
	if not profile then
		return
	end

	local currentSpeed = profile.Speed or 0
	local currentGems = profile.Gems or 0
	local currentLevel = profile.Level or 1
	local currentRebirths = profile.Rebirths or 0

	-- 1. Update TopBar (Speed & Gems)
	if self._speedLabel then
		self._speedLabel.Text = FormatUtil.formatNumber(currentSpeed)
	end

	if self._gemsLabel then
		self._gemsLabel.Text = FormatUtil.formatNumber(currentGems)
	end

	-- 2. Update BottomPanel (Level & XP Bar progress)
	local maxLevel = MathUtil.calculateMaxLevel(currentRebirths)
	local currentLevelBase = MathUtil.calculateSpeedRequiredForLevel(currentLevel)
	local nextLevelBase = MathUtil.calculateSpeedRequiredForLevel(currentLevel + 1)

	local currentXp = math.max(0, currentSpeed - currentLevelBase)
	local neededXp = math.max(1, nextLevelBase - currentLevelBase)

	local isMaxLevel = currentLevel >= maxLevel
	local progressRatio = isMaxLevel and 1.0 or math.clamp(currentXp / neededXp, 0, 1.0)

	-- Update Level text (handles both separate LevelNumber and merged LevelText)
	if self._levelNumber then
		self._levelNumber.Text = tostring(currentLevel)
		if self._levelText then
			self._levelText.Text = "Level:"
		end
	elseif self._levelText then
		self._levelText.Text = `Level: {currentLevel}`
	end

	-- Update XP numbers
	if self._xpYouHave and self._xpNeeded then
		self._xpYouHave.Text = isMaxLevel and "MAX" or FormatUtil.formatNumber(currentXp)
		self._xpNeeded.Text = isMaxLevel and "MAX" or FormatUtil.formatNumber(neededXp)
	elseif self._xpNeeded then
		self._xpNeeded.Text = isMaxLevel and "MAX" or `{FormatUtil.formatNumber(currentXp)} / {FormatUtil.formatNumber(neededXp)}`
	end

	-- Smooth XP Bar fill tween
	if self._xpBar then
		local currentSizeY = self._xpBar.Size.Y
		local targetSize = UDim2.new(progressRatio, 0, currentSizeY.Scale, currentSizeY.Offset)

		TweenService:Create(self._xpBar, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = targetSize,
		}):Play()
	end
end

function HUDViewBinder:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
end

return HUDViewBinder
