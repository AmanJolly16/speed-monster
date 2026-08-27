--!strict
--[[
    RewardService.luau
    Authoritative server service managing the 7-Day Cyclical Login Streak Matrix
    and Session-based Playtime Timed Rewards.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RewardData = require(ReplicatedStorage.Shared.Config.RewardData)
local RetentionRemotes = require(ReplicatedStorage.Shared.Utility.Network.RetentionRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local RewardService = {}
RewardService.__index = RewardService

function RewardService.new(playerDataService: any, equipmentService: any)
	local self = setmetatable({}, RewardService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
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

	RetentionRemotes.ClaimPlaytimeReward.OnServerInvoke = function(player: Player, tier: unknown)
		if typeof(tier) ~= "number" then
			return { success = false, message = "Invalid tier number." }
		end
		return self:ClaimPlaytimeReward(player, tier :: number)
	end
end

function RewardService:Start(): ()
	table.insert(
		self._connections,
		Players.PlayerAdded:Connect(function(player)
			self._sessionStart[player] = os.clock()
		end)
	)

	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._sessionStart[player] = nil
		end)
	)

	for _, player in Players:GetPlayers() do
		self._sessionStart[player] = os.clock()
	end
end

function RewardService:ClaimDailyReward(player: Player): { success: boolean, message: string, reward: RewardData.DailyReward? }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	local now = os.time()
	local lastClaim = profile.DailyLogin.LastClaimTimestamp
	local timeSinceLastClaim = now - lastClaim

	if lastClaim > 0 and timeSinceLastClaim < RewardData.DAILY_RESET_COOLDOWN then
		local remaining = RewardData.DAILY_RESET_COOLDOWN - timeSinceLastClaim
		local hours = math.ceil(remaining / 3600)
		return { success = false, message = `Next daily reward available in {hours} hour(s).` }
	end

	-- Check streak expiration (missed day)
	local dayIndex = profile.DailyLogin.CurrentDay
	if lastClaim > 0 and timeSinceLastClaim > RewardData.STREAK_EXPIRE_TIME then
		dayIndex = 1
		profile.DailyLogin.Streak = 1
	end

	local reward = RewardData.DailyRewards[dayIndex]
	if not reward then
		dayIndex = 1
		reward = RewardData.DailyRewards[1]
	end

	-- Apply reward
	self._playerDataService:Mutate(player, function(p)
		if reward.RewardType == "Gems" then
			p.Gems += reward.Amount
		elseif reward.RewardType == "Speed" then
			p.Speed += reward.Amount
		elseif reward.RewardType == "Spins" then
			p.Wheel.AvailablePaidSpins += reward.Amount
		elseif reward.RewardType == "Shoe" and reward.ItemId then
			p.OwnedShoes[reward.ItemId] = true
			p.EquippedShoe = reward.ItemId
		elseif reward.RewardType == "Trail" and reward.ItemId then
			p.OwnedTrails[reward.ItemId] = true
			p.EquippedTrail = reward.ItemId
		end

		p.DailyLogin.LastClaimTimestamp = now
		p.DailyLogin.Streak += 1
		p.DailyLogin.CurrentDay = (dayIndex % #RewardData.DailyRewards) + 1
	end)

	self.DailyClaimed:Fire(player, dayIndex, reward.DisplayName)
	return { success = true, message = `Claimed Day {dayIndex}: {reward.DisplayName}!`, reward = reward }
end

function RewardService:ClaimPlaytimeReward(player: Player, tierNumber: number): { success: boolean, message: string }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	local tierDef: RewardData.PlaytimeTier? = nil
	for _, t in RewardData.PlaytimeTiers do
		if t.Tier == tierNumber then
			tierDef = t
			break
		end
	end

	if not tierDef then
		return { success = false, message = "Playtime tier does not exist." }
	end

	if profile.PlaytimeRewards.ClaimedTiers[tierNumber] == true then
		return { success = false, message = "Tier already claimed in this session." }
	end

	local startTime = self._sessionStart[player] or os.clock()
	local sessionElapsed = os.clock() - startTime

	if sessionElapsed < tierDef.RequiredSeconds then
		local secondsLeft = math.ceil(tierDef.RequiredSeconds - sessionElapsed)
		return { success = false, message = `Requires {secondsLeft} more seconds of playtime!` }
	end

	self._playerDataService:Mutate(player, function(p)
		p.PlaytimeRewards.ClaimedTiers[tierNumber] = true

		if tierDef.RewardType == "Speed" then
			p.Speed += tierDef.Amount
		elseif tierDef.RewardType == "Gems" then
			p.Gems += tierDef.Amount
		elseif tierDef.RewardType == "Spins" then
			p.Wheel.AvailablePaidSpins += tierDef.Amount
		end
	end)

	self.PlaytimeClaimed:Fire(player, tierNumber, tierDef.DisplayName)
	return { success = true, message = `Claimed {tierDef.DisplayName} Reward: +{tierDef.Amount} {tierDef.RewardType}!` }
end

function RewardService:GetSessionElapsed(player: Player): number
	local start = self._sessionStart[player]
	return start and (os.clock() - start) or 0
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
