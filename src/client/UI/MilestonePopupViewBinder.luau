--!strict
--[[
    MilestonePopupViewBinder.luau
    Universal celebratory milestone popup engine for SpeedMonster:
    1. Shoe Equipping (Manual & Auto-Equip):
       - Template: ReplicatedStorage.EquippedPopUpForShoe (or UiElements)
       - Target Text: TextLabel named "YourLevelPopUpUi"
       - Text Format: "Equipped! x{val}/step"
       - Position Slot: Center-Middle (Y = 0.46)
    2. Level Up:
       - Template: ReplicatedStorage.LevelUpUi
       - Target Text: TextLabel named "YourLevelPopUpUi"
       - Text Format: "Level {level reached}"
       - Position Slot: Center-Upper (Y = 0.33)
    3. Rebirth:
       - Template: ReplicatedStorage.NewRebirthPopUi
       - Target Text: TextLabel named "YourRebirthPopUpUi"
       - Text Format: "Rebirth #{rebirth number}"
       - Position Slot: Center-Screen (Y = 0.38)

    Features:
    - Independent Channels: Shoe Equip UI stays active even when rapid Level Ups occur!
    - Rapid Level Up Instant Replacement: If Level 7 is on screen and player reaches Level 12,
      the Level Up popup instantly refreshes to Level 12 with zero delay and no queue lag.
    - Juicy Back-easing pop-in and smooth scale-out animations with SoundUtil sound effects.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local ShoeData = require(ReplicatedStorage.Shared.Config.ShoeData)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)

local StepFeedbackViewBinder = require(script.Parent.StepFeedbackViewBinder)

local localPlayer = Players.LocalPlayer

type PopupItem = {
	Type: "Shoe" | "Level" | "Rebirth",
	TemplateName: string,
	TextTargetName: string,
	DisplayText: string,
	SoundName: string,
	SoundVolume: number?,
	SoundPitch: number?,
	StartY: number,
	TargetY: number,
	FallbackGradient0: Color3,
	FallbackGradient1: Color3,
	FallbackIcon: string,
	FallbackTag: string,
}

local MilestonePopupViewBinder = {}
MilestonePopupViewBinder.__index = MilestonePopupViewBinder

local _singletonInstance: any = nil

function MilestonePopupViewBinder.getInstance(): any?
	return _singletonInstance
end

function MilestonePopupViewBinder.new(dataController: any, rebirthController: any, equipmentController: any)
	local self = setmetatable({}, MilestonePopupViewBinder)
	self._dataController = dataController
	self._rebirthController = rebirthController
	self._equipmentController = equipmentController

	-- Independent active popup slots and cancellation tokens
	self._activePopups = {} :: { [string]: GuiObject? }
	self._tokens = {
		Shoe = 0,
		Level = 0,
		Rebirth = 0,
	} :: { [string]: number }

	self._connections = {} :: { RBXScriptConnection }
	self._readyForEvents = false

	_singletonInstance = self

	return self
end

function MilestonePopupViewBinder:Init(): ()
	-- 1. Shoe Equipping Listener (Manual & Auto-Equip)
	if self._equipmentController and self._equipmentController.EquipmentChanged then
		table.insert(
			self._connections,
			self._equipmentController.EquipmentChanged:Connect(function(equipType: string, equipId: string)
				if not self._readyForEvents then
					return
				end
				if equipType == "Shoe" and equipId ~= "Default" and equipId ~= "None" and equipId ~= "" then
					self:ShowShoeEquipped(equipId)
				end
			end)
		)
	end

	-- 2. Level Up Listener (Trigger only when level increases)
	if self._dataController and self._dataController.LevelChanged then
		table.insert(
			self._connections,
			self._dataController.LevelChanged:Connect(function(newLevel: number, oldLevel: number?)
				if not self._readyForEvents then
					return
				end
				local prev = oldLevel or 0
				if newLevel > prev and prev > 0 then
					self:ShowLevelUp(newLevel)
				end
			end)
		)
	end

	-- 3. Rebirth Celebration Listener
	if self._rebirthController and self._rebirthController.RebirthCelebration then
		table.insert(
			self._connections,
			self._rebirthController.RebirthCelebration:Connect(function(payload: any)
				if not self._readyForEvents then
					return
				end
				local rebirths = (typeof(payload) == "table" and payload.Rebirths) or 1
				self:ShowRebirth(rebirths)
			end)
		)
	end

	-- Enable milestone events after profile is ready (avoids initial login noise)
	if self._dataController and self._dataController.ProfileLoaded then
		table.insert(
			self._connections,
			self._dataController.ProfileLoaded:Connect(function()
				task.delay(0.5, function()
					self._readyForEvents = true
				end)
			end)
		)
	else
		task.delay(1.5, function()
			self._readyForEvents = true
		end)
	end

	print("[MilestonePopupViewBinder] Initialized Milestone Popup engine (Multi-channel independent display).")
end

function MilestonePopupViewBinder:Start(): ()
	-- Pre-initialize persistent feedback GUI container
	StepFeedbackViewBinder.getContainer()
	self._readyForEvents = true
end

--[[
    Finds template in ReplicatedStorage, ReplicatedStorage.UiElements, or recursively.
]]
local function locateTemplate(name: string): GuiObject?
	-- 1. Direct child of ReplicatedStorage
	local direct = ReplicatedStorage:FindFirstChild(name)
	if direct then
		if direct:IsA("GuiObject") then
			return direct
		elseif direct:IsA("ScreenGui") or direct:IsA("Folder") or direct:IsA("Model") then
			local inner = direct:FindFirstChildWhichIsA("GuiObject")
			if inner then
				return inner
			end
		end
	end

	-- 2. Child in ReplicatedStorage.UiElements folder
	local uiElements = ReplicatedStorage:FindFirstChild("UiElements")
	if uiElements then
		local inFolder = uiElements:FindFirstChild(name)
		if inFolder then
			if inFolder:IsA("GuiObject") then
				return inFolder
			elseif inFolder:IsA("ScreenGui") or inFolder:IsA("Folder") or inFolder:IsA("Model") then
				local inner = inFolder:FindFirstChildWhichIsA("GuiObject")
				if inner then
					return inner
				end
			end
		end
	end

	-- 3. Recursive FindFirstChild
	local recursive = ReplicatedStorage:FindFirstChild(name, true)
	if recursive then
		if recursive:IsA("GuiObject") then
			return recursive
		elseif recursive:IsA("ScreenGui") or recursive:IsA("Folder") or recursive:IsA("Model") then
			local inner = recursive:FindFirstChildWhichIsA("GuiObject")
			if inner then
				return inner
			end
		end
	end

	return nil
end

--[[
    Triggers the Shoe Equipped popup (EquippedPopUpForShoe -> YourLevelPopUpUi = "Equipped! x{val}/step").
    Occupies Center-Middle slot (Y = 0.46) so it coexists cleanly with Level Up popups.
]]
function MilestonePopupViewBinder:ShowShoeEquipped(shoeId: string): ()
	local shoeDef = ShoeData.getShoe(shoeId)
	local multiplier = shoeDef and shoeDef.Multiplier or 1
	local valStr = if multiplier >= 1000 then FormatUtil.formatNumber(multiplier) else tostring(multiplier)
	local content = `Equipped! x{valStr}/step`

	self:_displaySlotPopup({
		Type = "Shoe",
		TemplateName = "EquippedPopUpForShoe",
		TextTargetName = "YourLevelPopUpUi",
		DisplayText = content,
		SoundName = "ClickOnUi",
		SoundVolume = 0.7,
		SoundPitch = 1.15,
		StartY = 0.49,
		TargetY = 0.46,
		FallbackGradient0 = Color3.fromRGB(255, 175, 0),
		FallbackGradient1 = Color3.fromRGB(255, 225, 60),
		FallbackIcon = "👟",
		FallbackTag = "SHOE EQUIPPED",
	})
end

--[[
    Triggers the Level Up popup (LevelUpUi -> YourLevelPopUpUi = "Level {level}").
    Occupies Center-Upper slot (Y = 0.33) and updates instantly on rapid level ups.
]]
function MilestonePopupViewBinder:ShowLevelUp(newLevel: number): ()
	local content = `Level {newLevel}`

	self:_displaySlotPopup({
		Type = "Level",
		TemplateName = "LevelUpUi",
		TextTargetName = "YourLevelPopUpUi",
		DisplayText = content,
		SoundName = "LevelUp",
		SoundVolume = 0.8,
		SoundPitch = 1.0,
		StartY = 0.36,
		TargetY = 0.33,
		FallbackGradient0 = Color3.fromRGB(0, 190, 255),
		FallbackGradient1 = Color3.fromRGB(120, 230, 255),
		FallbackIcon = "⭐",
		FallbackTag = "LEVEL UP",
	})
end

--[[
    Triggers the Rebirth popup (NewRebirthPopUi -> YourRebirthPopUpUi = "Rebirth #{rebirth number}").
    Occupies Center slot (Y = 0.38).
]]
function MilestonePopupViewBinder:ShowRebirth(rebirthNumber: number): ()
	local content = `Rebirth #{rebirthNumber}`

	self:_displaySlotPopup({
		Type = "Rebirth",
		TemplateName = "NewRebirthPopUi",
		TextTargetName = "YourRebirthPopUpUi",
		DisplayText = content,
		SoundName = "RebirthAudio",
		SoundVolume = 0.85,
		SoundPitch = 1.0,
		StartY = 0.41,
		TargetY = 0.38,
		FallbackGradient0 = Color3.fromRGB(255, 60, 120),
		FallbackGradient1 = Color3.fromRGB(255, 140, 60),
		FallbackIcon = "👑",
		FallbackTag = "REBIRTH ACHIEVED",
	})
end

--[[
    Renders popup in its dedicated channel slot without dismissing popups from other channels.
]]
function MilestonePopupViewBinder:_displaySlotPopup(item: PopupItem): ()
	local channelKey = item.Type

	-- Increment slot token to invalidate previous lifecycle timer for this channel only
	local currentToken = (self._tokens[channelKey] or 0) + 1
	self._tokens[channelKey] = currentToken

	-- Close existing popup for THIS channel only (e.g. Level 7 -> Level 12)
	local existingPopup = self._activePopups[channelKey]
	if existingPopup and existingPopup.Parent then
		existingPopup:Destroy()
		self._activePopups[channelKey] = nil
	end

	local container = StepFeedbackViewBinder.getContainer()
	if not container then
		return
	end

	local template = locateTemplate(item.TemplateName)
	local popup: GuiObject
	local textLabel: TextLabel? = nil

	if template then
		popup = template:Clone()

		-- 1. Search for TextLabel by exact user-specified name
		textLabel = popup:FindFirstChild(item.TextTargetName, true) :: TextLabel?

		-- 2. Alias search for Rebirth / Level / Shoe labels
		if not textLabel and item.Type == "Rebirth" then
			textLabel = (popup:FindFirstChild("YourRebirthPopUpUi", true) or popup:FindFirstChild("YourRebirthPopUi", true)) :: TextLabel?
		end
		if not textLabel and (item.Type == "Level" or item.Type == "Shoe") then
			textLabel = (popup:FindFirstChild("YourLevelPopUpUi", true) or popup:FindFirstChild("YourLevelPopUi", true)) :: TextLabel?
		end

		-- 3. Flexible fallback if template itself is a TextLabel or first child TextLabel
		if not textLabel then
			if popup.Name == item.TextTargetName and popup:IsA("TextLabel") then
				textLabel = popup :: TextLabel
			else
				textLabel = popup:FindFirstChildWhichIsA("TextLabel", true)
			end
		end

		if textLabel then
			textLabel.Text = item.DisplayText
			textLabel.TextTransparency = 0
			textLabel.Visible = true
		end
	else
		popup = self:_createFallbackCard(item)
		textLabel = popup:FindFirstChild(item.TextTargetName, true) :: TextLabel?
	end

	-- Enforce full visibility and slot-specific screen positioning
	popup.AnchorPoint = Vector2.new(0.5, 0.5)
	popup.Position = UDim2.new(0.5, 0, item.StartY, 0)
	popup.Visible = true
	popup.ZIndex = 300

	-- Ensure canvas groups and frames have 0 group transparency
	if popup:IsA("CanvasGroup") then
		popup.GroupTransparency = 0
	end

	-- Attach or retrieve UIScale for smooth spring pop animation
	local uiScale = popup:FindFirstChildOfClass("UIScale")
	if not uiScale then
		uiScale = Instance.new("UIScale")
		uiScale.Parent = popup
	end
	uiScale.Scale = 0.2

	popup.Parent = container
	self._activePopups[channelKey] = popup

	-- Play celebratory audio
	SoundUtil.playSound(item.SoundName, item.SoundVolume, item.SoundPitch)

	-- Phase 1: Pop In & Float Tween
	local popTween = TweenService:Create(uiScale, TweenInfo.new(0.30, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1.0,
	})
	local floatInTween = TweenService:Create(popup, TweenInfo.new(0.30, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.new(0.5, 0, item.TargetY, 0),
	})
	popTween:Play()
	floatInTween:Play()

	-- Phase 2: Hold time asynchronously with token validation
	task.spawn(function()
		task.wait(2.2)

		-- Abort cleanup if a newer popup on this channel has already taken over
		if self._tokens[channelKey] ~= currentToken then
			return
		end

		-- Phase 3: Smooth Exit Tween
		if popup and popup.Parent then
			local exitScaleTween = TweenService:Create(uiScale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
				Scale = 0.05,
			})
			local exitFloatTween = TweenService:Create(popup, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Position = UDim2.new(0.5, 0, item.TargetY - 0.04, 0),
			})
			exitScaleTween:Play()
			exitFloatTween:Play()

			task.wait(0.27)

			if self._tokens[channelKey] == currentToken and popup and popup.Parent then
				popup:Destroy()
				if self._activePopups[channelKey] == popup then
					self._activePopups[channelKey] = nil
				end
			end
		end
	end)
end

--[[
    Creates a high-polish procedural fallback card if the template in ReplicatedStorage is missing.
]]
function MilestonePopupViewBinder:_createFallbackCard(item: PopupItem): GuiObject
	local card = Instance.new("Frame")
	card.Name = item.TemplateName
	card.Size = UDim2.new(0, 360, 0, 80)
	card.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	card.BackgroundTransparency = 0.0

	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, item.FallbackGradient0),
		ColorSequenceKeypoint.new(1, item.FallbackGradient1),
	})
	gradient.Rotation = 45
	gradient.Parent = card

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 16)
	corner.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = Color3.fromRGB(255, 255, 255)
	stroke.Transparency = 0.2
	stroke.Parent = card

	local iconBadge = Instance.new("Frame")
	iconBadge.Name = "IconBadge"
	iconBadge.Size = UDim2.new(0, 56, 0, 56)
	iconBadge.Position = UDim2.new(0, 12, 0.5, -28)
	iconBadge.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	iconBadge.BackgroundTransparency = 0.8
	iconBadge.Parent = card

	local iconCorner = Instance.new("UICorner")
	iconCorner.CornerRadius = UDim.new(1, 0)
	iconCorner.Parent = iconBadge

	local iconLabel = Instance.new("TextLabel")
	iconLabel.Size = UDim2.new(1, 0, 1, 0)
	iconLabel.BackgroundTransparency = 1
	iconLabel.Font = Enum.Font.FredokaOne
	iconLabel.TextScaled = true
	iconLabel.Text = item.FallbackIcon
	iconLabel.Parent = iconBadge

	local textContainer = Instance.new("Frame")
	textContainer.Position = UDim2.new(0, 80, 0, 10)
	textContainer.Size = UDim2.new(1, -92, 1, -20)
	textContainer.BackgroundTransparency = 1
	textContainer.Parent = card

	local tagLabel = Instance.new("TextLabel")
	tagLabel.Size = UDim2.new(1, 0, 0, 18)
	tagLabel.BackgroundTransparency = 1
	tagLabel.Font = Enum.Font.FredokaOne
	tagLabel.TextSize = 13
	tagLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	tagLabel.TextTransparency = 0.1
	tagLabel.TextXAlignment = Enum.TextXAlignment.Left
	tagLabel.Text = item.FallbackTag
	tagLabel.Parent = textContainer

	local mainLabel = Instance.new("TextLabel")
	mainLabel.Name = item.TextTargetName
	mainLabel.Size = UDim2.new(1, 0, 0, 36)
	mainLabel.Position = UDim2.new(0, 0, 0, 20)
	mainLabel.BackgroundTransparency = 1
	mainLabel.Font = Enum.Font.FredokaOne
	mainLabel.TextSize = 24
	mainLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	mainLabel.TextXAlignment = Enum.TextXAlignment.Left
	mainLabel.Text = item.DisplayText
	mainLabel.Parent = textContainer

	local textStroke = Instance.new("UIStroke")
	textStroke.Thickness = 2
	textStroke.Color = Color3.fromRGB(20, 20, 30)
	textStroke.Transparency = 0.5
	textStroke.Parent = mainLabel

	return card
end

function MilestonePopupViewBinder:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	for channelKey, popup in pairs(self._activePopups) do
		if popup and popup.Parent then
			popup:Destroy()
		end
		self._activePopups[channelKey] = nil
	end
	if _singletonInstance == self then
		_singletonInstance = nil
	end
end

return MilestonePopupViewBinder
