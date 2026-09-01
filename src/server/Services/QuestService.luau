--!strict
--[[
    QuestService.luau
    Authoritative server service managing Daily (24h) and Weekly (7-day) quests,
    automated progress tracking across Hoops, Speed, Ramps, Races, and Playtime,
    automated self-healing reconciliation and timestamp-based rollovers, and atomic reward claims.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local QuestData = require(ReplicatedStorage.Shared.Config.QuestData)
local Types = require(ReplicatedStorage.Shared.Types.PlayerTypes)
local RetentionRemotes = require(ReplicatedStorage.Shared.Utility.Network.RetentionRemotes)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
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
	self._rampDebounces = {} :: { [Player]: number }

	self.QuestCompleted = Signal.new() :: Signal.Signal<Player, string>

	return self
end

function QuestService:Init(): ()
	-- 1. Network Handlers
	RetentionRemotes.ClaimQuest.OnServerInvoke = function(player: Player, questId: unknown)
		if typeof(questId) ~= "string" then
			return { success = false, message = "Invalid quest ID." }
		end
		return self:ClaimQuest(player, questId :: string)
	end

	-- 2. Player Profile Loaded Listener
	self._playerDataService.ProfileLoaded:Connect(function(player: Player, profile: PlayerProfile)
		self:_checkAndRefreshQuests(player, profile)
	end)

	-- 3. Speed Gained (Walking, Orbs, Treadmills, Hoops)
	if self._playerDataService.SpeedGained then
		self._playerDataService.SpeedGained:Connect(function(player: Player, amount: number)
			self:_incrementProgress(player, "Speed", amount)
		end)
	elseif self._speedService.SpeedGained then
		self._speedService.SpeedGained:Connect(function(player: Player, amount: number)
			self:_incrementProgress(player, "Speed", amount)
		end)
	end

	-- 4. Aerial Hoops Passed
	self._chestService.HoopPassed:Connect(function(player: Player)
		self:_incrementProgress(player, "Hoops", 1)
	end)

	-- 5. Speed Ramps Launched
	WorldRemotes.RampLaunched.OnServerEvent:Connect(function(player: Player)
		local now = os.clock()
		local lastLaunch = self._rampDebounces[player] or 0
		if (now - lastLaunch) >= 0.4 then
			self._rampDebounces[player] = now
			self:_incrementProgress(player, "Ramps", 1)
		end
	end)

	-- 6. Race Participation
	if self._raceService.PlayerParticipatedInRace then
		self._raceService.PlayerParticipatedInRace:Connect(function(player: Player)
			self:_incrementProgress(player, "Races", 1)
		end)
	end

	-- Cleanup on disconnect
	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._rampDebounces[player] = nil
		end)
	)
end

function QuestService:Start(): ()
	-- Reconcile quests for any players already loaded
	for _, player in ipairs(Players:GetPlayers()) do
		local profile = self._playerDataService:Get(player)
		if profile then
			self:_checkAndRefreshQuests(player, profile)
		end
	end

	-- 7. Playtime tracking loop & Rollover check (every 60 seconds)
	task.spawn(function()
		while true do
			task.wait(60)
			for _, player in ipairs(Players:GetPlayers()) do
				local profile = self._playerDataService:Get(player)
				if profile then
					-- Check daily/weekly expiration
					self:_checkAndRefreshQuests(player, profile)
					-- Increment 1 minute of playtime
					self:_incrementProgress(player, "Playtime", 1)
				end
			end
		end
	end)

	print("[QuestService] Initialized automated Daily and Weekly Quests tracker with live event listeners.")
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

	for _, item in ipairs(targetList) do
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
		local list = (questDef.Category == "Daily") and p.Quests.Daily.List or p.Quests.Weekly.List
		for _, itm in ipairs(list) do
			if itm.Id == questId then
				itm.Claimed = true
				break
			end
		end
		p.Gems += questDef.RewardGems
	end)

	self.QuestCompleted:Fire(player, questId)
	RetentionRemotes.QuestsUpdated:FireClient(player)

	print(`[QuestService] Player '{player.Name}' claimed quest '{questDef.Title}'! (+{questDef.RewardGems} Gems)`)

	return {
		success = true,
		message = `Quest Claimed! +{questDef.RewardGems} Gems awarded!`,
		gemReward = questDef.RewardGems,
	}
end

function QuestService:_incrementProgress(player: Player, eventType: string, amount: number): ()
	local profile = self._playerDataService:Get(player)
	if not profile or not profile.Quests then
		return
	end

	-- Self-heal and refresh if list is outdated
	self:_checkAndRefreshQuests(player, profile)

	local updated = false

	local function processCategory(list: { QuestItem })
		for _, item in ipairs(list) do
			if not item.Claimed and item.Progress < item.Target then
				local def = QuestData.getQuest(item.Id)
				if def and def.EventType == eventType then
					local oldProgress = item.Progress
					item.Progress = math.min(item.Target, item.Progress + amount)
					if item.Progress ~= oldProgress then
						updated = true
					end
				end
			end
		end
	end

	self._playerDataService:Mutate(player, function(p)
		if p.Quests and p.Quests.Daily and p.Quests.Daily.List then
			processCategory(p.Quests.Daily.List)
		end
		if p.Quests and p.Quests.Weekly and p.Quests.Weekly.List then
			processCategory(p.Quests.Weekly.List)
		end
	end)

	if updated then
		RetentionRemotes.QuestsUpdated:FireClient(player)
	end
end

--[[
    Reconciles quest lists with current QuestData catalogs and handles daily/weekly expirations.
]]
function QuestService:_checkAndRefreshQuests(player: Player, profile: PlayerProfile): ()
	local now = os.time()
	local daily = profile.Quests and profile.Quests.Daily
	local weekly = profile.Quests and profile.Quests.Weekly

	local dailyReset = daily and daily.LastResetTimestamp or 0
	local weeklyReset = weekly and weekly.LastResetTimestamp or 0

	local isDailyExpired = (now - dailyReset) >= QuestData.DAILY_RESET_SECONDS
	local isWeeklyExpired = (now - weeklyReset) >= QuestData.WEEKLY_RESET_SECONDS

	-- Check if daily list matches current QuestData.DailyQuests
	local dailyNeedsReconcile = isDailyExpired or (not daily) or (not daily.List) or (#daily.List ~= #QuestData.DailyQuests)
	if not dailyNeedsReconcile and daily and daily.List then
		local currentDailyIds = {}
		for _, item in ipairs(daily.List) do
			currentDailyIds[item.Id] = true
		end
		for _, q in ipairs(QuestData.DailyQuests) do
			if not currentDailyIds[q.Id] then
				dailyNeedsReconcile = true
				break
			end
		end
	end

	-- Check if weekly list matches current QuestData.WeeklyQuests
	local weeklyNeedsReconcile = isWeeklyExpired or (not weekly) or (not weekly.List) or (#weekly.List ~= #QuestData.WeeklyQuests)
	if not weeklyNeedsReconcile and weekly and weekly.List then
		local currentWeeklyIds = {}
		for _, item in ipairs(weekly.List) do
			currentWeeklyIds[item.Id] = true
		end
		for _, q in ipairs(QuestData.WeeklyQuests) do
			if not currentWeeklyIds[q.Id] then
				weeklyNeedsReconcile = true
				break
			end
		end
	end

	if dailyNeedsReconcile or weeklyNeedsReconcile then
		self._playerDataService:Mutate(player, function(p)
			if not p.Quests then
				p.Quests = {
					Daily = { LastResetTimestamp = now, List = {} },
					Weekly = { LastResetTimestamp = now, List = {} },
				}
			end

			if dailyNeedsReconcile then
				local oldProgress = {}
				if not isDailyExpired and p.Quests.Daily and p.Quests.Daily.List then
					for _, item in ipairs(p.Quests.Daily.List) do
						oldProgress[item.Id] = item
					end
				end

				p.Quests.Daily.LastResetTimestamp = (isDailyExpired or p.Quests.Daily.LastResetTimestamp == 0) and now or p.Quests.Daily.LastResetTimestamp
				p.Quests.Daily.List = {}
				for _, q in ipairs(QuestData.DailyQuests) do
					local existing = oldProgress[q.Id]
					table.insert(p.Quests.Daily.List, {
						Id = q.Id,
						Progress = existing and existing.Progress or 0,
						Target = q.TargetCount,
						Claimed = existing and existing.Claimed or false,
					})
				end
			end

			if weeklyNeedsReconcile then
				local oldProgress = {}
				if not isWeeklyExpired and p.Quests.Weekly and p.Quests.Weekly.List then
					for _, item in ipairs(p.Quests.Weekly.List) do
						oldProgress[item.Id] = item
					end
				end

				p.Quests.Weekly.LastResetTimestamp = (isWeeklyExpired or p.Quests.Weekly.LastResetTimestamp == 0) and now or p.Quests.Weekly.LastResetTimestamp
				p.Quests.Weekly.List = {}
				for _, q in ipairs(QuestData.WeeklyQuests) do
					local existing = oldProgress[q.Id]
					table.insert(p.Quests.Weekly.List, {
						Id = q.Id,
						Progress = existing and existing.Progress or 0,
						Target = q.TargetCount,
						Claimed = existing and existing.Claimed or false,
					})
				end
			end
		end)

		RetentionRemotes.QuestsUpdated:FireClient(player)
		print(`[QuestService] Reconciled and updated quest catalog for {player.Name}!`)
	end
end

function QuestService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._rampDebounces)
	self.QuestCompleted:Destroy()
end

return QuestService
