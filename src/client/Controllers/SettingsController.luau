--!strict
--[[
    SettingsController.luau
    Manages client settings (speed damping slider, FOV dynamic toggle, audio volumes)
    and synchronizes preferences with the server.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerRemotes = require(ReplicatedStorage.Shared.Utility.Network.PlayerRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local SettingsController = {}
SettingsController.__index = SettingsController

function SettingsController.new(dataController: any)
	local self = setmetatable({}, SettingsController)
	self._dataController = dataController
	self._speedScalePercent = 100
	self._fovToggle = true
	self._musicVolume = 100
	self._sfxVolume = 100

	self.SettingChanged = Signal.new() :: Signal.Signal<string, any>

	return self
end

function SettingsController:Init(): ()
	self._dataController.ProfileLoaded:Connect(function(profile)
		if profile.Settings then
			self._speedScalePercent = profile.Settings.SpeedScalePercent or 100
			self._fovToggle = profile.Settings.FOVToggle ~= false
			self._musicVolume = profile.Settings.MusicVolume or 100
			self._sfxVolume = profile.Settings.SFXVolume or 100

			self.SettingChanged:Fire("SpeedScalePercent", self._speedScalePercent)
			self.SettingChanged:Fire("FOVToggle", self._fovToggle)
		end
	end)
end

function SettingsController:Start(): ()
	-- Runtime setup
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

function SettingsController:SetFOVToggle(enabled: boolean): ()
	if self._fovToggle == enabled then
		return
	end

	self._fovToggle = enabled
	PlayerRemotes.UpdateSetting:FireServer("FOVToggle", enabled)
	self.SettingChanged:Fire("FOVToggle", enabled)
end

function SettingsController:GetSpeedScale(): number
	return self._speedScalePercent
end

function SettingsController:GetFOVToggle(): boolean
	return self._fovToggle
end

function SettingsController:Destroy(): ()
	self.SettingChanged:Destroy()
end

return SettingsController
