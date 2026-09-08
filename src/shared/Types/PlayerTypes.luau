--!strict
--[[
    PlayerTypes.luau
    Centralized Luau type definitions for Player Data Profiles, Settings, and Network Contracts.
]]

export type PlayerSettings = {
	SpeedScalePercent: number, -- 1 to 100 (%) visual/physical speed damping
	FOVToggle: boolean,
	MusicVolume: number,
	SFXVolume: number,
	AudioEnabled: boolean?, -- Audio ON/OFF switch (default true)
	SpeedLimit: number?, -- Custom speed limit clamp (nil = auto track current speed)
	JumpLimit: number?, -- Custom jump limit clamp (nil = auto track current speed)
}

export type QuestItem = {
	Id: string,
	Progress: number,
	Target: number,
	Claimed: boolean,
}

export type QuestCategory = {
	LastResetTimestamp: number,
	List: { QuestItem },
}

export type PlayerProfile = {
	-- Core Progression
	Speed: number,
	TotalSpeedEarned: number, -- Cumulative all-time speed gained (persists across rebirths for Global Leaderboards)
	Level: number,
	Rebirths: number,
	Gems: number,
	TotalGemsEarned: number, -- Cumulative all-time gems earned (persists across spending for Global Leaderboards)
	RacesWon: number,

	-- Equipment & Inventory
	EquippedShoe: string,
	OwnedShoes: { [string]: boolean },
	EquippedTrail: string,
	OwnedTrails: { [string]: boolean },
	EquippedAura: string,
	OwnedAuras: { [string]: boolean },

	-- World Progression & Monetization
	UnlockedWorlds: { [string]: boolean },
	UnlockedTreadmills: { [string]: boolean }, -- [TreadmillId] = true for Robux treadmill purchases
	OwnedGamepasses: { [string]: boolean }, -- [PassKey] = true (e.g. DoubleSpeed, DoubleGems, FasterHoops, DoubleRebirths, UnlimitedLevels, DoubleLevels, DoubleRaces)
	ActiveBoosts: { [string]: number }?, -- [BoostKey e.g. "Speed"] = expirationTimestamp
	CompletedObbyChests: { [string]: number }, -- [ObbyId] = timestamp

	-- Retention & Time Systems
	TotalPlaytime: number, -- Cumulative all-time career playtime in seconds across all sessions
	DailyLogin: {
		CurrentDay: number, -- 1 to 7
		LastClaimTimestamp: number,
		Streak: number,
		Completed: boolean, -- True once Day 7 is claimed
	},
	PlaytimeRewards: {
		ClaimedTiers: { [string]: boolean },
		SessionPlaytime: number, -- Accumulated seconds in current 60m cycle
		CycleCount: number, -- Number of 60m cycles completed today (0 = eligible for Free Rebirth)
		LastCycleResetTimestamp: number, -- Daily timestamp for resetting CycleCount
		CycleCompletionTimestamp: number?, -- Timestamp when Tier 8 was claimed for 1m cycle reset cooldown
		SessionStart: number,
	},
	Wheel: {
		NextFreeSpinTimestamp: number?,
		LastFreeSpinTimestamp: number?,
		AvailableSpins: number?,
		AvailablePaidSpins: number?,
	},

	-- Quests
	Quests: {
		Daily: QuestCategory,
		Weekly: QuestCategory,
	},

	-- Promo Codes
	RedeemedCodes: { [string]: number }?, -- [Code] = timestamp

	-- Settings
	Settings: PlayerSettings,
}

-- Network Payloads
export type SpeedTickPayload = {
	Position: Vector3,
	ClientTimestamp: number,
}

export type SyncDataPayload = {
	Data: PlayerProfile,
}

export type UpdateSettingPayload = {
	SettingName: string,
	Value: any,
}

export type LeaderboardEntry = {
	Rank: number,
	UserId: number,
	Username: string,
	DisplayName: string,
	Value: number,
	FormattedValue: string,
}

export type LeaderboardCategoryData = {
	Category: string,
	DisplayName: string,
	LastUpdated: number,
	Entries: { LeaderboardEntry },
}

return {}
