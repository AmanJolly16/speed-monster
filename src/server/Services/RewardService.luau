--!strict
--[[
    RewardService.luau
    Authoritative server service managing:
    - 7-Day First-Time Daily Login Rewards (Speed + Gems only)
    - Continuous 60-Minute Playtime Timed Rewards (1m, 5m, 10m, 15m, 30m, 45m, 60m)
    - Daily Free Rebirth on the 1st 60m cycle of each day (5,000 Gems on consecutive cycles)
    - Automatic cycle reset upon completing Tier 7 (60m) for continuous player rewards
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RewardData = require(ReplicatedStorage.Shared.Config.RewardData)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local MultiplierUtil = require(ReplicatedStorage.Shared.Utility.MultiplierUtil)
local EquipmentRemotes = require(ReplicatedStorage.Shared.Utility.Network.EquipmentRemotes)
local RetentionRemotes = require(ReplicatedStorage.Shared.Utility.Network.RetentionRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

type DailyReward = RewardData.DailyReward
type PlaytimeTier = RewardData.PlaytimeTier

local RewardService = {}
RewardService.__index = RewardService

function RewardService.new(playerDataService: any, equipmentService: any, rebirthService: any?, monetizationService: any?)
	local self = setmetatable({}, RewardService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
	self._rebirthService = rebirthService
	self._monetizationService = monetizationService

	self._sessionStart = {} :: { [Player]: number }
	self._connections = {} :: { RBXScriptConnection }

	self.DailyClaimed = Signal.new() :: Signal.Signal<Player, number, string>
	self.PlaytimeClaimed = Signal.new() :: Signal.Signal<Player, number, string>

	return self
end

function RewardService:Init(): ()
	RetentionRemotes.ClaimDailyReward.OnServerInvoke = function(player: Player)
		return self:ClaimDailyReward(player)
	end

	RetentionRemotes.ClaimPlaytimeReward.OnServerInvoke = function(player: Player, tierNumber: any)
		if typeof(tierNumber) ~= "number" then
			return { success = false, message = "Invalid tier." }
		end
		return self:ClaimPlaytimeReward(player, tierNumber)
	end

	RetentionRemotes.ResetPlaytimeCycle.OnServerInvoke = function(player: Player)
		return self:ResetPlaytimeCycleIfEligible(player)
	end

	if self._playerDataService and self._playerDataService.DataReset then
		table.insert(
			self._connections,
			self._playerDataService.DataReset:Connect(function(player: Player)
				self._sessionStart[player] = os.clock()
				print(`[RewardService] 💣 Reset reward session timestamp for '{player.Name}'`)
			end)
		)
	end

	-- Connect to ProfileRemoving to ensure SessionPlaytime is flushed BEFORE session ends and saves
	if self._playerDataService and self._playerDataService.ProfileRemoving then
		table.insert(
			self._connections,
			self._playerDataService.ProfileRemoving:Connect(function(player: Player)
				self:_onPlayerRemoving(player)
			end)
		)
	end

	table.insert(
		self._connections,
		Players.PlayerAdded:Connect(function(player)
			self:_onPlayerAdded(player)
		end)
	)

	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self:_onPlayerRemoving(player)
		end)
	)

	for _, player in Players:GetPlayers() do
		task.spawn(function()
			self:_onPlayerAdded(player)
		end)
	end
end

function RewardService:Start(): ()
	for _, player in Players:GetPlayers() do
		self:_onPlayerAdded(player)
	end

	-- Live cycle cooldown monitor: checks every 1.0s and automatically resets cycle when 1m cooldown expires
	task.spawn(function()
		while true do
			task.wait(1.0)
			for _, player in Players:GetPlayers() do
				if player.Parent == Players then
					self:GetCycleElapsed(player)
				end
			end
		end
	end)

	-- Periodic SessionPlaytime persistence flush (flushes accumulated cycle playtime every 15s)
	task.spawn(function()
		while true do
			task.wait(15.0)
			for _, player in Players:GetPlayers() do
				if player.Parent == Players and self._sessionStart[player] then
					local profile = self._playerDataService:Get(player)
					if profile and profile.PlaytimeRewards then
						local elapsed = self:GetCycleElapsed(player)
						self._playerDataService:Mutate(player, function(p)
							p.PlaytimeRewards.SessionPlaytime = elapsed
						end)
						self._sessionStart[player] = os.clock()
					end
				end
			end
		end
	end)
end

function RewardService:_onPlayerAdded(player: Player): ()
	self._sessionStart[player] = os.clock()

	task.spawn(function()
		local profile = self._playerDataService:Get(player)
		local waited = 0
		while not profile and waited < 6 and player.Parent == Players do
			task.wait(0.2)
			waited += 0.2
			profile = self._playerDataService:Get(player)
		end

		if profile and player.Parent == Players then
			local now = os.time()
			local lastCycleReset = profile.PlaytimeRewards.LastCycleResetTimestamp or 0
			local completionTime = profile.PlaytimeRewards.CycleCompletionTimestamp or 0

			-- Check daily reset for CycleCount (resets daily so 1st cycle of every day awards Free Rebirth)
			if lastCycleReset == 0 or (now - lastCycleReset) >= (20 * 3600) then
				self._playerDataService:Mutate(player, function(p)
					p.PlaytimeRewards.CycleCount = 0
					p.PlaytimeRewards.LastCycleResetTimestamp = now
				end)
			end

			-- If cycle completion cooldown elapsed while player was offline, reset cycle now
			if completionTime > 0 and (now - completionTime) >= RewardData.CYCLE_COOLDOWN_SECONDS then
				self:ResetPlaytimeCycleIfEligible(player)
			end
		end
	end)

	-- Developer / Debug Chat Command listener for testing Rewards (Studio only - 100% disabled in production)
	if RunService:IsStudio() then
		table.insert(
			self._connections,
			player.Chatted:Connect(function(message: string)
				local msgClean = string.gsub(message, "^%s*(.-)%s*$", "%1")
				local msgLower = string.lower(msgClean)
				local prefix = string.sub(msgLower, 1, 1)
				local cmd = if prefix == "/" or prefix == ";" or prefix == ":" then string.sub(msgLower, 2) else msgLower

				if cmd == "skip" or cmd == "skipdaily" or cmd == "skip10s" or cmd == "skip10" then
					-- Sets exactly 10 seconds remaining regardless of prior claim time
					self:DebugSetDailySecondsRemaining(player, 10)
					print(`[RewardService DEBUG] Daily reward timer set to 10 SECONDS REMAINING for {player.Name}`)
				elseif string.sub(cmd, 1, 5) == "skip " then
					local numStr = string.sub(cmd, 6)
					local secondsRemaining = tonumber(numStr) or 10
					self:DebugSetDailySecondsRemaining(player, secondsRemaining)
					print(`[RewardService DEBUG] Daily reward timer set to {secondsRemaining} SECONDS REMAINING for {player.Name}`)
				elseif string.sub(cmd, 1, 10) == "skipdaily " then
					local numStr = string.sub(cmd, 11)
					local secondsRemaining = tonumber(numStr) or 10
					self:DebugSetDailySecondsRemaining(player, secondsRemaining)
					print(`[RewardService DEBUG] Daily reward timer set to {secondsRemaining} SECONDS REMAINING for {player.Name}`)
				elseif cmd == "resetdaily" or cmd == "ready" or cmd == "instant" then
					self:DebugResetDaily(player)
					print(`[RewardService DEBUG] Daily reward set to IMMEDIATELY READY for {player.Name}`)
				elseif string.sub(cmd, 1, 7) == "setday " or string.sub(cmd, 1, 9) == "setdaily " then
					local numStr = if string.sub(cmd, 1, 7) == "setday " then string.sub(cmd, 8) else string.sub(cmd, 10)
					local targetDay = tonumber(numStr) or 1
					self:DebugSetDailyDay(player, targetDay)
					print(`[RewardService DEBUG] Daily reward day set to Day {targetDay} (READY TO CLAIM) for {player.Name}`)
				elseif cmd == "skipcooldown" or cmd == "finishcooldown" or cmd == "resetcooldown" then
					self:DebugSkipCycleCooldown(player)
					print(`[RewardService DEBUG] Timed reward 1-minute cycle cooldown finished for {player.Name}`)
				elseif cmd == "skiptimed" or cmd == "timedready" then
					self:DebugSetPlaytimeElapsed(player, RewardData.CYCLE_DURATION_SECONDS)
					print(`[RewardService DEBUG] Timed reward playtime elapsed set to 3600s (ALL TIERS READY) for {player.Name}`)
				elseif string.sub(cmd, 1, 10) == "skiptimed " then
					local sec = tonumber(string.sub(cmd, 11)) or 3600
					self:DebugSetPlaytimeElapsed(player, sec)
					print(`[RewardService DEBUG] Timed reward playtime elapsed set to {sec}s for {player.Name}`)
				elseif cmd == "resettimed" or cmd == "resetcycle" then
					self:DebugResetPlaytimeCycle(player)
					print(`[RewardService DEBUG] Timed reward cycle fully reset for {player.Name}`)
				end
			end)
		)
	end
end

function RewardService:_onPlayerRemoving(player: Player): ()
	if not self._sessionStart[player] then
		return
	end

	local elapsed = self:GetCycleElapsed(player)
	local profile = self._playerDataService:Get(player)
	if profile and profile.PlaytimeRewards then
		self._playerDataService:Mutate(player, function(p)
			p.PlaytimeRewards.SessionPlaytime = elapsed
		end)
	end

	self._sessionStart[player] = nil
end

--[[
    Checks if a player is eligible for the 1-minute cycle reset and executes it.
]]
function RewardService:ResetPlaytimeCycleIfEligible(player: Player): { success: boolean, message: string }
	local profile = self._playerDataService:Get(player)
	if not profile or not profile.PlaytimeRewards then
		return { success = false, message = "Profile not loaded." }
	end

	local pRewards = profile.PlaytimeRewards
	local completionTime = pRewards.CycleCompletionTimestamp or 0

	if completionTime > 0 then
		local elapsedSince = os.time() - completionTime
		if elapsedSince >= RewardData.CYCLE_COOLDOWN_SECONDS then
			local nextCycleCount = (pRewards.CycleCount or 0) + 1
			self._playerDataService:Mutate(player, function(p)
				p.PlaytimeRewards.ClaimedTiers = {}
				p.PlaytimeRewards.SessionPlaytime = 0
				p.PlaytimeRewards.CycleCompletionTimestamp = 0
				p.PlaytimeRewards.CycleCount = nextCycleCount
			end)
			self._sessionStart[player] = os.clock()
			print(`[RewardService] Playtime cycle reset for {player.Name}! Starting Cycle #{nextCycleCount}.`)
			return { success = true, message = `Cycle #{nextCycleCount} started!` }
		else
			local remaining = math.max(1, RewardData.CYCLE_COOLDOWN_SECONDS - elapsedSince)
			return { success = false, message = `Cooldown remaining: {remaining}s` }
		end
	end

	return { success = false, message = "No cycle completion active." }
end

--[[
    Returns total accumulated playtime in seconds for the current 60m cycle.
    Caps at 3600s (60 minutes) until all tiers are claimed.
    When last tier is claimed, holds for 60s (CYCLE_COOLDOWN_SECONDS) then resets cycle automatically.
]]
function RewardService:GetCycleElapsed(player: Player): number
	local profile = self._playerDataService:Get(player)
	if not profile or not profile.PlaytimeRewards then
		return 0
	end

	local pRewards = profile.PlaytimeRewards
	local completionTime = pRewards.CycleCompletionTimestamp or 0

	if completionTime > 0 then
		local elapsedSinceCompletion = os.time() - completionTime
		if elapsedSinceCompletion >= RewardData.CYCLE_COOLDOWN_SECONDS then
			self:ResetPlaytimeCycleIfEligible(player)
			return 0
		else
			-- Still in 1-minute cooldown
			return RewardData.CYCLE_DURATION_SECONDS
		end
	end

	local base = pRewards.SessionPlaytime or 0
	local start = self._sessionStart[player]
	local sessionElapsed = if start then (os.clock() - start) else 0
	local total = math.floor(base + sessionElapsed)
	return math.min(total, RewardData.CYCLE_DURATION_SECONDS)
end

--[[
    Processes 7-Day First-Time Daily Login Reward claim.
]]
function RewardService:ClaimDailyReward(player: Player): { success: boolean, message: string, reward: DailyReward? }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	if profile.DailyLogin.Completed == true then
		return { success = false, message = "You have completed all 7 days of daily login rewards!" }
	end

	local now = os.time()
	local lastClaim = profile.DailyLogin.LastClaimTimestamp or 0
	local timeSinceLastClaim = now - lastClaim

	if lastClaim > 0 and timeSinceLastClaim < RewardData.DAILY_RESET_COOLDOWN then
		local remaining = RewardData.DAILY_RESET_COOLDOWN - timeSinceLastClaim
		if remaining >= 3600 then
			local hours = math.ceil(remaining / 3600)
			return { success = false, message = `Next daily reward available in {hours} hour(s).` }
		elseif remaining >= 60 then
			local mins = math.ceil(remaining / 60)
			return { success = false, message = `Next daily reward available in {mins} minute(s).` }
		else
			return { success = false, message = `Next daily reward available in {remaining} second(s).` }
		end
	end

	local dayIndex = math.clamp(profile.DailyLogin.CurrentDay or 1, 1, 7)
	local reward = RewardData.DailyRewards[dayIndex]
	if not reward then
		return { success = false, message = "Daily reward configuration error." }
	end

	local equipMults = self._equipmentService and self._equipmentService:GetMultipliers(player)
		or { ShoeMultiplier = 1.0, TrailMultiplier = 1.0, AuraMultiplier = 1.0 }
	local speedPassMult = self._monetizationService and self._monetizationService:GetSpeedMultiplier(player) or 1.0
	local gemMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0

	local speedToAward = 0
	if reward.SpeedAmount > 0 then
		speedToAward = MultiplierUtil.calculateSpeedGain(reward.SpeedAmount, {
			Rebirths = profile.Rebirths,
			ShoeMultiplier = equipMults.ShoeMultiplier,
			TrailMultiplier = equipMults.TrailMultiplier,
			AuraMultiplier = equipMults.AuraMultiplier,
			GamepassMultiplier = speedPassMult,
		})
	end
	local gemsToAward = math.floor(reward.GemsAmount * gemMult)

	-- Mutate player profile with Speed + Gems + Level recalculation + Day 3/7 Trail/Aura unlocks
	self._playerDataService:Mutate(player, function(p)
		p.Speed += speedToAward

		local hasUnlimitedLevels = self._monetizationService and self._monetizationService:HasUnlimitedLevels(player) or false
		local hasDoubleLevels = self._monetizationService and self._monetizationService:HasDoubleLevels(player) or false
		local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
		local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimitedLevels, hasDoubleLevels)
		if calculatedLevel > p.Level then
			p.Level = calculatedLevel
		end
		p.Gems += gemsToAward

		-- Handle Exclusive Day 3 Yellow Trail and Day 7 Yellow Aura awards
		if dayIndex == 3 or reward.RewardType == "Trail" or reward.ItemId == "YellowTrail" then
			p.OwnedTrails["YellowTrail"] = true
			if p.EquippedTrail == "None" or not p.EquippedTrail then
				p.EquippedTrail = "YellowTrail"
			end
		elseif dayIndex == 7 or reward.RewardType == "Aura" or reward.ItemId == "YellowAura" then
			p.OwnedAuras["YellowAura"] = true
			if p.EquippedAura == "None" or not p.EquippedAura then
				p.EquippedAura = "YellowAura"
			end
		end

		p.DailyLogin.LastClaimTimestamp = now
		p.DailyLogin.Streak = (p.DailyLogin.Streak or 0) + 1

		if dayIndex >= 7 then
			p.DailyLogin.Completed = true
		else
			p.DailyLogin.CurrentDay = dayIndex + 1
		end
	end)

	-- Update physical character WalkSpeed & equipment visuals
	if player.Character then
		local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			local updatedProfile = self._playerDataService:Get(player)
			if updatedProfile then
				humanoid.WalkSpeed = MathUtil.calculateWalkSpeed(updatedProfile.Speed)
			end
		end

		if self._equipmentService then
			self._equipmentService:_applyCharacterVisuals(player, player.Character)
		end
	end

	-- Fire equipment change events to client if equipment was awarded
	if dayIndex == 3 or reward.RewardType == "Trail" then
		local currentProfile = self._playerDataService:Get(player)
		local equipped = currentProfile and currentProfile.EquippedTrail or "YellowTrail"
		EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Trail", Id = equipped })
	elseif dayIndex == 7 or reward.RewardType == "Aura" then
		local currentProfile = self._playerDataService:Get(player)
		local equipped = currentProfile and currentProfile.EquippedAura or "YellowAura"
		EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Aura", Id = equipped })
	end

	local claimMessage = `Claimed Day {dayIndex}: {reward.Description}!`
	if speedToAward > 0 or gemsToAward > 0 then
		claimMessage = `Claimed Day {dayIndex}: +{speedToAward} Speed & +{gemsToAward} Gems!`
	end

	self.DailyClaimed:Fire(player, dayIndex, reward.DisplayName)
	return {
		success = true,
		message = claimMessage,
		reward = reward,
	}
end

--[[
    Processes Playtime Milestone Tier claim in strict sequential order (1st, 2nd, 3rd...).
    Tier 8 awards Free Rebirth on Cycle 1 of the day; 5,000 Gems on consecutive cycles.
    When the last tier is claimed, starts a 1-minute (60s) cooldown before starting the next cycle.
]]
function RewardService:ClaimPlaytimeReward(player: Player, tierNumber: number): { success: boolean, message: string, awardedSpeed: number?, awardedGems: number? }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	local tierDef: PlaytimeTier? = nil
	for _, t in RewardData.PlaytimeTiers do
		if t.Tier == tierNumber then
			tierDef = t
			break
		end
	end

	if not tierDef then
		return { success = false, message = "Playtime tier does not exist." }
	end

	if profile.PlaytimeRewards.ClaimedTiers[tostring(tierNumber)] == true then
		return { success = false, message = "Tier already claimed in this cycle." }
	end

	-- 1. STRICT SEQUENTIAL CLAIMING: All previous tiers must be claimed first
	for prevTier = 1, tierNumber - 1 do
		if profile.PlaytimeRewards.ClaimedTiers[tostring(prevTier)] ~= true then
			return { success = false, message = `You must claim Tier {prevTier} first!` }
		end
	end

	local cycleElapsed = self:GetCycleElapsed(player)
	if cycleElapsed < tierDef.RequiredSeconds then
		local secondsLeft = math.ceil(tierDef.RequiredSeconds - cycleElapsed)
		return { success = false, message = `Requires {secondsLeft} more seconds of playtime!` }
	end

	local equipMults = self._equipmentService and self._equipmentService:GetMultipliers(player)
		or { ShoeMultiplier = 1.0, TrailMultiplier = 1.0, AuraMultiplier = 1.0 }
	local speedPassMult = self._monetizationService and self._monetizationService:GetSpeedMultiplier(player) or 1.0
	local gemMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0
	local isLastTier = (tierNumber == #RewardData.PlaytimeTiers)

	-- Award Speed + Gems + Level recalculation for all tiers (1 to 8)
	local tierSpeed = 0
	if tierDef.SpeedAmount > 0 then
		tierSpeed = MultiplierUtil.calculateSpeedGain(tierDef.SpeedAmount, {
			Rebirths = profile.Rebirths,
			ShoeMultiplier = equipMults.ShoeMultiplier,
			TrailMultiplier = equipMults.TrailMultiplier,
			AuraMultiplier = equipMults.AuraMultiplier,
			GamepassMultiplier = speedPassMult,
		})
	end
	local tierGems = math.floor(tierDef.GemsAmount * gemMult)

	self._playerDataService:Mutate(player, function(p)
		p.PlaytimeRewards.ClaimedTiers[tostring(tierNumber)] = true
		p.PlaytimeRewards.SessionPlaytime = cycleElapsed
		p.Speed += tierSpeed

		local hasUnlimitedLevels = self._monetizationService and self._monetizationService:HasUnlimitedLevels(player) or false
		local hasDoubleLevels = self._monetizationService and self._monetizationService:HasDoubleLevels(player) or false
		local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
		local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimitedLevels, hasDoubleLevels)
		if calculatedLevel > p.Level then
			p.Level = calculatedLevel
		end
		p.Gems += tierGems

		if isLastTier then
			p.PlaytimeRewards.CycleCompletionTimestamp = os.time()
		end
	end)

	self._sessionStart[player] = os.clock()

	-- Update physical character WalkSpeed
	if player.Character then
		local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			local updatedProfile = self._playerDataService:Get(player)
			if updatedProfile then
				humanoid.WalkSpeed = MathUtil.calculateWalkSpeed(updatedProfile.Speed)
			end
		end
	end

	local rewardParts = {}
	if tierSpeed > 0 then
		table.insert(rewardParts, `+{tierSpeed} Speed`)
	end
	if tierGems > 0 then
		table.insert(rewardParts, `+{tierGems} Gems`)
	end
	local rewardStr = if #rewardParts > 0 then table.concat(rewardParts, " & ") else "Reward Claimed"

	local claimMessage = `Claimed {tierDef.DisplayName}: {rewardStr}!`
	if isLastTier then
		claimMessage ..= " All rewards claimed! Next cycle starts in 1 minute."
	end

	self.PlaytimeClaimed:Fire(player, tierNumber, tierDef.DisplayName)
	return {
		success = true,
		message = claimMessage,
		awardedSpeed = tierSpeed,
		awardedGems = tierGems,
	}
end

--[[
    DEBUG HELPER: Sets daily login countdown so exactly `secondsRemaining` remain (Studio only).
]]
function RewardService:DebugSetDailySecondsRemaining(player: Player, secondsRemaining: number): ()
	self._playerDataService:Mutate(player, function(p)
		if not p.DailyLogin then
			p.DailyLogin = { CurrentDay = 1, LastClaimTimestamp = 0, Streak = 1, Completed = false }
		end
		if secondsRemaining <= 0 then
			p.DailyLogin.LastClaimTimestamp = 0
		else
			local cooldown = RewardData.DAILY_RESET_COOLDOWN
			p.DailyLogin.LastClaimTimestamp = os.time() - math.max(0, cooldown - secondsRemaining)
		end
	end)
end

--[[
    DEBUG HELPER: Fast-forwards daily login timestamp by X seconds.
]]
function RewardService:DebugFastForwardDaily(player: Player, seconds: number): ()
	self._playerDataService:Mutate(player, function(p)
		local currentLast = p.DailyLogin.LastClaimTimestamp or os.time()
		p.DailyLogin.LastClaimTimestamp = currentLast - seconds
	end)
end

--[[
    DEBUG HELPER: Resets daily login timestamp so it is immediately ready.
]]
function RewardService:DebugResetDaily(player: Player): ()
	self._playerDataService:Mutate(player, function(p)
		p.DailyLogin.LastClaimTimestamp = 0
	end)
end

--[[
    DEBUG HELPER: Sets active daily login day index (1 to 7) and makes it immediately claimable (Studio only).
]]
function RewardService:DebugSetDailyDay(player: Player, dayIndex: number): ()
	self._playerDataService:Mutate(player, function(p)
		if not p.DailyLogin then
			p.DailyLogin = { CurrentDay = 1, LastClaimTimestamp = 0, Streak = 1, Completed = false }
		end
		p.DailyLogin.CurrentDay = math.clamp(dayIndex, 1, 7)
		p.DailyLogin.LastClaimTimestamp = 0
		p.DailyLogin.Completed = false
	end)
end

--[[
    DEBUG HELPER: Sets playtime elapsed seconds for testing (Studio only).
]]
function RewardService:DebugSetPlaytimeElapsed(player: Player, seconds: number): ()
	self._sessionStart[player] = os.clock()
	self._playerDataService:Mutate(player, function(p)
		if not p.PlaytimeRewards then
			p.PlaytimeRewards = {
				SessionPlaytime = 0,
				ClaimedTiers = {},
				CycleCount = 0,
				LastCycleResetTimestamp = os.time(),
				CycleCompletionTimestamp = 0,
			}
		end
		p.PlaytimeRewards.SessionPlaytime = seconds
	end)
end

--[[
    DEBUG HELPER: Fast-forwards / skips the 1-minute cycle cooldown (Studio only).
]]
function RewardService:DebugSkipCycleCooldown(player: Player): ()
	local profile = self._playerDataService:Get(player)
	if profile and profile.PlaytimeRewards and (profile.PlaytimeRewards.CycleCompletionTimestamp or 0) > 0 then
		self._playerDataService:Mutate(player, function(p)
			p.PlaytimeRewards.CycleCompletionTimestamp = os.time() - RewardData.CYCLE_COOLDOWN_SECONDS - 1
		end)
		self:GetCycleElapsed(player)
	end
end

--[[
    DEBUG HELPER: Fully resets the playtime cycle (Studio only).
]]
function RewardService:DebugResetPlaytimeCycle(player: Player): ()
	self._sessionStart[player] = os.clock()
	self._playerDataService:Mutate(player, function(p)
		if not p.PlaytimeRewards then
			p.PlaytimeRewards = {
				SessionPlaytime = 0,
				ClaimedTiers = {},
				CycleCount = 0,
				LastCycleResetTimestamp = os.time(),
				CycleCompletionTimestamp = 0,
			}
		else
			table.clear(p.PlaytimeRewards.ClaimedTiers)
			p.PlaytimeRewards.SessionPlaytime = 0
			p.PlaytimeRewards.CycleCompletionTimestamp = 0
		end
	end)
end

function RewardService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._sessionStart)
	self.DailyClaimed:Destroy()
	self.PlaytimeClaimed:Destroy()
end

return RewardService
