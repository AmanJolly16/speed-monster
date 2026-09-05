--!strict
--[[
    ZoneConfig.luau
    Defines all map zones, island model identifiers, and aliases for client-side
    isolated island rendering and zone culling.
]]

export type ZoneDefinition = {
	Id: string,
	DisplayName: string,
	MapNames: { string },
	IsRaceMap: boolean?,
}

local ZoneConfig = {
	DEFAULT_ZONE_ID = "MAIN_MAP",

	ZONES = {
		MAIN_MAP = {
			Id = "MAIN_MAP",
			DisplayName = "Main Island",
			MapNames = { "MAIN MAP", "MainMap", "Main Map", "ActiveOrbs", "TemporaryEffects", "borders", "Borders" },
			IsRaceMap = false,
		},
		TREADMILL_ISLAND = {
			Id = "TREADMILL_ISLAND",
			DisplayName = "Treadmill Island",
			MapNames = { "TreadMillIsland", "TreadmillIsland", "Treadmill Island" },
			IsRaceMap = false,
		},
		GRASS_COURSE_OBBY = {
			Id = "GRASS_COURSE_OBBY",
			DisplayName = "Grass Course Obby",
			MapNames = { "Grass Course Obby", "GrassCourseObby", "Grass Obby" },
			IsRaceMap = false,
		},
		FROST_OBBY = {
			Id = "FROST_OBBY",
			DisplayName = "Frost Obby",
			MapNames = { "Frost Obby", "FrostObby", "Ice Obby" },
			IsRaceMap = false,
		},
		DESERT_RACE = {
			Id = "DESERT_RACE",
			DisplayName = "Desert Race Course",
			MapNames = { "DesertRaceMap", "DesertRace", "Desert" },
			IsRaceMap = true,
		},
		GRASSLAND_RACE = {
			Id = "GRASSLAND_RACE",
			DisplayName = "Grassland Race Course",
			MapNames = { "GrasslandRaceMap", "GrasslandRace", "Grassland" },
			IsRaceMap = true,
		},
		MAGMA_RACE = {
			Id = "MAGMA_RACE",
			DisplayName = "Magma Race Course",
			MapNames = { "MagmaRaceMap", "MagmaRace", "Magma" },
			IsRaceMap = true,
		},
	} :: { [string]: ZoneDefinition },
}

--[[
    Finds a ZoneDefinition matching a given map model name or ID (case-insensitive).
]]
function ZoneConfig.getZoneForMapName(mapName: string): ZoneDefinition?
	local clean = string.lower(string.gsub(mapName, "%s+", ""))
	for _, zone in pairs(ZoneConfig.ZONES) do
		if string.lower(zone.Id) == string.lower(mapName) then
			return zone
		end
		for _, name in ipairs(zone.MapNames) do
			if string.lower(string.gsub(name, "%s+", "")) == clean then
				return zone
			end
		end
	end
	return nil
end

return ZoneConfig
