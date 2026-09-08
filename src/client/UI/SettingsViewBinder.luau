--!strict
--[[
    SettingsViewBinder.luau
    Authoritative Settings UI binder for Studio SettingsUi:
    - Exact hierarchy matching:
        SettingsUi (ScreenGui) -> SettingsFrame -> Frame -> Codes -> EnterCodes -> TextBox
        SettingsUi (ScreenGui) -> SettingsFrame -> Frame -> JumpNumber -> TextBox
        SettingsUi (ScreenGui) -> SettingsFrame -> Frame -> SpeedNumber -> TextBox
        SettingsUi (ScreenGui) -> SettingsFrame -> Frame -> OnButton (TextButton / ImageButton / Frame)
    - Audio ON (0,255,0 Green) / OFF (255,0,0 Red) toggle with multi-platform input support (Activated, Touch)
    - Speed Limit & Jump Limit live tracking and clamp overrides
    - Redeem Codes input requiring Roblox Group membership with automatic GroupService:PromptJoinAsync prompt
    - Modal open/close integration via ModalUtil with debounce protection
]]

local GroupService = game:GetService("GroupService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local ModalUtil = require(script.Parent.ModalUtil)

local localPlayer = Players.LocalPlayer

local COLOR_BTN_BG_ON = Color3.fromRGB(0, 255, 0) -- Green for TextButton BackgroundColor3
local COLOR_BTN_BG_OFF = Color3.fromRGB(255, 0, 0) -- Red for TextButton BackgroundColor3

local COLOR_BTN_STROKE_ON = Color3.fromRGB(0, 140, 0) -- Dark Green for TextButton UIStroke
local COLOR_BTN_STROKE_OFF = Color3.fromRGB(140, 0, 0) -- Dark Red for TextButton UIStroke

local AUDIO_BUTTON_CANDIDATE_NAMES = {
	"OnButton",
	"OffButton",
	"MusicButton",
	"AudioButton",
	"SoundButton",
	"MusicToggle",
	"AudioToggle",
	"SoundToggle",
	"Music",
	"Audio",
	"Sound",
	"OnOff",
	"MusicOnOff",
	"AudioOnOff",
}

local function isLocalPlayerInGroup(): boolean
	if localPlayer:GetAttribute("IsGroupMember") == true then
		return true
	end
	local inGroup = false
	local success = pcall(function()
		inGroup = localPlayer:GetRankInGroup(GameConfig.GROUP_ID) > 0 or localPlayer:IsInGroup(GameConfig.GROUP_ID)
	end)
	if success and inGroup then
		localPlayer:SetAttribute("IsGroupMember", true)
		return true
	end
	return false
end

local function updateAudioButtonVisuals(btn: GuiObject, isAudioOn: boolean)
	local text = if isAudioOn then "ON" else "OFF"
	local btnBgColor = if isAudioOn then COLOR_BTN_BG_ON else COLOR_BTN_BG_OFF
	local btnStrokeColor = if isAudioOn then COLOR_BTN_STROKE_ON else COLOR_BTN_STROKE_OFF

	-- 1. Locate TextButton (inside OnButton Frame or btn itself)
	local textBtn = if btn:IsA("TextButton") then btn else (btn:FindFirstChildOfClass("TextButton") or btn:FindFirstChildWhichIsA("TextButton", true))

	if textBtn then
		-- Change background colour of the TextButton
		textBtn.BackgroundColor3 = btnBgColor

		-- Change UIStroke of the TextButton
		local stroke = textBtn:FindFirstChildOfClass("UIStroke")
		if stroke then
			stroke.Color = btnStrokeColor
		end

		-- 2. Locate TextLabel inside TextButton and change only its text
		local textLabel = textBtn:FindFirstChildOfClass("TextLabel") or textBtn:FindFirstChildWhichIsA("TextLabel", true)
		if textLabel then
			textLabel.Text = text
		end
	end
end

local SettingsViewBinder = {}
SettingsViewBinder.__index = SettingsViewBinder

function SettingsViewBinder.new(dataController: any, settingsController: any)
	local self = setmetatable({}, SettingsViewBinder)
	self._dataController = dataController
	self._settingsController = settingsController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- UI References
	self._openButton = nil :: GuiButton?
	self._openButtonConn = nil :: RBXScriptConnection?
	self._settingsGui = nil :: ScreenGui?
	self._modalFrame = nil :: GuiObject?
	self._exitButton = nil :: GuiButton?
	self._exitButtonConn = nil :: RBXScriptConnection?

	self._onButton = nil :: GuiObject?
	self._onButtonConns = {} :: { RBXScriptConnection }

	self._speedBox = nil :: TextBox?
	self._speedBoxConn = nil :: RBXScriptConnection?

	self._jumpBox = nil :: TextBox?
	self._jumpBoxConn = nil :: RBXScriptConnection?

	self._codeBox = nil :: TextBox?
	self._codeBoxConn = nil :: RBXScriptConnection?
	self._redeemButton = nil :: GuiButton?
	self._redeemButtonConn = nil :: RBXScriptConnection?

	self._isSubmittingCode = false
	self._isPromptingGroup = false
	self._lastModalToggleTime = 0

	return self
end

function SettingsViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- Dynamic discovery on UI respawn / reconstruction
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			local name = descendant.Name
			local lowerName = string.lower(name)
			if
				name == "SettingsUi"
				or name == "SettingsFrame"
				or name == "SettingsButton"
				or name == "SettingsPanelOpenButton"
				or name == "SettingButton"
				or name == "OnButton"
				or name == "SpeedNumber"
				or name == "JumpNumber"
				or name == "Codes"
				or name == "EnterCodes"
				or name == "LeftBar"
				or name == "RightBar"
				or string.find(lowerName, "setting")
				or string.find(lowerName, "music")
				or string.find(lowerName, "audio")
			then
				task.defer(function()
					self:_bindUI()
					self:_updateControls()
				end)
			end
		end)
	)

	if self._dataController then
		self._dataController.SpeedChanged:Connect(function()
			self:_updateControls()
		end)
		self._dataController.ProfileLoaded:Connect(function()
			self:_updateControls()
		end)
	end

	if self._settingsController then
		self._settingsController.SettingChanged:Connect(function()
			self:_updateControls()
		end)
	end
end

function SettingsViewBinder:Start(): ()
	self:_bindUI()
	self:_updateControls()

	if self._modalFrame then
		self._modalFrame.Visible = false
	end
	if self._settingsGui then
		self._settingsGui.Enabled = false
	end
end

--[[
    Discovers and binds to Studio SettingsUi hierarchy and buttons.
]]
function SettingsViewBinder:_bindUI(): ()
	local playerGui = self._playerGui or localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- 1. Find Studio SettingsUi ScreenGui
	local settingsGui = playerGui:FindFirstChild("SettingsUi") :: ScreenGui?
	if not settingsGui then
		for _, gui in playerGui:GetChildren() do
			if gui:IsA("ScreenGui") and (gui.Name == "SettingsUi" or gui.Name == "Settings" or gui.Name == "SettingsGui") then
				settingsGui = gui
				break
			end
		end
	end

	if settingsGui then
		self._settingsGui = settingsGui
		settingsGui.ResetOnSpawn = false

		-- Master modal frame: SettingsUi -> SettingsFrame -> Frame (or top container)
		local settingsFrame = settingsGui:FindFirstChild("SettingsFrame", true) :: GuiObject?
			or settingsGui:FindFirstChildOfClass("Frame")

		local innerFrame = settingsFrame and (settingsFrame:FindFirstChild("Frame") or settingsFrame:FindFirstChildOfClass("Frame")) or settingsFrame
		local targetModal = settingsFrame or settingsGui:FindFirstChildWhichIsA("GuiObject", true)

		if targetModal and targetModal:IsA("GuiObject") then
			self._modalFrame = targetModal
		end

		local container = innerFrame or settingsFrame or settingsGui

		-- 2. OnButton: SettingsUi -> SettingsFrame -> Frame -> OnButton (TextButton / ImageButton / Frame)
		local onBtn: GuiObject? = nil

		-- Priority 2a: Explicit candidate names
		for _, candidate in ipairs(AUDIO_BUTTON_CANDIDATE_NAMES) do
			local found = container:FindFirstChild(candidate, true) or settingsGui:FindFirstChild(candidate, true)
			if found and found:IsA("GuiObject") then
				onBtn = found
				break
			end
		end

		-- Priority 2b: Search descendants by name match
		if not onBtn then
			for _, desc in settingsGui:GetDescendants() do
				if desc:IsA("GuiObject") then
					local lowerName = string.lower(desc.Name)
					if
						lowerName == "onbutton"
						or lowerName == "offbutton"
						or lowerName == "musicbutton"
						or lowerName == "audiobutton"
						or lowerName == "soundbutton"
						or lowerName == "musictoggle"
						or lowerName == "audiotoggle"
						or lowerName == "onoff"
						or lowerName == "music"
						or lowerName == "audio"
					then
						onBtn = desc
						break
					end
				end
			end
		end

		if onBtn and self._onButton ~= onBtn then
			self:_bindAudioToggleButton(onBtn)
		end

		-- 3. SpeedNumber: SettingsUi -> SettingsFrame -> Frame -> SpeedNumber -> TextBox
		local speedContainer = container:FindFirstChild("SpeedNumber", true) :: Instance?
			or settingsGui:FindFirstChild("SpeedNumber", true)
		local speedBox: TextBox? = nil
		if speedContainer then
			if speedContainer:IsA("TextBox") then
				speedBox = speedContainer
			else
				speedBox = speedContainer:FindFirstChildWhichIsA("TextBox", true)
			end
		end

		if speedBox and speedBox:IsA("TextBox") and self._speedBox ~= speedBox then
			self._speedBox = speedBox
			if self._speedBoxConn then
				self._speedBoxConn:Disconnect()
			end
			self._speedBoxConn = speedBox.FocusLost:Connect(function(enterPressed: boolean)
				self:_onSpeedLimitSubmitted(speedBox.Text)
			end)
		end

		-- 4. JumpNumber: SettingsUi -> SettingsFrame -> Frame -> JumpNumber -> TextBox
		local jumpContainer = container:FindFirstChild("JumpNumber", true) :: Instance?
			or settingsGui:FindFirstChild("JumpNumber", true)
		local jumpBox: TextBox? = nil
		if jumpContainer then
			if jumpContainer:IsA("TextBox") then
				jumpBox = jumpContainer
			else
				jumpBox = jumpContainer:FindFirstChildWhichIsA("TextBox", true)
			end
		end

		if jumpBox and jumpBox:IsA("TextBox") and self._jumpBox ~= jumpBox then
			self._jumpBox = jumpBox
			if self._jumpBoxConn then
				self._jumpBoxConn:Disconnect()
			end
			self._jumpBoxConn = jumpBox.FocusLost:Connect(function(enterPressed: boolean)
				self:_onJumpLimitSubmitted(jumpBox.Text)
			end)
		end

		-- 5. Codes: SettingsUi -> SettingsFrame -> Frame -> Codes -> EnterCodes -> TextBox
		local codesContainer = container:FindFirstChild("Codes", true) :: Instance?
			or settingsGui:FindFirstChild("Codes", true)
		local enterCodesContainer = codesContainer and codesContainer:FindFirstChild("EnterCodes", true) or codesContainer

		local codeBox: TextBox? = nil
		if enterCodesContainer then
			if enterCodesContainer:IsA("TextBox") then
				codeBox = enterCodesContainer
			else
				codeBox = enterCodesContainer:FindFirstChildWhichIsA("TextBox", true)
			end
		end
		if not codeBox and codesContainer then
			codeBox = codesContainer:FindFirstChildWhichIsA("TextBox", true)
		end

		if codeBox and codeBox:IsA("TextBox") and self._codeBox ~= codeBox then
			self._codeBox = codeBox
			if self._codeBoxConn then
				self._codeBoxConn:Disconnect()
			end
			self._codeBoxConn = codeBox.FocusLost:Connect(function(enterPressed: boolean)
				if enterPressed or (codeBox.Text and string.len(string.gsub(codeBox.Text, "%s+", "")) > 0) then
					self:_onRedeemCodeSubmitted()
				end
			end)
		end

		-- Optional Redeem Button inside Codes
		local redeemBtn: GuiButton? = nil
		if codesContainer then
			local foundRedeem = codesContainer:FindFirstChild("Redeem", true)
				or codesContainer:FindFirstChild("RedeemButton", true)
				or codesContainer:FindFirstChild("Claim", true)
				or codesContainer:FindFirstChild("Submit", true)
			if foundRedeem and foundRedeem:IsA("GuiButton") then
				redeemBtn = foundRedeem
			end
		end

		if redeemBtn and self._redeemButton ~= redeemBtn then
			self._redeemButton = redeemBtn
			if self._redeemButtonConn then
				self._redeemButtonConn:Disconnect()
			end
			self._redeemButtonConn = redeemBtn.Activated:Connect(function()
				self:_onRedeemCodeSubmitted()
			end)
		end

		-- 6. Exit Button: SettingsUi / SettingsFrame / Frame -> ExitButton / CloseButton / X
		local exitBtn: GuiButton? = nil
		local foundExit = container:FindFirstChild("ExitButton", true)
			or container:FindFirstChild("CloseButton", true)
			or settingsGui:FindFirstChild("ExitButton", true)
			or settingsGui:FindFirstChild("CloseButton", true)

		if foundExit and foundExit:IsA("GuiButton") then
			exitBtn = foundExit
		end

		if not exitBtn then
			for _, desc in settingsGui:GetDescendants() do
				if desc:IsA("GuiButton") and desc ~= onBtn and desc ~= redeemBtn then
					local lowerName = desc.Name:lower()
					if
						lowerName == "exitbutton"
						or lowerName == "exit"
						or lowerName == "closebutton"
						or lowerName == "close"
						or lowerName == "x"
						or lowerName == "xbutton"
						or (desc:IsA("TextButton") and (desc.Text == "X" or desc.Text == "x"))
					then
						exitBtn = desc
						break
					end
				end
			end
		end

		if exitBtn and self._exitButton ~= exitBtn then
			self._exitButton = exitBtn
			if self._exitButtonConn then
				self._exitButtonConn:Disconnect()
			end
			self._exitButtonConn = exitBtn.Activated:Connect(function()
				self:_closeModal()
			end)
		end
	end

	-- 7. Bind Open Button in LeftPanel / LeftBar / RightBar / HUD
	self:_bindHUDOpenButton()
end

--[[
    Robustly binds audio toggle click & touch listeners to OnButton.
]]
function SettingsViewBinder:_bindAudioToggleButton(onBtn: GuiObject): ()
	self._onButton = onBtn
	for _, conn in self._onButtonConns do
		conn:Disconnect()
	end
	table.clear(self._onButtonConns)

	local lastClickTime = 0
	local function triggerToggle()
		local now = os.clock()
		if (now - lastClickTime) < 0.20 then
			return
		end
		lastClickTime = now
		self:_onAudioToggleClicked()
	end

	-- Ensure button is active for input detection
	pcall(function()
		(onBtn :: any).Active = true
		(onBtn :: any).Selectable = true
	end)

	if onBtn:IsA("GuiButton") then
		table.insert(self._onButtonConns, onBtn.Activated:Connect(triggerToggle))
	else
		table.insert(
			self._onButtonConns,
			onBtn.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					triggerToggle()
				end
			end)
		)
	end

	-- Also bind to descendant buttons inside OnButton Frame (e.g. OnButton -> TextButton -> TextLabel)
	for _, child in onBtn:GetDescendants() do
		if child:IsA("GuiButton") then
			pcall(function()
				child.Active = true
				child.Selectable = true
			end)
			table.insert(self._onButtonConns, child.Activated:Connect(triggerToggle))
		elseif child:IsA("TextLabel") then
			pcall(function()
				child.Active = false
			end)
		end
	end
end

--[[
    Binds the Settings open button on the player's HUD.
]]
function SettingsViewBinder:_bindHUDOpenButton(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	local targetBtn: GuiButton? = nil

	-- Priority 1: Search in LeftPanel / LeftBar
	local leftPanel = playerGui:FindFirstChild("LeftPanel", true) or playerGui:FindFirstChild("LeftBar", true)
	if leftPanel then
		local found = leftPanel:FindFirstChild("SettingsButton", true)
			or leftPanel:FindFirstChild("SettingsPanelOpenButton", true)
			or leftPanel:FindFirstChild("SettingButton", true)
			or leftPanel:FindFirstChild("Settings", true)
		if found and found:IsA("GuiButton") then
			targetBtn = found
		end
	end

	-- Priority 2: Search anywhere in PlayerGui for Settings button
	if not targetBtn then
		local anySettings = playerGui:FindFirstChild("SettingsButton", true)
			or playerGui:FindFirstChild("SettingsPanelOpenButton", true)
			or playerGui:FindFirstChild("SettingButton", true)
		if anySettings and anySettings:IsA("GuiButton") then
			targetBtn = anySettings
		end
	end

	if not targetBtn then
		for _, desc in playerGui:GetDescendants() do
			if desc:IsA("GuiButton") then
				local lower = desc.Name:lower()
				if string.find(lower, "setting") then
					targetBtn = desc
					break
				end
			end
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
			self:_toggleModal()
		end)
	end
end

function SettingsViewBinder:_toggleModal(): ()
	local now = os.clock()
	if (now - self._lastModalToggleTime) < 0.25 then
		return
	end
	self._lastModalToggleTime = now

	if self._modalFrame then
		if self._modalFrame.Visible then
			self:_closeModal()
		else
			self:_openModal()
		end
	else
		if self._settingsGui then
			self._settingsGui.Enabled = not self._settingsGui.Enabled
			if self._settingsGui.Enabled then
				self:_bindUI()
				self:_updateControls()
			end
		end
	end
end

function SettingsViewBinder:_openModal(): ()
	self:_bindUI()
	self:_updateControls()

	if self._modalFrame then
		ModalUtil.open(self._modalFrame)
	elseif self._settingsGui then
		self._settingsGui.Enabled = true
	end

	SoundUtil.playSound("ClickOnUi")
end

function SettingsViewBinder:_closeModal(): ()
	if self._modalFrame then
		ModalUtil.close(self._modalFrame)
	elseif self._settingsGui then
		self._settingsGui.Enabled = false
	end

	SoundUtil.playSound("ClickOnUi")
end

--[[
    Updates all visual elements (OnButton color/text, SpeedNumber, JumpNumber).
]]
function SettingsViewBinder:_updateControls(): ()
	local isAudioOn = if self._settingsController then self._settingsController:GetAudioEnabled() else true
	local speedStat = if self._dataController then self._dataController:GetSpeed() else 0
	local damping = if self._settingsController then self._settingsController:GetSpeedScale() else 100
	local speedLimit = if self._settingsController then self._settingsController:GetSpeedLimit() else nil
	local jumpLimit = if self._settingsController then self._settingsController:GetJumpLimit() else nil

	local maxPhysicalSpeed = math.round(MathUtil.calculateWalkSpeed(speedStat, damping))
	local maxPhysicalJump = math.round(MathUtil.calculateJumpPower(speedStat, damping))

	-- 1. Update OnButton state safely without errors
	if self._onButton then
		updateAudioButtonVisuals(self._onButton, isAudioOn)
	end

	-- 2. Update SpeedNumber TextBox with Physical WalkSpeed (only when player is not actively editing)
	if self._speedBox and not self._speedBox:IsFocused() then
		if speedLimit ~= nil then
			local effective = math.min(maxPhysicalSpeed, math.max(GameConfig.BASE_WALKSPEED, speedLimit))
			self._speedBox.Text = tostring(effective)
		else
			self._speedBox.Text = tostring(maxPhysicalSpeed)
		end
	end

	-- 3. Update JumpNumber TextBox with Physical JumpPower (only when player is not actively editing)
	if self._jumpBox and not self._jumpBox:IsFocused() then
		if jumpLimit ~= nil then
			local effective = math.min(maxPhysicalJump, math.max(GameConfig.BASE_JUMP_POWER, jumpLimit))
			self._jumpBox.Text = tostring(effective)
		else
			self._jumpBox.Text = tostring(maxPhysicalJump)
		end
	end
end

function SettingsViewBinder:_onAudioToggleClicked(): ()
	if not self._settingsController then
		return
	end

	local newState = self._settingsController:ToggleAudio()
	SoundUtil.playSound("ClickOnUi")

	if self._onButton then
		updateAudioButtonVisuals(self._onButton, newState)
	end
end

function SettingsViewBinder:_onSpeedLimitSubmitted(text: string): ()
	if not self._settingsController then
		return
	end

	local speedStat = if self._dataController then self._dataController:GetSpeed() else 0
	local damping = self._settingsController:GetSpeedScale()
	local maxPhysicalSpeed = math.round(MathUtil.calculateWalkSpeed(speedStat, damping))

	local cleanText = string.gsub(text or "", "%s+", "")
	local parsedNumber = tonumber(cleanText)

	if parsedNumber ~= nil and parsedNumber >= 0 then
		local clamped = math.clamp(math.floor(parsedNumber), GameConfig.BASE_WALKSPEED, maxPhysicalSpeed)
		self._settingsController:SetSpeedLimit(clamped)
		if self._speedBox then
			self._speedBox.Text = tostring(clamped)
		end
	else
		-- Reset override back to auto tracking current physical speed
		self._settingsController:SetSpeedLimit(nil)
		if self._speedBox then
			self._speedBox.Text = tostring(maxPhysicalSpeed)
		end
	end

	SoundUtil.playSound("ClickOnUi", 0.5)
end

function SettingsViewBinder:_onJumpLimitSubmitted(text: string): ()
	if not self._settingsController then
		return
	end

	local speedStat = if self._dataController then self._dataController:GetSpeed() else 0
	local damping = self._settingsController:GetSpeedScale()
	local maxPhysicalJump = math.round(MathUtil.calculateJumpPower(speedStat, damping))

	local cleanText = string.gsub(text or "", "%s+", "")
	local parsedNumber = tonumber(cleanText)

	if parsedNumber ~= nil and parsedNumber >= 0 then
		local clamped = math.clamp(math.floor(parsedNumber), GameConfig.BASE_JUMP_POWER, maxPhysicalJump)
		self._settingsController:SetJumpLimit(clamped)
		if self._jumpBox then
			self._jumpBox.Text = tostring(clamped)
		end
	else
		-- Reset override back to auto tracking current physical jump
		self._settingsController:SetJumpLimit(nil)
		if self._jumpBox then
			self._jumpBox.Text = tostring(maxPhysicalJump)
		end
	end

	SoundUtil.playSound("ClickOnUi", 0.5)
end

function SettingsViewBinder:_onRedeemCodeSubmitted(): ()
	if self._isSubmittingCode or not self._codeBox or not self._settingsController then
		return
	end

	local rawText = self._codeBox.Text or ""
	local cleanText = string.gsub(rawText, "%s+", "")
	if string.len(cleanText) == 0 then
		return
	end

	-- Group membership check on client before making request
	if not isLocalPlayerInGroup() then
		if self._isPromptingGroup then
			return
		end
		self._isPromptingGroup = true
		self:_showFeedbackToast("Join our group to redeem codes!", Color3.fromRGB(241, 196, 15))

		task.spawn(function()
			local success, result = pcall(function()
				return GroupService:PromptJoinAsync(GameConfig.GROUP_ID)
			end)
			self._isPromptingGroup = false

			if
				success
				and (
					result == Enum.GroupMembershipStatus.Joined
					or result == Enum.GroupMembershipStatus.AlreadyMember
				)
			then
				localPlayer:SetAttribute("IsGroupMember", true)
				self:_submitCodeToServer(cleanText)
			end
		end)
		return
	end

	self:_submitCodeToServer(cleanText)
end

function SettingsViewBinder:_submitCodeToServer(cleanText: string): ()
	self._isSubmittingCode = true
	SoundUtil.playSound("ClickOnUi")

	task.spawn(function()
		local success, message, reward, reason = self._settingsController:RedeemCode(cleanText)
		self._isSubmittingCode = false

		if success then
			if self._codeBox then
				self._codeBox.Text = ""
			end
			SoundUtil.playSound("ClaimingHoop", 0.9)
			self:_showFeedbackToast(message or "Code redeemed!", Color3.fromRGB(46, 204, 113))
		elseif reason == "NOT_IN_GROUP" then
			self:_showFeedbackToast("Join our group to redeem codes!", Color3.fromRGB(241, 196, 15))
			if not self._isPromptingGroup then
				self._isPromptingGroup = true
				task.spawn(function()
					local pSuccess, result = pcall(function()
						return GroupService:PromptJoinAsync(GameConfig.GROUP_ID)
					end)
					self._isPromptingGroup = false
					if
						pSuccess
						and (
							result == Enum.GroupMembershipStatus.Joined
							or result == Enum.GroupMembershipStatus.AlreadyMember
						)
					then
						localPlayer:SetAttribute("IsGroupMember", true)
						self:_submitCodeToServer(cleanText)
					end
				end)
			end
		else
			SoundUtil.playSound("ClickOnUi", 0.6)
			self:_showFeedbackToast(message or "Failed to redeem code.", Color3.fromRGB(231, 76, 60))
		end
	end)
end

--[[
    Displays animated floating feedback toast on code submission.
]]
function SettingsViewBinder:_showFeedbackToast(message: string, color: Color3): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	local feedbackGui = playerGui:FindFirstChild("SpeedMonsterFeedbackGui") :: ScreenGui?
	local container = feedbackGui and feedbackGui:FindFirstChild("StepFeedbackContainer") :: Frame?
	local parentTarget = container or self._modalFrame or playerGui:FindFirstChildOfClass("ScreenGui")

	if not parentTarget then
		return
	end

	local toast = Instance.new("Frame")
	toast.Name = "CodeFeedbackToast"
	toast.AnchorPoint = Vector2.new(0.5, 0.5)
	toast.Position = UDim2.new(0.5, 0, 0.35, 0)
	toast.Size = UDim2.new(0, 320, 0, 48)
	toast.BackgroundColor3 = Color3.fromRGB(25, 25, 35)
	toast.ZIndex = 300
	toast.Parent = parentTarget

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = toast

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2.5
	stroke.Color = color
	stroke.Parent = toast

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -20, 1, 0)
	label.Position = UDim2.new(0, 10, 0, 0)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.Text = message
	label.TextScaled = true
	label.TextColor3 = color
	label.ZIndex = 301
	label.Parent = toast

	local scale = Instance.new("UIScale")
	scale.Scale = 0.5
	scale.Parent = toast

	TweenService:Create(scale, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1.0 }):Play()

	task.delay(2.5, function()
		if not toast or not toast.Parent then
			return
		end
		local fade = TweenService:Create(toast, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			BackgroundTransparency = 1,
		})
		TweenService:Create(stroke, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 }):Play()
		TweenService:Create(label, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { TextTransparency = 1 }):Play()
		fade:Play()
		fade.Completed:Once(function()
			toast:Destroy()
		end)
	end)
end

function SettingsViewBinder:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)

	if self._openButtonConn then
		self._openButtonConn:Disconnect()
	end
	if self._exitButtonConn then
		self._exitButtonConn:Disconnect()
	end
	if self._redeemButtonConn then
		self._redeemButtonConn:Disconnect()
	end

	for _, conn in self._onButtonConns do
		conn:Disconnect()
	end
	table.clear(self._onButtonConns)

	if self._speedBoxConn then
		self._speedBoxConn:Disconnect()
	end
	if self._jumpBoxConn then
		self._jumpBoxConn:Disconnect()
	end
	if self._codeBoxConn then
		self._codeBoxConn:Disconnect()
	end
end

return SettingsViewBinder
