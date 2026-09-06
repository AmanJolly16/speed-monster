--!strict
--[[
    WorldConfig.luau
    Centralized configuration for worlds, portals, rebirth requirements,
    treadmill tiers, collectible definitions, and color-tiered aerial hoops.
]]

export type TreadmillStation = {
	Tier: number,
	DisplayName: string,
	RequiredRebirths: number,
	SpeedGainPerTick: number,
	TickInterval: number,
	PadColor: Color3,
}

export type WorldDefinition = {
	Id: string,
	DisplayName: string,
	RequiredRebirths: number,
	SpawnPosition: Vector3,
	Treadmills: { TreadmillStation }?,
	Description: string,
}

export type CollectibleType = {
	Id: string,
	Type: "Speed" | "Gem",
	BaseReward: number,
	RespawnTime: number,
	Color: Color3,
	Size: Vector3,
}

local Worlds: { [string]: WorldDefinition } = {
	["MainIsland"] = {
		Id = "MainIsland",
		DisplayName = "Main Island",
		RequiredRebirths = 0,
		SpawnPosition = Vector3.new(0, 5, 0),
		Description = "The starting island with speed tracks, ramps, hoops, and collectible orbs.",
	},
	["TreadmillWorld"] = {
		Id = "TreadmillWorld",
		DisplayName = "Treadmill Sanctuary",
		RequiredRebirths = 0,
		SpawnPosition = Vector3.new(1000, 5, 0),
		Treadmills = {
			{
				Tier = 1,
				DisplayName = "Beginner Treadmill",
				RequiredRebirths = 0,
				SpeedGainPerTick = 2,
				TickInterval = 0.5,
				PadColor = Color3.fromRGB(50, 200, 50),
			},
			{
				Tier = 2,
				DisplayName = "Turbo Treadmill",
				RequiredRebirths = 2,
				SpeedGainPerTick = 8,
				TickInterval = 0.5,
				PadColor = Color3.fromRGB(0, 150, 255),
			},
			{
				Tier = 3,
				DisplayName = "Plasma Treadmill",
				RequiredRebirths = 5,
				SpeedGainPerTick = 25,
				TickInterval = 0.5,
				PadColor = Color3.fromRGB(180, 0, 255),
			},
			{
				Tier = 4,
				DisplayName = "Hyperdrive Treadmill",
				RequiredRebirths = 10,
				SpeedGainPerTick = 80,
				TickInterval = 0.5,
				PadColor = Color3.fromRGB(255, 180, 0),
			},
		},
		Description = "An AFK sanctuary where you can stand on treadmills to passively gain speed.",
	},
	["CyberCity"] = {
		Id = "CyberCity",
		DisplayName = "Cyber City",
		RequiredRebirths = 5,
		SpawnPosition = Vector3.new(2000, 5, 0),
		Description = "High-tech neon metropolis with extreme speed ramps.",
	},
}

local Collectibles: { [string]: CollectibleType } = {
	["SpeedOrb_Small"] = {
		Id = "SpeedOrb_Small",
		Type = "Speed",
		BaseReward = 15,
		RespawnTime = 5.0,
		Color = Color3.fromRGB(255, 230, 0),
		Size = Vector3.new(2, 2, 2),
	},
	["SpeedOrb_Large"] = {
		Id = "SpeedOrb_Large",
		Type = "Speed",
		BaseReward = 50,
		RespawnTime = 10.0,
		Color = Color3.fromRGB(255, 140, 0),
		Size = Vector3.new(3.5, 3.5, 3.5),
	},
	["GemCrystal_Small"] = {
		Id = "GemCrystal_Small",
		Type = "Gem",
		BaseReward = 5,
		RespawnTime = 15.0,
		Color = Color3.fromRGB(0, 220, 255),
		Size = Vector3.new(2, 2.5, 2),
	},
	["GemCrystal_Large"] = {
		Id = "GemCrystal_Large",
		Type = "Gem",
		BaseReward = 20,
		RespawnTime = 30.0,
		Color = Color3.fromRGB(0, 255, 120),
		Size = Vector3.new(3, 4, 3),
	},
}

local WorldConfig = {
	Worlds = Worlds,
	Collectibles = Collectibles,

	-- Ramps & Hoops
	RAMP_BASE_LAUNCH_SPEED = 95,
	RAMP_UPWARD_LAUNCH_SPEED = 42,
	RAMP_SUPER_BOOST_MULTIPLIER = 1.3,
	RAMP_MAX_SPEED_THRESHOLD = 110,
	RAMP_JUMP_BOOST_DURATION = 0.8,
	HOOP_BASE_SPEED_REWARD = 150,
	HOOP_BASE_GEM_REWARD = 2,
	HOOP_COOLDOWN_PER_PLAYER = 5.0,

	-- Obby Chests
	CHEST_COOLDOWN_SECONDS = 12 * 3600,
	DEFAULT_CHEST_GEM_REWARD = 500,
}

function WorldConfig.getWorld(id: string): WorldDefinition?
	return Worlds[id]
end

function WorldConfig.getCollectible(id: string): CollectibleType?
	return Collectibles[id]
end

--[[
    Extracts base speed reward and theme color for Aerial Hoops based on color/name:
    - Purple: 600 Base Speed
    - Green: 400 Base Speed
    - Light Blue / Blue: 200 Base Speed
    - Orange: 150 Base Speed
]]
function WorldConfig.getHoopBaseRewardAndTheme(inst: Instance, primaryPart: BasePart?): (number, Color3)
	local attr = inst:GetAttribute("Reward") or inst:GetAttribute("SpeedReward") or inst:GetAttribute("BaseReward")

	local THEME_PURPLE = Color3.fromRGB(195, 80, 255)
	local THEME_GREEN = Color3.fromRGB(0, 255, 120)
	local THEME_CYAN = Color3.fromRGB(0, 210, 255)
	local THEME_ORANGE = Color3.fromRGB(255, 170, 20)

	local nameLower = string.lower(inst.Name)
	if primaryPart then
		nameLower ..= " " .. string.lower(primaryPart.Name)
	end
	if inst.Parent then
		nameLower ..= " " .. string.lower(inst.Parent.Name)
	end

	if string.find(nameLower, "purple") or string.find(nameLower, "violet") or string.find(nameLower, "magenta") then
		return typeof(attr) == "number" and attr or 600, THEME_PURPLE
	elseif string.find(nameLower, "green") or string.find(nameLower, "lime") then
		return typeof(attr) == "number" and attr or 400, THEME_GREEN
	elseif string.find(nameLower, "blue") or string.find(nameLower, "cyan") or string.find(nameLower, "teal") or string.find(nameLower, "aqua") then
		return typeof(attr) == "number" and attr or 200, THEME_CYAN
	elseif string.find(nameLower, "orange") or string.find(nameLower, "yellow") or string.find(nameLower, "gold") or string.find(nameLower, "amber") then
		return typeof(attr) == "number" and attr or 150, THEME_ORANGE
	end

	-- Extract color from Part
	local color: Color3? = nil
	if primaryPart and primaryPart.Color ~= Color3.fromRGB(163, 162, 165) and primaryPart.Color ~= Color3.fromRGB(255, 255, 255) then
		color = primaryPart.Color
	end

	if not color and inst:IsA("Model") then
		for _, desc in inst:GetDescendants() do
			if desc:IsA("BasePart") and desc.Name ~= "HoopCenterTrigger" then
				local c = desc.Color
				if not (math.abs(c.R - c.G) < 0.05 and math.abs(c.G - c.B) < 0.05) then
					color = c
					break
				end
			end
		end
	end

	if color then
		local h, s, v = color:ToHSV()
		-- Purple: hue ~ 0.68 to 0.88 (245° to 316°)
		if (h >= 0.66 and h <= 0.90) or (color.R > 0.35 and color.B > 0.35 and color.G < 0.35) then
			return typeof(attr) == "number" and attr or 600, THEME_PURPLE
		-- Green: hue ~ 0.22 to 0.48 (80° to 172°)
		elseif (h >= 0.22 and h < 0.48) or (color.G > color.R and color.G > color.B) then
			return typeof(attr) == "number" and attr or 400, THEME_GREEN
		-- Blue / Cyan: hue ~ 0.48 to 0.68 (172° to 245°)
		elseif (h >= 0.48 and h < 0.68) or (color.B > color.R and color.B > 0.35) then
			return typeof(attr) == "number" and attr or 200, THEME_CYAN
		-- Orange / Yellow: hue < 0.18 or hue > 0.94
		elseif (h <= 0.18 or h >= 0.94) or (color.R > 0.5 and color.G > 0.2 and color.B < 0.3) then
			return typeof(attr) == "number" and attr or 150, THEME_ORANGE
		end
		return typeof(attr) == "number" and attr or 150, THEME_ORANGE
	end

	return typeof(attr) == "number" and attr or 150, THEME_ORANGE
end

return WorldConfig
