--!strict
--[[
    TrailData.luau
    Catalog of all cosmetic speed trails, Gem costs, Robux IDs, additive multipliers, and visual properties.
    Configured for rich, elongated 2.0s ribbon trails.
]]

export type TrailDefinition = {
	Id: string,
	DisplayName: string,
	GemCost: number,
	RobuxProductId: number?, -- Optional DevProduct ID for purchasing with Robux
	Multiplier: number, -- Additive speed boost (e.g. +1.0 = +1x, +2.0 = +2x)
	Color: ColorSequence,
	Lifetime: number,
	LightEmission: number?, -- 0.0 for opaque dark trails, 0.8 for vibrant glow trails
	Transparency: NumberSequence?,
	Description: string,
}

local TrailCatalog: { [string]: TrailDefinition } = {
	["None"] = {
		Id = "None",
		DisplayName = "None",
		GemCost = 0,
		RobuxProductId = nil,
		Multiplier = 0.0,
		Color = ColorSequence.new(Color3.fromRGB(255, 255, 255)),
		Lifetime = 2.0,
		LightEmission = 0.0,
		Description = "No trail equipped.",
	},
	["GreenTrail"] = {
		Id = "GreenTrail",
		DisplayName = "Green Trail",
		GemCost = 250,
		RobuxProductId = 0,
		Multiplier = 1.0, -- +1x Speed
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(50, 255, 50)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(150, 255, 150)),
		}),
		Lifetime = 2.0,
		LightEmission = 0.8,
		Description = "Emerald green trail granting +1.0x Speed Boost.",
	},
	["BlueTrail"] = {
		Id = "BlueTrail",
		DisplayName = "Blue Trail",
		GemCost = 750,
		RobuxProductId = 0,
		Multiplier = 2.0, -- +2x Speed
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(0, 170, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(180, 240, 255)),
		}),
		Lifetime = 2.0,
		LightEmission = 0.8,
		Description = "Radiant ocean blue trail granting +2.0x Speed Boost.",
	},
	["RedTrail"] = {
		Id = "RedTrail",
		DisplayName = "Red Trail",
		GemCost = 2000,
		RobuxProductId = 0,
		Multiplier = 3.0, -- +3x Speed
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 30, 30)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 120, 0)),
		}),
		Lifetime = 2.0,
		LightEmission = 0.8,
		Description = "Blazing crimson trail granting +3.0x Speed Boost.",
	},
	["BlackTrail"] = {
		Id = "BlackTrail",
		DisplayName = "Black Trail",
		GemCost = 5000,
		RobuxProductId = 0,
		Multiplier = 4.0, -- +4x Speed
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(10, 10, 10)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(25, 25, 25)),
		}),
		Lifetime = 2.0,
		LightEmission = 0.0,
		Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.0),
			NumberSequenceKeypoint.new(0.8, 0.2),
			NumberSequenceKeypoint.new(1, 1.0),
		}),
		Description = "Dense shadow jet-black trail granting +4.0x Speed Boost.",
	},
	["PurpleTrail"] = {
		Id = "PurpleTrail",
		DisplayName = "Purple Trail",
		GemCost = 10000,
		RobuxProductId = 0,
		Multiplier = 5.0, -- +5x Speed
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(170, 0, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(230, 120, 255)),
		}),
		Lifetime = 2.0,
		LightEmission = 0.8,
		Description = "Cosmic void purple trail granting +5.0x Speed Boost.",
	},
	["RainbowTrail"] = {
		Id = "RainbowTrail",
		DisplayName = "Rainbow Trail",
		GemCost = 25000,
		RobuxProductId = 0,
		Multiplier = 8.0, -- +8x Speed
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 0, 0)),
			ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 165, 0)),
			ColorSequenceKeypoint.new(0.4, Color3.fromRGB(255, 255, 0)),
			ColorSequenceKeypoint.new(0.6, Color3.fromRGB(0, 255, 0)),
			ColorSequenceKeypoint.new(0.8, Color3.fromRGB(0, 150, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(200, 0, 255)),
		}),
		Lifetime = 2.0,
		LightEmission = 0.8,
		Description = "Legendary prismatic rainbow trail granting +8.0x Speed Boost.",
	},
}

local TrailData = {
	Catalog = TrailCatalog,
	OrderedList = {
		TrailCatalog["None"],
		TrailCatalog["GreenTrail"],
		TrailCatalog["BlueTrail"],
		TrailCatalog["RedTrail"],
		TrailCatalog["BlackTrail"],
		TrailCatalog["PurpleTrail"],
		TrailCatalog["RainbowTrail"],
	},
}

function TrailData.getTrail(id: string): TrailDefinition?
	return TrailCatalog[id]
end

return TrailData
