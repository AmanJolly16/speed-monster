--!strict
--[[
    AuraData.luau
    Centralized configuration catalog for cosmetic character Auras.
    Auras envelop the player in full-body neon highlights, plasma particle clouds, orbiting sparks, and ambient glow.
    Each aura provides a Speed Multiplier and is purchasable using Gems or Robux.

    Catalog Progression (Matches Trails exact order & colors):
    - None (Default): 1.0x (Free)
    - Green Aura: 2.0x (75k Gems)
    - Blue Aura: 3.0x (150k Gems)
    - Red Aura: 5.0x (300k Gems)
    - Black Aura: 8.0x (750k Gems)
    - Purple Aura: 12.0x (1.25m Gems)
    - Yellow Aura: 20.0x (2.5m Gems / Day 7 Reward)
    - Pink Aura: 25.0x (2.5m Gems)
    - Rainbow Aura: 100.0x (Spin Wheel / Robux Only)
]]

export type AuraRarity = "Common" | "Rare" | "Epic" | "Legendary" | "Mythic" | "Godly"

export type AuraDefinition = {
	Id: string,
	DisplayName: string,
	Alias: string?,
	GemCost: number,
	GamepassId: number?, -- Gamepass ID for purchasing with Robux
	RobuxProductId: number?, -- Backward compatibility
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
		Alias = "None",
		GemCost = 0,
		GamepassId = nil,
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
		DisplayName = "Green Aura",
		Alias = "GreenA",
		GemCost = 75000, -- 75k Gems
		GamepassId = 1981154331,
		RobuxProductId = 1981154331,
		Multiplier = 2.0, -- x2 Speed Multiplier
		Rarity = "Common",
		Description = "Emerald green aura granting x2 Speed Multiplier.",
		HighlightFillColor = Color3.fromRGB(10, 25, 15),
		HighlightOutlineColor = Color3.fromRGB(0, 220, 110),
		HighlightFillTransparency = 0.88,
		HighlightOutlineTransparency = 0.20,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(80, 255, 150)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(15, 110, 50)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(5, 30, 15)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(100, 255, 180)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 200, 90)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(50, 220, 110)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(12, 60, 25)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		LightColor = Color3.fromRGB(30, 200, 90),
		LightRange = 18,
		LightBrightness = 1.2,
	},

	["BlueAura"] = {
		Id = "BlueAura",
		DisplayName = "Blue Aura",
		Alias = "BlueA",
		GemCost = 150000, -- 150k Gems
		GamepassId = 1983014319,
		RobuxProductId = 1983014319,
		Multiplier = 3.0, -- x3 Speed Multiplier
		Rarity = "Rare",
		Description = "Radiant ocean blue aura granting x3 Speed Multiplier.",
		HighlightFillColor = Color3.fromRGB(10, 18, 35),
		HighlightOutlineColor = Color3.fromRGB(0, 150, 240),
		HighlightFillTransparency = 0.88,
		HighlightOutlineTransparency = 0.20,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(70, 180, 255)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(15, 70, 150)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(5, 18, 45)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(120, 210, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 130, 240)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(40, 150, 240)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(8, 38, 90)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		LightColor = Color3.fromRGB(20, 140, 240),
		LightRange = 18,
		LightBrightness = 1.2,
	},

	["RedAura"] = {
		Id = "RedAura",
		DisplayName = "Red Aura",
		Alias = "RedA",
		GemCost = 300000, -- 300k Gems
		GamepassId = 1982222326,
		RobuxProductId = 1982222326,
		Multiplier = 5.0, -- x5 Speed Multiplier
		Rarity = "Rare",
		Description = "Blazing crimson red aura granting x5 Speed Multiplier.",
		HighlightFillColor = Color3.fromRGB(30, 8, 8),
		HighlightOutlineColor = Color3.fromRGB(230, 45, 35),
		HighlightFillTransparency = 0.88,
		HighlightOutlineTransparency = 0.20,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 80, 40)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(140, 20, 15)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(40, 5, 5)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 240, 180)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 150, 40)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(230, 30, 0)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(200, 40, 20)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(50, 8, 8)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		LightColor = Color3.fromRGB(220, 50, 30),
		LightRange = 18,
		LightBrightness = 1.2,
	},

	["BlackAura"] = {
		Id = "BlackAura",
		DisplayName = "Black Aura",
		Alias = "BlackA",
		GemCost = 750000, -- 750k Gems
		GamepassId = 1984442325,
		RobuxProductId = 1984442325,
		Multiplier = 8.0, -- x8 Speed Multiplier
		Rarity = "Epic",
		Description = "Dense shadow jet-black aura granting x8 Speed Multiplier.",
		HighlightFillColor = Color3.fromRGB(20, 10, 28),
		HighlightOutlineColor = Color3.fromRGB(140, 50, 210),
		HighlightFillTransparency = 0.88,
		HighlightOutlineTransparency = 0.20,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(110, 35, 160)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(35, 10, 50)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(12, 4, 20)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(220, 160, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(130, 35, 200)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(45, 0, 75)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(90, 25, 140)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(25, 4, 40)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		LightColor = Color3.fromRGB(120, 35, 190),
		LightRange = 18,
		LightBrightness = 1.2,
	},

	["PurpleAura"] = {
		Id = "PurpleAura",
		DisplayName = "Purple Aura",
		Alias = "PurpleA",
		GemCost = 1250000, -- 1.25m Gems
		GamepassId = 1982354328,
		RobuxProductId = 1982354328,
		Multiplier = 12.0, -- x12 Speed Multiplier
		Rarity = "Legendary",
		Description = "Cosmic void purple aura granting x12 Speed Multiplier.",
		HighlightFillColor = Color3.fromRGB(25, 8, 38),
		HighlightOutlineColor = Color3.fromRGB(175, 50, 235),
		HighlightFillTransparency = 0.88,
		HighlightOutlineTransparency = 0.20,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(190, 65, 245)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(95, 15, 150)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(28, 4, 48)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(190, 90, 245)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(130, 0, 210)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(150, 35, 215)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(38, 5, 65)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		LightColor = Color3.fromRGB(160, 40, 225),
		LightRange = 18,
		LightBrightness = 1.2,
	},

	["YellowAura"] = {
		Id = "YellowAura",
		DisplayName = "Yellow Aura",
		Alias = "YellowA",
		GemCost = 2500000, -- 2.5m Gems
		GamepassId = 1982678333,
		RobuxProductId = 1982678333,
		Multiplier = 20.0, -- x20 Speed Multiplier
		Rarity = "Godly",
		Description = "OP Radiant golden yellow aura granting x20 Speed Multiplier. Claimable via Day 7 Daily Login, 2.5m Gems, or Gamepass!",
		HighlightFillColor = Color3.fromRGB(30, 22, 5),
		HighlightOutlineColor = Color3.fromRGB(225, 185, 0),
		HighlightFillTransparency = 0.88,
		HighlightOutlineTransparency = 0.20,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(245, 200, 40)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(150, 95, 0)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(42, 20, 0)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(245, 220, 90)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(235, 160, 0)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(200, 140, 0)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(60, 30, 0)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		LightColor = Color3.fromRGB(215, 175, 30),
		LightRange = 18,
		LightBrightness = 1.2,
	},

	["PinkAura"] = {
		Id = "PinkAura",
		DisplayName = "Pink Aura",
		Alias = "PinkA",
		GemCost = 2500000, -- 2.5m Gems
		GamepassId = 1981826329,
		RobuxProductId = 1981826329,
		Multiplier = 25.0, -- x25 Speed Multiplier
		Rarity = "Legendary",
		Description = "Vibrant neon pink aura granting x25 Speed Multiplier.",
		HighlightFillColor = Color3.fromRGB(32, 8, 22),
		HighlightOutlineColor = Color3.fromRGB(235, 65, 165),
		HighlightFillTransparency = 0.88,
		HighlightOutlineTransparency = 0.20,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(245, 80, 175)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(145, 15, 95)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(40, 4, 25)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(245, 135, 195)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(235, 15, 135)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(180, 30, 125)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(50, 6, 35)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		LightColor = Color3.fromRGB(225, 75, 160),
		LightRange = 18,
		LightBrightness = 1.2,
	},

	["RainbowAura"] = {
		Id = "RainbowAura",
		DisplayName = "Rainbow Aura",
		Alias = "RainbowA",
		GemCost = 0, -- Locked from gem purchases; won via Fortune Wheel or Gamepass
		GamepassId = 1981748325,
		RobuxProductId = 1981748325,
		Multiplier = 100.0, -- x100 Speed Multiplier
		Rarity = "Godly",
		Description = "Exclusive Godly Rainbow Aura granting x100 Speed Multiplier! Won from the Fortune Wheel or purchased via Gamepass.",
		HighlightFillColor = Color3.fromRGB(25, 10, 30),
		HighlightOutlineColor = Color3.fromRGB(255, 0, 180),
		HighlightFillTransparency = 0.88,
		HighlightOutlineTransparency = 0.20,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 0, 40)),
			ColorSequenceKeypoint.new(0.18, Color3.fromRGB(255, 120, 0)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 220, 0)),
			ColorSequenceKeypoint.new(0.52, Color3.fromRGB(0, 230, 80)),
			ColorSequenceKeypoint.new(0.68, Color3.fromRGB(0, 180, 255)),
			ColorSequenceKeypoint.new(0.84, Color3.fromRGB(160, 20, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(255, 0, 140)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 30, 30)),
			ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 180, 0)),
			ColorSequenceKeypoint.new(0.4, Color3.fromRGB(0, 255, 100)),
			ColorSequenceKeypoint.new(0.6, Color3.fromRGB(0, 200, 255)),
			ColorSequenceKeypoint.new(0.8, Color3.fromRGB(180, 40, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(255, 0, 160)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 30, 60)),
			ColorSequenceKeypoint.new(0.22, Color3.fromRGB(255, 160, 0)),
			ColorSequenceKeypoint.new(0.42, Color3.fromRGB(0, 235, 90)),
			ColorSequenceKeypoint.new(0.62, Color3.fromRGB(0, 160, 255)),
			ColorSequenceKeypoint.new(0.82, Color3.fromRGB(190, 20, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(40, 0, 60)),
		}),
		LightColor = Color3.fromRGB(255, 80, 200),
		LightRange = 18,
		LightBrightness = 1.2,
	},
}

-- Add CardName aliases directly to Catalog for instantaneous lookup
AuraCatalog["GreenA"] = AuraCatalog["GreenAura"]
AuraCatalog["BlueA"] = AuraCatalog["BlueAura"]
AuraCatalog["RedA"] = AuraCatalog["RedAura"]
AuraCatalog["BlackA"] = AuraCatalog["BlackAura"]
AuraCatalog["PurpleA"] = AuraCatalog["PurpleAura"]
AuraCatalog["YellowA"] = AuraCatalog["YellowAura"]
AuraCatalog["PinkA"] = AuraCatalog["PinkAura"]
AuraCatalog["RainbowA"] = AuraCatalog["RainbowAura"]

-- Strict ordered list for UI display (Green -> Blue -> Red -> Black -> Purple -> Yellow -> Pink -> Rainbow)
local OrderedAuraList: { AuraDefinition } = {
	AuraCatalog["None"],
	AuraCatalog["GreenAura"],
	AuraCatalog["BlueAura"],
	AuraCatalog["RedAura"],
	AuraCatalog["BlackAura"],
	AuraCatalog["PurpleAura"],
	AuraCatalog["YellowAura"],
	AuraCatalog["PinkAura"],
	AuraCatalog["RainbowAura"],
}

local AuraData = {
	Catalog = AuraCatalog,
	OrderedList = OrderedAuraList,
}

function AuraData.getAura(id: string): AuraDefinition?
	if AuraCatalog[id] then
		return AuraCatalog[id]
	end
	local lower = string.lower(id)
	for k, def in pairs(AuraCatalog) do
		if string.lower(k) == lower or (def.Alias and string.lower(def.Alias) == lower) then
			return def
		end
	end
	return nil
end

function AuraData.getAuraByGamepassId(gamepassId: number): AuraDefinition?
	for _, def in pairs(AuraCatalog) do
		if def.GamepassId == gamepassId or def.RobuxProductId == gamepassId then
			return def
		end
	end
	return nil
end

function AuraData.getAllAuras(): { AuraDefinition }
	return OrderedAuraList
end

return AuraData
