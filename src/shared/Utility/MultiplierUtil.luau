--!strict
--[[
    MultiplierUtil.luau
    Centralized multiplier calculation engine.
    Supports both MULTIPLICATIVE and ADDITIVE stacking modes.
    
    Active Mode: ADDITIVE STACKING
    Formula: TotalSpeedMultiplier = RebirthMult + (ShoeMult - 1) + (TrailMult - 1) + (AuraMult - 1) + (GamepassMult - 1) + (PotionMult - 1) + FriendBoost + EventBoost
    Example: 2.0x (Rebirth) + 4.0x (VIP Shoe: +3) + 2.0x (Trail: +1) = 6.0x Total!
]]

local GameConfig = require(script.Parent.Parent.Config.GameConfig)

export type MultiplierContext = {
	Rebirths: number?,
	ShoeMultiplier: number?,
	TrailMultiplier: number?,
	AuraMultiplier: number?,
	GamepassMultiplier: number?,
	PotionMultiplier: number?,
	FriendMultiplier: number?,
	EventMultiplier: number?,
}

-- Switch between Multiplicative (true) vs Additive (false)
local USE_MULTIPLICATIVE_STACKING = false

local MultiplierUtil = {
	USE_MULTIPLICATIVE_STACKING = USE_MULTIPLICATIVE_STACKING,
}

--[[
    Calculates permanent speed multiplier granted by rebirths.
    - Rebirths 0 - 4: Linear growth (+1x per rebirth: 1x, 2x, 3x, 4x, 5x)
    - Rebirths 5 - 10: Accelerated growth (8x, 15x, 30x, 60x, 90x, 120x)
]]
function MultiplierUtil.getRebirthMultiplier(rebirths: number?): number
	local r = rebirths or 0
	if r <= 0 then
		return 1.0
	elseif r == 1 then
		return 2.0
	elseif r == 2 then
		return 3.0
	elseif r == 3 then
		return 4.0
	elseif r == 4 then
		return 5.0
	elseif r == 5 then
		return 8.0
	elseif r == 6 then
		return 15.0
	elseif r == 7 then
		return 30.0
	elseif r == 8 then
		return 60.0
	elseif r == 9 then
		return 90.0
	elseif r == 10 then
		return 120.0
	else
		-- Beyond Rebirth 10: +30x per additional rebirth
		return 120.0 + ((r - 10) * 30.0)
	end
end

--[[
    Calculates total combined Speed Multiplier by multiplying (or adding) all active bonuses together.
]]
function MultiplierUtil.calculateTotalSpeedMultiplier(ctx: MultiplierContext): number
	local rebirthMult = MultiplierUtil.getRebirthMultiplier(ctx.Rebirths)

	if USE_MULTIPLICATIVE_STACKING then
		-- Multiplicative Stacking Mode
		local shoeMult = math.max(1.0, ctx.ShoeMultiplier or 1.0)
		local trailMult = math.max(1.0, ctx.TrailMultiplier or 1.0)
		local auraMult = math.max(1.0, ctx.AuraMultiplier or 1.0)
		local gamepassMult = math.max(1.0, ctx.GamepassMultiplier or 1.0)
		local potionMult = math.max(1.0, ctx.PotionMultiplier or 1.0)
		local friendMult = 1.0 + math.max(0, ctx.FriendMultiplier or 0.0)
		local eventMult = 1.0 + math.max(0, ctx.EventMultiplier or 0.0)

		local totalMultiplier = rebirthMult * shoeMult * trailMult * auraMult * gamepassMult * potionMult * friendMult * eventMult
		return math.max(1.0, totalMultiplier)
	else
		-- Additive Stacking Mode (Fallback)
		local trailBoost = (ctx.TrailMultiplier and ctx.TrailMultiplier > 1) and (ctx.TrailMultiplier - 1) or 0
		local shoeBoost = (ctx.ShoeMultiplier and ctx.ShoeMultiplier > 1) and (ctx.ShoeMultiplier - 1) or 0
		local auraBoost = (ctx.AuraMultiplier and ctx.AuraMultiplier > 1) and (ctx.AuraMultiplier - 1) or 0
		local gamepassBoost = (ctx.GamepassMultiplier and ctx.GamepassMultiplier > 1) and (ctx.GamepassMultiplier - 1) or 0
		local potionBoost = (ctx.PotionMultiplier and ctx.PotionMultiplier > 1) and (ctx.PotionMultiplier - 1) or 0
		local friendBoost = ctx.FriendMultiplier or 0
		local eventBoost = ctx.EventMultiplier or 0

		local totalMultiplier = rebirthMult + trailBoost + shoeBoost + auraBoost + gamepassBoost + potionBoost + friendBoost + eventBoost
		return math.max(1.0, totalMultiplier)
	end
end

--[[
    Calculates final speed gain per step/action given base amount and context.
]]
function MultiplierUtil.calculateSpeedGain(baseAmount: number, ctx: MultiplierContext): number
	local totalMult = MultiplierUtil.calculateTotalSpeedMultiplier(ctx)
	local gain = math.floor(baseAmount * totalMult)
	return math.max(1, gain)
end

return MultiplierUtil
