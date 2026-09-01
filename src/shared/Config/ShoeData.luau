--!strict
--[[
    ShoeData.luau
    Centralized configuration for all 10 shoe stations on TreadMillIsland (FULL SHOE AREA -> Shoe Areas).
    Multipliers and speed requirements:
    1. 1x - Free (0 Speed)
    2. 2x - 100 Speed
    3. 2.5x - Robux
    4. 3x - 500 Speed
    5. 4x - 2,000 Speed (2k)
    6. 6x - 10,000 Speed (10k)
    7. 8x - 25,000 Speed (25k)
    8. 10x - 50,000 Speed (50k)
    9. 15x - 250,000 Speed (250k)
    10. 20x - 1,000,000 Speed (1m)
    Shoes auto-equip as soon as a higher-tier shoe becomes available.
    Upon Rebirth (when Speed resets to 0), equipped shoes automatically revert to Default.
]]

export type ShoeDefinition = {
	Id: string,
	Index: number, -- 1 to 10 matching "Shoe Area 1" through "Shoe Area 10"
	DisplayName: string,
	RequiredSpeed: number, -- Minimum Speed stat needed to equip
	Multiplier: number, -- Speed multiplier applied in MultiplierUtil (e.g. 2.0 = 2x speed per step)
	IsRobux: boolean?,
	RobuxPrice: number?,
	DevProductId: number?,
	Description: string,
}

local ShoeCatalog: { [string]: ShoeDefinition } = {
	["Default"] = {
		Id = "Default",
		Index = 0,
		DisplayName = "Default Shoes",
		RequiredSpeed = 0,
		Multiplier = 1.0,
		IsRobux = false,
		Description = "Standard everyday shoes.",
	},
	["Shoe_1"] = {
		Id = "Shoe_1",
		Index = 1,
		DisplayName = "Starter Sneakers",
		RequiredSpeed = 0,
		Multiplier = 1.0, -- 1x (Free)
		IsRobux = false,
		Description = "Free starter shoes with base 1.0x speed.",
	},
	["Shoe_2"] = {
		Id = "Shoe_2",
		Index = 2,
		DisplayName = "Runner Spikes",
		RequiredSpeed = 100,
		Multiplier = 2.0, -- 2x (100 Speed)
		IsRobux = false,
		Description = "Aerodynamic track spikes granting 2.0x speed multiplier.",
	},
	["Shoe_3"] = {
		Id = "Shoe_3",
		Index = 3,
		DisplayName = "VIP Turbo Striders",
		RequiredSpeed = 0,
		Multiplier = 2.5, -- 2.5x (Robux)
		IsRobux = true,
		RobuxPrice = 99,
		DevProductId = 0,
		Description = "Exclusive VIP running shoes delivering 2.5x speed multiplier.",
	},
	["Shoe_4"] = {
		Id = "Shoe_4",
		Index = 4,
		DisplayName = "Plasma Dashers",
		RequiredSpeed = 500,
		Multiplier = 3.0, -- 3x (500 Speed)
		IsRobux = false,
		Description = "Plasma-infused sneakers granting 3.0x speed multiplier.",
	},
	["Shoe_5"] = {
		Id = "Shoe_5",
		Index = 5,
		DisplayName = "Cyber Jets",
		RequiredSpeed = 2000,
		Multiplier = 4.0, -- 4x (2k Speed)
		IsRobux = false,
		Description = "Rocket-assisted futuristic boots delivering 4.0x speed multiplier.",
	},
	["Shoe_6"] = {
		Id = "Shoe_6",
		Index = 6,
		DisplayName = "Inferno Kicks",
		RequiredSpeed = 10000,
		Multiplier = 6.0, -- 6x (10k Speed)
		IsRobux = false,
		Description = "Blazing flame runners granting 6.0x speed multiplier.",
	},
	["Shoe_7"] = {
		Id = "Shoe_7",
		Index = 7,
		DisplayName = "Lightning Boosters",
		RequiredSpeed = 25000,
		Multiplier = 8.0, -- 8x (25k Speed)
		IsRobux = false,
		Description = "Electrified storm shoes granting 8.0x speed multiplier.",
	},
	["Shoe_8"] = {
		Id = "Shoe_8",
		Index = 8,
		DisplayName = "Quantum Striders",
		RequiredSpeed = 50000,
		Multiplier = 10.0, -- 10x (50k Speed)
		IsRobux = false,
		Description = "Subatomic warp boots granting 10.0x speed multiplier.",
	},
	["Shoe_9"] = {
		Id = "Shoe_9",
		Index = 9,
		DisplayName = "Celestial Walkers",
		RequiredSpeed = 250000,
		Multiplier = 15.0, -- 15x (250k Speed)
		IsRobux = false,
		Description = "Cosmic anti-gravity boots delivering 15.0x speed multiplier.",
	},
	["Shoe_10"] = {
		Id = "Shoe_10",
		Index = 10,
		DisplayName = "Godspeed Boots",
		RequiredSpeed = 1000000,
		Multiplier = 20.0, -- 20x (1m Speed)
		IsRobux = false,
		Description = "Divine velocity boots granting a massive 20.0x speed multiplier!",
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
	local numStr = string.match(areaName, "%d+")
	if numStr then
		local index = tonumber(numStr)
		if index then
			return ShoeData.getShoeByIndex(index)
		end
	end
	return nil
end

--[[
    Finds the highest-multiplier shoe that a player is currently eligible to equip.
]]
function ShoeData.getBestEligibleShoe(speedStat: number, ownedShoes: { [string]: boolean }?): ShoeDefinition
	local bestShoe = ShoeCatalog["Shoe_1"] or ShoeCatalog["Default"]
	local owned = ownedShoes or {}

	for _, shoe in ipairs(OrderedShoes) do
		local isEligible = false
		if shoe.IsRobux == true then
			isEligible = owned[shoe.Id] == true
		else
			isEligible = speedStat >= shoe.RequiredSpeed
		end

		if isEligible and shoe.Multiplier > bestShoe.Multiplier then
			bestShoe = shoe
		end
	end

	return bestShoe
end

return ShoeData
