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
	Level: number,
	Rebirths: number,
	Gems: number,

	-- Equipment & Inventory
	EquippedShoe: string,
	OwnedShoes: { [string]: boolean },
	EquippedTrail: string,
	OwnedTrails: { [string]: boolean },
	EquippedAura: string,
	OwnedAuras: { [string]: boolean },

	-- World Progression
	UnlockedWorlds: { [string]: boolean },
	UnlockedTreadmills: { [string]: boolean }, -- [TreadmillId] = true for Robux treadmill purchases
	CompletedObbyChests: { [string]: number }, -- [ObbyId] = timestamp

	-- Retention & Time Systems
	DailyLogin: {
		CurrentDay: number,
		LastClaimTimestamp: number,
		Streak: number,
	},
	PlaytimeRewards: {
		ClaimedTiers: { [number]: boolean },
		SessionStart: number,
	},
	Wheel: {
		LastFreeSpinTimestamp: number,
		AvailablePaidSpins: number,
	},

	-- Quests
	Quests: {
		Daily: QuestCategory,
		Weekly: QuestCategory,
	},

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

return {}
