--!strict
--[[
    WorldService.luau
    Authoritative server service managing world teleports, portal validation,
    random spawn resolution, obby hazard/water fall detection, and checkpoint respawns.
]]

local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local PortalConfig = require(ReplicatedStorage.Shared.Config.PortalConfig)
local WorldConfig = require(ReplicatedStorage.Shared.Config.WorldConfig)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local PORTAL_TAG = "WorldPortal"

local WorldService = {}
WorldService.__index = WorldService

function WorldService.new(playerDataService: any)
	local self = setmetatable({}, WorldService)
	self._playerDataService = playerDataService
	self._connections = {} :: { RBXScriptConnection }
	self._teleportDebounce = {} :: { [Player]: number }
	self._playerActiveObby = {} :: { [Player]: string? } -- Tracks if player is currently in an active Obby
	self._hazardParts = {} :: { [BasePart]: boolean }

	self.PlayerTeleported = Signal.new() :: Signal.Signal<Player, string>

	return self
end

function WorldService:Init(): ()
	-- 1. Legacy World Teleport Remote
	WorldRemotes.TeleportWorld.OnServerInvoke = function(player: Player, worldId: unknown)
		if typeof(worldId) ~= "string" then
			return { success = false, message = "Invalid world ID." }
		end
		return self:TeleportPlayerToWorld(player, worldId :: string)
	end

	-- 2. Authoritative Portal Teleport Remote
	WorldRemotes.RequestPortalTeleport.OnServerInvoke = function(player: Player, routeIdOrTarget: unknown, optionalTargetPart: unknown)
		if typeof(routeIdOrTarget) ~= "string" then
			return { success = false, message = "Invalid portal request." }
		end
		return self:HandlePortalTeleportRequest(player, routeIdOrTarget :: string, if typeof(optionalTargetPart) == "string" then optionalTargetPart else nil)
	end

	-- 3. Tagged legacy portals
	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal(PORTAL_TAG):Connect(function(portal)
			self:_setupPortal(portal)
		end)
	)

	for _, portal in CollectionService:GetTagged(PORTAL_TAG) do
		self:_setupPortal(portal)
	end

	-- 4. Discover and tag hazard/water parts across Workspace
	self:_scanWorkspaceHazards()
	table.insert(
		self._connections,
		Workspace.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("BasePart") then
				if descendant.Material == Enum.Material.Water or PortalConfig.isHazardPart(descendant) then
					self._hazardParts[descendant] = true
				end
			end
		end)
	)

	-- 5. Configure player-to-player non-collision (CanCollide false between characters)
	pcall(function()
		PhysicsService:RegisterCollisionGroup("Players")
	end)
	pcall(function()
		PhysicsService:CollisionGroupSetCollidable("Players", "Players", false)
	end)
end

function WorldService:Start(): ()
	-- Player Added & Character tracking for Obby Respawns
	for _, player in ipairs(Players:GetPlayers()) do
		self:_setupPlayer(player)
	end

	table.insert(
		self._connections,
		Players.PlayerAdded:Connect(function(player)
			self:_setupPlayer(player)
		end)
	)

	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._teleportDebounce[player] = nil
			self._playerActiveObby[player] = nil
		end)
	)

	-- Periodic Obby Fall & Water Check (checks every 0.15s)
	task.spawn(function()
		while true do
			task.wait(0.15)
			self:_checkObbyFalls()
		end
	end)
end

function WorldService:_setupPlayer(player: Player): ()
	if player.Character then
		self:_setupCharacter(player, player.Character)
	end

	table.insert(
		self._connections,
		player.CharacterAdded:Connect(function(character)
			self:_setupCharacter(player, character)
		end)
	)
end

function WorldService:_setupCharacter(player: Player, character: Model): ()
	local activeObby = self._playerActiveObby[player]
	if activeObby and PortalConfig.isObbyZone(activeObby) then
		-- Player respawned while inside an Obby -> Safely position them upright at the Obby Entry
		task.defer(function()
			local entryCFrame = self:ResolveObbyEntryCFrame(activeObby)
			if entryCFrame and character and character.Parent then
				local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
				local hum = character:FindFirstChildOfClass("Humanoid")
				if root then
					if hum then
						hum.PlatformStand = false
						hum.Sit = false
						hum.AutoRotate = true
						hum:ChangeState(Enum.HumanoidStateType.Running)
					end
					root.AssemblyLinearVelocity = Vector3.zero
					root.AssemblyAngularVelocity = Vector3.zero
					character:PivotTo(entryCFrame)
					root.AssemblyLinearVelocity = Vector3.zero
					root.AssemblyAngularVelocity = Vector3.zero
					if hum then
						hum:ChangeState(Enum.HumanoidStateType.GettingUp)
					end
					print(`[WorldService] Respawned '{player.Name}' upright at Obby Entry for '{activeObby}'`)
				end
			end
		end)
	end

	-- Disable player-to-player physical collisions
	local function applyNoPlayerCollision(part: Instance)
		if part:IsA("BasePart") then
			pcall(function()
				part.CollisionGroup = "Players"
			end)
			if part.Name ~= "HumanoidRootPart" then
				part.CanCollide = false
			end
		end
	end

	for _, desc in character:GetDescendants() do
		applyNoPlayerCollision(desc)
	end
	table.insert(self._connections, character.DescendantAdded:Connect(applyNoPlayerCollision))

	local humanoid = character:WaitForChild("Humanoid", 5) :: Humanoid?
	if humanoid then
		-- Detect entering swimming state or stepping on water material
		humanoid.StateChanged:Connect(function(_oldState, newState)
			if newState == Enum.HumanoidStateType.Swimming then
				local activeObby = self._playerActiveObby[player]
				if activeObby and PortalConfig.isObbyZone(activeObby) then
					self:TeleportPlayerToObbyEntry(player, activeObby)
				end
			end
		end)

		humanoid:GetPropertyChangedSignal("FloorMaterial"):Connect(function()
			if humanoid.FloorMaterial == Enum.Material.Water then
				local activeObby = self._playerActiveObby[player]
				if activeObby and PortalConfig.isObbyZone(activeObby) then
					self:TeleportPlayerToObbyEntry(player, activeObby)
				end
			end
		end)

		humanoid.Died:Connect(function()
			print(`[WorldService] Player '{player.Name}' died. ActiveObby = {tostring(self._playerActiveObby[player])}`)
		end)
	end

	-- Touch detection on character parts (exclusively for falling into water in Obbies)
	for _, part in ipairs(character:GetChildren()) do
		if part:IsA("BasePart") then
			part.Touched:Connect(function(hit)
				if not hit then
					return
				end

				local hum = character:FindFirstChildOfClass("Humanoid")
				if not hum or hum.Health <= 0 then
					return
				end

				-- Only trigger if player is inside an Obby course and touches water
				local playerActiveObby = self._playerActiveObby[player]
				local isObbyContext = (playerActiveObby ~= nil and PortalConfig.isObbyZone(playerActiveObby))
					or PortalConfig.isObbyPart(hit)

				if isObbyContext then
					local isObbyWater = self._hazardParts[hit]
						or hit.Material == Enum.Material.Water
						or string.find(string.lower(hit.Name), "water")

					if isObbyWater then
						local activeZone = playerActiveObby
						if not activeZone or not PortalConfig.isObbyZone(activeZone) then
							if string.find(string.lower(hit:GetFullName()), "frost") then
								activeZone = "FROST_OBBY"
							else
								activeZone = "GRASS_COURSE_OBBY"
							end
						end
						self:TeleportPlayerToObbyEntry(player, activeZone)
					end
				end
			end)
		end
	end
end

--[[
    Instantly teleports a player back to the Obby Entry teleport point without killing them.
]]
function WorldService:TeleportPlayerToObbyEntry(player: Player, zoneId: string?): boolean
	local targetZone = zoneId
	if not targetZone or not PortalConfig.isObbyZone(targetZone) then
		targetZone = self._playerActiveObby[player]
	end
	if not targetZone or not PortalConfig.isObbyZone(targetZone) then
		local char = player.Character
		local root = char and char:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root then
			local frostEntry = self:ResolveObbyEntryCFrame("FROST_OBBY")
			local grassEntry = self:ResolveObbyEntryCFrame("GRASS_COURSE_OBBY")
			local distFrost = frostEntry and (root.Position - frostEntry.Position).Magnitude or math.huge
			local distGrass = grassEntry and (root.Position - grassEntry.Position).Magnitude or math.huge
			targetZone = if distFrost <= distGrass then "FROST_OBBY" else "GRASS_COURSE_OBBY"
		else
			targetZone = "FROST_OBBY"
		end
	end

	local now = os.clock()
	local lastTeleport = self._teleportDebounce[player] or 0
	if (now - lastTeleport) < 0.4 then
		return false
	end
	self._teleportDebounce[player] = now

	local character = player.Character
	if not character or not character.Parent then
		return false
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not rootPart or not humanoid or humanoid.Health <= 0 then
		return false
	end

	local entryCFrame = self:ResolveObbyEntryCFrame(targetZone)
	if not entryCFrame then
		return false
	end

	-- 1. Stabilize Humanoid Posture & Cancel swimming/ragdoll states
	humanoid.PlatformStand = false
	humanoid.Sit = false
	humanoid.AutoRotate = true
	humanoid:ChangeState(Enum.HumanoidStateType.Running)

	-- 2. Clear all linear & angular momentum
	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero

	-- 3. Instantly pivot character to Obby Entry
	character:PivotTo(entryCFrame)

	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero
	humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)

	-- 4. Update state tracking & notify client
	self._playerActiveObby[player] = targetZone
	WorldRemotes.PortalTeleportedEvent:FireClient(player, targetZone, entryCFrame)

	print(`[WorldService] 🌊 Teleported '{player.Name}' from obby water back to Entry '{targetZone}' at {tostring(entryCFrame.Position)}`)
	return true
end

--[[
    Periodic check for players in Obbies who fall into water or below the platform bounds.
]]
function WorldService:_checkObbyFalls(): ()
	for player, obbyZone in pairs(self._playerActiveObby) do
		if obbyZone and PortalConfig.isObbyZone(obbyZone) and player.Parent then
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")

			if root and humanoid and humanoid.Health > 0 then
				-- 1. Check if swimming or floor is water
				if humanoid:GetState() == Enum.HumanoidStateType.Swimming or humanoid.FloorMaterial == Enum.Material.Water then
					self:TeleportPlayerToObbyEntry(player, obbyZone)
					continue
				end

				-- 2. Check dynamic Y height relative to obby model
				local obbyDef = PortalConfig.getObby(obbyZone)
				local obbyName = obbyDef and obbyDef.DisplayName or "Obby"
				local obbyModel = Workspace:FindFirstChild(obbyName, true)
				local bottomY = -50
				if obbyModel and obbyModel:IsA("Model") then
					local cf, size = obbyModel:GetBoundingBox()
					bottomY = cf.Position.Y - (size.Y * 0.5)
				end

				if root.Position.Y < (bottomY + 10) then
					-- Player fell into the void/water in an obby -> Instantly teleport back to entry!
					self:TeleportPlayerToObbyEntry(player, obbyZone)
				end
			end
		end
	end
end

--[[
    Scans Workspace to identify and register Obby Water parts.
]]
function WorldService:_scanWorkspaceHazards(): ()
	for _, desc in ipairs(Workspace:GetDescendants()) do
		if desc:IsA("BasePart") then
			if PortalConfig.isObbyPart(desc) and (desc.Material == Enum.Material.Water or string.find(string.lower(desc.Name), "water")) then
				self._hazardParts[desc] = true
			end
		end
	end
end

--[[
    Authoritative handler for client portal teleport requests.
]]
function WorldService:HandlePortalTeleportRequest(
	player: Player,
	routeIdOrTarget: string,
	_optionalTargetPart: string?
): { success: boolean, message: string, targetZone: string? }
	local now = os.clock()
	local lastTeleport = self._teleportDebounce[player] or 0
	if (now - lastTeleport) < PortalConfig.DEFAULT_TELEPORT_DEBOUNCE_SECONDS then
		return { success = false, message = "Teleport on cooldown." }
	end
	self._teleportDebounce[player] = now

	local route = PortalConfig.getRoute(routeIdOrTarget)
	local targetZone = route and route.TargetZone or routeIdOrTarget
	local requiredRebirths = route and route.RequiredRebirths or 0

	-- Validate Rebirth requirement if configured
	if requiredRebirths > 0 and self._playerDataService then
		local profile = self._playerDataService:Get(player)
		if profile and profile.Rebirths < requiredRebirths then
			return {
				success = false,
				message = `Requires {requiredRebirths} Rebirths to enter! (You have {profile.Rebirths})`,
			}
		end
	end

	local character = player.Character
	if not character then
		return { success = false, message = "Character not spawned." }
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		return { success = false, message = "RootPart not found." }
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")

	-- Resolve target CFrame
	local targetCFrame: CFrame? = nil

	if route and route.PickRandomTarget and targetZone == "MAIN_MAP" then
		-- Treadmill return -> Random Main Map SpawnLocation
		targetCFrame = self:_resolveRandomMainMapSpawn()
	elseif route and route.TargetPartNames and #route.TargetPartNames > 0 then
		targetCFrame = self:_findTargetPartCFrame(route.TargetPartNames)
	end

	-- Target-specific map model fallback
	if not targetCFrame then
		if targetZone == "FROST_OBBY" then
			targetCFrame = self:_resolveObbyModelFallback("Frost Obby") or self:_resolveObbyModelFallback("FrostObby")
		elseif targetZone == "GRASS_COURSE_OBBY" then
			targetCFrame = self:_resolveObbyModelFallback("Grass Course Obby") or self:_resolveObbyModelFallback("GrassCourseObby")
		elseif targetZone == "TREADMILL_ISLAND" then
			targetCFrame = self:_resolveObbyModelFallback("Treadmill Island") or self:_resolveObbyModelFallback("TreadMillIsland") or self:_resolveObbyModelFallback("TreadmillIsland")
		elseif targetZone == "MAIN_MAP" then
			targetCFrame = self:_resolveRandomMainMapSpawn()
		end
	end

	-- Final default fallback
	if not targetCFrame then
		local worldDef = WorldConfig.getWorld(targetZone)
		if worldDef then
			targetCFrame = CFrame.new(worldDef.SpawnPosition)
		else
			targetCFrame = self:_resolveRandomMainMapSpawn() or CFrame.new(0, 10, 0)
		end
	end

	-- Authoritative Teleport with Upright Posture & Physics Stabilization
	if humanoid then
		humanoid.PlatformStand = false
		humanoid.Sit = false
		humanoid.AutoRotate = true
		humanoid:ChangeState(Enum.HumanoidStateType.Running)
	end

	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero
	character:PivotTo(targetCFrame)
	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero

	if humanoid then
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
	end

	-- Update active Obby state tracking
	if PortalConfig.isObbyZone(targetZone) then
		self._playerActiveObby[player] = targetZone
	else
		self._playerActiveObby[player] = nil
	end

	-- Replicate event to client
	WorldRemotes.PortalTeleportedEvent:FireClient(player, targetZone, targetCFrame)
	self.PlayerTeleported:Fire(player, targetZone)

	local displayName = route and route.DisplayName or targetZone
	print(`[WorldService] Teleported '{player.Name}' upright to '{displayName}' (Zone: {targetZone}) at {tostring(targetCFrame.Position)}`)

	return {
		success = true,
		message = `Teleported to {displayName}!`,
		targetZone = targetZone,
	}
end

--[[
    Finds all SpawnLocation instances inside MAIN MAP or Workspace and picks one at random.
]]
function WorldService:_resolveRandomMainMapSpawn(): CFrame?
	local spawns: { BasePart } = {}

	local mainMap = Workspace:FindFirstChild("MAIN MAP", true)
		or Workspace:FindFirstChild("MainMap", true)
		or Workspace:FindFirstChild("Main Map", true)
		or Workspace

	for _, desc in ipairs(mainMap:GetDescendants()) do
		if desc:IsA("SpawnLocation") or (desc:IsA("BasePart") and string.lower(desc.Name) == "spawnlocation") then
			table.insert(spawns, desc)
		end
	end

	if #spawns == 0 then
		for _, desc in ipairs(Workspace:GetDescendants()) do
			if desc:IsA("SpawnLocation") then
				table.insert(spawns, desc)
			end
		end
	end

	if #spawns > 0 then
		local chosen = spawns[math.random(1, #spawns)]
		local topY = chosen.Position.Y + (chosen.Size.Y * 0.5) + PortalConfig.TELEPORT_Y_CLEARANCE
		local _, yaw, _ = chosen.CFrame:ToEulerAnglesYXZ()
		return CFrame.new(chosen.Position.X, topY, chosen.Position.Z) * CFrame.Angles(0, yaw, 0)
	end

	return CFrame.new(0, 10, 0)
end

--[[
    Searches Workspace for an Instance (BasePart, Model, or Folder) matching candidate names
    and computes the safe upright arrival CFrame on top (+3.5 studs Y clearance, 0 pitch/roll tilt).
]]
function WorldService:_findTargetPartCFrame(candidateNames: { string }): CFrame?
	local foundInst: Instance? = nil

	-- 1. Exact match on clean name
	for _, name in ipairs(candidateNames) do
		local cleanTarget = string.lower(string.gsub(name, "%s+", ""))
		for _, desc in ipairs(Workspace:GetDescendants()) do
			local cleanDesc = string.lower(string.gsub(desc.Name, "%s+", ""))
			if cleanDesc == cleanTarget then
				foundInst = desc
				break
			end
		end
		if foundInst then
			break
		end
	end

	-- 2. Substring match fallback (if exact match not found)
	if not foundInst then
		for _, name in ipairs(candidateNames) do
			local cleanTarget = string.lower(string.gsub(name, "%s+", ""))
			for _, desc in ipairs(Workspace:GetDescendants()) do
				local cleanDesc = string.lower(string.gsub(desc.Name, "%s+", ""))
				if string.find(cleanDesc, cleanTarget, 1, true) then
					foundInst = desc
					break
				end
			end
			if foundInst then
				break
			end
		end
	end

	if foundInst then
		if foundInst:IsA("BasePart") then
			foundInst.CanCollide = false
			local topY = foundInst.Position.Y + (foundInst.Size.Y * 0.5) + PortalConfig.TELEPORT_Y_CLEARANCE
			local _, yaw, _ = foundInst.CFrame:ToEulerAnglesYXZ()
			return CFrame.new(foundInst.Position.X, topY, foundInst.Position.Z) * CFrame.Angles(0, yaw, 0)
		elseif foundInst:IsA("Model") then
			for _, child in ipairs(foundInst:GetDescendants()) do
				if child:IsA("BasePart") and string.find(string.lower(child.Name), "portal") then
					child.CanCollide = false
				end
			end
			if foundInst.PrimaryPart then
				local p = foundInst.PrimaryPart
				p.CanCollide = false
				local topY = p.Position.Y + (p.Size.Y * 0.5) + PortalConfig.TELEPORT_Y_CLEARANCE
				local _, yaw, _ = p.CFrame:ToEulerAnglesYXZ()
				return CFrame.new(p.Position.X, topY, p.Position.Z) * CFrame.Angles(0, yaw, 0)
			else
				local cf, size = foundInst:GetBoundingBox()
				local topY = cf.Position.Y + (size.Y * 0.5) + PortalConfig.TELEPORT_Y_CLEARANCE
				local _, yaw, _ = cf:ToEulerAnglesYXZ()
				return CFrame.new(cf.Position.X, topY, cf.Position.Z) * CFrame.Angles(0, yaw, 0)
			end
		elseif foundInst:IsA("Folder") then
			local firstPart = foundInst:FindFirstChildWhichIsA("BasePart", true)
			if firstPart then
				firstPart.CanCollide = false
				local topY = firstPart.Position.Y + (firstPart.Size.Y * 0.5) + PortalConfig.TELEPORT_Y_CLEARANCE
				local _, yaw, _ = firstPart.CFrame:ToEulerAnglesYXZ()
				return CFrame.new(firstPart.Position.X, topY, firstPart.Position.Z) * CFrame.Angles(0, yaw, 0)
			end
		end
	end

	return nil
end

--[[
    Fallback to locate top-level map model in Workspace if specific portal part was not found.
]]
function WorldService:_resolveObbyModelFallback(mapName: string): CFrame?
	local cleanTarget = string.lower(string.gsub(mapName, "%s+", ""))
	for _, child in ipairs(Workspace:GetChildren()) do
		local cleanName = string.lower(string.gsub(child.Name, "%s+", ""))
		if cleanName == cleanTarget and child:IsA("Model") then
			local cf, size = child:GetBoundingBox()
			local topY = cf.Position.Y + (size.Y * 0.5) + PortalConfig.TELEPORT_Y_CLEARANCE
			local _, yaw, _ = cf:ToEulerAnglesYXZ()
			return CFrame.new(cf.Position.X, topY, cf.Position.Z) * CFrame.Angles(0, yaw, 0)
		end
	end
	return nil
end

--[[
    Resolves the safe Entry CFrame for a specific Obby zone.
]]
function WorldService:ResolveObbyEntryCFrame(zoneId: string): CFrame?
	local obbyDef = PortalConfig.getObby(zoneId)
	if obbyDef then
		local cframe = self:_findTargetPartCFrame(obbyDef.EntryPartNames)
		if cframe then
			return cframe
		end
		return self:_resolveObbyModelFallback(obbyDef.DisplayName)
	end
	return nil
end

--[[
    Legacy world teleport method.
]]
function WorldService:TeleportPlayerToWorld(player: Player, worldId: string): { success: boolean, message: string }
	return self:HandlePortalTeleportRequest(player, worldId)
end

function WorldService:_setupPortal(portal: Instance): ()
	if not portal:IsA("BasePart") then
		return
	end

	table.insert(
		self._connections,
		portal.Touched:Connect(function(hit)
			local character = hit.Parent
			if not character then
				return
			end

			local player = Players:GetPlayerFromCharacter(character)
			if not player then
				return
			end

			local now = os.clock()
			local lastTeleport = self._teleportDebounce[player] or 0
			if (now - lastTeleport) < 2.0 then
				return
			end

			local targetWorld = portal:GetAttribute("TargetWorld")
			if typeof(targetWorld) == "string" then
				self:HandlePortalTeleportRequest(player, targetWorld)
			end
		end)
	)
end

function WorldService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._teleportDebounce)
	table.clear(self._playerActiveObby)
	table.clear(self._hazardParts)
	self.PlayerTeleported:Destroy()
end

return WorldService
