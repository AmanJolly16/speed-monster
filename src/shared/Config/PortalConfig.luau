--!strict
--[[
    PortalConfig.luau
    Centralized configuration for In-World Teleport Portals across:
    1. MAIN MAP <-> Frost Obby (Entry & Exit)
    2. MAIN MAP <-> Grass Course Obby (Entry & Exit)
    3. Treadmill Island -> MAIN MAP (Random SpawnLocation)
    4. HUD / Direct Teleports -> Treadmill Island
    Also configures Obby water/hazard respawn routing and arrival debounces.
]]

export type PortalRoute = {
	Id: string,
	DisplayName: string,
	PromptText: string,
	SourceZone: string, -- e.g. "MAIN_MAP", "FROST_OBBY", "GRASS_COURSE_OBBY", "TREADMILL_ISLAND", "ANY"
	TriggerPartNames: { string }?,
	TargetZone: string,
	TargetPartNames: { string },
	PickRandomTarget: boolean?,
	IsEntryGate: boolean?,
	ArrivalDebounce: number?,
	RequiredRebirths: number?,
}

export type ObbyDefinition = {
	ZoneId: string,
	DisplayName: string,
	EntryPartNames: { string },
	MinYThreshold: number?,
}

local ROUTES: { [string]: PortalRoute } = {
	["MAIN_TO_FROST"] = {
		Id = "MAIN_TO_FROST",
		DisplayName = "Frost Obby",
		PromptText = "Do you want to go to the Frost Obby?",
		SourceZone = "MAIN_MAP",
		TriggerPartNames = {
			"Frost Obby Portal Area",
			"FrostObbyPortalArea",
		},
		TargetZone = "FROST_OBBY",
		TargetPartNames = {
			"Frost Course Portal Area Entry",
			"FrostCoursePortalAreaEntry",
		},
		RequiredRebirths = 0,
	},

	["FROST_ENTRY_TO_MAIN"] = {
		Id = "FROST_ENTRY_TO_MAIN",
		DisplayName = "City",
		PromptText = "Do you want to go to the city?",
		SourceZone = "FROST_OBBY",
		TriggerPartNames = {
			"Frost Course Portal Area Entry",
			"FrostCoursePortalAreaEntry",
		},
		TargetZone = "MAIN_MAP",
		TargetPartNames = {
			"Frost Obby Portal Area",
			"FrostObbyPortalArea",
		},
		IsEntryGate = true,
		ArrivalDebounce = 5.0,
		RequiredRebirths = 0,
	},

	["FROST_EXIT_TO_MAIN"] = {
		Id = "FROST_EXIT_TO_MAIN",
		DisplayName = "City",
		PromptText = "Do you want to go to the city?",
		SourceZone = "FROST_OBBY",
		TriggerPartNames = {
			"Frost Course Portal Area Exit",
			"FrostCoursePortalAreaExit",
		},
		TargetZone = "MAIN_MAP",
		TargetPartNames = {
			"Frost Obby Portal Area",
			"FrostObbyPortalArea",
		},
		RequiredRebirths = 0,
	},

	["MAIN_TO_GRASS"] = {
		Id = "MAIN_TO_GRASS",
		DisplayName = "Grass Course",
		PromptText = "Do you want to go to the Grass Course?",
		SourceZone = "MAIN_MAP",
		TriggerPartNames = {
			"PORTAL AREA GRASS COURSE",
			"Portal Area Grass Course",
			"PortalAreaGrassCourse",
		},
		TargetZone = "GRASS_COURSE_OBBY",
		TargetPartNames = {
			"Grass Course Portal Area Entry",
			"GrassCoursePortalAreaEntry",
		},
		RequiredRebirths = 0,
	},

	["GRASS_ENTRY_TO_MAIN"] = {
		Id = "GRASS_ENTRY_TO_MAIN",
		DisplayName = "City",
		PromptText = "Do you want to go to the city?",
		SourceZone = "GRASS_COURSE_OBBY",
		TriggerPartNames = {
			"Grass Course Portal Area Entry",
			"GrassCoursePortalAreaEntry",
		},
		TargetZone = "MAIN_MAP",
		TargetPartNames = {
			"PORTAL AREA GRASS COURSE",
			"Portal Area Grass Course",
			"PortalAreaGrassCourse",
		},
		IsEntryGate = true,
		ArrivalDebounce = 5.0,
		RequiredRebirths = 0,
	},

	["GRASS_EXIT_TO_MAIN"] = {
		Id = "GRASS_EXIT_TO_MAIN",
		DisplayName = "City",
		PromptText = "Do you want to go to the city?",
		SourceZone = "GRASS_COURSE_OBBY",
		TriggerPartNames = {
			"Grass Course Portal Area Exit",
			"GrassCoursePortalAreaExit",
		},
		TargetZone = "MAIN_MAP",
		TargetPartNames = {
			"PORTAL AREA GRASS COURSE",
			"Portal Area Grass Course",
			"PortalAreaGrassCourse",
		},
		RequiredRebirths = 0,
	},

	["TREADMILL_TO_MAIN"] = {
		Id = "TREADMILL_TO_MAIN",
		DisplayName = "City",
		PromptText = "Do you want to go to the city?",
		SourceZone = "TREADMILL_ISLAND",
		TriggerPartNames = {
			"Treadmill island portal area",
			"TreadmillIslandPortalArea",
			"Treadmill island portal area ",
		},
		TargetZone = "MAIN_MAP",
		TargetPartNames = { "SpawnLocation" },
		PickRandomTarget = true,
		RequiredRebirths = 0,
	},

	["HUD_TO_TREADMILL"] = {
		Id = "HUD_TO_TREADMILL",
		DisplayName = "Treadmill Island",
		PromptText = "Do you want to go to Treadmill Island?",
		SourceZone = "ANY",
		TargetZone = "TREADMILL_ISLAND",
		TargetPartNames = {
			"Treadmill island portal area",
			"TreadmillIslandPortalArea",
		},
		RequiredRebirths = 0,
	},
}

local OBBY_DEFINITIONS: { [string]: ObbyDefinition } = {
	["FROST_OBBY"] = {
		ZoneId = "FROST_OBBY",
		DisplayName = "Frost Obby",
		EntryPartNames = {
			"Frost Course Portal Area Entry",
			"FrostCoursePortalAreaEntry",
		},
		MinYThreshold = -100,
	},
	["GRASS_COURSE_OBBY"] = {
		ZoneId = "GRASS_COURSE_OBBY",
		DisplayName = "Grass Course Obby",
		EntryPartNames = {
			"Grass Course Portal Area Entry",
			"GrassCoursePortalAreaEntry",
		},
		MinYThreshold = -100,
	},
}

local HAZARD_NAME_PATTERNS = {
	"water",
	"hazard",
	"kill",
	"death",
	"spike",
	"acid",
	"void",
}

local PortalConfig = {
	ROUTES = ROUTES,
	OBBY_DEFINITIONS = OBBY_DEFINITIONS,
	HAZARD_NAME_PATTERNS = HAZARD_NAME_PATTERNS,

	-- Debounces & Timings
	REJECTION_DEBOUNCE_SECONDS = 3.0,
	ENTRY_ARRIVAL_LOCK_SECONDS = 5.0,
	DEFAULT_TELEPORT_DEBOUNCE_SECONDS = 1.5,
	TELEPORT_Y_CLEARANCE = 3.5,
}

function PortalConfig.getRoute(routeId: string): PortalRoute?
	return ROUTES[routeId]
end

--[[
    Finds a matching PortalRoute given a touched part/model and current active zone.
    Allows "Reward Area" parts inside portal models to match their portal routes, while strictly excluding Chests.
]]
function PortalConfig.findRouteByPart(inst: Instance, currentZoneId: string?): PortalRoute?
	-- 1. Explicit exclusion: If inst or ANY ancestor is a Chest model, it is strictly NOT a portal!
	local curr: Instance? = inst
	while curr and curr ~= Workspace and curr ~= game do
		local cName = string.lower(curr.Name)
		if (cName == "chest" or cName == "groupchest" or cName == "obbychest") and not string.find(cName, "portal") then
			return nil
		end
		curr = curr.Parent
	end

	local cleanInstName = string.lower(string.gsub(inst.Name, "%s+", ""))

	-- 2. Match with zone filter
	for _, route in pairs(ROUTES) do
		if route.TriggerPartNames then
			for _, trigger in ipairs(route.TriggerPartNames) do
				local cleanTrigger = string.lower(string.gsub(trigger, "%s+", ""))
				local isMatch = (cleanInstName == cleanTrigger)
				if not isMatch then
					curr = inst.Parent
					while curr and curr ~= Workspace and curr ~= game do
						if string.lower(string.gsub(curr.Name, "%s+", "")) == cleanTrigger then
							isMatch = true
							break
						end
						curr = curr.Parent
					end
				end

				if isMatch then
					local matchesZone = (route.SourceZone == "ANY") or (currentZoneId == nil) or (route.SourceZone == currentZoneId)
					if matchesZone then
						return route
					end
				end
			end
		end
	end

	-- 3. Fallback without zone filter
	for _, route in pairs(ROUTES) do
		if route.TriggerPartNames then
			for _, trigger in ipairs(route.TriggerPartNames) do
				local cleanTrigger = string.lower(string.gsub(trigger, "%s+", ""))
				local isMatch = (cleanInstName == cleanTrigger)
				if not isMatch then
					curr = inst.Parent
					while curr and curr ~= Workspace and curr ~= game do
						if string.lower(string.gsub(curr.Name, "%s+", "")) == cleanTrigger then
							isMatch = true
							break
						end
						curr = curr.Parent
					end
				end

				if isMatch then
					return route
				end
			end
		end
	end

	return nil
end

--[[
    Checks if a part name matches common obby hazard/water keywords.
]]
function PortalConfig.isHazardPart(part: Instance): boolean
	local nameLower = string.lower(part.Name)
	for _, pattern in ipairs(HAZARD_NAME_PATTERNS) do
		if string.find(nameLower, pattern, 1, true) then
			return true
		end
	end
	return false
end

--[[
    Checks if a part or its ancestor belongs to an Obby course.
]]
function PortalConfig.isObbyPart(inst: Instance): boolean
	local curr: Instance? = inst
	while curr and curr ~= Workspace and curr ~= game do
		local nameLower = string.lower(curr.Name)
		if string.find(nameLower, "frost") or string.find(nameLower, "grass") then
			if string.find(nameLower, "obby") or string.find(nameLower, "course") then
				return true
			end
		end
		if string.find(nameLower, "obby") then
			return true
		end
		curr = curr.Parent
	end
	return false
end

--[[
    Checks if a part or its ancestor belongs to a Race Map (e.g. Magma Race Map).
]]
function PortalConfig.isRacePart(inst: Instance): boolean
	local curr: Instance? = inst
	while curr and curr ~= Workspace and curr ~= game do
		local nameLower = string.lower(curr.Name)
		if string.find(nameLower, "race") or string.find(nameLower, "magma") then
			return true
		end
		curr = curr.Parent
	end
	return false
end

--[[
    Checks if a part is a lava / magma surface.
]]
function PortalConfig.isLavaPart(part: Instance): boolean
	local nameLower = string.lower(part.Name)
	if string.find(nameLower, "lava", 1, true) or string.find(nameLower, "magma", 1, true) then
		return true
	end
	if part:IsA("BasePart") and (part.Material == Enum.Material.CrackedLava or part.Material == Enum.Material.Basalt) then
		return true
	end
	return false
end

--[[
    Checks if a zone ID corresponds to an active Obby.
]]
function PortalConfig.isObbyZone(zoneId: string): boolean
	return OBBY_DEFINITIONS[zoneId] ~= nil
end

--[[
    Gets the ObbyDefinition for a zone ID.
]]
function PortalConfig.getObby(zoneId: string): ObbyDefinition?
	return OBBY_DEFINITIONS[zoneId]
end

return PortalConfig
