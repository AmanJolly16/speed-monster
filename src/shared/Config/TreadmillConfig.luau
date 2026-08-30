--!strict
--[[
    TreadmillConfig.luau
    Exact catalog and balancing for all TreadmillIsland models:
    - BlackTreadmill (Starter / 0 Rebirths)
    - BlueTreadmill (1 Rebirth)
    - GreenTreadmill (3 Rebirths)
    - RedTreadmill (6 Rebirths)
    - PurpleTreadmill (10 Rebirths)
    - SilverTreadmillRobux (Robux Tier 1 DevProduct)
    - GoldenTreadmillRobux (Robux Tier 2 DevProduct)
    - MagentaTreadmillRobux (Robux Tier 3 DevProduct)
]]

export type TreadmillDefinition = {
	Id: string,
	DisplayName: string,
	Aliases: { string },
	StepsPerSecond: number, -- How many steps awarded per second (e.g. 5 = 5 steps/sec)
	BaseSpeedPerStep: number, -- Base speed granted per step before player multipliers
	RequiredRebirths: number, -- Minimum rebirths required to use (for free progression treadmills)
	IsRobux: boolean, -- Whether this treadmill requires a one-time DevProduct purchase
	DevProductId: number, -- Roblox Developer Product ID (paste your Product ID from Studio/Dashboard)
	RobuxPrice: number?, -- Display price in Robux
	Description: string,
}

local TREADMILL_CATALOG: { [string]: TreadmillDefinition } = {
	-- 1. Free Progression Treadmills
	["BlackTreadmill"] = {
		Id = "BlackTreadmill",
		DisplayName = "Black Treadmill",
		Aliases = { "BlackTreadmill", "Black Treadmill", "Starter", "Basic" },
		StepsPerSecond = 2, -- 1 step every 500ms
		BaseSpeedPerStep = 1,
		RequiredRebirths = 0,
		IsRobux = false,
		DevProductId = 0,
		Description = "Starter treadmill granting 2 steps per second.",
	},
	["BlueTreadmill"] = {
		Id = "BlueTreadmill",
		DisplayName = "Blue Treadmill",
		Aliases = { "BlueTreadmill", "Blue Treadmill" },
		StepsPerSecond = 4, -- 1 step every 250ms
		BaseSpeedPerStep = 1,
		RequiredRebirths = 1,
		IsRobux = false,
		DevProductId = 0,
		Description = "Rapid blue treadmill granting 4 steps per second (Requires 1 Rebirth).",
	},
	["GreenTreadmill"] = {
		Id = "GreenTreadmill",
		DisplayName = "Green Treadmill",
		Aliases = { "GreenTreadmill", "Green Treadmill" },
		StepsPerSecond = 7, -- ~1 step every 142ms
		BaseSpeedPerStep = 1,
		RequiredRebirths = 3,
		IsRobux = false,
		DevProductId = 0,
		Description = "Emerald treadmill granting 7 steps per second (Requires 3 Rebirths).",
	},
	["RedTreadmill"] = {
		Id = "RedTreadmill",
		DisplayName = "Red Treadmill",
		Aliases = { "RedTreadmill", "Red Treadmill" },
		StepsPerSecond = 10, -- 1 step every 100ms
		BaseSpeedPerStep = 1,
		RequiredRebirths = 6,
		IsRobux = false,
		DevProductId = 0,
		Description = "High-speed red treadmill granting 10 steps per second (Requires 6 Rebirths).",
	},
	["PurpleTreadmill"] = {
		Id = "PurpleTreadmill",
		DisplayName = "Purple Treadmill",
		Aliases = { "PurpleTreadmill", "Purple Treadmill" },
		StepsPerSecond = 15, -- 1 step every 66ms
		BaseSpeedPerStep = 1,
		RequiredRebirths = 10,
		IsRobux = false,
		DevProductId = 0,
		Description = "Plasma purple treadmill granting 15 steps per second (Requires 10 Rebirths).",
	},

	-- 2. Premium Robux DevProduct Treadmills
	["SilverTreadmillRobux"] = {
		Id = "SilverTreadmillRobux",
		DisplayName = "Silver Treadmill (Robux)",
		Aliases = { "SilverTreadmillRobux", "Silver Treadmill", "Silver" },
		StepsPerSecond = 15,
		BaseSpeedPerStep = 2,
		RequiredRebirths = 0,
		IsRobux = true,
		DevProductId = 0, -- Set your DevProduct ID here
		RobuxPrice = 99,
		Description = "Silver VIP Treadmill granting 15 steps/sec with 2x base efficiency!",
	},
	["GoldenTreadmillRobux"] = {
		Id = "GoldenTreadmillRobux",
		DisplayName = "Golden Treadmill (Robux)",
		Aliases = { "GoldenTreadmillRobux", "Golden Treadmill", "Gold Treadmill" },
		StepsPerSecond = 25,
		BaseSpeedPerStep = 2,
		RequiredRebirths = 0,
		IsRobux = true,
		DevProductId = 0, -- Set your DevProduct ID here
		RobuxPrice = 249,
		Description = "Golden VIP Treadmill granting 25 steps/sec with 2x base efficiency!",
	},
	["MagentaTreadmillRobux"] = {
		Id = "MagentaTreadmillRobux",
		DisplayName = "Magenta Treadmill (Robux)",
		Aliases = { "MagentaTreadmillRobux", "Magenta Treadmill", "Magenta" },
		StepsPerSecond = 40,
		BaseSpeedPerStep = 3,
		RequiredRebirths = 0,
		IsRobux = true,
		DevProductId = 0, -- Set your DevProduct ID here
		RobuxPrice = 499,
		Description = "Ultimate Magenta Treadmill granting 40 steps/sec with 3x base efficiency!",
	},
}

local DEFAULT_TREADMILL: TreadmillDefinition = TREADMILL_CATALOG["BlackTreadmill"]

local TreadmillConfig = {
	TREADMILLS = TREADMILL_CATALOG,
	DEFAULT = DEFAULT_TREADMILL,
	CONVEYOR_BELT_NAME = "ConveyorBelt",
	TICK_FREQUENCY = 20,
}

--[[
    Finds matching TreadmillDefinition by model name or keyword pattern.
    Example: "GoldenTreadmillRobux" -> GoldenTreadmillRobux definition
]]
function TreadmillConfig.getTreadmillConfig(modelName: string): TreadmillDefinition
	local cleanName = string.lower(string.gsub(modelName, "%s+", ""))

	-- Direct ID match
	for id, def in pairs(TREADMILL_CATALOG) do
		local cleanId = string.lower(string.gsub(id, "%s+", ""))
		if cleanId == cleanName then
			return def
		end
	end

	-- Alias match
	for _, def in pairs(TREADMILL_CATALOG) do
		for _, alias in ipairs(def.Aliases) do
			local cleanAlias = string.lower(string.gsub(alias, "%s+", ""))
			if string.find(cleanName, cleanAlias, 1, true) or string.find(cleanAlias, cleanName, 1, true) then
				return def
			end
		end
	end

	-- Keyword fallbacks
	if string.find(cleanName, "magenta") then
		return TREADMILL_CATALOG["MagentaTreadmillRobux"]
	elseif string.find(cleanName, "gold") then
		return TREADMILL_CATALOG["GoldenTreadmillRobux"]
	elseif string.find(cleanName, "silver") then
		return TREADMILL_CATALOG["SilverTreadmillRobux"]
	elseif string.find(cleanName, "purple") then
		return TREADMILL_CATALOG["PurpleTreadmill"]
	elseif string.find(cleanName, "red") then
		return TREADMILL_CATALOG["RedTreadmill"]
	elseif string.find(cleanName, "green") then
		return TREADMILL_CATALOG["GreenTreadmill"]
	elseif string.find(cleanName, "blue") then
		return TREADMILL_CATALOG["BlueTreadmill"]
	elseif string.find(cleanName, "black") then
		return TREADMILL_CATALOG["BlackTreadmill"]
	end

	return DEFAULT_TREADMILL
end

--[[
    Finds matching TreadmillDefinition by Developer Product ID.
]]
function TreadmillConfig.getByDevProductId(productId: number): TreadmillDefinition?
	if productId <= 0 then
		return nil
	end
	for _, def in pairs(TREADMILL_CATALOG) do
		if def.DevProductId == productId then
			return def
		end
	end
	return nil
end

return TreadmillConfig
