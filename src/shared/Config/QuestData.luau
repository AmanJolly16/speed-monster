--!strict
--[[
    QuestData.luau
    Definitions for Daily and Weekly quests, targets, and gem rewards.
]]

export type QuestDefinition = {
	Id: string,
	Category: "Daily" | "Weekly",
	Description: string,
	TargetCount: number,
	RewardGems: number,
	EventType: "Steps" | "Collectibles" | "Races" | "Hoops" | "Rebirths" | "Obbies",
}

local DailyQuests: { QuestDefinition } = {
	{
		Id = "daily_steps_1000",
		Category = "Daily",
		Description = "Walk 1,000 Steps",
		TargetCount = 1000,
		RewardGems = 100,
		EventType = "Steps",
	},
	{
		Id = "daily_orbs_25",
		Category = "Daily",
		Description = "Collect 25 Speed Orbs & Gems",
		TargetCount = 25,
		RewardGems = 150,
		EventType = "Collectibles",
	},
	{
		Id = "daily_hoops_15",
		Category = "Daily",
		Description = "Pass through 15 Aerial Hoops",
		TargetCount = 15,
		RewardGems = 150,
		EventType = "Hoops",
	},
	{
		Id = "daily_races_1",
		Category = "Daily",
		Description = "Participate in 1 Race",
		TargetCount = 1,
		RewardGems = 200,
		EventType = "Races",
	},
}

local WeeklyQuests: { QuestDefinition } = {
	{
		Id = "weekly_steps_20000",
		Category = "Weekly",
		Description = "Walk 20,000 Steps",
		TargetCount = 20000,
		RewardGems = 1000,
		EventType = "Steps",
	},
	{
		Id = "weekly_rebirths_2",
		Category = "Weekly",
		Description = "Rebirth 2 Times",
		TargetCount = 2,
		RewardGems = 1500,
		EventType = "Rebirths",
	},
	{
		Id = "weekly_races_5",
		Category = "Weekly",
		Description = "Complete 5 Races",
		TargetCount = 5,
		RewardGems = 1200,
		EventType = "Races",
	},
	{
		Id = "weekly_orbs_200",
		Category = "Weekly",
		Description = "Collect 200 Orbs & Gems",
		TargetCount = 200,
		RewardGems = 1000,
		EventType = "Collectibles",
	},
}

local QuestData = {
	DailyQuests = DailyQuests,
	WeeklyQuests = WeeklyQuests,
	DAILY_RESET_INTERVAL = 24 * 3600, -- 24 hours
	WEEKLY_RESET_INTERVAL = 7 * 24 * 3600, -- 7 days
}

function QuestData.getQuest(id: string): QuestDefinition?
	for _, q in DailyQuests do
		if q.Id == id then
			return q
		end
	end
	for _, q in WeeklyQuests do
		if q.Id == id then
			return q
		end
	end
	return nil
end

return QuestData
