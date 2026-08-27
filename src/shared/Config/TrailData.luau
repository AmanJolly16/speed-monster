--!strict
--[[
    TrailData.luau
    Catalog of all cosmetic speed trails, Gem costs, multipliers, and particle properties.
]]

export type TrailDefinition = {
	Id: string,
	DisplayName: string,
	GemCost: number,
	Multiplier: number,
	Color: ColorSequence,
	Lifetime: number,
	Description: string,
}

local TrailCatalog: { [string]: TrailDefinition } = {
	["None"] = {
		Id = "None",
		DisplayName = "None",
		GemCost = 0,
		Multiplier = 1.0,
		Color = ColorSequence.new(Color3.fromRGB(255, 255, 255)),
		Lifetime = 0.5,
		Description = "No trail equipped.",
	},
	["SparkleBlue"] = {
		Id = "SparkleBlue",
		DisplayName = "Sparkle Blue",
		GemCost = 150,
		Multiplier = 1.25,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(0, 180, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(200, 240, 255)),
		}),
		Lifetime = 0.6,
		Description = "A radiant blue energy trail granting +25% speed gain.",
	},
	["FlameBurst"] = {
		Id = "FlameBurst",
		DisplayName = "Flame Burst",
		GemCost = 500,
		Multiplier = 1.75,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 60, 0)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 200, 0)),
		}),
		Lifetime = 0.7,
		Description = "Blazing flame trail granting +75% speed gain.",
	},
	["VoidSmoke"] = {
		Id = "VoidSmoke",
		DisplayName = "Void Smoke",
		GemCost = 1500,
		Multiplier = 2.5,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(80, 0, 150)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(180, 0, 255)),
		}),
		Lifetime = 0.8,
		Description = "Ethereal dark matter trail granting 2.5x speed gain.",
	},
	["RainbowWave"] = {
		Id = "RainbowWave",
		DisplayName = "Rainbow Wave",
		GemCost = 5000,
		Multiplier = 4.0,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
			ColorSequenceKeypoint.new(0.33, Color3.fromRGB(0, 255, 0)),
			ColorSequenceKeypoint.new(0.66, Color3.fromRGB(0, 0, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 0, 255)),
		}),
		Lifetime = 0.9,
		Description = "Vibrant prismatic trail granting 4.0x speed gain.",
	},
	["LightningPhantom"] = {
		Id = "LightningPhantom",
		DisplayName = "Lightning Phantom",
		GemCost = 15000,
		Multiplier = 8.0,
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 100)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(0, 255, 255)),
		}),
		Lifetime = 1.0,
		Description = "Legendary electric storm trail granting 8.0x speed gain.",
	},
}

local TrailData = {
	Catalog = TrailCatalog,
	OrderedList = {
		TrailCatalog["None"],
		TrailCatalog["SparkleBlue"],
		TrailCatalog["FlameBurst"],
		TrailCatalog["VoidSmoke"],
		TrailCatalog["RainbowWave"],
		TrailCatalog["LightningPhantom"],
	},
}

function TrailData.getTrail(id: string): TrailDefinition?
	return TrailCatalog[id]
end

return TrailData
