--!strict
--[[
    AudioController.luau
    Manages sound effects, level-up fanfares, rebirth celebration audio,
    collectible pickup chimes, dynamic wind rush audio, background "GameSound",
    and in-race "RaceSound" (for participating racers).
    Synchronized with SettingsController (Audio ON/OFF).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local RebirthRemotes = require(ReplicatedStorage.Shared.Utility.Network.RebirthRemotes)
local RaceRemotes = require(ReplicatedStorage.Shared.Utility.Network.RaceRemotes)

local localPlayer = Players.LocalPlayer

local GAME_SOUND_VOLUME = 0.18
local RACE_SOUND_VOLUME = 0.35

local SOUND_IDS = {
	LevelUp = "rbxassetid://5153734608", -- Fanfare chime
	RebirthAudio = "rbxassetid://5153734608", -- Rebirth celebration sound
	OrbPickup = "rbxassetid://9069609200", -- Speed orb pickup
	GemPickup = "rbxassetid://9069609200", -- Gem crystal chime
	ButtonClick = "rbxassetid://6895079853", -- UI click
}

local AudioController = {}
AudioController.__index = AudioController

function AudioController.new(dataController: any, settingsController: any, raceController: any?)
	local self = setmetatable({}, AudioController)
	self._dataController = dataController
	self._settingsController = settingsController
	self._raceController = raceController
	self._sounds = {} :: { [string]: Sound }
	self._windSound = nil :: Sound?
	self._gameSound = nil :: Sound?
	self._raceSound = nil :: Sound?
	self._activeWinSound = nil :: Sound?
	self._lastWinSoundTime = 0
	self._isInRace = false
	self._character = nil :: Model?
	self._rootPart = nil :: BasePart?
	self._connections = {} :: { RBXScriptConnection }

	return self
end

function AudioController:Init(): ()
	-- Create sound container in SoundService
	local soundFolder = SoundService:FindFirstChild("SpeedMonsterSounds")
	if not soundFolder then
		local folder = Instance.new("Folder")
		folder.Name = "SpeedMonsterSounds"
		folder.Parent = SoundService
		soundFolder = folder
	end

	for name, id in pairs(SOUND_IDS) do
		local sound = Instance.new("Sound")
		sound.Name = name
		sound.SoundId = id
		sound.Volume = 0.5
		sound.Parent = soundFolder
		self._sounds[name] = sound
	end

	-- Wind loop sound
	self._windSound = self._sounds["WindRush"]
	if self._windSound then
		self._windSound.Looped = true
		self._windSound.Volume = 0
	end

	local lastRebirthTime = 0

	-- Level up audio listener (plays LevelUp sound ONLY on actual level increases, never on rebirth reset)
	self._dataController.LevelChanged:Connect(function(newLevel: number, oldLevel: number?)
		local isRebirthing = (os.clock() - lastRebirthTime) < 2.5
		local isActualLevelUp = (oldLevel ~= nil) and (newLevel > oldLevel)
		if isActualLevelUp and not isRebirthing and newLevel > 1 then
			SoundUtil.playSound("LevelUp", 0.75)
		end
	end)

	-- Rebirth audio listener (plays RebirthAudio sound ONCE on RebirthOccurred event)
	RebirthRemotes.RebirthOccurred.OnClientEvent:Connect(function()
		lastRebirthTime = os.clock()
		SoundUtil.playSound("RebirthAudio", 0.90)
	end)

	-- Settings audio listener (Audio ON / OFF switch)
	if self._settingsController then
		self._settingsController.SettingChanged:Connect(function(settingName: string, _value: any)
			if settingName == "AudioEnabled" then
				self:_updateMusicPlayback()
			end
		end)
	end

	-- Watch SoundService for "GameSound" or "RaceSound" if added dynamically
	table.insert(
		self._connections,
		SoundService.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("Sound") then
				if descendant.Name == "GameSound" then
					self._gameSound = descendant
					self:_updateMusicPlayback()
				elseif descendant.Name == "RaceSound" then
					self._raceSound = descendant
					self:_updateMusicPlayback()
				end
			end
		end)
	)

	-- Race Controller listeners (only switch to RaceSound for joined racers)
	if self._raceController then
		self._raceController.CountdownStarted:Connect(function()
			if self._raceController:IsJoined() then
				self._isInRace = true
				self:_updateMusicPlayback()
			end
		end)

		self._raceController.RaceStarted:Connect(function()
			if self._raceController:IsJoined() then
				self._isInRace = true
				self:_updateMusicPlayback()
			end
		end)

		self._raceController.RaceEnded:Connect(function()
			self._isInRace = false
			self:_updateMusicPlayback()
		end)

		self._raceController.IdleCountdownStarted:Connect(function()
			self._isInRace = false
			self:_updateMusicPlayback()
		end)

		self._raceController.InviteStarted:Connect(function()
			self._isInRace = false
			self:_updateMusicPlayback()
		end)

		self._raceController.PodiumReceived:Connect(function(podiumList: { any }, _mapName: string)
			if typeof(podiumList) == "table" then
				for _, entry in ipairs(podiumList) do
					local isLocal = (entry.UserId == localPlayer.UserId) or (entry.PlayerName == localPlayer.Name)
					if isLocal and entry.Placing and typeof(entry.Placing) == "number" and entry.Placing >= 1 and entry.Placing <= 3 then
						self:_playRaceWinSound()
						break
					end
				end
			end
		end)
	end

	-- Direct server event fallback when local racer finishes
	table.insert(
		self._connections,
		RaceRemotes.RaceFinished.OnClientEvent:Connect(function(payload: unknown)
			if typeof(payload) == "table" then
				local data = payload :: any
				if data.Finished == true then
					self._isInRace = false
					self:_updateMusicPlayback()
					if data.Placing and typeof(data.Placing) == "number" and data.Placing >= 1 and data.Placing <= 3 then
						self:_playRaceWinSound()
					end
				end
				if typeof(data.Podium) == "table" then
					for _, entry in ipairs(data.Podium) do
						local isLocal = (entry.UserId == localPlayer.UserId) or (entry.PlayerName == localPlayer.Name)
						if isLocal and entry.Placing and typeof(entry.Placing) == "number" and entry.Placing >= 1 and entry.Placing <= 3 then
							self:_playRaceWinSound()
							break
						end
					end
				end
			end
		end)
	)
end

function AudioController:Start(): ()
	local function onCharacterAdded(character: Model)
		self._character = character
		self._rootPart = character:WaitForChild("HumanoidRootPart") :: BasePart

		if self._windSound and not self._windSound.IsPlaying then
			pcall(function()
				self._windSound:Play()
			end)
		end
	end

	table.insert(self._connections, localPlayer.CharacterAdded:Connect(onCharacterAdded))
	if localPlayer.Character then
		onCharacterAdded(localPlayer.Character)
	end

	-- Dynamic wind rush volume calculation in RenderStepped
	table.insert(
		self._connections,
		RunService.RenderStepped:Connect(function()
			self:_updateWindAudio()
		end)
	)

	-- Discover initial "GameSound" & "RaceSound"
	self:_getGameSound()
	self:_getRaceSound()

	self:_updateMusicPlayback()
end

function AudioController:_getGameSound(): Sound?
	if not self._gameSound or not self._gameSound.Parent then
		self._gameSound = SoundService:FindFirstChild("GameSound", true) :: Sound?
	end
	return self._gameSound
end

function AudioController:_getRaceSound(): Sound?
	if not self._raceSound or not self._raceSound.Parent then
		self._raceSound = SoundService:FindFirstChild("RaceSound", true) :: Sound?
	end
	return self._raceSound
end

function AudioController:_updateMusicPlayback(): ()
	local isAudioEnabled = if self._settingsController then self._settingsController:GetAudioEnabled() ~= false else true
	local gameSound = self:_getGameSound()
	local raceSound = self:_getRaceSound()

	if not isAudioEnabled then
		-- When audio setting is OFF: stop/pause both GameSound and RaceSound
		if gameSound then
			gameSound:Pause()
		end
		if raceSound then
			raceSound:Pause()
		end
		return
	end

	-- If RaceWinSound is currently active, pause background music until win sound completes
	if self._activeWinSound then
		if gameSound then
			gameSound:Pause()
		end
		if raceSound then
			raceSound:Pause()
		end
		return
	end

	-- Audio is ON:
	if self._isInRace then
		-- Participating in Race: Stop GameSound, Play RaceSound
		if gameSound then
			gameSound:Pause()
		end
		if raceSound then
			raceSound.Looped = true
			if not raceSound.IsPlaying then
				pcall(function()
					raceSound:Play()
				end)
			end
			raceSound.Volume = RACE_SOUND_VOLUME
		end
	else
		-- Outside of Race / Race Finished: Stop RaceSound, Play GameSound (0.18 Volume)
		if raceSound then
			raceSound:Pause()
		end
		if gameSound then
			gameSound.Looped = true
			if not gameSound.IsPlaying then
				pcall(function()
					gameSound:Play()
				end)
			end
			gameSound.Volume = GAME_SOUND_VOLUME
		end
	end
end

function AudioController:_applyAudioState(enabled: boolean): ()
	self:_updateMusicPlayback()
end

function AudioController:PlaySound(name: string, customVolume: number?): ()
	SoundUtil.playSound(name, customVolume)
end

function AudioController:_updateWindAudio(): ()
	if not self._windSound or not self._rootPart then
		return
	end

	local velocity = Vector3.new(self._rootPart.AssemblyLinearVelocity.X, 0, self._rootPart.AssemblyLinearVelocity.Z).Magnitude
	local sfxVol = 1.0

	-- Scale wind volume between 25 and 150 walkspeed
	if velocity > 25 then
		local ratio = math.clamp((velocity - 25) / 125, 0, 1)
		local targetVol = (ratio * 0.45) * sfxVol
		self._windSound.Volume = targetVol
		self._windSound.PlaybackSpeed = 0.8 + (ratio * 0.4)
	else
		self._windSound.Volume = 0
	end
end

function AudioController:_playRaceWinSound(): ()
	local now = os.clock()
	if (now - self._lastWinSoundTime) < 5.0 then
		return
	end
	self._lastWinSoundTime = now

	-- Stop previous win sound if active
	if self._activeWinSound then
		pcall(function()
			self._activeWinSound:Stop()
			self._activeWinSound:Destroy()
		end)
		self._activeWinSound = nil
	end

	local winSound = SoundService:FindFirstChild("RaceWinSound", true) :: Sound?
	local soundInstance: Sound

	if winSound and winSound:IsA("Sound") then
		soundInstance = winSound:Clone()
	else
		-- Fallback celebration fanfare if sound asset is not yet created in Studio
		soundInstance = Instance.new("Sound")
		soundInstance.Name = "RaceWinSoundInstance"
		soundInstance.SoundId = "rbxassetid://5153734608"
		soundInstance.Volume = 0.85
	end

	soundInstance.Volume = if soundInstance.Volume > 0 then soundInstance.Volume else 0.85
	soundInstance.Looped = true -- Looped for the full 3 seconds
	soundInstance.Parent = SoundService
	self._activeWinSound = soundInstance

	-- Pause background music during RaceWinSound
	self:_updateMusicPlayback()

	-- Audible even if the audio setting is OFF
	pcall(function()
		soundInstance:Play()
	end)

	-- Play for exactly 3 seconds, then stop, clean up, and resume GameSound
	task.delay(3.0, function()
		if self._activeWinSound == soundInstance then
			pcall(function()
				soundInstance:Stop()
				soundInstance:Destroy()
			end)
			self._activeWinSound = nil
			-- Resume GameSound now that RaceWinSound has ended
			self:_updateMusicPlayback()
		end
	end)
end

function AudioController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	if self._windSound then
		self._windSound:Stop()
	end
	if self._gameSound then
		self._gameSound:Stop()
	end
	if self._raceSound then
		self._raceSound:Stop()
	end
	if self._activeWinSound then
		pcall(function()
			self._activeWinSound:Stop()
			self._activeWinSound:Destroy()
		end)
		self._activeWinSound = nil
	end
end

return AudioController
