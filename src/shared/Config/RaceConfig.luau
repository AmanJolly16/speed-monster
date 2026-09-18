--!strict
--[[
    RaceConfig.luau
    Balancing and timing configuration for the periodic Multiplayer Race Minigame.
]]

export type RaceMapInfo = {
	Id: string,
	Name: string, -- User-facing display name ("Desert", "Grassland", "Magma")
}

export type PodiumReward = {
	Gems: number,
	Title: string,
}

local RaceConfig = {
	-- Maps participating in round-robin sequence
	MAPS = {
		{ Id = "DesertRaceMap", Name = "Desert" },
		{ Id = "GrasslandRaceMap", Name = "Grassland" },
		{ Id = "MagmaRaceMap", Name = "Magma" },
	} :: { RaceMapInfo },

	-- Timing Configurations
	RACE_INTERVAL_SECONDS = 60, -- Every 1 minute a race cycle triggers
	INVITE_DURATION_SECONDS = 10, -- 10 seconds for players to vote YES/NO
	COUNTDOWN_DURATION_SECONDS = 5, -- 5 seconds pre-race starting grid freeze
	RACE_MAX_DURATION_SECONDS = 30, -- 30 seconds maximum race duration
	PODIUM_DURATION_SECONDS = 5, -- 5 seconds celebration winners podium screen
	MIN_PARTICIPANTS = 2, -- Minimum participants required to begin (default: 2 players)
	ALLOW_SOLO_RACE = false, -- Toggle this flag to true in Studio to test racing solo with 1 player!
	MAX_FINISHERS = 3, -- Race finishes early when top 3 cross the finish line

	-- Rewards Matrix
	PODIUM_REWARDS = {
		[1] = { Gems = 500, Title = "1st Place" } :: PodiumReward,
		[2] = { Gems = 250, Title = "2nd Place" } :: PodiumReward,
		[3] = { Gems = 125, Title = "3rd Place" } :: PodiumReward,
	},
	PARTICIPATION_GEMS = 50, -- Base gems awarded for participating

	-- Starting Grid Offsets (X, Z relative offsets behind the start line)
	START_GRID_OFFSETS = {
		Vector3.new(-10, 0, 0),
		Vector3.new(-5, 0, 0),
		Vector3.new(0, 0, 0),
		Vector3.new(5, 0, 0),
		Vector3.new(10, 0, 0),
		Vector3.new(-7.5, 0, 6),
		Vector3.new(-2.5, 0, 6),
		Vector3.new(2.5, 0, 6),
		Vector3.new(7.5, 0, 6),
	},
}

return RaceConfig
