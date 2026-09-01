--!strict
--[[
    MultiplierUtil.luau
    Centralized multiplier calculation engine.
    Supports both MULTIPLICATIVE and ADDITIVE stacking modes.
    
    Mode: MULTIPLICATIVE STACKING (Active for progression testing)
    Formula: TotalSpeedMultiplier = RebirthMult * ShoeMult * TrailMult * GamepassMult * PotionMult * FriendMult * EventMult
    Example: 2.0x (Rebirth) * 3.0x (Shoe) * 2.0x (Trail) = 12.0x Total!
]]

local GameConfig = require(script.Parent.Parent.Config.GameConfig)

export type MultiplierContext = {
	Rebirths: number?,
	ShoeMultiplier: number?,
	TrailMultiplier: number?,
	GamepassMultiplier: number?,
	PotionMultiplier: number?,
	FriendMultiplier: number?,
	EventMultiplier: number?,
}

-- Switch between Multiplicative (true) vs Additive (false)
local USE_MULTIPLICATIVE_STACKING = true

local MultiplierUtil = {
	USE_MULTIPLICATIVE_STACKING = USE_MULTIPLICATIVE_STACKING,
}

--[[
    Calculates permanent speed multiplier granted by rebirths.
    Formula: 1 + (Rebirths * REBIRTH_MULTIPLIER_STEP)
]]
function MultiplierUtil.getRebirthMultiplier(rebirths: number?): number
	local r = rebirths or 0
	return 1 + (r * GameConfig.REBIRTH_MULTIPLIER_STEP)
end

--[[
    Calculates total combined Speed Multiplier by multiplying (or adding) all active bonuses together.
]]
function MultiplierUtil.calculateTotalSpeedMultiplier(ctx: MultiplierContext): number
	local rebirthMult = MultiplierUtil.getRebirthMultiplier(ctx.Rebirths)

	if USE_MULTIPLICATIVE_STACKING then
		-- Multiplicative Stacking Mode
		local shoeMult = math.max(1.0, ctx.ShoeMultiplier or 1.0)
		local trailMult = 1.0 + math.max(0, ctx.TrailMultiplier or 0.0)
		local gamepassMult = math.max(1.0, ctx.GamepassMultiplier or 1.0)
		local potionMult = math.max(1.0, ctx.PotionMultiplier or 1.0)
		local friendMult = 1.0 + math.max(0, ctx.FriendMultiplier or 0.0)
		local eventMult = 1.0 + math.max(0, ctx.EventMultiplier or 0.0)

		local totalMultiplier = rebirthMult * shoeMult * trailMult * gamepassMult * potionMult * friendMult * eventMult
		return math.max(1.0, totalMultiplier)
	else
		-- Additive Stacking Mode (Fallback)
		local trailBoost = ctx.TrailMultiplier or 0
		local shoeBoost = (ctx.ShoeMultiplier and ctx.ShoeMultiplier > 1) and (ctx.ShoeMultiplier - 1) or 0
		local gamepassBoost = (ctx.GamepassMultiplier and ctx.GamepassMultiplier > 1) and (ctx.GamepassMultiplier - 1) or 0
		local potionBoost = (ctx.PotionMultiplier and ctx.PotionMultiplier > 1) and (ctx.PotionMultiplier - 1) or 0
		local friendBoost = ctx.FriendMultiplier or 0
		local eventBoost = ctx.EventMultiplier or 0

		local totalMultiplier = rebirthMult + trailBoost + shoeBoost + gamepassBoost + potionBoost + friendBoost + eventBoost
		return math.max(1.0, totalMultiplier)
	end
end

--[[
    Calculates final speed/gem gain per step/action given base amount and context.
]]
function MultiplierUtil.calculateSpeedGain(baseAmount: number, ctx: MultiplierContext): number
	local totalMult = MultiplierUtil.calculateTotalSpeedMultiplier(ctx)
	local gain = math.floor(baseAmount * totalMult)
	return math.max(1, gain)
end

return MultiplierUtil
