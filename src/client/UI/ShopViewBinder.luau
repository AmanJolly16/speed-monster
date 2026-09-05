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
	self._hudButtonConn = nil :: RBXScriptConnection?

	-- Starter Pack HUD Button (in RightPanel -> RightBar)
	self._starterPackButton = nil :: GuiButton?
	self._starterPackBadge = nil :: GuiObject?
	self._starterPackConn = nil :: RBXScriptConnection?
	self._clientSessionStart = os.clock()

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
				if string.find(dName, "robux") or string.find(dName, "shop") or string.find(dName, "store") or string.find(dName, "pass") or string.find(dName, "gem") or string.find(dName, "boost") or string.find(dName, "starter") then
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
			self._monetizationController.GamePassPurchased:Connect(function()
				self:_updateUI()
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

	-- 6. Discover and bind StarterPackButton in RightPanel -> RightBar (or anywhere in PlayerGui)
	if not self._starterPackButton or not self._starterPackButton:IsDescendantOf(playerGui) then
		local starterCandidates = {
			"StarterPackButton",
			"StarterPack",
			"StarterPackBtn",
			"StarterPacksButton",
			"StarterButton",
			"StarterPacks",
		}

		local foundStarterBtn: GuiButton? = nil
		local rightPanel = playerGui:FindFirstChild("RightPanel", true)
			or playerGui:FindFirstChild("RightBar", true)

		if rightPanel then
			for _, name in ipairs(starterCandidates) do
				local target = rightPanel:FindFirstChild(name, true)
				if target then
					foundStarterBtn = findClickableButton(target)
					if foundStarterBtn then
						break
					end
				end
			end
		end

		if not foundStarterBtn then
			for _, name in ipairs(starterCandidates) do
				local target = playerGui:FindFirstChild(name, true)
				if target then
					foundStarterBtn = findClickableButton(target)
					if foundStarterBtn then
						break
					end
				end
			end
		end

		if foundStarterBtn then
			self._starterPackButton = foundStarterBtn
			self._starterPackBadge = NotificationBadgeUtil.findBadge(foundStarterBtn, "StarterPack")
			if self._starterPackConn then
				self._starterPackConn:Disconnect()
			end
			self._starterPackConn = foundStarterBtn.Activated:Connect(function()
				SoundUtil.playSound("ClickOnUi")
				if self._modalFrame then
					ModalUtil.open(self._modalFrame)
					self:_switchTab("Packs")
					self:_updateUI()
				end
			end)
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
								self._monetizationController:PromptDevProduct(gemKey)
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
								self._monetizationController:PromptDevProduct(boostKey)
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
								self._monetizationController:PromptDevProduct(packKey)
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
    Updates dynamic UI states (e.g. "OWNED" text on GamePass buttons).
]]
function ShopViewBinder:_updateUI(): ()
	local passesHolder = self._holders["Passes"]
	if not passesHolder or not passesHolder.Parent then
		return
	end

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

--[[
    Updates the visibility and synchronized wiggle shake animation of the StarterPackButton in RightBar.
    Visible only during the first 10-15 minutes (900 seconds) of all-time career playtime ever.
]]
function ShopViewBinder:_updateStarterPackButton(): ()
	local btn = self._starterPackButton
	if not btn or not btn.Parent then
		self:_attemptBind()
		btn = self._starterPackButton
		if not btn or not btn.Parent then
			return
		end
	end

	local profile = self._dataController and self._dataController:GetProfile()
	local basePlaytime = profile and profile.TotalPlaytime or 0
	local sessionElapsed = math.max(0, math.floor(os.clock() - self._clientSessionStart))
	local totalPlaytime = basePlaytime + sessionElapsed

	local isVisible = (totalPlaytime < STARTER_PACK_MAX_PLAYTIME_SECONDS)

	-- Update visibility and synchronized wiggle shake animation on the button itself
	NotificationBadgeUtil.update(btn, isVisible)

	-- If there is a distinct notification badge on or next to the button, update it as well
	if self._starterPackBadge and self._starterPackBadge.Parent then
		NotificationBadgeUtil.update(self._starterPackBadge, isVisible)
	end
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

	if self._hudButtonConn then
		self._hudButtonConn:Disconnect()
		self._hudButtonConn = nil
	end
	if self._exitConn then
		self._exitConn:Disconnect()
		self._exitConn = nil
	end
	if self._starterPackConn then
		self._starterPackConn:Disconnect()
		self._starterPackConn = nil
	end
	if self._starterPackButton then
		NotificationBadgeUtil.update(self._starterPackButton, false)
	end
	if self._starterPackBadge then
		NotificationBadgeUtil.update(self._starterPackBadge, false)
	end
end

return ShopViewBinder
