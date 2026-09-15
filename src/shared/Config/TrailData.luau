--!strict
--[[
    TrailData.luau
    Catalog of all cosmetic speed trails, Gem costs, Robux IDs, additive multipliers, and visual properties.
    Configured for 2.0s ribbon trails.
    Multipliers and Gem Costs:
    - Green Trail: x2 Multiplier (500 Gems)
    - Blue Trail: x3 Multiplier (1k Gems)
    - Red Trail: x5 Multiplier (2.5k Gems)
    - Black Trail: x8 Multiplier (5k Gems)
    - Purple Trail: x12 Multiplier (15k Gems)
    - Rainbow Trail: x25 Multiplier (50k Gems)
]]

export type TrailDefinition = {
	Id: string,
	DisplayName: string,
	Alias: string?,
	GemCost: number,
	GamepassId: number?, -- Gamepass ID for purchasing with Robux
	RobuxProductId: number?, -- Backward compatibility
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
		Alias = "None",
		GemCost = 0,
		GamepassId = nil,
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
		Alias = "GreenT",
		GemCost = 500, -- 500 Gems
		GamepassId = 1982120328,
		RobuxProductId = 1982120328,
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
		Alias = "BlueT",
		GemCost = 1000, -- 1k Gems
		GamepassId = 1981454331,
		RobuxProductId = 1981454331,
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
		Alias = "RedT",
		GemCost = 2500, -- 2.5k Gems
		GamepassId = 1982666318,
		RobuxProductId = 1982666318,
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
		Alias = "BlackT",
		GemCost = 5000, -- 5k Gems
		GamepassId = 1981208327,
		RobuxProductId = 1981208327,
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
		Alias = "PurpleT",
		GemCost = 15000, -- 15k Gems
		GamepassId = 1982990327,
		RobuxProductId = 1982990327,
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
		Alias = "YellowT",
		GemCost = 0,
		GamepassId = 1982042327,
		RobuxProductId = 1982042327,
		Multiplier = 20.0, -- x20 Speed
		Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 240, 0)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 180, 0)),
		}),
		Lifetime = 2.0,
		LightEmission = 0.8,
		Description = "OP Golden yellow trail granting x20 Speed Multiplier. Claimable via Day 3 Daily Login or Gamepass!",
	},
	["RainbowTrail"] = {
		Id = "RainbowTrail",
		DisplayName = "Rainbow Trail",
		Alias = "RainbowT",
		GemCost = 50000, -- 50k Gems
		GamepassId = 1981658323,
		RobuxProductId = 1981658323,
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

-- Add CardName aliases directly to Catalog for instantaneous lookup
TrailCatalog["GreenT"] = TrailCatalog["GreenTrail"]
TrailCatalog["BlueT"] = TrailCatalog["BlueTrail"]
TrailCatalog["RedT"] = TrailCatalog["RedTrail"]
TrailCatalog["BlackT"] = TrailCatalog["BlackTrail"]
TrailCatalog["PurpleT"] = TrailCatalog["PurpleTrail"]
TrailCatalog["YellowT"] = TrailCatalog["YellowTrail"]
TrailCatalog["RainbowT"] = TrailCatalog["RainbowTrail"]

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
	if TrailCatalog[id] then
		return TrailCatalog[id]
	end
	local lower = string.lower(id)
	for k, def in pairs(TrailCatalog) do
		if string.lower(k) == lower or (def.Alias and string.lower(def.Alias) == lower) then
			return def
		end
	end
	return nil
end

function TrailData.getTrailByGamepassId(gamepassId: number): TrailDefinition?
	for _, def in pairs(TrailCatalog) do
		if def.GamepassId == gamepassId or def.RobuxProductId == gamepassId then
			return def
		end
	end
	return nil
end

return TrailData
