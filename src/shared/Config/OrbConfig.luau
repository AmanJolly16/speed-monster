--!strict
--[[
    OrbConfig.luau
    Centralized configuration for floating map orbs, spawn weights, rewards,
    lighting, and pool density.
]]

export type OrbDefinition = {
	Id: string,
	ModelName: string, -- Model name inside ReplicatedStorage.Orbs
	Type: "Speed" | "Gem",
	Rarity: "Common" | "Uncommon" | "Rare" | "Epic" | "Legendary",
	SpawnWeight: number, -- Relative weighted chance (higher = more frequent)
	BaseReward: number, -- Raw Speed or Gems awarded
	LightColor: Color3,
	LightRange: number,
	LightBrightness: number,
	LevitationSpeed: number,
	BobHeight: number,
	RotationSpeed: number,
}

local Orbs: { [string]: OrbDefinition } = {
	["BlueOrb"] = {
		Id = "BlueOrb",
		ModelName = "BlueOrb",
		Type = "Speed",
		Rarity = "Common",
		SpawnWeight = 40, -- 40%
		BaseReward = 15,
		LightColor = Color3.fromRGB(0, 180, 255),
		LightRange = 12,
		LightBrightness = 3.5,
		LevitationSpeed = 2.5,
		BobHeight = 0.5,
		RotationSpeed = 1.5,
	},
	["OrangeOrb"] = {
		Id = "OrangeOrb",
		ModelName = "OrangeOrb",
		Type = "Speed",
		Rarity = "Uncommon",
		SpawnWeight = 25, -- 25%
		BaseReward = 35,
		LightColor = Color3.fromRGB(255, 125, 0),
		LightRange = 14,
		LightBrightness = 4.0,
		LevitationSpeed = 2.8,
		BobHeight = 0.6,
		RotationSpeed = 2.0,
	},
	["RedOrb"] = {
		Id = "RedOrb",
		ModelName = "RedOrb",
		Type = "Speed",
		Rarity = "Rare",
		SpawnWeight = 15, -- 15%
		BaseReward = 80,
		LightColor = Color3.fromRGB(255, 30, 30),
		LightRange = 15,
		LightBrightness = 4.5,
		LevitationSpeed = 3.0,
		BobHeight = 0.7,
		RotationSpeed = 2.5,
	},
	["GoldOrb"] = {
		Id = "GoldOrb",
		ModelName = "GoldOrb",
		Type = "Speed",
		Rarity = "Epic",
		SpawnWeight = 10, -- 10%
		BaseReward = 200,
		LightColor = Color3.fromRGB(255, 215, 0),
		LightRange = 15,
		LightBrightness = 4.5,
		LevitationSpeed = 3.2,
		BobHeight = 0.8,
		RotationSpeed = 3.0,
	},
	["Gem"] = {
		Id = "Gem",
		ModelName = "Gem",
		Type = "Gem",
		Rarity = "Rare",
		SpawnWeight = 10, -- 10%
		BaseReward = 5,
		LightColor = Color3.fromRGB(0, 255, 200),
		LightRange = 12,
		LightBrightness = 4.0,
		LevitationSpeed = 2.2,
		BobHeight = 0.5,
		RotationSpeed = 1.8,
	},
}

local OrbConfig = {
	Orbs = Orbs,
	OrderedList = {
		Orbs["BlueOrb"],
		Orbs["OrangeOrb"],
		Orbs["RedOrb"],
		Orbs["GoldOrb"],
		Orbs["Gem"],
	},

	-- Spawning Pool Settings
	TARGET_MAP_ORBS = 200, -- Simultaneous active orbs on the map (200)
	SPAWN_INTERVAL = 0.2, -- Frequency of background replenisher tick (seconds)
	ORB_FLOAT_HEIGHT = 3.0, -- Height above ground surface (studs)
	MAX_RAYCAST_HEIGHT = 400, -- Sky height from which to cast downwards
	MIN_GROUND_Y = -50, -- Lowest acceptable ground Y
	MAX_CLAIM_DISTANCE = 50, -- Max distance for touch/proximity claim validation (latency-tolerant)
}

function OrbConfig.getOrb(id: string): OrbDefinition?
	return Orbs[id]
end

--[[
    Picks a random orb definition based on configured SpawnWeights.
]]
function OrbConfig.pickRandomOrb(): OrbDefinition
	local totalWeight = 0
	for _, orb in pairs(Orbs) do
		totalWeight += orb.SpawnWeight
	end

	local rand = math.random() * totalWeight
	local cumulative = 0
	for _, orb in pairs(Orbs) do
		cumulative += orb.SpawnWeight
		if rand <= cumulative then
			return orb
		end
	end

	return Orbs["BlueOrb"]
end

return OrbConfig
