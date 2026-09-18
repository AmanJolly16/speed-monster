--!strict
--[[
    SoundUtil.luau
    Centralized sound playback utility for SpeedMonster.
    Plays sounds configured in SoundService (LevelUp, RebirthAudio, ClickOnUi, ClaimingHoop, CollectingOrbs, CollectingGems, etc.)
    with cloning for overlapping polyphonic playback and graceful fallbacks.
]]

local SoundService = game:GetService("SoundService")

local SoundUtil = {}

local SOUND_NAME_FALLBACKS: { [string]: { string } } = {
	FortuneWheelReward = { "FortuneWheelReward", "ClaimingHoop", "RewardCollection", "LevelUp" },
	WheelTick = { "WheelTick", "ClickOnUi" },
	WheelSpin = { "WheelSpin" },
}

local FALLBACK_SOUND_IDS: { [string]: string } = {
	LevelUp = "rbxassetid://5153734608",
	RebirthAudio = "rbxassetid://5153734608",
	ClickOnUi = "rbxassetid://6895079853",
	ClaimingHoop = "rbxassetid://9069609200",
	CollectingOrbs = "rbxassetid://9069609200",
	CollectingGems = "rbxassetid://9069609200",
	RewardCollection = "rbxassetid://9069609200",
	RampSound = "rbxassetid://9114223170",
	FortuneWheelReward = "rbxassetid://9069609200",
	WheelTick = "rbxassetid://6895079853",
	RaceWinSound = "rbxassetid://5153734608",
}

--[[
    Plays a named sound from SoundService.
    Clones the sound template so rapid multiple triggers (e.g. fast button clicks or quick orb pickups)
    play simultaneously without cutting each other off.
]]
function SoundUtil.playSound(soundName: string, customVolume: number?, customPitch: number?): Sound?
	-- 1. Search SoundService recursively for the sound or its candidate fallbacks
	local candidates = SOUND_NAME_FALLBACKS[soundName] or { soundName }
	local template: Sound? = nil
	for _, name in ipairs(candidates) do
		local found = SoundService:FindFirstChild(name, true)
		if found and found:IsA("Sound") then
			template = found
			break
		end
	end

	local sound: Sound
	if template and template:IsA("Sound") then
		sound = template:Clone()
	else
		local fallbackId = FALLBACK_SOUND_IDS[soundName]
		if not fallbackId then
			return nil
		end
		sound = Instance.new("Sound")
		sound.Name = soundName
		sound.SoundId = fallbackId
		sound.Volume = 0.6
	end

	if customVolume then
		sound.Volume = customVolume
	end
	if customPitch then
		sound.PlaybackSpeed = customPitch
	end

	sound.Parent = SoundService
	sound:Play()

	sound.Ended:Once(function()
		sound:Destroy()
	end)

	-- Safety cleanup
	task.delay(sound.TimeLength > 0 and (sound.TimeLength + 1.0) or 4.0, function()
		if sound and sound.Parent then
			sound:Destroy()
		end
	end)

	return sound
end

--[[
    Plays standard UI click sound.
]]
function SoundUtil.playClick(customVolume: number?): Sound?
	return SoundUtil.playSound("ClickOnUi", customVolume or 0.6)
end

return SoundUtil
