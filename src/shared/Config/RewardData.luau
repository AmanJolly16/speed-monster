--!strict
--[[
    RewardData.luau
    Configuration for 7-Day Daily Login Rewards and Continuous Playtime Timed Rewards:
    - 7-Day First-Time Sequence (Speed + Gems only)
    - Playtime Timed Rewards (1m to 60m standard / 1m to 8m test mode)
    - Fast testing toggle: USE_TEST_TIMERS (true = 5m Daily & 1m-8m Timed)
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

-- =========================================================
-- TESTING TOGGLE
-- Set to `true` for 5-minute daily reset and 1m-increment timed rewards (1m, 2m, 3m... 8m)
-- Set to `false` for standard 24-hour daily reset and standard timed rewards (1m, 3m, 5m, 10m, 15m, 25m, 40m, 60m)
-- =========================================================
local USE_TEST_TIMERS = false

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

-- Standard Production Playtime Milestone Tiers (1m, 3m, 5m, 10m, 15m, 25m, 40m, 60m)
local StandardPlaytimeTiers: { PlaytimeTier } = {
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

-- Fast Testing Playtime Milestone Tiers (10s, 20s, 30s, 40s, 50s, 60s, 70s, 80s)
local TestPlaytimeTiers: { PlaytimeTier } = {
	{
		Tier = 1,
		RequiredSeconds = 10, -- 10 Seconds
		DisplayName = "10 Seconds",
		SpeedAmount = 1000,
		GemsAmount = 0,
	},
	{
		Tier = 2,
		RequiredSeconds = 20, -- 20 Seconds
		DisplayName = "20 Seconds",
		SpeedAmount = 0,
		GemsAmount = 50,
	},
	{
		Tier = 3,
		RequiredSeconds = 30, -- 30 Seconds
		DisplayName = "30 Seconds",
		SpeedAmount = 2500,
		GemsAmount = 0,
	},
	{
		Tier = 4,
		RequiredSeconds = 40, -- 40 Seconds
		DisplayName = "40 Seconds",
		SpeedAmount = 0,
		GemsAmount = 250,
	},
	{
		Tier = 5,
		RequiredSeconds = 50, -- 50 Seconds
		DisplayName = "50 Seconds",
		SpeedAmount = 15000,
		GemsAmount = 0,
	},
	{
		Tier = 6,
		RequiredSeconds = 60, -- 60 Seconds
		DisplayName = "60 Seconds",
		SpeedAmount = 0,
		GemsAmount = 1000,
	},
	{
		Tier = 7,
		RequiredSeconds = 70, -- 70 Seconds
		DisplayName = "70 Seconds",
		SpeedAmount = 0,
		GemsAmount = 2500,
	},
	{
		Tier = 8,
		RequiredSeconds = 80, -- 80 Seconds
		DisplayName = "80 Seconds",
		SpeedAmount = 0,
		GemsAmount = 5000,
	},
}

local PlaytimeTiers = if USE_TEST_TIMERS then TestPlaytimeTiers else StandardPlaytimeTiers
local DAILY_RESET_COOLDOWN = if USE_TEST_TIMERS then 10 else (24 * 3600)
local CYCLE_DURATION_SECONDS = PlaytimeTiers[#PlaytimeTiers].RequiredSeconds
local CYCLE_COOLDOWN_SECONDS = if USE_TEST_TIMERS then 10 else 60 -- Cooldown wait after claiming last reward before next cycle begins

local RewardData = {
	USE_TEST_TIMERS = USE_TEST_TIMERS,
	DailyRewards = DailyRewards,
	PlaytimeTiers = PlaytimeTiers,
	StandardPlaytimeTiers = StandardPlaytimeTiers,
	TestPlaytimeTiers = TestPlaytimeTiers,
	DAILY_RESET_COOLDOWN = DAILY_RESET_COOLDOWN,
	CYCLE_DURATION_SECONDS = CYCLE_DURATION_SECONDS,
	CYCLE_COOLDOWN_SECONDS = CYCLE_COOLDOWN_SECONDS,
}

return RewardData
