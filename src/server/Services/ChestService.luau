--!strict
--[[
    ChestService.luau
    Authoritative server service managing:
    1. MAIN MAP Daily Group Chest (+1,000 Gems, 24h Cooldown, Requires Roblox Group ID 351039089)
    2. Frost Obby Chest (+500 Gems, 30m Cooldown)
    3. Grass Course Obby Chest (+500 Gems, 30m Cooldown)
    4. Aerial Hoop pass rewards scaled by total player speed multipliers
    5. Obby checkpoints
]]

local CollectionService = game:GetService("CollectionService")
local GroupService = game:GetService("GroupService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local ChestConfig = require(ReplicatedStorage.Shared.Config.ChestConfig)
local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local MultiplierUtil = require(ReplicatedStorage.Shared.Utility.MultiplierUtil)
local WorldConfig = require(ReplicatedStorage.Shared.Config.WorldConfig)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local CHEST_TAG = "ObbyChest"
local CHECKPOINT_TAG = "ObbyCheckpoint"
local HOOP_TAG = "AerialHoop"

local function isCharacterOrDescendant(inst: Instance?): boolean
	local cur: Instance? = inst
	while cur and cur ~= Workspace and cur ~= game do
		if cur:IsA("Model") then
			if cur:FindFirstChildOfClass("Humanoid") ~= nil or Players:GetPlayerFromCharacter(cur) ~= nil then
				return true
			end
		end
		if cur:IsA("Accessory") or cur:IsA("Tool") then
			return true
		end
		cur = cur.Parent
	end
	return false
end

local ChestService = {}
ChestService.__index = ChestService

function ChestService.new(playerDataService: any, equipmentService: any?, monetizationService: any?)
	local self = setmetatable({}, ChestService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
	self._monetizationService = monetizationService
	self._checkpoints = {} :: { [Player]: { [string]: number } } -- [Player][ObbyId] = highestCheckpoint
	self._hoopCooldowns = {} :: { [Player]: { [Instance]: number } }
	self._touchDebounces = {} :: { [Player]: { [string]: number } }
	self._activeClaims = {} :: { [string]: boolean }
	self._registeredChests = {} :: { [Instance]: boolean }
	self._connections = {} :: { RBXScriptConnection }

	self.ChestClaimed = Signal.new() :: Signal.Signal<Player, string, number>
	self.HoopPassed = Signal.new() :: Signal.Signal<Player, Instance>

	return self
end

function ChestService:Init(): ()
	print("[ChestService] 🚀 Initializing ChestService on Server...")

	-- 1. RemoteFunction invocation from client
	WorldRemotes.ClaimChest.OnServerInvoke = function(player: Player, chestId: unknown)
		if typeof(chestId) ~= "string" then
			return { success = false, message = "Invalid Chest ID." }
		end
		return self:ClaimChest(player, chestId :: string)
	end

	-- 2. Hoop pass handler
	WorldRemotes.HoopPassed.OnServerEvent:Connect(function(player: Player, hoopInstance: unknown)
		if typeof(hoopInstance) == "Instance" then
			self:_handleHoopPassed(player, hoopInstance :: Instance)
		end
	end)

	-- 3. Discover chests in Workspace
	self:_scanWorkspaceChests()

	table.insert(
		self._connections,
		Workspace.DescendantAdded:Connect(function(desc)
			self:_checkInstanceForChest(desc)
		end)
	)

	-- 4. Checkpoints
	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal(CHECKPOINT_TAG):Connect(function(instance)
			self:_setupCheckpoint(instance)
		end)
	)
	for _, instance in CollectionService:GetTagged(CHECKPOINT_TAG) do
		self:_setupCheckpoint(instance)
	end

	if self._playerDataService and self._playerDataService.DataReset then
		table.insert(
			self._connections,
			self._playerDataService.DataReset:Connect(function(player: Player)
				self._checkpoints[player] = nil
				self._hoopCooldowns[player] = nil
				self._touchDebounces[player] = nil
				player:SetAttribute("IsGroupMember", nil)
				print(`[ChestService] 💣 Reset chest checkpoints & cooldowns for '{player.Name}'`)
			end)
		)
	end
end

function ChestService:Start(): ()
	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._checkpoints[player] = nil
			self._hoopCooldowns[player] = nil
			self._touchDebounces[player] = nil
		end)
	)
end

--[[
    Scans Workspace recursively for Chest models and Reward Area parts.
]]
function ChestService:_scanWorkspaceChests(): ()
	for _, desc in Workspace:GetDescendants() do
		self:_checkInstanceForChest(desc)
	end
end

function ChestService:_checkInstanceForChest(inst: Instance): ()
	local chestDef = ChestConfig.identifyChestByHierarchy(inst)
	if not chestDef then
		return
	end

	if inst:IsA("BasePart") then
		self:_setupChestRewardArea(inst)
	elseif inst:IsA("Model") or inst:IsA("Folder") then
		for _, desc in ipairs(inst:GetDescendants()) do
			if desc:IsA("BasePart") then
				local childChestDef = ChestConfig.identifyChestByHierarchy(desc)
				if childChestDef then
					self:_setupChestRewardArea(desc)
				end
			end
		end
	end
end

--[[
    Configures server-side physical touch handling & proximity tracking for a Chest's Reward Area part.
]]
function ChestService:_setupChestRewardArea(rewardPart: BasePart): ()
	if self._registeredChests[rewardPart] then
		return
	end

	local chestDef = ChestConfig.identifyChestByHierarchy(rewardPart)
	if not chestDef then
		return
	end

	self._registeredChests[rewardPart] = true
	rewardPart.CanTouch = true

	print(`[ChestService] 🎁 Bound Chest '{chestDef.DisplayName}' ({chestDef.Id}) on '{rewardPart:GetFullName()}'`)

	table.insert(
		self._connections,
		rewardPart.Touched:Connect(function(hit)
			local character = hit:FindFirstAncestorOfClass("Model")
			if not character then
				return
			end
			local player = Players:GetPlayerFromCharacter(character)
			if not player then
				return
			end

			-- Touch debounce per player & chest
			local now = os.clock()
			local playerTouches = self._touchDebounces[player]
			if not playerTouches then
				playerTouches = {}
				self._touchDebounces[player] = playerTouches
			end

			local lastTouch = playerTouches[chestDef.Id] or 0
			if (now - lastTouch) < 3.0 then
				return
			end
			playerTouches[chestDef.Id] = now

			self:ClaimChest(player, chestDef.Id, rewardPart)
		end)
	)
end

--[[
    Authoritatively claims a chest for a player:
    - Verifies Roblox Group membership for Main Map Chest (Group ID: 351039089)
    - Verifies 24h / 30m cooldowns
    - Multiplies gems by player's active Gem Multipliers
    - Saves claim timestamp in profile.CompletedObbyChests
]]
function ChestService:ClaimChest(player: Player, chestId: string, rewardAreaPart: BasePart?): { success: boolean, message: string, gemReward: number?, reason: string?, timeRemaining: number? }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	local chestDef = ChestConfig.getChestById(chestId)
	if not chestDef and rewardAreaPart then
		chestDef = ChestConfig.identifyChestByHierarchy(rewardAreaPart)
	end
	if not chestDef then
		return { success = false, message = "Invalid Chest ID." }
	end

	-- Atomic in-flight claim lock to prevent race conditions across touch / remote / proximity triggers
	local claimKey = `{player.UserId}_{chestDef.Id}`
	if self._activeClaims[claimKey] then
		return { success = false, message = "Claim already in progress." }
	end
	self._activeClaims[claimKey] = true

	local function finishClaim(result: { success: boolean, message: string, gemReward: number?, reason: string?, timeRemaining: number? })
		task.delay(0.5, function()
			self._activeClaims[claimKey] = nil
		end)
		return result
	end

	-- Security: Proximity check if rewardAreaPart is known (generous 85 stud threshold for latency)
	if rewardAreaPart then
		local character = player.Character
		local rootPart = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if rootPart then
			local dist = (rootPart.Position - rewardAreaPart.Position).Magnitude
			if dist > 85 then
				return finishClaim({ success = false, message = "Too far from chest." })
			end
		end
	end

	-- 1. Check Group Requirement (Main Map Chest)
	if chestDef.RequireGroup and chestDef.GroupId then
		local groupId = chestDef.GroupId :: number
		local inGroup = false

		if player:GetAttribute("IsGroupMember") == true then
			inGroup = true
		else
			local success, _ = pcall(function()
				inGroup = player:GetRankInGroup(groupId) > 0 or player:IsInGroup(groupId)
			end)

			-- Live fallback using GroupService:GetGroupsAsync to bypass stale Player:IsInGroup cache
			if not inGroup then
				local gsSuccess, groups = pcall(function()
					return GroupService:GetGroupsAsync(player.UserId)
				end)
				if gsSuccess and typeof(groups) == "table" then
					for _, grp in ipairs(groups) do
						if grp.Id == groupId then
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
			return finishClaim({
				success = false,
				reason = "NOT_IN_GROUP",
				message = "Must be in group to claim daily chest.",
			})
		end
	end

	-- 2. Check Cooldown
	local now = os.time()
	local lastClaim = profile.CompletedObbyChests[chestDef.Id] or 0
	local timeRemaining = (lastClaim + chestDef.CooldownSeconds) - now

	if timeRemaining > 0 then
		print(`[ChestService] ⏳ {player.Name} on cooldown for '{chestDef.DisplayName}' ({timeRemaining}s remaining)`)
		return finishClaim({
			success = false,
			reason = "COOLDOWN",
			timeRemaining = timeRemaining,
			message = `{chestDef.DisplayName} is on cooldown! Available in {FormatUtil.formatTime(timeRemaining)}.`,
		})
	end

	-- 3. Award Multiplier-Scaled Gems
	local gemMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0
	if player.MembershipType == Enum.MembershipType.Premium then
		gemMult *= 2.0
	end
	local rewardGems = math.floor(chestDef.GemReward * gemMult)

	self._playerDataService:Mutate(player, function(p)
		p.Gems += rewardGems
		p.CompletedObbyChests[chestDef.Id] = now
	end)

	self.ChestClaimed:Fire(player, chestDef.Id, rewardGems)
	WorldRemotes.ChestClaimedEvent:FireClient(player, chestDef.Id, rewardGems)
	print(`[ChestService] 💎 {player.Name} successfully claimed '{chestDef.DisplayName}' (+{rewardGems} Gems, Mult={gemMult}x)`)

	return finishClaim({
		success = true,
		message = `+{FormatUtil.formatNumber(rewardGems)} Gems Claimed!`,
		gemReward = rewardGems,
	})
end

function ChestService:_handleHoopPassed(player: Player, hoop: Instance): ()
	if not hoop or not hoop:IsDescendantOf(Workspace) or isCharacterOrDescendant(hoop) then
		return
	end

	local character = player.Character
	if not character or not character:FindFirstChild("HumanoidRootPart") then
		return
	end

	local rootPart = character.HumanoidRootPart :: BasePart
	local hoopPos: Vector3
	if hoop:IsA("BasePart") then
		hoopPos = hoop.Position
	elseif hoop:IsA("Model") then
		hoopPos = hoop.PrimaryPart and hoop.PrimaryPart.Position or hoop:GetPivot().Position
	else
		return
	end

	local dist = (rootPart.Position - hoopPos).Magnitude
	-- Generous distance threshold (120 studs) to account for high-velocity ramp launches + network latency
	if dist > 120 then
		print(`[ChestService] Hoop claim rejected: distance too far ({string.format("%.1f", dist)} > 120 studs) for {player.Name}`)
		return
	end

	local playerHoops = self._hoopCooldowns[player]
	if not playerHoops then
		playerHoops = {}
		self._hoopCooldowns[player] = playerHoops
	end

	local hasFasterHoops = self._monetizationService and self._monetizationService:HasFasterHoops(player) or false
	local requiredCooldown = if hasFasterHoops then 2.5 else WorldConfig.HOOP_COOLDOWN_PER_PLAYER

	local now = os.clock()
	local lastPass = playerHoops[hoop] or 0
	if (now - lastPass) < requiredCooldown then
		return
	end
	playerHoops[hoop] = now

	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	local baseReward, _ = WorldConfig.getHoopBaseRewardAndTheme(hoop.Parent or hoop, hoop)
	local equipMults = self._equipmentService and self._equipmentService:GetMultipliers(player) or { ShoeMultiplier = 1.0, TrailMultiplier = 1.0, AuraMultiplier = 1.0 }
	local speedPassMult = self._monetizationService and self._monetizationService:GetSpeedMultiplier(player) or 1.0
	local speedGain = MultiplierUtil.calculateSpeedGain(baseReward, {
		Rebirths = profile.Rebirths,
		ShoeMultiplier = equipMults.ShoeMultiplier,
		TrailMultiplier = equipMults.TrailMultiplier,
		AuraMultiplier = equipMults.AuraMultiplier,
		GamepassMultiplier = speedPassMult,
	})

	self._playerDataService:Mutate(player, function(p)
		p.Speed += speedGain

		local hasUnlimitedLevels = self._monetizationService and self._monetizationService:HasUnlimitedLevels(player) or false
		local hasDoubleLevels = self._monetizationService and self._monetizationService:HasDoubleLevels(player) or false
		local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
		local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimitedLevels, hasDoubleLevels)
		if calculatedLevel > p.Level then
			p.Level = calculatedLevel
		end
	end)

	self.HoopPassed:Fire(player, hoop)
end

function ChestService:_setupCheckpoint(part: Instance): ()
	if not part:IsA("BasePart") then
		return
	end

	table.insert(
		self._connections,
		part.Touched:Connect(function(hit)
			local character = hit.Parent
			if not character then
				return
			end
			local player = Players:GetPlayerFromCharacter(character)
			if not player then
				return
			end

			local obbyId = part:GetAttribute("ObbyId") or "Obby_Default"
			local checkpointNum = part:GetAttribute("CheckpointIndex") or 1

			if not self._checkpoints[player] then
				self._checkpoints[player] = {}
			end

			local current = self._checkpoints[player][obbyId] or 0
			if checkpointNum > current then
				self._checkpoints[player][obbyId] = checkpointNum
			end
		end)
	)
end

function ChestService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._checkpoints)
	table.clear(self._hoopCooldowns)
	table.clear(self._touchDebounces)
	table.clear(self._registeredChests)
	self.ChestClaimed:Destroy()
	self.HoopPassed:Destroy()
end

return ChestService
