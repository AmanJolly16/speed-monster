--!strict
--[[
    SettingsController.luau
    Manages client settings:
    - Audio ON/OFF switch (defaults to true)
    - Speed Limit override (defaults to current Speed stat)
    - Jump Limit override (defaults to current Jump stat)
    - Speed damping slider & dynamic FOV toggle
    - Promo Code redemption
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local PlayerRemotes = require(ReplicatedStorage.Shared.Utility.Network.PlayerRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local SettingsController = {}
SettingsController.__index = SettingsController

function SettingsController.new(dataController: any)
	local self = setmetatable({}, SettingsController)
	self._dataController = dataController
	self._audioEnabled = true
	self._speedLimit = nil :: number?
	self._jumpLimit = nil :: number?
	self._speedScalePercent = 100
	self._fovToggle = true
	self._musicVolume = 100
	self._sfxVolume = 100

	self.SettingChanged = Signal.new() :: Signal.Signal<string, any>

	return self
end

function SettingsController:Init(): ()
	if self._dataController then
		self._dataController.ProfileLoaded:Connect(function(profile)
			self:_applyProfileSettings(profile)
		end)

		self._dataController.DataChanged:Connect(function(profile)
			self:_applyProfileSettings(profile)
		end)
	end
end

function SettingsController:Start(): ()
	if self._dataController then
		local profile = self._dataController:GetProfile()
		if profile then
			self:_applyProfileSettings(profile)
		end
	end
end

function SettingsController:_applyProfileSettings(profile: any): ()
	if not profile or not profile.Settings then
		return
	end

	local s = profile.Settings
	local newAudio = s.AudioEnabled ~= false
	local newSpeedLimit = s.SpeedLimit
	local newJumpLimit = s.JumpLimit
	local newSpeedScale = s.SpeedScalePercent or 100
	local newFov = s.FOVToggle ~= false
	local newMusic = s.MusicVolume or 100
	local newSfx = s.SFXVolume or 100

	if self._audioEnabled ~= newAudio then
		self._audioEnabled = newAudio
		self.SettingChanged:Fire("AudioEnabled", newAudio)
	end

	if self._speedLimit ~= newSpeedLimit then
		self._speedLimit = newSpeedLimit
		self.SettingChanged:Fire("SpeedLimit", newSpeedLimit)
	end

	if self._jumpLimit ~= newJumpLimit then
		self._jumpLimit = newJumpLimit
		self.SettingChanged:Fire("JumpLimit", newJumpLimit)
	end

	if self._speedScalePercent ~= newSpeedScale then
		self._speedScalePercent = newSpeedScale
		self.SettingChanged:Fire("SpeedScalePercent", newSpeedScale)
	end

	if self._fovToggle ~= newFov then
		self._fovToggle = newFov
		self.SettingChanged:Fire("FOVToggle", newFov)
	end

	self._musicVolume = newMusic
	self._sfxVolume = newSfx
end

function SettingsController:SetAudioEnabled(enabled: boolean): ()
	if self._audioEnabled == enabled then
		return
	end

	self._audioEnabled = enabled
	PlayerRemotes.UpdateSetting:FireServer("AudioEnabled", enabled)
	self.SettingChanged:Fire("AudioEnabled", enabled)
end

function SettingsController:ToggleAudio(): boolean
	local nextState = not self._audioEnabled
	self:SetAudioEnabled(nextState)
	return nextState
end

function SettingsController:GetAudioEnabled(): boolean
	return self._audioEnabled
end

function SettingsController:SetSpeedLimit(limit: number?): ()
	local currentStat = self._dataController and self._dataController:GetSpeed() or 0
	local maxPhysicalSpeed = math.round(MathUtil.calculateWalkSpeed(currentStat, self._speedScalePercent))
	local cleanLimit: number? = nil
	if limit ~= nil then
		cleanLimit = math.clamp(math.floor(limit), GameConfig.BASE_WALKSPEED, maxPhysicalSpeed)
	end

	if self._speedLimit == cleanLimit then
		return
	end

	self._speedLimit = cleanLimit
	PlayerRemotes.UpdateSetting:FireServer("SpeedLimit", cleanLimit)
	self.SettingChanged:Fire("SpeedLimit", cleanLimit)
end

function SettingsController:GetSpeedLimit(): number?
	return self._speedLimit
end

function SettingsController:SetJumpLimit(limit: number?): ()
	local currentStat = self._dataController and self._dataController:GetSpeed() or 0
	local maxPhysicalJump = math.round(MathUtil.calculateJumpPower(currentStat, self._speedScalePercent))
	local cleanLimit: number? = nil
	if limit ~= nil then
		cleanLimit = math.clamp(math.floor(limit), GameConfig.BASE_JUMP_POWER, maxPhysicalJump)
	end

	if self._jumpLimit == cleanLimit then
		return
	end

	self._jumpLimit = cleanLimit
	PlayerRemotes.UpdateSetting:FireServer("JumpLimit", cleanLimit)
	self.SettingChanged:Fire("JumpLimit", cleanLimit)
end

function SettingsController:GetJumpLimit(): number?
	return self._jumpLimit
end

function SettingsController:SetSpeedScale(percent: number): ()
	local clamped = math.clamp(math.floor(percent), 1, 100)
	if self._speedScalePercent == clamped then
		return
	end

	self._speedScalePercent = clamped
	PlayerRemotes.UpdateSetting:FireServer("SpeedScalePercent", clamped)
	self.SettingChanged:Fire("SpeedScalePercent", clamped)
end

function SettingsController:GetSpeedScale(): number
	return self._speedScalePercent
end

function SettingsController:SetFOVToggle(enabled: boolean): ()
	if self._fovToggle == enabled then
		return
	end

	self._fovToggle = enabled
	PlayerRemotes.UpdateSetting:FireServer("FOVToggle", enabled)
	self.SettingChanged:Fire("FOVToggle", enabled)
end

function SettingsController:GetFOVToggle(): boolean
	return self._fovToggle
end

function SettingsController:RedeemCode(codeString: string): (boolean, string, any?, string?)
	local result = PlayerRemotes.RedeemCode:InvokeServer(codeString)
	if typeof(result) == "table" then
		return result.success == true, result.message or "", result.reward, result.reason
	end
	return false, "Network error.", nil, nil
end

function SettingsController:Destroy(): ()
	self.SettingChanged:Destroy()
end

return SettingsController
