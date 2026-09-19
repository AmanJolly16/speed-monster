--!strict
--[[
    PlayerDataService.luau
    Manages persistent player profiles with session locking, auto-save, schema reconciliation,
    and safe server mutations using ProfileStore pattern.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Types = require(ReplicatedStorage.Shared.Types.PlayerTypes)
local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local PlayerRemotes = require(ReplicatedStorage.Shared.Utility.Network.PlayerRemotes)
local RankConfig = require(ReplicatedStorage.Shared.Config.RankConfig)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

export type PlayerProfile = Types.PlayerProfile

-- Helper to deep copy a table
local function deepCopy<T>(original: T): T
	if typeof(original) ~= "table" then
		return original
	end
	local copy = {}
	for k, v in pairs(original :: any) do
		copy[k] = deepCopy(v)
	end
	return copy :: any
end

-- Helper to reconcile missing keys from template into loaded data
local function reconcile(target: { [any]: any }, template: { [any]: any })
	for k, v in pairs(template) do
		if target[k] == nil then
			target[k] = deepCopy(v)
		elseif typeof(target[k]) == "table" and typeof(v) == "table" then
			reconcile(target[k], v)
		end
	end
end

-- ProfileStore loader (gracefully falls back to robust in-memory mock if ProfileStore is not installed via Wally yet)
local ProfileStore: any = nil
pcall(function()
	local packages = ReplicatedStorage.Shared:FindFirstChild("Packages")
	if packages and packages:FindFirstChild("ProfileStore") then
		ProfileStore = require(packages.ProfileStore)
	elseif ReplicatedStorage:FindFirstChild("Packages") and ReplicatedStorage.Packages:FindFirstChild("ProfileStore") then
		ProfileStore = require(ReplicatedStorage.Packages.ProfileStore)
	end
end)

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

local PlayerDataService = {}
PlayerDataService.__index = PlayerDataService

function PlayerDataService.new()
	local self = setmetatable({}, PlayerDataService)
	self._profiles = {} :: { [Player]: any }
	self._data = {} :: { [Player]: PlayerProfile }
	self._sessionStarts = {} :: { [Player]: number }
	self._connections = {} :: { RBXScriptConnection }
	self._profileStore = nil :: any

	self.ProfileLoaded = Signal.new() :: Signal.Signal<Player, PlayerProfile>
	self.ProfileRemoving = Signal.new() :: Signal.Signal<Player>
	self.SpeedGained = Signal.new() :: Signal.Signal<Player, number>
	self.DataReset = Signal.new() :: Signal.Signal<Player>

	return self
end

function PlayerDataService:Init(): ()
	-- Initialize ProfileStore or in-memory fallback
	if ProfileStore then
		local success, store = pcall(function()
			return ProfileStore.New("PlayerData_Prod_v1", GameConfig.DEFAULT_PROFILE)
		end)
		if success and store then
			self._profileStore = store
			print("[PlayerDataService] Initialized with ProfileStore.")
		else
			warn("[PlayerDataService] ProfileStore initialization failed. Running in memory mode.")
		end
	else
		print("[PlayerDataService] ProfileStore package not found. Running in mock in-memory mode for development.")
	end

	-- Wire network handlers
	PlayerRemotes.RequestProfile.OnServerInvoke = function(player: Player)
		local data = self._data[player]
		if data then
			return data
		end
		-- Wait up to 5 seconds for profile to load
		local waited = 0
		while not self._data[player] and waited < 5 and player.Parent == Players do
			task.wait(0.2)
			waited += 0.2
		end
		return self._data[player]
	end

	PlayerRemotes.UpdateSetting.OnServerEvent:Connect(function(player: Player, settingName: unknown, value: unknown)
		if typeof(settingName) ~= "string" then
			return
		end

		self:Mutate(player, function(profile)
			if not profile.Settings then
				profile.Settings = {
					SpeedScalePercent = 100,
					FOVToggle = true,
					MusicVolume = 100,
					SFXVolume = 100,
					AudioEnabled = true,
					SpeedLimit = nil,
					JumpLimit = nil,
				}
			end

			if settingName == "SpeedScalePercent" and typeof(value) == "number" then
				local clamped = math.clamp(math.floor(value), 1, 100)
				profile.Settings.SpeedScalePercent = clamped
			elseif settingName == "FOVToggle" and typeof(value) == "boolean" then
				profile.Settings.FOVToggle = value
			elseif settingName == "AudioEnabled" and typeof(value) == "boolean" then
				profile.Settings.AudioEnabled = value
			elseif settingName == "SpeedLimit" then
				if typeof(value) == "number" then
					profile.Settings.SpeedLimit = math.max(0, math.floor(value))
				else
					profile.Settings.SpeedLimit = nil
				end
			elseif settingName == "JumpLimit" then
				if typeof(value) == "number" then
					profile.Settings.JumpLimit = math.max(0, math.floor(value))
				else
					profile.Settings.JumpLimit = nil
				end
			elseif (settingName == "MusicVolume" or settingName == "SFXVolume") and typeof(value) == "number" then
				profile.Settings[settingName] = math.clamp(math.floor(value), 0, 100)
			end
		end)
	end)

	PlayerRemotes.DevResetData.OnServerInvoke = function(player: Player)
		if isAuthorizedAdmin(player) then
			return self:ResetData(player)
		end
		return false
	end
end

function PlayerDataService:Start(): ()
	local function onPlayerAdded(player: Player)
		self:_loadProfile(player)

		if isAuthorizedAdmin(player) then
			player.Chatted:Connect(function(message)
				local trimmed = string.gsub(message, "^%s*(.-)%s*$", "%1")
				local lower = string.lower(trimmed)
				local cmd = lower
				if string.sub(cmd, 1, 1) == "/" or string.sub(cmd, 1, 1) == ";" or string.sub(cmd, 1, 1) == ":" then
					cmd = string.sub(cmd, 2)
				end

				if cmd == "nuke" or cmd == "reset" or cmd == "resetdata" or cmd == "wipe" or cmd == "wipedata" or cmd == "clear" or cmd == "cleardata" then
					self:ResetData(player)
				elseif cmd == "max" or cmd == "level25" or cmd == "maxlevel" then
					self:Mutate(player, function(p)
						local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
						p.Level = maxLevel
						p.Speed = MathUtil.calculateSpeedRequiredForLevel(maxLevel)
					end)
					print(`[PlayerDataService Dev] Set {player.Name} to Max Level!`)
				elseif cmd == "gems" or cmd == "addgems" or cmd == "freegems" then
					self:Mutate(player, function(p)
						p.Gems += 50000
					end)
					print(`[PlayerDataService Dev] Granted 50,000 Gems to {player.Name}!`)
				elseif cmd == "spin" or cmd == "freespin" or cmd == "resetspin" or cmd == "addspins" then
					self:Mutate(player, function(p)
						if not p.Wheel then
							p.Wheel = { LastFreeSpinTimestamp = 0, AvailablePaidSpins = 0, AvailableSpins = 0, NextFreeSpinTimestamp = 0 }
						end
						p.Wheel.LastFreeSpinTimestamp = 0
						p.Wheel.NextFreeSpinTimestamp = 0
						p.Wheel.AvailableSpins = (p.Wheel.AvailableSpins or p.Wheel.AvailablePaidSpins or 0) + 5
						p.Wheel.AvailablePaidSpins = p.Wheel.AvailableSpins
					end)
					print(`[PlayerDataService Dev] Reset wheel cooldown & granted +5 spins to {player.Name}!`)
				elseif cmd == "daily" or cmd == "resetdaily" then
					self:Mutate(player, function(p)
						if not p.DailyLogin then
							p.DailyLogin = { CurrentDay = 1, LastClaimTimestamp = 0, Streak = 1, Completed = false }
						end
						p.DailyLogin.LastClaimTimestamp = 0
						p.DailyLogin.Completed = false
					end)
					print(`[PlayerDataService Dev] Reset daily login cooldown for {player.Name}!`)
				elseif string.sub(cmd, 1, 12) == "setplaytime " then
					local sec = tonumber(string.sub(cmd, 13)) or 0
					self:Mutate(player, function(p)
						p.TotalPlaytime = sec
					end)
					self._sessionStarts[player] = os.clock()
					print(`[PlayerDataService Dev] Set TotalPlaytime to {sec}s ({math.floor(sec / 60)} mins) for {player.Name}!`)
				elseif cmd == "playtime" or string.sub(cmd, 1, 9) == "playtime " then
					local sec = tonumber(string.sub(cmd, 10))
					if sec then
						self:Mutate(player, function(p)
							p.TotalPlaytime = sec
						end)
						self._sessionStarts[player] = os.clock()
						print(`[PlayerDataService Dev] Set TotalPlaytime to {sec}s for {player.Name}!`)
					else
						local cur = (self._data[player] and self._data[player].TotalPlaytime or 0)
						print(`[PlayerDataService Dev] TotalPlaytime for {player.Name} is {cur}s ({math.floor(cur / 60)} mins)`)
					end
				elseif cmd == "addplaytime" or cmd == "time" then
					self:Mutate(player, function(p)
						if not p.PlaytimeRewards then
							p.PlaytimeRewards = { ClaimedTiers = {}, SessionPlaytime = 0, CycleCount = 0, LastCycleResetTimestamp = 0, SessionStart = 0, CycleCompletionTimestamp = 0 }
						end
						p.PlaytimeRewards.SessionPlaytime = (p.PlaytimeRewards.SessionPlaytime or 0) + 900
					end)
					print(`[PlayerDataService Dev] Added +15 minutes timed rewards playtime to {player.Name}!`)
				elseif string.sub(cmd, 1, 9) == "setraces " or string.sub(cmd, 1, 6) == "races " then
					local argStr = if string.sub(cmd, 1, 9) == "setraces " then string.sub(cmd, 10) else string.sub(cmd, 7)
					local racesNum = tonumber(argStr) or 0
					self:Mutate(player, function(p)
						p.RacesWon = racesNum
					end)
					local rank = RankConfig.getRankForRaces(racesNum)
					print(`[PlayerDataService Dev] Set RacesWon to {racesNum} (Rank: {rank.Title}) for {player.Name}!`)
				elseif string.sub(cmd, 1, 13) == "setranktitle " or string.sub(cmd, 1, 9) == "settitle " then
					local searchTitle = if string.sub(cmd, 1, 13) == "setranktitle " then string.sub(trimmed, 14) else string.sub(trimmed, 10)
					local rank = RankConfig.getRankByTitle(searchTitle)
					if rank then
						self:Mutate(player, function(p)
							p.RacesWon = rank.RequiredRaces
						end)
						print(`[PlayerDataService Dev] Set Rank to '{rank.Title}' ({rank.RequiredRaces} races) for {player.Name}!`)
					else
						print(`[PlayerDataService Dev] Rank title '{searchTitle}' not found.`)
					end
				end
			end)
		end
	end

	table.insert(
		self._connections,
		Players.PlayerAdded:Connect(onPlayerAdded)
	)

	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self:_unloadProfile(player)
		end)
	)

	for _, player in Players:GetPlayers() do
		task.spawn(function()
			onPlayerAdded(player)
		end)
	end

	-- Periodic TotalPlaytime persistence loop (flushes session elapsed seconds every 30s)
	task.spawn(function()
		while true do
			task.wait(30)
			for _, player in Players:GetPlayers() do
				local start = self._sessionStarts[player]
				local data = self._data[player]
				if start and data then
					local delta = math.floor(os.clock() - start)
					if delta > 0 then
						data.TotalPlaytime = (data.TotalPlaytime or 0) + delta
						self._sessionStarts[player] = os.clock()
					end
				end
			end
		end
	end)

	game:BindToClose(function()
		for _, player in Players:GetPlayers() do
			self:_unloadProfile(player)
		end
	end)
end

function PlayerDataService:_loadProfile(player: Player): ()
	local data: PlayerProfile

	if self._profileStore then
		local profile = self._profileStore:StartSessionAsync(`Player_{player.UserId}`, {
			Cancel = function()
				return player.Parent ~= Players
			end,
		})

		if profile == nil then
			player:Kick("Failed to load your save data. Please rejoin.")
			return
		end

		profile:AddUserId(player.UserId)
		profile:Reconcile()

		profile.OnSessionEnd:Connect(function()
			self._profiles[player] = nil
			self._data[player] = nil
			player:Kick("Your data session ended unexpectedly. Please rejoin.")
		end)

		if player.Parent ~= Players then
			profile:EndSession()
			return
		end

		self._profiles[player] = profile
		data = profile.Data
	else
		-- In-memory mock session
		data = deepCopy(GameConfig.DEFAULT_PROFILE)
	end

	reconcile(data, GameConfig.DEFAULT_PROFILE)

	-- Guarantee TotalSpeedEarned and TotalGemsEarned are initialized
	if not data.TotalSpeedEarned or data.TotalSpeedEarned < (data.Speed or 0) then
		data.TotalSpeedEarned = data.Speed or 0
	end
	if not data.TotalGemsEarned or data.TotalGemsEarned < (data.Gems or 0) then
		data.TotalGemsEarned = data.Gems or 0
	end
	if not data.TotalPlaytime then
		data.TotalPlaytime = 0
	end

	self._sessionStarts[player] = os.clock()
	self._data[player] = data

	-- Initialize Roblox CoreGui leaderstats & Overhead Rank attributes
	self:_setupLeaderstats(player, data)
	self:_updateRankAttributes(player, data.RacesWon or 0)

	-- Sync to client
	PlayerRemotes.SyncData:FireClient(player, { Data = data })
	self.ProfileLoaded:Fire(player, data)
	print(`[PlayerDataService] Loaded profile for {player.Name} (UserId: {player.UserId}) | TotalPlaytime: {data.TotalPlaytime}s`)
end

--[[
    Updates authoritative RankTitle, RankColor, and RacesWon replicated attributes on player.
]]
function PlayerDataService:_updateRankAttributes(player: Player, racesWon: number): ()
	local rank = RankConfig.getRankForRaces(racesWon)
	player:SetAttribute("RankTitle", rank.Title)
	player:SetAttribute("RankColor", rank.Color)
	player:SetAttribute("RankTextColor", rank.TextColor)
	player:SetAttribute("RankStrokeColor", rank.StrokeColor)
	player:SetAttribute("RacesWon", math.max(0, math.floor(racesWon or 0)))
end

--[[
    Creates the official Roblox leaderstats folder and columns (Speed, Gems, Rebirths, Races Won)
]]
function PlayerDataService:_setupLeaderstats(player: Player, data: PlayerProfile): ()
	local leaderstats = player:FindFirstChild("leaderstats") :: Folder?
	if not leaderstats then
		leaderstats = Instance.new("Folder")
		leaderstats.Name = "leaderstats"
		leaderstats.Parent = player
	end

	local function setStat(name: string, numVal: number): StringValue
		local formatted = FormatUtil.formatNumber(numVal)
		local val = leaderstats:FindFirstChild(name)
		if not val or not val:IsA("StringValue") then
			if val then
				val:Destroy()
			end
			val = Instance.new("StringValue")
			val.Name = name
			val.Value = formatted
			val.Parent = leaderstats
		else
			val.Value = formatted
		end
		return val :: StringValue
	end

	setStat("Speed", data.Speed or 0)
	setStat("Gems", data.Gems or 0)
	setStat("Rebirths", data.Rebirths or 0)
	setStat("Races Won", data.RacesWon or 0)
end

--[[
    Updates values in the player's leaderstats folder.
]]
function PlayerDataService:_updateLeaderstats(player: Player, data: PlayerProfile): ()
	local leaderstats = player:FindFirstChild("leaderstats")
	if not leaderstats then
		self:_setupLeaderstats(player, data)
		return
	end

	local function setStat(name: string, numVal: number)
		local formatted = FormatUtil.formatNumber(numVal)
		local val = leaderstats:FindFirstChild(name)
		if not val or not val:IsA("StringValue") then
			if val then
				val:Destroy()
			end
			val = Instance.new("StringValue")
			val.Name = name
			val.Value = formatted
			val.Parent = leaderstats
		else
			val.Value = formatted
		end
	end

	setStat("Speed", data.Speed or 0)
	setStat("Gems", data.Gems or 0)
	setStat("Rebirths", data.Rebirths or 0)
	setStat("Races Won", data.RacesWon or 0)
end

function PlayerDataService:_unloadProfile(player: Player): ()
	self.ProfileRemoving:Fire(player)

	local start = self._sessionStarts[player]
	local profileData = self._data[player]
	if start and profileData then
		local delta = math.floor(os.clock() - start)
		if delta > 0 then
			profileData.TotalPlaytime = (profileData.TotalPlaytime or 0) + delta
		end
		self._sessionStarts[player] = nil
	end

	local profile = self._profiles[player]
	if profile then
		profile:EndSession()
		self._profiles[player] = nil
	end

	self._data[player] = nil
end

function PlayerDataService:Get(player: Player): PlayerProfile?
	return self._data[player]
end

function PlayerDataService:GetTotalPlaytime(player: Player): number
	local data = self._data[player]
	if not data then
		return 0
	end
	local base = data.TotalPlaytime or 0
	local start = self._sessionStarts[player]
	local sessionElapsed = if start then math.floor(os.clock() - start) else 0
	return base + sessionElapsed
end

function PlayerDataService:Mutate(player: Player, mutator: (profile: PlayerProfile) -> ()): boolean
	local data = self._data[player]
	if not data then
		return false
	end

	local oldSpeed = data.Speed or 0
	local oldGems = data.Gems or 0

	mutator(data)

	local newSpeed = data.Speed or 0
	if newSpeed > oldSpeed then
		local gain = newSpeed - oldSpeed
		data.TotalSpeedEarned = (data.TotalSpeedEarned or oldSpeed) + gain
		self.SpeedGained:Fire(player, gain)
	end

	local newGems = data.Gems or 0
	if newGems > oldGems then
		local gemGain = newGems - oldGems
		data.TotalGemsEarned = (data.TotalGemsEarned or oldGems) + gemGain
	end

	-- Safety floor: Total earned should always be at least current amount
	if (data.TotalSpeedEarned or 0) < newSpeed then
		data.TotalSpeedEarned = newSpeed
	end
	if (data.TotalGemsEarned or 0) < newGems then
		data.TotalGemsEarned = newGems
	end

	-- Update Roblox default leaderstats & Overhead Rank attributes
	self:_updateLeaderstats(player, data)
	self:_updateRankAttributes(player, data.RacesWon or 0)

	PlayerRemotes.SyncData:FireClient(player, { Data = data })
	return true
end

function PlayerDataService:ResetData(player: Player): boolean
	local data = deepCopy(GameConfig.DEFAULT_PROFILE)
	self._data[player] = data
	if self._profiles[player] then
		self._profiles[player].Data = data
	end
	self._sessionStarts[player] = os.clock()

	self:_updateLeaderstats(player, data)
	self:_updateRankAttributes(player, data.RacesWon or 0)

	-- Reset character physical movement stats
	if player.Character then
		local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.WalkSpeed = GameConfig.BASE_WALKSPEED
			humanoid.JumpHeight = GameConfig.BASE_JUMP_HEIGHT
			humanoid.JumpPower = GameConfig.BASE_JUMP_POWER
		end
	end

	self.DataReset:Fire(player)
	PlayerRemotes.SyncData:FireClient(player, { Data = data })
	print(`[PlayerDataService] 💣 NUKED and fully reset all data for {player.Name}!`)
	return true
end

function PlayerDataService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	self.ProfileLoaded:Destroy()
	self.ProfileRemoving:Destroy()
	self.SpeedGained:Destroy()
	self.DataReset:Destroy()
end

return PlayerDataService
