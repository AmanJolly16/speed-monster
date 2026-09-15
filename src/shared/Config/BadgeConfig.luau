--!strict
--[[
    BadgeConfig.luau
    Centralized configuration for SpeedMonster Badges.
    Defines badge IDs, thresholds, and requirement types.
]]

export type BadgeRequirementType = "Join" | "TotalSpeed" | "Rebirth"

export type BadgeDefinition = {
	Id: number,
	Name: string,
	Description: string,
	RequirementType: BadgeRequirementType,
	Threshold: number?,
}

local Badges: { [string]: BadgeDefinition } = {
	Welcome = {
		Id = 1410668863496735,
		Name = "Welcome to Speed Monster!",
		Description = "Join the game.",
		RequirementType = "Join",
	},
	Speed25k = {
		Id = 1448232332632307,
		Name = "25k Speed",
		Description = "Earn a total of 25,000 lifetime speed.",
		RequirementType = "TotalSpeed",
		Threshold = 25000,
	},
	Speed500k = {
		Id = 1638919988950862,
		Name = "500k Speed",
		Description = "Earn a total of 500,000 lifetime speed.",
		RequirementType = "TotalSpeed",
		Threshold = 500000,
	},
	Speed1M = {
		Id = 593344845052732,
		Name = "1 Million Speed",
		Description = "Earn a total of 1,000,000 lifetime speed.",
		RequirementType = "TotalSpeed",
		Threshold = 1000000,
	},
	FirstRebirth = {
		Id = 906362971256193,
		Name = "First Rebirth",
		Description = "Complete your first Rebirth.",
		RequirementType = "Rebirth",
		Threshold = 1,
	},
}

local BadgeConfig = {
	Badges = Badges,
}

return BadgeConfig
