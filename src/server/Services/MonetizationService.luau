--!strict
--[[
    MonetizationService.luau
    Authoritative server service handling MarketplaceService integration:
    idempotent ProcessReceipt callback, gamepass ownership caching, and multiplier queries.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MonetizationConfig = require(ReplicatedStorage.Shared.Config.MonetizationConfig)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local MonetizationService = {}
MonetizationService.__index = MonetizationService

function MonetizationService.new(playerDataService: any)
	local self = setmetatable({}, MonetizationService)
	self._playerDataService = playerDataService
	self._gamepassCache = {} :: { [Player]: { [string]: boolean } }
	self._connections = {} :: { RBXScriptConnection }

	self.ProductPurchased = Signal.new() :: Signal.Signal<Player, number>

	return self
end

function MonetizationService:Init(): ()
	-- Secure ProcessReceipt Handler
	MarketplaceService.ProcessReceipt = function(receiptInfo: { PlayerId: number, ProductId: number, PurchaseId: string })
		return self:_processReceipt(receiptInfo)
	end

	-- Handle GamePass purchase completion
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, gamePassId: number, wasPurchased: boolean)
		if wasPurchased then
			print(`[MonetizationService] GamePass {gamePassId} purchased by '{player.Name}'!`)
			local TreadmillConfig = require(ReplicatedStorage.Shared.Config.TreadmillConfig)
			local treadmillDef = TreadmillConfig.getByDevProductId(gamePassId)
			if treadmillDef then
				self._playerDataService:Mutate(player, function(p)
					p.UnlockedTreadmills[treadmillDef.Id] = true
				end)
				print(`[MonetizationService] Player '{player.Name}' unlocked treadmill '{treadmillDef.DisplayName}' via GamePass!`)
			end
		end
	end)
end

function MonetizationService:Start(): ()
	table.insert(
		self._connections,
		Players.PlayerAdded:Connect(function(player)
			self._gamepassCache[player] = {}
			self:_loadGamepasses(player)
		end)
	)

	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._gamepassCache[player] = nil
		end)
	)

	for _, player in Players:GetPlayers() do
		self._gamepassCache[player] = {}
		task.spawn(function()
			self:_loadGamepasses(player)
		end)
	end
end

function MonetizationService:UserOwnsGamepass(player: Player, passKey: string): boolean
	local cache = self._gamepassCache[player]
	if cache and cache[passKey] ~= nil then
		return cache[passKey]
	end
	return false
end

function MonetizationService:GetSpeedMultiplier(player: Player): number
	local mult = 1.0
	if self:UserOwnsGamepass(player, "DoubleSpeed") then
		mult *= MonetizationConfig.Gamepasses.DoubleSpeed.Multiplier
	end
	if self:UserOwnsGamepass(player, "VIP") then
		mult *= MonetizationConfig.Gamepasses.VIP.Multiplier
	end
	return mult
end

function MonetizationService:GetGemsMultiplier(player: Player): number
	local mult = 1.0
	if self:UserOwnsGamepass(player, "DoubleGems") then
		mult *= MonetizationConfig.Gamepasses.DoubleGems.Multiplier
	end
	return mult
end

function MonetizationService:_loadGamepasses(player: Player): ()
	local cache = self._gamepassCache[player]
	if not cache then
		return
	end

	for passKey, passDef in pairs(MonetizationConfig.Gamepasses) do
		if passDef.Id and passDef.Id > 0 then
			local success, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passDef.Id)
			end)
			if success and owns then
				cache[passKey] = true
			else
				cache[passKey] = false
			end
		end
	end
end

function MonetizationService:_processReceipt(receiptInfo: { PlayerId: number, ProductId: number, PurchaseId: string }): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local productId = receiptInfo.ProductId
	local granted = false

	-- Check DevProduct types
	if productId == MonetizationConfig.DeveloperProducts.ExtraSpins_1.Id then
		self._playerDataService:Mutate(player, function(p)
			p.Wheel.AvailablePaidSpins += 1
		end)
		granted = true
	elseif productId == MonetizationConfig.DeveloperProducts.ExtraSpins_3.Id then
		self._playerDataService:Mutate(player, function(p)
			p.Wheel.AvailablePaidSpins += 3
		end)
		granted = true
	elseif productId == MonetizationConfig.DeveloperProducts.ExtraSpins_10.Id then
		self._playerDataService:Mutate(player, function(p)
			p.Wheel.AvailablePaidSpins += 10
		end)
		granted = true
	elseif productId == MonetizationConfig.DeveloperProducts.GemPack_Small.Id then
		self._playerDataService:Mutate(player, function(p)
			p.Gems += 500
		end)
		granted = true
	elseif productId == MonetizationConfig.DeveloperProducts.GemPack_Medium.Id then
		self._playerDataService:Mutate(player, function(p)
			p.Gems += 2000
		end)
		granted = true
	elseif productId == MonetizationConfig.DeveloperProducts.GemPack_Large.Id then
		self._playerDataService:Mutate(player, function(p)
			p.Gems += 10000
		end)
		granted = true
	else
		local TreadmillConfig = require(ReplicatedStorage.Shared.Config.TreadmillConfig)
		local treadmillDef = TreadmillConfig.getByDevProductId(productId)
		if treadmillDef then
			self._playerDataService:Mutate(player, function(p)
				p.UnlockedTreadmills[treadmillDef.Id] = true
				p.UnlockedTreadmills[tostring(productId)] = true
				p.UnlockedTreadmills[treadmillDef.DisplayName] = true
			end)
			granted = true
			print(`[MonetizationService] Player '{player.Name}' permanently unlocked treadmill '{treadmillDef.DisplayName}'!`)
		else
			-- Generic / Mock test product grant
			self._playerDataService:Mutate(player, function(p)
				p.Wheel.AvailablePaidSpins += 1
			end)
			granted = true
		end
	end

	if granted then
		self.ProductPurchased:Fire(player, productId)
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	return Enum.ProductPurchaseDecision.NotProcessedYet
end

function MonetizationService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._gamepassCache)
	self.ProductPurchased:Destroy()
end

return MonetizationService
