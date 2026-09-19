--!strict
--[[
    AurasViewBinder.luau
    Binds the AuraPanel modal and LeftBar.AuraPanelOpenButton.
    Dynamically renders aura cards, handles Gem and Robux purchases,
    and switches Equip (Green) / Unequip (Red) button states.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local AuraData = require(ReplicatedStorage.Shared.Config.AuraData)
local ModalUtil = require(script.Parent.ModalUtil)

local localPlayer = Players.LocalPlayer

local COLOR_EQUIP_BG = Color3.fromRGB(46, 204, 113) -- Green
local COLOR_EQUIP_STROKE = Color3.fromRGB(39, 174, 96)
local COLOR_UNEQUIP_BG = Color3.fromRGB(231, 76, 60) -- Red
local COLOR_UNEQUIP_STROKE = Color3.fromRGB(192, 57, 43)

type CardElements = {
	Container: GuiObject,
	AuraId: string,
	AuraDef: AuraData.AuraDefinition,
	AuraNameLabel: TextLabel?,
	BoostLabel: TextLabel?,
	EquipBtn: GuiButton?,
	EquipText: TextLabel?,
	EquipStroke: UIStroke?,
	GemBuyBtn: GuiButton?,
	GemPriceLabel: TextLabel?,
	RobuxBuyBtn: GuiButton?,
	RobuxPriceLabel: TextLabel?,
}

local AurasViewBinder = {}
AurasViewBinder.__index = AurasViewBinder

function AurasViewBinder.new(dataController: any, equipmentController: any, monetizationController: any?)
	local self = setmetatable({}, AurasViewBinder)
	self._dataController = dataController
	self._equipmentController = equipmentController
	self._monetizationController = monetizationController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- Cached UI references
	self._openButton = nil :: GuiButton?
	self._modalFrame = nil :: GuiObject?
	self._exitButton = nil :: GuiButton?
	self._cards = {} :: { CardElements }

	-- Injected navigation binders
	self._wheelBinder = nil :: any
	self._rewardsBinder = nil :: any

	-- Event connections
	self._openConn = nil :: RBXScriptConnection?
	self._exitConn = nil :: RBXScriptConnection?
	self._cardConns = {} :: { RBXScriptConnection }

	return self
end

function AurasViewBinder:SetNavigationBinders(wheelBinder: any?, rewardsBinder: any?): ()
	self._wheelBinder = wheelBinder
	self._rewardsBinder = rewardsBinder
end

function AurasViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- Descendant added hook for dynamic rebinding
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			if descendant.Name == "AuraPanel" or descendant.Name == "AuraPanelOpenButton" or descendant.Name == "AurasButton" then
				task.defer(function()
					self:_attemptBind()
					self:_updateAllCards()
				end)
			end
		end)
	)

	-- Data change listeners
	self._dataController.GemsChanged:Connect(function()
		self:_updateAllCards()
	end)

	self._dataController.ProfileLoaded:Connect(function()
		self:_updateAllCards()
	end)

	self._dataController.DataChanged:Connect(function()
		self:_updateAllCards()
	end)

	self._equipmentController.EquipmentChanged:Connect(function(equipType, _id)
		if equipType == "Aura" then
			self:_updateAllCards()
		end
	end)
end

function AurasViewBinder:Start(): ()
	self:_attemptBind()
	self:_updateAllCards()

	-- Ensure starts closed
	if self._modalFrame then
		self._modalFrame.Visible = false
	end
end

--[[
    Resolves which AuraDefinition belongs to a given container card.
]]
function AurasViewBinder:_findAuraForContainer(container: Instance, fallbackIndex: number): AuraData.AuraDefinition?
	-- 1. Check attribute "AuraId"
	local attrId = container:GetAttribute("AuraId")
	if typeof(attrId) == "string" and attrId ~= "None" then
		local def = AuraData.getAura(attrId)
		if def and def.Id ~= "None" then
			return def
		end
	end

	-- 2. Check container Name exact match or alias lookup (e.g. GreenA, BlueA, RedA, BlackA, PurpleA, YellowA, PinkA, RainbowA)
	local byName = AuraData.getAura(container.Name)
	if byName and byName.Id ~= "None" then
		return byName
	end

	local containerNameLower = string.lower(container.Name)
	for id, def in pairs(AuraData.Catalog) do
		if id ~= "None" then
			local cleanId = string.lower(id)
			local cleanAlias = def.Alias and string.lower(def.Alias) or ""
			if containerNameLower == cleanId or containerNameLower == cleanAlias or string.find(containerNameLower, cleanId) or (cleanAlias ~= "" and string.find(containerNameLower, cleanAlias)) then
				return def
			end
		end
	end

	-- 3. Check AuraName label inside for keywords (green, blue, red, black, purple, yellow, pink, rainbow)
	local auraNameLabel = container:FindFirstChild("AuraName", true)
		or container:FindFirstChild("TrailName", true)
		or container:FindFirstChild("NameLabel", true)
	if auraNameLabel and auraNameLabel:IsA("TextLabel") and auraNameLabel.Text ~= "" and auraNameLabel.Text ~= "None" then
		local text = string.lower(string.gsub(auraNameLabel.Text, "%s+", ""))
		if string.find(text, "yellow") or string.find(text, "weekly") then
			local yellowDef = AuraData.getAura("YellowAura")
			if yellowDef then
				return yellowDef
			end
		end
		if string.find(text, "rainbow") or string.find(text, "opaura") or string.find(text, "godly") then
			local rainbowDef = AuraData.getAura("RainbowAura")
			if rainbowDef then
				return rainbowDef
			end
		end
		if string.find(text, "pink") then
			local pinkDef = AuraData.getAura("PinkAura")
			if pinkDef then
				return pinkDef
			end
		end

		for id, def in pairs(AuraData.Catalog) do
			if id ~= "None" then
				local cleanId = string.lower(string.gsub(id, "%s+", ""))
				local cleanDisplay = string.lower(string.gsub(def.DisplayName, "%s+", ""))
				local cleanAlias = def.Alias and string.lower(def.Alias) or ""
				if string.find(text, cleanId) or string.find(text, cleanDisplay) or string.find(cleanDisplay, text) or (cleanAlias ~= "" and string.find(text, cleanAlias)) then
					return def
				end
			end
		end
	end

	-- 4. Fallback by ordered list
	local nonDefaultList = {}
	for _, def in ipairs(AuraData.OrderedList) do
		if def.Id ~= "None" then
			table.insert(nonDefaultList, def)
		end
	end

	return nonDefaultList[fallbackIndex] or nonDefaultList[1]
end

function AurasViewBinder:_attemptBind(): ()
	if not self._playerGui then
		return
	end

	-- 1. Find Open Button in LeftPanel -> LeftBar
	local openBtn = self._playerGui:FindFirstChild("AuraPanelOpenButton", true)
		or self._playerGui:FindFirstChild("AurasButton", true)
		or self._playerGui:FindFirstChild("AuraButton", true) :: GuiButton?

	if openBtn and openBtn:IsA("GuiButton") and openBtn ~= self._openButton then
		self._openButton = openBtn
		if self._openConn then
			self._openConn:Disconnect()
			self._openConn = nil
		end
	end

	-- 2. Find AuraPanel & inner Frame
	local panel = self._playerGui:FindFirstChild("AuraPanel", true)
	if panel then
		local frame = panel:FindFirstChild("Frame") or (panel:IsA("GuiObject") and panel or nil)
		if frame and frame:IsA("GuiObject") then
			self._modalFrame = frame :: GuiObject

			-- Connect Open button
			if self._openButton and not self._openConn then
				self._openConn = self._openButton.Activated:Connect(function()
					if self._modalFrame then
						ModalUtil.toggle(self._modalFrame)
					end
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

			-- Clear old card connections
			for _, conn in self._cardConns do
				conn:Disconnect()
			end
			table.clear(self._cardConns)
			table.clear(self._cards)

			-- 3. Discover and bind all AuraContainers
			local scrollingFrame = frame:FindFirstChild("ScrollingFrame", true)
			if scrollingFrame then
				local containerList: { GuiObject } = {}
				for _, child in scrollingFrame:GetChildren() do
					if child:IsA("GuiObject")
						and not child:IsA("UIListLayout")
						and not child:IsA("UIPadding")
						and not child:IsA("UIGridLayout")
						and not child:IsA("UIAspectRatioConstraint")
					then
						table.insert(containerList, child)
					end
				end

				-- Sort by LayoutOrder first, then Position.Y, then AbsolutePosition.Y
				table.sort(containerList, function(a, b)
					if a.LayoutOrder ~= b.LayoutOrder then
						return a.LayoutOrder < b.LayoutOrder
					end
					if a.Position.Y.Scale ~= b.Position.Y.Scale then
						return a.Position.Y.Scale < b.Position.Y.Scale
					end
					if a.Position.Y.Offset ~= b.Position.Y.Offset then
						return a.Position.Y.Offset < b.Position.Y.Offset
					end
					return a.AbsolutePosition.Y < b.AbsolutePosition.Y
				end)

				for i, container in ipairs(containerList) do
					local auraDef = self:_findAuraForContainer(container, i)
					if auraDef then
						self:_bindCard(container, auraDef)
					end
				end
			end
		end
	end
end

function AurasViewBinder:_bindCard(container: GuiObject, auraDef: AuraData.AuraDefinition): ()
	local auraId = auraDef.Id

	-- Labels
	local auraNameLabel = container:FindFirstChild("AuraName", true)
		or container:FindFirstChild("TrailName", true)
		or container:FindFirstChild("NameLabel", true) :: TextLabel?

	local boostLabel = container:FindFirstChild("AmountOfBoostFromAura", true)
		or container:FindFirstChild("AmountOfBoostFromTrail", true)
		or container:FindFirstChild("BoostLabel", true)
		or container:FindFirstChild("Boost", true) :: TextLabel?

	-- Exhaustive Button Discovery
	local equipBtn: GuiButton? = nil
	local gemBuyBtn: GuiButton? = nil
	local robuxBuyBtn: GuiButton? = nil

	-- Pass 1: Match by name keywords
	for _, desc in container:GetDescendants() do
		if desc:IsA("GuiButton") then
			local nameLower = string.lower(desc.Name)
			if string.find(nameLower, "equip") then
				equipBtn = desc
			elseif string.find(nameLower, "robux") or string.find(nameLower, "rbx") then
				robuxBuyBtn = desc
			elseif string.find(nameLower, "gem") or string.find(nameLower, "diamond") then
				gemBuyBtn = desc
			end
		end
	end

	-- Pass 2: Match by internal contents or unassigned buttons
	for _, desc in container:GetDescendants() do
		if desc:IsA("GuiButton") then
			if desc ~= equipBtn and desc ~= gemBuyBtn and desc ~= robuxBuyBtn then
				if desc:FindFirstChild("Robux", true) or desc:FindFirstChild("Rbx", true) or desc:FindFirstChild("RobuxPrice", true) then
					robuxBuyBtn = desc
				elseif desc:FindFirstChild("Gem", true) or desc:FindFirstChild("Diamond", true) or desc:FindFirstChild("GemPrice", true) then
					gemBuyBtn = desc
				elseif not gemBuyBtn then
					gemBuyBtn = desc
				elseif not robuxBuyBtn then
					robuxBuyBtn = desc
				end
			end
		end
	end

	local equipText = equipBtn and (equipBtn:FindFirstChild("EquipTextForAura", true) or equipBtn:FindFirstChild("EquipTextForTrail", true) or equipBtn:FindFirstChildOfClass("TextLabel")) :: TextLabel?
	local equipStroke = equipBtn and equipBtn:FindFirstChildOfClass("UIStroke")

	local gemPriceLabel = gemBuyBtn and (gemBuyBtn:FindFirstChild("GemPriceForAuras", true) or gemBuyBtn:FindFirstChild("GemPriceForTrails", true) or gemBuyBtn:FindFirstChild("GemPrice", true) or gemBuyBtn:FindFirstChildOfClass("TextLabel")) :: TextLabel?

	-- Display Gems logic (keep catalog gem costs synced, leave name & boost display text untouched)
	if gemPriceLabel then
		if auraDef.Id ~= "YellowAura" and auraDef.GemCost > 0 then
			gemPriceLabel.Text = FormatUtil.formatNumber(auraDef.GemCost)
		end
	end

	-- Immediately enforce safe default button visibility on binding (hide Equip, show Buy)
	if equipBtn then
		equipBtn.Visible = false
	end
	if gemBuyBtn then
		gemBuyBtn.Visible = true
	end
	if robuxBuyBtn then
		robuxBuyBtn.Visible = true
	end

	-- Connect Equip / Unequip
	if equipBtn then
		local conn = equipBtn.Activated:Connect(function()
			local profile = self._dataController:GetProfile()
			if not profile then
				return
			end
			local isEquipped = profile.EquippedAura == auraId
			if isEquipped then
				self._equipmentController:EquipAura("None")
			else
				self._equipmentController:EquipAura(auraId)
			end
		end)
		table.insert(self._cardConns, conn)
	end

	-- Connect Gem Buy (Custom navigation for RainbowAura -> Wheel, YellowAura -> Daily Rewards)
	if gemBuyBtn then
		local conn = gemBuyBtn.Activated:Connect(function()
			local profile = self._dataController:GetProfile()
			if not profile then
				return
			end

			SoundUtil.playSound("ClickOnUi")

			-- 1. Rainbow Aura -> Open Fortune Wheel
			if auraDef.Id == "RainbowAura" then
				if self._modalFrame then
					ModalUtil.close(self._modalFrame)
				end
				if self._wheelBinder and typeof(self._wheelBinder.OpenModal) == "function" then
					self._wheelBinder:OpenModal()
				else
					local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
					local fortuneBtn = playerGui and (playerGui:FindFirstChild("FortuneButton", true) or playerGui:FindFirstChild("WheelButton", true)) :: GuiButton?
					if fortuneBtn then
						fortuneBtn.Activated:Fire()
					end
				end
				return
			end

			-- 2. Yellow Aura -> Open Daily Rewards
			if auraDef.Id == "YellowAura" then
				if self._modalFrame then
					ModalUtil.close(self._modalFrame)
				end
				if self._rewardsBinder and typeof(self._rewardsBinder.OpenDailyRewards) == "function" then
					self._rewardsBinder:OpenDailyRewards()
				else
					local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
					local dailyBtn = playerGui and (playerGui:FindFirstChild("DailyRewardsButton", true) or playerGui:FindFirstChild("DailyButton", true)) :: GuiButton?
					if dailyBtn then
						dailyBtn.Activated:Fire()
					end
				end
				return
			end

			if auraDef.GemCost <= 0 then
				return
			end

			if profile.Gems < auraDef.GemCost then
				-- Play wiggle animation on button
				local origPos = gemBuyBtn.Position
				local tween = TweenService:Create(gemBuyBtn, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut, 2, true), {
					Position = UDim2.new(origPos.X.Scale, origPos.X.Offset + 5, origPos.Y.Scale, origPos.Y.Offset),
				})
				tween:Play()
				return
			end

			self._equipmentController:BuyAura(auraId)
		end)
		table.insert(self._cardConns, conn)
	end

	-- Connect Robux Buy (Gamepass / Gifting)
	if robuxBuyBtn then
		local gamepassId = auraDef.GamepassId or auraDef.RobuxProductId
		local conn = robuxBuyBtn.Activated:Connect(function()
			SoundUtil.playSound("ClickOnUi")
			if self._monetizationController then
				self._monetizationController:OpenPurchaseConfirmation(auraDef.Id, "Aura")
			elseif gamepassId and gamepassId > 0 then
				pcall(function()
					MarketplaceService:PromptGamePassPurchase(localPlayer, gamepassId)
				end)
			end
		end)
		table.insert(self._cardConns, conn)
	end

	table.insert(self._cards, {
		Container = container,
		AuraId = auraId,
		AuraDef = auraDef,
		AuraNameLabel = auraNameLabel,
		BoostLabel = boostLabel,
		EquipBtn = equipBtn,
		EquipText = equipText,
		EquipStroke = equipStroke,
		GemBuyBtn = gemBuyBtn,
		GemPriceLabel = gemPriceLabel,
		RobuxBuyBtn = robuxBuyBtn,
		RobuxPriceLabel = robuxPriceLabel,
	})
end

local function setButtonColor(btn: GuiButton, color: Color3, stroke: UIStroke?, strokeColor: Color3)
	btn.BackgroundColor3 = color
	if btn:IsA("ImageButton") then
		btn.ImageColor3 = color
	end
	if stroke then
		stroke.Color = strokeColor
	end
end

function AurasViewBinder:_updateAllCards(): ()
	local profile = self._dataController:GetProfile()
	local ownedAuras = (profile and profile.OwnedAuras) or {}
	local equippedAura = (profile and profile.EquippedAura) or "None"

	for _, card in ipairs(self._cards) do
		local auraId = card.AuraId
		local isOwned = ownedAuras[auraId] == true
		local isEquipped = equippedAura == auraId

		if not isOwned then
			-- 1. Unowned: Keep both GemBuy button (preserving studio text) and Robux button visible, Hide Equip
			if card.GemBuyBtn then
				card.GemBuyBtn.Visible = true
			end
			if card.RobuxBuyBtn then
				card.RobuxBuyBtn.Visible = true
			end
			if card.EquipBtn then
				card.EquipBtn.Visible = false
			end
		else
			-- 2. Owned (via Weekly Rewards or Robux): Hide Gems button, Show Equip / Unequip, Show Robux button (for gifting)
			if card.GemBuyBtn then
				card.GemBuyBtn.Visible = false
			end
			if card.RobuxBuyBtn then
				card.RobuxBuyBtn.Visible = true
			end
			if card.EquipBtn then
				card.EquipBtn.Visible = true

				if isEquipped then
					-- Unequip State (Red)
					if card.EquipText then
						card.EquipText.Text = "UNEQUIP"
					end
					setButtonColor(card.EquipBtn, COLOR_UNEQUIP_BG, card.EquipStroke, COLOR_UNEQUIP_STROKE)
				else
					-- Equip State (Green)
					if card.EquipText then
						card.EquipText.Text = "EQUIP"
					end
					setButtonColor(card.EquipBtn, COLOR_EQUIP_BG, card.EquipStroke, COLOR_EQUIP_STROKE)
				end
			end
		end
	end
end

function AurasViewBinder:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	if self._openConn then
		self._openConn:Disconnect()
		self._openConn = nil
	end
	if self._exitConn then
		self._exitConn:Disconnect()
		self._exitConn = nil
	end
	for _, conn in self._cardConns do
		conn:Disconnect()
	end
	table.clear(self._cardConns)
	table.clear(self._cards)
end

return AurasViewBinder
