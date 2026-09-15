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

function WheelService.new(playerDataService: any, equipmentService: any, monetizationService: any?, rebirthService: any?)
	local self = setmetatable({}, WheelService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
	self._monetizationService = monetizationService
	self._rebirthService = rebirthService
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

	if self._playerDataService and self._playerDataService.ProfileLoaded then
		self._playerDataService.ProfileLoaded:Connect(function(player: Player, _profile: any)
			self:ProcessLoginSpins(player)
		end)
	end

	Players.PlayerAdded:Connect(function(player: Player)
		task.delay(0.5, function()
			if player and player.Parent == Players then
				self:ProcessLoginSpins(player)
			end
		end)
	end)

	Players.PlayerRemoving:Connect(function(player: Player)
		-- Safety fallback: ensure disconnecting players receive any unclaimed prize
		if self._pendingPrizes[player] then
			self:ClaimPendingPrize(player)
		end
	end)

	-- Live server ticker: accrues +1 spin every 12 hours while playing
	task.spawn(function()
		while true do
			task.wait(1.0)
			local now = os.time()
			for _, player in ipairs(Players:GetPlayers()) do
				local profile = self._playerDataService:Get(player)
				if profile and profile.Wheel then
					local nextTime = profile.Wheel.NextFreeSpinTimestamp or 0
					if nextTime > 0 and now >= nextTime then
						local spinsToAdd = if player.MembershipType == Enum.MembershipType.Premium then 2 else 1
						self._playerDataService:Mutate(player, function(p)
							if not p.Wheel then
								p.Wheel = {
									NextFreeSpinTimestamp = now + MonetizationConfig.FREE_SPIN_COOLDOWN,
									AvailableSpins = spinsToAdd,
									AvailablePaidSpins = spinsToAdd,
									LastFreeSpinTimestamp = now,
								}
								return
							end
							p.Wheel.AvailableSpins = (p.Wheel.AvailableSpins or p.Wheel.AvailablePaidSpins or 0) + spinsToAdd
							p.Wheel.AvailablePaidSpins = p.Wheel.AvailableSpins
							p.Wheel.NextFreeSpinTimestamp = now + MonetizationConfig.FREE_SPIN_COOLDOWN
							p.Wheel.LastFreeSpinTimestamp = now
						end)
						print(`[WheelService] 🎡 12h elapsed! +{spinsToAdd} Free Spin(s) awarded to {player.Name}! Total banked spins: {(profile.Wheel.AvailableSpins or 0)}`)
					end
				end
			end
		end
	end)
end

function WheelService:Start(): ()
	for _, player in ipairs(Players:GetPlayers()) do
		self:ProcessLoginSpins(player)
	end
end

--[[
    Processes free spin availability upon player login:
    - If a free spin became ready while the player was offline, awards +1 spin (+2 for Premium) to their banked total.
    - Sets the next 12-hour countdown to begin exactly from the current login time.
]]
function WheelService:ProcessLoginSpins(player: Player): ()
	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	local now = os.time()
	local spinsToAdd = if player.MembershipType == Enum.MembershipType.Premium then 2 else 1

	self._playerDataService:Mutate(player, function(p)
		if not p.Wheel then
			p.Wheel = {
				NextFreeSpinTimestamp = now + MonetizationConfig.FREE_SPIN_COOLDOWN,
				AvailableSpins = spinsToAdd,
				AvailablePaidSpins = spinsToAdd,
				LastFreeSpinTimestamp = now,
			}
			print(`[WheelService] Initialized new wheel profile for {player.Name} with {spinsToAdd} free spin(s)!`)
			return
		end

		-- Backward compatibility migration
		if p.Wheel.AvailableSpins == nil then
			p.Wheel.AvailableSpins = p.Wheel.AvailablePaidSpins or 0
		end

		local nextTime = p.Wheel.NextFreeSpinTimestamp or 0
		if nextTime == 0 then
			if (p.Wheel.LastFreeSpinTimestamp or 0) > 0 then
				nextTime = p.Wheel.LastFreeSpinTimestamp + MonetizationConfig.FREE_SPIN_COOLDOWN
			else
				-- Brand new player first join
				p.Wheel.AvailableSpins = (p.Wheel.AvailableSpins or 0) + spinsToAdd
				p.Wheel.AvailablePaidSpins = p.Wheel.AvailableSpins
				p.Wheel.NextFreeSpinTimestamp = now + MonetizationConfig.FREE_SPIN_COOLDOWN
				p.Wheel.LastFreeSpinTimestamp = now
				print(`[WheelService] Granted first-time free spins ({spinsToAdd}) to {player.Name}!`)
				return
			end
		end

		if now >= nextTime then
			-- Free spin ready from offline / past timer -> claim it immediately and restart 12h countdown from login
			p.Wheel.AvailableSpins = (p.Wheel.AvailableSpins or 0) + spinsToAdd
			p.Wheel.AvailablePaidSpins = p.Wheel.AvailableSpins
			p.Wheel.NextFreeSpinTimestamp = now + MonetizationConfig.FREE_SPIN_COOLDOWN
			p.Wheel.LastFreeSpinTimestamp = now
			print(`[WheelService] {player.Name} logged in -> +{spinsToAdd} Free Spin(s) claimed! Total spins: {p.Wheel.AvailableSpins}. Next spin in 12h.`)
		else
			-- Cooldown still ticking: ensure NextFreeSpinTimestamp is explicitly saved and synced to profile
			p.Wheel.NextFreeSpinTimestamp = nextTime
		end
	end)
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
		self:ProcessLoginSpins(player)
		profile = self._playerDataService:Get(player)
	end

	local availableSpins = profile.Wheel and (profile.Wheel.AvailableSpins or profile.Wheel.AvailablePaidSpins or 0) or 0
	if availableSpins <= 0 then
		local now = os.time()
		local nextTime = profile.Wheel and profile.Wheel.NextFreeSpinTimestamp or (now + MonetizationConfig.FREE_SPIN_COOLDOWN)
		local timeLeft = math.max(0, nextTime - now)
		local hours = math.floor(timeLeft / 3600)
		local mins = math.floor((timeLeft % 3600) / 60)
		local secs = math.floor(timeLeft % 60)
		return { success = false, message = string.format("No spins available! +1 Spin in %02d:%02d:%02d", hours, mins, secs) }
	end

	-- Pick weighted prize
	local wonPrize = self:_pickWeightedPrize()

	-- 1. Consume 1 spin from banked total
	self._playerDataService:Mutate(player, function(p)
		p.Wheel.AvailableSpins = math.max(0, (p.Wheel.AvailableSpins or p.Wheel.AvailablePaidSpins or 1) - 1)
		p.Wheel.AvailablePaidSpins = p.Wheel.AvailableSpins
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

	if prize.Type == "Rebirth" then
		if self._rebirthService then
			self._rebirthService:AwardFreeRebirth(player)
		else
			self._playerDataService:Mutate(player, function(p)
				p.Rebirths += prize.Amount
				p.Speed = 0
				p.Level = 1
			end)
		end
		print(`[WheelService] Awarded full Rebirth to {player.Name}! Speed reset to 0.`)
		self.PrizeWon:Fire(player, prize)
		return
	end

	-- Apply stats to profile with multipliers
	self._playerDataService:Mutate(player, function(p)
		if prize.Type == "Gems" then
			local gemMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0
			local awardedGems = math.floor(prize.Amount * gemMult)
			p.Gems += awardedGems
			p.TotalGemsEarned += awardedGems
			print(`[WheelService] {player.Name} claimed {awardedGems} Gems! (Total Gems: {p.Gems})`)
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
			p.TotalSpeedEarned += awardedSpeed

			local hasUnlimitedLevels = self._monetizationService and self._monetizationService:HasUnlimitedLevels(player) or false
			local hasDoubleLevels = self._monetizationService and self._monetizationService:HasDoubleLevels(player) or false
			local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
			local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimitedLevels, hasDoubleLevels)
			if calculatedLevel > p.Level then
				p.Level = calculatedLevel
			end
			print(`[WheelService] {player.Name} claimed {awardedSpeed} Speed! (Total Speed: {p.Speed}, Level: {p.Level})`)
		elseif prize.Type == "Aura" and prize.ItemId then
			p.OwnedAuras[prize.ItemId] = true
			p.EquippedAura = prize.ItemId
			print(`[WheelService] {player.Name} unlocked & equipped OP Aura {prize.ItemId}!`)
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
