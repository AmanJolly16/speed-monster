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

export type SpeedPackDefinition = {
	Id: number,
	CardName: string,
	BaseSpeed: number,
	DisplayName: string,
}

export type GiftProductDefinition = {
	Id: number,
	Name: string,
	CardName: string?,
	ItemType: "Gamepass" | "Trail" | "Aura" | "Treadmill" | "StarterPack" | "Gems" | "Boost" | "Spins" | "Speed",
	ItemId: string,
	DisplayName: string,
}

export type PurchaseTargetInfo = {
	ItemType: "Gamepass" | "Trail" | "Aura" | "Treadmill" | "StarterPack" | "Gems" | "Boost" | "Spins" | "Speed",
	ItemId: string,
	DisplayName: string,
	SelfPurchaseType: "Gamepass" | "Product",
	SelfAssetId: number,
	GiftProductId: number,
}

local Gamepasses: { [string]: GamepassDefinition } = {
	-- Standard canonical keys
	DoubleGems = { Id = 1964083852, Name = "x2 Gems", CardName = "x2Gems", Multiplier = 2.0, Description = "Doubles all gems earned from rewards, wheels, races, and map orbs!" },
	DoubleLevels = { Id = 1967460331, Name = "x2 Levels", CardName = "x2LevelsPass", Multiplier = 2.0, Description = "Doubles level progression speed so you level up 2x faster!" },
	DoubleRaces = { Id = 1966273561, Name = "x2 Races", CardName = "x2Races", Multiplier = 2.0, Description = "Grants 2x race wins and doubles podium rewards!" },
	FasterHoops = { Id = 1963435858, Name = "Faster Hoops", CardName = "FasterHoops", Cooldown = 2.5, Description = "Reduces hoop cooldown from 5s down to 2.5s!" },
	DoubleSpeed = { Id = 1962709808, Name = "x2 Speed", CardName = "x2SpeedPass", Multiplier = 2.0, Description = "Doubles all speed gained from steps, treadmills, and orbs!" },
	DoubleRebirths = { Id = 1966321575, Name = "x2 Rebirths", CardName = "x2Rebirths", RebirthBonus = 2, Description = "Grants +2 Rebirths and +50 Max Levels per rebirth!" },
	UnlimitedLevels = { Id = 1963957856, Name = "Unlimited Levels", CardName = "UnlimitedLevels", Description = "Removes level cap lock so you can level up infinitely!" },

	-- Status passes
	VIP = { Id = 1966507407, Name = "VIP Pass", CardName = "VIP", SpeedMultiplier = 1.5, GemsMultiplier = 1.5, Multiplier = 1.5, Description = "VIP status! Grants 1.5x Speed and 1.5x Gems multipliers permanently!" },
	AutoRebirth = { Id = 0, Name = "Auto Rebirth", CardName = "AutoRebirth" },

	-- Robux VIP Treadmills
	SilverTreadmill = { Id = 1963633819, Name = "Silver Treadmill", CardName = "SilverTreadmill" },
	PurpleTreadmill = { Id = 1963225931, Name = "Purple Treadmill", CardName = "PlasmaTreadmill" },
	PlasmaTreadmill = { Id = 1963225931, Name = "Plasma Treadmill", CardName = "PlasmaTreadmill" },
	GoldenTreadmill = { Id = 1966213565, Name = "Golden Treadmill", CardName = "GoldTreadmill" },
	GoldTreadmill = { Id = 1966213565, Name = "Gold Treadmill", CardName = "GoldTreadmill" },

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

	-- Trail Gamepasses
	GreenTrail = { Id = 1982120328, Name = "Green Trail", CardName = "GreenT", Multiplier = 2.0, Description = "Emerald green trail granting x2 Speed Multiplier." },
	BlueTrail = { Id = 1981454331, Name = "Blue Trail", CardName = "BlueT", Multiplier = 3.0, Description = "Radiant ocean blue trail granting x3 Speed Multiplier." },
	RedTrail = { Id = 1982666318, Name = "Red Trail", CardName = "RedT", Multiplier = 5.0, Description = "Blazing crimson trail granting x5 Speed Multiplier." },
	BlackTrail = { Id = 1981208327, Name = "Black Trail", CardName = "BlackT", Multiplier = 8.0, Description = "Dense shadow jet-black trail granting x8 Speed Multiplier." },
	PurpleTrail = { Id = 1982990327, Name = "Purple Trail", CardName = "PurpleT", Multiplier = 12.0, Description = "Cosmic void purple trail granting x12 Speed Multiplier." },
	YellowTrail = { Id = 1982042327, Name = "Yellow Trail", CardName = "YellowT", Multiplier = 20.0, Description = "OP Golden yellow trail granting x20 Speed Multiplier." },
	RainbowTrail = { Id = 1981658323, Name = "Rainbow Trail", CardName = "RainbowT", Multiplier = 25.0, Description = "Legendary prismatic rainbow trail granting x25 Speed Multiplier." },

	-- Aura Gamepasses
	GreenAura = { Id = 1981154331, Name = "Green Aura", CardName = "GreenA", Multiplier = 2.0, Description = "Emerald green aura granting x2 Speed Multiplier." },
	BlueAura = { Id = 1983014319, Name = "Blue Aura", CardName = "BlueA", Multiplier = 3.0, Description = "Radiant ocean blue aura granting x3 Speed Multiplier." },
	RedAura = { Id = 1982222326, Name = "Red Aura", CardName = "RedA", Multiplier = 5.0, Description = "Blazing crimson red aura granting x5 Speed Multiplier." },
	BlackAura = { Id = 1984442325, Name = "Black Aura", CardName = "BlackA", Multiplier = 8.0, Description = "Dense shadow jet-black aura granting x8 Speed Multiplier." },
	PurpleAura = { Id = 1982354328, Name = "Purple Aura", CardName = "PurpleA", Multiplier = 12.0, Description = "Cosmic void purple aura granting x12 Speed Multiplier." },
	YellowAura = { Id = 1982678333, Name = "Yellow Aura", CardName = "YellowA", Multiplier = 20.0, Description = "OP Radiant golden yellow aura granting x20 Speed Multiplier." },
	PinkAura = { Id = 1981826329, Name = "Pink Aura", CardName = "PinkA", Multiplier = 25.0, Description = "Vibrant neon pink aura granting x25 Speed Multiplier." },
	RainbowAura = { Id = 1981748325, Name = "Rainbow Aura", CardName = "RainbowA", Multiplier = 100.0, Description = "Exclusive Godly Rainbow Aura granting x100 Speed Multiplier!" },

	-- Direct Studio Card Name Aliases for seamless 1:1 lookup
	["x2Gems"] = { Id = 1964083852, Name = "x2 Gems", CardName = "x2Gems", Multiplier = 2.0 },
	["x2LevelsPass"] = { Id = 1967460331, Name = "x2 Levels", CardName = "x2LevelsPass", Multiplier = 2.0 },
	["x2Races"] = { Id = 1966273561, Name = "x2 Races", CardName = "x2Races", Multiplier = 2.0 },
	["x2Rebirths"] = { Id = 1966321575, Name = "x2 Rebirths", CardName = "x2Rebirths", RebirthBonus = 2 },
	["x2SpeedPass"] = { Id = 1962709808, Name = "x2 Speed", CardName = "x2SpeedPass", Multiplier = 2.0 },
	["StarterPack"] = { Id = 1968013303, Name = "Starter Pack", CardName = "StarterPack", BaseSpeed = 20000, BaseGems = 1000, ShoeId = "Shoe_3" },
	["GreenT"] = { Id = 1982120328, Name = "Green Trail", CardName = "GreenT", Multiplier = 2.0 },
	["BlueT"] = { Id = 1981454331, Name = "Blue Trail", CardName = "BlueT", Multiplier = 3.0 },
	["RedT"] = { Id = 1982666318, Name = "Red Trail", CardName = "RedT", Multiplier = 5.0 },
	["BlackT"] = { Id = 1981208327, Name = "Black Trail", CardName = "BlackT", Multiplier = 8.0 },
	["PurpleT"] = { Id = 1982990327, Name = "Purple Trail", CardName = "PurpleT", Multiplier = 12.0 },
	["YellowT"] = { Id = 1982042327, Name = "Yellow Trail", CardName = "YellowT", Multiplier = 20.0 },
	["RainbowT"] = { Id = 1981658323, Name = "Rainbow Trail", CardName = "RainbowT", Multiplier = 25.0 },
	["GreenA"] = { Id = 1981154331, Name = "Green Aura", CardName = "GreenA", Multiplier = 2.0 },
	["BlueA"] = { Id = 1983014319, Name = "Blue Aura", CardName = "BlueA", Multiplier = 3.0 },
	["RedA"] = { Id = 1982222326, Name = "Red Aura", CardName = "RedA", Multiplier = 5.0 },
	["BlackA"] = { Id = 1984442325, Name = "Black Aura", CardName = "BlackA", Multiplier = 8.0 },
	["PurpleA"] = { Id = 1982354328, Name = "Purple Aura", CardName = "PurpleA", Multiplier = 12.0 },
	["YellowA"] = { Id = 1982678333, Name = "Yellow Aura", CardName = "YellowA", Multiplier = 20.0 },
	["PinkA"] = { Id = 1981826329, Name = "Pink Aura", CardName = "PinkA", Multiplier = 25.0 },
	["RainbowA"] = { Id = 1981748325, Name = "Rainbow Aura", CardName = "RainbowA", Multiplier = 100.0 },
}

local GemPacks: { [string]: GemPackDefinition } = {
	GemPack1 = { Id = 3711420900, CardName = "GemPack1", BaseGems = 1000, DisplayName = "1k Gems" },
	GemPack2 = { Id = 3711420929, CardName = "GemPack2", BaseGems = 4000, DisplayName = "4k Gems" },
	GemPack3 = { Id = 3711420973, CardName = "GemPack3", BaseGems = 30000, DisplayName = "30k Gems" },
	GemPack4 = { Id = 3711420989, CardName = "GemPack4", BaseGems = 100000, DisplayName = "100k Gems" },
	GemPack5 = { Id = 3711429936, CardName = "GemPack5", BaseGems = 250000, DisplayName = "250k Gems" },
	GemPack6 = { Id = 3711429988, CardName = "GemPack6", BaseGems = 500000, DisplayName = "500k Gems" },
}

local BoostPacks: { [string]: BoostPackDefinition } = {
	BoostPack1 = { Id = 3711430767, CardName = "BoostPack1", Type = "Speed", Multiplier = 2.0, Duration = 900, DisplayName = "x2 Speed (15 Mins)" },
	BoostPack2 = { Id = 3711430821, CardName = "BoostPack2", Type = "Speed", Multiplier = 2.0, Duration = 1800, DisplayName = "x2 Speed (30 Mins)" },
	BoostPack3 = { Id = 3711430860, CardName = "BoostPack3", Type = "Speed", Multiplier = 2.0, Duration = 3600, DisplayName = "x2 Speed (60 Mins)" },
}

local SpinPacks: { [string]: SpinPackDefinition } = {
	BuySpinButton1 = { Id = 3712127927, Spins = 1, Name = "+1 Wheel Spin", CardName = "BuySpinButton1" },
	BuySpinButton10 = { Id = 3712127967, Spins = 10, Name = "+10 Wheel Spins", CardName = "BuySpinButton10" },
	BuySpinButton25 = { Id = 3712128020, Spins = 25, Name = "+25 Wheel Spins", CardName = "BuySpinButton25" },
	BuySpinButton100 = { Id = 3712128130, Spins = 100, Name = "+100 Wheel Spins", CardName = "BuySpinButton100" },
}

local SpeedPacks: { [string]: SpeedPackDefinition } = {
	SpeedPurchaseButton1 = { Id = 3713048647, CardName = "SpeedPurchaseButton1", BaseSpeed = 10000, DisplayName = "+10k Speed" },
	SpeedPurchaseButton2 = { Id = 3713048698, CardName = "SpeedPurchaseButton2", BaseSpeed = 50000, DisplayName = "+50k Speed" },
	SpeedPurchaseButton3 = { Id = 3713048735, CardName = "SpeedPurchaseButton3", BaseSpeed = 100000, DisplayName = "+100k Speed" },
	SpeedPack1 = { Id = 3713048647, CardName = "SpeedPurchaseButton1", BaseSpeed = 10000, DisplayName = "+10k Speed" },
	SpeedPack2 = { Id = 3713048698, CardName = "SpeedPurchaseButton2", BaseSpeed = 50000, DisplayName = "+50k Speed" },
	SpeedPack3 = { Id = 3713048735, CardName = "SpeedPurchaseButton3", BaseSpeed = 100000, DisplayName = "+100k Speed" },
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
	GemPack_Small = { Id = 0, Gems = 1000, Name = "1k Gems" },
	GemPack_Medium = { Id = 0, Gems = 4000, Name = "4k Gems" },
	GemPack_Large = { Id = 0, Gems = 30000, Name = "30k Gems" },
}

local WheelPrizes: { WheelPrize } = {
	{
		Id = "rainbow_aura",
		DisplayName = "+RAINBOW AURA",
		Type = "Aura",
		Amount = 1,
		ItemId = "RainbowAura", -- 100x Godly Rainbow Aura
		Weight = 1, -- Ultra Rare (0.1%)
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
		Weight = 169, -- Uncommon (16.9%)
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
		Weight = 20, -- Rare (2.0%)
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
		Weight = 300, -- Common (30.0%)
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
		Weight = 500, -- Common (50.0%)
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
		Weight = 10, -- Rare (1.0%)
		SlotIndex = 6,
		Angle = 300, -- 10 o'clock
		PrimaryColor = Color3.fromRGB(241, 196, 15),
		SecondaryColor = Color3.fromRGB(212, 172, 13),
		Icon = "💎",
	},
}

local GiftProducts: { [string]: GiftProductDefinition } = {
	-- Gamepasses
	FasterHoops = { Id = 3712999767, Name = "Faster Hoops", ItemType = "Gamepass", ItemId = "FasterHoops", DisplayName = "Faster Hoops" },
	DoubleSpeed = { Id = 3712999584, Name = "x2 Speed", ItemType = "Gamepass", ItemId = "DoubleSpeed", DisplayName = "x2 Speed" },
	x2SpeedPass = { Id = 3712999584, Name = "x2 Speed", ItemType = "Gamepass", ItemId = "DoubleSpeed", DisplayName = "x2 Speed" },
	DoubleRebirths = { Id = 3712999494, Name = "x2 Rebirths", ItemType = "Gamepass", ItemId = "DoubleRebirths", DisplayName = "x2 Rebirths" },
	x2Rebirths = { Id = 3712999494, Name = "x2 Rebirths", ItemType = "Gamepass", ItemId = "DoubleRebirths", DisplayName = "x2 Rebirths" },
	UnlimitedLevels = { Id = 3712999443, Name = "Unlimited Levels", ItemType = "Gamepass", ItemId = "UnlimitedLevels", DisplayName = "Unlimited Levels" },
	DoubleGems = { Id = 3712999667, Name = "x2 Gems", ItemType = "Gamepass", ItemId = "DoubleGems", DisplayName = "x2 Gems" },
	x2Gems = { Id = 3712999667, Name = "x2 Gems", ItemType = "Gamepass", ItemId = "DoubleGems", DisplayName = "x2 Gems" },
	DoubleLevels = { Id = 3712999550, Name = "x2 Levels", ItemType = "Gamepass", ItemId = "DoubleLevels", DisplayName = "x2 Levels" },
	x2LevelsPass = { Id = 3712999550, Name = "x2 Levels", ItemType = "Gamepass", ItemId = "DoubleLevels", DisplayName = "x2 Levels" },
	DoubleRaces = { Id = 3712999707, Name = "x2 Races", ItemType = "Gamepass", ItemId = "DoubleRaces", DisplayName = "x2 Races" },
	x2Races = { Id = 3712999707, Name = "x2 Races", ItemType = "Gamepass", ItemId = "DoubleRaces", DisplayName = "x2 Races" },
	VIP = { Id = 3712999817, Name = "VIP Pass", ItemType = "Gamepass", ItemId = "VIP", DisplayName = "VIP Pass" },

	-- Treadmills
	SilverTreadmill = { Id = 3712999879, Name = "Silver Treadmill", ItemType = "Treadmill", ItemId = "SilverTreadmill", DisplayName = "Silver Treadmill" },
	PlasmaTreadmill = { Id = 3712999947, Name = "Plasma Treadmill", ItemType = "Treadmill", ItemId = "PlasmaTreadmill", DisplayName = "Plasma Treadmill" },
	PurpleTreadmill = { Id = 3712999947, Name = "Purple Treadmill", ItemType = "Treadmill", ItemId = "PlasmaTreadmill", DisplayName = "Purple Treadmill" },
	GoldTreadmill = { Id = 3712999972, Name = "Gold Treadmill", ItemType = "Treadmill", ItemId = "GoldTreadmill", DisplayName = "Gold Treadmill" },
	GoldenTreadmill = { Id = 3712999972, Name = "Golden Treadmill", ItemType = "Treadmill", ItemId = "GoldTreadmill", DisplayName = "Gold Treadmill" },

	-- Starter Pack
	StarterPack = { Id = 3713000568, Name = "Starter Pack", ItemType = "StarterPack", ItemId = "StarterPack", DisplayName = "Starter Pack" },

	-- Auras
	GreenAura = { Id = 3713005731, Name = "Green Aura", ItemType = "Aura", ItemId = "GreenAura", DisplayName = "Green Aura" },
	GreenA = { Id = 3713005731, Name = "Green Aura", ItemType = "Aura", ItemId = "GreenAura", DisplayName = "Green Aura" },
	BlueAura = { Id = 3713005763, Name = "Blue Aura", ItemType = "Aura", ItemId = "BlueAura", DisplayName = "Blue Aura" },
	BlueA = { Id = 3713005763, Name = "Blue Aura", ItemType = "Aura", ItemId = "BlueAura", DisplayName = "Blue Aura" },
	RedAura = { Id = 3713005785, Name = "Red Aura", ItemType = "Aura", ItemId = "RedAura", DisplayName = "Red Aura" },
	RedA = { Id = 3713005785, Name = "Red Aura", ItemType = "Aura", ItemId = "RedAura", DisplayName = "Red Aura" },
	BlackAura = { Id = 3713005815, Name = "Black Aura", ItemType = "Aura", ItemId = "BlackAura", DisplayName = "Black Aura" },
	BlackA = { Id = 3713005815, Name = "Black Aura", ItemType = "Aura", ItemId = "BlackAura", DisplayName = "Black Aura" },
	PurpleAura = { Id = 3713005884, Name = "Purple Aura", ItemType = "Aura", ItemId = "PurpleAura", DisplayName = "Purple Aura" },
	PurpleA = { Id = 3713005884, Name = "Purple Aura", ItemType = "Aura", ItemId = "PurpleAura", DisplayName = "Purple Aura" },
	YellowAura = { Id = 3713005859, Name = "Yellow Aura", ItemType = "Aura", ItemId = "YellowAura", DisplayName = "Yellow Aura" },
	YellowA = { Id = 3713005859, Name = "Yellow Aura", ItemType = "Aura", ItemId = "YellowAura", DisplayName = "Yellow Aura" },
	PinkAura = { Id = 3713005884, Name = "Pink Aura", ItemType = "Aura", ItemId = "PinkAura", DisplayName = "Pink Aura" },
	PinkA = { Id = 3713005884, Name = "Pink Aura", ItemType = "Aura", ItemId = "PinkAura", DisplayName = "Pink Aura" },
	RainbowAura = { Id = 3713005918, Name = "Rainbow Aura", ItemType = "Aura", ItemId = "RainbowAura", DisplayName = "Rainbow Aura" },
	RainbowA = { Id = 3713005918, Name = "Rainbow Aura", ItemType = "Aura", ItemId = "RainbowAura", DisplayName = "Rainbow Aura" },

	-- Trails
	GreenTrail = { Id = 3713006911, Name = "Green Trail", ItemType = "Trail", ItemId = "GreenTrail", DisplayName = "Green Trail" },
	GreenT = { Id = 3713006911, Name = "Green Trail", ItemType = "Trail", ItemId = "GreenTrail", DisplayName = "Green Trail" },
	BlueTrail = { Id = 3713006929, Name = "Blue Trail", ItemType = "Trail", ItemId = "BlueTrail", DisplayName = "Blue Trail" },
	BlueT = { Id = 3713006929, Name = "Blue Trail", ItemType = "Trail", ItemId = "BlueTrail", DisplayName = "Blue Trail" },
	RedTrail = { Id = 3713006943, Name = "Red Trail", ItemType = "Trail", ItemId = "RedTrail", DisplayName = "Red Trail" },
	RedT = { Id = 3713006943, Name = "Red Trail", ItemType = "Trail", ItemId = "RedTrail", DisplayName = "Red Trail" },
	BlackTrail = { Id = 3713006963, Name = "Black Trail", ItemType = "Trail", ItemId = "BlackTrail", DisplayName = "Black Trail" },
	BlackT = { Id = 3713006963, Name = "Black Trail", ItemType = "Trail", ItemId = "BlackTrail", DisplayName = "Black Trail" },
	PurpleTrail = { Id = 3713006983, Name = "Purple Trail", ItemType = "Trail", ItemId = "PurpleTrail", DisplayName = "Purple Trail" },
	PurpleT = { Id = 3713006983, Name = "Purple Trail", ItemType = "Trail", ItemId = "PurpleTrail", DisplayName = "Purple Trail" },
	YellowTrail = { Id = 3713007005, Name = "Yellow Trail", ItemType = "Trail", ItemId = "YellowTrail", DisplayName = "Yellow Trail" },
	YellowT = { Id = 3713007005, Name = "Yellow Trail", ItemType = "Trail", ItemId = "YellowTrail", DisplayName = "Yellow Trail" },
	RainbowTrail = { Id = 3713007023, Name = "Rainbow Trail", ItemType = "Trail", ItemId = "RainbowTrail", DisplayName = "Rainbow Trail" },
	RainbowT = { Id = 3713007023, Name = "Rainbow Trail", ItemType = "Trail", ItemId = "RainbowTrail", DisplayName = "Rainbow Trail" },
	-- Speed Purchases
	SpeedPurchaseButton1 = { Id = 3713048647, Name = "+10k Speed", ItemType = "Speed", ItemId = "SpeedPurchaseButton1", DisplayName = "+10k Speed" },
	SpeedPurchaseButton2 = { Id = 3713048698, Name = "+50k Speed", ItemType = "Speed", ItemId = "SpeedPurchaseButton2", DisplayName = "+50k Speed" },
	SpeedPurchaseButton3 = { Id = 3713048735, Name = "+100k Speed", ItemType = "Speed", ItemId = "SpeedPurchaseButton3", DisplayName = "+100k Speed" },
	SpeedPack1 = { Id = 3713048647, Name = "+10k Speed", ItemType = "Speed", ItemId = "SpeedPurchaseButton1", DisplayName = "+10k Speed" },
	SpeedPack2 = { Id = 3713048698, Name = "+50k Speed", ItemType = "Speed", ItemId = "SpeedPurchaseButton2", DisplayName = "+50k Speed" },
	SpeedPack3 = { Id = 3713048735, Name = "+100k Speed", ItemType = "Speed", ItemId = "SpeedPurchaseButton3", DisplayName = "+100k Speed" },
}

local MonetizationConfig = {
	Gamepasses = Gamepasses,
	GemPacks = GemPacks,
	BoostPacks = BoostPacks,
	SpinPacks = SpinPacks,
	SpeedPacks = SpeedPacks,
	DeveloperProducts = DeveloperProducts,
	GiftProducts = GiftProducts,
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

	-- Smart number extraction (ONLY if key explicitly contains 'gempack' or ('gem'/'diamond' and 'pack'/'tier'))
	if (string.find(lower, "gem") or string.find(lower, "diamond")) and (string.find(lower, "pack") or string.find(lower, "tier")) then
		local numStr = string.match(keyOrCardName, "%d+")
		if numStr then
			local num = tonumber(numStr)
			if num and num >= 1 and num <= 6 then
				return GemPacks[`GemPack{num}`]
			end
		end
	end

	return nil
end

function MonetizationConfig.getGemPackById(id: number): GemPackDefinition?
	for _, v in pairs(GemPacks) do
		if v.Id == id then
			return v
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

	-- Smart number extraction (ONLY if key explicitly contains 'boostpack' or ('boost'/'potion' and 'pack'/'tier'))
	if (string.find(lower, "boost") or string.find(lower, "potion")) and (string.find(lower, "pack") or string.find(lower, "tier")) then
		local numStr = string.match(keyOrCardName, "%d+")
		if numStr then
			local num = tonumber(numStr)
			if num and num >= 1 and num <= 3 then
				return BoostPacks[`BoostPack{num}`]
			end
		end
	end

	return nil
end

function MonetizationConfig.getBoostPackById(id: number): BoostPackDefinition?
	for _, v in pairs(BoostPacks) do
		if v.Id == id then
			return v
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

	-- Smart number extraction (ONLY if key explicitly contains 'buyspin' or ('spin' and 'button'/'pack'))
	if string.find(lower, "spin") and (string.find(lower, "button") or string.find(lower, "pack") or string.find(lower, "buy")) then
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

function MonetizationConfig.getSpeedPack(keyOrCardName: string): SpeedPackDefinition?
	if SpeedPacks[keyOrCardName] then
		return SpeedPacks[keyOrCardName]
	end
	local lower = string.lower(keyOrCardName)
	for k, v in pairs(SpeedPacks) do
		if string.lower(k) == lower or (v.CardName and string.lower(v.CardName) == lower) then
			return v
		end
	end

	-- Smart number extraction (ONLY if key explicitly contains 'speedpurchase' or ('speed' and 'purchase'/'pack'))
	if (string.find(lower, "speedpurchase") or string.find(lower, "speedpack") or (string.find(lower, "speed") and string.find(lower, "button"))) then
		local numStr = string.match(keyOrCardName, "%d+")
		if numStr then
			local num = tonumber(numStr)
			if num and num >= 1 and num <= 3 then
				return SpeedPacks[`SpeedPurchaseButton{num}`]
			elseif num == 10 or num == 10000 then
				return SpeedPacks["SpeedPurchaseButton1"]
			elseif num == 50 or num == 50000 then
				return SpeedPacks["SpeedPurchaseButton2"]
			elseif num == 100 or num == 100000 then
				return SpeedPacks["SpeedPurchaseButton3"]
			end
		end
	end

	return nil
end

function MonetizationConfig.getSpeedPackById(id: number): SpeedPackDefinition?
	for _, v in pairs(SpeedPacks) do
		if v.Id == id then
			return v
		end
	end
	return nil
end

function MonetizationConfig.getGiftProduct(key: string): GiftProductDefinition?
	if GiftProducts[key] then
		return GiftProducts[key]
	end
	local lower = string.lower(key)
	for k, v in pairs(GiftProducts) do
		if string.lower(k) == lower or (v.CardName and string.lower(v.CardName) == lower) then
			return v
		end
	end
	return nil
end

function MonetizationConfig.getGiftProductById(id: number): GiftProductDefinition?
	for _, v in pairs(GiftProducts) do
		if v.Id == id then
			return v
		end
	end
	return nil
end

--[[
    Resolves any item key or ID into unified PurchaseTargetInfo
    containing both Self-purchase parameters and Gifting Developer Product parameters.
]]
function MonetizationConfig.resolvePurchaseInfo(keyOrId: string | number, categoryHint: string?): PurchaseTargetInfo?
	local keyStr = tostring(keyOrId)
	local num = tonumber(keyOrId)

	-- 1. Check GiftProducts by key or alias directly
	local giftDef = MonetizationConfig.getGiftProduct(keyStr)

	-- 2. Check Gamepasses
	local passDef = MonetizationConfig.getGamepassByKey(keyStr)
	if not passDef and num then
		local _, found = MonetizationConfig.getGamepassById(num)
		passDef = found
	end

	if passDef then
		local selfId = passDef.Id or 0
		local giftId = giftDef and giftDef.Id or selfId
		local itemType: any = "Gamepass"
		if string.find(passDef.Name, "Treadmill") or string.find(keyStr, "Treadmill") then
			itemType = "Treadmill"
		elseif keyStr == "StarterPack" or selfId == 1968013303 then
			itemType = "StarterPack"
		end
		return {
			ItemType = itemType,
			ItemId = passDef.CardName or keyStr,
			DisplayName = passDef.Name,
			SelfPurchaseType = "Gamepass",
			SelfAssetId = selfId,
			GiftProductId = giftId,
		}
	end

	-- 3. Check Trails
	local TrailData = require(script.Parent.TrailData)
	local trailDef = TrailData.getTrail(keyStr)
	if not trailDef and num then
		trailDef = TrailData.getTrailByGamepassId(num)
	end
	if trailDef and (trailDef.GamepassId or trailDef.RobuxProductId) then
		local selfId = trailDef.GamepassId or trailDef.RobuxProductId or 0
		local giftId = giftDef and giftDef.Id or selfId
		return {
			ItemType = "Trail",
			ItemId = trailDef.Id,
			DisplayName = trailDef.DisplayName,
			SelfPurchaseType = "Gamepass",
			SelfAssetId = selfId,
			GiftProductId = giftId,
		}
	end

	-- 4. Check Auras
	local AuraData = require(script.Parent.AuraData)
	local auraDef = AuraData.getAura(keyStr)
	if not auraDef and num then
		auraDef = AuraData.getAuraByGamepassId(num)
	end
	if auraDef and (auraDef.GamepassId or auraDef.RobuxProductId) then
		local selfId = auraDef.GamepassId or auraDef.RobuxProductId or 0
		local giftId = giftDef and giftDef.Id or selfId
		return {
			ItemType = "Aura",
			ItemId = auraDef.Id,
			DisplayName = auraDef.DisplayName,
			SelfPurchaseType = "Gamepass",
			SelfAssetId = selfId,
			GiftProductId = giftId,
		}
	end

	-- 5. Check Treadmills
	local TreadmillConfig = require(script.Parent.TreadmillConfig)
	local treadmillDef = TreadmillConfig.getTreadmillConfig(keyStr)
	if (not treadmillDef or not treadmillDef.IsRobux) and num then
		treadmillDef = TreadmillConfig.getByDevProductId(num)
	end
	if treadmillDef and treadmillDef.IsRobux and treadmillDef.DevProductId > 0 then
		local giftId = giftDef and giftDef.Id or treadmillDef.DevProductId
		return {
			ItemType = "Treadmill",
			ItemId = treadmillDef.Id,
			DisplayName = treadmillDef.DisplayName,
			SelfPurchaseType = "Gamepass",
			SelfAssetId = treadmillDef.DevProductId,
			GiftProductId = giftId,
		}
	end

	-- 6. Check GemPacks
	local gemPack = MonetizationConfig.getGemPack(keyStr)
	if gemPack then
		return {
			ItemType = "Gems",
			ItemId = gemPack.CardName,
			DisplayName = gemPack.DisplayName,
			SelfPurchaseType = "Product",
			SelfAssetId = gemPack.Id,
			GiftProductId = gemPack.Id,
		}
	end

	-- 6. Check BoostPacks
	local boostPack = MonetizationConfig.getBoostPack(keyStr)
	if boostPack then
		return {
			ItemType = "Boost",
			ItemId = boostPack.CardName,
			DisplayName = boostPack.DisplayName,
			SelfPurchaseType = "Product",
			SelfAssetId = boostPack.Id,
			GiftProductId = boostPack.Id,
		}
	end

	-- 7. Check SpinPacks
	local spinPack = MonetizationConfig.getSpinPack(keyStr)
	if not spinPack and num then
		spinPack = MonetizationConfig.getSpinPackById(num)
	end
	if spinPack then
		return {
			ItemType = "Spins",
			ItemId = spinPack.CardName,
			DisplayName = spinPack.Name,
			SelfPurchaseType = "Product",
			SelfAssetId = spinPack.Id,
			GiftProductId = spinPack.Id,
		}
	end

	-- 8. Check SpeedPacks
	local speedPack = MonetizationConfig.getSpeedPack(keyStr)
	if not speedPack and num then
		speedPack = MonetizationConfig.getSpeedPackById(num)
	end
	if speedPack then
		return {
			ItemType = "Speed",
			ItemId = speedPack.CardName,
			DisplayName = speedPack.DisplayName,
			SelfPurchaseType = "Product",
			SelfAssetId = speedPack.Id,
			GiftProductId = speedPack.Id,
		}
	end

	-- 9. Fallback to GiftDef if available
	if giftDef then
		return {
			ItemType = giftDef.ItemType,
			ItemId = giftDef.ItemId,
			DisplayName = giftDef.DisplayName,
			SelfPurchaseType = "Product",
			SelfAssetId = giftDef.Id,
			GiftProductId = giftDef.Id,
		}
	end

	return nil
end

return MonetizationConfig
