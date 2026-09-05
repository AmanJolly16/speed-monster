--!strict
--[[
    SpeedService.luau
    Authoritative server service responsible for validating step heartbeats,
    calculating speed gains, updating levels, and preventing speed hacks.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types.PlayerTypes)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local MultiplierUtil = require(ReplicatedStorage.Shared.Utility.MultiplierUtil)
local PlayerRemotes = require(ReplicatedStorage.Shared.Utility.Network.PlayerRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

type PlayerProfile = Types.PlayerProfile

type PlayerTrackingState = {
	LastTickTime: number,
	LastPosition: Vector3?,
}

local SpeedService = {}
SpeedService.__index = SpeedService

function SpeedService.new(playerDataService: any, equipmentService: any, monetizationService: any?)
	local self = setmetatable({}, SpeedService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
	self._monetizationService = monetizationService
	self._tracking = {} :: { [Player]: PlayerTrackingState }
	self._connections = {} :: { RBXScriptConnection }

	self.SpeedGained = Signal.new() :: Signal.Signal<Player, number>
	self.LevelUp = Signal.new() :: Signal.Signal<Player, number>

	return self
end

function SpeedService:Init(): ()
	PlayerRemotes.SpeedTick.OnServerEvent:Connect(function(player: Player, payload: unknown)
		self:_handleSpeedTick(player, payload)
	end)
end

function SpeedService:Start(): ()
	local function trackCharacter(player: Player, character: Model)
		local rootPart = character:WaitForChild("HumanoidRootPart", 5) :: BasePart?
		if rootPart and self._tracking[player] then
			self._tracking[player].LastPosition = rootPart.Position
			self._tracking[player].LastTickTime = os.clock()
		end
	end

	table.insert(
		self._connections,
		Players.PlayerAdded:Connect(function(player)
			self._tracking[player] = {
				LastTickTime = os.clock(),
				LastPosition = nil,
			}
			player.CharacterAdded:Connect(function(character)
				trackCharacter(player, character)
			end)
		end)
	)

	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._tracking[player] = nil
		end)
	)

	for _, player in Players:GetPlayers() do
		self._tracking[player] = {
			LastTickTime = os.clock(),
			LastPosition = player.Character and player.Character:FindFirstChild("HumanoidRootPart") and (player.Character.HumanoidRootPart :: BasePart).Position or nil,
		}
		player.CharacterAdded:Connect(function(character)
			trackCharacter(player, character)
		end)
	end
end

function SpeedService:_handleSpeedTick(player: Player, payload: unknown): ()
	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	local character = player.Character
	if not character then
		return
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not rootPart or not humanoid or humanoid.Health <= 0 then
		return
	end

	local now = os.clock()
	local track = self._tracking[player]
	if not track then
		track = { LastTickTime = now, LastPosition = rootPart.Position }
		self._tracking[player] = track
	end

	local currentPos = rootPart.Position

	-- Initialize position on first tick
	if track.LastPosition == nil then
		track.LastPosition = currentPos
		track.LastTickTime = now
		return
	end

	local deltaTime = now - track.LastTickTime
	if deltaTime < GameConfig.TICK_INTERVAL_MIN then
		-- Rate limited / spam protection
		return
	end

	local distance = (currentPos - track.LastPosition).Magnitude

	-- Calculate max allowed distance based on actual calculated WalkSpeed with generous tolerance
	local expectedWalkSpeed = MathUtil.calculateWalkSpeed(profile.Speed, profile.Settings.SpeedScalePercent)
	local maxAllowedDistance = (expectedWalkSpeed * deltaTime * 1.6) + 30

	if distance > maxAllowedDistance then
		-- Teleport / respawn repositioning: reset tracking point without dropping future steps
		track.LastTickTime = now
		track.LastPosition = currentPos
		return
	end

	-- Must have moved at least a small threshold to qualify as a step (calibrated for slow starting speeds)
	if distance < 0.10 then
		if (now - track.LastTickTime) > 0.6 then
			track.LastPosition = currentPos
			track.LastTickTime = now
		end
		return
	end

	track.LastTickTime = now
	track.LastPosition = currentPos

	-- Calculate multipliers via centralized MultiplierUtil
	local equipMults = self._equipmentService:GetMultipliers(player)
	local gamepassMult = self._monetizationService and self._monetizationService:GetSpeedMultiplier(player) or 1.0

	local speedGain = MultiplierUtil.calculateSpeedGain(GameConfig.BASE_SPEED_PER_STEP, {
		Rebirths = profile.Rebirths,
		ShoeMultiplier = equipMults.ShoeMultiplier,
		TrailMultiplier = equipMults.TrailMultiplier,
		AuraMultiplier = equipMults.AuraMultiplier,
		GamepassMultiplier = gamepassMult,
	})

	-- Apply mutation
	local leveledUp = false
	local newLevel = profile.Level

	self._playerDataService:Mutate(player, function(p)
		p.Speed += speedGain

		local hasUnlimitedLevels = self._monetizationService and self._monetizationService:HasUnlimitedLevels(player) or false
		local hasDoubleLevels = self._monetizationService and self._monetizationService:HasDoubleLevels(player) or false
		local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
		local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimitedLevels, hasDoubleLevels)

		if calculatedLevel > p.Level then
			p.Level = calculatedLevel
			newLevel = calculatedLevel
			leveledUp = true
		end
	end)

	self.SpeedGained:Fire(player, speedGain)

	if leveledUp then
		self.LevelUp:Fire(player, newLevel)
		print(`[SpeedService] {player.Name} reached Level {newLevel}!`)
	end
end

function SpeedService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	self.SpeedGained:Destroy()
	self.LevelUp:Destroy()
end

return SpeedService
