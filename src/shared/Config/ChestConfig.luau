--!strict
--[[
    ChestConfig.luau
    Centralized configuration for Group Chests & Obby Reward Chests.
    - MAIN MAP Group Chest: 1,000 Gems, 24-Hour Cooldown, Requires Roblox Group (351039089).
    - Frost Obby Chest: 500 Gems, 30-Minute Cooldown.
    - Grass Course Obby Chest: 500 Gems, 30-Minute Cooldown.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RewardData = require(ReplicatedStorage.Shared.Config.RewardData)

export type ChestDefinition = {
	Id: string,
	DisplayName: string,
	LocationName: string,
	LocationAliases: { string },
	GemReward: number,
	CooldownSeconds: number,
	RequireGroup: boolean,
	GroupId: number?,
	ThemeColor: Color3,
}

local Chests: { [string]: ChestDefinition } = {
	["MainMapGroupChest"] = {
		Id = "MainMapGroupChest",
		DisplayName = "Daily Group Chest",
		LocationName = "MAIN MAP",
		LocationAliases = { "main map", "mainmap", "main_map", "main island", "mainisland" },
		GemReward = 1000,
		CooldownSeconds = if RewardData.USE_TEST_TIMERS then 10 else (24 * 3600), -- 10s test / 24 hours standard
		RequireGroup = true,
		GroupId = 351039089,
		ThemeColor = Color3.fromRGB(0, 255, 140),
	},
	["FrostObbyChest"] = {
		Id = "FrostObbyChest",
		DisplayName = "Frost Obby Chest",
		LocationName = "Frost Obby",
		LocationAliases = { "frost obby", "frostobby", "frost_obby", "frost" },
		GemReward = 500,
		CooldownSeconds = if RewardData.USE_TEST_TIMERS then 10 else (30 * 60), -- 10s test / 30 minutes standard
		RequireGroup = false,
		GroupId = nil,
		ThemeColor = Color3.fromRGB(0, 220, 255),
	},
	["GrassCourseObbyChest"] = {
		Id = "GrassCourseObbyChest",
		DisplayName = "Grass Course Obby Chest",
		LocationName = "Grass Course Obby",
		LocationAliases = { "grass course obby", "grasscourseobby", "grass_course_obby", "grass obby", "grass" },
		GemReward = 500,
		CooldownSeconds = if RewardData.USE_TEST_TIMERS then 10 else (30 * 60), -- 10s test / 30 minutes standard
		RequireGroup = false,
		GroupId = nil,
		ThemeColor = Color3.fromRGB(80, 255, 80),
	},
}

local ChestConfig = {
	GROUP_ID = GameConfig.GROUP_ID,
	CHESTS = Chests,
}

function ChestConfig.getChestById(id: string): ChestDefinition?
	return Chests[id]
end

--[[
    Authoritatively identifies if an Instance belongs to a reward Chest.
    Rules:
    1. If the instance or ANY ancestor contains "portal", it is 100% NOT a chest.
    2. Must be named "Chest", "Reward Area", or be inside a Model/Folder named "Chest".
    3. Resolves to the correct ChestDefinition based on the enclosing map.
]]
function ChestConfig.identifyChestByHierarchy(inst: Instance): ChestDefinition?
	-- 1. Explicit Exclusion: Check inst and ALL ancestors up to Workspace/game.
	-- If ANY ancestor has "portal" in its name, it is STRICTLY NOT a chest!
	local curr: Instance? = inst
	while curr and curr ~= Workspace and curr ~= game do
		local cName = string.lower(curr.Name)
		if string.find(cName, "portal") then
			return nil
		end
		curr = curr.Parent
	end

	-- 2. Explicit Attribute
	local attrId = inst:GetAttribute("ChestId") or inst:GetAttribute("ObbyId")
	if typeof(attrId) == "string" and Chests[attrId] then
		return Chests[attrId]
	end

	-- 3. Strict Candidate Check: Must be named Chest, Reward Area, or be inside a Chest model
	local instNameLower = string.lower(inst.Name)
	local isRewardArea = (
		instNameLower == "reward area"
		or instNameLower == "rewardarea"
		or instNameLower == "reward_area"
		or instNameLower == "rewardpart"
		or instNameLower == "rewardpad"
	)
	local isChestName = (instNameLower == "chest" or instNameLower == "groupchest" or instNameLower == "obbychest")

	local hasChestAncestor = false
	curr = inst.Parent
	while curr and curr ~= Workspace and curr ~= game do
		local pName = string.lower(curr.Name)
		if pName == "chest" or pName == "groupchest" or pName == "obbychest" or string.find(pName, "chest") then
			hasChestAncestor = true
			break
		end
		curr = curr.Parent
	end

	if not isRewardArea and not isChestName and not hasChestAncestor then
		return nil
	end

	-- 4. Find matching map ancestor
	curr = inst
	while curr and curr ~= Workspace and curr ~= game do
		local cName = string.lower(curr.Name)
		if cName:find("frost") then
			return Chests["FrostObbyChest"]
		elseif cName:find("grass") and (cName:find("course") or cName:find("obby")) then
			return Chests["GrassCourseObbyChest"]
		elseif cName:find("main") then
			return Chests["MainMapGroupChest"]
		end
		curr = curr.Parent
	end

	return nil
end

return ChestConfig
