--!strict
--[[
    QuestData.luau
    Centralized configuration for Daily (24h) and Weekly (7-day) Quests.
    Contains quest specifications, titles, goals, targets, event types, and gem rewards.
]]

export type QuestDefinition = {
	Id: string,
	Category: "Daily" | "Weekly",
	Title: string,
	GoalText: string,
	Description: string,
	TargetCount: number,
	RewardGems: number,
	EventType: "Hoops" | "Speed" | "Ramps" | "Races" | "Playtime",
	UnitLabel: string, -- e.g. "Hoops", "Speed", "Ramps", "Races", "Mins"
}

local DailyQuests: { QuestDefinition } = {
	{
		Id = "daily_hoops_30",
		Category = "Daily",
		Title = "Ring Collector",
		GoalText = "Jump 30 Hoops:",
		Description = "Pass through 30 aerial hoops.",
		TargetCount = 30,
		RewardGems = 750,
		EventType = "Hoops",
		UnitLabel = "Hoops",
	},
	{
		Id = "daily_speed_50k",
		Category = "Daily",
		Title = "Speed Runner",
		GoalText = "Gain 50,000 Speed:",
		Description = "Accumulate 50,000 Speed from walking, orbs, or treadmills.",
		TargetCount = 50000,
		RewardGems = 750,
		EventType = "Speed",
		UnitLabel = "Speed",
	},
	{
		Id = "daily_ramps_30",
		Category = "Daily",
		Title = "Ramp Jumper",
		GoalText = "Use 30 Speed Ramps:",
		Description = "Launch from 30 physical speed boost ramps.",
		TargetCount = 30,
		RewardGems = 500,
		EventType = "Ramps",
		UnitLabel = "Ramps",
	},
	{
		Id = "daily_races_3",
		Category = "Daily",
		Title = "Race Competitor",
		GoalText = "Participate in 3 Races:",
		Description = "Join and compete in 3 multiplayer races.",
		TargetCount = 3,
		RewardGems = 250,
		EventType = "Races",
		UnitLabel = "Races",
	},
	{
		Id = "daily_playtime_20m",
		Category = "Daily",
		Title = "Dedicated Runner",
		GoalText = "Play for 20 Mins:",
		Description = "Spend at least 20 minutes in-game.",
		TargetCount = 20,
		RewardGems = 1000,
		EventType = "Playtime",
		UnitLabel = "Mins",
	},
}

local WeeklyQuests: { QuestDefinition } = {
	{
		Id = "weekly_hoops_250",
		Category = "Weekly",
		Title = "Master Ring Collector",
		GoalText = "Jump 250 Hoops:",
		Description = "Pass through 250 aerial hoops.",
		TargetCount = 250,
		RewardGems = 5000,
		EventType = "Hoops",
		UnitLabel = "Hoops",
	},
	{
		Id = "weekly_speed_500k",
		Category = "Weekly",
		Title = "Supersonic Sprinter",
		GoalText = "Gain 500,000 Speed:",
		Description = "Accumulate 500,000 Speed from all sources.",
		TargetCount = 500000,
		RewardGems = 5000,
		EventType = "Speed",
		UnitLabel = "Speed",
	},
	{
		Id = "weekly_ramps_250",
		Category = "Weekly",
		Title = "Master Ramp Jumper",
		GoalText = "Use 250 Speed Ramps:",
		Description = "Launch from 250 physical speed boost ramps.",
		TargetCount = 250,
		RewardGems = 3000,
		EventType = "Ramps",
		UnitLabel = "Ramps",
	},
	{
		Id = "weekly_races_25",
		Category = "Weekly",
		Title = "Champion Racer",
		GoalText = "Participate in 25 Races:",
		Description = "Join and compete in 25 multiplayer races.",
		TargetCount = 25,
		RewardGems = 1500,
		EventType = "Races",
		UnitLabel = "Races",
	},
	{
		Id = "weekly_playtime_120m",
		Category = "Weekly",
		Title = "Marathon Legend",
		GoalText = "Play for 120 Mins:",
		Description = "Spend at least 120 minutes in-game.",
		TargetCount = 120,
		RewardGems = 8000,
		EventType = "Playtime",
		UnitLabel = "Mins",
	},
}

local QuestData = {
	DailyQuests = DailyQuests,
	WeeklyQuests = WeeklyQuests,
	DAILY_RESET_SECONDS = 24 * 3600, -- 24 hours
	WEEKLY_RESET_SECONDS = 7 * 24 * 3600, -- 7 days
}

function QuestData.getQuest(id: string): QuestDefinition?
	for _, q in ipairs(DailyQuests) do
		if q.Id == id then
			return q
		end
	end
	for _, q in ipairs(WeeklyQuests) do
		if q.Id == id then
			return q
		end
	end
	return nil
end

function QuestData.getQuestsByCategory(category: "Daily" | "Weekly"): { QuestDefinition }
	if category == "Daily" then
		return DailyQuests
	else
		return WeeklyQuests
	end
end

return QuestData
