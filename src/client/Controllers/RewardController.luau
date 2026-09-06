--!strict
--[[
    RewardController.luau
    Client controller managing:
    - 7-Day First-Time Daily Login Rewards state & claim requests
    - Continuous Playtime Timed Rewards tracking (1m, 5m, 10m, 15m, 30m, 45m, 60m)
    - Query helpers for UI view binders, countdown timers, and HUD notification badges (!)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local RewardData = require(ReplicatedStorage.Shared.Config.RewardData)
local RetentionRemotes = require(ReplicatedStorage.Shared.Utility.Network.RetentionRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

type DailyReward = RewardData.DailyReward
type PlaytimeTier = RewardData.PlaytimeTier

local RewardController = {}
RewardController.__index = RewardController

function RewardController.new(dataController: any)
	local self = setmetatable({}, RewardController)
	self._dataController = dataController
	self._sessionStart = os.clock()
	self._connections = {} :: { RBXScriptConnection }

	self.DailyClaimed = Signal.new() :: Signal.Signal<DailyReward>
	self.PlaytimeClaimed = Signal.new() :: Signal.Signal<number>
	self.PlaytimeTick = Signal.new() :: Signal.Signal<number>
	self.RewardsStateChanged = Signal.new() :: Signal.Signal<...any>

	return self
end

function RewardController:Init(): ()
	self._lastSyncedSessionPlaytime = nil :: number?
	self._lastCycleCount = nil :: number?
	self._lastCompletionTimestamp = nil :: number?

	local function onProfileUpdated()
		local profile = self._dataController and self._dataController:GetProfile()
		if profile and profile.PlaytimeRewards then
			local currentCycle = profile.PlaytimeRewards.CycleCount or 0
			local completionTime = profile.PlaytimeRewards.CycleCompletionTimestamp or 0
			local currentSessionPlaytime = profile.PlaytimeRewards.SessionPlaytime or 0

			if self._lastCycleCount ~= nil and currentCycle ~= self._lastCycleCount then
				-- Cycle has incremented / reset! Reset session start for the new cycle
				self._sessionStart = os.clock()
				self._lastSyncedSessionPlaytime = currentSessionPlaytime
			elseif self._lastCompletionTimestamp ~= nil and self._lastCompletionTimestamp > 0 and completionTime == 0 then
				-- 1-minute cooldown finished and reset back to 0! Reset session start
				self._sessionStart = os.clock()
				self._lastSyncedSessionPlaytime = currentSessionPlaytime
			elseif self._lastSyncedSessionPlaytime == nil then
				self._lastSyncedSessionPlaytime = currentSessionPlaytime
				self._sessionStart = os.clock()
			elseif currentSessionPlaytime ~= self._lastSyncedSessionPlaytime then
				self._lastSyncedSessionPlaytime = currentSessionPlaytime
				self._sessionStart = os.clock()
			end

			self._lastCycleCount = currentCycle
			self._lastCompletionTimestamp = completionTime
		end

		self.RewardsStateChanged:Fire()
	end

	if self._dataController then
		self._dataController.DataChanged:Connect(onProfileUpdated)
		self._dataController.ProfileLoaded:Connect(onProfileUpdated)
	end
end

function RewardController:Start(): ()
	local lastTick = 0
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function()
			local now = os.clock()
			if now - lastTick >= 1.0 then
				lastTick = now
				local elapsed, cooldownRemaining = self:GetCycleElapsedSeconds()
				self.PlaytimeTick:Fire(elapsed)

				-- Check if 1-minute cycle cooldown has expired locally to request cycle reset from server
				local profile = self._dataController and self._dataController:GetProfile()
				if profile and profile.PlaytimeRewards then
					local completionTime = profile.PlaytimeRewards.CycleCompletionTimestamp or 0
					if completionTime > 0 and (os.time() - completionTime) >= RewardData.CYCLE_COOLDOWN_SECONDS then
						if not self._resetRequestInFlight then
							self._resetRequestInFlight = true
							task.spawn(function()
								RetentionRemotes.ResetPlaytimeCycle:InvokeServer()
								task.wait(2.0)
								self._resetRequestInFlight = false
							end)
						end
					end
				end
			end
		end)
	)
end

--[[
    Returns total seconds elapsed in the current 60m reward cycle and any active post-completion cooldown.
    Returns: (elapsedSeconds: number, cooldownSecondsRemaining: number)
]]
function RewardController:GetCycleElapsedSeconds(): (number, number)
	local profile = self._dataController and self._dataController:GetProfile()
	if profile and profile.PlaytimeRewards then
		local completionTime = profile.PlaytimeRewards.CycleCompletionTimestamp or 0
		if completionTime > 0 then
			local elapsedSince = os.time() - completionTime
			if elapsedSince < RewardData.CYCLE_COOLDOWN_SECONDS then
				local cooldownLeft = math.max(0, RewardData.CYCLE_COOLDOWN_SECONDS - elapsedSince)
				return RewardData.CYCLE_DURATION_SECONDS, cooldownLeft
			else
				-- Cooldown expired locally (server reset in flight)
				return 0, 0
			end
		end
	end

	local base = 0
	if profile and profile.PlaytimeRewards then
		base = profile.PlaytimeRewards.SessionPlaytime or 0
	end
	local sessionElapsed = math.max(0, os.clock() - self._sessionStart)
	local total = math.floor(base + sessionElapsed)
	return math.min(total, RewardData.CYCLE_DURATION_SECONDS), 0
end

--[[
    Returns seconds remaining in the 1-minute wait before starting next cycle (or 0 if not waiting).
]]
function RewardController:GetCycleCooldownRemaining(): number
	local profile = self._dataController and self._dataController:GetProfile()
	if profile and profile.PlaytimeRewards then
		local completionTime = profile.PlaytimeRewards.CycleCompletionTimestamp or 0
		if completionTime > 0 then
			local elapsedSince = os.time() - completionTime
			if elapsedSince < RewardData.CYCLE_COOLDOWN_SECONDS then
				return math.max(0, RewardData.CYCLE_COOLDOWN_SECONDS - elapsedSince)
			end
		end
	end
	return 0
end

--[[
    Returns current cycle count completed today (0 = 1st cycle eligible for Free Rebirth).
]]
function RewardController:GetCycleCount(): number
	local profile = self._dataController and self._dataController:GetProfile()
	if profile and profile.PlaytimeRewards then
		return profile.PlaytimeRewards.CycleCount or 0
	end
	return 0
end

--[[
    Checks if Daily Login Reward is currently ready to claim.
    Returns: isReady (boolean), secondsRemaining (number)
]]
function RewardController:IsDailyRewardReady(): (boolean, number)
	local profile = self._dataController and self._dataController:GetProfile()
	if not profile or not profile.DailyLogin then
		return false, 0
	end

	if profile.DailyLogin.Completed == true then
		return false, 0
	end

	local now = os.time()
	local lastClaim = profile.DailyLogin.LastClaimTimestamp or 0
	local timeSince = now - lastClaim

	if lastClaim == 0 or timeSince >= RewardData.DAILY_RESET_COOLDOWN then
		return true, 0
	else
		local remaining = math.max(0, RewardData.DAILY_RESET_COOLDOWN - timeSince)
		return false, remaining
	end
end

--[[
    Returns full daily login status structure for the UI.
]]
function RewardController:GetDailyStatus(): {
	currentDay: number,
	completed: boolean,
	isReady: boolean,
	secondsRemaining: number,
}
	local profile = self._dataController and self._dataController:GetProfile()
	local day = 1
	local completed = false
	if profile and profile.DailyLogin then
		day = profile.DailyLogin.CurrentDay or 1
		completed = profile.DailyLogin.Completed == true
	end

	local isReady, remaining = self:IsDailyRewardReady()
	return {
		currentDay = day,
		completed = completed,
		isReady = isReady,
		secondsRemaining = remaining,
	}
end

--[[
    Checks if a playtime milestone tier is already claimed in this cycle.
]]
function RewardController:IsPlaytimeTierClaimed(tierNumber: number): boolean
	local profile = self._dataController and self._dataController:GetProfile()
	if not profile or not profile.PlaytimeRewards then
		return false
	end

	-- During the 1-minute cycle cooldown, all 8 tiers show as "Claimed!"
	local completionTime = profile.PlaytimeRewards.CycleCompletionTimestamp or 0
	if completionTime > 0 then
		local elapsedSince = os.time() - completionTime
		if elapsedSince < RewardData.CYCLE_COOLDOWN_SECONDS then
			return true
		else
			-- Cooldown expired: treat as fresh cycle!
			return false
		end
	end

	local tiers = profile.PlaytimeRewards.ClaimedTiers
	if tiers then
		return tiers[tierNumber] == true or tiers[tostring(tierNumber)] == true
	end
	return false
end

--[[
    Checks if the time requirement for a playtime milestone tier has been reached in this cycle.
    Does NOT check whether prior tiers are claimed (used to determine if "Claim!" text should be visible).
]]
function RewardController:IsPlaytimeTierTimeElapsed(tierNumber: number): boolean
	if self:IsPlaytimeTierClaimed(tierNumber) then
		return false
	end

	local cooldownRemaining = self:GetCycleCooldownRemaining()
	if cooldownRemaining > 0 then
		return false
	end

	local tierDef: PlaytimeTier? = nil
	for _, t in RewardData.PlaytimeTiers do
		if t.Tier == tierNumber then
			tierDef = t
			break
		end
	end

	if not tierDef then
		return false
	end

	local elapsed = self:GetCycleElapsedSeconds()
	return elapsed >= tierDef.RequiredSeconds
end

--[[
    Checks if a playtime milestone tier is unlocked and ready to be claimed RIGHT NOW.
    Strict sequential claiming rule: tier N is ONLY ready if all tiers 1..(N-1) are already claimed!
]]
function RewardController:IsPlaytimeTierReady(tierNumber: number): boolean
	if not self:IsPlaytimeTierTimeElapsed(tierNumber) then
		return false
	end

	-- 1. All prior tiers must be claimed first
	for prevTier = 1, tierNumber - 1 do
		if not self:IsPlaytimeTierClaimed(prevTier) then
			return false
		end
	end

	return true
end

--[[
    Returns seconds remaining until a playtime tier unlocks.
]]
function RewardController:GetPlaytimeTierSecondsRemaining(tierNumber: number): number
	local tierDef: PlaytimeTier? = nil
	for _, t in RewardData.PlaytimeTiers do
		if t.Tier == tierNumber then
			tierDef = t
			break
		end
	end

	if not tierDef then
		return 0
	end

	local elapsed = self:GetCycleElapsedSeconds()
	return math.max(0, tierDef.RequiredSeconds - elapsed)
end

--[[
    Returns true if ANY daily reward is ready OR ANY playtime tier is ready.
    Used for showing the "!" notification badge on HUD buttons.
]]
function RewardController:HasAnyPendingReward(): boolean
	local dailyReady, _ = self:IsDailyRewardReady()
	if dailyReady then
		return true
	end

	for _, tier in RewardData.PlaytimeTiers do
		if self:IsPlaytimeTierReady(tier.Tier) then
			return true
		end
	end

	return false
end

--[[
    Claims the pending Daily Login reward.
]]
function RewardController:ClaimDailyReward(): (boolean, string, DailyReward?)
	local result = RetentionRemotes.ClaimDailyReward:InvokeServer()
	if typeof(result) == "table" then
		if result.success and result.reward then
			self.DailyClaimed:Fire(result.reward)
			self.RewardsStateChanged:Fire()
		end
		return result.success == true, result.message or "", result.reward
	end
	return false, "Network error.", nil
end

--[[
    Claims a playtime milestone tier.
    Strict sequential claiming rule: does nothing if prior tiers are not yet claimed.
]]
function RewardController:ClaimPlaytimeReward(tierNumber: number): (boolean, string)
	if not self:IsPlaytimeTierReady(tierNumber) then
		return false, "Previous reward must be claimed first."
	end

	local result = RetentionRemotes.ClaimPlaytimeReward:InvokeServer(tierNumber)
	if typeof(result) == "table" then
		if result.success then
			self.PlaytimeClaimed:Fire(tierNumber, result.awardedSpeed, result.awardedGems)
			self.RewardsStateChanged:Fire()
		end
		return result.success == true, result.message or ""
	end
	return false, "Network error."
end

function RewardController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	self.DailyClaimed:Destroy()
	self.PlaytimeClaimed:Destroy()
	self.PlaytimeTick:Destroy()
	self.RewardsStateChanged:Destroy()
end

return RewardController
