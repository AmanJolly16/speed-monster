--!strict
--[[
    LeaderboardService.luau
    Authoritative Server Global Leaderboard Engine.
    Engineered for massive concurrency (50k - 500k CCU):
    - Manages 4 competitive OrderedDataStores (Speed, Gems, Rebirths, RacesWon)
    - Rate-limit optimized periodic batch flushes (every 60-90s with randomized jitter)
    - Automated 60-second Top 100 synchronization loop
    - Single-batch UserInfo resolution via UserService:GetUserInfosByUserIdsAsync
    - Caches formatted Top 100 rankings in memory and broadcasts to clients
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserService = game:GetService("UserService")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local LeaderboardConfig = require(ReplicatedStorage.Shared.Config.LeaderboardConfig)
local LeaderboardRemotes = require(ReplicatedStorage.Shared.Utility.Network.LeaderboardRemotes)
local Types = require(ReplicatedStorage.Shared.Types.PlayerTypes)

export type LeaderboardCategory = LeaderboardConfig.LeaderboardCategory
export type LeaderboardEntry = Types.LeaderboardEntry
export type LeaderboardCategoryData = Types.LeaderboardCategoryData

local AUTHORIZED_ADMIN_USERNAMES = {
	["hicnunc"] = true,
	["vxmpirehuntxr"] = true,
	["amanjolly16"] = true,
}

local function isAuthorizedAdmin(player: Player): boolean
	if RunService:IsStudio() then
		return true
	end
	if AUTHORIZED_ADMIN_USERNAMES[string.lower(player.Name)] then
		return true
	end
	if game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId then
		return true
	end
	return false
end

local LeaderboardService = {}
LeaderboardService.__index = LeaderboardService

function LeaderboardService.new(playerDataService: any)
	local self = setmetatable({}, LeaderboardService)
	self._playerDataService = playerDataService

	self._stores = {} :: { [LeaderboardCategory]: OrderedDataStore }
	self._cache = {} :: { [LeaderboardCategory]: { LeaderboardEntry } }
	self._lastUpdated = {} :: { [LeaderboardCategory]: number }
	self._userInfoCache = {} :: { [number]: { Username: string, DisplayName: string } }
	self._lastFlushedScores = {} :: { [Player]: { [LeaderboardCategory]: number } }
	self._connections = {} :: { RBXScriptConnection }

	return self
end

function LeaderboardService:Init(): ()
	-- 1. Initialize OrderedDataStores
	for category, def in pairs(LeaderboardConfig.Categories) do
		local success, store = pcall(function()
			return DataStoreService:GetOrderedDataStore(def.DataStoreName)
		end)
		if success and store then
			self._stores[category] = store
		else
			warn(`[LeaderboardService] Failed to initialize OrderedDataStore for '{category}':`, store)
		end

		self._cache[category] = {}
		self._lastUpdated[category] = 0
	end

	-- 2. Network handler for client queries
	LeaderboardRemotes.GetLeaderboardData.OnServerInvoke = function(player: Player)
		return self:GetAllLeaderboardData()
	end

	-- 3. Track player connections for flushing & rank tags
	table.insert(
		self._connections,
		Players.PlayerAdded:Connect(function(player)
			self._lastFlushedScores[player] = {
				Speed = 0,
				Gems = 0,
				Rebirths = 0,
				RacesWon = 0,
			}
			self:_setupPlayerChatCommands(player)
			self:_updatePlayerRank(player)
		end)
	)

	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self:_flushPlayer(player)
			self._lastFlushedScores[player] = nil
		end)
	)

	for _, player in Players:GetPlayers() do
		self._lastFlushedScores[player] = {
			Speed = 0,
			Gems = 0,
			Rebirths = 0,
			RacesWon = 0,
		}
		self:_setupPlayerChatCommands(player)
		self:_updatePlayerRank(player)
	end

	-- 4. Listen for authoritative Player DataReset (e.g. /nuke) to wipe OrderedDataStore records
	if self._playerDataService and self._playerDataService.DataReset then
		table.insert(
			self._connections,
			self._playerDataService.DataReset:Connect(function(player: Player)
				self:WipePlayerLeaderboardData(player)
			end)
		)
	end

	game:BindToClose(function()
		for _, player in Players:GetPlayers() do
			self:_flushPlayer(player)
		end
	end)
end

function LeaderboardService:Start(): ()
	-- Initial fetch
	task.spawn(function()
		self:_refreshAllLeaderboards()
	end)

	-- 1. Global Refresh Loop (Reads top 100 every 60 seconds)
	task.spawn(function()
		while true do
			task.wait(LeaderboardConfig.GLOBAL_REFRESH_INTERVAL)
			self:_refreshAllLeaderboards()
		end
	end)

	-- 2. Batched Player Flush Loop (Writes local scores every 60-90s with jitter)
	task.spawn(function()
		while true do
			local jitter = (math.random() - 0.5) * (LeaderboardConfig.FLUSH_JITTER_SECONDS * 2)
			local sleepTime = math.max(30, LeaderboardConfig.BATCH_FLUSH_INTERVAL + jitter)
			task.wait(sleepTime)
			self:_flushAllOnlinePlayers()
		end
	end)
end

--[[
    Flushes all online players on this server to OrderedDataStore if scores have increased.
]]
function LeaderboardService:_flushAllOnlinePlayers(): ()
	for _, player in Players:GetPlayers() do
		self:_flushPlayer(player)
	end
end

--[[
    Saves a single player's scores to OrderedDataStore.
]]
function LeaderboardService:_flushPlayer(player: Player): ()
	if not player or player.Parent ~= Players and player.UserId <= 0 then
		return
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	local lastFlushed = self._lastFlushedScores[player]
	if not lastFlushed then
		lastFlushed = { Speed = 0, Gems = 0, Rebirths = 0, RacesWon = 0 }
		self._lastFlushedScores[player] = lastFlushed
	end

	local currentScores: { [LeaderboardCategory]: number } = {
		Speed = math.max(0, math.floor(profile.TotalSpeedEarned or profile.Speed or 0)),
		Gems = math.max(0, math.floor(profile.TotalGemsEarned or profile.Gems or 0)),
		Rebirths = math.max(0, math.floor(profile.Rebirths or 0)),
		RacesWon = math.max(0, math.floor(profile.RacesWon or 0)),
	}

	for category, score in pairs(currentScores) do
		local store = self._stores[category]
		local prevScore = lastFlushed[category] or 0

		-- Only save if score changed and is positive
		if store and score > 0 and score ~= prevScore then
			task.spawn(function()
				local success, err = pcall(function()
					store:SetAsync(tostring(player.UserId), score)
				end)
				if success then
					lastFlushed[category] = score
				else
					warn(`[LeaderboardService] Failed to flush '{category}' for {player.Name} (UserId: {player.UserId}):`, err)
				end
			end)
		end
	end
end

--[[
    Fetches Top 100 entries for all categories from OrderedDataStore and broadcasts to clients.
]]
function LeaderboardService:_refreshAllLeaderboards(): ()
	print("[LeaderboardService] Synchronizing Top 100 Global Leaderboards...")

	for category, def in pairs(LeaderboardConfig.Categories) do
		local store = self._stores[category]
		if not store then
			continue
		end

		local success, pages = pcall(function()
			return store:GetSortedAsync(false, LeaderboardConfig.TOP_COUNT)
		end)

		if success and pages then
			local pageEntries = pages:GetCurrentPage()
			local rawList: { { UserId: number, Value: number } } = {}
			local userIdsToResolve: { number } = {}

			for _, item in ipairs(pageEntries) do
				local userId = tonumber(item.key)
				local value = tonumber(item.value) or 0
				if userId and userId > 0 then
					table.insert(rawList, { UserId = userId, Value = value })
					if not self._userInfoCache[userId] then
						table.insert(userIdsToResolve, userId)
					end
				end
			end

			-- Batch resolve unknown usernames via UserService
			self:_resolveUsernamesBatch(userIdsToResolve)

			-- Build formatted Top 100 list
			local formattedEntries: { LeaderboardEntry } = {}
			for rank, item in ipairs(rawList) do
				local user = self._userInfoCache[item.UserId]
				local username = user and user.Username or `Player_{item.UserId}`
				local displayName = user and user.DisplayName or username

				table.insert(formattedEntries, {
					Rank = rank,
					UserId = item.UserId,
					Username = username,
					DisplayName = displayName,
					Value = item.Value,
					FormattedValue = FormatUtil.formatNumber(item.Value),
				})
			end

			self._cache[category] = formattedEntries
			self._lastUpdated[category] = os.time()
		else
			warn(`[LeaderboardService] Failed to fetch leaderboard '{category}':`, pages)
		end
	end

	-- Broadcast updated global rankings to all connected clients
	local payload = self:GetAllLeaderboardData()
	LeaderboardRemotes.LeaderboardDataUpdated:FireAllClients(payload)

	-- Update online player rank tags
	self:_updateOnlinePlayerRanks()

	print("[LeaderboardService] Global Leaderboards refreshed and published to all clients.")
end

--[[
    Batch-resolves user display names and handles using UserService:GetUserInfosByUserIdsAsync.
]]
function LeaderboardService:_resolveUsernamesBatch(userIds: { number }): ()
	if #userIds == 0 then
		return
	end

	-- Chunk into max 100 per call as per Roblox API limits
	local chunkSize = 100
	for i = 1, #userIds, chunkSize do
		local chunk = {}
		for j = i, math.min(i + chunkSize - 1, #userIds) do
			table.insert(chunk, userIds[j])
		end

		local success, results = pcall(function()
			return UserService:GetUserInfosByUserIdsAsync(chunk)
		end)

		if success and results then
			for _, info in ipairs(results) do
				self._userInfoCache[info.Id] = {
					Username = info.Username,
					DisplayName = info.DisplayName or info.Username,
				}
			end
		else
			-- Fallback: Individual pcalls to Players:GetNameFromUserIdAsync
			for _, uid in ipairs(chunk) do
				local nameSuccess, name = pcall(function()
					return Players:GetNameFromUserIdAsync(uid)
				end)
				if nameSuccess and name then
					self._userInfoCache[uid] = {
						Username = name,
						DisplayName = name,
					}
				end
			end
		end
	end
end

--[[
    Returns full leaderboard payload for all categories formatted for client consumption.
]]
function LeaderboardService:GetAllLeaderboardData(): { [string]: LeaderboardCategoryData }
	local payload: { [string]: LeaderboardCategoryData } = {}

	for category, def in pairs(LeaderboardConfig.Categories) do
		payload[category] = {
			Category = category,
			DisplayName = def.DisplayName,
			LastUpdated = self._lastUpdated[category] or os.time(),
			Entries = self._cache[category] or {},
		}
	end

	return payload
end

--[[
    Evaluates each online player's highest (lowest numerical) leaderboard rank across all 4 categories.
    If in Top 100, sets replicated attributes LeaderboardTag, LeaderboardRank, LeaderboardCategory.
]]
function LeaderboardService:_updateOnlinePlayerRanks(): ()
	for _, player in Players:GetPlayers() do
		self:_updatePlayerRank(player)
	end
end

function LeaderboardService:_updatePlayerRank(player: Player): ()
	local bestRank: number? = nil
	local bestCategory: LeaderboardCategory? = nil
	local bestIcon: string? = nil

	for category, def in pairs(LeaderboardConfig.Categories) do
		local entries = self._cache[category]
		if entries then
			for rank, entry in ipairs(entries) do
				if entry.UserId == player.UserId then
					if not bestRank or rank < bestRank then
						bestRank = rank
						bestCategory = category
						bestIcon = def.Icon
					end
					break
				end
			end
		end
	end

	if bestRank and bestRank <= LeaderboardConfig.TOP_COUNT and bestIcon then
		local tag = `[{bestIcon} #{bestRank}]`
		player:SetAttribute("LeaderboardTag", tag)
		player:SetAttribute("LeaderboardRank", bestRank)
		player:SetAttribute("LeaderboardCategory", bestCategory)
		player:SetAttribute("LeaderboardIcon", bestIcon)
	else
		-- Preserve manual debug override if present in Studio
		if not player:GetAttribute("IsManualRank") then
			player:SetAttribute("LeaderboardTag", nil)
			player:SetAttribute("LeaderboardRank", nil)
			player:SetAttribute("LeaderboardCategory", nil)
			player:SetAttribute("LeaderboardIcon", nil)
		end
	end
end

--[[
    Wipes all OrderedDataStore leaderboard records for a player when data is nuked/reset.
]]
function LeaderboardService:WipePlayerLeaderboardData(player: Player): ()
	self._lastFlushedScores[player] = {
		Speed = 0,
		Gems = 0,
		Rebirths = 0,
		RacesWon = 0,
	}

	task.spawn(function()
		for category, store in pairs(self._stores) do
			if store then
				pcall(function()
					store:RemoveAsync(tostring(player.UserId))
				end)
			end
		end
		print(`[LeaderboardService] 💣 Cleared leaderboard records for {player.Name} (UserId: {player.UserId})`)
		self:_refreshAllLeaderboards()
	end)
end

--[[
    Chat command setup for developer testing (;setrank, /setrank, ;clearrank).
]]
function LeaderboardService:_setupPlayerChatCommands(player: Player): ()
	if not isAuthorizedAdmin(player) then
		return
	end

	player.Chatted:Connect(function(msg: string)
		local trimmed = string.gsub(msg, "^%s*(.-)%s*$", "%1")
		local lower = string.lower(trimmed)

		local firstWord = string.split(lower, " ")[1] or ""
		local prefix = string.sub(firstWord, 1, 1)
		local baseWord = if prefix == "/" or prefix == ";" or prefix == ":" then string.sub(firstWord, 2) else firstWord

		if baseWord == "setrank" or baseWord == "rank" then
			local args = string.split(trimmed, " ")
			local catArg = string.lower(args[2] or "speed")
			local rankNum = tonumber(args[3]) or 5

			local matchedCategory: LeaderboardCategory = "Speed"
			local matchedIcon = "⚡"

			if string.find(catArg, "gem") then
				matchedCategory = "Gems"
				matchedIcon = "💎"
			elseif string.find(catArg, "rebirth") then
				matchedCategory = "Rebirths"
				matchedIcon = "🔄"
			elseif string.find(catArg, "race") or string.find(catArg, "win") then
				matchedCategory = "RacesWon"
				matchedIcon = "🏆"
			else
				matchedCategory = "Speed"
				matchedIcon = "⚡"
			end

			local tag = `[{matchedIcon} #{rankNum}]`
			player:SetAttribute("LeaderboardTag", tag)
			player:SetAttribute("LeaderboardRank", rankNum)
			player:SetAttribute("LeaderboardCategory", matchedCategory)
			player:SetAttribute("LeaderboardIcon", matchedIcon)
			player:SetAttribute("IsManualRank", true)

			print(`[LeaderboardService] 🛠️ [DEV COMMAND] Set Top 100 Rank tag to '{tag}' ({matchedCategory} #{rankNum}) for '{player.Name}'!`)
		elseif baseWord == "clearrank" or baseWord == "resetrank" then
			player:SetAttribute("LeaderboardTag", nil)
			player:SetAttribute("LeaderboardRank", nil)
			player:SetAttribute("LeaderboardCategory", nil)
			player:SetAttribute("LeaderboardIcon", nil)
			player:SetAttribute("IsManualRank", nil)
			print(`[LeaderboardService] 🛠️ [DEV COMMAND] Cleared Leaderboard Rank tag for '{player.Name}'!`)
		end
	end)
end

function LeaderboardService:Destroy(): ()
	for _, conn in ipairs(self._connections) do
		conn:Disconnect()
	end
	table.clear(self._connections)
end

return LeaderboardService
