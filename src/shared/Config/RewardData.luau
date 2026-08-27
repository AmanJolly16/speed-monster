--!strict
--[[
    RewardData.luau
    Configuration for 7-Day Login Streak rewards and Session Playtime milestone tiers.
]]

export type DailyReward = {
	Day: number,
	DisplayName: string,
	RewardType: "Gems" | "Speed" | "Spins" | "Shoe" | "Trail",
	Amount: number,
	ItemId: string?,
	Description: string,
}

export type PlaytimeTier = {
	Tier: number,
	RequiredSeconds: number,
	DisplayName: string,
	RewardType: "Speed" | "Gems" | "Spins",
	Amount: number,
}

local DailyRewards: { DailyReward } = {
	{
		Day = 1,
		DisplayName = "100 Gems",
		RewardType = "Gems",
		Amount = 100,
		Description = "Start your journey with bonus currency!",
	},
	{
		Day = 2,
		DisplayName = "250 Gems",
		RewardType = "Gems",
		Amount = 250,
		Description = "Keep your streak going for more gems!",
	},
	{
		Day = 3,
		DisplayName = "500 Gems",
		RewardType = "Gems",
		Amount = 500,
		Description = "Massive gem boost for gear upgrades.",
	},
	{
		Day = 4,
		DisplayName = "Neon Dashers",
		RewardType = "Shoe",
		Amount = 1,
		ItemId = "NeonDashers",
		Description = "Exclusive Day 4 sneakers with 2.2x speed boost!",
	},
	{
		Day = 5,
		DisplayName = "1,000 Gems",
		RewardType = "Gems",
		Amount = 1000,
		Description = "Giant gem cache!",
	},
	{
		Day = 6,
		DisplayName = "2x Free Wheel Spins",
		RewardType = "Spins",
		Amount = 2,
		Description = "Try your luck on the Fortune Wheel!",
	},
	{
		Day = 7,
		DisplayName = "Lightning Phantom",
		RewardType = "Trail",
		Amount = 1,
		ItemId = "LightningPhantom",
		Description = "Legendary Day 7 lightning trail with 8.0x speed boost!",
	},
}

local PlaytimeTiers: { PlaytimeTier } = {
	{ Tier = 1, RequiredSeconds = 120, DisplayName = "2 Minutes", RewardType = "Speed", Amount = 50 },
	{ Tier = 2, RequiredSeconds = 300, DisplayName = "5 Minutes", RewardType = "Gems", Amount = 100 },
	{ Tier = 3, RequiredSeconds = 600, DisplayName = "10 Minutes", RewardType = "Speed", Amount = 500 },
	{ Tier = 4, RequiredSeconds = 900, DisplayName = "15 Minutes", RewardType = "Gems", Amount = 250 },
	{ Tier = 5, RequiredSeconds = 1800, DisplayName = "30 Minutes", RewardType = "Spins", Amount = 2 },
	{ Tier = 6, RequiredSeconds = 3600, DisplayName = "60 Minutes", RewardType = "Gems", Amount = 2500 },
}

local RewardData = {
	DailyRewards = DailyRewards,
	PlaytimeTiers = PlaytimeTiers,
	DAILY_RESET_COOLDOWN = 20 * 3600, -- 20 hours between daily claims
	STREAK_EXPIRE_TIME = 48 * 3600, -- 48 hours to maintain streak
}

return RewardData
