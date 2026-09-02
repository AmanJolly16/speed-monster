--!strict
--[[
    MonetizationConfig.luau
    Configuration for Gamepasses, Developer Products, and Fortune Wheel weighted drop rates.
]]

export type WheelPrize = {
	Id: string,
	DisplayName: string,
	Type: "Gems" | "Speed" | "Trail" | "Spins",
	Amount: number,
	ItemId: string?,
	Weight: number, -- Weighted probability
	SlotIndex: number, -- 1 to 8
	Angle: number, -- Center angle in degrees (0, 45, 90, 135, 180, 225, 270, 315)
	PrimaryColor: Color3,
	SecondaryColor: Color3,
	Icon: string,
}

local Gamepasses = {
	DoubleSpeed = { Id = 0, Name = "2x Speed", Multiplier = 2.0 },
	DoubleGems = { Id = 0, Name = "2x Gems", Multiplier = 2.0 },
	AutoRebirth = { Id = 0, Name = "Auto Rebirth" },
	VIP = { Id = 0, Name = "VIP Tag & Multipliers", Multiplier = 1.5 },
}

local DeveloperProducts = {
	ExtraSpins_1 = { Id = 0, Spins = 1, Name = "+1 Wheel Spin" },
	ExtraSpins_3 = { Id = 0, Spins = 3, Name = "+3 Wheel Spins" },
	ExtraSpins_10 = { Id = 0, Spins = 10, Name = "+10 Wheel Spins" },
	GemPack_Small = { Id = 0, Gems = 500, Name = "500 Gems" },
	GemPack_Medium = { Id = 0, Gems = 2000, Name = "2,000 Gems" },
	GemPack_Large = { Id = 0, Gems = 10000, Name = "10,000 Gems" },

	-- Robux VIP Treadmills
	SilverTreadmill = { Id = 1963633819, Name = "Silver Treadmill (VIP)" },
	PurpleTreadmill = { Id = 1963225931, Name = "Purple Treadmill (VIP)" },
	GoldenTreadmill = { Id = 1966213565, Name = "Golden Treadmill (VIP)" },
}

local WheelPrizes: { WheelPrize } = {
	{
		Id = "speed_5000",
		DisplayName = "+5K STEPS",
		Type = "Speed",
		Amount = 5000,
		Weight = 25,
		SlotIndex = 1,
		Angle = 0,
		PrimaryColor = Color3.fromRGB(52, 152, 219), -- Light Blue
		SecondaryColor = Color3.fromRGB(41, 128, 185),
		Icon = "🏃",
	},
	{
		Id = "op_aura",
		DisplayName = "OP AURA",
		Type = "Trail",
		Amount = 1,
		ItemId = "RedFlame",
		Weight = 5,
		SlotIndex = 2,
		Angle = 60,
		PrimaryColor = Color3.fromRGB(231, 76, 60), -- Crimson Red
		SecondaryColor = Color3.fromRGB(192, 57, 43),
		Icon = "🔥",
	},
	{
		Id = "gems_1000",
		DisplayName = "+1K GEMS",
		Type = "Gems",
		Amount = 1000,
		Weight = 25,
		SlotIndex = 3,
		Angle = 120,
		PrimaryColor = Color3.fromRGB(41, 128, 185), -- Royal Blue
		SecondaryColor = Color3.fromRGB(31, 97, 141),
		Icon = "💎",
	},
	{
		Id = "speed_500",
		DisplayName = "+500 STEPS",
		Type = "Speed",
		Amount = 500,
		Weight = 30,
		SlotIndex = 4,
		Angle = 180,
		PrimaryColor = Color3.fromRGB(52, 152, 219), -- Blue
		SecondaryColor = Color3.fromRGB(41, 128, 185),
		Icon = "🏃",
	},
	{
		Id = "gems_35000",
		DisplayName = "+35K GEMS",
		Type = "Gems",
		Amount = 35000,
		Weight = 2,
		SlotIndex = 5,
		Angle = 240,
		PrimaryColor = Color3.fromRGB(241, 196, 15), -- Golden Yellow
		SecondaryColor = Color3.fromRGB(212, 172, 13),
		Icon = "💎",
	},
	{
		Id = "gems_5000",
		DisplayName = "+5K GEMS",
		Type = "Gems",
		Amount = 5000,
		Weight = 13,
		SlotIndex = 6,
		Angle = 300,
		PrimaryColor = Color3.fromRGB(142, 68, 173), -- Purple
		SecondaryColor = Color3.fromRGB(113, 54, 138),
		Icon = "💎",
	},
}

local MonetizationConfig = {
	Gamepasses = Gamepasses,
	DeveloperProducts = DeveloperProducts,
	WheelPrizes = WheelPrizes,
	FREE_SPIN_COOLDOWN = 4 * 3600, -- 4 hours between free spins
}

return MonetizationConfig
