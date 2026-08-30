--!strict
--[[
    DayNightService.luau
    Authoritative server service that runs a smooth, synchronized Day & Night cycle:
    - Day phase: 3 minutes (180 seconds)
    - Night phase: 3 minutes (180 seconds)
    - Total cycle: 6 minutes (360 seconds)
    - Luminous, high-visibility moonlit night lighting.
]]

local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local DAY_DURATION = 180 -- 3 minutes (seconds)
local NIGHT_DURATION = 180 -- 3 minutes (seconds)
local TOTAL_CYCLE_DURATION = DAY_DURATION + NIGHT_DURATION -- 360 seconds (6 minutes)

-- Rate: 24 in-game hours across 360 real seconds (1/15 in-game hours per second)
local HOURS_PER_SECOND = 24 / TOTAL_CYCLE_DURATION

local DayNightService = {}
DayNightService.__index = DayNightService

function DayNightService.new()
	local self = setmetatable({}, DayNightService)
	self._running = false
	self._thread = nil :: thread?
	return self
end

function DayNightService:Init(): ()
	-- Configure baseline lighting properties
	Lighting.ClockTime = 10.0 -- Start at mid-morning
	Lighting.GeographicLatitude = 23.5 -- Natural overhead sun/moon arc
	Lighting.GlobalShadows = true
	Lighting.ExposureCompensation = 0.2

	-- Clean up any clouds or atmosphere objects
	local terrain = Workspace.Terrain
	for _, child in terrain:GetChildren() do
		if child:IsA("Clouds") then
			child:Destroy()
		end
	end

	local dynamicAtmosphere = Lighting:FindFirstChild("DynamicAtmosphere")
	if dynamicAtmosphere then
		dynamicAtmosphere:Destroy()
	end
end

function DayNightService:Start(): ()
	if self._running then
		return
	end
	self._running = true

	self._thread = task.spawn(function()
		local lastTime = os.clock()

		while self._running do
			task.wait(0.1) -- Update 10 times per second for smooth, network-efficient sync
			local now = os.clock()
			local dt = now - lastTime
			lastTime = now

			-- Advance ClockTime
			local currentClock = Lighting.ClockTime
			local nextClock = (currentClock + (dt * HOURS_PER_SECOND)) % 24
			Lighting.ClockTime = nextClock

			-- Smooth atmospheric transitions based on sun/moon elevation
			self:_updateAtmosphere(nextClock)
		end
	end)

	print(`[DayNightService] Active: 3m Day / 3m Night (Total cycle: {TOTAL_CYCLE_DURATION}s).`)
end

function DayNightService:_updateAtmosphere(clockTime: number): ()
	local isDay = clockTime >= 6.0 and clockTime < 18.0

	if isDay then
		-- Peak noon is 12:00
		local dayProgress = math.sin(math.pi * ((clockTime - 6.0) / 12.0)) -- 0.0 at 6am/6pm, 1.0 at noon

		Lighting.Brightness = 2.4 + (dayProgress * 0.8) -- 2.4 to 3.2
		Lighting.OutdoorAmbient = Color3.fromRGB(
			math.floor(120 + (dayProgress * 40)),
			math.floor(120 + (dayProgress * 40)),
			math.floor(125 + (dayProgress * 35))
		)
		Lighting.Ambient = Color3.fromRGB(85, 85, 85)
		Lighting.ColorShift_Top = Color3.fromRGB(255, 245, 220) -- Warm golden sun
		Lighting.ShadowSoftness = 0.2
	else
		-- Night calculation (18:00 to 06:00 with peak midnight at 00:00)
		local nightProgress: number
		if clockTime >= 18.0 then
			nightProgress = math.sin(math.pi * ((clockTime - 18.0) / 12.0))
		else
			nightProgress = math.sin(math.pi * ((clockTime + 6.0) / 12.0))
		end

		-- Radiant High-Visibility Moonlit Night: Bright, soft, glowing illumination
		Lighting.Brightness = 2.6 + (nightProgress * 0.8) -- 2.6 to 3.4
		Lighting.OutdoorAmbient = Color3.fromRGB(
			math.floor(140 + (nightProgress * 30)),
			math.floor(155 + (nightProgress * 35)),
			math.floor(190 + (nightProgress * 35))
		)
		Lighting.Ambient = Color3.fromRGB(115, 130, 165) -- Bright fill light so ground & terrain stay clear
		Lighting.ColorShift_Top = Color3.fromRGB(200, 225, 255) -- Luminous silver moonlight
		Lighting.ShadowSoftness = 0.5
	end
end

function DayNightService:Destroy(): ()
	self._running = false
	if self._thread then
		task.cancel(self._thread)
		self._thread = nil
	end
end

return DayNightService
