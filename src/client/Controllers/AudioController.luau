--!strict
--[[
    AudioController.luau
    Manages sound effects, level-up fanfares, rebirth celebration audio,
    collectible pickup chimes, dynamic wind rush audio, and background "GameSound".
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

local localPlayer = Players.LocalPlayer

local SOUND_IDS = {
	LevelUp = "rbxassetid://5153734608", -- Fanfare chime
	RebirthAudio = "rbxassetid://5153734608", -- Rebirth celebration sound
	OrbPickup = "rbxassetid://9069609200", -- Speed orb pickup
	GemPickup = "rbxassetid://9069609200", -- Gem crystal chime
	ButtonClick = "rbxassetid://6895079853", -- UI click
}

local AudioController = {}
AudioController.__index = AudioController

function AudioController.new(dataController: any, settingsController: any)
	local self = setmetatable({}, AudioController)
	self._dataController = dataController
	self._settingsController = settingsController
	self._sounds = {} :: { [string]: Sound }
	self._windSound = nil :: Sound?
	self._gameSound = nil :: Sound?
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
		self._settingsController.SettingChanged:Connect(function(settingName: string, value: any)
			if settingName == "AudioEnabled" then
				self:_applyAudioState(value == true)
			end
		end)
	end

	-- Watch SoundService for "GameSound" if added dynamically
	table.insert(
		self._connections,
		SoundService.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("Sound") and descendant.Name == "GameSound" then
				self._gameSound = descendant
				self:_applyAudioState(self._settingsController and self._settingsController:GetAudioEnabled() ~= false)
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

	-- Discover initial "GameSound" if already present in SoundService
	local found = SoundService:FindFirstChild("GameSound", true) :: Sound?
	if found and found:IsA("Sound") then
		self._gameSound = found
	end

	local initialEnabled = if self._settingsController then self._settingsController:GetAudioEnabled() else true
	self:_applyAudioState(initialEnabled)
end

local GAME_SOUND_VOLUME = 0.18

function AudioController:_applyAudioState(enabled: boolean): ()
	if not self._gameSound then
		self._gameSound = SoundService:FindFirstChild("GameSound", true) :: Sound?
	end

	if self._gameSound then
		self._gameSound.Looped = true
		if enabled then
			if not self._gameSound.IsPlaying then
				pcall(function()
					self._gameSound:Play()
				end)
			end
			self._gameSound.Volume = GAME_SOUND_VOLUME
		else
			self._gameSound:Pause()
		end
	end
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
end

return AudioController
