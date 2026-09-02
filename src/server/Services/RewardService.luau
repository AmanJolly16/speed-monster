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

local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local RewardData = require(ReplicatedStorage.Shared.Config.RewardData)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local RetentionRemotes = require(ReplicatedStorage.Shared.Utility.Network.RetentionRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

type DailyReward = RewardData.DailyReward
type PlaytimeTier = RewardData.PlaytimeTier

local RewardService = {}
RewardService.__index = RewardService

function RewardService.new(playerDataService: any, equipmentService: any, rebirthService: any?)
	local self = setmetatable({}, RewardService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
	self._rebirthService = rebirthService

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

			-- Check daily reset for CycleCount (resets daily so 1st cycle of every day awards Free Rebirth)
			if lastCycleReset == 0 or (now - lastCycleReset) >= (20 * 3600) then
				self._playerDataService:Mutate(player, function(p)
					p.PlaytimeRewards.CycleCount = 0
					p.PlaytimeRewards.LastCycleResetTimestamp = now
				end)
			end
		end
	end)
end

function RewardService:_onPlayerRemoving(player: Player): ()
	local elapsed = self:GetCycleElapsed(player)
	local profile = self._playerDataService:Get(player)
	if profile then
		self._playerDataService:Mutate(player, function(p)
			p.PlaytimeRewards.SessionPlaytime = elapsed
		end)
	end

	self._sessionStart[player] = nil
end

--[[
    Returns total accumulated playtime in seconds for the current 60m cycle.
    Caps at 3600s (60 minutes) until Tier 7 is claimed.
]]
function RewardService:GetCycleElapsed(player: Player): number
	local profile = self._playerDataService:Get(player)
	local base = 0
	if profile and profile.PlaytimeRewards then
		base = profile.PlaytimeRewards.SessionPlaytime or 0
	end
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
		local hours = math.ceil(remaining / 3600)
		return { success = false, message = `Next daily reward available in {hours} hour(s).` }
	end

	local dayIndex = math.clamp(profile.DailyLogin.CurrentDay or 1, 1, 7)
	local reward = RewardData.DailyRewards[dayIndex]
	if not reward then
		return { success = false, message = "Daily reward configuration error." }
	end

	-- Mutate player profile with Speed + Gems + Level recalculation
	self._playerDataService:Mutate(player, function(p)
		p.Speed += reward.SpeedAmount
		local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
		p.Level = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel)
		p.Gems += reward.GemsAmount
		p.DailyLogin.LastClaimTimestamp = now
		p.DailyLogin.Streak = (p.DailyLogin.Streak or 0) + 1

		if dayIndex >= 7 then
			p.DailyLogin.Completed = true
		else
			p.DailyLogin.CurrentDay = dayIndex + 1
		end
	end)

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

	self.DailyClaimed:Fire(player, dayIndex, reward.DisplayName)
	return {
		success = true,
		message = `Claimed Day {dayIndex}: +{reward.SpeedAmount} Speed & +{reward.GemsAmount} Gems!`,
		reward = reward,
	}
end

--[[
    Processes Playtime Milestone Tier claim (1m, 5m, 10m, 15m, 30m, 45m, 60m).
    Tier 7 awards Free Rebirth on Cycle 1 of the day; 5,000 Gems on consecutive cycles.
    Auto-claims all prior unclaimed tiers when Tier 7 is claimed, and resets cycle for continuous play.
]]
function RewardService:ClaimPlaytimeReward(player: Player, tierNumber: number): { success: boolean, message: string }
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

	local cycleElapsed = self:GetCycleElapsed(player)
	if cycleElapsed < tierDef.RequiredSeconds then
		local secondsLeft = math.ceil(tierDef.RequiredSeconds - cycleElapsed)
		return { success = false, message = `Requires {secondsLeft} more seconds of playtime!` }
	end

	local claimMessage = ""

	if tierDef.IsRebirthTier then
		-- 1. Auto-claim any previous unclaimed tiers (1 to 6)
		local autoClaimedCount = 0
		local autoSpeed = 0
		local autoGems = 0

		for _, prevTier in RewardData.PlaytimeTiers do
			local isClaimed = profile.PlaytimeRewards.ClaimedTiers[tostring(prevTier.Tier)] == true
			if prevTier.Tier < 7 and not isClaimed then
				autoSpeed += prevTier.SpeedAmount
				autoGems += prevTier.GemsAmount
				autoClaimedCount += 1
			end
		end

		if autoGems > 0 then
			self._playerDataService:Mutate(player, function(p)
				p.Gems += autoGems
			end)
		end

		local cycleCount = profile.PlaytimeRewards.CycleCount or 0
		if cycleCount == 0 and self._rebirthService then
			-- Cycle 1 of the day: Award Free Rebirth (full rebirth execution)!
			self._rebirthService:AwardFreeRebirth(player)
			claimMessage = `🎉 Claimed 60-Minute Tier: +1 FREE REBIRTH!`
			if autoClaimedCount > 0 then
				claimMessage ..= ` (+{autoClaimedCount} prior tiers auto-claimed: +{autoGems} Gems!)`
			end
		else
			-- Consecutive cycles of the day: Award 5,000 Gems!
			local gemBonus = tierDef.SecondaryGemsAmount or 5000
			self._playerDataService:Mutate(player, function(p)
				p.Gems += gemBonus
				if autoSpeed > 0 then
					p.Speed += autoSpeed
					local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
					p.Level = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel)
				end
			end)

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

			claimMessage = `🎉 Claimed 60-Minute Tier: +{gemBonus} GEMS!`
			if autoClaimedCount > 0 then
				claimMessage ..= ` (+{autoClaimedCount} prior tiers auto-claimed: +{autoSpeed} Speed & +{autoGems} Gems!)`
			end
		end

		-- Reset Playtime Cycle for continuous loop
		self._playerDataService:Mutate(player, function(p)
			table.clear(p.PlaytimeRewards.ClaimedTiers)
			p.PlaytimeRewards.SessionPlaytime = 0
			p.PlaytimeRewards.CycleCount = (p.PlaytimeRewards.CycleCount or 0) + 1
		end)

		self._sessionStart[player] = os.clock()
		claimMessage ..= " Cycle reset! Starting next 60m reward cycle."
	else
		-- Tiers 1-6: Award Speed + Gems + Level recalculation
		self._playerDataService:Mutate(player, function(p)
			p.PlaytimeRewards.ClaimedTiers[tostring(tierNumber)] = true
			p.Speed += tierDef.SpeedAmount
			local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
			p.Level = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel)
			p.Gems += tierDef.GemsAmount
		end)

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

		claimMessage = `Claimed {tierDef.DisplayName}: +{tierDef.SpeedAmount} Speed & +{tierDef.GemsAmount} Gems!`
	end

	self.PlaytimeClaimed:Fire(player, tierNumber, tierDef.DisplayName)
	return { success = true, message = claimMessage }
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
