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
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local PlayerRemotes = require(ReplicatedStorage.Shared.Utility.Network.PlayerRemotes)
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

local PlayerDataService = {}
PlayerDataService.__index = PlayerDataService

function PlayerDataService.new()
	local self = setmetatable({}, PlayerDataService)
	self._profiles = {} :: { [Player]: any }
	self._data = {} :: { [Player]: PlayerProfile }
	self._connections = {} :: { RBXScriptConnection }
	self._profileStore = nil :: any

	self.ProfileLoaded = Signal.new() :: Signal.Signal<Player, PlayerProfile>
	self.ProfileRemoving = Signal.new() :: Signal.Signal<Player>
	self.SpeedGained = Signal.new() :: Signal.Signal<Player, number>

	return self
end

function PlayerDataService:Init(): ()
	-- Initialize ProfileStore or in-memory fallback
	if ProfileStore then
		local success, store = pcall(function()
			return ProfileStore.New("PlayerData_v1", GameConfig.DEFAULT_PROFILE)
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
			if settingName == "SpeedScalePercent" and typeof(value) == "number" then
				local clamped = math.clamp(math.floor(value), 1, 100)
				profile.Settings.SpeedScalePercent = clamped
			elseif settingName == "FOVToggle" and typeof(value) == "boolean" then
				profile.Settings.FOVToggle = value
			elseif (settingName == "MusicVolume" or settingName == "SFXVolume") and typeof(value) == "number" then
				profile.Settings[settingName] = math.clamp(math.floor(value), 0, 100)
			end
		end)
	end)

	PlayerRemotes.DevResetData.OnServerInvoke = function(player: Player)
		if RunService:IsStudio() then
			return self:ResetData(player)
		end
		return false
	end
end

function PlayerDataService:Start(): ()
	local function onPlayerAdded(player: Player)
		self:_loadProfile(player)

		if RunService:IsStudio() then
			player.Chatted:Connect(function(message)
				local lower = string.lower(string.gsub(message, "^%s*(.-)%s*$", "%1"))
				if lower == "/nuke" or lower == "/reset" then
					self:ResetData(player)
				elseif lower == "/max" or lower == "/level25" then
					self:Mutate(player, function(p)
						local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
						p.Level = maxLevel
						p.Speed = MathUtil.calculateSpeedRequiredForLevel(maxLevel)
					end)
					print(`[PlayerDataService Dev] Set {player.Name} to Max Level!`)
				elseif lower == "/gems" or lower == "/addgems" then
					self:Mutate(player, function(p)
						p.Gems += 50000
					end)
					print(`[PlayerDataService Dev] Granted 50,000 Gems to {player.Name}!`)
				elseif lower == "/spin" or lower == "/freespin" or lower == "/resetspin" or lower == "/addspins" then
					self:Mutate(player, function(p)
						if not p.Wheel then
							p.Wheel = { LastFreeSpinTimestamp = 0, AvailablePaidSpins = 0 }
						end
						p.Wheel.LastFreeSpinTimestamp = 0
						p.Wheel.AvailablePaidSpins = (p.Wheel.AvailablePaidSpins or 0) + 5
					end)
					print(`[PlayerDataService Dev] Reset wheel cooldown & granted +5 spins to {player.Name}!`)
				elseif lower == "/daily" or lower == "/resetdaily" then
					self:Mutate(player, function(p)
						if not p.DailyLogin then
							p.DailyLogin = { CurrentDay = 1, LastClaimTimestamp = 0, Streak = 1, Completed = false }
						end
						p.DailyLogin.LastClaimTimestamp = 0
						p.DailyLogin.Completed = false
					end)
					print(`[PlayerDataService Dev] Reset daily login cooldown for {player.Name}!`)
				elseif lower == "/playtime" or lower == "/addplaytime" or lower == "/time" then
					self:Mutate(player, function(p)
						if not p.PlaytimeRewards then
							p.PlaytimeRewards = { ClaimedTiers = {}, SessionPlaytime = 0, CycleCount = 0, LastCycleResetTimestamp = 0, SessionStart = 0 }
						end
						p.PlaytimeRewards.SessionPlaytime = (p.PlaytimeRewards.SessionPlaytime or 0) + 900
					end)
					print(`[PlayerDataService Dev] Added +15 minutes playtime to {player.Name}!`)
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
	self._data[player] = data

	-- Sync to client
	PlayerRemotes.SyncData:FireClient(player, { Data = data })
	self.ProfileLoaded:Fire(player, data)
	print(`[PlayerDataService] Loaded profile for {player.Name} (UserId: {player.UserId})`)
end

function PlayerDataService:_unloadProfile(player: Player): ()
	self.ProfileRemoving:Fire(player)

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

function PlayerDataService:Mutate(player: Player, mutator: (profile: PlayerProfile) -> ()): boolean
	local data = self._data[player]
	if not data then
		return false
	end

	local oldSpeed = data.Speed or 0

	mutator(data)

	local newSpeed = data.Speed or 0
	if newSpeed > oldSpeed then
		self.SpeedGained:Fire(player, newSpeed - oldSpeed)
	end

	PlayerRemotes.SyncData:FireClient(player, { Data = data })
	return true
end

function PlayerDataService:ResetData(player: Player): boolean
	local data = deepCopy(GameConfig.DEFAULT_PROFILE)
	self._data[player] = data
	if self._profiles[player] then
		self._profiles[player].Data = data
	end

	-- Reset character physical movement stats
	if player.Character then
		local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.WalkSpeed = GameConfig.BASE_WALKSPEED
			humanoid.JumpHeight = GameConfig.BASE_JUMP_HEIGHT
			humanoid.JumpPower = GameConfig.BASE_JUMP_POWER
		end
	end

	PlayerRemotes.SyncData:FireClient(player, { Data = data })
	print(`[PlayerDataService] Nuked and reset profile for {player.Name}!`)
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
end

return PlayerDataService
