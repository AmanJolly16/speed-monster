--!strict
--[[
    PurchaseConfirmationViewBinder.luau
    Binds the PurchaseConfirmation ScreenGui:
    - Independent overlay popup (does NOT close background Shop/Aura/Trail/Wheel modals)
    - PurchaseMainFrame:
      1. PurchaseUi:
         - TextLabel: Item/Reward Name
         - BuyButton: Purchases for self via native MarketplaceService prompt
         - GiftButton: Opens PlayerList while keeping PurchaseUi visible
      2. PlayerList:
         - UIListLayout: Layout for server player entries
         - Clears all default Studio GiftPlayerEntry instances before rendering live player entries
         - GiftPlayerEntry (TextButton): Cloned template for each server player
      3. ConfirmPurchase:
         - GiftName (TextLabel): Name of the item/gift being sent
         - PlayerName (TextLabel): Name of the recipient
         - ConfirmButton (TextButton): Registers pending gift on server and prompts Developer Product purchase
         - CancelButton (TextButton): Closes the confirmation modal
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local MonetizationConfig = require(ReplicatedStorage.Shared.Config.MonetizationConfig)
local MonetizationRemotes = require(ReplicatedStorage.Shared.Utility.Network.MonetizationRemotes)

local localPlayer = Players.LocalPlayer

local TWEEN_TIME = 0.22
local EASE_STYLE = Enum.EasingStyle.Quad

export type PurchaseTargetInfo = MonetizationConfig.PurchaseTargetInfo

local PurchaseConfirmationViewBinder = {}
PurchaseConfirmationViewBinder.__index = PurchaseConfirmationViewBinder

function PurchaseConfirmationViewBinder.new(dataController: any?, monetizationController: any?)
	local self = setmetatable({}, PurchaseConfirmationViewBinder)
	self._dataController = dataController
	self._monetizationController = monetizationController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- Main UI Elements
	self._screenGui = nil :: ScreenGui?
	self._mainFrame = nil :: Frame?
	self._purchaseUiFrame = nil :: Frame?
	self._playerListFrame = nil :: Frame?
	self._confirmPurchaseFrame = nil :: Frame?

	-- PurchaseUi Elements
	self._purchaseUiItemLabel = nil :: TextLabel?
	self._buyButton = nil :: GuiButton?
	self._giftButton = nil :: GuiButton?

	-- PlayerList Elements
	self._playerListContainer = nil :: Frame?
	self._playerEntryTemplate = nil :: GuiObject?
	self._playerListConnections = {} :: { RBXScriptConnection }

	-- ConfirmPurchase Elements
	self._confirmGiftNameLabel = nil :: TextLabel?
	self._confirmPlayerNameLabel = nil :: TextLabel?
	self._confirmGiftTitleLabel = nil :: TextLabel?
	self._confirmButton = nil :: GuiButton?
	self._cancelButton = nil :: GuiButton?

	-- Global Exit Buttons
	self._exitButtons = {} :: { GuiButton }

	-- Cached initial frame position
	self._origMainFramePos = nil :: UDim2?

	-- State
	self._currentPurchaseInfo = nil :: PurchaseTargetInfo?
	self._selectedTargetPlayer = nil :: Player?
	self._isGiftOnly = false

	return self
end

function PurchaseConfirmationViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
	self:_bindUI()

	-- Re-bind if GUI resets or children are added
	table.insert(
		self._connections,
		self._playerGui.ChildAdded:Connect(function(child)
			if child.Name == "PurchaseConfirmation" then
				task.wait(0.1)
				self:_bindUI()
			end
		end)
	)

	-- Listen for incoming gifts to display feedback
	table.insert(
		self._connections,
		MonetizationRemotes.GiftReceived.OnClientEvent:Connect(function(payload: any)
			if payload and typeof(payload) == "table" then
				SoundUtil.playSound("Celebration")
				print(`[PurchaseConfirmationViewBinder] 🎁 Received gift '{payload.DisplayName}' from {payload.SenderName}!`)
			end
		end)
	)
end

function PurchaseConfirmationViewBinder:_bindUI(): ()
	if not self._playerGui then
		return
	end

	local screenGui = self._playerGui:FindFirstChild("PurchaseConfirmation") :: ScreenGui?
	if not screenGui then
		return
	end

	self._screenGui = screenGui
	screenGui.DisplayOrder = 500
	screenGui.ResetOnSpawn = false

	local mainFrame = screenGui:FindFirstChild("PurchaseMainFrame", true) :: Frame?
	if not mainFrame then
		return
	end

	self._mainFrame = mainFrame
	if not self._origMainFramePos then
		self._origMainFramePos = mainFrame.Position
	end

	-- Find Sub-frames
	self._purchaseUiFrame = mainFrame:FindFirstChild("PurchaseUi", true) :: Frame?
	self._playerListFrame = mainFrame:FindFirstChild("PlayerList", true) :: Frame?
	self._confirmPurchaseFrame = mainFrame:FindFirstChild("ConfirmPurchase", true) :: Frame?

	-- 1. Bind PurchaseUi Frame
	if self._purchaseUiFrame then
		self._buyButton = self._purchaseUiFrame:FindFirstChild("BuyButton", true) :: GuiButton?
		self._giftButton = self._purchaseUiFrame:FindFirstChild("GiftButton", true) :: GuiButton?

		-- Find Item Name Label (Directly named TextLabel or Title)
		local itemLabel = self._purchaseUiFrame:FindFirstChild("TextLabel") :: TextLabel?
		if not itemLabel then
			for _, child in self._purchaseUiFrame:GetDescendants() do
				if child:IsA("TextLabel") and child ~= self._buyButton and child ~= self._giftButton then
					itemLabel = child
					break
				end
			end
		end
		self._purchaseUiItemLabel = itemLabel

		if self._buyButton then
			table.insert(
				self._connections,
				self._buyButton.Activated:Connect(function()
					SoundUtil.playSound("ClickOnUi")
					self:_handleBuyForSelf()
				end)
			)
		end

		if self._giftButton then
			table.insert(
				self._connections,
				self._giftButton.Activated:Connect(function()
					SoundUtil.playSound("ClickOnUi")
					self:_showPlayerList()
				end)
			)
		end
	end

	-- 2. Bind PlayerList Frame & Cache Template
	if self._playerListFrame then
		self._playerListContainer = self._playerListFrame

		-- Cache template if found directly inside PlayerList before destroying default instances
		local existingTemplate = self._playerListFrame:FindFirstChild("GiftPlayerEntry") :: GuiObject?
		if existingTemplate and not self._playerEntryTemplate then
			self._playerEntryTemplate = existingTemplate:Clone()
			self._playerEntryTemplate.Parent = nil
			self._playerEntryTemplate.Visible = true
		end

		-- Clean out any dummy Studio instances initially
		self:_clearPlayerList()
	end

	-- Fallback template in ReplicatedStorage.UiElements
	if not self._playerEntryTemplate then
		local uiElements = ReplicatedStorage:FindFirstChild("UiElements")
		if uiElements then
			local t = uiElements:FindFirstChild("GiftPlayerEntry") :: GuiObject?
			if t then
				self._playerEntryTemplate = t:Clone()
				self._playerEntryTemplate.Parent = nil
				self._playerEntryTemplate.Visible = true
			end
		end
	end

	-- 3. Bind ConfirmPurchase Frame
	if self._confirmPurchaseFrame then
		self._confirmButton = self._confirmPurchaseFrame:FindFirstChild("ConfirmButton", true) :: GuiButton?
		self._cancelButton = self._confirmPurchaseFrame:FindFirstChild("CancelButton", true) :: GuiButton?

		self._confirmGiftNameLabel = self._confirmPurchaseFrame:FindFirstChild("GiftName", true) :: TextLabel?
		self._confirmPlayerNameLabel = self._confirmPurchaseFrame:FindFirstChild("PlayerName", true) :: TextLabel?
		self._confirmGiftTitleLabel = self._confirmPurchaseFrame:FindFirstChild("ConfirmGift", true) :: TextLabel?

		if self._confirmButton then
			table.insert(
				self._connections,
				self._confirmButton.Activated:Connect(function()
					SoundUtil.playSound("ClickOnUi")
					self:_handleConfirmGift()
				end)
			)
		end

		if self._cancelButton then
			table.insert(
				self._connections,
				self._cancelButton.Activated:Connect(function()
					SoundUtil.playSound("ClickOnUi")
					self:Close()
				end)
			)
		end
	end

	-- 4. Exit / Close / Back Buttons inside mainFrame
	for _, child in mainFrame:GetDescendants() do
		if child:IsA("GuiButton") then
			local lower = string.lower(child.Name)
			if (lower == "exitbutton" or lower == "closebutton" or lower == "exit" or lower == "close" or lower == "x")
				and child ~= self._buyButton
				and child ~= self._giftButton
				and child ~= self._confirmButton
				and child ~= self._cancelButton
			then
				table.insert(self._exitButtons, child)
				table.insert(
					self._connections,
					child.Activated:Connect(function()
						SoundUtil.playSound("ClickOnUi")
						self:Close()
					end)
				)
			elseif (lower == "backbutton" or lower == "back") and child ~= self._buyButton and child ~= self._giftButton then
				table.insert(
					self._connections,
					child.Activated:Connect(function()
						SoundUtil.playSound("ClickOnUi")
						self:_showPurchaseUi()
					end)
				)
			end
		end
	end
end

--[[
    Opens the purchase confirmation popup for the given item without closing the background panel.
    If isGiftOnly is true, hides the BuyButton (self purchase) and opens directly to gifting.
]]
function PurchaseConfirmationViewBinder:Open(purchaseInfo: PurchaseTargetInfo, isGiftOnly: boolean?): ()
	if not self._mainFrame then
		self:_bindUI()
	end

	if not self._mainFrame then
		warn("[PurchaseConfirmationViewBinder] PurchaseMainFrame not found in PlayerGui.PurchaseConfirmation!")
		return
	end

	self._currentPurchaseInfo = purchaseInfo
	self._selectedTargetPlayer = nil
	self._isGiftOnly = (isGiftOnly == true)

	if self._screenGui then
		self._screenGui.Enabled = true
	end

	-- Populate initial item name in PurchaseUi
	if self._purchaseUiItemLabel then
		self._purchaseUiItemLabel.Text = purchaseInfo.DisplayName
	end

	self:_showPurchaseUi()

	if self._isGiftOnly then
		self:_showPlayerList()
	end

	-- Independent popup animation (does not interfere with active background modals)
	local origPos = self._origMainFramePos or self._mainFrame.Position
	self._mainFrame.Visible = true
	self._mainFrame.Position = UDim2.new(
		origPos.X.Scale,
		origPos.X.Offset,
		origPos.Y.Scale + 0.03,
		origPos.Y.Offset
	)

	TweenService:Create(self._mainFrame, TweenInfo.new(TWEEN_TIME, EASE_STYLE, Enum.EasingDirection.Out), {
		Position = origPos,
	}):Play()
end

--[[
    Closes the modal and resets internal state without touching background modals.
]]
function PurchaseConfirmationViewBinder:Close(): ()
	if self._mainFrame and self._mainFrame.Visible then
		local origPos = self._origMainFramePos or self._mainFrame.Position
		local targetPos = UDim2.new(
			origPos.X.Scale,
			origPos.X.Offset,
			origPos.Y.Scale + 0.03,
			origPos.Y.Offset
		)

		local tween = TweenService:Create(self._mainFrame, TweenInfo.new(TWEEN_TIME * 0.7, EASE_STYLE, Enum.EasingDirection.In), {
			Position = targetPos,
		})
		tween:Play()
		tween.Completed:Once(function()
			if self._mainFrame then
				self._mainFrame.Visible = false
				self._mainFrame.Position = origPos
			end
			if self._screenGui then
				self._screenGui.Enabled = false
			end
		end)
	else
		if self._mainFrame then
			self._mainFrame.Visible = false
		end
		if self._screenGui then
			self._screenGui.Enabled = false
		end
	end

	self:_clearPlayerList()
	self._selectedTargetPlayer = nil
	self._currentPurchaseInfo = nil
	self._isGiftOnly = false
end

function PurchaseConfirmationViewBinder:_showPurchaseUi(): ()
	if self._purchaseUiFrame then
		self._purchaseUiFrame.Visible = true
	end
	if self._buyButton then
		self._buyButton.Visible = not self._isGiftOnly
	end
	if self._giftButton then
		self._giftButton.Visible = true
	end
	if self._playerListFrame then
		self._playerListFrame.Visible = false
	end
	if self._confirmPurchaseFrame then
		self._confirmPurchaseFrame.Visible = false
	end
end

--[[
    Displays the PlayerList alongside/over PurchaseUi without hiding PurchaseUi.
]]
function PurchaseConfirmationViewBinder:_showPlayerList(): ()
	if self._purchaseUiFrame then
		self._purchaseUiFrame.Visible = true -- Keep PurchaseUi visible as requested
	end
	if self._playerListFrame then
		self._playerListFrame.Visible = true
	end
	if self._confirmPurchaseFrame then
		self._confirmPurchaseFrame.Visible = false
	end

	self:_populatePlayerList()
end

function PurchaseConfirmationViewBinder:_showConfirmPurchase(targetPlayer: Player): ()
	self._selectedTargetPlayer = targetPlayer

	if self._purchaseUiFrame then
		self._purchaseUiFrame.Visible = false
	end
	if self._playerListFrame then
		self._playerListFrame.Visible = false
	end
	if self._confirmPurchaseFrame then
		self._confirmPurchaseFrame.Visible = true
	end

	if self._confirmGiftNameLabel and self._currentPurchaseInfo then
		self._confirmGiftNameLabel.Text = self._currentPurchaseInfo.DisplayName
	end

	if self._confirmPlayerNameLabel then
		self._confirmPlayerNameLabel.Text = targetPlayer.DisplayName
	end
end

--[[
    Destroys all GiftPlayerEntry instances and non-layout elements from PlayerList.
]]
function PurchaseConfirmationViewBinder:_clearPlayerList(): ()
	for _, conn in self._playerListConnections do
		conn:Disconnect()
	end
	table.clear(self._playerListConnections)

	if self._playerListContainer then
		for _, child in self._playerListContainer:GetChildren() do
			-- Check if this child is a layout constraint or corner/stroke
			if child:IsA("UIListLayout")
				or child:IsA("UIGridLayout")
				or child:IsA("UIPadding")
				or child:IsA("UIAspectRatioConstraint")
				or child:IsA("UICorner")
				or child:IsA("UIStroke")
				or child:IsA("UITextSizeConstraint")
				or child:IsA("UIConstraint")
			then
				-- Keep layout constraints
				continue
			end

			-- Destroy all default dummy GiftPlayerEntry instances and dynamically cloned entries
			child:Destroy()
		end
	end
end

function PurchaseConfirmationViewBinder:_populatePlayerList(): ()
	-- 1. Purge ALL default Studio GiftPlayerEntry instances and existing entries
	self:_clearPlayerList()

	if not self._playerListContainer then
		return
	end

	-- Retrieve template if not yet cached
	if not self._playerEntryTemplate then
		local uiElements = ReplicatedStorage:FindFirstChild("UiElements")
		if uiElements then
			local t = uiElements:FindFirstChild("GiftPlayerEntry") :: GuiObject?
			if t then
				self._playerEntryTemplate = t:Clone()
				self._playerEntryTemplate.Parent = nil
				self._playerEntryTemplate.Visible = true
			end
		end
	end

	local serverPlayers = Players:GetPlayers()
	local otherPlayers: { Player } = {}

	for _, p in ipairs(serverPlayers) do
		if p ~= localPlayer then
			table.insert(otherPlayers, p)
		end
	end

	-- Allow testing with local player in Studio solo play
	if #otherPlayers == 0 and RunService:IsStudio() then
		table.insert(otherPlayers, localPlayer)
	end

	if #otherPlayers == 0 then
		local emptyLabel = Instance.new("TextLabel")
		emptyLabel.Name = "EmptyPlayersNotice"
		emptyLabel.Size = UDim2.new(1, 0, 0, 44)
		emptyLabel.BackgroundTransparency = 1
		emptyLabel.Font = Enum.Font.FredokaOne
		emptyLabel.Text = "No other players in server"
		emptyLabel.TextColor3 = Color3.fromRGB(190, 190, 215)
		emptyLabel.TextSize = 16
		emptyLabel.Parent = self._playerListContainer
		return
	end

	for _, p in ipairs(otherPlayers) do
		local entry: GuiObject? = nil

		if self._playerEntryTemplate then
			entry = self._playerEntryTemplate:Clone()
		else
			-- Fallback entry button
			local fallback = Instance.new("TextButton")
			fallback.Name = `PlayerEntry_{p.UserId}`
			fallback.Size = UDim2.new(1, 0, 0, 42)
			fallback.BackgroundColor3 = Color3.fromRGB(35, 35, 55)
			fallback.AutoButtonColor = true
			fallback.Font = Enum.Font.FredokaOne
			fallback.Text = p.DisplayName
			fallback.TextColor3 = Color3.fromRGB(255, 255, 255)
			fallback.TextSize = 16

			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, 8)
			corner.Parent = fallback

			entry = fallback
		end

		if not entry then
			continue
		end

		entry.Name = `PlayerEntry_{p.UserId}`
		entry.Visible = true
		entry.Parent = self._playerListContainer

		-- Set text directly on the button if it's a TextButton
		if entry:IsA("TextButton") then
			entry.Text = p.DisplayName
		end

		-- Also update any child labels if present
		for _, child in entry:GetDescendants() do
			if child:IsA("TextLabel") then
				local lower = string.lower(child.Name)
				if lower == "displayname" or lower == "playername" or lower == "name" or lower == "textlabel" then
					child.Text = p.DisplayName
				elseif lower == "username" or lower == "handle" then
					child.Text = `@{p.Name}`
				end
			end
		end

		-- Connect click to open confirm frame
		local clickTarget: GuiButton? = if entry:IsA("GuiButton") then entry else entry:FindFirstChildOfClass("TextButton") or entry:FindFirstChildOfClass("ImageButton")
		if clickTarget then
			local conn = clickTarget.Activated:Connect(function()
				SoundUtil.playSound("ClickOnUi")
				self:_showConfirmPurchase(p)
			end)
			table.insert(self._playerListConnections, conn)
		end
	end
end

function PurchaseConfirmationViewBinder:_handleBuyForSelf(): ()
	local info = self._currentPurchaseInfo
	if not info or self._isGiftOnly then
		return
	end

	self:Close()

	if info.SelfPurchaseType == "Gamepass" then
		print(`[PurchaseConfirmationViewBinder] Prompting self GamePass purchase: {info.DisplayName} (ID: {info.SelfAssetId})`)
		pcall(function()
			MarketplaceService:PromptGamePassPurchase(localPlayer, info.SelfAssetId)
		end)
	else
		print(`[PurchaseConfirmationViewBinder] Prompting self DevProduct purchase: {info.DisplayName} (ID: {info.SelfAssetId})`)
		pcall(function()
			MarketplaceService:PromptProductPurchase(localPlayer, info.SelfAssetId)
		end)
	end
end

function PurchaseConfirmationViewBinder:_handleConfirmGift(): ()
	local info = self._currentPurchaseInfo
	local targetPlayer = self._selectedTargetPlayer

	if not info or not targetPlayer then
		self:Close()
		return
	end

	local giftProductId = info.GiftProductId
	if not giftProductId or giftProductId <= 0 then
		warn(`[PurchaseConfirmationViewBinder] No gift Developer Product configured for '{info.DisplayName}'`)
		self:Close()
		return
	end

	-- Register pending gift on server before prompting purchase
	print(`[PurchaseConfirmationViewBinder] Registering gift for {targetPlayer.Name} (Product {giftProductId}, Item: {info.ItemId})...`)
	local success, result = pcall(function()
		return MonetizationRemotes.SetPendingGift:InvokeServer(
			targetPlayer.UserId,
			giftProductId,
			info.ItemId,
			info.ItemType
		)
	end)

	self:Close()

	if success and result and result.success == true then
		print(`[PurchaseConfirmationViewBinder] Prompting gift DevProduct {giftProductId} for {targetPlayer.Name}...`)
		pcall(function()
			MarketplaceService:PromptProductPurchase(localPlayer, giftProductId)
		end)
	else
		warn("[PurchaseConfirmationViewBinder] Failed to register gift with server:", result and result.message or "Unknown error")
	end
end

function PurchaseConfirmationViewBinder:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	self:_clearPlayerList()
end

return PurchaseConfirmationViewBinder
