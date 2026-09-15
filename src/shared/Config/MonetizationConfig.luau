--!strict
--[[
    MonetizationConfig.luau
    Configuration for Gamepasses, Developer Products, and Fortune Wheel weighted drop rates.
]]

export type WheelPrize = {
	Id: string,
	DisplayName: string,
	Type: "Gems" | "Speed" | "Trail" | "Aura" | "Rebirth" | "Spins",
	Amount: number,
	ItemId: string?,
	Weight: number, -- Weighted probability
	SlotIndex: number, -- 1 to 6
	Angle: number, -- Center angle in degrees (0, 60, 120, 180, 240, 300)
	PrimaryColor: Color3,
	SecondaryColor: Color3,
	Icon: string,
}

export type GamepassDefinition = {
	Id: number,
	Name: string,
	CardName: string?,
	Multiplier: number?,
	SpeedMultiplier: number?,
	GemsMultiplier: number?,
	RebirthBonus: number?,
	Cooldown: number?,
	Description: string?,
}

export type GemPackDefinition = {
	Id: number,
	CardName: string,
	BaseGems: number,
	DisplayName: string,
}

export type BoostPackDefinition = {
	Id: number,
	CardName: string,
	Type: "Speed",
	Multiplier: number,
	Duration: number, -- Duration in seconds (e.g. 600, 1800, 3600)
	DisplayName: string,
}

export type SpinPackDefinition = {
	Id: number,
	Spins: number,
	Name: string,
	CardName: string,
}

local Gamepasses: { [string]: GamepassDefinition } = {
	-- Standard canonical keys
	DoubleGems = { Id = 1964083852, Name = "2x Gems", CardName = "x2Gems", Multiplier = 2.0, Description = "Doubles all gems earned from rewards, wheels, races, and map orbs!" },
	DoubleLevels = { Id = 1967460331, Name = "2x Levels", CardName = "x2LevelsPass", Multiplier = 2.0, Description = "Doubles level progression speed so you level up 2x faster!" },
	DoubleRaces = { Id = 1966273561, Name = "2x Races", CardName = "x2Races", Multiplier = 2.0, Description = "Grants 2x race wins and doubles podium rewards!" },
	FasterHoops = { Id = 1963435858, Name = "Faster Hoops", CardName = "FasterHoops", Cooldown = 2.5, Description = "Reduces hoop cooldown from 5s down to 2.5s!" },
	DoubleSpeed = { Id = 1962709808, Name = "2x Speed", CardName = "x2SpeedPass", Multiplier = 2.0, Description = "Doubles all speed gained from steps, treadmills, and orbs!" },
	DoubleRebirths = { Id = 1966321575, Name = "2x Rebirths", CardName = "x2Rebirths", RebirthBonus = 2, Description = "Grants +2 Rebirths and +50 Max Levels per rebirth!" },
	UnlimitedLevels = { Id = 1963957856, Name = "Unlimited Levels", CardName = "UnlimitedLevels", Description = "Removes level cap lock so you can level up infinitely!" },

	-- Status passes
	VIP = { Id = 1966507407, Name = "VIP Pass", CardName = "VIP", SpeedMultiplier = 1.5, GemsMultiplier = 1.5, Multiplier = 1.5, Description = "VIP status! Grants 1.5x Speed and 1.5x Gems multipliers permanently!" },
	AutoRebirth = { Id = 0, Name = "Auto Rebirth", CardName = "AutoRebirth" },

	-- Robux VIP Treadmills
	SilverTreadmill = { Id = 1963633819, Name = "Silver Treadmill (VIP)", CardName = "SilverTreadmill" },
	PurpleTreadmill = { Id = 1963225931, Name = "Purple Treadmill (VIP)", CardName = "PlasmaTreadmill" },
	PlasmaTreadmill = { Id = 1963225931, Name = "Plasma Treadmill (VIP)", CardName = "PlasmaTreadmill" },
	GoldenTreadmill = { Id = 1966213565, Name = "Golden Treadmill (VIP)", CardName = "GoldTreadmill" },
	GoldTreadmill = { Id = 1966213565, Name = "Gold Treadmill (VIP)", CardName = "GoldTreadmill" },

	-- Starter Pack
	StarterPack = {
		Id = 1968013303,
		Name = "Starter Pack",
		CardName = "StarterPack",
		BaseSpeed = 20000,
		BaseGems = 1000,
		ShoeId = "Shoe_3",
		Description = "+20,000 Speed, +1,000 Gems, and permanently unlocks VIP Turbo Striders shoe!",
	},

	-- Direct Studio Card Name Aliases for seamless 1:1 lookup
	["x2Gems"] = { Id = 1964083852, Name = "2x Gems", CardName = "x2Gems", Multiplier = 2.0 },
	["x2LevelsPass"] = { Id = 1967460331, Name = "2x Levels", CardName = "x2LevelsPass", Multiplier = 2.0 },
	["x2Races"] = { Id = 1966273561, Name = "2x Races", CardName = "x2Races", Multiplier = 2.0 },
	["x2Rebirths"] = { Id = 1966321575, Name = "2x Rebirths", CardName = "x2Rebirths", RebirthBonus = 2 },
	["x2SpeedPass"] = { Id = 1962709808, Name = "2x Speed", CardName = "x2SpeedPass", Multiplier = 2.0 },
	["StarterPack"] = { Id = 1968013303, Name = "Starter Pack", CardName = "StarterPack", BaseSpeed = 20000, BaseGems = 1000, ShoeId = "Shoe_3" },
}

local GemPacks: { [string]: GemPackDefinition } = {
	GemPack1 = { Id = 3711420900, CardName = "GemPack1", BaseGems = 1000, DisplayName = "1,000 Gems" },
	GemPack2 = { Id = 3711420929, CardName = "GemPack2", BaseGems = 4000, DisplayName = "4,000 Gems" },
	GemPack3 = { Id = 3711420973, CardName = "GemPack3", BaseGems = 30000, DisplayName = "30,000 Gems" },
	GemPack4 = { Id = 3711420989, CardName = "GemPack4", BaseGems = 100000, DisplayName = "100,000 Gems" },
	GemPack5 = { Id = 3711429936, CardName = "GemPack5", BaseGems = 250000, DisplayName = "250,000 Gems" },
	GemPack6 = { Id = 3711429988, CardName = "GemPack6", BaseGems = 500000, DisplayName = "500,000 Gems" },
}

local BoostPacks: { [string]: BoostPackDefinition } = {
	BoostPack1 = { Id = 3711430767, CardName = "BoostPack1", Type = "Speed", Multiplier = 2.0, Duration = 900, DisplayName = "2x Speed (15 Mins)" },
	BoostPack2 = { Id = 3711430821, CardName = "BoostPack2", Type = "Speed", Multiplier = 2.0, Duration = 1800, DisplayName = "2x Speed (30 Mins)" },
	BoostPack3 = { Id = 3711430860, CardName = "BoostPack3", Type = "Speed", Multiplier = 2.0, Duration = 3600, DisplayName = "2x Speed (60 Mins)" },
}

local SpinPacks: { [string]: SpinPackDefinition } = {
	BuySpinButton1 = { Id = 3712127927, Spins = 1, Name = "+1 Wheel Spin", CardName = "BuySpinButton1" },
	BuySpinButton10 = { Id = 3712127967, Spins = 10, Name = "+10 Wheel Spins", CardName = "BuySpinButton10" },
	BuySpinButton25 = { Id = 3712128020, Spins = 25, Name = "+25 Wheel Spins", CardName = "BuySpinButton25" },
	BuySpinButton100 = { Id = 3712128130, Spins = 100, Name = "+100 Wheel Spins", CardName = "BuySpinButton100" },
}

local DeveloperProducts = {
	ExtraSpins_1 = { Id = 3712127927, Spins = 1, Name = "+1 Wheel Spin" },
	ExtraSpins_10 = { Id = 3712127967, Spins = 10, Name = "+10 Wheel Spins" },
	ExtraSpins_25 = { Id = 3712128020, Spins = 25, Name = "+25 Wheel Spins" },
	ExtraSpins_100 = { Id = 3712128130, Spins = 100, Name = "+100 Wheel Spins" },
	BuySpinButton1 = { Id = 3712127927, Spins = 1, Name = "+1 Wheel Spin" },
	BuySpinButton10 = { Id = 3712127967, Spins = 10, Name = "+10 Wheel Spins" },
	BuySpinButton25 = { Id = 3712128020, Spins = 25, Name = "+25 Wheel Spins" },
	BuySpinButton100 = { Id = 3712128130, Spins = 100, Name = "+100 Wheel Spins" },
	GemPack_Small = { Id = 0, Gems = 1000, Name = "1,000 Gems" },
	GemPack_Medium = { Id = 0, Gems = 4000, Name = "4,000 Gems" },
	GemPack_Large = { Id = 0, Gems = 30000, Name = "30,000 Gems" },
}

local WheelPrizes: { WheelPrize } = {
	{
		Id = "rainbow_aura",
		DisplayName = "+RAINBOW AURA",
		Type = "Aura",
		Amount = 1,
		ItemId = "RainbowAura", -- 100x Godly Rainbow Aura
		Weight = 1, -- Ultra Rare (~1%)
		SlotIndex = 1,
		Angle = 0, -- Top / 12 o'clock
		PrimaryColor = Color3.fromRGB(255, 100, 255),
		SecondaryColor = Color3.fromRGB(180, 40, 255),
		Icon = "🌈",
	},
	{
		Id = "speed_5000",
		DisplayName = "+5K SPEED",
		Type = "Speed",
		Amount = 5000,
		Weight = 25, -- Common (25%)
		SlotIndex = 2,
		Angle = 60, -- 2 o'clock
		PrimaryColor = Color3.fromRGB(52, 152, 219),
		SecondaryColor = Color3.fromRGB(41, 128, 185),
		Icon = "🏃",
	},
	{
		Id = "rebirth_1",
		DisplayName = "+1 REBIRTH",
		Type = "Rebirth",
		Amount = 1,
		Weight = 5, -- Rare (5%)
		SlotIndex = 3,
		Angle = 120, -- 4 o'clock
		PrimaryColor = Color3.fromRGB(231, 76, 60),
		SecondaryColor = Color3.fromRGB(192, 57, 43),
		Icon = "🔄",
	},
	{
		Id = "gems_1000",
		DisplayName = "+1K GEMS",
		Type = "Gems",
		Amount = 1000,
		Weight = 30, -- Common (30%)
		SlotIndex = 4,
		Angle = 180, -- 6 o'clock
		PrimaryColor = Color3.fromRGB(41, 182, 246),
		SecondaryColor = Color3.fromRGB(31, 97, 141),
		Icon = "💎",
	},
	{
		Id = "speed_500",
		DisplayName = "+500 SPEED",
		Type = "Speed",
		Amount = 500,
		Weight = 35, -- Common (35%)
		SlotIndex = 5,
		Angle = 240, -- 8 o'clock
		PrimaryColor = Color3.fromRGB(30, 90, 210),
		SecondaryColor = Color3.fromRGB(20, 70, 170),
		Icon = "🏃",
	},
	{
		Id = "gems_35000",
		DisplayName = "+35K GEMS",
		Type = "Gems",
		Amount = 35000,
		Weight = 4, -- Decently Rare (4%)
		SlotIndex = 6,
		Angle = 300, -- 10 o'clock
		PrimaryColor = Color3.fromRGB(241, 196, 15),
		SecondaryColor = Color3.fromRGB(212, 172, 13),
		Icon = "💎",
	},
}

local MonetizationConfig = {
	Gamepasses = Gamepasses,
	GemPacks = GemPacks,
	BoostPacks = BoostPacks,
	SpinPacks = SpinPacks,
	DeveloperProducts = DeveloperProducts,
	WheelPrizes = WheelPrizes,
	StarterPack = {
		Id = 1968013303,
		Name = "Starter Pack",
		CardName = "StarterPack",
		BaseSpeed = 20000,
		BaseGems = 1000,
		ShoeId = "Shoe_3",
		Description = "+20,000 Speed, +1,000 Gems, and permanently unlocks VIP Turbo Striders shoe!",
	},
	FREE_SPIN_COOLDOWN = 12 * 3600, -- 12 hours (43,200 seconds)
}

function MonetizationConfig.getGamepassById(id: number): (string?, GamepassDefinition?)
	for passKey, passDef in pairs(Gamepasses) do
		if passDef.Id == id then
			return passKey, passDef
		end
	end
	return nil, nil
end

function MonetizationConfig.getGamepassByKey(key: string): GamepassDefinition?
	if Gamepasses[key] then
		return Gamepasses[key]
	end
	local keyLower = string.lower(key)
	for passKey, passDef in pairs(Gamepasses) do
		if string.lower(passKey) == keyLower or (passDef.CardName and string.lower(passDef.CardName) == keyLower) then
			return passDef
		end
	end
	return nil
end

function MonetizationConfig.getGemPack(keyOrCardName: string): GemPackDefinition?
	if GemPacks[keyOrCardName] then
		return GemPacks[keyOrCardName]
	end
	local lower = string.lower(keyOrCardName)
	for k, v in pairs(GemPacks) do
		if string.lower(k) == lower or string.lower(v.CardName) == lower then
			return v
		end
	end

	-- Smart number extraction (e.g. "Pack1", "Pack 1", "Gem1", "Diamond 1", "Tier1")
	local numStr = string.match(keyOrCardName, "%d+")
	if numStr then
		local num = tonumber(numStr)
		if num and num >= 1 and num <= 6 then
			return GemPacks[`GemPack{num}`]
		end
	end

	return nil
end

function MonetizationConfig.getBoostPack(keyOrCardName: string): BoostPackDefinition?
	if BoostPacks[keyOrCardName] then
		return BoostPacks[keyOrCardName]
	end
	local lower = string.lower(keyOrCardName)
	for k, v in pairs(BoostPacks) do
		if string.lower(k) == lower or string.lower(v.CardName) == lower then
			return v
		end
	end

	-- Smart number extraction (e.g. "Pack1", "Pack 1", "Boost1", "SpeedBoost 1")
	local numStr = string.match(keyOrCardName, "%d+")
	if numStr then
		local num = tonumber(numStr)
		if num and num >= 1 and num <= 3 then
			return BoostPacks[`BoostPack{num}`]
		end
	end

	return nil
end

function MonetizationConfig.getSpinPack(keyOrCardName: string): SpinPackDefinition?
	if SpinPacks[keyOrCardName] then
		return SpinPacks[keyOrCardName]
	end
	local lower = string.lower(keyOrCardName)
	for k, v in pairs(SpinPacks) do
		if string.lower(k) == lower or (v.CardName and string.lower(v.CardName) == lower) then
			return v
		end
	end

	-- Smart number extraction (e.g. "Spin1", "1", "10", "Spin 25", "BuySpinButton100")
	local numStr = string.match(keyOrCardName, "%d+")
	if numStr then
		local num = tonumber(numStr)
		if num then
			for _, v in pairs(SpinPacks) do
				if v.Spins == num then
					return v
				end
			end
		end
	end

	return nil
end

function MonetizationConfig.getSpinPackById(id: number): SpinPackDefinition?
	for _, v in pairs(SpinPacks) do
		if v.Id == id then
			return v
		end
	end
	return nil
end

return MonetizationConfig
