--!strict
--[[
    MathUtil.luau
    Pure mathematical calculations for WalkSpeed mapping, leveling formulas, and dynamic FOV.
]]

local GameConfig = require(script.Parent.Parent.Config.GameConfig)

local MathUtil = {}

function MathUtil.clamp(value: number, min: number, max: number): number
	if value < min then
		return min
	elseif value > max then
		return max
	end
	return value
end

function MathUtil.lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

--[[
    Calculates physical WalkSpeed based on total accumulated Speed stat and client damping percentage (1-100%).
    Formula: TargetWalkSpeed = BaseWalkSpeed + (sqrt(SpeedStat) * ScalingFactor) * (Damping / 100)
]]
function MathUtil.calculateWalkSpeed(speedStat: number, dampingPercent: number?): number
	local damping = dampingPercent or 100
	damping = MathUtil.clamp(damping, 1, 100) / 100

	local uncappedSpeed = GameConfig.BASE_WALKSPEED + (math.sqrt(math.max(0, speedStat)) * GameConfig.SPEED_SCALING_FACTOR)
	local effectiveSpeed = MathUtil.clamp(uncappedSpeed, GameConfig.BASE_WALKSPEED, GameConfig.MAX_WALKSPEED)

	-- Apply damping to speed above base walkspeed
	local finalSpeed = GameConfig.BASE_WALKSPEED + (effectiveSpeed - GameConfig.BASE_WALKSPEED) * damping
	return MathUtil.clamp(finalSpeed, GameConfig.BASE_WALKSPEED, GameConfig.MAX_WALKSPEED)
end

--[[
    Calculates physical JumpHeight (in studs) based on total accumulated Speed stat and comfort damping.
    Formula: BaseJumpHeight + (sqrt(SpeedStat) * JumpScalingFactor) * (Damping / 100)
]]
function MathUtil.calculateJumpHeight(speedStat: number, dampingPercent: number?): number
	local damping = dampingPercent or 100
	damping = MathUtil.clamp(damping, 1, 100) / 100

	local uncappedJump = GameConfig.BASE_JUMP_HEIGHT + (math.sqrt(math.max(0, speedStat)) * GameConfig.JUMP_SCALING_FACTOR)
	local effectiveJump = MathUtil.clamp(uncappedJump, GameConfig.BASE_JUMP_HEIGHT, GameConfig.MAX_JUMP_HEIGHT)

	local finalJump = GameConfig.BASE_JUMP_HEIGHT + (effectiveJump - GameConfig.BASE_JUMP_HEIGHT) * damping
	return MathUtil.clamp(finalJump, GameConfig.BASE_JUMP_HEIGHT, GameConfig.MAX_JUMP_HEIGHT)
end

--[[
    Calculates JumpPower (for R6 / classic rigs that use JumpPower instead of JumpHeight).
]]
function MathUtil.calculateJumpPower(speedStat: number, dampingPercent: number?): number
	local height = MathUtil.calculateJumpHeight(speedStat, dampingPercent)
	local ratio = (height - GameConfig.BASE_JUMP_HEIGHT) / math.max(1, GameConfig.MAX_JUMP_HEIGHT - GameConfig.BASE_JUMP_HEIGHT)
	return MathUtil.lerp(GameConfig.BASE_JUMP_POWER, GameConfig.MAX_JUMP_POWER, ratio)
end

--[[
    Calculates dynamic FOV based on current physical velocity.
    Uses a responsive curve reaching max FOV at 120 WalkSpeed so speed changes feel noticeable and dynamic.
]]
function MathUtil.calculateFOV(currentWalkSpeed: number): number
	local minSpeed = GameConfig.BASE_WALKSPEED
	local maxSpeedThreshold = 120 -- Speed at which FOV reaches MAX_FOV

	if currentWalkSpeed <= (minSpeed + 0.5) then
		return GameConfig.MIN_FOV
	end

	local speedRatio = MathUtil.clamp((currentWalkSpeed - minSpeed) / (maxSpeedThreshold - minSpeed), 0, 1)
	local curvedRatio = math.sqrt(speedRatio)
	return MathUtil.lerp(GameConfig.MIN_FOV, GameConfig.MAX_FOV, curvedRatio)
end

--[[
    Calculates total speed required to reach a specific level.
    Formula: 100 * Level ^ 1.8
]]
function MathUtil.calculateSpeedRequiredForLevel(level: number): number
	if level <= 1 then
		return 0
	end
	return math.floor(GameConfig.BASE_LEVEL_XP * ((level - 1) ^ GameConfig.LEVEL_EXPONENT))
end

--[[
    Calculates current level given a total speed stat, capped at maxLevel.
]]
function MathUtil.calculateLevelFromSpeed(speedStat: number, maxLevel: number): number
	if speedStat <= 0 then
		return 1
	end

	local estimatedLevel = math.floor((speedStat / GameConfig.BASE_LEVEL_XP) ^ (1 / GameConfig.LEVEL_EXPONENT)) + 1
	return math.min(math.max(1, estimatedLevel), maxLevel)
end

--[[
    Calculates max level cap based on rebirths count.
]]
function MathUtil.calculateMaxLevel(rebirths: number): number
	return GameConfig.BASE_LEVEL_CAP + (rebirths * GameConfig.LEVEL_CAP_PER_REBIRTH)
end

return MathUtil
