--!strict
--[[
    GameConfig.luau
    Centralized game configuration, balancing constants, and default profile template.
]]

local Types = require(script.Parent.Parent.Types.PlayerTypes)

export type PlayerProfile = Types.PlayerProfile

local GameConfig = {
	-- Group Configuration
	GROUP_ID = 351039089,

	-- Speed & Movement Formula Constants
	BASE_WALKSPEED = 6, -- Extra slow initial starting speed (slow deliberate walk at 0 speed)
	MAX_WALKSPEED = 1000, -- Maximum physical walkspeed cap
	SPEED_SCALING_FACTOR = 0.45, -- Scaling factor for early-game progression
	BASE_SPEED_PER_STEP = 1,

	-- Jump Scaling Constants (gradual progression with high max cap)
	BASE_JUMP_HEIGHT = 7.2,
	MAX_JUMP_HEIGHT = 120,
	JUMP_SCALING_FACTOR = 0.20,
	BASE_JUMP_POWER = 50,
	MAX_JUMP_POWER = 280,

	-- Camera Dynamic FOV Settings
	MIN_FOV = 70,
	MAX_FOV = 105,
	FOV_TWEEN_TIME = 0.35,

	-- Leveling Formula Constants (Hybrid: 1.15x for Levels 1–75, 1.13x for Levels 76+)
	BASE_LEVEL_XP = 100,
	LEVEL_MULTIPLIER_EARLY = 1.15,
	LEVEL_MULTIPLIER_LATE = 1.13,
	LEVEL_TIER_THRESHOLD = 75,
	LEVEL_MULTIPLIER = 1.15, -- Legacy fallback reference
	BASE_LEVEL_CAP = 25,
	LEVEL_CAP_PER_REBIRTH = 25,

	-- Rebirth Multipliers
	REBIRTH_MULTIPLIER_STEP = 1.0, -- +1x speed gain multiplier per rebirth (stacks by +1)
	REBIRTH_GEM_REWARD_BASE = 100,

	-- Anti-Cheat / Heartbeat Validation
	TICK_INTERVAL_MIN = 0.15, -- Minimum seconds allowed between SpeedTick requests
	SPEED_TOLERANCE_MULTIPLIER = 1.35, -- 35% tolerance buffer for physics/network jitter

	-- Default Persistent Profile Template
	DEFAULT_PROFILE = {
		Speed = 0,
		TotalSpeedEarned = 0,
		Level = 1,
		Rebirths = 0,
		Gems = 0,
		TotalGemsEarned = 0,
		RacesWon = 0,

		EquippedShoe = "Default",
		OwnedShoes = { ["Default"] = true },
		EquippedTrail = "None",
		OwnedTrails = { ["None"] = true },
		EquippedAura = "None",
		OwnedAuras = { ["None"] = true },

		UnlockedWorlds = { ["MainIsland"] = true, ["TreadmillWorld"] = true },
		UnlockedTreadmills = {},
		OwnedGamepasses = {},
		ActiveBoosts = {},
		CompletedObbyChests = {},

		TotalPlaytime = 0,
		DailyLogin = {
			CurrentDay = 1,
			LastClaimTimestamp = 0,
			Streak = 1,
			Completed = false,
		},
		PlaytimeRewards = {
			ClaimedTiers = {},
			SessionPlaytime = 0,
			CycleCount = 0,
			LastCycleResetTimestamp = 0,
			CycleCompletionTimestamp = 0,
			SessionStart = 0,
		},
		Wheel = {
			NextFreeSpinTimestamp = 0,
			LastFreeSpinTimestamp = 0,
			AvailableSpins = 0,
			AvailablePaidSpins = 0,
		},

		Quests = {
			Daily = {
				LastResetTimestamp = 0,
				List = {},
			},
			Weekly = {
				LastResetTimestamp = 0,
				List = {},
			},
		},

		RedeemedCodes = {},

		Settings = {
			SpeedScalePercent = 100,
			FOVToggle = true,
			MusicVolume = 100,
			SFXVolume = 100,
			AudioEnabled = true,
			SpeedLimit = nil,
			JumpLimit = nil,
		},
	} :: Types.PlayerProfile,
}

return GameConfig
