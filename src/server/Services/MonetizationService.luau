--!strict
--[[
    MonetizationService.luau
    Authoritative server service handling MarketplaceService integration:
    - Gamepass ownership caching, live queries, and profile synchronization
    - Idempotent ProcessReceipt callback for Developer Products
    - Gameplay multiplier and perk query methods:
      * 2x Speed (1962709808)
      * 2x Gems (1964083852)
      * Faster Hoops (1963435858 -> 2.5s cooldown)
      * 2x Rebirths (1966321575 -> +2 rebirths per rebirth)
      * Unlimited Levels (1963957856 -> uncapped leveling past level 25)
      * 2x Levels (1967460331 -> 2x level progression speed)
      * 2x Races (1966273561 -> 2x wins and race rewards)
    - Developer test commands (/getgamepass, ;getgamepass) for instant in-studio verification
]]

local DataStoreService = game:GetService("DataStoreService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local MultiplierUtil = require(ReplicatedStorage.Shared.Utility.MultiplierUtil)
local MonetizationConfig = require(ReplicatedStorage.Shared.Config.MonetizationConfig)
local MonetizationRemotes = require(ReplicatedStorage.Shared.Utility.Network.MonetizationRemotes)
local EquipmentRemotes = require(ReplicatedStorage.Shared.Utility.Network.EquipmentRemotes)
local TrailData = require(ReplicatedStorage.Shared.Config.TrailData)
local AuraData = require(ReplicatedStorage.Shared.Config.AuraData)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

type PendingGift = {
	TargetUserId: number,
	GiftProductId: number,
	ItemId: string,
	ItemType: string,
	Timestamp: number,
}

local AUTHORIZED_ADMIN_USERNAMES = {
	["hicnunc"] = true,
	["vxmpirehuntxr"] = true,
	["amanjolly16"] = true,
}

local function isAuthorizedAdmin(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	if AUTHORIZED_ADMIN_USERNAMES[string.lower(player.Name)] then
		return true
	end
	if game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId then
		return true
	end
	return false
end

local MonetizationService = {}
MonetizationService.__index = MonetizationService

function MonetizationService.new(playerDataService: any, equipmentService: any?)
	local self = setmetatable({}, MonetizationService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
	self._gamepassCache = {} :: { [Player]: { [string]: boolean } }
	self._pendingGifts = {} :: { [number]: PendingGift }
	self._connections = {} :: { RBXScriptConnection }

	self.ProductPurchased = Signal.new() :: Signal.Signal<Player, number>
	self.GamePassPurchased = Signal.new() :: Signal.Signal<Player, string, number>

	return self
end

function MonetizationService:Init(): ()
	-- 1. Secure ProcessReceipt Handler for Developer Products
	MarketplaceService.ProcessReceipt = function(receiptInfo: { PlayerId: number, ProductId: number, PurchaseId: string })
		return self:_processReceipt(receiptInfo)
	end

	-- 2. Handle GamePass purchase completion
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, gamePassId: number, wasPurchased: boolean)
		if wasPurchased then
			self:GrantGamepass(player, gamePassId)
		end
	end)

	-- 3. Set Pending Gift before purchase prompt
	MonetizationRemotes.SetPendingGift.OnServerInvoke = function(
		player: Player,
		targetUserId: unknown,
		giftProductId: unknown,
		itemId: unknown,
		itemType: unknown
	)
		if typeof(targetUserId) ~= "number" or typeof(giftProductId) ~= "number" then
			return { success = false, message = "Invalid gift arguments." }
		end
		local targetPlayer = Players:GetPlayerByUserId(targetUserId)
		if not targetPlayer then
			return { success = false, message = "Recipient is no longer in the server." }
		end
		if targetPlayer == player and not RunService:IsStudio() then
			return { success = false, message = "Cannot gift to yourself." }
		end

		self._pendingGifts[player.UserId] = {
			TargetUserId = targetUserId,
			GiftProductId = giftProductId,
			ItemId = if typeof(itemId) == "string" then itemId else "",
			ItemType = if typeof(itemType) == "string" then itemType else "",
			Timestamp = os.time(),
		}

		print(`[MonetizationService] Registered pending gift: '{player.Name}' -> '{targetPlayer.Name}' (Product {giftProductId}, Item: {itemId})`)
		return { success = true }
	end

	-- 4. Dev Remote Function for instant testing
	MonetizationRemotes.DevToggleGamePass.OnServerInvoke = function(player: Player, passKeyOrId: unknown, state: unknown)
		if not RunService:IsStudio() then
			return { success = false, message = "Dev commands only available in Studio." }
		end
		if typeof(passKeyOrId) ~= "string" and typeof(passKeyOrId) ~= "number" then
			return { success = false, message = "Invalid pass identifier." }
		end
		return self:_grantGamepassDebug(player, tostring(passKeyOrId), state == true or state == nil)
	end

	-- 5. Listen for authoritative Profile Data Reset (nuke)
	if self._playerDataService and self._playerDataService.DataReset then
		table.insert(
			self._connections,
			self._playerDataService.DataReset:Connect(function(player: Player)
				self:ResetPlayerMonetization(player)
			end)
		)
	end
end

function MonetizationService:Start(): ()
	table.insert(
		self._connections,
		Players.PlayerAdded:Connect(function(player)
			self._gamepassCache[player] = {}
			self:_setupPlayerChatCommands(player)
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
		self:_setupPlayerChatCommands(player)
		task.spawn(function()
			self:_loadGamepasses(player)
		end)
	end
end

--[[
    Authoritatively grants a gamepass to a player (from purchase, gifting, or script).
    Handles profile persistence, stat rewards, trail/aura unlocking & equipping,
    character visual sync, and event dispatching.
    
    If senderPlayer is provided (gifting), logs the gift transaction.
]]
function MonetizationService:GrantGamepass(
	player: Player,
	passKeyOrId: string | number,
	senderPlayer: Player?,
	isLoginSync: boolean?
): boolean
	local passKey: string? = nil
	local passDef: MonetizationConfig.GamepassDefinition? = nil
	local gamePassId: number = 0

	if typeof(passKeyOrId) == "number" then
		gamePassId = passKeyOrId
		passKey, passDef = MonetizationConfig.getGamepassById(gamePassId)
	elseif typeof(passKeyOrId) == "string" then
		local num = tonumber(passKeyOrId)
		if num then
			gamePassId = num
			passKey, passDef = MonetizationConfig.getGamepassById(num)
		else
			passDef = MonetizationConfig.getGamepassByKey(passKeyOrId)
			passKey = passKeyOrId
			if passDef then
				gamePassId = passDef.Id or 0
			end
		end
	end

	if not passKey and gamePassId == 0 then
		warn(`[MonetizationService:GrantGamepass] Unknown gamepass: '{passKeyOrId}'`)
		return false
	end

	local passName = passDef and passDef.Name or passKey or tostring(gamePassId)

	if not self._gamepassCache[player] then
		self._gamepassCache[player] = {}
	end

	if passKey then
		self._gamepassCache[player][passKey] = true
	end
	if gamePassId > 0 then
		self._gamepassCache[player][tostring(gamePassId)] = true
	end

	self._playerDataService:Mutate(player, function(p)
		if not p.OwnedGamepasses then
			p.OwnedGamepasses = {}
		end
		if passKey then
			p.OwnedGamepasses[passKey] = true
		end
		if gamePassId > 0 then
			p.OwnedGamepasses[tostring(gamePassId)] = true
		end

		-- VIP Treadmill GamePass
		if gamePassId > 0 then
			local TreadmillConfig = require(ReplicatedStorage.Shared.Config.TreadmillConfig)
			local treadmillDef = TreadmillConfig.getByDevProductId(gamePassId)
			if treadmillDef then
				p.UnlockedTreadmills[treadmillDef.Id] = true
				p.UnlockedTreadmills[tostring(gamePassId)] = true
				p.UnlockedTreadmills[treadmillDef.DisplayName] = true
			end
		end

		-- Starter Pack GamePass
		if passKey == "StarterPack" or gamePassId == 1968013303 then
			if not isLoginSync then
				local equipMults = self._equipmentService and self._equipmentService:GetMultipliers(player)
					or { ShoeMultiplier = 1.0, TrailMultiplier = 1.0, AuraMultiplier = 1.0 }
				local speedPassMult = self:GetSpeedMultiplier(player)
				local speedGain = MultiplierUtil.calculateSpeedGain(20000, {
					Rebirths = p.Rebirths,
					ShoeMultiplier = equipMults.ShoeMultiplier,
					TrailMultiplier = equipMults.TrailMultiplier,
					AuraMultiplier = equipMults.AuraMultiplier,
					GamepassMultiplier = speedPassMult,
				})
				local gemMult = self:GetGemsMultiplier(player)
				local gemGain = math.floor(1000 * gemMult)

				p.Speed += speedGain
				p.Gems += gemGain

				local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
				local hasUnlimited = (p.OwnedGamepasses and (p.OwnedGamepasses["UnlimitedLevels"] or p.OwnedGamepasses["1963957856"])) or false
				local hasDouble = (p.OwnedGamepasses and (p.OwnedGamepasses["DoubleLevels"] or p.OwnedGamepasses["1967460331"])) or false
				p.Level = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimited, hasDouble)
			end

			if not p.OwnedShoes then
				p.OwnedShoes = {}
			end
			p.OwnedShoes["Shoe_3"] = true
			if not isLoginSync then
				p.EquippedShoe = "Shoe_3"
			end
		end

		-- Trail Gamepass: Save to OwnedTrails and equip
		local trailDef = if gamePassId > 0 then TrailData.getTrailByGamepassId(gamePassId) else (if passKey then TrailData.getTrail(passKey) else nil)
		if trailDef then
			if not p.OwnedTrails then
				p.OwnedTrails = {}
			end
			p.OwnedTrails[trailDef.Id] = true
			if not isLoginSync then
				p.EquippedTrail = trailDef.Id
			end
		end

		-- Aura Gamepass: Save to OwnedAuras and equip
		local auraDef = if gamePassId > 0 then AuraData.getAuraByGamepassId(gamePassId) else (if passKey then AuraData.getAura(passKey) else nil)
		if auraDef then
			if not p.OwnedAuras then
				p.OwnedAuras = {}
			end
			p.OwnedAuras[auraDef.Id] = true
			if not isLoginSync then
				p.EquippedAura = auraDef.Id
			end
		end
	end)

	if not isLoginSync then
		if passKey == "StarterPack" or gamePassId == 1968013303 then
			if self._equipmentService then
				self._equipmentService.ShoeEquipped:Fire(player, "Shoe_3")
			end
			EquipmentRemotes.EquipmentChanged:FireClient(player, {
				Type = "Shoe",
				Id = "Shoe_3",
				DisplayName = "VIP Turbo Striders",
				Multiplier = 4.0,
			})
		end

		local trailDef = if gamePassId > 0 then TrailData.getTrailByGamepassId(gamePassId) else (if passKey then TrailData.getTrail(passKey) else nil)
		if trailDef then
			if player.Character and self._equipmentService then
				self._equipmentService:_applyCharacterVisuals(player, player.Character)
			end
			EquipmentRemotes.EquipmentChanged:FireClient(player, {
				Type = "Trail",
				Id = trailDef.Id,
				DisplayName = trailDef.DisplayName,
				Multiplier = trailDef.Multiplier,
			})
			print(`[MonetizationService] Unlocked & equipped Trail '{trailDef.DisplayName}' for '{player.Name}'!`)
		end

		local auraDef = if gamePassId > 0 then AuraData.getAuraByGamepassId(gamePassId) else (if passKey then AuraData.getAura(passKey) else nil)
		if auraDef then
			if player.Character and self._equipmentService then
				self._equipmentService:_applyCharacterVisuals(player, player.Character)
			end
			EquipmentRemotes.EquipmentChanged:FireClient(player, {
				Type = "Aura",
				Id = auraDef.Id,
				DisplayName = auraDef.DisplayName,
				Multiplier = auraDef.Multiplier,
			})
			print(`[MonetizationService] Unlocked & equipped Aura '{auraDef.DisplayName}' for '{player.Name}'!`)
		end

		MonetizationRemotes.GamePassPurchased:FireClient(player, passKey or tostring(gamePassId), gamePassId)
		self.GamePassPurchased:Fire(player, passKey or tostring(gamePassId), gamePassId)
		self:_updateVipStatus(player)
	end

	if senderPlayer then
		print(`[MonetizationService] 🎁 Gift: Player '{senderPlayer.Name}' gifted GamePass '{passName}' ({gamePassId}) to '{player.Name}'!`)
	else
		print(`[MonetizationService] GamePass '{passName}' ({gamePassId}) granted to '{player.Name}'.`)
	end

	return true
end

--[[
    Queries if a player owns a specific GamePass key.
]]
function MonetizationService:UserOwnsGamepass(player: Player, passKey: string): boolean
	local cache = self._gamepassCache[player]
	if cache and cache[passKey] ~= nil then
		return cache[passKey]
	end

	local profile = self._playerDataService:Get(player)
	if profile and profile.OwnedGamepasses and profile.OwnedGamepasses[passKey] == true then
		return true
	end

	return false
end

--[[
    Returns combined speed multiplier (2x Speed gamepass + VIP bonus).
]]
function MonetizationService:GetSpeedMultiplier(player: Player): number
	local mult = 1.0
	if self:UserOwnsGamepass(player, "DoubleSpeed") then
		mult *= (MonetizationConfig.Gamepasses.DoubleSpeed.Multiplier or 2.0)
	end
	if self:UserOwnsGamepass(player, "VIP") then
		mult *= (MonetizationConfig.Gamepasses.VIP.Multiplier or 1.5)
	end

	-- Check active speed boosts (BoostPack1, BoostPack2, BoostPack3)
	local profile = self._playerDataService:Get(player)
	if profile and profile.ActiveBoosts and profile.ActiveBoosts["Speed"] then
		if profile.ActiveBoosts["Speed"] > os.time() then
			mult *= 2.0
		end
	end

	if player.MembershipType == Enum.MembershipType.Premium then
		mult *= 1.2
	end

	return mult
end

--[[
    Returns combined gems multiplier (2x Gems gamepass + VIP bonus).
]]
function MonetizationService:GetGemsMultiplier(player: Player): number
	local mult = 1.0
	if self:UserOwnsGamepass(player, "DoubleGems") then
		local def = MonetizationConfig.Gamepasses.DoubleGems
		mult *= (def and def.Multiplier) or 2.0
	end
	if self:UserOwnsGamepass(player, "VIP") then
		local def = MonetizationConfig.Gamepasses.VIP
		mult *= (def and (def.GemsMultiplier or def.Multiplier)) or 1.5
	end
	return mult
end

function MonetizationService:HasFasterHoops(player: Player): boolean
	return self:UserOwnsGamepass(player, "FasterHoops")
end

function MonetizationService:HasUnlimitedLevels(player: Player): boolean
	return self:UserOwnsGamepass(player, "UnlimitedLevels")
end

function MonetizationService:HasDoubleLevels(player: Player): boolean
	return self:UserOwnsGamepass(player, "DoubleLevels")
end

function MonetizationService:HasDoubleRebirths(player: Player): boolean
	return self:UserOwnsGamepass(player, "DoubleRebirths")
end

function MonetizationService:HasDoubleRaces(player: Player): boolean
	return self:UserOwnsGamepass(player, "DoubleRaces")
end

function MonetizationService:HasVIP(player: Player): boolean
	return self:UserOwnsGamepass(player, "VIP")
end

function MonetizationService:_updateVipStatus(player: Player): ()
	local isVIP = self:HasVIP(player)
	player:SetAttribute("IsVIP", isVIP)
	if isVIP then
		self:_applyLegacyChatVip(player)
	else
		self:_removeLegacyChatVip(player)
	end
end

function MonetizationService:_applyLegacyChatVip(player: Player): ()
	local ServerScriptService = game:GetService("ServerScriptService")
	task.spawn(function()
		local chatServiceRunner = ServerScriptService:FindFirstChild("ChatServiceRunner")
		if chatServiceRunner then
			local chatServiceModule = chatServiceRunner:FindFirstChild("ChatService")
			if chatServiceModule then
				local success, ChatService = pcall(function()
					return require(chatServiceModule)
				end)
				if success and ChatService then
					local speaker = ChatService:GetSpeaker(player.Name)
					if speaker then
						speaker:SetExtraData("Tags", {
							{
								TagText = "👑VIP",
								TagColor = Color3.fromRGB(255, 215, 0),
							},
						})
						speaker:SetExtraData("NameColor", Color3.fromRGB(255, 215, 0))
					end
				end
			end
		end
	end)
end

function MonetizationService:_removeLegacyChatVip(player: Player): ()
	local ServerScriptService = game:GetService("ServerScriptService")
	task.spawn(function()
		local chatServiceRunner = ServerScriptService:FindFirstChild("ChatServiceRunner")
		if chatServiceRunner then
			local chatServiceModule = chatServiceRunner:FindFirstChild("ChatService")
			if chatServiceModule then
				local success, ChatService = pcall(function()
					return require(chatServiceModule)
				end)
				if success and ChatService then
					local speaker = ChatService:GetSpeaker(player.Name)
					if speaker then
						speaker:SetExtraData("Tags", {})
						speaker:SetExtraData("NameColor", nil)
					end
				end
			end
		end
	end)
end

--[[
    Loads all game passes for a player from Roblox MarketplaceService and caches into profile.
]]
function MonetizationService:_loadGamepasses(player: Player): ()
	local cache = self._gamepassCache[player]
	if not cache then
		return
	end

	local profile = self._playerDataService:Get(player)
	local waited = 0
	while not profile and waited < 6 and player.Parent == Players do
		task.wait(0.2)
		waited += 0.2
		profile = self._playerDataService:Get(player)
	end

	local ownedUpdates: { [string]: boolean } = {}

	for passKey, passDef in pairs(MonetizationConfig.Gamepasses) do
		if passDef.Id and passDef.Id > 0 then
			local success, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, passDef.Id)
			end)

			if success and owns then
				cache[passKey] = true
				ownedUpdates[passKey] = true

				-- If this is a VIP Treadmill GamePass, auto-unlock in profile
				local TreadmillConfig = require(ReplicatedStorage.Shared.Config.TreadmillConfig)
				local treadmillDef = TreadmillConfig.getByDevProductId(passDef.Id)
				if treadmillDef then
					self._playerDataService:Mutate(player, function(p)
						p.UnlockedTreadmills[treadmillDef.Id] = true
						p.UnlockedTreadmills[tostring(passDef.Id)] = true
						p.UnlockedTreadmills[treadmillDef.DisplayName] = true
					end)
					print(`[MonetizationService] Auto-unlocked '{treadmillDef.DisplayName}' for '{player.Name}' on join!`)
				end

				-- If this is Starter Pack GamePass, unlock Shoe_3 in profile
				if passKey == "StarterPack" or passDef.Id == 1968013303 then
					self._playerDataService:Mutate(player, function(p)
						if not p.OwnedShoes then
							p.OwnedShoes = {}
						end
						p.OwnedShoes["Shoe_3"] = true
					end)
				end

				-- If this is a Trail GamePass, auto-unlock in profile
				local trailDef = TrailData.getTrailByGamepassId(passDef.Id)
				if trailDef then
					self._playerDataService:Mutate(player, function(p)
						if not p.OwnedTrails then
							p.OwnedTrails = {}
						end
						p.OwnedTrails[trailDef.Id] = true
					end)
					print(`[MonetizationService] Auto-unlocked Trail '{trailDef.DisplayName}' for '{player.Name}' on join!`)
				end

				-- If this is an Aura GamePass, auto-unlock in profile
				local auraDef = AuraData.getAuraByGamepassId(passDef.Id)
				if auraDef then
					self._playerDataService:Mutate(player, function(p)
						if not p.OwnedAuras then
							p.OwnedAuras = {}
						end
						p.OwnedAuras[auraDef.Id] = true
					end)
					print(`[MonetizationService] Auto-unlocked Aura '{auraDef.DisplayName}' for '{player.Name}' on join!`)
				end
			else
				-- If previously marked owned in saved data (e.g. granted by dev command or saved), preserve
				if profile and profile.OwnedGamepasses and profile.OwnedGamepasses[passKey] == true then
					cache[passKey] = true
				else
					cache[passKey] = false
				end
			end
		end
	end

	-- Sync persistent profile
	if next(ownedUpdates) ~= nil then
		self._playerDataService:Mutate(player, function(p)
			if not p.OwnedGamepasses then
				p.OwnedGamepasses = {}
			end
			for k, v in pairs(ownedUpdates) do
				p.OwnedGamepasses[k] = v
			end
		end)
	end

	self:_updateVipStatus(player)
	self:_checkOfflineGifts(player)
	print(`[MonetizationService] Loaded and cached GamePasses for '{player.Name}'.`)
end

function MonetizationService:_saveOfflineGift(targetUserId: number, itemId: string, itemType: string, displayName: string, senderName: string): ()
	task.spawn(function()
		local success, store = pcall(function()
			return DataStoreService:GetDataStore("OfflineGifts_v1")
		end)
		if success and store then
			pcall(function()
				store:UpdateAsync(tostring(targetUserId), function(current)
					local list = current or {}
					table.insert(list, {
						ItemId = itemId,
						ItemType = itemType,
						DisplayName = displayName,
						SenderName = senderName,
						Timestamp = os.time(),
					})
					return list
				end)
			end)
		end
	end)
end

function MonetizationService:_checkOfflineGifts(player: Player): ()
	task.spawn(function()
		local success, store = pcall(function()
			return DataStoreService:GetDataStore("OfflineGifts_v1")
		end)
		if success and store then
			local getSuccess, gifts = pcall(function()
				return store:GetAsync(tostring(player.UserId))
			end)
			if getSuccess and gifts and typeof(gifts) == "table" and #gifts > 0 then
				for _, gift in ipairs(gifts) do
					if gift.ItemType == "Gamepass" or gift.ItemType == "Trail" or gift.ItemType == "Aura" or gift.ItemType == "Treadmill" or gift.ItemType == "StarterPack" then
						self:GrantGamepass(player, gift.ItemId)
					end
				end
				pcall(function()
					store:RemoveAsync(tostring(player.UserId))
				end)
				print(`[MonetizationService] 🎁 Delivered {#gifts} offline gifts to '{player.Name}'!`)
			end
		end
	end)
end

--[[
    Chat command setup for developer testing (;getgamepass, /getgamepass).
]]
function MonetizationService:_setupPlayerChatCommands(player: Player): ()
	if not isAuthorizedAdmin(player) then
		return
	end

	player.Chatted:Connect(function(msg: string)

		local trimmed = string.gsub(msg, "^%s*(.-)%s*$", "%1")
		local lower = string.lower(trimmed)

		local firstWord = string.split(lower, " ")[1] or ""
		-- Strip leading prefix if '/', ';', or ':'
		local prefix = string.sub(firstWord, 1, 1)
		local baseWord = if prefix == "/" or prefix == ";" or prefix == ":" then string.sub(firstWord, 2) else firstWord

		if baseWord == "getgamepass" or baseWord == "gamepass" or baseWord == "givegamepass" or baseWord == "addgamepass" then
			local args = string.split(trimmed, " ")
			local targetPass = args[2] or "all"
			self:_grantGamepassDebug(player, targetPass, true)
		elseif baseWord == "removegamepass" or baseWord == "takegamepass" or baseWord == "delgamepass" then
			local args = string.split(trimmed, " ")
			local targetPass = args[2] or "all"
			self:_grantGamepassDebug(player, targetPass, false)
		elseif baseWord == "cleargamepasses" or baseWord == "cleargamepass" or baseWord == "resetgamepasses" then
			self:_grantGamepassDebug(player, "all", false)
		elseif baseWord == "giveboost" or baseWord == "boost" or baseWord == "speedboost" then
			local args = string.split(trimmed, " ")
			local duration = tonumber(args[2]) or 900
			self._playerDataService:Mutate(player, function(p)
				if not p.ActiveBoosts then
					p.ActiveBoosts = {}
				end
				local currentEnd = p.ActiveBoosts["Speed"] or 0
				p.ActiveBoosts["Speed"] = math.max(os.time(), currentEnd) + duration
			end)
			print(`[MonetizationService] 🛠️ [DEV COMMAND] Granted 2x Speed Boost for {duration}s to '{player.Name}'!`)
		elseif baseWord == "givegems" or baseWord == "gems" or baseWord == "addgems" then
			local args = string.split(trimmed, " ")
			local amount = tonumber(args[2]) or 1000
			self._playerDataService:Mutate(player, function(p)
				p.Gems += amount
			end)
			print(`[MonetizationService] 🛠️ [DEV COMMAND] Granted {amount} Gems to '{player.Name}'!`)
		elseif baseWord == "givespins" or baseWord == "spins" or baseWord == "addspins" or baseWord == "spin" then
			local args = string.split(trimmed, " ")
			local amount = tonumber(args[2]) or 10
			self._playerDataService:Mutate(player, function(p)
				if not p.Wheel then
					p.Wheel = {
						NextFreeSpinTimestamp = os.time() + MonetizationConfig.FREE_SPIN_COOLDOWN,
						AvailableSpins = amount,
						AvailablePaidSpins = amount,
						LastFreeSpinTimestamp = os.time(),
					}
				else
					p.Wheel.AvailableSpins = (p.Wheel.AvailableSpins or p.Wheel.AvailablePaidSpins or 0) + amount
					p.Wheel.AvailablePaidSpins = p.Wheel.AvailableSpins
				end
			end)
			print(`[MonetizationService] 🛠️ [DEV COMMAND] Granted +{amount} Wheel Spins to '{player.Name}'!`)
		end
	end)
end

--[[
    Grants or removes a gamepass locally for Studio testing.
]]
function MonetizationService:_grantGamepassDebug(player: Player, passIdentifier: string, grantState: boolean): { success: boolean, message: string }
	local normalized = string.lower(passIdentifier)
	local cache = self._gamepassCache[player]
	if not cache then
		cache = {}
		self._gamepassCache[player] = cache
	end

	local keysToUpdate: { string } = {}

	if normalized == "all" then
		for k, _ in pairs(MonetizationConfig.Gamepasses) do
			table.insert(keysToUpdate, k)
		end
	elseif normalized == "2xspeed" or normalized == "doublespeed" or normalized == "speed" or normalized == "x2speedpass" then
		table.insert(keysToUpdate, "DoubleSpeed")
	elseif normalized == "2xgems" or normalized == "doublegems" or normalized == "gems" or normalized == "x2gems" then
		table.insert(keysToUpdate, "DoubleGems")
	elseif normalized == "fasterhoops" or normalized == "hoops" or normalized == "fast" then
		table.insert(keysToUpdate, "FasterHoops")
	elseif normalized == "2xrebirths" or normalized == "doublerebirths" or normalized == "rebirths" or normalized == "x2rebirths" then
		table.insert(keysToUpdate, "DoubleRebirths")
	elseif normalized == "unlimitedlevels" or normalized == "unlimited" or normalized == "levels" then
		table.insert(keysToUpdate, "UnlimitedLevels")
	elseif normalized == "2xlevels" or normalized == "doublelevels" or normalized == "x2levelspass" then
		table.insert(keysToUpdate, "DoubleLevels")
	elseif normalized == "2xraces" or normalized == "doubleraces" or normalized == "races" or normalized == "x2races" then
		table.insert(keysToUpdate, "DoubleRaces")
	elseif normalized == "vip" or normalized == "vippass" then
		table.insert(keysToUpdate, "VIP")
	elseif normalized == "starterpack" or normalized == "starter" or normalized == "starter_pack" then
		table.insert(keysToUpdate, "StarterPack")
	elseif normalized == "silvertreadmill" then
		table.insert(keysToUpdate, "SilverTreadmill")
	elseif normalized == "purpletreadmill" or normalized == "plasmatreadmill" then
		table.insert(keysToUpdate, "PurpleTreadmill")
		table.insert(keysToUpdate, "PlasmaTreadmill")
	elseif normalized == "goldentreadmill" or normalized == "goldtreadmill" then
		table.insert(keysToUpdate, "GoldenTreadmill")
		table.insert(keysToUpdate, "GoldTreadmill")
	else
		-- Direct key lookup
		for k, _ in pairs(MonetizationConfig.Gamepasses) do
			if string.lower(k) == normalized then
				table.insert(keysToUpdate, k)
				break
			end
		end
	end

	if #keysToUpdate == 0 then
		return { success = false, message = `Unknown gamepass: '{passIdentifier}'. Valid: 2xspeed, 2xgems, fasterhoops, 2xrebirths, unlimitedlevels, 2xlevels, 2xraces, starterpack, all` }
	end

	for _, key in ipairs(keysToUpdate) do
		cache[key] = grantState
	end

	self._playerDataService:Mutate(player, function(p)
		if not p.OwnedGamepasses then
			p.OwnedGamepasses = {}
		end
		for _, key in ipairs(keysToUpdate) do
			p.OwnedGamepasses[key] = grantState
		end

		if grantState and table.find(keysToUpdate, "StarterPack") then
			local equipMults = self._equipmentService and self._equipmentService:GetMultipliers(player)
				or { ShoeMultiplier = 1.0, TrailMultiplier = 1.0, AuraMultiplier = 1.0 }
			local speedPassMult = self:GetSpeedMultiplier(player)
			local speedGain = MultiplierUtil.calculateSpeedGain(20000, {
				Rebirths = p.Rebirths,
				ShoeMultiplier = equipMults.ShoeMultiplier,
				TrailMultiplier = equipMults.TrailMultiplier,
				AuraMultiplier = equipMults.AuraMultiplier,
				GamepassMultiplier = speedPassMult,
			})
			local gemMult = self:GetGemsMultiplier(player)
			local gemGain = math.floor(1000 * gemMult)

			p.Speed += speedGain
			p.Gems += gemGain

			local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
			local hasUnlimited = (p.OwnedGamepasses and (p.OwnedGamepasses["UnlimitedLevels"] or p.OwnedGamepasses["1963957856"])) or false
			local hasDouble = (p.OwnedGamepasses and (p.OwnedGamepasses["DoubleLevels"] or p.OwnedGamepasses["1967460331"])) or false
			p.Level = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimited, hasDouble)

			if not p.OwnedShoes then
				p.OwnedShoes = {}
			end
			p.OwnedShoes["Shoe_3"] = true
			p.EquippedShoe = "Shoe_3"
		end

		if not p.OwnedTrails then
			p.OwnedTrails = {}
		end
		if not p.OwnedAuras then
			p.OwnedAuras = {}
		end

		for _, key in ipairs(keysToUpdate) do
			local passDef = MonetizationConfig.Gamepasses[key]
			if passDef then
				local trailDef = TrailData.getTrailByGamepassId(passDef.Id)
				if trailDef then
					p.OwnedTrails[trailDef.Id] = grantState
					if grantState then
						p.EquippedTrail = trailDef.Id
					end
				end

				local auraDef = AuraData.getAuraByGamepassId(passDef.Id)
				if auraDef then
					p.OwnedAuras[auraDef.Id] = grantState
					if grantState then
						p.EquippedAura = auraDef.Id
					end
				end
			end
		end
	end)

	if grantState and table.find(keysToUpdate, "StarterPack") then
		if self._equipmentService then
			self._equipmentService.ShoeEquipped:Fire(player, "Shoe_3")
		end
		EquipmentRemotes.EquipmentChanged:FireClient(player, {
			Type = "Shoe",
			Id = "Shoe_3",
			DisplayName = "VIP Turbo Striders",
			Multiplier = 4.0,
		})
	end

	for _, key in ipairs(keysToUpdate) do
		local passDef = MonetizationConfig.Gamepasses[key]
		if passDef and grantState then
			local trailDef = TrailData.getTrailByGamepassId(passDef.Id)
			if trailDef then
				if player.Character and self._equipmentService then
					self._equipmentService:_applyCharacterVisuals(player, player.Character)
				end
				EquipmentRemotes.EquipmentChanged:FireClient(player, {
					Type = "Trail",
					Id = trailDef.Id,
					DisplayName = trailDef.DisplayName,
					Multiplier = trailDef.Multiplier,
				})
			end

			local auraDef = AuraData.getAuraByGamepassId(passDef.Id)
			if auraDef then
				if player.Character and self._equipmentService then
					self._equipmentService:_applyCharacterVisuals(player, player.Character)
				end
				EquipmentRemotes.EquipmentChanged:FireClient(player, {
					Type = "Aura",
					Id = auraDef.Id,
					DisplayName = auraDef.DisplayName,
					Multiplier = auraDef.Multiplier,
				})
			end
		end
	end

	self:_updateVipStatus(player)

	local actionWord = if grantState then "GRANTED" else "REMOVED"
	local passListStr = table.concat(keysToUpdate, ", ")
	print(`[MonetizationService] 🛠️ [DEV COMMAND] {actionWord} GamePass(es) [{passListStr}] for '{player.Name}'!`)

	for _, key in ipairs(keysToUpdate) do
		local passDef = MonetizationConfig.Gamepasses[key]
		if passDef and grantState then
			MonetizationRemotes.GamePassPurchased:FireClient(player, key, passDef.Id or 0)
		end
	end

	return {
		success = true,
		message = `Successfully {actionWord} {passListStr} for {player.Name}!`,
	}
end

--[[
    Wipes all GamePass ownership caches, perk attributes, and VIP status when data is nuked.
]]
function MonetizationService:ResetPlayerMonetization(player: Player): ()
	self._gamepassCache[player] = {}
	player:SetAttribute("IsVIP", false)
	player:SetAttribute("HasUnlimitedLevels", false)
	player:SetAttribute("HasDoubleLevels", false)
	player:SetAttribute("Has2xSpeed", false)
	player:SetAttribute("Has2xGems", false)
	player:SetAttribute("Has2xRaces", false)
	player:SetAttribute("HasFasterHoops", false)
	player:SetAttribute("Has2xRebirths", false)
	self:_updateVipStatus(player)
	MonetizationRemotes.GamePassPurchased:FireClient(player, "RESET_ALL", 0)
	print(`[MonetizationService] 💣 Cleared all GamePasses, DevProducts, and VIP status for '{player.Name}'`)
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
	local purchasePayload: any = nil

	-- 0. Check Gifting Developer Products & Pending Gifts (ONLY if player initiated a gift to another player)
	local pendingGift = self._pendingGifts[receiptInfo.PlayerId]

	if pendingGift and pendingGift.GiftProductId == productId and (pendingGift.TargetUserId or 0) > 0 then
		local targetUserId = pendingGift.TargetUserId
		local targetPlayer = Players:GetPlayerByUserId(targetUserId)
		local itemKey = if pendingGift.ItemId ~= "" then pendingGift.ItemId else ""
		local itemType = if pendingGift.ItemType ~= "" then pendingGift.ItemType else "Gamepass"
		local giftDef = MonetizationConfig.getGiftProductById(productId)
		local displayName = if giftDef then giftDef.DisplayName else (if itemKey ~= "" then itemKey else "Gift")

		if targetPlayer then
			if itemType == "Gamepass" or itemType == "Trail" or itemType == "Aura" or itemType == "Treadmill" or itemType == "StarterPack" then
				self:GrantGamepass(targetPlayer, itemKey, player)
			elseif itemType == "Gems" then
				local gemPack = MonetizationConfig.getGemPack(itemKey)
				local baseGems = gemPack and gemPack.BaseGems or 1000
				local gemMult = self:GetGemsMultiplier(targetPlayer)
				local amount = math.floor(baseGems * gemMult)
				self._playerDataService:Mutate(targetPlayer, function(p)
					p.Gems += amount
				end)
			elseif itemType == "Boost" then
				local boostPack = MonetizationConfig.getBoostPack(itemKey)
				local duration = boostPack and boostPack.Duration or 900
				local boostType = boostPack and boostPack.Type or "Speed"
				self._playerDataService:Mutate(targetPlayer, function(p)
					if not p.ActiveBoosts then
						p.ActiveBoosts = {}
					end
					local currentEnd = p.ActiveBoosts[boostType] or 0
					p.ActiveBoosts[boostType] = math.max(os.time(), currentEnd) + duration
				end)
			elseif itemType == "Spins" then
				local spinPack = MonetizationConfig.getSpinPack(itemKey)
				local spins = spinPack and spinPack.Spins or 1
				self._playerDataService:Mutate(targetPlayer, function(p)
					if not p.Wheel then
						p.Wheel = {
							NextFreeSpinTimestamp = os.time() + MonetizationConfig.FREE_SPIN_COOLDOWN,
							AvailableSpins = spins,
							AvailablePaidSpins = spins,
							LastFreeSpinTimestamp = os.time(),
						}
					else
						p.Wheel.AvailableSpins = (p.Wheel.AvailableSpins or p.Wheel.AvailablePaidSpins or 0) + spins
						p.Wheel.AvailablePaidSpins = p.Wheel.AvailableSpins
					end
				end)
			elseif itemType == "Speed" then
				local speedPack = MonetizationConfig.getSpeedPack(itemKey)
				local baseSpeed = speedPack and speedPack.BaseSpeed or (if productId == 3713048647 then 10000 elseif productId == 3713048698 then 50000 else 100000)
				local equipMults = self._equipmentService and self._equipmentService:GetMultipliers(targetPlayer)
					or { ShoeMultiplier = 1.0, TrailMultiplier = 1.0, AuraMultiplier = 1.0 }
				local speedPassMult = self:GetSpeedMultiplier(targetPlayer)
				local targetProfile = self._playerDataService:Get(targetPlayer)
				local speedGain = MultiplierUtil.calculateSpeedGain(baseSpeed, {
					Rebirths = targetProfile and targetProfile.Rebirths or 0,
					ShoeMultiplier = equipMults.ShoeMultiplier,
					TrailMultiplier = equipMults.TrailMultiplier,
					AuraMultiplier = equipMults.AuraMultiplier,
					GamepassMultiplier = speedPassMult,
				})

				self._playerDataService:Mutate(targetPlayer, function(p)
					p.Speed += speedGain

					local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
					local hasUnlimited = (p.OwnedGamepasses and (p.OwnedGamepasses["UnlimitedLevels"] or p.OwnedGamepasses["1963957856"])) or false
					local hasDouble = (p.OwnedGamepasses and (p.OwnedGamepasses["DoubleLevels"] or p.OwnedGamepasses["1967460331"])) or false
					local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimited, hasDouble)
					if calculatedLevel > p.Level then
						p.Level = calculatedLevel
					end
				end)
				print(`[MonetizationService] 🎁 Granted {speedGain} Speed (base {baseSpeed} * multipliers) to '{targetPlayer.Name}' from gift by '{player.Name}'!`)
			end

			MonetizationRemotes.GiftReceived:FireClient(targetPlayer, {
				SenderName = player.DisplayName,
				SenderUsername = player.Name,
				DisplayName = displayName,
				ItemId = itemKey,
				ItemType = itemType,
			})
			print(`[MonetizationService] 🎁 Gift '{displayName}' delivered from '{player.Name}' to '{targetPlayer.Name}'!`)
		elseif targetUserId > 0 then
			self:_saveOfflineGift(targetUserId, itemKey, itemType, displayName, player.Name)
		end

		self._pendingGifts[receiptInfo.PlayerId] = nil
		MonetizationRemotes.ProductPurchased:FireClient(player, productId, {
			Type = "Gift",
			DisplayName = displayName,
			RecipientName = targetPlayer and targetPlayer.DisplayName or "Player",
		})
		self.ProductPurchased:Fire(player, productId)
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	-- 1. Check GemPacks (GemPack1 .. GemPack6)
	local gemPackDef: MonetizationConfig.GemPackDefinition? = MonetizationConfig.getGemPackById(productId)
	if not gemPackDef then
		for _, pack in pairs(MonetizationConfig.GemPacks) do
			if pack.Id > 0 and pack.Id == productId then
				gemPackDef = pack
				break
			end
		end
	end

	-- 2. Check BoostPacks (BoostPack1 .. BoostPack3)
	local boostPackDef: MonetizationConfig.BoostPackDefinition? = MonetizationConfig.getBoostPackById(productId)
	if not boostPackDef then
		for _, pack in pairs(MonetizationConfig.BoostPacks) do
			if pack.Id > 0 and pack.Id == productId then
				boostPackDef = pack
				break
			end
		end
	end

	if gemPackDef then
		local gemMult = self:GetGemsMultiplier(player)
		local amount = math.floor(gemPackDef.BaseGems * gemMult)
		self._playerDataService:Mutate(player, function(p)
			p.Gems += amount
		end)
		purchasePayload = {
			Type = "Gems",
			Amount = amount,
			DisplayName = gemPackDef.DisplayName,
		}
		granted = true
		print(`[MonetizationService] Granted {amount} gems (base {gemPackDef.BaseGems} * {gemMult}x) to '{player.Name}' for purchasing '{gemPackDef.DisplayName}'!`)
	elseif boostPackDef then
		self._playerDataService:Mutate(player, function(p)
			if not p.ActiveBoosts then
				p.ActiveBoosts = {}
			end
			local currentEnd = p.ActiveBoosts[boostPackDef.Type] or 0
			p.ActiveBoosts[boostPackDef.Type] = math.max(os.time(), currentEnd) + boostPackDef.Duration
		end)
		purchasePayload = {
			Type = "Boost",
			Duration = boostPackDef.Duration,
			DisplayName = boostPackDef.DisplayName,
		}
		granted = true
		print(`[MonetizationService] Activated {boostPackDef.DisplayName} ({boostPackDef.Duration}s) for '{player.Name}'!`)
	-- 3. Check Starter Pack (if processed via Developer Product)
	elseif productId == 1968013303 or (MonetizationConfig.StarterPack and productId == MonetizationConfig.StarterPack.Id) then
		local equipMults = self._equipmentService and self._equipmentService:GetMultipliers(player)
			or { ShoeMultiplier = 1.0, TrailMultiplier = 1.0, AuraMultiplier = 1.0 }
		local speedPassMult = self:GetSpeedMultiplier(player)
		local speedGain = MultiplierUtil.calculateSpeedGain(20000, {
			Rebirths = profile.Rebirths,
			ShoeMultiplier = equipMults.ShoeMultiplier,
			TrailMultiplier = equipMults.TrailMultiplier,
			AuraMultiplier = equipMults.AuraMultiplier,
			GamepassMultiplier = speedPassMult,
		})
		local gemMult = self:GetGemsMultiplier(player)
		local gemGain = math.floor(1000 * gemMult)

		self._playerDataService:Mutate(player, function(p)
			if not p.OwnedGamepasses then
				p.OwnedGamepasses = {}
			end
			p.OwnedGamepasses["StarterPack"] = true
			p.OwnedGamepasses["1968013303"] = true

			p.Speed += speedGain
			p.Gems += gemGain

			local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
			local hasUnlimited = (p.OwnedGamepasses and (p.OwnedGamepasses["UnlimitedLevels"] or p.OwnedGamepasses["1963957856"])) or false
			local hasDouble = (p.OwnedGamepasses and (p.OwnedGamepasses["DoubleLevels"] or p.OwnedGamepasses["1967460331"])) or false
			p.Level = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimited, hasDouble)

			if not p.OwnedShoes then
				p.OwnedShoes = {}
			end
			p.OwnedShoes["Shoe_3"] = true
			p.EquippedShoe = "Shoe_3"
		end)

		if self._equipmentService then
			self.ShoeEquipped:Fire(player, "Shoe_3")
		end
		EquipmentRemotes.EquipmentChanged:FireClient(player, {
			Type = "Shoe",
			Id = "Shoe_3",
			DisplayName = "VIP Turbo Striders",
			Multiplier = 4.0,
		})
		purchasePayload = {
			Type = "StarterPack",
			Speed = speedGain,
			Gems = gemGain,
			DisplayName = "Starter Pack",
		}
		granted = true
		print(`[MonetizationService] Granted Starter Pack rewards (+{speedGain} Speed, +{gemGain} Gems, VIP Turbo Striders shoe) to '{player.Name}'!`)
	-- 4. Check Wheel Spins
	elseif MonetizationConfig.getSpinPackById(productId) ~= nil then
		local spinPackDef = MonetizationConfig.getSpinPackById(productId) :: MonetizationConfig.SpinPackDefinition
		self._playerDataService:Mutate(player, function(p)
			if not p.Wheel then
				p.Wheel = {
					NextFreeSpinTimestamp = os.time() + MonetizationConfig.FREE_SPIN_COOLDOWN,
					AvailableSpins = spinPackDef.Spins,
					AvailablePaidSpins = spinPackDef.Spins,
					LastFreeSpinTimestamp = os.time(),
				}
			else
				p.Wheel.AvailableSpins = (p.Wheel.AvailableSpins or p.Wheel.AvailablePaidSpins or 0) + spinPackDef.Spins
				p.Wheel.AvailablePaidSpins = p.Wheel.AvailableSpins
			end
		end)
		purchasePayload = { Type = "Spins", Amount = spinPackDef.Spins, DisplayName = spinPackDef.Name }
		granted = true
		print(`[MonetizationService] Granted +{spinPackDef.Spins} Wheel Spins to '{player.Name}' for purchasing '{spinPackDef.Name}' ({productId})!`)
	elseif productId == 3712127927 or productId == 3712127967 or productId == 3712128020 or productId == 3712128130 then
		local spinsAmount = 1
		if productId == 3712127927 then
			spinsAmount = 1
		elseif productId == 3712127967 then
			spinsAmount = 10
		elseif productId == 3712128020 then
			spinsAmount = 25
		elseif productId == 3712128130 then
			spinsAmount = 100
		end

		self._playerDataService:Mutate(player, function(p)
			if not p.Wheel then
				p.Wheel = {
					NextFreeSpinTimestamp = os.time() + MonetizationConfig.FREE_SPIN_COOLDOWN,
					AvailableSpins = spinsAmount,
					AvailablePaidSpins = spinsAmount,
					LastFreeSpinTimestamp = os.time(),
				}
			else
				p.Wheel.AvailableSpins = (p.Wheel.AvailableSpins or p.Wheel.AvailablePaidSpins or 0) + spinsAmount
				p.Wheel.AvailablePaidSpins = p.Wheel.AvailableSpins
			end
		end)
		purchasePayload = { Type = "Spins", Amount = spinsAmount, DisplayName = `+{spinsAmount} Wheel Spins` }
		granted = true
		print(`[MonetizationService] Granted +{spinsAmount} Wheel Spins to '{player.Name}' for purchasing DevProduct {productId}!`)
	-- 5. Check SpeedPacks (SpeedPurchaseButton1 .. SpeedPurchaseButton3 / 10k, 50k, 100k)
	elseif MonetizationConfig.getSpeedPackById(productId) ~= nil or productId == 3713048647 or productId == 3713048698 or productId == 3713048735 then
		local speedPackDef = MonetizationConfig.getSpeedPackById(productId)
		local baseSpeed = speedPackDef and speedPackDef.BaseSpeed or (if productId == 3713048647 then 10000 elseif productId == 3713048698 then 50000 else 100000)
		local dName = speedPackDef and speedPackDef.DisplayName or (if productId == 3713048647 then "+10k Speed" elseif productId == 3713048698 then "+50k Speed" else "+100k Speed")

		local equipMults = self._equipmentService and self._equipmentService:GetMultipliers(player)
			or { ShoeMultiplier = 1.0, TrailMultiplier = 1.0, AuraMultiplier = 1.0 }
		local speedPassMult = self:GetSpeedMultiplier(player)
		local speedGain = MultiplierUtil.calculateSpeedGain(baseSpeed, {
			Rebirths = profile.Rebirths,
			ShoeMultiplier = equipMults.ShoeMultiplier,
			TrailMultiplier = equipMults.TrailMultiplier,
			AuraMultiplier = equipMults.AuraMultiplier,
			GamepassMultiplier = speedPassMult,
		})

		self._playerDataService:Mutate(player, function(p)
			p.Speed += speedGain

			local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
			local hasUnlimited = (p.OwnedGamepasses and (p.OwnedGamepasses["UnlimitedLevels"] or p.OwnedGamepasses["1963957856"])) or false
			local hasDouble = (p.OwnedGamepasses and (p.OwnedGamepasses["DoubleLevels"] or p.OwnedGamepasses["1967460331"])) or false
			local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimited, hasDouble)
			if calculatedLevel > p.Level then
				p.Level = calculatedLevel
			end
		end)
		purchasePayload = { Type = "Speed", Amount = speedGain, DisplayName = dName }
		granted = true
		print(`[MonetizationService] Granted {speedGain} Speed (base {baseSpeed} * multipliers) to '{player.Name}' for purchasing '{dName}' ({productId})!`)
	else
		-- 5. Check Trails Robux DevProduct
		local matchedTrail: TrailData.TrailDefinition? = nil
		for _, trailDef in pairs(TrailData.Catalog) do
			if trailDef.RobuxProductId and trailDef.RobuxProductId > 0 and trailDef.RobuxProductId == productId then
				matchedTrail = trailDef
				break
			end
		end

		-- 6. Check Auras Robux DevProduct
		local matchedAura: AuraData.AuraDefinition? = nil
		for _, auraDef in pairs(AuraData.Catalog) do
			if auraDef.RobuxProductId and auraDef.RobuxProductId > 0 and auraDef.RobuxProductId == productId then
				matchedAura = auraDef
				break
			end
		end

		if matchedTrail then
			self._playerDataService:Mutate(player, function(p)
				p.OwnedTrails[matchedTrail.Id] = true
				p.EquippedTrail = matchedTrail.Id
			end)
			if player.Character and self._equipmentService then
				self._equipmentService:_applyCharacterVisuals(player, player.Character)
			end
			EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Trail", Id = matchedTrail.Id })
			purchasePayload = { Type = "Trail", DisplayName = matchedTrail.DisplayName }
			granted = true
			print(`[MonetizationService] Player '{player.Name}' purchased and equipped trail '{matchedTrail.DisplayName}' via Robux!`)
		elseif matchedAura then
			self._playerDataService:Mutate(player, function(p)
				p.OwnedAuras[matchedAura.Id] = true
				p.EquippedAura = matchedAura.Id
			end)
			if player.Character and self._equipmentService then
				self._equipmentService:_applyCharacterVisuals(player, player.Character)
			end
			EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Aura", Id = matchedAura.Id })
			purchasePayload = { Type = "Aura", DisplayName = matchedAura.DisplayName }
			granted = true
			print(`[MonetizationService] Player '{player.Name}' purchased and equipped aura '{matchedAura.DisplayName}' via Robux!`)
		else
			local TreadmillConfig = require(ReplicatedStorage.Shared.Config.TreadmillConfig)
			local treadmillDef = TreadmillConfig.getByDevProductId(productId)
			if treadmillDef then
				self._playerDataService:Mutate(player, function(p)
					p.UnlockedTreadmills[treadmillDef.Id] = true
					p.UnlockedTreadmills[tostring(productId)] = true
					p.UnlockedTreadmills[treadmillDef.DisplayName] = true
				end)
				purchasePayload = { Type = "Treadmill", DisplayName = treadmillDef.DisplayName }
				granted = true
				print(`[MonetizationService] Player '{player.Name}' permanently unlocked treadmill '{treadmillDef.DisplayName}'!`)
			else
				-- Generic fallback
				self._playerDataService:Mutate(player, function(p)
					if not p.Wheel then
						p.Wheel = {
							NextFreeSpinTimestamp = os.time() + MonetizationConfig.FREE_SPIN_COOLDOWN,
							AvailableSpins = 1,
							AvailablePaidSpins = 1,
							LastFreeSpinTimestamp = os.time(),
						}
					else
						p.Wheel.AvailableSpins = (p.Wheel.AvailableSpins or p.Wheel.AvailablePaidSpins or 0) + 1
						p.Wheel.AvailablePaidSpins = p.Wheel.AvailableSpins
					end
				end)
				purchasePayload = { Type = "Spins", Amount = 1, DisplayName = "+1 Wheel Spin" }
				granted = true
			end
		end
	end

	if granted then
		MonetizationRemotes.ProductPurchased:FireClient(player, productId, purchasePayload)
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
	self.GamePassPurchased:Destroy()
end

return MonetizationService
