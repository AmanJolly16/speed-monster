--!strict
--[[
    QuestController.luau
    Client controller managing active Daily and Weekly quest queries,
    progress change signals, category data formatting, and reward claims.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local QuestData = require(ReplicatedStorage.Shared.Config.QuestData)
local RetentionRemotes = require(ReplicatedStorage.Shared.Utility.Network.RetentionRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)
local Types = require(ReplicatedStorage.Shared.Types.PlayerTypes)

export type QuestDisplayItem = {
	Definition: QuestData.QuestDefinition,
	Progress: number,
	Target: number,
	Claimed: boolean,
	IsCompleted: boolean,
}

local QuestController = {}
QuestController.__index = QuestController

function QuestController.new(dataController: any)
	local self = setmetatable({}, QuestController)
	self._dataController = dataController

	self.QuestsUpdated = Signal.new() :: Signal.Signal<()>
	self.QuestClaimed = Signal.new() :: Signal.Signal<string, number> -- (questId, gemsAwarded)

	return self
end

function QuestController:Init(): ()
	RetentionRemotes.QuestsUpdated.OnClientEvent:Connect(function()
		self.QuestsUpdated:Fire()
	end)

	if self._dataController.ProfileLoaded then
		self._dataController.ProfileLoaded:Connect(function()
			self.QuestsUpdated:Fire()
		end)
	end
end

function QuestController:Start(): ()
	-- Runtime lifecycle
end

--[[
    Returns all displayable quests for a category merged with player progress.
]]
function QuestController:GetQuests(category: "Daily" | "Weekly"): { QuestDisplayItem }
	local profile = self._dataController:GetProfile()
	local defs = QuestData.getQuestsByCategory(category)
	local results: { QuestDisplayItem } = {}

	local savedList = {}
	if profile and profile.Quests then
		local catData = (category == "Daily") and profile.Quests.Daily or profile.Quests.Weekly
		if catData and catData.List then
			for _, item in ipairs(catData.List) do
				savedList[item.Id] = item
			end
		end
	end

	for _, def in ipairs(defs) do
		local item = savedList[def.Id]
		local progress = item and item.Progress or 0
		local target = item and item.Target or def.TargetCount
		local claimed = item and item.Claimed or false
		local isCompleted = progress >= target

		table.insert(results, {
			Definition = def,
			Progress = progress,
			Target = target,
			Claimed = claimed,
			IsCompleted = isCompleted,
		})
	end

	return results
end

--[[
    Calculates remaining seconds before the given quest category resets.
]]
function QuestController:GetRemainingSeconds(category: "Daily" | "Weekly"): number
	local profile = self._dataController:GetProfile()
	local interval = (category == "Daily") and QuestData.DAILY_RESET_SECONDS or QuestData.WEEKLY_RESET_SECONDS
	if not profile or not profile.Quests then
		return interval
	end

	local catData = (category == "Daily") and profile.Quests.Daily or profile.Quests.Weekly
	local lastReset = catData and catData.LastResetTimestamp or 0
	if lastReset <= 0 then
		return interval
	end

	local elapsed = os.time() - lastReset
	return math.max(0, interval - elapsed)
end

--[[
    Returns true if there are any completed, unclaimed quests across Daily or Weekly.
]]
function QuestController:HasUnclaimedCompletedQuests(): boolean
	local daily = self:GetQuests("Daily")
	for _, q in ipairs(daily) do
		if q.IsCompleted and not q.Claimed then
			return true
		end
	end

	local weekly = self:GetQuests("Weekly")
	for _, q in ipairs(weekly) do
		if q.IsCompleted and not q.Claimed then
			return true
		end
	end

	return false
end

function QuestController:ClaimQuest(questId: string): (boolean, string, number?)
	local result = RetentionRemotes.ClaimQuest:InvokeServer(questId)
	if typeof(result) == "table" then
		if result.success == true and result.gemReward then
			self.QuestClaimed:Fire(questId, result.gemReward)
		end
		return result.success == true, result.message or "", result.gemReward
	end
	return false, "Network error.", nil
end

function QuestController:Destroy(): ()
	self.QuestsUpdated:Destroy()
	self.QuestClaimed:Destroy()
end

return QuestController
