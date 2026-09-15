--!strict
--[[
    BadgeService.luau
    Authoritative server service managing Roblox Badges:
    - Welcome Badge upon joining the game (1410668863496735)
    - 25k Total Speed Badge (1448232332632307)
    - 500k Total Speed Badge (1638919988950862)
    - 1 Million Total Speed Badge (593344845052732)
    - 1 Rebirth Badge (906362971256193)

    Features:
    - Threaded pcall handling for UserHasBadgeAsync and AwardBadge
    - In-memory per-player session cache to prevent redundant API calls
    - Safe Studio fallbacks & error handling
]]

local BadgeServiceRoblox = game:GetService("BadgeService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local BadgeConfig = require(ReplicatedStorage.Shared.Config.BadgeConfig)

local BadgeService = {}
BadgeService.__index = BadgeService

function BadgeService.new(playerDataService: any, rebirthService: any?)
	local self = setmetatable({}, BadgeService)
	self._playerDataService = playerDataService
	self._rebirthService = rebirthService

	-- Session cache: [userId] = { [badgeId] = true }
	self._awardedBadges = {} :: { [number]: { [number]: boolean } }
	self._connections = {} :: { RBXScriptConnection }

	return self
end

function BadgeService:Init(): ()
	-- 1. Check badges when player profile is loaded
	if self._playerDataService and self._playerDataService.ProfileLoaded then
		table.insert(
			self._connections,
			self._playerDataService.ProfileLoaded:Connect(function(player: Player, data: any)
				self:_onProfileLoaded(player, data)
			end)
		)
	end

	-- 2. Check speed badges whenever speed increases
	if self._playerDataService and self._playerDataService.SpeedGained then
		table.insert(
			self._connections,
			self._playerDataService.SpeedGained:Connect(function(player: Player, _gain: number)
				self:_onSpeedGained(player)
			end)
		)
	end

	-- 3. Check rebirth badges whenever player rebirths
	if self._rebirthService and self._rebirthService.PlayerRebirthed then
		table.insert(
			self._connections,
			self._rebirthService.PlayerRebirthed:Connect(function(player: Player, newRebirths: number)
				self:_checkRebirthBadges(player, newRebirths)
			end)
		)
	end

	-- 4. Cleanup on player leaving
	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player: Player)
			self._awardedBadges[player.UserId] = nil
		end)
	)
end

function BadgeService:Start(): ()
	-- Check any existing players already loaded
	for _, player in ipairs(Players:GetPlayers()) do
		local profile = self._playerDataService:Get(player)
		if profile then
			self:_onProfileLoaded(player, profile)
		end
	end
end

--[[
    Handles initial badge checks on profile load.
]]
function BadgeService:_onProfileLoaded(player: Player, data: any): ()
	if not player or not player.Parent then
		return
	end

	-- A. Award Welcome Badge on Join
	self:_checkJoinBadge(player)

	-- B. Check Lifetime Total Speed Badges
	local totalSpeed = data.TotalSpeedEarned or data.Speed or 0
	self:_checkSpeedBadges(player, totalSpeed)

	-- C. Check Rebirth Badges
	local rebirths = data.Rebirths or 0
	self:_checkRebirthBadges(player, rebirths)
end

--[[
    Handles speed progression checks when speed stat increases.
]]
function BadgeService:_onSpeedGained(player: Player): ()
	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end
	local totalSpeed = profile.TotalSpeedEarned or profile.Speed or 0
	self:_checkSpeedBadges(player, totalSpeed)
end

--[[
    Checks and awards the Join / Welcome badge.
]]
function BadgeService:_checkJoinBadge(player: Player): ()
	local welcomeDef = BadgeConfig.Badges.Welcome
	if welcomeDef and welcomeDef.Id > 0 then
		self:_awardBadgeAsync(player, welcomeDef.Id)
	end
end

--[[
    Checks and awards Lifetime Total Speed milestone badges (25k, 500k, 1M).
]]
function BadgeService:_checkSpeedBadges(player: Player, totalSpeed: number): ()
	-- 25k Speed
	local speed25kDef = BadgeConfig.Badges.Speed25k
	if speed25kDef and speed25kDef.Id > 0 and (speed25kDef.Threshold or 25000) <= totalSpeed then
		self:_awardBadgeAsync(player, speed25kDef.Id)
	end

	-- 500k Speed
	local speed500kDef = BadgeConfig.Badges.Speed500k
	if speed500kDef and speed500kDef.Id > 0 and (speed500kDef.Threshold or 500000) <= totalSpeed then
		self:_awardBadgeAsync(player, speed500kDef.Id)
	end

	-- 1 Million Speed
	local speed1MDef = BadgeConfig.Badges.Speed1M
	if speed1MDef and speed1MDef.Id > 0 and (speed1MDef.Threshold or 1000000) <= totalSpeed then
		self:_awardBadgeAsync(player, speed1MDef.Id)
	end
end

--[[
    Checks and awards Rebirth milestone badges (1st Rebirth).
]]
function BadgeService:_checkRebirthBadges(player: Player, rebirths: number): ()
	local firstRebirthDef = BadgeConfig.Badges.FirstRebirth
	if firstRebirthDef and firstRebirthDef.Id > 0 and (firstRebirthDef.Threshold or 1) <= rebirths then
		self:_awardBadgeAsync(player, firstRebirthDef.Id)
	end
end

--[[
    Safely awards a badge asynchronously with caching and pcall error handling.
]]
function BadgeService:_awardBadgeAsync(player: Player, badgeId: number): ()
	local userId = player.UserId
	if userId <= 0 then
		return
	end

	if not self._awardedBadges[userId] then
		self._awardedBadges[userId] = {}
	end

	-- Skip if already verified/awarded in this session
	if self._awardedBadges[userId][badgeId] then
		return
	end

	task.spawn(function()
		if not player or not player.Parent then
			return
		end

		-- 1. Check if user already owns the badge
		local hasBadgeSuccess, hasBadge = pcall(function()
			return BadgeServiceRoblox:UserHasBadgeAsync(userId, badgeId)
		end)

		if hasBadgeSuccess and hasBadge == true then
			if self._awardedBadges[userId] then
				self._awardedBadges[userId][badgeId] = true
			end
			return
		end

		-- 2. Award the badge
		local awardSuccess, awardError = pcall(function()
			return BadgeServiceRoblox:AwardBadge(userId, badgeId)
		end)

		if awardSuccess then
			if self._awardedBadges[userId] then
				self._awardedBadges[userId][badgeId] = true
			end
			print(`[BadgeService] 🏆 Successfully awarded badge {badgeId} to '{player.Name}' ({userId})!`)
		else
			if RunService:IsStudio() then
				-- Studio often errors with HTTP 403 / 500 when testing badges from third-party or local files
				print(`[BadgeService] [Studio] Could not award badge {badgeId} to '{player.Name}': {awardError}`)
			else
				warn(`[BadgeService] Failed to award badge {badgeId} to '{player.Name}':`, awardError)
			end
		end
	end)
end

function BadgeService:Destroy(): ()
	for _, conn in ipairs(self._connections) do
		conn:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._awardedBadges)
end

return BadgeService
