--!strict
--[[
    CodeService.luau
    Authoritative server service managing promo code redemption.
    Validates expiration, prevents duplicate redemption, and awards
    Speed, Gems, Rebirths, and Fortune Wheel Spins.
]]

local GroupService = game:GetService("GroupService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local CodeConfig = require(ReplicatedStorage.Shared.Config.CodeConfig)
local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local GameConfig = require(ReplicatedStorage.Shared.Config.GameConfig)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local MultiplierUtil = require(ReplicatedStorage.Shared.Utility.MultiplierUtil)
local PlayerRemotes = require(ReplicatedStorage.Shared.Utility.Network.PlayerRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

type CodeDefinition = CodeConfig.CodeDefinition

local CodeService = {}
CodeService.__index = CodeService

function CodeService.new(
	playerDataService: any,
	equipmentService: any?,
	rebirthService: any?,
	monetizationService: any?,
	wheelService: any?
)
	local self = setmetatable({}, CodeService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
	self._rebirthService = rebirthService
	self._monetizationService = monetizationService
	self._wheelService = wheelService

	self.CodeRedeemed = Signal.new() :: Signal.Signal<Player, CodeDefinition>

	return self
end

function CodeService:Init(): ()
	PlayerRemotes.RedeemCode.OnServerInvoke = function(player: Player, rawCode: string)
		return self:RedeemCode(player, rawCode)
	end
end

function CodeService:Start(): ()
	-- Runtime lifecycle
end

--[[
    Validates and executes code redemption for a player.
]]
function CodeService:RedeemCode(player: Player, rawCode: string): { success: boolean, message: string, reward: CodeDefinition?, reason: string? }
	if typeof(rawCode) ~= "string" or string.len(rawCode) == 0 then
		return { success = false, message = "Please enter a code!" }
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Data profile not loaded." }
	end

	-- 1. Check Group Membership (Must be in Roblox group to claim promo codes)
	local inGroup = false
	if player:GetAttribute("IsGroupMember") == true then
		inGroup = true
	else
		local success, _ = pcall(function()
			inGroup = player:GetRankInGroup(GameConfig.GROUP_ID) > 0 or player:IsInGroup(GameConfig.GROUP_ID)
		end)

		-- Live fallback using GroupService:GetGroupsAsync to bypass stale Player:IsInGroup cache
		if not inGroup then
			local gsSuccess, groups = pcall(function()
				return GroupService:GetGroupsAsync(player.UserId)
			end)
			if gsSuccess and typeof(groups) == "table" then
				for _, grp in ipairs(groups) do
					if grp.Id == GameConfig.GROUP_ID then
						inGroup = true
						break
					end
				end
			end
		end

		if inGroup then
			player:SetAttribute("IsGroupMember", true)
		end
	end

	if not inGroup then
		return {
			success = false,
			reason = "NOT_IN_GROUP",
			message = "Join our group to redeem codes!",
		}
	end

	local normalizedCode = string.upper(string.gsub(rawCode, "%s+", ""))
	local codeDef = CodeConfig.getCode(normalizedCode)
	if not codeDef then
		return { success = false, message = "Invalid code!" }
	end

	-- Check expiration
	if codeDef.ExpiresAt and os.time() > codeDef.ExpiresAt then
		return { success = false, message = "This code has expired!" }
	end

	-- Check already redeemed
	local redeemedCodes = profile.RedeemedCodes or {}
	if redeemedCodes[codeDef.Code] then
		return { success = false, message = "Code already redeemed!" }
	end

	-- Apply rewards atomically
	local awardedRewardsSummary: { string } = {}

	self._playerDataService:Mutate(player, function(p)
		if not p.RedeemedCodes then
			p.RedeemedCodes = {}
		end
		p.RedeemedCodes[codeDef.Code] = os.time()

		-- 1. Award Speed
		if codeDef.Speed and codeDef.Speed > 0 then
			local equipMults = self._equipmentService and self._equipmentService:GetMultipliers(player)
				or { ShoeMultiplier = 1.0, TrailMultiplier = 1.0, AuraMultiplier = 1.0 }
			local speedMult = self._monetizationService and self._monetizationService:GetSpeedMultiplier(player) or 1.0
			local rawSpeed = MultiplierUtil.calculateSpeedGain(codeDef.Speed, {
				Rebirths = p.Rebirths,
				ShoeMultiplier = equipMults.ShoeMultiplier,
				TrailMultiplier = equipMults.TrailMultiplier,
				AuraMultiplier = equipMults.AuraMultiplier,
				GamepassMultiplier = speedMult,
			})
			local awardedSpeed = math.floor(rawSpeed)
			p.Speed += awardedSpeed

			local hasUnlimitedLevels = self._monetizationService and self._monetizationService:HasUnlimitedLevels(player) or false
			local hasDoubleLevels = self._monetizationService and self._monetizationService:HasDoubleLevels(player) or false
			local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
			local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimitedLevels, hasDoubleLevels)
			if calculatedLevel > p.Level then
				p.Level = calculatedLevel
			end
			table.insert(awardedRewardsSummary, `+{FormatUtil.formatNumber(awardedSpeed)} Speed`)
		end

		-- 2. Award Gems
		if codeDef.Gems and codeDef.Gems > 0 then
			local gemMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0
			local awardedGems = math.floor(codeDef.Gems * gemMult)
			p.Gems += awardedGems
			table.insert(awardedRewardsSummary, `+{FormatUtil.formatNumber(awardedGems)} Gems`)
		end

		-- 3. Award Spins (Fortune Wheel)
		if codeDef.Spins and codeDef.Spins > 0 then
			if not p.Wheel then
				p.Wheel = {
					NextFreeSpinTimestamp = os.time() + 43200,
					LastFreeSpinTimestamp = os.time(),
					AvailableSpins = 0,
					AvailablePaidSpins = 0,
				}
			end
			p.Wheel.AvailableSpins = (p.Wheel.AvailableSpins or p.Wheel.AvailablePaidSpins or 0) + codeDef.Spins
			p.Wheel.AvailablePaidSpins = p.Wheel.AvailableSpins
			local spinLabel = if codeDef.Spins == 1 then "+1 Spin" else `+{codeDef.Spins} Spins`
			table.insert(awardedRewardsSummary, spinLabel)
		end
	end)

	-- 4. Award Rebirth (if specified, performs proper full Rebirth)
	if codeDef.Rebirths and codeDef.Rebirths > 0 then
		if self._rebirthService then
			for _ = 1, codeDef.Rebirths do
				self._rebirthService:AwardFreeRebirth(player)
			end
		else
			self._playerDataService:Mutate(player, function(p)
				p.Rebirths += codeDef.Rebirths
				p.Speed = 0
				p.Level = 1
			end)
		end
		table.insert(awardedRewardsSummary, `+{codeDef.Rebirths} Rebirth`)
	end

	-- Update character walkspeed if speed was granted
	if codeDef.Speed and player.Character then
		local humanoid = player.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			local updated = self._playerDataService:Get(player)
			if updated then
				local settings = updated.Settings
				local speedLimit = settings and settings.SpeedLimit
				local effectiveSpeed = updated.Speed
				if speedLimit ~= nil then
					effectiveSpeed = math.min(updated.Speed, math.max(0, speedLimit))
				end
				local damping = settings and settings.SpeedScalePercent or 100
				humanoid.WalkSpeed = MathUtil.calculateWalkSpeed(effectiveSpeed, damping)
			end
		end
	end

	local rewardStr = table.concat(awardedRewardsSummary, ", ")
	local msg = `Code redeemed! {rewardStr}`
	print(`[CodeService] Player '{player.Name}' successfully redeemed code '{codeDef.Code}' ({rewardStr})`)

	self.CodeRedeemed:Fire(player, codeDef)

	return {
		success = true,
		message = msg,
		reward = codeDef,
	}
end

function CodeService:Destroy(): ()
	self.CodeRedeemed:Destroy()
end

return CodeService
