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
		HighlightFillColor = Color3.fromRGB(0, 255, 120),
		HighlightOutlineColor = Color3.fromRGB(160, 255, 200),
		HighlightFillTransparency = 0.92,
		HighlightOutlineTransparency = 0.45,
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
		LightRange = 12,
		LightBrightness = 0.9,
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
		HighlightFillColor = Color3.fromRGB(0, 160, 255),
		HighlightOutlineColor = Color3.fromRGB(180, 230, 255),
		HighlightFillTransparency = 0.92,
		HighlightOutlineTransparency = 0.45,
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
		LightRange = 12,
		LightBrightness = 0.9,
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
		HighlightFillColor = Color3.fromRGB(255, 40, 20),
		HighlightOutlineColor = Color3.fromRGB(255, 190, 60),
		HighlightFillTransparency = 0.92,
		HighlightOutlineTransparency = 0.45,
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
		LightRange = 12,
		LightBrightness = 0.9,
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
		HighlightFillColor = Color3.fromRGB(15, 15, 15),
		HighlightOutlineColor = Color3.fromRGB(60, 60, 60),
		HighlightFillTransparency = 0.90,
		HighlightOutlineTransparency = 0.45,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(50, 50, 50)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(20, 20, 20)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(5, 5, 5)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(100, 100, 100)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(40, 40, 40)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(40, 40, 40)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(15, 15, 15)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(0, 0, 0)),
		}),
		LightColor = Color3.fromRGB(50, 50, 50),
		LightRange = 10,
		LightBrightness = 0.6,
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
		HighlightFillColor = Color3.fromRGB(180, 40, 255),
		HighlightOutlineColor = Color3.fromRGB(235, 160, 255),
		HighlightFillTransparency = 0.92,
		HighlightOutlineTransparency = 0.45,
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
		LightRange = 12,
		LightBrightness = 0.9,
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
		HighlightFillColor = Color3.fromRGB(255, 230, 0),
		HighlightOutlineColor = Color3.fromRGB(255, 255, 150),
		HighlightFillTransparency = 0.90,
		HighlightOutlineTransparency = 0.40,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 200)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 220, 0)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(255, 170, 0)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(120, 60, 0)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 240, 100)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(255, 180, 0)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 240, 50)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(255, 160, 10)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(80, 40, 0)),
		}),
		LightColor = Color3.fromRGB(255, 220, 50),
		LightRange = 13,
		LightBrightness = 0.95,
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
		HighlightFillColor = Color3.fromRGB(255, 105, 180),
		HighlightOutlineColor = Color3.fromRGB(255, 192, 203),
		HighlightFillTransparency = 0.90,
		HighlightOutlineTransparency = 0.40,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 200, 230)),
			ColorSequenceKeypoint.new(0.35, Color3.fromRGB(255, 105, 180)),
			ColorSequenceKeypoint.new(0.75, Color3.fromRGB(220, 20, 140)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(100, 10, 60)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(255, 150, 200)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(255, 20, 147)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 105, 180)),
			ColorSequenceKeypoint.new(0.7, Color3.fromRGB(219, 112, 147)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(139, 10, 80)),
		}),
		LightColor = Color3.fromRGB(255, 105, 180),
		LightRange = 14,
		LightBrightness = 1.0,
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
		HighlightFillColor = Color3.fromRGB(255, 100, 255),
		HighlightOutlineColor = Color3.fromRGB(255, 255, 255),
		HighlightFillTransparency = 0.90,
		HighlightOutlineTransparency = 0.40,
		CoreParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 0, 0)),
			ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 165, 0)),
			ColorSequenceKeypoint.new(0.4, Color3.fromRGB(255, 255, 0)),
			ColorSequenceKeypoint.new(0.6, Color3.fromRGB(0, 255, 0)),
			ColorSequenceKeypoint.new(0.8, Color3.fromRGB(0, 150, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(200, 0, 255)),
		}),
		SparksParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.3, Color3.fromRGB(255, 255, 0)),
			ColorSequenceKeypoint.new(0.6, Color3.fromRGB(0, 255, 255)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(255, 0, 255)),
		}),
		GroundParticleColor = ColorSequence.new({
			ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 50, 100)),
			ColorSequenceKeypoint.new(0.5, Color3.fromRGB(50, 255, 150)),
			ColorSequenceKeypoint.new(1.0, Color3.fromRGB(150, 50, 255)),
		}),
		LightColor = Color3.fromRGB(255, 220, 255),
		LightRange = 16,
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
