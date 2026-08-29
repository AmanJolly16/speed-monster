--!strict
--[[
    WorldConfig.luau
    Centralized configuration for worlds, portals, rebirth requirements,
    treadmill tiers, and collectible definitions.
]]

export type TreadmillStation = {
	Tier: number,
	DisplayName: string,
	RequiredRebirths: number,
	SpeedGainPerTick: number,
	TickInterval: number,
	PadColor: Color3,
}

export type WorldDefinition = {
	Id: string,
	DisplayName: string,
	RequiredRebirths: number,
	SpawnPosition: Vector3,
	Treadmills: { TreadmillStation }?,
	Description: string,
}

export type CollectibleType = {
	Id: string,
	Type: "Speed" | "Gem",
	BaseReward: number,
	RespawnTime: number,
	Color: Color3,
	Size: Vector3,
}

local Worlds: { [string]: WorldDefinition } = {
	["MainIsland"] = {
		Id = "MainIsland",
		DisplayName = "Main Island",
		RequiredRebirths = 0,
		SpawnPosition = Vector3.new(0, 5, 0),
		Description = "The starting island with speed tracks, ramps, hoops, and collectible orbs.",
	},
	["TreadmillWorld"] = {
		Id = "TreadmillWorld",
		DisplayName = "Treadmill Sanctuary",
		RequiredRebirths = 0,
		SpawnPosition = Vector3.new(1000, 5, 0),
		Treadmills = {
			{
				Tier = 1,
				DisplayName = "Beginner Treadmill",
				RequiredRebirths = 0,
				SpeedGainPerTick = 2,
				TickInterval = 0.5,
				PadColor = Color3.fromRGB(50, 200, 50),
			},
			{
				Tier = 2,
				DisplayName = "Turbo Treadmill",
				RequiredRebirths = 2,
				SpeedGainPerTick = 8,
				TickInterval = 0.5,
				PadColor = Color3.fromRGB(0, 150, 255),
			},
			{
				Tier = 3,
				DisplayName = "Plasma Treadmill",
				RequiredRebirths = 5,
				SpeedGainPerTick = 25,
				TickInterval = 0.5,
				PadColor = Color3.fromRGB(180, 0, 255),
			},
			{
				Tier = 4,
				DisplayName = "Hyperdrive Treadmill",
				RequiredRebirths = 10,
				SpeedGainPerTick = 80,
				TickInterval = 0.5,
				PadColor = Color3.fromRGB(255, 180, 0),
			},
		},
		Description = "An AFK sanctuary where you can stand on treadmills to passively gain speed.",
	},
	-- Future Extensible World Example
	["CyberCity"] = {
		Id = "CyberCity",
		DisplayName = "Cyber City",
		RequiredRebirths = 5,
		SpawnPosition = Vector3.new(2000, 5, 0),
		Description = "High-tech neon metropolis with extreme speed ramps.",
	},
}

local Collectibles: { [string]: CollectibleType } = {
	["SpeedOrb_Small"] = {
		Id = "SpeedOrb_Small",
		Type = "Speed",
		BaseReward = 15,
		RespawnTime = 5.0,
		Color = Color3.fromRGB(255, 230, 0),
		Size = Vector3.new(2, 2, 2),
	},
	["SpeedOrb_Large"] = {
		Id = "SpeedOrb_Large",
		Type = "Speed",
		BaseReward = 50,
		RespawnTime = 10.0,
		Color = Color3.fromRGB(255, 140, 0),
		Size = Vector3.new(3.5, 3.5, 3.5),
	},
	["GemCrystal_Small"] = {
		Id = "GemCrystal_Small",
		Type = "Gem",
		BaseReward = 5,
		RespawnTime = 15.0,
		Color = Color3.fromRGB(0, 220, 255),
		Size = Vector3.new(2, 2.5, 2),
	},
	["GemCrystal_Large"] = {
		Id = "GemCrystal_Large",
		Type = "Gem",
		BaseReward = 20,
		RespawnTime = 30.0,
		Color = Color3.fromRGB(0, 255, 120),
		Size = Vector3.new(3, 4, 3),
	},
}

local WorldConfig = {
	Worlds = Worlds,
	Collectibles = Collectibles,

	-- Ramps & Hoops
	RAMP_BASE_LAUNCH_SPEED = 95,
	RAMP_UPWARD_LAUNCH_SPEED = 42,
	RAMP_SUPER_BOOST_MULTIPLIER = 1.3,
	RAMP_MAX_SPEED_THRESHOLD = 110, -- Players above this velocity won't get boosted to prevent overshooting map
	RAMP_JUMP_BOOST_DURATION = 0.8, -- Temporary extra jump lift (seconds)
	HOOP_BASE_SPEED_REWARD = 50,    -- Base speed reward (scaled by total multiplier)
	HOOP_BASE_GEM_REWARD = 2,
	HOOP_COOLDOWN_PER_PLAYER = 5.0, -- 5-second cooldown per player

	-- Obby Chests
	CHEST_COOLDOWN_SECONDS = 12 * 3600, -- 12 hours
	DEFAULT_CHEST_GEM_REWARD = 500,
}

function WorldConfig.getWorld(id: string): WorldDefinition?
	return Worlds[id]
end

function WorldConfig.getCollectible(id: string): CollectibleType?
	return Collectibles[id]
end

return WorldConfig
