--!strict
--[[
    MultiplierUtil.luau
    Centralized, open multiplier calculation engine.
    Aggregates all speed and gem multiplier sources (Rebirths, Shoes, Trails, Gamepasses, VIP,
    Potions, Friend Boosts, Events) using ADDITIVE stacking.
    
    Formula: TotalSpeedMultiplier = RebirthMultiplier + TrailBoost + ShoeBoost + GamepassBoost + Potions...
    Example: 2.5x (Rebirth) + 2.0x (Trail) = 4.5x Total!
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

local MultiplierUtil = {}

--[[
    Calculates permanent speed multiplier granted by rebirths.
    Formula: 1 + (Rebirths * 0.5)
]]
function MultiplierUtil.getRebirthMultiplier(rebirths: number?): number
	local r = rebirths or 0
	return 1 + (r * GameConfig.REBIRTH_MULTIPLIER_STEP)
end

--[[
    Calculates total combined Speed Multiplier by ADDING all active bonuses together.
    Example: Base (1.0x) + Rebirth bonus (+1.5x) + Trail bonus (+2.0x) = 4.5x Total!
]]
function MultiplierUtil.calculateTotalSpeedMultiplier(ctx: MultiplierContext): number
	local rebirthMult = MultiplierUtil.getRebirthMultiplier(ctx.Rebirths)
	local trailBoost = ctx.TrailMultiplier or 0
	local shoeBoost = (ctx.ShoeMultiplier and ctx.ShoeMultiplier > 1) and (ctx.ShoeMultiplier - 1) or 0
	local gamepassBoost = (ctx.GamepassMultiplier and ctx.GamepassMultiplier > 1) and (ctx.GamepassMultiplier - 1) or 0
	local potionBoost = (ctx.PotionMultiplier and ctx.PotionMultiplier > 1) and (ctx.PotionMultiplier - 1) or 0
	local friendBoost = ctx.FriendMultiplier or 0
	local eventBoost = ctx.EventMultiplier or 0

	local totalMultiplier = rebirthMult + trailBoost + shoeBoost + gamepassBoost + potionBoost + friendBoost + eventBoost
	return math.max(1.0, totalMultiplier)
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
