--!strict
--[[
    QuestService.luau
    Authoritative server service managing Daily (24h) and Weekly (7-day) quests,
    event listeners for automated progress tracking, and reward claims.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local QuestData = require(ReplicatedStorage.Shared.Config.QuestData)
local Types = require(ReplicatedStorage.Shared.Types.PlayerTypes)
local RetentionRemotes = require(ReplicatedStorage.Shared.Utility.Network.RetentionRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

type QuestItem = Types.QuestItem
type PlayerProfile = Types.PlayerProfile

local QuestService = {}
QuestService.__index = QuestService

function QuestService.new(
	playerDataService: any,
	speedService: any,
	collectibleService: any,
	raceService: any,
	rebirthService: any,
	chestService: any
)
	local self = setmetatable({}, QuestService)
	self._playerDataService = playerDataService
	self._speedService = speedService
	self._collectibleService = collectibleService
	self._raceService = raceService
	self._rebirthService = rebirthService
	self._chestService = chestService
	self._connections = {} :: { RBXScriptConnection }

	self.QuestCompleted = Signal.new() :: Signal.Signal<Player, string>

	return self
end

function QuestService:Init(): ()
	RetentionRemotes.ClaimQuest.OnServerInvoke = function(player: Player, questId: unknown)
		if typeof(questId) ~= "string" then
			return { success = false, message = "Invalid quest ID." }
		end
		return self:ClaimQuest(player, questId :: string)
	end

	self._playerDataService.ProfileLoaded:Connect(function(player: Player, profile: PlayerProfile)
		self:_checkAndRefreshQuests(player, profile)
	end)

	-- Event listeners for quest progress
	self._speedService.SpeedGained:Connect(function(player: Player, amount: number)
		self:_incrementProgress(player, "Steps", amount)
	end)

	self._collectibleService.CollectibleClaimed:Connect(function(player: Player)
		self:_incrementProgress(player, "Collectibles", 1)
	end)

	self._rebirthService.PlayerRebirthed:Connect(function(player: Player)
		self:_incrementProgress(player, "Rebirths", 1)
	end)

	self._chestService.HoopPassed:Connect(function(player: Player)
		self:_incrementProgress(player, "Hoops", 1)
	end)

	self._raceService.RaceCompleted:Connect(function(results: { { PlayerName: string } })
		for _, r in results do
			local p = Players:FindFirstChild(r.PlayerName)
			if p and p:IsA("Player") then
				self:_incrementProgress(p, "Races", 1)
			end
		end
	end)
end

function QuestService:Start(): ()
	-- Lifecycle setup
end

function QuestService:ClaimQuest(player: Player, questId: string): { success: boolean, message: string, gemReward: number? }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	local questDef = QuestData.getQuest(questId)
	if not questDef then
		return { success = false, message = "Quest definition not found." }
	end

	local targetList = (questDef.Category == "Daily") and profile.Quests.Daily.List or profile.Quests.Weekly.List
	local questItem: QuestItem? = nil

	for _, item in targetList do
		if item.Id == questId then
			questItem = item
			break
		end
	end

	if not questItem then
		return { success = false, message = "Quest not found in active list." }
	end

	if questItem.Claimed then
		return { success = false, message = "Quest reward already claimed." }
	end

	if questItem.Progress < questItem.Target then
		return { success = false, message = `Quest not completed yet ({questItem.Progress}/{questItem.Target}).` }
	end

	self._playerDataService:Mutate(player, function(p)
		questItem.Claimed = true
		p.Gems += questDef.RewardGems
	end)

	self.QuestCompleted:Fire(player, questId)
	RetentionRemotes.QuestsUpdated:FireClient(player)

	return {
		success = true,
		message = `Quest Claimed! +{questDef.RewardGems} Gems awarded!`,
		gemReward = questDef.RewardGems,
	}
end

function QuestService:_incrementProgress(player: Player, eventType: string, amount: number): ()
	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	local updated = false

	local function processCategory(list: { QuestItem })
		for _, item in list do
			if not item.Claimed and item.Progress < item.Target then
				local def = QuestData.getQuest(item.Id)
				if def and def.EventType == eventType then
					item.Progress = math.min(item.Target, item.Progress + amount)
					updated = true
				end
			end
		end
	end

	self._playerDataService:Mutate(player, function(p)
		processCategory(p.Quests.Daily.List)
		processCategory(p.Quests.Weekly.List)
	end)

	if updated then
		RetentionRemotes.QuestsUpdated:FireClient(player)
	end
end

function QuestService:_checkAndRefreshQuests(player: Player, profile: PlayerProfile): ()
	local now = os.time()
	local dailyReset = profile.Quests.Daily.LastResetTimestamp or 0
	local weeklyReset = profile.Quests.Weekly.LastResetTimestamp or 0

	local shouldResetDaily = (now - dailyReset) >= QuestData.DAILY_RESET_INTERVAL or #profile.Quests.Daily.List == 0
	local shouldResetWeekly = (now - weeklyReset) >= QuestData.WEEKLY_RESET_INTERVAL or #profile.Quests.Weekly.List == 0

	if shouldResetDaily or shouldResetWeekly then
		self._playerDataService:Mutate(player, function(p)
			if shouldResetDaily then
				p.Quests.Daily.LastResetTimestamp = now
				p.Quests.Daily.List = {}
				for _, q in QuestData.DailyQuests do
					table.insert(p.Quests.Daily.List, {
						Id = q.Id,
						Progress = 0,
						Target = q.TargetCount,
						Claimed = false,
					})
				end
			end

			if shouldResetWeekly then
				p.Quests.Weekly.LastResetTimestamp = now
				p.Quests.Weekly.List = {}
				for _, q in QuestData.WeeklyQuests do
					table.insert(p.Quests.Weekly.List, {
						Id = q.Id,
						Progress = 0,
						Target = q.TargetCount,
						Claimed = false,
					})
				end
			end
		end)
	end
end

function QuestService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	self.QuestCompleted:Destroy()
end

return QuestService
