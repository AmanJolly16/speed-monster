--!strict
--[[
    ShoeData.luau
    Centralized configuration for all 10 shoe stations on TreadMillIsland (FULL SHOE AREA -> Shoe Areas).
    Shoes unlock and equip based on the player's active Speed stat.
    Upon Rebirth (when Speed resets to 0), equipped shoes automatically revert to Default.
]]

export type ShoeDefinition = {
	Id: string,
	Index: number, -- 1 to 10 matching "Shoe Area 1" through "Shoe Area 10"
	DisplayName: string,
	RequiredSpeed: number, -- Minimum Speed stat needed to equip
	Multiplier: number, -- Speed multiplier applied in MultiplierUtil (e.g. 2.0 = 2x speed per step)
	Description: string,
}

local ShoeCatalog: { [string]: ShoeDefinition } = {
	["Default"] = {
		Id = "Default",
		Index = 0,
		DisplayName = "Default Shoes",
		RequiredSpeed = 0,
		Multiplier = 1.0,
		Description = "Standard everyday shoes.",
	},
	["Shoe_1"] = {
		Id = "Shoe_1",
		Index = 1,
		DisplayName = "Starter Sneakers",
		RequiredSpeed = 0,
		Multiplier = 1.5, -- +0.5x Speed
		Description = "Lightweight starter sneakers granting a +50% speed boost.",
	},
	["Shoe_2"] = {
		Id = "Shoe_2",
		Index = 2,
		DisplayName = "Runner Spikes",
		RequiredSpeed = 250,
		Multiplier = 2.0, -- +1.0x Speed
		Description = "Aerodynamic track spikes granting 2.0x speed.",
	},
	["Shoe_3"] = {
		Id = "Shoe_3",
		Index = 3,
		DisplayName = "Turbo Striders",
		RequiredSpeed = 1000,
		Multiplier = 2.8, -- +1.8x Speed
		Description = "Turbocharged running shoes granting 2.8x speed.",
	},
	["Shoe_4"] = {
		Id = "Shoe_4",
		Index = 4,
		DisplayName = "Plasma Dashers",
		RequiredSpeed = 3500,
		Multiplier = 3.8, -- +2.8x Speed
		Description = "Plasma-infused sneakers granting 3.8x speed.",
	},
	["Shoe_5"] = {
		Id = "Shoe_5",
		Index = 5,
		DisplayName = "Cyber Jets",
		RequiredSpeed = 10000,
		Multiplier = 5.0, -- +4.0x Speed
		Description = "Rocket-assisted futuristic boots delivering 5.0x speed.",
	},
	["Shoe_6"] = {
		Id = "Shoe_6",
		Index = 6,
		DisplayName = "Inferno Kicks",
		RequiredSpeed = 30000,
		Multiplier = 6.5, -- +5.5x Speed
		Description = "Blazing flame runners granting 6.5x speed.",
	},
	["Shoe_7"] = {
		Id = "Shoe_7",
		Index = 7,
		DisplayName = "Lightning Boosters",
		RequiredSpeed = 100000,
		Multiplier = 8.5, -- +7.5x Speed
		Description = "Electrified storm shoes granting 8.5x speed.",
	},
	["Shoe_8"] = {
		Id = "Shoe_8",
		Index = 8,
		DisplayName = "Quantum Striders",
		RequiredSpeed = 350000,
		Multiplier = 11.0, -- +10.0x Speed
		Description = "Subatomic warp boots granting 11.0x speed.",
	},
	["Shoe_9"] = {
		Id = "Shoe_9",
		Index = 9,
		DisplayName = "Celestial Walkers",
		RequiredSpeed = 1200000,
		Multiplier = 15.0, -- +14.0x Speed
		Description = "Cosmic anti-gravity boots delivering 15.0x speed.",
	},
	["Shoe_10"] = {
		Id = "Shoe_10",
		Index = 10,
		DisplayName = "Godspeed Boots",
		RequiredSpeed = 5000000,
		Multiplier = 21.0, -- +20.0x Speed
		Description = "Divine velocity boots granting a massive 21.0x speed!",
	},
}

-- Ordered 1 to 10 for convenient iteration
local OrderedShoes: { ShoeDefinition } = {
	ShoeCatalog["Shoe_1"],
	ShoeCatalog["Shoe_2"],
	ShoeCatalog["Shoe_3"],
	ShoeCatalog["Shoe_4"],
	ShoeCatalog["Shoe_5"],
	ShoeCatalog["Shoe_6"],
	ShoeCatalog["Shoe_7"],
	ShoeCatalog["Shoe_8"],
	ShoeCatalog["Shoe_9"],
	ShoeCatalog["Shoe_10"],
}

local ShoeData = {
	Catalog = ShoeCatalog,
	OrderedList = OrderedShoes,
	PAD_COLOR_EQUIPPED = Color3.fromRGB(255, 215, 0), -- Golden when currently equipped
	PAD_COLOR_UNLOCKED = Color3.fromRGB(0, 255, 0), -- Lime Green when unlocked and equippable
	PAD_COLOR_LOCKED = Color3.fromRGB(255, 50, 50), -- Red when locked (not enough speed)
}

function ShoeData.getShoe(id: string): ShoeDefinition?
	return ShoeCatalog[id] or ShoeCatalog["Default"]
end

function ShoeData.getShoeByIndex(index: number): ShoeDefinition?
	for _, shoe in pairs(ShoeCatalog) do
		if shoe.Index == index then
			return shoe
		end
	end
	return nil
end

--[[
    Parses model names like "Shoe Area 5" or "Shoe Area 10" and returns matching config
]]
function ShoeData.getShoeByAreaName(areaName: string): ShoeDefinition?
	-- Extract digits from name
	local numStr = string.match(areaName, "%d+")
	if numStr then
		local index = tonumber(numStr)
		if index then
			return ShoeData.getShoeByIndex(index)
		end
	end
	return nil
end

return ShoeData
