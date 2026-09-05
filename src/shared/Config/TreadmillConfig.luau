--!strict
--[[
    TreadmillConfig.luau
    Exact catalog and balancing for all TreadmillIsland models:
    From Left to Right (as per Island Layout):
    1. GreenTreadmill: 1x Multiplier (Starter / 0 Rebirths, 2 steps/sec)
    2. BlueTreadmill: 2x Multiplier (1 Rebirth, 4 steps/sec)
    3. RedTreadmill: 4x Multiplier (3 Rebirths, 6 steps/sec)
    4. BlackTreadmill: 6x Multiplier (6 Rebirths, 8 steps/sec)
    5. PurpleTreadmill: 10x Multiplier (10 Rebirths, 12 steps/sec)
    6. SilverTreadmillRobux: 5x Multiplier (Robux Tier 1 DevProduct, 15 steps/sec)
    7. MagentaTreadmillRobux / Pink: 20x Multiplier (Robux Tier 2 DevProduct, 25 steps/sec)
    8. GoldenTreadmillRobux: 50x Multiplier (Robux Tier 3 DevProduct, 40 steps/sec)
]]

export type TreadmillDefinition = {
	Id: string,
	DisplayName: string,
	Aliases: { string },
	StepsPerSecond: number, -- How many steps awarded per second (e.g. 5 = 5 steps/sec)
	PopupsPerSecond: number, -- How many floating UI popups to spawn per second (2-3 slow, 5-7 mid, 10-12 fast)
	BaseSpeedPerStep: number, -- Multiplier granted per step before player multipliers (1x, 2x, 4x, 6x, 10x, 5x, 20x, 50x)
	RequiredRebirths: number, -- Minimum rebirths required to use (for free progression treadmills)
	IsRobux: boolean, -- Whether this treadmill requires a one-time DevProduct purchase
	DevProductId: number, -- Roblox Developer Product ID (paste your Product ID from Studio/Dashboard)
	RobuxPrice: number?, -- Display price in Robux
	Description: string,
}

local TREADMILL_CATALOG: { [string]: TreadmillDefinition } = {
	-- 1. Free Progression Treadmills (Left-to-Right in Island Area)
	["GreenTreadmill"] = {
		Id = "GreenTreadmill",
		DisplayName = "Green Treadmill",
		Aliases = { "GreenTreadmill", "Green Treadmill", "Green", "Starter", "Basic" },
		StepsPerSecond = 2, -- 1 step every 500ms
		PopupsPerSecond = 2, -- 2 popups/sec
		BaseSpeedPerStep = 1, -- 1x Multiplier
		RequiredRebirths = 0,
		IsRobux = false,
		DevProductId = 0,
		Description = "Starter emerald treadmill granting 1x speed multiplier (2 steps/sec).",
	},
	["BlueTreadmill"] = {
		Id = "BlueTreadmill",
		DisplayName = "Blue Treadmill",
		Aliases = { "BlueTreadmill", "Blue Treadmill", "Blue", "CyanTreadmill" },
		StepsPerSecond = 4, -- 1 step every 250ms
		PopupsPerSecond = 3, -- 3 popups/sec
		BaseSpeedPerStep = 2, -- 2x Multiplier
		RequiredRebirths = 2,
		IsRobux = false,
		DevProductId = 0,
		Description = "Rapid blue treadmill granting 2x speed multiplier (Requires 2 Rebirths).",
	},
	["RedTreadmill"] = {
		Id = "RedTreadmill",
		DisplayName = "Red Treadmill",
		Aliases = { "RedTreadmill", "Red Treadmill", "Red" },
		StepsPerSecond = 6, -- 1 step every 166ms
		PopupsPerSecond = 4, -- 4 popups/sec
		BaseSpeedPerStep = 4, -- 4x Multiplier
		RequiredRebirths = 4,
		IsRobux = false,
		DevProductId = 0,
		Description = "Blazing red treadmill granting 4x speed multiplier (Requires 4 Rebirths).",
	},
	["BlackTreadmill"] = {
		Id = "BlackTreadmill",
		DisplayName = "Black Treadmill",
		Aliases = { "BlackTreadmill", "Black Treadmill", "Black" },
		StepsPerSecond = 8, -- 1 step every 125ms
		PopupsPerSecond = 5, -- 5 popups/sec
		BaseSpeedPerStep = 6, -- 6x Multiplier
		RequiredRebirths = 6,
		IsRobux = false,
		DevProductId = 0,
		Description = "Shadow black treadmill granting 6x speed multiplier (Requires 6 Rebirths).",
	},
	["PurpleTreadmill"] = {
		Id = "PurpleTreadmill",
		DisplayName = "Purple Treadmill",
		Aliases = { "PurpleTreadmill", "Purple Treadmill", "Purple" },
		StepsPerSecond = 12, -- 1 step every 83ms
		PopupsPerSecond = 6, -- 6 popups/sec
		BaseSpeedPerStep = 10, -- 10x Multiplier
		RequiredRebirths = 10,
		IsRobux = false,
		DevProductId = 0,
		Description = "Cosmic purple treadmill granting 10x speed multiplier (Requires 10 Rebirths).",
	},

	-- 2. Premium Robux DevProduct Treadmills
	["SilverTreadmillRobux"] = {
		Id = "SilverTreadmillRobux",
		DisplayName = "Silver Treadmill (Robux)",
		Aliases = { "SilverTreadmillRobux", "Silver Treadmill", "Silver", "SilverTreadmill" },
		StepsPerSecond = 15,
		PopupsPerSecond = 6, -- 6 popups/sec
		BaseSpeedPerStep = 5, -- 5x Multiplier
		RequiredRebirths = 0,
		IsRobux = true,
		DevProductId = 1963633819,
		RobuxPrice = 99,
		Description = "Silver VIP Treadmill granting 15 steps/sec with 5x speed multiplier!",
	},
	["MagentaTreadmillRobux"] = {
		Id = "MagentaTreadmillRobux",
		DisplayName = "Purple / Magenta Treadmill (Robux)",
		Aliases = {
			"MagentaTreadmillRobux",
			"Magenta Treadmill",
			"Magenta",
			"PinkTreadmillRobux",
			"Pink Treadmill",
			"Pink",
			"PurpleRobuxTreadmill",
			"PurpleTreadmillRobux",
			"PurpleTreadmill",
		},
		StepsPerSecond = 25,
		PopupsPerSecond = 7, -- 7 popups/sec
		BaseSpeedPerStep = 20, -- 20x Multiplier
		RequiredRebirths = 0,
		IsRobux = true,
		DevProductId = 1963225931,
		RobuxPrice = 249,
		Description = "Neon Purple/Magenta VIP Treadmill granting 25 steps/sec with 20x speed multiplier!",
	},
	["GoldenTreadmillRobux"] = {
		Id = "GoldenTreadmillRobux",
		DisplayName = "Golden Treadmill (Robux)",
		Aliases = { "GoldenTreadmillRobux", "Golden Treadmill", "Gold Treadmill", "Gold", "Golden" },
		StepsPerSecond = 40,
		PopupsPerSecond = 8, -- 8 popups/sec (Max cap)
		BaseSpeedPerStep = 50, -- 50x Multiplier
		RequiredRebirths = 0,
		IsRobux = true,
		DevProductId = 1966213565,
		RobuxPrice = 499,
		Description = "Supreme Golden VIP Treadmill granting 40 steps/sec with 50x speed multiplier!",
	},
}

local DEFAULT_TREADMILL: TreadmillDefinition = TREADMILL_CATALOG["GreenTreadmill"]

local TreadmillConfig = {
	TREADMILLS = TREADMILL_CATALOG,
	DEFAULT = DEFAULT_TREADMILL,
	CONVEYOR_BELT_NAME = "ConveyorBelt",
	TICK_FREQUENCY = 20,
}

--[[
    Finds matching TreadmillDefinition by model name or keyword pattern.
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

	-- Keyword fallbacks (order matters: check Robux prefixes first)
	if string.find(cleanName, "magenta") or string.find(cleanName, "pink") then
		return TREADMILL_CATALOG["MagentaTreadmillRobux"]
	elseif string.find(cleanName, "gold") then
		return TREADMILL_CATALOG["GoldenTreadmillRobux"]
	elseif string.find(cleanName, "silver") then
		return TREADMILL_CATALOG["SilverTreadmillRobux"]
	elseif string.find(cleanName, "purple") then
		return TREADMILL_CATALOG["PurpleTreadmill"]
	elseif string.find(cleanName, "black") then
		return TREADMILL_CATALOG["BlackTreadmill"]
	elseif string.find(cleanName, "red") then
		return TREADMILL_CATALOG["RedTreadmill"]
	elseif string.find(cleanName, "blue") or string.find(cleanName, "cyan") then
		return TREADMILL_CATALOG["BlueTreadmill"]
	elseif string.find(cleanName, "green") then
		return TREADMILL_CATALOG["GreenTreadmill"]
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
