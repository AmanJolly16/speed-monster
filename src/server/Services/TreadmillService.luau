--!strict
--[[
    TreadmillService.luau
    Manages AFK Treadmill stations, rebirth tier validation, and passive speed generation loops.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local WorldConfig = require(ReplicatedStorage.Shared.Config.WorldConfig)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)

type ActiveTreadmill = {
	Tier: number,
	Station: WorldConfig.TreadmillStation,
	LastTickTime: number,
}

local TreadmillService = {}
TreadmillService.__index = TreadmillService

function TreadmillService.new(playerDataService: any, equipmentService: any)
	local self = setmetatable({}, TreadmillService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
	self._activePlayers = {} :: { [Player]: ActiveTreadmill }
	self._connections = {} :: { RBXScriptConnection }

	return self
end

function TreadmillService:Init(): ()
	WorldRemotes.TreadmillState.OnServerEvent:Connect(function(player: Player, tier: unknown, isEntering: unknown)
		if typeof(isEntering) ~= "boolean" then
			return
		end

		if not isEntering then
			self._activePlayers[player] = nil
			return
		end

		if typeof(tier) ~= "number" then
			return
		end

		self:_startTreadmill(player, tier :: number)
	end)
end

function TreadmillService:Start(): ()
	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._activePlayers[player] = nil
		end)
	)

	-- Heartbeat tick loop for all active AFK players
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function()
			self:_processTicks()
		end)
	)
end

function TreadmillService:_startTreadmill(player: Player, tier: number): ()
	local treadmillWorld = WorldConfig.getWorld("TreadmillWorld")
	if not treadmillWorld or not treadmillWorld.Treadmills then
		return
	end

	local station: WorldConfig.TreadmillStation? = nil
	for _, s in treadmillWorld.Treadmills do
		if s.Tier == tier then
			station = s
			break
		end
	end

	if not station then
		return
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	if profile.Rebirths < station.RequiredRebirths then
		return
	end

	self._activePlayers[player] = {
		Tier = tier,
		Station = station,
		LastTickTime = os.clock(),
	}
end

function TreadmillService:_processTicks(): ()
	local now = os.clock()

	for player, active in self._activePlayers do
		local character = player.Character
		if not character or not character:FindFirstChild("HumanoidRootPart") then
			self._activePlayers[player] = nil
			continue
		end

		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid or humanoid.Health <= 0 then
			self._activePlayers[player] = nil
			continue
		end

		if (now - active.LastTickTime) >= active.Station.TickInterval then
			active.LastTickTime = now
			self:_awardTreadmillTick(player, active.Station)
		end
	end
end

function TreadmillService:_awardTreadmillTick(player: Player, station: WorldConfig.TreadmillStation): ()
	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	local rebirthMult = 1 + (profile.Rebirths * GameConfig.REBIRTH_MULTIPLIER_STEP)
	local equipMults = self._equipmentService:GetMultipliers(player)
	local shoeMult = equipMults.ShoeMultiplier or 1.0
	local trailMult = equipMults.TrailMultiplier or 1.0

	local totalMultiplier = rebirthMult * shoeMult * trailMult
	local speedGain = math.floor(station.SpeedGainPerTick * totalMultiplier)
	if speedGain <= 0 then
		speedGain = 1
	end

	self._playerDataService:Mutate(player, function(p)
		p.Speed += speedGain

		local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
		local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel)
		if calculatedLevel > p.Level then
			p.Level = calculatedLevel
		end
	end)
end

function TreadmillService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._activePlayers)
end

return TreadmillService
