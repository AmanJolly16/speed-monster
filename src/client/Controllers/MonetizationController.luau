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

	return self
end

function MonetizationController:Init(): ()
	-- 1. Listen for server-confirmed purchases & dev grants
	table.insert(
		self._connections,
		MonetizationRemotes.GamePassPurchased.OnClientEvent:Connect(function(passKey: string, passId: number)
			print(`[MonetizationController] Received GamePassPurchased event for '{passKey}' ({passId})`)
			self._gamepassCache[passKey] = true
			if passId and passId > 0 then
				self._gamepassCache[tostring(passId)] = true
			end
			self.GamePassPurchased:Fire(passKey, passId)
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
			if profile and profile.OwnedGamepasses then
				for k, v in pairs(profile.OwnedGamepasses) do
					self._gamepassCache[k] = v
				end
			end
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

function MonetizationController:PromptDevProduct(prodKeyOrCardName: string): ()
	local prodId = 0
	local displayName = prodKeyOrCardName

	local devProdDef = (MonetizationConfig.DeveloperProducts :: any)[prodKeyOrCardName]
	if devProdDef and devProdDef.Id and devProdDef.Id > 0 then
		prodId = devProdDef.Id
		displayName = devProdDef.Name or displayName
	else
		local gemPack = MonetizationConfig.getGemPack(prodKeyOrCardName)
		if gemPack then
			prodId = gemPack.Id
			displayName = gemPack.DisplayName
		else
			local boostPack = MonetizationConfig.getBoostPack(prodKeyOrCardName)
			if boostPack then
				prodId = boostPack.Id
				displayName = boostPack.DisplayName
			end
		end
	end

	if prodId > 0 then
		MarketplaceService:PromptProductPurchase(localPlayer, prodId)
	else
		print(`[MonetizationController] Product '{displayName}' ({prodKeyOrCardName}) Developer Product ID is not set yet (ID: 0).`)
	end
end

function MonetizationController:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._gamepassCache)
	self.GamePassPurchased:Destroy()
end

return MonetizationController
