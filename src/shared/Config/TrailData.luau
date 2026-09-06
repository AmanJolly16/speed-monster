--!strict
--[[
    TrailData.luau
    Catalog of all cosmetic speed trails, Gem costs, Robux IDs, additive multipliers, and visual properties.
    Configured for 2.0s ribbon trails.
    Multipliers and Gem Costs:
    - Green Trail: x2 Multiplier (100 Gems)
    - Blue Trail: x3 Multiplier (500 Gems)
    - Red Trail: x5 Multiplier (1,000 Gems)
    - Black Trail: x8 Multiplier (5,000 Gems)
    - Purple Trail: x12 Multiplier (15,000 Gems)
    - Rainbow Trail: x25 Multiplier (50,000 Gems)
]]

export type TrailDefinition = {
	Id: string,
	DisplayName: string,
	GemCost: number,
	RobuxProductId: number?, -- Optional DevProduct ID for purchasing with Robux
	Multiplier: number, -- Speed multiplier applied in MultiplierUtil (e.g. 2.0 = 2x, 25.0 = 25x)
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
		Multiplier = 1.0, -- Base 1x
		Color = ColorSequence.new(Color3.fromRGB(255, 255, 255)),
		Lifetime = 2.0,
		LightEmission = 0.0,
		Description = "No trail equipped.",
	},
	["GreenTrail"] = {
		Id = "GreenTrail",
		DisplayName = "Green Trail",
		GemCost = 100, -- 100 Gems
		RobuxProductId = 0,
		Multiplier = 2.0, -- x2 Speed
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(50, 255, 50)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(150, 255, 150)),
		}),
		Lifetime = 2.0,
		LightEmission = 0.8,
		Description = "Emerald green trail granting x2 Speed Multiplier.",
	},
	["BlueTrail"] = {
		Id = "BlueTrail",
		DisplayName = "Blue Trail",
		GemCost = 500, -- 500 Gems
		RobuxProductId = 0,
		Multiplier = 3.0, -- x3 Speed
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(0, 170, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(180, 240, 255)),
		}),
		Lifetime = 2.0,
		LightEmission = 0.8,
		Description = "Radiant ocean blue trail granting x3 Speed Multiplier.",
	},
	["RedTrail"] = {
		Id = "RedTrail",
		DisplayName = "Red Trail",
		GemCost = 1000, -- 1k Gems
		RobuxProductId = 0,
		Multiplier = 5.0, -- x5 Speed
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 30, 30)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 120, 0)),
		}),
		Lifetime = 2.0,
		LightEmission = 0.8,
		Description = "Blazing crimson trail granting x5 Speed Multiplier.",
	},
	["BlackTrail"] = {
		Id = "BlackTrail",
		DisplayName = "Black Trail",
		GemCost = 5000, -- 5k Gems
		RobuxProductId = 0,
		Multiplier = 8.0, -- x8 Speed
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
		Description = "Dense shadow jet-black trail granting x8 Speed Multiplier.",
	},
	["PurpleTrail"] = {
		Id = "PurpleTrail",
		DisplayName = "Purple Trail",
		GemCost = 15000, -- 15k Gems
		RobuxProductId = 0,
		Multiplier = 12.0, -- x12 Speed
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(170, 0, 255)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(230, 120, 255)),
		}),
		Lifetime = 2.0,
		LightEmission = 0.8,
		Description = "Cosmic void purple trail granting x12 Speed Multiplier.",
	},
	["YellowTrail"] = {
		Id = "YellowTrail",
		DisplayName = "Yellow Trail",
		GemCost = 0,
		RobuxProductId = nil,
		Multiplier = 20.0, -- x20 Speed
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 240, 0)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 180, 0)),
		}),
		Lifetime = 2.0,
		LightEmission = 0.8,
		Description = "OP Golden yellow trail granting x20 Speed Multiplier. Claimable via Day 3 Daily Login!",
	},
	["RainbowTrail"] = {
		Id = "RainbowTrail",
		DisplayName = "Rainbow Trail",
		GemCost = 50000, -- 50k Gems
		RobuxProductId = 0,
		Multiplier = 25.0, -- x25 Speed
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
		Description = "Legendary prismatic rainbow trail granting x25 Speed Multiplier.",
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
		TrailCatalog["YellowTrail"],
		TrailCatalog["RainbowTrail"],
	},
}

function TrailData.getTrail(id: string): TrailDefinition?
	return TrailCatalog[id]
end

return TrailData
