--!strict
--[[
    MonetizationController.luau
    Client controller managing MarketplaceService purchase prompts, ownership caching,
    real-time synchronization, and multiplier queries for all SpeedMonster Gamepasses.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MonetizationConfig = require(ReplicatedStorage.Shared.Config.MonetizationConfig)
local MonetizationRemotes = require(ReplicatedStorage.Shared.Utility.Network.MonetizationRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local localPlayer = Players.LocalPlayer

local MonetizationController = {}
MonetizationController.__index = MonetizationController

function MonetizationController.new(dataController: any?)
	local self = setmetatable({}, MonetizationController)
	self._dataController = dataController
	self._gamepassCache = {} :: { [string]: boolean }
	self._purchaseConfirmationBinder = nil :: any
	self._connections = {} :: { RBXScriptConnection }

	self.GamePassPurchased = Signal.new() :: Signal.Signal<string, number>
	self.ProductPurchased = Signal.new() :: Signal.Signal<number, any>

	return self
end

function MonetizationController:SetPurchaseConfirmationBinder(binder: any): ()
	self._purchaseConfirmationBinder = binder
end

function MonetizationController:Init(): ()
	-- 1. Listen for server-confirmed purchases & dev grants
	table.insert(
		self._connections,
		MonetizationRemotes.GamePassPurchased.OnClientEvent:Connect(function(passKey: string, passId: number)
			if passKey == "RESET_ALL" or passKey == "RESET" then
				table.clear(self._gamepassCache)
				self.GamePassPurchased:Fire("RESET_ALL", 0)
				print("[MonetizationController] 💣 Cleared all client gamepass caches on data reset.")
				return
			end

			print(`[MonetizationController] Received GamePassPurchased event for '{passKey}' ({passId})`)
			self._gamepassCache[passKey] = true
			if passId and passId > 0 then
				self._gamepassCache[tostring(passId)] = true
			end
			self.GamePassPurchased:Fire(passKey, passId)
		end)
	)

	-- 1b. Listen for server-confirmed Developer Product purchases
	table.insert(
		self._connections,
		MonetizationRemotes.ProductPurchased.OnClientEvent:Connect(function(productId: number, payload: any)
			print(`[MonetizationController] Received ProductPurchased event for product ID {productId}`)
			self.ProductPurchased:Fire(productId, payload)
		end)
	)

	-- 2. Listen for server purchase prompts
	table.insert(
		self._connections,
		MonetizationRemotes.PromptBuyGamePass.OnClientEvent:Connect(function(passKey: string)
			self:PromptGamepass(passKey)
		end)
	)

	-- 3. Sync from profile data if DataController is available
	if self._dataController then
		local function syncFromProfile(profile: any)
			table.clear(self._gamepassCache)
			if profile and profile.OwnedGamepasses then
				for k, v in pairs(profile.OwnedGamepasses) do
					self._gamepassCache[k] = v
				end
			end
			self.GamePassPurchased:Fire("SYNC", 0)
		end

		table.insert(self._connections, self._dataController.ProfileLoaded:Connect(syncFromProfile))
		table.insert(self._connections, self._dataController.DataChanged:Connect(syncFromProfile))

		local currentProfile = self._dataController:GetProfile()
		if currentProfile then
			syncFromProfile(currentProfile)
		end
	end
end

function MonetizationController:Start(): ()
	self:_loadGamepassesAsync()
end

function MonetizationController:_loadGamepassesAsync(): ()
	task.spawn(function()
		for passKey, passDef in pairs(MonetizationConfig.Gamepasses) do
			if passDef.Id and passDef.Id > 0 then
				local success, owns = pcall(function()
					return MarketplaceService:UserOwnsGamePassAsync(localPlayer.UserId, passDef.Id)
				end)
				if success and owns then
					self._gamepassCache[passKey] = true
					self._gamepassCache[tostring(passDef.Id)] = true
				elseif success and not owns then
					if self._gamepassCache[passKey] == nil then
						self._gamepassCache[passKey] = false
					end
				end
			end
		end
	end)
end

function MonetizationController:UserOwnsGamepass(passKey: string): boolean
	if self._gamepassCache[passKey] == true then
		return true
	end

	-- Check profile data as secondary check
	if self._dataController then
		local profile = self._dataController:GetProfile()
		if profile and profile.OwnedGamepasses and profile.OwnedGamepasses[passKey] == true then
			return true
		end
	end

	-- Check by ID key in case ID was stored
	local passDef = MonetizationConfig.Gamepasses[passKey]
	if passDef and passDef.Id and passDef.Id > 0 then
		if self._gamepassCache[tostring(passDef.Id)] == true then
			return true
		end
		if self._dataController then
			local profile = self._dataController:GetProfile()
			if profile and profile.OwnedGamepasses and profile.OwnedGamepasses[tostring(passDef.Id)] == true then
				return true
			end
		end
	end

	return false
end

-- ==========================================
-- GAMEPASS HELPER QUERIES
-- ==========================================

function MonetizationController:HasDoubleSpeed(): boolean
	return self:UserOwnsGamepass("DoubleSpeed")
end

function MonetizationController:HasDoubleGems(): boolean
	return self:UserOwnsGamepass("DoubleGems")
end

function MonetizationController:HasFasterHoops(): boolean
	return self:UserOwnsGamepass("FasterHoops")
end

function MonetizationController:HasUnlimitedLevels(): boolean
	return self:UserOwnsGamepass("UnlimitedLevels")
end

function MonetizationController:HasDoubleLevels(): boolean
	return self:UserOwnsGamepass("DoubleLevels")
end

function MonetizationController:HasDoubleRebirths(): boolean
	return self:UserOwnsGamepass("DoubleRebirths")
end

function MonetizationController:HasDoubleRaces(): boolean
	return self:UserOwnsGamepass("DoubleRaces")
end

function MonetizationController:GetGemsMultiplier(): number
	local mult = 1.0
	if self:HasDoubleGems() then
		local def = MonetizationConfig.Gamepasses.DoubleGems
		mult *= (def and def.Multiplier) or 2.0
	end
	if self:UserOwnsGamepass("VIP") then
		local def = MonetizationConfig.Gamepasses.VIP
		mult *= (def and (def.GemsMultiplier or def.Multiplier)) or 1.5
	end
	return mult
end

function MonetizationController:GetSpeedMultiplier(): number
	local mult = 1.0
	if self:HasDoubleSpeed() then
		local def = MonetizationConfig.getGamepassByKey("DoubleSpeed")
		mult *= (def and def.Multiplier) or 2.0
	end
	if self:UserOwnsGamepass("VIP") then
		local def = MonetizationConfig.getGamepassByKey("VIP")
		mult *= (def and def.Multiplier) or 1.5
	end

	-- Check active speed boosts (BoostPack1, BoostPack2, BoostPack3)
	if self._dataController then
		local profile = self._dataController:GetProfile()
		if profile and profile.ActiveBoosts and profile.ActiveBoosts["Speed"] then
			if profile.ActiveBoosts["Speed"] > os.time() then
				mult *= 2.0
			end
		end
	end

	if localPlayer.MembershipType == Enum.MembershipType.Premium then
		mult *= 1.2
	end

	return mult
end

function MonetizationController:OpenPurchaseConfirmation(keyOrId: string | number, categoryHint: string?, forceGiftOnly: boolean?): boolean
	local info = MonetizationConfig.resolvePurchaseInfo(keyOrId, categoryHint)
	if not info then
		warn(`[MonetizationController] Could not resolve purchase info for '{keyOrId}' (Category: {categoryHint})`)
		return false
	end

	local isGiftOnly = forceGiftOnly == true
	if not isGiftOnly then
		-- Automatically detect ownership for Gamepasses, Auras, and Trails
		if info.ItemType == "Gamepass" then
			if self:UserOwnsGamepass(tostring(info.ItemId)) or self:UserOwnsGamepass(info.ItemName) then
				isGiftOnly = true
			end
		elseif info.ItemType == "Aura" then
			if self._dataController then
				local profile = self._dataController:GetProfile()
				if profile and profile.OwnedAuras and profile.OwnedAuras[info.ItemId] == true then
					isGiftOnly = true
				end
			end
		elseif info.ItemType == "Trail" then
			if self._dataController then
				local profile = self._dataController:GetProfile()
				if profile and profile.OwnedTrails and profile.OwnedTrails[info.ItemId] == true then
					isGiftOnly = true
				end
			end
		end
	end

	if self._purchaseConfirmationBinder then
		self._purchaseConfirmationBinder:Open(info, isGiftOnly)
		return true
	else
		-- Direct purchase fallback if binder is not yet mounted
		if isGiftOnly then
			return false
		end
		if info.SelfPurchaseType == "Gamepass" then
			MarketplaceService:PromptGamePassPurchase(localPlayer, info.SelfAssetId)
		else
			MarketplaceService:PromptProductPurchase(localPlayer, info.SelfAssetId)
		end
		return true
	end
end

function MonetizationController:PromptGamepass(passKeyOrCardName: string): ()
	self:OpenPurchaseConfirmation(passKeyOrCardName, "Gamepass")
end

function MonetizationController:PromptGemPack(keyOrCardName: string): ()
	self:OpenPurchaseConfirmation(keyOrCardName, "Gems")
end

function MonetizationController:PromptBoostPack(keyOrCardName: string): ()
	self:OpenPurchaseConfirmation(keyOrCardName, "Boosts")
end

function MonetizationController:PromptStarterPack(_keyOrCardName: string?): ()
	self:OpenPurchaseConfirmation("StarterPack", "StarterPack")
end

function MonetizationController:PromptSpinPack(keyOrCardName: string): ()
	self:OpenPurchaseConfirmation(keyOrCardName, "Spins")
end

function MonetizationController:PromptDevProduct(prodKeyOrCardName: string, categoryHint: string?): ()
	self:OpenPurchaseConfirmation(prodKeyOrCardName, categoryHint)
end

function MonetizationController:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._gamepassCache)
	self.GamePassPurchased:Destroy()
	self.ProductPurchased:Destroy()
end

return MonetizationController
