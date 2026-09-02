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

-- 7-Day First-Time Daily Rewards (Speed + Gems only)
local DailyRewards: { DailyReward } = {
	{
		Day = 1,
		DisplayName = "Day 1 Starter Cache",
		SpeedAmount = 500,
		GemsAmount = 100,
		Description = "+500 Speed & +100 Gems to start your journey!",
	},
	{
		Day = 2,
		DisplayName = "Day 2 Runner Boost",
		SpeedAmount = 1000,
		GemsAmount = 250,
		Description = "+1,000 Speed & +250 Gems for logging in!",
	},
	{
		Day = 3,
		DisplayName = "Day 3 Sprint Cache",
		SpeedAmount = 2500,
		GemsAmount = 500,
		Description = "+2,500 Speed & +500 Gems!",
	},
	{
		Day = 4,
		DisplayName = "Day 4 Velocity Pack",
		SpeedAmount = 5000,
		GemsAmount = 1000,
		Description = "+5,000 Speed & +1,000 Gems!",
	},
	{
		Day = 5,
		DisplayName = "Day 5 Turbo Vault",
		SpeedAmount = 10000,
		GemsAmount = 2500,
		Description = "+10,000 Speed & +2,500 Gems!",
	},
	{
		Day = 6,
		DisplayName = "Day 6 Supersonic Cache",
		SpeedAmount = 25000,
		GemsAmount = 5000,
		Description = "+25,000 Speed & +5,000 Gems!",
	},
	{
		Day = 7,
		DisplayName = "Day 7 Grand Finale",
		SpeedAmount = 50000,
		GemsAmount = 15000,
		Description = "LEGENDARY: +50,000 Speed & +15,000 Gems!",
	},
}

-- Playtime Milestone Tiers (1m, 5m, 10m, 15m, 30m, 45m, 60m)
local PlaytimeTiers: { PlaytimeTier } = {
	{
		Tier = 1,
		RequiredSeconds = 60, -- 1 Minute
		DisplayName = "1 Minute",
		SpeedAmount = 250,
		GemsAmount = 50,
	},
	{
		Tier = 2,
		RequiredSeconds = 300, -- 5 Minutes
		DisplayName = "5 Minutes",
		SpeedAmount = 500,
		GemsAmount = 150,
	},
	{
		Tier = 3,
		RequiredSeconds = 600, -- 10 Minutes
		DisplayName = "10 Minutes",
		SpeedAmount = 1000,
		GemsAmount = 300,
	},
	{
		Tier = 4,
		RequiredSeconds = 900, -- 15 Minutes
		DisplayName = "15 Minutes",
		SpeedAmount = 2000,
		GemsAmount = 500,
	},
	{
		Tier = 5,
		RequiredSeconds = 1800, -- 30 Minutes
		DisplayName = "30 Minutes",
		SpeedAmount = 5000,
		GemsAmount = 1000,
	},
	{
		Tier = 6,
		RequiredSeconds = 2700, -- 45 Minutes
		DisplayName = "45 Minutes",
		SpeedAmount = 10000,
		GemsAmount = 2500,
	},
	{
		Tier = 7,
		RequiredSeconds = 3600, -- 60 Minutes
		DisplayName = "60 Minutes",
		SpeedAmount = 0,
		GemsAmount = 0,
		IsRebirthTier = true,
		SecondaryGemsAmount = 5000,
	},
}

local RewardData = {
	DailyRewards = DailyRewards,
	PlaytimeTiers = PlaytimeTiers,
	DAILY_RESET_COOLDOWN = 20 * 3600, -- 20 hours between daily login claims
	CYCLE_DURATION_SECONDS = 3600, -- 60 minutes full cycle
}

return RewardData
