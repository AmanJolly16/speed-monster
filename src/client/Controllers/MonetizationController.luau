--!strict
--[[
    MonetizationController.luau
    Client controller managing MarketplaceService purchase prompts, ownership caching,
    and gamepass multiplier queries for Gamepasses and Developer Products.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MonetizationConfig = require(ReplicatedStorage.Shared.Config.MonetizationConfig)
local localPlayer = Players.LocalPlayer

local MonetizationController = {}
MonetizationController.__index = MonetizationController

function MonetizationController.new()
	local self = setmetatable({}, MonetizationController)
	self._gamepassCache = {} :: { [string]: boolean }
	return self
end

function MonetizationController:Init(): ()
	self:_loadGamepasses()
end

function MonetizationController:Start(): ()
	-- Runtime lifecycle
end

function MonetizationController:_loadGamepasses(): ()
	task.spawn(function()
		for passKey, passDef in pairs(MonetizationConfig.Gamepasses) do
			if passDef.Id and passDef.Id > 0 then
				local success, owns = pcall(function()
					return MarketplaceService:UserOwnsGamePassAsync(localPlayer.UserId, passDef.Id)
				end)
				if success and owns then
					self._gamepassCache[passKey] = true
				else
					self._gamepassCache[passKey] = false
				end
			end
		end
	end)
end

function MonetizationController:UserOwnsGamepass(passKey: string): boolean
	if self._gamepassCache[passKey] ~= nil then
		return self._gamepassCache[passKey]
	end
	return false
end

function MonetizationController:GetGemsMultiplier(): number
	if self:UserOwnsGamepass("DoubleGems") then
		return MonetizationConfig.Gamepasses.DoubleGems.Multiplier or 2.0
	end
	return 1.0
end

function MonetizationController:GetSpeedMultiplier(): number
	local mult = 1.0
	if self:UserOwnsGamepass("DoubleSpeed") then
		mult *= MonetizationConfig.Gamepasses.DoubleSpeed.Multiplier or 2.0
	end
	if self:UserOwnsGamepass("VIP") then
		mult *= MonetizationConfig.Gamepasses.VIP.Multiplier or 1.5
	end
	return mult
end

function MonetizationController:PromptGamepass(passKey: string): ()
	local passDef = MonetizationConfig.Gamepasses[passKey]
	if passDef and passDef.Id and passDef.Id > 0 then
		MarketplaceService:PromptGamePassPurchase(localPlayer, passDef.Id)
	else
		warn(`[MonetizationController] Gamepass ID for {passKey} is not configured yet.`)
	end
end

function MonetizationController:PromptDevProduct(prodKey: string): ()
	local prodDef = MonetizationConfig.DeveloperProducts[prodKey]
	if prodDef and prodDef.Id and prodDef.Id > 0 then
		MarketplaceService:PromptProductPurchase(localPlayer, prodDef.Id)
	else
		warn(`[MonetizationController] Developer Product ID for {prodKey} is not configured yet.`)
	end
end

function MonetizationController:Destroy(): ()
	table.clear(self._gamepassCache)
end

return MonetizationController
