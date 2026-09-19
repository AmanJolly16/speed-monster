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
	["RedOrb"] = {
		Id = "RedOrb",
		ModelName = "RedOrb",
		Type = "Speed",
		Rarity = "Rare",
		SpawnWeight = 15,
		BaseReward = 20, -- Red -> 20 Speed
		LightColor = Color3.fromRGB(255, 45, 45),
		LightRange = 9,
		LightBrightness = 1.2,
		LevitationSpeed = 3.0,
		BobHeight = 0.7,
		RotationSpeed = 2.5,
	},
	["OrangeOrb"] = {
		Id = "OrangeOrb",
		ModelName = "OrangeOrb",
		Type = "Speed",
		Rarity = "Uncommon",
		SpawnWeight = 25,
		BaseReward = 15, -- Orange -> 15 Speed
		LightColor = Color3.fromRGB(255, 135, 20),
		LightRange = 9,
		LightBrightness = 1.2,
		LevitationSpeed = 2.8,
		BobHeight = 0.6,
		RotationSpeed = 2.0,
	},
	["YellowOrb"] = {
		Id = "YellowOrb",
		ModelName = "YellowOrb",
		Type = "Speed",
		Rarity = "Common",
		SpawnWeight = 30,
		BaseReward = 10, -- Yellow / Gold -> 10 Speed
		LightColor = Color3.fromRGB(255, 220, 50),
		LightRange = 8,
		LightBrightness = 1.0,
		LevitationSpeed = 2.6,
		BobHeight = 0.55,
		RotationSpeed = 2.0,
	},
	["GoldOrb"] = {
		Id = "GoldOrb",
		ModelName = "YellowOrb", -- Fallback alias to YellowOrb in Studio
		Type = "Speed",
		Rarity = "Common",
		SpawnWeight = 0, -- Replaced by YellowOrb
		BaseReward = 10,
		LightColor = Color3.fromRGB(255, 220, 50),
		LightRange = 8,
		LightBrightness = 1.0,
		LevitationSpeed = 2.6,
		BobHeight = 0.55,
		RotationSpeed = 2.0,
	},
	["BlueOrb"] = {
		Id = "BlueOrb",
		ModelName = "BlueOrb",
		Type = "Speed",
		Rarity = "Common",
		SpawnWeight = 40,
		BaseReward = 5, -- Blue -> 5 Speed
		LightColor = Color3.fromRGB(40, 185, 255),
		LightRange = 8,
		LightBrightness = 1.0,
		LevitationSpeed = 2.5,
		BobHeight = 0.5,
		RotationSpeed = 1.5,
	},
	["Gem"] = {
		Id = "Gem",
		ModelName = "Gem",
		Type = "Gem",
		Rarity = "Rare",
		SpawnWeight = 15,
		BaseReward = 3, -- Gem -> 3 Gems
		LightColor = Color3.fromRGB(0, 255, 200),
		LightRange = 8,
		LightBrightness = 1.2,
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
		Orbs["YellowOrb"],
		Orbs["Gem"],
	},

	-- Spawning Pool Settings
	TARGET_MAP_ORBS = 250, -- Simultaneous active orbs on the map
	SPAWN_INTERVAL = 0.2, -- Frequency of background replenisher tick (seconds)
	ORB_FLOAT_HEIGHT = 3.0, -- Height above ground surface (studs)
	MAX_RAYCAST_HEIGHT = 400, -- Sky height from which to cast downwards
	MIN_GROUND_Y = -50, -- Lowest acceptable ground Y
	MAX_CLAIM_DISTANCE = 50, -- Max distance for touch/proximity claim validation (latency-tolerant)
}

function OrbConfig.getOrb(id: string): OrbDefinition?
	if id == "GoldOrb" then
		return Orbs["YellowOrb"]
	end
	return Orbs[id] or Orbs["BlueOrb"]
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
