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

	local s = math.max(0, speedStat)
	local uncappedSpeed: number

	-- Multi-tier progression:
	-- 1. Early game (0 - 50,000 Speed): Starts very slow at BASE_WALKSPEED (6) and accelerates smoothly via sqrt
	-- 2. Late game (50,000 - 1B+ Speed): Logarithmic scaling giving distinct +130 WalkSpeed jumps between 1M, 10M, 100M, and 1B
	if s <= 50000 then
		uncappedSpeed = GameConfig.BASE_WALKSPEED + (math.sqrt(s) * GameConfig.SPEED_SCALING_FACTOR)
	else
		local baseAt50k = GameConfig.BASE_WALKSPEED + (math.sqrt(50000) * GameConfig.SPEED_SCALING_FACTOR)
		local logTier = math.log10(s / 50000)
		uncappedSpeed = baseAt50k + (logTier * 130)
	end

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
    Calculates total cumulative speed required to reach a specific level.
    Level 1 -> 0 speed (needs 100 speed to reach Level 2)
    Level 2 -> 100 speed (needs 115 speed to reach Level 3)
    Level 3 -> 215 speed (needs 132 speed to reach Level 4)
    Hybrid / Piecewise curve:
      - Levels 1 to 75: 1.15x requirement per level (BASE_LEVEL_XP = 100)
      - Levels 76+: 1.13x requirement per level
]]
function MathUtil.calculateSpeedRequiredForLevel(level: number): number
	if level <= 1 then
		return 0
	end

	local base = GameConfig.BASE_LEVEL_XP or 100
	local g1 = GameConfig.LEVEL_MULTIPLIER_EARLY or 1.15
	local g2 = GameConfig.LEVEL_MULTIPLIER_LATE or 1.13
	local threshold = GameConfig.LEVEL_TIER_THRESHOLD or 75

	if level <= threshold then
		local total = base * ((g1 ^ (level - 1) - 1) / (g1 - 1))
		return math.ceil(total)
	end

	local sThreshold = base * ((g1 ^ (threshold - 1) - 1) / (g1 - 1))
	local stepThreshold = base * (g1 ^ (threshold - 1))
	local delta = level - threshold
	local total = sThreshold + (stepThreshold * ((g2 ^ delta - 1) / (g2 - 1)))
	return math.ceil(total)
end

--[[
    Calculates base step intervals earned from accumulated speed.
    Internal helper ensuring exact mathematical synchronization with calculateSpeedRequiredForLevel.
]]
local function getBaseStepsFromSpeed(speedStat: number): number
	local base = GameConfig.BASE_LEVEL_XP or 100
	if speedStat < base then
		return 0
	end

	local g1 = GameConfig.LEVEL_MULTIPLIER_EARLY or 1.15
	local g2 = GameConfig.LEVEL_MULTIPLIER_LATE or 1.13
	local threshold = GameConfig.LEVEL_TIER_THRESHOLD or 75
	local sThreshold = MathUtil.calculateSpeedRequiredForLevel(threshold)

	local steps: number
	if speedStat < sThreshold then
		local ratio = ((g1 - 1) * speedStat / base) + 1
		steps = math.floor(math.log(ratio) / math.log(g1))
	else
		local excess = speedStat - sThreshold
		local stepThreshold = base * (g1 ^ (threshold - 1))
		local ratio = ((g2 - 1) * excess / stepThreshold) + 1
		steps = (threshold - 1) + math.floor(math.log(ratio) / math.log(g2))
	end

	-- Boundary correction: ensure MathUtil.calculateSpeedRequiredForLevel(steps + 1) <= speedStat < MathUtil.calculateSpeedRequiredForLevel(steps + 2)
	while steps > 0 and MathUtil.calculateSpeedRequiredForLevel(steps + 1) > speedStat do
		steps -= 1
	end
	while MathUtil.calculateSpeedRequiredForLevel(steps + 2) <= speedStat do
		steps += 1
	end

	return steps
end

--[[
    Calculates current level given a total accumulated speed stat, capped at maxLevel
    (or uncapped if player owns UnlimitedLevels game pass).
    Supports DoubleLevels game pass (+2 levels awarded per step interval: Level 1 -> 3 -> 5 -> 7 ...).
]]
function MathUtil.calculateLevelFromSpeed(
	speedStat: number,
	maxLevel: number,
	hasUnlimitedLevels: boolean?,
	hasDoubleLevels: boolean?
): number
	local baseSteps = getBaseStepsFromSpeed(speedStat)
	local estimatedLevel: number

	if hasDoubleLevels == true then
		-- Each single step interval awards +2 levels (Level 1 -> 3 -> 5 -> 7 ...)
		estimatedLevel = 1 + (baseSteps * 2)
	else
		estimatedLevel = 1 + baseSteps
	end

	if hasUnlimitedLevels == true then
		return math.max(1, estimatedLevel)
	else
		return math.clamp(estimatedLevel, 1, maxLevel)
	end
end

--[[
    Calculates the speed required for the current level start threshold and next level threshold.
    Correctly accounts for DoubleLevels game pass (+2 levels awarded per step) so XP bar never breaks or gets stuck at 0.
]]
function MathUtil.calculateLevelXpBounds(level: number, hasDoubleLevels: boolean?): (number, number)
	if level <= 1 then
		local nextBase = MathUtil.calculateSpeedRequiredForLevel(2)
		return 0, nextBase
	end

	local baseStep: number
	if hasDoubleLevels == true then
		-- When 2x Levels is active, Level = 1 + 2 * baseStep
		baseStep = math.floor((level - 1) / 2)
	else
		baseStep = level - 1
	end

	local currentBase = MathUtil.calculateSpeedRequiredForLevel(baseStep + 1)
	local nextBase = MathUtil.calculateSpeedRequiredForLevel(baseStep + 2)
	return currentBase, nextBase
end

--[[
    Calculates max level cap based on rebirths count.
]]
function MathUtil.calculateMaxLevel(rebirths: number): number
	return GameConfig.BASE_LEVEL_CAP + (rebirths * GameConfig.LEVEL_CAP_PER_REBIRTH)
end

return MathUtil
