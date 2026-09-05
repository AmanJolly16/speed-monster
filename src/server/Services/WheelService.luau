--!strict
--[[
    WheelService.luau
    Authoritative server service managing Fortune Wheel free/paid spins,
    weighted RNG prize selection, and reward payouts.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local MultiplierUtil = require(ReplicatedStorage.Shared.Utility.MultiplierUtil)
local MonetizationConfig = require(ReplicatedStorage.Shared.Config.MonetizationConfig)
local RetentionRemotes = require(ReplicatedStorage.Shared.Utility.Network.RetentionRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local Players = game:GetService("Players")

type WheelPrize = MonetizationConfig.WheelPrize

local WheelService = {}
WheelService.__index = WheelService

function WheelService.new(playerDataService: any, equipmentService: any, monetizationService: any?)
	local self = setmetatable({}, WheelService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
	self._monetizationService = monetizationService
	self._pendingPrizes = {} :: { [Player]: WheelPrize }

	self.PrizeWon = Signal.new() :: Signal.Signal<Player, WheelPrize>

	return self
end

function WheelService:Init(): ()
	RetentionRemotes.SpinWheel.OnServerInvoke = function(player: Player)
		return self:SpinWheel(player)
	end

	RetentionRemotes.ClaimWheelPrize.OnServerEvent:Connect(function(player: Player)
		self:ClaimPendingPrize(player)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		-- Safety fallback: ensure disconnecting players receive any unclaimed prize
		if self._pendingPrizes[player] then
			self:ClaimPendingPrize(player)
		end
	end)
end

function WheelService:Start(): ()
	-- Runtime lifecycle
end

function WheelService:SpinWheel(player: Player): { success: boolean, message: string, prize: WheelPrize?, slotIndex: number? }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	-- If the player already has an unclaimed pending prize, claim it first
	if self._pendingPrizes[player] then
		self:ClaimPendingPrize(player)
	end

	-- Self-healing schema validation
	if not profile.Wheel then
		self._playerDataService:Mutate(player, function(p)
			p.Wheel = {
				LastFreeSpinTimestamp = 0,
				AvailablePaidSpins = 0,
			}
		end)
		profile = self._playerDataService:Get(player)
	end

	local now = os.time()
	local lastFree = profile.Wheel.LastFreeSpinTimestamp or 0
	local isFreeAvailable = (now - lastFree) >= MonetizationConfig.FREE_SPIN_COOLDOWN
	local hasPaidSpins = (profile.Wheel.AvailablePaidSpins or 0) > 0

	if not isFreeAvailable and not hasPaidSpins then
		local timeLeft = MonetizationConfig.FREE_SPIN_COOLDOWN - (now - lastFree)
		local hoursLeft = math.ceil(timeLeft / 3600)
		return { success = false, message = `Next free spin in {hoursLeft} hour(s)! Or buy extra spins.` }
	end

	-- Pick weighted prize
	local wonPrize = self:_pickWeightedPrize()

	-- 1. Consume spin / set cooldown immediately
	self._playerDataService:Mutate(player, function(p)
		if isFreeAvailable then
			p.Wheel.LastFreeSpinTimestamp = now
		elseif hasPaidSpins then
			p.Wheel.AvailablePaidSpins = math.max(0, (p.Wheel.AvailablePaidSpins or 1) - 1)
		end
	end)

	-- 2. Store prize in pending queue (will be applied when the spin animation finishes and pop-up shows)
	self._pendingPrizes[player] = wonPrize

	return {
		success = true,
		message = `You won {wonPrize.DisplayName}!`,
		prize = wonPrize,
		slotIndex = wonPrize.SlotIndex,
	}
end

function WheelService:ClaimPendingPrize(player: Player): ()
	local prize = self._pendingPrizes[player]
	if not prize then
		return
	end
	self._pendingPrizes[player] = nil

	-- Apply the actual prize stats to the player's profile with GamePass multipliers
	self._playerDataService:Mutate(player, function(p)
		if prize.Type == "Gems" then
			local gemMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0
			local awardedGems = math.floor(prize.Amount * gemMult)
			p.Gems += awardedGems
		elseif prize.Type == "Speed" then
			local equipMults = self._equipmentService and self._equipmentService:GetMultipliers(player)
				or { ShoeMultiplier = 1.0, TrailMultiplier = 1.0, AuraMultiplier = 1.0 }
			local speedMult = self._monetizationService and self._monetizationService:GetSpeedMultiplier(player) or 1.0
			local awardedSpeed = MultiplierUtil.calculateSpeedGain(prize.Amount, {
				Rebirths = p.Rebirths,
				ShoeMultiplier = equipMults.ShoeMultiplier,
				TrailMultiplier = equipMults.TrailMultiplier,
				AuraMultiplier = equipMults.AuraMultiplier,
				GamepassMultiplier = speedMult,
			})
			p.Speed += awardedSpeed

			local hasUnlimitedLevels = self._monetizationService and self._monetizationService:HasUnlimitedLevels(player) or false
			local hasDoubleLevels = self._monetizationService and self._monetizationService:HasDoubleLevels(player) or false
			local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
			local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimitedLevels, hasDoubleLevels)
			if calculatedLevel > p.Level then
				p.Level = calculatedLevel
			end
		elseif prize.Type == "Spins" then
			p.Wheel.AvailablePaidSpins = (p.Wheel.AvailablePaidSpins or 0) + prize.Amount
		elseif prize.Type == "Trail" and prize.ItemId then
			p.OwnedTrails[prize.ItemId] = true
			p.EquippedTrail = prize.ItemId
		end
	end)

	-- Update physical character WalkSpeed if Speed was won
	if prize.Type == "Speed" and player.Character then
		local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			local updatedProfile = self._playerDataService:Get(player)
			if updatedProfile then
				humanoid.WalkSpeed = MathUtil.calculateWalkSpeed(updatedProfile.Speed)
			end
		end
	end

	self.PrizeWon:Fire(player, prize)
end

function WheelService:_pickWeightedPrize(): WheelPrize
	local totalWeight = 0
	for _, prize in MonetizationConfig.WheelPrizes do
		totalWeight += prize.Weight
	end

	local roll = math.random(1, totalWeight)
	local current = 0

	for _, prize in MonetizationConfig.WheelPrizes do
		current += prize.Weight
		if roll <= current then
			return prize
		end
	end

	return MonetizationConfig.WheelPrizes[1]
end

function WheelService:Destroy(): ()
	self.PrizeWon:Destroy()
end

return WheelService
