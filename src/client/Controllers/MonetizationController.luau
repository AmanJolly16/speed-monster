--!strict
--[[
    MonetizationController.luau
    Client controller managing MarketplaceService purchase prompts for Gamepasses and Developer Products.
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
	return self
end

function MonetizationController:Init(): ()
	-- Initialization
end

function MonetizationController:Start(): ()
	-- Runtime lifecycle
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
	-- Cleanup
end

return MonetizationController
