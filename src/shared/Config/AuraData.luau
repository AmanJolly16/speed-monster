--!strict
--[[
    AuraData.luau
    Centralized configuration catalog for cosmetic character Auras.
    Auras envelop the player in full-body neon highlights, plasma particle clouds, orbiting sparks, and ambient glow.
    Each aura provides a Speed Multiplier and is purchasable using Gems in the upcoming Auras shop.

    Catalog Progression:
    - None (Default): 1.0x (Free)
    - Emerald Surge (Green): 2.0x (250 Gems)
    - Sapphire Frost (Blue): 3.5x (1,000 Gems)
    - Inferno Blaze (Red): 6.0x (3,500 Gems)
    - Void Singularity (Purple): 12.0x (12,000 Gems)
    - Solar Radiance (Gold): 25.0x (35,000 Gems)
    - Celestial Prism (Diamond): 60.0x (100,000 Gems)
    - Quantum Supernova (Dark Matter): 150.0x (350,000 Gems)
]]

export type AuraRarity = "Common" | "Rare" | "Epic" | "Legendary" | "Mythic" | "Godly"

export type AuraDefinition = {
	Id: string,
	DisplayName: string,
	GemCost: number,
	RobuxProductId: number?, -- Optional DevProduct ID for Robux purchases
	Multiplier: number, -- Multiplicative speed gain bonus (e.g. 2.0 = 2x)
	Rarity: AuraRarity,
	Description: string,

	-- Visual Configs
	HighlightFillColor: Color3?,
	HighlightOutlineColor: Color3?,
	HighlightFillTransparency: number?,
	HighlightOutlineTransparency: number?,

	CoreParticleColor: ColorSequence?,
	SparksParticleColor: ColorSequence?,
	GroundParticleColor: ColorSequence?,
	LightColor: Color3?,
	LightRange: number?,
	LightBrightness: number?,
}

local AuraCatalog: { [string]: AuraDefinition } = {
	["None"] = {
		Id = "None",
		DisplayName = "None",
		GemCost = 0,
		RobuxProductId = nil,
		Multiplier = 1.0,
		Rarity = "Common",
		Description = "No aura equipped.",
		HighlightFillColor = nil,
		HighlightOutlineColor = nil,
		LightColor = nil,
	},

	["GreenAura"] = {
		Id = "GreenAura",
		DisplayName = "Emerald Surge",
		GemCost = 250,
		RobuxProductId = 0,
		Multiplier = 2.0, -- x2 Speed Multiplier
		Rarity = "Common",
		Description = "Vibrant emerald energy enveloping your body with x2 Speed Multiplier.",
		HighlightFillColor = Color3.fromRGB(0, 255, 120),
		HighlightOutlineColor = Color3.fromRGB(160, 255, 200),
		HighlightFillTransparency = 0.70,
		HighlightOutlineTransparency = 0.05,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(220, 255, 220)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(50, 255, 130)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(15, 210, 80)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 70, 25)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(100, 255, 170)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 230, 100)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(60, 255, 150)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(10, 200, 80)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 50, 20)),
		}),
		LightColor = Color3.fromRGB(40, 255, 120),
		LightRange = 20,
		LightBrightness = 2.6,
	},

	["BlueAura"] = {
		Id = "BlueAura",
		DisplayName = "Sapphire Frost",
		GemCost = 1000,
		RobuxProductId = 0,
		Multiplier = 3.5, -- x3.5 Speed Multiplier
		Rarity = "Rare",
		Description = "Sub-zero blizzard plasma granting x3.5 Speed Multiplier.",
		HighlightFillColor = Color3.fromRGB(0, 160, 255),
		HighlightOutlineColor = Color3.fromRGB(180, 230, 255),
		HighlightFillTransparency = 0.68,
		HighlightOutlineTransparency = 0.05,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(210, 245, 255)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(0, 180, 255)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(0, 100, 230)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 30, 90)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(120, 220, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 140, 255)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(80, 200, 255)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(0, 120, 240)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 20, 80)),
		}),
		LightColor = Color3.fromRGB(0, 180, 255),
		LightRange = 20,
		LightBrightness = 2.6,
	},

	["RedAura"] = {
		Id = "RedAura",
		DisplayName = "Inferno Blaze",
		GemCost = 3500,
		RobuxProductId = 0,
		Multiplier = 6.0, -- x6 Speed Multiplier
		Rarity = "Rare",
		Description = "Raging volcanic firestorm granting x6 Speed Multiplier.",
		HighlightFillColor = Color3.fromRGB(255, 40, 20),
		HighlightOutlineColor = Color3.fromRGB(255, 190, 60),
		HighlightFillTransparency = 0.68,
		HighlightOutlineTransparency = 0.05,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 245, 120)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 130, 20)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(230, 35, 10)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(60, 15, 10)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 180)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 170, 30)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(255, 40, 0)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 150, 20)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(220, 40, 10)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(40, 10, 10)),
		}),
		LightColor = Color3.fromRGB(255, 70, 20),
		LightRange = 20,
		LightBrightness = 2.6,
	},

	["PurpleAura"] = {
		Id = "PurpleAura",
		DisplayName = "Void Singularity",
		GemCost = 12000,
		RobuxProductId = 0,
		Multiplier = 12.0, -- x12 Speed Multiplier
		Rarity = "Epic",
		Description = "Deep cosmic shadow plasma granting x12 Speed Multiplier.",
		HighlightFillColor = Color3.fromRGB(180, 40, 255),
		HighlightOutlineColor = Color3.fromRGB(235, 160, 255),
		HighlightFillTransparency = 0.68,
		HighlightOutlineTransparency = 0.05,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(245, 210, 255)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(180, 50, 255)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(100, 20, 190)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(30, 5, 60)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(200, 100, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(140, 0, 230)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(190, 60, 255)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(120, 10, 200)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(30, 0, 60)),
		}),
		LightColor = Color3.fromRGB(190, 50, 255),
		LightRange = 22,
		LightBrightness = 2.8,
	},

	["GoldenAura"] = {
		Id = "GoldenAura",
		DisplayName = "Solar Radiance",
		GemCost = 35000,
		RobuxProductId = 0,
		Multiplier = 25.0, -- x25 Speed Multiplier
		Rarity = "Legendary",
		Description = "Blinding celestial solar glow granting x25 Speed Multiplier.",
		HighlightFillColor = Color3.fromRGB(255, 215, 0),
		HighlightOutlineColor = Color3.fromRGB(255, 255, 190),
		HighlightFillTransparency = 0.65,
		HighlightOutlineTransparency = 0.05,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 220)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 210, 30)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(230, 150, 0)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(80, 50, 0)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 230, 100)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(255, 170, 0)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 220, 40)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(210, 140, 0)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(60, 40, 0)),
		}),
		LightColor = Color3.fromRGB(255, 200, 30),
		LightRange = 22,
		LightBrightness = 3.0,
	},

	["DiamondAura"] = {
		Id = "DiamondAura",
		DisplayName = "Celestial Prism",
		GemCost = 100000,
		RobuxProductId = 0,
		Multiplier = 60.0, -- x60 Speed Multiplier
		Rarity = "Mythic",
		Description = "Hyperspace crystal prism granting x60 Speed Multiplier.",
		HighlightFillColor = Color3.fromRGB(0, 240, 255),
		HighlightOutlineColor = Color3.fromRGB(255, 255, 255),
		HighlightFillTransparency = 0.62,
		HighlightOutlineTransparency = 0.02,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(130, 240, 255)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(0, 170, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 60, 140)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(180, 250, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 220, 255)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(150, 240, 255)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(0, 190, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 60, 150)),
		}),
		LightColor = Color3.fromRGB(100, 240, 255),
		LightRange = 24,
		LightBrightness = 3.2,
	},

	["DarkMatterAura"] = {
		Id = "DarkMatterAura",
		DisplayName = "Quantum Supernova",
		GemCost = 350000,
		RobuxProductId = 0,
		Multiplier = 150.0, -- x150 Speed Multiplier
		Rarity = "Godly",
		Description = "Reality-bending singularity aura granting x150 Speed Multiplier.",
		HighlightFillColor = Color3.fromRGB(40, 0, 80),
		HighlightOutlineColor = Color3.fromRGB(255, 0, 160),
		HighlightFillTransparency = 0.58,
		HighlightOutlineTransparency = 0.02,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 100, 200)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(160, 0, 240)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(70, 0, 120)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(10, 0, 25)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 50, 180)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(170, 0, 255)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 0, 150)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(120, 0, 200)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(20, 0, 40)),
		}),
		LightColor = Color3.fromRGB(220, 0, 255),
		LightRange = 26,
		LightBrightness = 3.5,
	},
}

-- Ordered list for UI display
local AuraList: { AuraDefinition } = {
	AuraCatalog["None"],
	AuraCatalog["GreenAura"],
	AuraCatalog["BlueAura"],
	AuraCatalog["RedAura"],
	AuraCatalog["PurpleAura"],
	AuraCatalog["GoldenAura"],
	AuraCatalog["DiamondAura"],
	AuraCatalog["DarkMatterAura"],
}

local AuraData = {
	Catalog = AuraCatalog,
	List = AuraList,
}

function AuraData.getAura(id: string): AuraDefinition?
	return AuraCatalog[id]
end

function AuraData.getAllAuras(): { AuraDefinition }
	return AuraList
end

function AuraData.getDefaultAura(): AuraDefinition
	return AuraCatalog["None"]
end

return AuraData
