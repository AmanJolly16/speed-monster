--!strict
--[[
    RaceConfig.luau
    Balancing configuration for the periodic Multiplayer Race Minigame.
]]

export type PodiumReward = {
	Gems: number,
	Title: string,
}

local RaceConfig = {
	-- Timing Configurations
	RACE_INTERVAL_SECONDS = 300, -- 5 minutes between races
	JOIN_WINDOW_SECONDS = 30, -- 30 seconds for players to click "Join"
	LOBBY_COUNTDOWN_SECONDS = 10, -- 10 seconds barrier countdown
	RACE_DURATION_SECONDS = 60, -- 60 seconds maximum race time
	MIN_PARTICIPANTS = 1, -- Minimum racers to begin a race

	-- Rewards Matrix
	PODIUM_REWARDS = {
		[1] = { Gems = 500, Title = "1st Place (Gold)" } :: PodiumReward,
		[2] = { Gems = 250, Title = "2nd Place (Silver)" } :: PodiumReward,
		[3] = { Gems = 100, Title = "3rd Place (Bronze)" } :: PodiumReward,
	},
	PARTICIPATION_GEMS = 25,

	-- Track & Map Locations
	RACE_LOBBY_SPAWN = Vector3.new(3000, 5, 0),
	MAIN_ISLAND_RETURN = Vector3.new(0, 5, 0),

	-- Starting Grid Offsets (X-offsets behind the start barrier)
	START_GRID_OFFSETS = {
		Vector3.new(-12, 0, 0),
		Vector3.new(-6, 0, 0),
		Vector3.new(0, 0, 0),
		Vector3.new(6, 0, 0),
		Vector3.new(12, 0, 0),
		Vector3.new(-9, 0, 8),
		Vector3.new(-3, 0, 8),
		Vector3.new(3, 0, 8),
		Vector3.new(9, 0, 8),
	},
}

return RaceConfig
