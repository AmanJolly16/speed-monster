--!strict
--[[
    ShopViewBinder.luau
    Authoritative View Binder for the Robux Store:
    - Binds HUD 'RobuxStoreButton' in LeftPanel / LeftBar to open/close 'RobuxShop' modal via ModalUtil
    - Seamless tab switching between PassesHolder (default), GemsHolder, BoostsHolder, and PacksHolder
    - Hooks BuyButton on all pass cards, gem packs, boost packs, and starter packs
    - Dynamically displays "OWNED" state on purchased GamePasses
    - 100% resilient to character respawns and dynamically loaded UI
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local MonetizationConfig = require(ReplicatedStorage.Shared.Config.MonetizationConfig)
local ModalUtil = require(script.Parent.ModalUtil)
local NotificationBadgeUtil = require(script.Parent.NotificationBadgeUtil)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)

local localPlayer = Players.LocalPlayer

local STARTER_PACK_MAX_PLAYTIME_SECONDS = 900 -- 15 minutes of cumulative all-time career playtime

type TabType = "Passes" | "Gems" | "Boosts" | "Packs"

local ShopViewBinder = {}
ShopViewBinder.__index = ShopViewBinder

function ShopViewBinder.new(dataController: any, monetizationController: any)
	local self = setmetatable({}, ShopViewBinder)
	self._dataController = dataController
	self._monetizationController = monetizationController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- Cached UI references
	self._hudButton = nil :: GuiButton?
	-- Packs HUD Open Button (in RightPanel -> RightBar -> PacksPanelOpenButton)
	self._packsPanelOpenButton = nil :: GuiButton?
	self._packsPanelOpenConn = nil :: RBXScriptConnection?

	-- Starter Pack Special Offer Button (in RightPanel -> RightBar -> StarterPackButton)
	self._starterPackButton = nil :: GuiObject?
	self._starterPackConns = {} :: { RBXScriptConnection }
	self._starterPackBadge = nil :: GuiObject?
	self._clientSessionStart = os.clock()

	-- ExtraInventory HUD Button (in BottomPanel -> Bottom -> ExtraInventory -> ImageButton)
	self._extraInventoryButton = nil :: GuiButton?
	self._extraInventoryConn = nil :: RBXScriptConnection?

	self._screenGui = nil :: ScreenGui?
	self._modalFrame = nil :: GuiObject?
	self._exitButton = nil :: GuiButton?
	self._exitConn = nil :: RBXScriptConnection?

	-- Tab Buttons & Holders
	self._tabButtons = {} :: { [TabType]: GuiObject }
	self._tabConns = {} :: { [TabType]: RBXScriptConnection }
	self._holders = {} :: { [TabType]: GuiObject }
	self._activeTab = "Passes" :: TabType

	-- Card Button connections
	self._cardConns = {} :: { RBXScriptConnection }

	return self
end

function ShopViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- Prevent ScreenGuis from resetting
	self:_enforceNoResetOnSpawn()

	-- Re-bind and refresh on character respawn
	table.insert(
		self._connections,
		localPlayer.CharacterAdded:Connect(function()
			self:_enforceNoResetOnSpawn()
			task.defer(function()
				self:_attemptBind()
				self:_updateUI()
				self:_updateStarterPackButton()
			end)
			task.delay(0.15, function()
				self:_attemptBind()
				self:_updateUI()
				self:_updateStarterPackButton()
			end)
			task.delay(0.5, function()
				self:_attemptBind()
				self:_updateUI()
				self:_updateStarterPackButton()
			end)
		end)
	)

	-- Dynamic DescendantAdded listener
	local updateScheduled = false
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("ScreenGui") and (descendant.Name == "RobuxShop" or string.find(string.lower(descendant.Name), "shop") or string.find(string.lower(descendant.Name), "store")) then
				descendant.ResetOnSpawn = false
			end

			if descendant:IsA("GuiObject") or descendant:IsA("ScreenGui") then
				local dName = string.lower(descendant.Name)
				if string.find(dName, "robux") or string.find(dName, "shop") or string.find(dName, "store") or string.find(dName, "pass") or string.find(dName, "gem") or string.find(dName, "boost") or string.find(dName, "starter") or string.find(dName, "pack") or string.find(dName, "extrainventory") or string.find(dName, "bottompanel") or string.find(dName, "rightpanel") or string.find(dName, "rightbar") then
					if not updateScheduled then
						updateScheduled = true
						task.defer(function()
							updateScheduled = false
							self:_attemptBind()
							self:_updateUI()
							self:_updateStarterPackButton()
						end)
					end
				end
			end
		end)
	)

	-- Listen for real-time gamepass purchases
	if self._monetizationController then
		table.insert(
			self._connections,
			self._monetizationController.GamePassPurchased:Connect(function(passKey: string, passId: number)
				self:_updateUI()
				if passKey ~= "RESET_ALL" and passKey ~= "SYNC" and passKey ~= "RESET" then
					if passKey == "StarterPack" or passId == 1968013303 then
						self:_celebratePurchase("⭐ STARTER PACK UNLOCKED!", "+20K Speed, +1K Gems & Turbo Striders!")
					else
						local def = MonetizationConfig.getGamepassByKey(passKey)
						local name = def and def.Name or passKey
						self:_celebratePurchase("👑 GAMEPASS UNLOCKED!", name)
					end
				end
			end)
		)

		table.insert(
			self._connections,
			self._monetizationController.ProductPurchased:Connect(function(productId: number, payload: any)
				self:_updateUI()
				-- Spin purchases do not show any popup/banner - spins are silently added to profile
				if payload and typeof(payload) == "table" and payload.Type == "Spins" then
					return
				end
				if MonetizationConfig.getSpinPackById(productId) then
					return
				end
				if productId == 3712127927 or productId == 3712127967 or productId == 3712128020 or productId == 3712128130 then
					return
				end

				if payload and typeof(payload) == "table" then
					if payload.Type == "Gems" then
						self:_celebratePurchase("💎 GEMS PURCHASED!", `+{FormatUtil.formatNumber(payload.Amount or 0)} Gems`)
					elseif payload.Type == "Boost" then
						self:_celebratePurchase("⚡ 2x BOOST ACTIVATED!", payload.DisplayName or "2x Speed Boost")
					elseif payload.Type == "StarterPack" then
						self:_celebratePurchase("⭐ STARTER PACK UNLOCKED!", "+20K Speed, +1K Gems & Turbo Striders!")
					else
						self:_celebratePurchase("🎉 PURCHASE SUCCESSFUL!", payload.DisplayName or "Thank you for your purchase!")
					end
				else
					local gemPack = MonetizationConfig.getGemPack(tostring(productId))
					if gemPack then
						self:_celebratePurchase("💎 GEMS PURCHASED!", `+{FormatUtil.formatNumber(gemPack.BaseGems)} Gems`)
					else
						self:_celebratePurchase("🎉 PURCHASE SUCCESSFUL!", "Thank you for your purchase!")
					end
				end
			end)
		)
	end

	-- Listen for data changes
	if self._dataController then
		table.insert(
			self._connections,
			self._dataController.ProfileLoaded:Connect(function()
				self._clientSessionStart = os.clock()
				self:_updateUI()
				self:_updateStarterPackButton()
			end)
		)
		table.insert(
			self._connections,
			self._dataController.DataChanged:Connect(function()
				self._clientSessionStart = os.clock()
				self:_updateUI()
				self:_updateStarterPackButton()
			end)
		)
	end
end

function ShopViewBinder:Start(): ()
	self:_enforceNoResetOnSpawn()
	self:_attemptBind()
	self:_updateUI()
	self:_updateStarterPackButton()

	-- Live 1.0s playtime ticker to manage StarterPackButton visibility and synchronized wiggle state
	task.spawn(function()
		while true do
			task.wait(1.0)
			self:_updateStarterPackButton()
		end
	end)
end

function ShopViewBinder:_enforceNoResetOnSpawn(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end
	for _, child in ipairs(playerGui:GetChildren()) do
		if child:IsA("ScreenGui") and (child.Name == "RobuxShop" or string.find(string.lower(child.Name), "shop") or string.find(string.lower(child.Name), "store")) then
			child.ResetOnSpawn = false
		end
	end
end

--[[
    Helper to extract a clickable button from a section/card (whether it is a button itself or contains one).
]]
local function findClickableButton(instance: Instance): GuiButton?
	if instance:IsA("GuiButton") then
		return instance
	end
	local buyBtn = instance:FindFirstChild("BuyButton", true)
	if buyBtn and buyBtn:IsA("GuiButton") then
		return buyBtn
	end
	local childBtn = instance:FindFirstChildWhichIsA("GuiButton", true)
	if childBtn then
		return childBtn
	end
	return nil
end

--[[
    Attempts to discover and bind all UI elements of the Robux Shop.
]]
function ShopViewBinder:_attemptBind(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end
	self._playerGui = playerGui
	self:_enforceNoResetOnSpawn()

	-- 1. Find and bind HUD RobuxStoreButton in LeftPanel / LeftBar / anywhere
	if not self._hudButton or not self._hudButton:IsDescendantOf(playerGui) then
		local btnCandidates = {
			"RobuxStoreButton",
			"RobuxShopButton",
			"StoreButton",
			"ShopButton",
			"RobuxButton",
			"Store",
			"Robux",
		}

		local foundBtn: GuiButton? = nil
		-- Priority search in LeftPanel / LeftBar
		local leftPanel = playerGui:FindFirstChild("LeftPanel", true) or playerGui:FindFirstChild("LeftBar", true)
		if leftPanel then
			for _, name in ipairs(btnCandidates) do
				local target = leftPanel:FindFirstChild(name, true)
				if target then
					foundBtn = findClickableButton(target)
					if foundBtn then
						break
					end
				end
			end
		end

		-- Global search fallback
		if not foundBtn then
			for _, name in ipairs(btnCandidates) do
				local target = playerGui:FindFirstChild(name, true)
				if target then
					foundBtn = findClickableButton(target)
					if foundBtn then
						break
					end
				end
			end
		end

		if foundBtn then
			self._hudButton = foundBtn
			if self._hudButtonConn then
				self._hudButtonConn:Disconnect()
			end
			self._hudButtonConn = foundBtn.Activated:Connect(function()
				if self._modalFrame then
					local willOpen = not self._modalFrame.Visible
					ModalUtil.toggle(self._modalFrame)
					if willOpen then
						-- Reset to default Passes tab on open
						self:_switchTab("Passes")
						self:_updateUI()
					end
				end
			end)
		end
	end

	-- 2. Find and bind RobuxShop ScreenGui and modal Frame
	local shopGui = playerGui:FindFirstChild("RobuxShop") :: ScreenGui?
	if not shopGui then
		for _, child in ipairs(playerGui:GetChildren()) do
			if child:IsA("ScreenGui") and string.find(string.lower(child.Name), "robux") then
				shopGui = child
				break
			end
		end
	end

	if shopGui then
		shopGui.ResetOnSpawn = false
		self._screenGui = shopGui

		local modalFrame = shopGui:FindFirstChild("Frame") :: GuiObject?
			or shopGui:FindFirstChildWhichIsA("Frame") :: GuiObject?

		if modalFrame then
			self._modalFrame = modalFrame

			-- Bind Exit button
			local exitBtn = modalFrame:FindFirstChild("Exit", true) or modalFrame:FindFirstChild("Close", true)
			if exitBtn and exitBtn:IsA("GuiButton") then
				self._exitButton = exitBtn
				if self._exitConn then
					self._exitConn:Disconnect()
				end
				self._exitConn = exitBtn.Activated:Connect(function()
					ModalUtil.close(self._modalFrame)
				end)
			end

			-- 3. Discover Tab Section Buttons
			local tabSectionNames: { [TabType]: { string } } = {
				Passes = { "PassesSection", "Passes", "GamepassesSection", "PassSection" },
				Gems = { "GemsSection", "Gems", "DiamondsSection", "GemSection" },
				Boosts = { "BoostsSection", "Boosts", "PotionsSection", "BoostSection" },
				Packs = { "PacksSection", "Packs", "BundlesSection", "PackSection" },
			}

			for tabType, candidates in pairs(tabSectionNames) do
				local sectionObj: GuiObject? = nil
				for _, name in ipairs(candidates) do
					local found = modalFrame:FindFirstChild(name, true)
					if found and found:IsA("GuiObject") then
						sectionObj = found
						break
					end
				end

				if sectionObj then
					self._tabButtons[tabType] = sectionObj
					local clickBtn = findClickableButton(sectionObj) or (sectionObj:IsA("GuiButton") and sectionObj or nil)
					if clickBtn then
						if self._tabConns[tabType] then
							self._tabConns[tabType]:Disconnect()
						end
						self._tabConns[tabType] = clickBtn.Activated:Connect(function()
							SoundUtil.playSound("ClickOnUi")
							self:_switchTab(tabType)
						end)
					end
				end
			end

			-- 4. Discover Content Holders inside MainStoreBox (or Frame)
			local holderNames: { [TabType]: { string } } = {
				Passes = { "PassesHolder", "PassHolder", "GamepassesHolder" },
				Gems = { "GemsHolder", "GemHolder", "DiamondsHolder" },
				Boosts = { "BoostsHolder", "BoostHolder", "PotionsHolder" },
				Packs = { "PacksHolder", "PackHolder", "BundlesHolder" },
			}

			for tabType, candidates in pairs(holderNames) do
				for _, name in ipairs(candidates) do
					local found = modalFrame:FindFirstChild(name, true)
					if found and found:IsA("GuiObject") then
						self._holders[tabType] = found
						break
					end
				end
			end

			-- 5. Bind Item Cards in all holders
			self:_bindAllCards()
		end
	end

	-- 6A. Discover and bind PacksPanelOpenButton in RightPanel -> RightBar -> PacksPanelOpenButton
	if not self._packsPanelOpenButton or not self._packsPanelOpenButton:IsDescendantOf(playerGui) then
		local foundPacksBtn: GuiObject? = nil

		local rightPanel = playerGui:FindFirstChild("RightPanel")
		if rightPanel then
			local rightBar = rightPanel:FindFirstChild("RightBar", true) or rightPanel
			local btn = rightBar:FindFirstChild("PacksPanelOpenButton", true)
			if btn and btn:IsA("GuiObject") then
				foundPacksBtn = btn
			end
		end

		if not foundPacksBtn then
			local btn = playerGui:FindFirstChild("PacksPanelOpenButton", true)
			if btn and btn:IsA("GuiObject") then
				foundPacksBtn = btn
			end
		end

		if foundPacksBtn then
			local clickTarget = findClickableButton(foundPacksBtn) or foundPacksBtn
			self._packsPanelOpenButton = (clickTarget:IsA("GuiButton") and clickTarget or nil)
			if self._packsPanelOpenConn then
				self._packsPanelOpenConn:Disconnect()
			end

			local function onPacksOpenClicked()
				SoundUtil.playSound("ClickOnUi")
				if not self._modalFrame or not self._modalFrame.Parent then
					self:_attemptBind()
				end
				if self._modalFrame then
					ModalUtil.open(self._modalFrame)
					self:_switchTab("Packs")
					self:_updateUI()
				end
			end

			if clickTarget:IsA("GuiButton") then
				self._packsPanelOpenConn = clickTarget.Activated:Connect(onPacksOpenClicked)
			else
				self._packsPanelOpenConn = clickTarget.InputBegan:Connect(function(input)
					if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
						onPacksOpenClicked()
					end
				end)
			end
		end
	end

	-- 6B. Discover and bind StarterPackButton in RightPanel -> RightBar -> StarterPackButton
	if not self._starterPackButton or not self._starterPackButton:IsDescendantOf(playerGui) then
		local foundStarterObj: GuiObject? = nil

		local rightPanel = playerGui:FindFirstChild("RightPanel")
		if rightPanel then
			local rightBar = rightPanel:FindFirstChild("RightBar", true) or rightPanel
			local btn = rightBar:FindFirstChild("StarterPackButton", true)
				or rightBar:FindFirstChild("StarterPack", true)
			if btn and btn:IsA("GuiObject") then
				foundStarterObj = btn
			end
		end

		if not foundStarterObj then
			local btn = playerGui:FindFirstChild("StarterPackButton", true)
				or playerGui:FindFirstChild("StarterPack", true)
			if btn and btn:IsA("GuiObject") then
				foundStarterObj = btn
			end
		end

		if foundStarterObj then
			self._starterPackButton = foundStarterObj
			self._starterPackBadge = NotificationBadgeUtil.findBadge(foundStarterObj, "StarterPack")

			for _, conn in ipairs(self._starterPackConns) do
				conn:Disconnect()
			end
			table.clear(self._starterPackConns)

			local function onStarterPackClicked()
				SoundUtil.playSound("ClickOnUi")

				-- 1. Direct prompt for StarterPack GamePass (ID 1968013303)
				if self._monetizationController then
					self._monetizationController:PromptStarterPack("StarterPack")
				else
					local MarketplaceService = game:GetService("MarketplaceService")
					MarketplaceService:PromptGamePassPurchase(localPlayer, 1968013303)
				end

				-- 2. Also open RobuxShop modal on Packs tab if available
				if not self._modalFrame or not self._modalFrame.Parent then
					self:_attemptBind()
				end
				if self._modalFrame then
					ModalUtil.open(self._modalFrame)
					self:_switchTab("Packs")
					self:_updateUI()
				end
			end

			if foundStarterObj:IsA("GuiButton") then
				table.insert(self._starterPackConns, foundStarterObj.Activated:Connect(onStarterPackClicked))
			else
				table.insert(
					self._starterPackConns,
					foundStarterObj.InputBegan:Connect(function(input)
						if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
							onStarterPackClicked()
						end
					end)
				)
			end

			for _, desc in ipairs(foundStarterObj:GetDescendants()) do
				if desc:IsA("GuiButton") then
					table.insert(self._starterPackConns, desc.Activated:Connect(onStarterPackClicked))
				end
			end
		end
	end

	-- 7. Discover and bind ExtraInventory in BottomPanel -> Bottom -> ExtraInventory -> ImageButton
	if not self._extraInventoryButton or not self._extraInventoryButton:IsDescendantOf(playerGui) then
		local foundExtraObj: GuiObject? = nil

		-- Priority 1: Exact path BottomPanel -> Bottom -> ExtraInventory -> ImageButton
		local bottomPanel = playerGui:FindFirstChild("BottomPanel", true)
		if bottomPanel then
			local bottom = bottomPanel:FindFirstChild("Bottom", true)
			if bottom then
				local extraInv = bottom:FindFirstChild("ExtraInventory", true)
				if extraInv and extraInv:IsA("GuiObject") then
					foundExtraObj = extraInv
				end
			end
			if not foundExtraObj then
				local extraInv = bottomPanel:FindFirstChild("ExtraInventory", true)
				if extraInv and extraInv:IsA("GuiObject") then
					foundExtraObj = extraInv
				end
			end
		end

		-- Priority 2: Direct search for ExtraInventory anywhere in PlayerGui
		if not foundExtraObj then
			local extraInv = playerGui:FindFirstChild("ExtraInventory", true)
			if extraInv and extraInv:IsA("GuiObject") then
				foundExtraObj = extraInv
			end
		end

		if foundExtraObj then
			local clickTarget: GuiObject = findClickableButton(foundExtraObj) or foundExtraObj
			self._extraInventoryButton = (clickTarget:IsA("GuiButton") and clickTarget or nil)
			if self._extraInventoryConn then
				self._extraInventoryConn:Disconnect()
			end

			local function onExtraInventoryClicked()
				SoundUtil.playSound("ClickOnUi")
				if not self._modalFrame or not self._modalFrame.Parent then
					self:_attemptBind()
				end
				if self._modalFrame then
					local willOpen = not self._modalFrame.Visible
					ModalUtil.toggle(self._modalFrame)
					if willOpen then
						self:_switchTab("Passes")
						self:_updateUI()
					end
				end
			end

			if clickTarget:IsA("GuiButton") then
				self._extraInventoryConn = clickTarget.Activated:Connect(onExtraInventoryClicked)
			else
				self._extraInventoryConn = clickTarget.InputBegan:Connect(function(input)
					if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
						onExtraInventoryClicked()
					end
				end)
			end
		end
	end
end

--[[
    Helper to reset all ScrollingFrames in the shop to the top (CanvasPosition = (0, 0)).
    Applies immediately, on task.defer, and across staggered frame delays to ensure
    Roblox's UILayout engine does not preserve previous scroll offsets.
]]
local function resetAllShopScrolls(root: Instance?): ()
	if not root then
		return
	end

	local function executeReset()
		if not root or not root.Parent then
			return
		end

		if root:IsA("ScrollingFrame") then
			root.CanvasPosition = Vector2.new(0, 0)
		end

		for _, desc in ipairs(root:GetDescendants()) do
			if desc:IsA("ScrollingFrame") then
				desc.CanvasPosition = Vector2.new(0, 0)
			end
		end
	end

	-- 1. Immediate reset
	executeReset()

	-- 2. Defer reset (next script step)
	task.defer(executeReset)

	-- 3. Staggered frame delays (after Roblox calculates UI layout & canvas bounds)
	task.delay(0.02, executeReset)
	task.delay(0.06, executeReset)
	task.delay(0.12, executeReset)
end

--[[
    Switches active tab, toggles holder visibilities, and resets scroll to top.
]]
function ShopViewBinder:_switchTab(targetTab: TabType): ()
	self._activeTab = targetTab

	-- Toggle visibility of holders
	for tabType, holder in pairs(self._holders) do
		if holder and holder.Parent then
			holder.Visible = (tabType == targetTab)
		end
	end

	-- Reset all ScrollingFrames in modalFrame and screenGui to the top
	resetAllShopScrolls(self._modalFrame or self._screenGui)

	-- Visual highlight on active tab button
	for tabType, tabObj in pairs(self._tabButtons) do
		if tabObj and tabObj.Parent then
			local isActive = (tabType == targetTab)
			local stroke = tabObj:FindFirstChildWhichIsA("UIStroke")
			if stroke then
				stroke.Transparency = isActive and 0.0 or 0.5
			end
		end
	end
end

--[[
    Binds BuyButton clicks and setup interactions for cards inside all holders.
]]
function ShopViewBinder:_bindAllCards(): ()
	-- Clear old card connections
	for _, conn in ipairs(self._cardConns) do
		conn:Disconnect()
	end
	table.clear(self._cardConns)

	-- A. Bind PassesHolder Cards
	local passesHolder = self._holders["Passes"]
	if passesHolder then
		for _, card in ipairs(passesHolder:GetChildren()) do
			if card:IsA("GuiObject") and card.Name ~= "UIAspectRatioConstraint" and card.Name ~= "UICorner" and card.Name ~= "UIGridLayout" and card.Name ~= "UIListLayout" then
				local buyBtn = findClickableButton(card)
				if buyBtn then
					local passKey = card.Name
					table.insert(
						self._cardConns,
						buyBtn.Activated:Connect(function()
							self:_onPassCardClicked(passKey)
						end)
					)
				end
			end
		end
	end

	-- B. Bind GemsHolder Cards
	local gemsHolder = self._holders["Gems"]
	if gemsHolder then
		for _, card in ipairs(gemsHolder:GetChildren()) do
			if card:IsA("GuiObject") and card.Name ~= "UIAspectRatioConstraint" and card.Name ~= "UICorner" and card.Name ~= "UIGridLayout" and card.Name ~= "UIListLayout" then
				local buyBtn = findClickableButton(card)
				if buyBtn then
					local gemKey = card.Name
					table.insert(
						self._cardConns,
						buyBtn.Activated:Connect(function()
							SoundUtil.playSound("ClickOnUi")
							if self._monetizationController then
								self._monetizationController:PromptGemPack(gemKey)
							end
						end)
					)
				end
			end
		end
	end

	-- C. Bind BoostsHolder Cards
	local boostsHolder = self._holders["Boosts"]
	if boostsHolder then
		for _, card in ipairs(boostsHolder:GetChildren()) do
			if card:IsA("GuiObject") and card.Name ~= "UIAspectRatioConstraint" and card.Name ~= "UICorner" and card.Name ~= "UIGridLayout" and card.Name ~= "UIListLayout" then
				local buyBtn = findClickableButton(card)
				if buyBtn then
					local boostKey = card.Name
					table.insert(
						self._cardConns,
						buyBtn.Activated:Connect(function()
							SoundUtil.playSound("ClickOnUi")
							if self._monetizationController then
								self._monetizationController:PromptBoostPack(boostKey)
							end
						end)
					)
				end
			end
		end
	end

	-- D. Bind PacksHolder Cards
	local packsHolder = self._holders["Packs"]
	if packsHolder then
		for _, card in ipairs(packsHolder:GetChildren()) do
			if card:IsA("GuiObject") and card.Name ~= "UIAspectRatioConstraint" and card.Name ~= "UICorner" and card.Name ~= "UIGridLayout" and card.Name ~= "UIListLayout" then
				local buyBtn = findClickableButton(card)
				if buyBtn then
					local packKey = card.Name
					table.insert(
						self._cardConns,
						buyBtn.Activated:Connect(function()
							SoundUtil.playSound("ClickOnUi")
							if self._monetizationController then
								self._monetizationController:PromptStarterPack(packKey)
							end
						end)
					)
				end
			end
		end
	end
end

--[[
    Handles click on a GamePass card.
]]
function ShopViewBinder:_onPassCardClicked(passKeyOrCardName: string): ()
	SoundUtil.playSound("ClickOnUi")

	local owns = false
	if self._monetizationController then
		owns = self._monetizationController:UserOwnsGamepass(passKeyOrCardName)
	end

	if owns then
		print(`[ShopViewBinder] Player already owns gamepass '{passKeyOrCardName}'.`)
		return
	end

	if self._monetizationController then
		self._monetizationController:PromptGamepass(passKeyOrCardName)
	end
end

--[[
    Updates dynamic UI states (e.g. "OWNED" text on GamePass and StarterPack buttons).
]]
function ShopViewBinder:_updateUI(): ()
	local passesHolder = self._holders["Passes"]
	if passesHolder and passesHolder.Parent then
		for _, card in ipairs(passesHolder:GetChildren()) do
			if card:IsA("GuiObject") and card.Name ~= "UIAspectRatioConstraint" and card.Name ~= "UICorner" and card.Name ~= "UIGridLayout" and card.Name ~= "UIListLayout" then
				local owns = false
				if self._monetizationController then
					owns = self._monetizationController:UserOwnsGamepass(card.Name)
				end

				local buyBtn = findClickableButton(card)
				if buyBtn then
					local textLabel = buyBtn:FindFirstChildWhichIsA("TextLabel", true) or (buyBtn:IsA("TextButton") and buyBtn or nil)
					if textLabel then
						if owns then
							textLabel.Text = "OWNED"
						end
					end
				end
			end
		end
	end

	local packsHolder = self._holders["Packs"]
	if packsHolder and packsHolder.Parent then
		for _, card in ipairs(packsHolder:GetChildren()) do
			if card:IsA("GuiObject") and card.Name ~= "UIAspectRatioConstraint" and card.Name ~= "UICorner" and card.Name ~= "UIGridLayout" and card.Name ~= "UIListLayout" then
				local owns = false
				if self._monetizationController then
					owns = self._monetizationController:UserOwnsGamepass(card.Name)
				end

				local buyBtn = findClickableButton(card)
				if buyBtn then
					local textLabel = buyBtn:FindFirstChildWhichIsA("TextLabel", true) or (buyBtn:IsA("TextButton") and buyBtn or nil)
					if textLabel then
						if owns then
							textLabel.Text = "OWNED"
						end
					end
				end
			end
		end
	end
end

--[[
    Updates the visibility and synchronized wiggle shake animation of the StarterPackButton in RightBar.
    Visible only during the first 15 minutes (900 seconds) of career playtime and if not already owned.
    Shakes in lockstep unison with all '!' notification badges across the UI.
]]
function ShopViewBinder:_updateStarterPackButton(): ()
	local ownsStarterPack = false
	if self._monetizationController then
		ownsStarterPack = self._monetizationController:UserOwnsGamepass("StarterPack")
			or self._monetizationController:UserOwnsGamepass("1968013303")
	end

	local profile = self._dataController and self._dataController:GetProfile()
	local basePlaytime = profile and profile.TotalPlaytime or 0
	local sessionElapsed = math.max(0, math.floor(os.clock() - self._clientSessionStart))
	local totalPlaytime = basePlaytime + sessionElapsed

	local isEligible = (not ownsStarterPack) and (totalPlaytime < STARTER_PACK_MAX_PLAYTIME_SECONDS)

	-- 1. Synchronized wiggle on StarterPackButton (wiggles in lockstep with '!' badges)
	if self._starterPackButton and self._starterPackButton.Parent then
		NotificationBadgeUtil.update(self._starterPackButton, isEligible)
	end

	-- 2. Update separate '!' badge if one exists on or next to StarterPackButton
	if self._starterPackBadge and self._starterPackBadge.Parent and self._starterPackBadge ~= self._starterPackButton then
		NotificationBadgeUtil.update(self._starterPackBadge, isEligible)
	end
end

--[[
    Plays purchase celebration popup banner feedback.
]]
function ShopViewBinder:_celebratePurchase(titleText: string, subText: string): ()
	SoundUtil.playSound("ClaimingHoop", 1.0)

	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	local feedbackGui = playerGui:FindFirstChild("SpeedMonsterFeedbackGui") :: ScreenGui?
	if not feedbackGui then
		local newGui = Instance.new("ScreenGui")
		newGui.Name = "SpeedMonsterFeedbackGui"
		newGui.ResetOnSpawn = false
		newGui.DisplayOrder = 999
		newGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		newGui.IgnoreGuiInset = true
		newGui.Enabled = true
		newGui.Parent = playerGui
		feedbackGui = newGui
	end

	feedbackGui.Enabled = true

	local container = feedbackGui:FindFirstChild("StepFeedbackContainer") :: Frame?
	if not container then
		local newContainer = Instance.new("Frame")
		newContainer.Name = "StepFeedbackContainer"
		newContainer.Size = UDim2.new(1, 0, 1, 0)
		newContainer.BackgroundTransparency = 1
		newContainer.ZIndex = 250
		newContainer.Parent = feedbackGui
		container = newContainer
	end

	local banner = Instance.new("Frame")
	banner.Name = "PurchaseWinBanner"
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

function ShopViewBinder:Destroy(): ()
	for _, conn in ipairs(self._connections) do
		conn:Disconnect()
	end
	table.clear(self._connections)

	for _, conn in ipairs(self._cardConns) do
		conn:Disconnect()
	end
	table.clear(self._cardConns)

	for _, conn in pairs(self._tabConns) do
		conn:Disconnect()
	end
	table.clear(self._tabConns)

	if self._packsPanelOpenConn then
		self._packsPanelOpenConn:Disconnect()
		self._packsPanelOpenConn = nil
	end

	for _, conn in ipairs(self._starterPackConns) do
		conn:Disconnect()
	end
	table.clear(self._starterPackConns)

	if self._starterPackButton then
		NotificationBadgeUtil.update(self._starterPackButton, false)
	end

	if self._hudButtonConn then
		self._hudButtonConn:Disconnect()
		self._hudButtonConn = nil
	end
	if self._exitConn then
		self._exitConn:Disconnect()
		self._exitConn = nil
	end
	if self._extraInventoryConn then
		self._extraInventoryConn:Disconnect()
		self._extraInventoryConn = nil
	end
	if self._starterPackBadge then
		NotificationBadgeUtil.update(self._starterPackBadge, false)
	end
end

return ShopViewBinder
