--!strict
--[[
    LeaderboardConfig.luau
    Centralized configuration for Global Leaderboards and Default Roblox Leaderstats.
    Configures the 4 competitive categories, DataStore keys, refresh intervals, and scale thresholds.
]]

export type LeaderboardCategory = "Speed" | "Gems" | "Rebirths" | "RacesWon"

export type CategoryDefinition = {
	Category: LeaderboardCategory,
	DisplayName: string,
	DataStoreName: string,
	Icon: string,
	UnitLabel: string,
	DefaultValue: number,
}

local Categories: { [LeaderboardCategory]: CategoryDefinition } = {
	["Speed"] = {
		Category = "Speed",
		DisplayName = "Top Speed",
		DataStoreName = "GlobalLB_Speed_Prod_v1",
		Icon = "⚡",
		UnitLabel = "Speed",
		DefaultValue = 0,
	},

	["Gems"] = {
		Category = "Gems",
		DisplayName = "Top Gems",
		DataStoreName = "GlobalLB_Gems_Prod_v1",
		Icon = "💎",
		UnitLabel = "Gems",
		DefaultValue = 0,
	},

	["Rebirths"] = {
		Category = "Rebirths",
		DisplayName = "Top Rebirths",
		DataStoreName = "GlobalLB_Rebirths_Prod_v1",
		Icon = "🔄",
		UnitLabel = "Rebirths",
		DefaultValue = 0,
	},

	["RacesWon"] = {
		Category = "RacesWon",
		DisplayName = "Top Race Wins",
		DataStoreName = "GlobalLB_RacesWon_Prod_v1",
		Icon = "🏆",
		UnitLabel = "Wins",
		DefaultValue = 0,
	},
}

local OrderedCategoryList: { CategoryDefinition } = {
	Categories["Speed"],
	Categories["Gems"],
	Categories["Rebirths"],
	Categories["RacesWon"],
}

local LeaderboardConfig = {
	Categories = Categories,
	OrderedCategoryList = OrderedCategoryList,

	-- Timing & Concurrency Parameters (Engineered for 50k - 500k CCU)
	GLOBAL_REFRESH_INTERVAL = 60, -- Query OrderedDataStores every 60 seconds per server
	BATCH_FLUSH_INTERVAL = 60, -- Flush dirty player records to DataStore every 60 seconds per server
	FLUSH_JITTER_SECONDS = 15, -- Random ±15s offset per server to prevent thundering herd write spikes
	TOP_COUNT = 100, -- Fetch and display Top 100 players globally

	-- Default Roblox player list (leaderstats) column ordering & display names
	LEADERSTATS_COLUMNS = {
		{ Key = "Speed", DisplayName = "Speed", ValueType = "StringValue" },
		{ Key = "Gems", DisplayName = "Gems", ValueType = "StringValue" },
		{ Key = "Rebirths", DisplayName = "Rebirths", ValueType = "StringValue" },
		{ Key = "RacesWon", DisplayName = "Races Won", ValueType = "StringValue" },
	},
}

return LeaderboardConfig
