--!strict
--[[
    RewardData.luau
    Configuration for 7-Day Daily Login Rewards and Continuous Playtime Timed Rewards:
    - 7-Day First-Time Sequence (Speed + Gems only)
    - Playtime Timed Rewards (1m, 5m, 10m, 15m, 30m, 45m, 60m)
    - Tier 7 gives +1 Free Rebirth on the first 60m cycle of each day; 5,000 Gems on consecutive cycles!
]]

export type DailyReward = {
	Day: number,
	DisplayName: string,
	SpeedAmount: number,
	GemsAmount: number,
	Description: string,
	RewardType: ("Gems" | "Speed" | "Trail" | "Aura")?,
	ItemId: string?,
}

export type PlaytimeTier = {
	Tier: number,
	RequiredSeconds: number,
	DisplayName: string,
	SpeedAmount: number,
	GemsAmount: number,
	IsRebirthTier: boolean?,
	SecondaryGemsAmount: number?, -- For consecutive cycles of the day
}

-- 7-Day First-Time Daily Rewards
local DailyRewards: { DailyReward } = {
	{
		Day = 1,
		DisplayName = "Day 1",
		SpeedAmount = 0,
		GemsAmount = 500,
		Description = "+500 Gems",
		RewardType = "Gems",
	},
	{
		Day = 2,
		DisplayName = "Day 2",
		SpeedAmount = 0,
		GemsAmount = 2500,
		Description = "+2,500 Gems",
		RewardType = "Gems",
	},
	{
		Day = 3,
		DisplayName = "Day 3",
		SpeedAmount = 0,
		GemsAmount = 0,
		Description = "+OP Yellow Trail (+20x Speed)",
		RewardType = "Trail",
		ItemId = "YellowTrail",
	},
	{
		Day = 4,
		DisplayName = "Day 4",
		SpeedAmount = 0,
		GemsAmount = 5000,
		Description = "+5,000 Gems",
		RewardType = "Gems",
	},
	{
		Day = 5,
		DisplayName = "Day 5",
		SpeedAmount = 0,
		GemsAmount = 10000,
		Description = "+10K Gems",
		RewardType = "Gems",
	},
	{
		Day = 6,
		DisplayName = "Day 6",
		SpeedAmount = 0,
		GemsAmount = 25000,
		Description = "+25K Gems",
		RewardType = "Gems",
	},
	{
		Day = 7,
		DisplayName = "Day 7",
		SpeedAmount = 0,
		GemsAmount = 0,
		Description = "+OP Yellow Aura (+20x Speed)",
		RewardType = "Aura",
		ItemId = "YellowAura",
	},
}

-- Playtime Milestone Tiers (1m, 3m, 5m, 10m, 15m, 25m, 40m, 60m)
local PlaytimeTiers: { PlaytimeTier } = {
	{
		Tier = 1,
		RequiredSeconds = 60, -- 1 Minute
		DisplayName = "1 Minute",
		SpeedAmount = 1000,
		GemsAmount = 0,
	},
	{
		Tier = 2,
		RequiredSeconds = 180, -- 3 Minutes
		DisplayName = "3 Minutes",
		SpeedAmount = 0,
		GemsAmount = 50,
	},
	{
		Tier = 3,
		RequiredSeconds = 300, -- 5 Minutes
		DisplayName = "5 Minutes",
		SpeedAmount = 2500,
		GemsAmount = 0,
	},
	{
		Tier = 4,
		RequiredSeconds = 600, -- 10 Minutes
		DisplayName = "10 Minutes",
		SpeedAmount = 0,
		GemsAmount = 250,
	},
	{
		Tier = 5,
		RequiredSeconds = 900, -- 15 Minutes
		DisplayName = "15 Minutes",
		SpeedAmount = 15000,
		GemsAmount = 0,
	},
	{
		Tier = 6,
		RequiredSeconds = 1500, -- 25 Minutes
		DisplayName = "25 Minutes",
		SpeedAmount = 0,
		GemsAmount = 1000,
	},
	{
		Tier = 7,
		RequiredSeconds = 2400, -- 40 Minutes
		DisplayName = "40 Minutes",
		SpeedAmount = 0,
		GemsAmount = 2500,
	},
	{
		Tier = 8,
		RequiredSeconds = 3600, -- 60 Minutes
		DisplayName = "60 Minutes",
		SpeedAmount = 0,
		GemsAmount = 5000,
	},
}

local RewardData = {
	DailyRewards = DailyRewards,
	PlaytimeTiers = PlaytimeTiers,
	DAILY_RESET_COOLDOWN = 24 * 3600, -- 24 hours (86,400 seconds) between daily login claims
	CYCLE_DURATION_SECONDS = 3600, -- 60 minutes full cycle
	CYCLE_COOLDOWN_SECONDS = 60, -- 1 minute wait after claiming last reward before next cycle begins
}

return RewardData
