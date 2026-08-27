--!strict
--[[
    WheelService.luau
    Authoritative server service managing Fortune Wheel free/paid spins,
    weighted RNG prize selection, and reward payouts.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MonetizationConfig = require(ReplicatedStorage.Shared.Config.MonetizationConfig)
local RetentionRemotes = require(ReplicatedStorage.Shared.Utility.Network.RetentionRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

type WheelPrize = MonetizationConfig.WheelPrize

local WheelService = {}
WheelService.__index = WheelService

function WheelService.new(playerDataService: any, equipmentService: any)
	local self = setmetatable({}, WheelService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService

	self.PrizeWon = Signal.new() :: Signal.Signal<Player, WheelPrize>

	return self
end

function WheelService:Init(): ()
	RetentionRemotes.SpinWheel.OnServerInvoke = function(player: Player)
		return self:SpinWheel(player)
	end
end

function WheelService:Start(): ()
	-- Runtime lifecycle
end

function WheelService:SpinWheel(player: Player): { success: boolean, message: string, prize: WheelPrize? }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	local now = os.time()
	local lastFree = profile.Wheel.LastFreeSpinTimestamp or 0
	local isFreeAvailable = (now - lastFree) >= MonetizationConfig.FREE_SPIN_COOLDOWN
	local hasPaidSpins = (profile.Wheel.AvailablePaidSpins or 0) > 0

	if not isFreeAvailable and not hasPaidSpins then
		local timeLeft = MonetizationConfig.FREE_SPIN_COOLDOWN - (now - lastFree)
		local hoursLeft = math.ceil(timeLeft / 3600)
		return { success = false, message = `Next free spin in {hoursLeft} hour(s)! Or buy spins with Robux.` }
	end

	-- Pick weighted prize
	local wonPrize = self:_pickWeightedPrize()

	-- Mutate profile
	self._playerDataService:Mutate(player, function(p)
		if isFreeAvailable then
			p.Wheel.LastFreeSpinTimestamp = now
		elseif hasPaidSpins then
			p.Wheel.AvailablePaidSpins -= 1
		end

		if wonPrize.Type == "Gems" then
			p.Gems += wonPrize.Amount
		elseif wonPrize.Type == "Speed" then
			p.Speed += wonPrize.Amount
		elseif wonPrize.Type == "Spins" then
			p.Wheel.AvailablePaidSpins += wonPrize.Amount
		elseif wonPrize.Type == "Trail" and wonPrize.ItemId then
			p.OwnedTrails[wonPrize.ItemId] = true
			p.EquippedTrail = wonPrize.ItemId
		end
	end)

	self.PrizeWon:Fire(player, wonPrize)
	return {
		success = true,
		message = `You won {wonPrize.DisplayName}!`,
		prize = wonPrize,
	}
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
