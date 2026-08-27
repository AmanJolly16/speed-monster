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
}

local WheelPrizes: { WheelPrize } = {
	{ Id = "gems_100", DisplayName = "100 Gems", Type = "Gems", Amount = 100, Weight = 40 },
	{ Id = "speed_500", DisplayName = "500 Speed", Type = "Speed", Amount = 500, Weight = 30 },
	{ Id = "gems_500", DisplayName = "500 Gems", Type = "Gems", Amount = 500, Weight = 15 },
	{ Id = "trail_rare", DisplayName = "Void Smoke Trail", Type = "Trail", Amount = 1, ItemId = "VoidSmoke", Weight = 10 },
	{ Id = "jackpot", DisplayName = "JACKPOT (5,000 Gems)", Type = "Gems", Amount = 5000, Weight = 5 },
}

local MonetizationConfig = {
	Gamepasses = Gamepasses,
	DeveloperProducts = DeveloperProducts,
	WheelPrizes = WheelPrizes,
	FREE_SPIN_COOLDOWN = 4 * 3600, -- 4 hours between free spins
}

return MonetizationConfig
