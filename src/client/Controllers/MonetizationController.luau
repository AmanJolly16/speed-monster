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
	self._connections = {} :: { RBXScriptConnection }

	self.GamePassPurchased = Signal.new() :: Signal.Signal<string, number>
	self.ProductPurchased = Signal.new() :: Signal.Signal<number, any>

	return self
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

	return mult
end

function MonetizationController:PromptGamepass(passKeyOrCardName: string): ()
	local passDef = MonetizationConfig.getGamepassByKey(passKeyOrCardName)
	if not passDef then
		local _, foundDef = MonetizationConfig.getGamepassById(tonumber(passKeyOrCardName) or 0)
		passDef = foundDef
	end

	if passDef and passDef.Id and passDef.Id > 0 then
		MarketplaceService:PromptGamePassPurchase(localPlayer, passDef.Id)
	else
		warn(`[MonetizationController] Gamepass ID for '{passKeyOrCardName}' is not configured or invalid.`)
	end
end

function MonetizationController:PromptGemPack(keyOrCardName: string): ()
	local gemPack = MonetizationConfig.getGemPack(keyOrCardName)
	if gemPack and gemPack.Id and gemPack.Id > 0 then
		MarketplaceService:PromptProductPurchase(localPlayer, gemPack.Id)
	else
		warn(`[MonetizationController] GemPack ID for '{keyOrCardName}' is not configured or invalid.`)
	end
end

function MonetizationController:PromptBoostPack(keyOrCardName: string): ()
	local boostPack = MonetizationConfig.getBoostPack(keyOrCardName)
	if boostPack and boostPack.Id and boostPack.Id > 0 then
		MarketplaceService:PromptProductPurchase(localPlayer, boostPack.Id)
	else
		warn(`[MonetizationController] BoostPack ID for '{keyOrCardName}' is not configured or invalid.`)
	end
end

function MonetizationController:PromptStarterPack(keyOrCardName: string?): ()
	local starterId = 1968013303
	if MonetizationConfig.StarterPack and MonetizationConfig.StarterPack.Id and MonetizationConfig.StarterPack.Id > 0 then
		starterId = MonetizationConfig.StarterPack.Id
	end
	MarketplaceService:PromptGamePassPurchase(localPlayer, starterId)
end

function MonetizationController:PromptSpinPack(keyOrCardName: string): ()
	local spinPack = MonetizationConfig.getSpinPack(keyOrCardName)
	if spinPack and spinPack.Id and spinPack.Id > 0 then
		MarketplaceService:PromptProductPurchase(localPlayer, spinPack.Id)
	else
		warn(`[MonetizationController] SpinPack ID for '{keyOrCardName}' is not configured or invalid.`)
	end
end

function MonetizationController:PromptDevProduct(prodKeyOrCardName: string, categoryHint: string?): ()
	if categoryHint == "Gems" then
		self:PromptGemPack(prodKeyOrCardName)
		return
	elseif categoryHint == "Boosts" then
		self:PromptBoostPack(prodKeyOrCardName)
		return
	elseif categoryHint == "Spins" then
		self:PromptSpinPack(prodKeyOrCardName)
		return
	elseif categoryHint == "Packs" then
		self:PromptStarterPack(prodKeyOrCardName)
		return
	end

	local lower = string.lower(prodKeyOrCardName)
	if lower == "starterpack" or lower == "starter_pack" or lower == "starter" then
		self:PromptStarterPack(prodKeyOrCardName)
		return
	end

	local spinPack = MonetizationConfig.getSpinPack(prodKeyOrCardName)
	if spinPack and spinPack.Id and spinPack.Id > 0 then
		MarketplaceService:PromptProductPurchase(localPlayer, spinPack.Id)
		return
	end

	local gemPack = MonetizationConfig.getGemPack(prodKeyOrCardName)
	if gemPack and gemPack.Id and gemPack.Id > 0 then
		MarketplaceService:PromptProductPurchase(localPlayer, gemPack.Id)
		return
	end

	local boostPack = MonetizationConfig.getBoostPack(prodKeyOrCardName)
	if boostPack and boostPack.Id and boostPack.Id > 0 then
		MarketplaceService:PromptProductPurchase(localPlayer, boostPack.Id)
		return
	end

	local devProdDef = (MonetizationConfig.DeveloperProducts :: any)[prodKeyOrCardName]
	if devProdDef and devProdDef.Id and devProdDef.Id > 0 then
		MarketplaceService:PromptProductPurchase(localPlayer, devProdDef.Id)
		return
	end

	print(`[MonetizationController] Product '{prodKeyOrCardName}' Developer Product ID is not set yet (ID: 0).`)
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
