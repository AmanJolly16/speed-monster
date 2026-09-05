--!strict
--[[
    CollectibleService.luau
    Authoritative server service managing floating Speed and Gem Orbs.
    Dynamically populates and maintains an active pool of 50-60 glowing orbs
    across the "MAIN MAP" island using ground raycasting, weighted rarity tables,
    and server-validated touch claims.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local MultiplierUtil = require(ReplicatedStorage.Shared.Utility.MultiplierUtil)
local OrbConfig = require(ReplicatedStorage.Shared.Config.OrbConfig)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

type ActiveOrb = {
	Id: string,
	OrbDef: OrbConfig.OrbDefinition,
	Position: Vector3,
	Instance: Model | BasePart,
	IsAvailable: boolean,
}

local CollectibleService = {}
CollectibleService.__index = CollectibleService

function CollectibleService.new(playerDataService: any, equipmentService: any, monetizationService: any?)
	local self = setmetatable({}, CollectibleService)
	self._playerDataService = playerDataService
	self._equipmentService = equipmentService
	self._monetizationService = monetizationService
	self._activeOrbs = {} :: { [string]: ActiveOrb }
	self._activeCount = 0
	self._connections = {} :: { RBXScriptConnection }
	self._orbsFolder = nil :: Folder?
	self._activeFolder = nil :: Folder?
	self._mapBounds = nil :: { Min: Vector3, Max: Vector3 }?
	self._raycastParams = nil :: RaycastParams?

	self.CollectibleClaimed = Signal.new() :: Signal.Signal<Player, string, number> -- (player, type, amount)

	return self
end

function CollectibleService:Init(): ()
	-- 1. Locate Orbs storage folder in ReplicatedStorage
	local orbsFolder = ReplicatedStorage:FindFirstChild("Orbs") or ReplicatedStorage:FindFirstChild("orbs")
	if not orbsFolder then
		warn("[CollectibleService] ReplicatedStorage.Orbs folder not found. Waiting...")
		orbsFolder = ReplicatedStorage:WaitForChild("Orbs", 10) :: Folder?
	end
	self._orbsFolder = orbsFolder :: Folder?

	-- 2. Create ActiveOrbs container in Workspace
	local activeFolder = Workspace:FindFirstChild("ActiveOrbs") :: Folder?
	if not activeFolder then
		activeFolder = Instance.new("Folder")
		activeFolder.Name = "ActiveOrbs"
		activeFolder.Parent = Workspace
	end
	self._activeFolder = activeFolder

	-- 3. Remote handlers for collection
	WorldRemotes.ClaimCollectible.OnServerInvoke = function(player: Player, orbId: unknown)
		if typeof(orbId) ~= "string" then
			return { success = false, message = "Invalid orb ID." }
		end
		return self:ClaimOrb(player, orbId :: string)
	end

	WorldRemotes.ClaimCollectibleEvent.OnServerEvent:Connect(function(player: Player, orbId: unknown)
		if typeof(orbId) == "string" then
			self:ClaimOrb(player, orbId :: string)
		end
	end)
end

function CollectibleService:Start(): ()
	self:_computeMapBounds()

	-- Pre-populate initial orb pool
	self:_replenishPool(OrbConfig.TARGET_MAP_ORBS)

	-- Maintenance loop to keep map filled at target density (90-100 orbs)
	task.spawn(function()
		while true do
			task.wait(OrbConfig.SPAWN_INTERVAL)
			if self._activeCount < OrbConfig.TARGET_MAP_ORBS then
				local deficit = OrbConfig.TARGET_MAP_ORBS - self._activeCount
				self:_replenishPool(math.min(deficit, 10))
			end
		end
	end)
end

function CollectibleService:_computeMapBounds(): ()
	local mainMap = Workspace:FindFirstChild("MAIN MAP")
	local parts: { BasePart } = {}

	if mainMap then
		for _, desc in mainMap:GetDescendants() do
			if desc:IsA("BasePart") and desc.CanCollide then
				table.insert(parts, desc)
			end
		end
	end

	if #parts > 0 then
		local minX, minY, minZ = math.huge, math.huge, math.huge
		local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge

		for _, part in parts do
			local p = part.Position
			local s = part.Size * 0.5
			minX = math.min(minX, p.X - s.X)
			minY = math.min(minY, p.Y - s.Y)
			minZ = math.min(minZ, p.Z - s.Z)
			maxX = math.max(maxX, p.X + s.X)
			maxY = math.max(maxY, p.Y + s.Y)
			maxZ = math.max(maxZ, p.Z + s.Z)
		end

		self._mapBounds = {
			Min = Vector3.new(minX + 15, minY, minZ + 15),
			Max = Vector3.new(maxX - 15, maxY, maxZ - 15),
		}

		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { mainMap }
		self._raycastParams = params
		print(`[CollectibleService] Bounds initialized for 'MAIN MAP': ({minX}, {minZ}) to ({maxX}, {maxZ})`)
	else
		-- Fallback standard island radius
		self._mapBounds = {
			Min = Vector3.new(-250, 0, -250),
			Max = Vector3.new(250, 50, 250),
		}
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		if self._activeFolder then
			params.FilterDescendantsInstances = { self._activeFolder }
		end
		self._raycastParams = params
		print("[CollectibleService] Using fallback map bounds [-250, 250].")
	end
end

function CollectibleService:_findGroundPosition(): Vector3?
	if not self._mapBounds or not self._raycastParams then
		return nil
	end

	local bounds = self._mapBounds
	for _ = 1, 8 do
		local randX = bounds.Min.X + math.random() * (bounds.Max.X - bounds.Min.X)
		local randZ = bounds.Min.Z + math.random() * (bounds.Max.Z - bounds.Min.Z)
		local origin = Vector3.new(randX, OrbConfig.MAX_RAYCAST_HEIGHT, randZ)
		local direction = Vector3.new(0, -600, 0)

		local result = Workspace:Raycast(origin, direction, self._raycastParams)
		if result and result.Normal.Y > 0.5 and result.Position.Y > OrbConfig.MIN_GROUND_Y then
			local candidatePos = result.Position + Vector3.new(0, OrbConfig.ORB_FLOAT_HEIGHT, 0)

			-- Check separation from other active orbs
			local isClear = true
			for _, orb in self._activeOrbs do
				if (orb.Position - candidatePos).Magnitude < 6 then
					isClear = false
					break
				end
			end

			if isClear then
				return candidatePos
			end
		end
	end

	return nil
end

function CollectibleService:_replenishPool(count: number): ()
	for _ = 1, count do
		self:_spawnSingleOrb()
	end
end

local function findOrbTemplate(folder: Folder?, name: string): Instance?
	if not folder then
		return nil
	end
	local exact = folder:FindFirstChild(name)
	if exact then
		return exact
	end

	-- Check aliases (e.g. YellowOrb <-> GoldOrb <-> Yellow <-> Gold)
	if name == "YellowOrb" or name == "GoldOrb" then
		local fallback = folder:FindFirstChild("YellowOrb")
			or folder:FindFirstChild("GoldOrb")
			or folder:FindFirstChild("Yellow")
			or folder:FindFirstChild("Gold")
		if fallback then
			return fallback
		end
	end

	local clean = string.lower(string.gsub(name, "%s+", ""))
	for _, child in folder:GetChildren() do
		local childClean = string.lower(string.gsub(child.Name, "%s+", ""))
		if childClean == clean or string.find(childClean, clean, 1, true) or string.find(clean, childClean, 1, true) then
			return child
		end
	end
	return nil
end

function CollectibleService:_spawnSingleOrb(): ()
	local spawnPos = self:_findGroundPosition()
	if not spawnPos then
		return
	end

	local orbDef = OrbConfig.pickRandomOrb()
	local template = findOrbTemplate(self._orbsFolder, orbDef.ModelName)

	local orbInstance: Instance
	local primaryPart: BasePart

	if template and template:IsA("Model") then
		local clone = template:Clone()
		if not clone.PrimaryPart then
			local firstPart = clone:FindFirstChildWhichIsA("BasePart", true)
			if firstPart then
				clone.PrimaryPart = firstPart
			end
		end
		primaryPart = clone.PrimaryPart or clone:FindFirstChildWhichIsA("BasePart", true) :: BasePart
		orbInstance = clone
	elseif template and template:IsA("BasePart") then
		local clone = template:Clone()
		primaryPart = clone
		orbInstance = clone
	else
		-- Procedural fallback part if model not yet in ReplicatedStorage
		local part = Instance.new("Part")
		part.Shape = Enum.PartType.Ball
		part.Size = Vector3.new(2.5, 2.5, 2.5)
		part.Material = Enum.Material.SmoothPlastic
		part.Transparency = 0.15
		part.Color = orbDef.LightColor
		primaryPart = part
		orbInstance = part
	end

	if not primaryPart then
		return
	end

	local uniqueId = `Orb_{orbDef.Id}_{math.random(100000, 999999)}`

	-- Configure physics & collisions (preserve original materials on Studio models)
	for _, desc in orbInstance:GetDescendants() do
		if desc:IsA("BasePart") then
			desc.Anchored = true
			desc.CanCollide = false
			desc.CanTouch = true
			desc.CastShadow = false
		end
	end

	if orbInstance:IsA("BasePart") then
		orbInstance.Anchored = true
		orbInstance.CanCollide = false
		orbInstance.CanTouch = true
		orbInstance.CastShadow = false
	end

	-- Position the orb
	if orbInstance:IsA("Model") then
		orbInstance:PivotTo(CFrame.new(spawnPos))
	else
		primaryPart.CFrame = CFrame.new(spawnPos)
	end

	-- Attach soft glowing PointLight (soft ambient ground illumination without blinding glare)
	local light = primaryPart:FindFirstChildOfClass("PointLight")
	if not light then
		light = Instance.new("PointLight")
		light.Name = "OrbLight"
		light.Parent = primaryPart
	end
	light.Color = orbDef.LightColor
	light.Range = orbDef.LightRange
	light.Brightness = orbDef.LightBrightness
	light.Shadows = false

	-- Tags and attributes
	orbInstance.Name = uniqueId
	orbInstance:SetAttribute("OrbId", uniqueId)
	orbInstance:SetAttribute("OrbType", orbDef.Id)
	orbInstance:SetAttribute("RewardType", orbDef.Type)
	orbInstance:SetAttribute("BaseReward", orbDef.BaseReward)
	CollectionService:AddTag(orbInstance, "ActiveOrb")

	orbInstance.Parent = self._activeFolder

	self._activeOrbs[uniqueId] = {
		Id = uniqueId,
		OrbDef = orbDef,
		Position = spawnPos,
		Instance = orbInstance :: any,
		IsAvailable = true,
	}
	self._activeCount += 1
end

function CollectibleService:ClaimOrb(player: Player, orbId: string): { success: boolean, reward: number?, type: string? }
	local orb = self._activeOrbs[orbId]
	if not orb or not orb.IsAvailable then
		return { success = false }
	end

	local character = player.Character
	if not character then
		return { success = false }
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		return { success = false }
	end

	-- Speed- and latency-tolerant distance validation
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local currentSpeed = humanoid and humanoid.WalkSpeed or 50
	local maxAllowedDist = math.max(65, (currentSpeed * 1.2) + 30)

	local distance = (rootPart.Position - orb.Position).Magnitude
	if distance > maxAllowedDist then
		return { success = false }
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false }
	end

	-- Mark consumed
	orb.IsAvailable = false
	self._activeOrbs[orbId] = nil
	self._activeCount = math.max(0, self._activeCount - 1)

	local orbDef = orb.OrbDef
	local rewardAmount = orbDef.BaseReward

	if orbDef.Type == "Speed" then
		local equipMults = self._equipmentService and self._equipmentService:GetMultipliers(player)
			or { ShoeMultiplier = 1.0, TrailMultiplier = 1.0, AuraMultiplier = 1.0 }
		local speedPassMult = self._monetizationService and self._monetizationService:GetSpeedMultiplier(player) or 1.0
		rewardAmount = MultiplierUtil.calculateSpeedGain(orbDef.BaseReward, {
			Rebirths = profile.Rebirths,
			ShoeMultiplier = equipMults.ShoeMultiplier,
			TrailMultiplier = equipMults.TrailMultiplier,
			AuraMultiplier = equipMults.AuraMultiplier,
			GamepassMultiplier = speedPassMult,
		})

		self._playerDataService:Mutate(player, function(p)
			p.Speed += rewardAmount

			local hasUnlimitedLevels = self._monetizationService and self._monetizationService:HasUnlimitedLevels(player) or false
			local hasDoubleLevels = self._monetizationService and self._monetizationService:HasDoubleLevels(player) or false
			local maxLevel = MathUtil.calculateMaxLevel(p.Rebirths)
			local calculatedLevel = MathUtil.calculateLevelFromSpeed(p.Speed, maxLevel, hasUnlimitedLevels, hasDoubleLevels)
			if calculatedLevel > p.Level then
				p.Level = calculatedLevel
			end
		end)
	elseif orbDef.Type == "Gem" then
		local gemPassMult = self._monetizationService and self._monetizationService:GetGemsMultiplier(player) or 1.0
		rewardAmount = math.floor(orbDef.BaseReward * gemPassMult)

		self._playerDataService:Mutate(player, function(p)
			p.Gems += rewardAmount
		end)
	end

	-- Notify all clients of collection (for particle & sound fx)
	WorldRemotes.CollectibleCollected:FireAllClients(orbId, orb.Position, orbDef.Type, rewardAmount)
	self.CollectibleClaimed:Fire(player, orbDef.Type, rewardAmount)

	-- Destroy the collected instance
	if orb.Instance and orb.Instance.Parent then
		orb.Instance:Destroy()
	end

	return { success = true, reward = rewardAmount, type = orbDef.Type }
end

function CollectibleService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._activeOrbs)
	if self._activeFolder then
		self._activeFolder:ClearAllChildren()
	end
	self.CollectibleClaimed:Destroy()
end

return CollectibleService
