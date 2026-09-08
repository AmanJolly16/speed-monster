--!strict
--[[
    CodeConfig.luau
    Centralized configuration catalog for promo redeem codes and rewards.
    Supports Speed, Gems, Rebirths, Fortune Wheel Spins, and multi-reward Bundles.
]]

export type CodeRewardType = "Speed" | "Gems" | "Rebirth" | "Spins" | "Bundle"

export type CodeDefinition = {
	Code: string,
	DisplayName: string,
	Type: CodeRewardType,
	Speed: number?,
	Gems: number?,
	Rebirths: number?,
	Spins: number?,
	Description: string,
	ExpiresAt: number?, -- Optional epoch timestamp
}

local CodeCatalog: { [string]: CodeDefinition } = {
	["RELEASE"] = {
		Code = "RELEASE",
		DisplayName = "Release Celebration",
		Type = "Bundle",
		Speed = 1000,
		Gems = 250,
		Spins = 1,
		Description = "+1,000 Speed, +250 Gems, +1 Fortune Spin!",
	},
	["SPEED"] = {
		Code = "SPEED",
		DisplayName = "Speed Boost",
		Type = "Speed",
		Speed = 2500,
		Description = "+2,500 Speed!",
	},
	["GEMS"] = {
		Code = "GEMS",
		DisplayName = "Gem Pouch",
		Type = "Gems",
		Gems = 1000,
		Description = "+1,000 Gems!",
	},
	["SPINS"] = {
		Code = "SPINS",
		DisplayName = "Lucky Spins",
		Type = "Spins",
		Spins = 3,
		Description = "+3 Fortune Wheel Spins!",
	},
	["REBIRTH"] = {
		Code = "REBIRTH",
		DisplayName = "Free Rebirth",
		Type = "Rebirth",
		Rebirths = 1,
		Description = "+1 Free Rebirth!",
	},
	["MONSTER"] = {
		Code = "MONSTER",
		DisplayName = "Monster Pack",
		Type = "Bundle",
		Speed = 5000,
		Gems = 1000,
		Spins = 2,
		Description = "+5,000 Speed, +1,000 Gems, +2 Spins!",
	},
	["BOOST"] = {
		Code = "BOOST",
		DisplayName = "Mega Boost",
		Type = "Bundle",
		Speed = 10000,
		Gems = 500,
		Description = "+10,000 Speed, +500 Gems!",
	},
}

local CodeConfig = {
	Codes = CodeCatalog,
}

--[[
    Finds a code definition by case-insensitive code string.
]]
function CodeConfig.getCode(codeString: string): CodeDefinition?
	if not codeString then
		return nil
	end
	local normalized = string.upper(string.gsub(codeString, "%s+", ""))
	return CodeCatalog[normalized]
end

return CodeConfig
