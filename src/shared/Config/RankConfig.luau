--!strict
--[[
    RankConfig.luau
    Authoritative configuration for player Rank Titles based on Races Won milestones.
    Colors and hierarchy mapped directly from in-game Rank boards.
    - Ranks 1 to 10: Colored text with black stroke outline
    - Ranks 11 to 16 (Top Tiers 350+): Black text with vibrant colored stroke outline
]]

export type RankDefinition = {
	Id: string,
	Title: string,
	RequiredRaces: number,
	Color: Color3,
	TextColor: Color3,
	StrokeColor: Color3,
	Order: number,
}

local Ranks: { RankDefinition } = {
	{
		Id = "Rookie",
		Title = "Rookie",
		RequiredRaces = 0,
		Color = Color3.fromRGB(160, 160, 160),
		TextColor = Color3.fromRGB(160, 160, 160),
		StrokeColor = Color3.fromRGB(0, 0, 0),
		Order = 1,
	},
	{
		Id = "Runner",
		Title = "Runner",
		RequiredRaces = 1,
		Color = Color3.fromRGB(0, 230, 118),
		TextColor = Color3.fromRGB(0, 230, 118),
		StrokeColor = Color3.fromRGB(0, 0, 0),
		Order = 2,
	},
	{
		Id = "Hyper",
		Title = "Hyper",
		RequiredRaces = 5,
		Color = Color3.fromRGB(255, 193, 7),
		TextColor = Color3.fromRGB(255, 193, 7),
		StrokeColor = Color3.fromRGB(0, 0, 0),
		Order = 3,
	},
	{
		Id = "Racer",
		Title = "Racer",
		RequiredRaces = 10,
		Color = Color3.fromRGB(0, 229, 255),
		TextColor = Color3.fromRGB(0, 229, 255),
		StrokeColor = Color3.fromRGB(0, 0, 0),
		Order = 4,
	},
	{
		Id = "HotRod",
		Title = "Hot Rod",
		RequiredRaces = 20,
		Color = Color3.fromRGB(255, 42, 42),
		TextColor = Color3.fromRGB(255, 42, 42),
		StrokeColor = Color3.fromRGB(0, 0, 0),
		Order = 5,
	},
	{
		Id = "Lightning",
		Title = "Lightning",
		RequiredRaces = 30,
		Color = Color3.fromRGB(0, 255, 68),
		TextColor = Color3.fromRGB(0, 255, 68),
		StrokeColor = Color3.fromRGB(0, 0, 0),
		Order = 6,
	},
	{
		Id = "BlazeRunner",
		Title = "Blaze Runner",
		RequiredRaces = 50,
		Color = Color3.fromRGB(255, 119, 0),
		TextColor = Color3.fromRGB(255, 119, 0),
		StrokeColor = Color3.fromRGB(0, 0, 0),
		Order = 7,
	},
	{
		Id = "ProCircuit",
		Title = "Pro Circuit",
		RequiredRaces = 80,
		Color = Color3.fromRGB(189, 0, 255),
		TextColor = Color3.fromRGB(189, 0, 255),
		StrokeColor = Color3.fromRGB(0, 0, 0),
		Order = 8,
	},
	{
		Id = "MasterRacer",
		Title = "Master Racer",
		RequiredRaces = 120,
		Color = Color3.fromRGB(0, 162, 255),
		TextColor = Color3.fromRGB(0, 162, 255),
		StrokeColor = Color3.fromRGB(0, 0, 0),
		Order = 9,
	},
	{
		Id = "Legendary",
		Title = "Legendary",
		RequiredRaces = 200,
		Color = Color3.fromRGB(255, 215, 0),
		TextColor = Color3.fromRGB(255, 215, 0),
		StrokeColor = Color3.fromRGB(0, 0, 0),
		Order = 10,
	},
	-- High Tiers (350+): Black text with colored border outline
	{
		Id = "UltraSwift",
		Title = "Ultra Swift",
		RequiredRaces = 350,
		Color = Color3.fromRGB(0, 255, 68), -- Bright Neon Green
		TextColor = Color3.fromRGB(0, 0, 0),
		StrokeColor = Color3.fromRGB(0, 255, 68),
		Order = 11,
	},
	{
		Id = "BlazeRunner2",
		Title = "Blaze Runner",
		RequiredRaces = 700,
		Color = Color3.fromRGB(255, 85, 0), -- Deep Flame Orange
		TextColor = Color3.fromRGB(0, 0, 0),
		StrokeColor = Color3.fromRGB(255, 85, 0),
		Order = 12,
	},
	{
		Id = "MysticHaze",
		Title = "Mystic Haze",
		RequiredRaces = 1250,
		Color = Color3.fromRGB(0, 229, 255), -- Electric Cyan
		TextColor = Color3.fromRGB(0, 0, 0),
		StrokeColor = Color3.fromRGB(0, 229, 255),
		Order = 13,
	},
	{
		Id = "CosmicGlider",
		Title = "Cosmic Glider",
		RequiredRaces = 2000,
		Color = Color3.fromRGB(168, 85, 247), -- Cosmic Violet
		TextColor = Color3.fromRGB(0, 0, 0),
		StrokeColor = Color3.fromRGB(168, 85, 247),
		Order = 14,
	},
	{
		Id = "NitroDemon",
		Title = "Nitro Demon",
		RequiredRaces = 3000,
		Color = Color3.fromRGB(255, 30, 39), -- Crimson Red
		TextColor = Color3.fromRGB(0, 0, 0),
		StrokeColor = Color3.fromRGB(255, 30, 39),
		Order = 15,
	},
	{
		Id = "MultiverseRacer",
		Title = "Multiverse Racer",
		RequiredRaces = 5000,
		Color = Color3.fromRGB(255, 230, 0), -- Radiant Gold
		TextColor = Color3.fromRGB(0, 0, 0),
		StrokeColor = Color3.fromRGB(255, 230, 0),
		Order = 16,
	},
}

local RankConfig = {
	Ranks = Ranks,
}

--[[
    Finds the highest rank unlocked for a given number of races won.
]]
function RankConfig.getRankForRaces(racesWon: number): RankDefinition
	local currentRaces = math.max(0, math.floor(racesWon or 0))
	local bestRank = Ranks[1] -- Default to Rookie

	for i = #Ranks, 1, -1 do
		local rank = Ranks[i]
		if currentRaces >= rank.RequiredRaces then
			bestRank = rank
			break
		end
	end

	return bestRank
end

--[[
    Finds a rank by its exact title or ID (case-insensitive).
]]
function RankConfig.getRankByTitle(search: string): RankDefinition?
	local searchClean = string.lower(string.gsub(search, "%s+", ""))
	for _, rank in ipairs(Ranks) do
		local titleClean = string.lower(string.gsub(rank.Title, "%s+", ""))
		local idClean = string.lower(string.gsub(rank.Id, "%s+", ""))
		if searchClean == titleClean or searchClean == idClean then
			return rank
		end
	end
	return nil
end

return RankConfig
