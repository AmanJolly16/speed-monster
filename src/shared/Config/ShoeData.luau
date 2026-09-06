--!strict
--[[
    ShoeData.luau
    Centralized configuration for all 20 Shoe Progression Tiers.
    Defines RequiredSpeed thresholds, Multipliers, Robux flags, and pad colors.
]]

export type ShoeDefinition = {
	Id: string,
	Index: number,
	DisplayName: string,
	RequiredSpeed: number,
	Multiplier: number,
	IsRobux: boolean,
	RobuxProductId: number?,
	Description: string,
}

local ShoeCatalog: { [string]: ShoeDefinition } = {
	["Default"] = {
		Id = "Default",
		Index = 1,
		DisplayName = "Starter Sneakers",
		RequiredSpeed = 0,
		Multiplier = 1.0, -- 1x (Free Starter)
		IsRobux = false,
		Description = "Standard beginner sneakers granting a 1.0x base multiplier.",
	},
	["Shoe_1"] = {
		Id = "Shoe_1",
		Index = 1,
		DisplayName = "Starter Sneakers",
		RequiredSpeed = 0,
		Multiplier = 1.0, -- 1x (Free)
		IsRobux = false,
		Description = "Standard beginner sneakers granting a 1.0x base multiplier.",
	},
	["Shoe_2"] = {
		Id = "Shoe_2",
		Index = 2,
		DisplayName = "Runner Spikes",
		RequiredSpeed = 100,
		Multiplier = 2.0, -- 2x (100 Speed)
		IsRobux = false,
		Description = "Lightweight track spikes granting 2.0x speed multiplier.",
	},
	["Shoe_3"] = {
		Id = "Shoe_3",
		Index = 3,
		DisplayName = "VIP Turbo Striders",
		RequiredSpeed = 0,
		Multiplier = 4.0, -- 4x (Starter Pack Robux Exclusive)
		IsRobux = true,
		RobuxProductId = 1968013303,
		Description = "Premium turbo runners granting 4.0x speed multiplier permanently.",
	},
	["TurboStrider"] = {
		Id = "Shoe_3",
		Index = 3,
		DisplayName = "VIP Turbo Striders",
		RequiredSpeed = 0,
		Multiplier = 4.0,
		IsRobux = true,
		RobuxProductId = 1968013303,
		Description = "Premium turbo runners granting 4.0x speed multiplier permanently.",
	},
	["TurboStriders"] = {
		Id = "Shoe_3",
		Index = 3,
		DisplayName = "VIP Turbo Striders",
		RequiredSpeed = 0,
		Multiplier = 4.0,
		IsRobux = true,
		RobuxProductId = 1968013303,
		Description = "Premium turbo runners granting 4.0x speed multiplier permanently.",
	},
	["VIP Turbo Striders"] = {
		Id = "Shoe_3",
		Index = 3,
		DisplayName = "VIP Turbo Striders",
		RequiredSpeed = 0,
		Multiplier = 4.0,
		IsRobux = true,
		RobuxProductId = 1968013303,
		Description = "Premium turbo runners granting 4.0x speed multiplier permanently.",
	},
	["Shoe_4"] = {
		Id = "Shoe_4",
		Index = 4,
		DisplayName = "Plasma Dashers",
		RequiredSpeed = 500,
		Multiplier = 5.0, -- 5x (500 Speed)
		IsRobux = false,
		Description = "High-energy plasma runners granting 5.0x speed multiplier.",
	},
	["Shoe_5"] = {
		Id = "Shoe_5",
		Index = 5,
		DisplayName = "Cyber Jets",
		RequiredSpeed = 2000,
		Multiplier = 10.0, -- 10x (2k Speed)
		IsRobux = false,
		Description = "Jet-assisted cybernetic sneakers granting 10.0x speed multiplier.",
	},
	["Shoe_6"] = {
		Id = "Shoe_6",
		Index = 6,
		DisplayName = "Inferno Kicks",
		RequiredSpeed = 10000,
		Multiplier = 25.0, -- 25x (10k Speed)
		IsRobux = false,
		Description = "Flaming inferno speed boots granting 25.0x speed multiplier.",
	},
	["Shoe_7"] = {
		Id = "Shoe_7",
		Index = 7,
		DisplayName = "Lightning Boosters",
		RequiredSpeed = 25000,
		Multiplier = 50.0, -- 50x (25k Speed)
		IsRobux = false,
		Description = "Electrified storm shoes granting 50.0x speed multiplier.",
	},
	["Shoe_8"] = {
		Id = "Shoe_8",
		Index = 8,
		DisplayName = "Quantum Striders",
		RequiredSpeed = 50000,
		Multiplier = 100.0, -- 100x (50k Speed)
		IsRobux = false,
		Description = "Subatomic warp boots granting 100.0x speed multiplier.",
	},
	["Shoe_9"] = {
		Id = "Shoe_9",
		Index = 9,
		DisplayName = "Celestial Walkers",
		RequiredSpeed = 250000,
		Multiplier = 250.0, -- 250x (250k Speed)
		IsRobux = false,
		Description = "Cosmic anti-gravity boots delivering 250.0x speed multiplier.",
	},
	["Shoe_10"] = {
		Id = "Shoe_10",
		Index = 10,
		DisplayName = "Godspeed Boots",
		RequiredSpeed = 1000000, -- 1M Speed
		Multiplier = 500.0, -- 500x
		IsRobux = false,
		Description = "Divine velocity boots granting a massive 500.0x speed multiplier!",
	},
	["Shoe_11"] = {
		Id = "Shoe_11",
		Index = 11,
		DisplayName = "Sonic Striders",
		RequiredSpeed = 10000000, -- 10M Speed
		Multiplier = 800.0, -- 800x
		IsRobux = false,
		Description = "Supersonic sound-barrier boots granting an 800.0x speed multiplier!",
	},
	["Shoe_12"] = {
		Id = "Shoe_12",
		Index = 12,
		DisplayName = "Hyper Voiders",
		RequiredSpeed = 100000000, -- 100M Speed
		Multiplier = 1500.0, -- 1,500x
		IsRobux = false,
		Description = "Dimensional void walkers granting a 1,500.0x speed multiplier!",
	},
	["Shoe_13"] = {
		Id = "Shoe_13",
		Index = 13,
		DisplayName = "Galaxy Runners",
		RequiredSpeed = 1000000000, -- 1B Speed
		Multiplier = 3000.0, -- 3,000x
		IsRobux = false,
		Description = "Galactic velocity boots delivering a 3,000.0x speed multiplier!",
	},
	["Shoe_14"] = {
		Id = "Shoe_14",
		Index = 14,
		DisplayName = "Solar Jets",
		RequiredSpeed = 10000000000, -- 10B Speed
		Multiplier = 7500.0, -- 7,500x
		IsRobux = false,
		Description = "Blazing solar propulsion boots granting a 7,500.0x speed multiplier!",
	},
	["Shoe_15"] = {
		Id = "Shoe_15",
		Index = 15,
		DisplayName = "Supernova Boosters",
		RequiredSpeed = 100000000000, -- 100B Speed
		Multiplier = 20000.0, -- 20,000x
		IsRobux = false,
		Description = "Cosmic cataclysmic boots delivering a 20,000.0x speed multiplier!",
	},
	["Shoe_16"] = {
		Id = "Shoe_16",
		Index = 16,
		DisplayName = "Chronos Walkers",
		RequiredSpeed = 1000000000000, -- 1T Speed
		Multiplier = 70000.0, -- 70,000x
		IsRobux = false,
		Description = "Time-bending relativistic boots granting a 70,000.0x speed multiplier!",
	},
	["Shoe_17"] = {
		Id = "Shoe_17",
		Index = 17,
		DisplayName = "Infinity Kicks",
		RequiredSpeed = 10000000000000, -- 10T Speed
		Multiplier = 250000.0, -- 250,000x
		IsRobux = false,
		Description = "Infinite boundless velocity shoes delivering a 250,000.0x speed multiplier!",
	},
	["Shoe_18"] = {
		Id = "Shoe_18",
		Index = 18,
		DisplayName = "Overlord Striders",
		RequiredSpeed = 100000000000000, -- 100T Speed
		Multiplier = 1000000.0, -- 1,000,000x
		IsRobux = false,
		Description = "Dominion supreme shoes granting an astronomical 1,000,000.0x speed multiplier!",
	},
	["Shoe_19"] = {
		Id = "Shoe_19",
		Index = 19,
		DisplayName = "Omni Dashers",
		RequiredSpeed = 1000000000000000, -- 1Q Speed
		Multiplier = 4500000.0, -- 4,500,000x
		IsRobux = false,
		Description = "Omnipresent lightspeed dashers granting a 4,500,000.0x speed multiplier!",
	},
	["Shoe_20"] = {
		Id = "Shoe_20",
		Index = 20,
		DisplayName = "Titanium God Boots",
		RequiredSpeed = 10000000000000000, -- 10Q Speed
		Multiplier = 20000000.0, -- 20,000,000x
		IsRobux = false,
		Description = "Supreme cosmic deity boots delivering an unprecedented 20,000,000.0x speed multiplier!",
	},
}

-- Ordered 1 to 20 for iteration and automatic eligibility upgrades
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
	ShoeCatalog["Shoe_11"],
	ShoeCatalog["Shoe_12"],
	ShoeCatalog["Shoe_13"],
	ShoeCatalog["Shoe_14"],
	ShoeCatalog["Shoe_15"],
	ShoeCatalog["Shoe_16"],
	ShoeCatalog["Shoe_17"],
	ShoeCatalog["Shoe_18"],
	ShoeCatalog["Shoe_19"],
	ShoeCatalog["Shoe_20"],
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
			isEligible = owned[shoe.Id] == true or (shoe.Id == "Shoe_3" and (owned["TurboStrider"] == true or owned["TurboStriders"] == true or owned["VIP Turbo Striders"] == true))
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
