--!strict
--[[
    ZoneController.luau
    Client controller managing dynamic map and island visibility (Zone Culling).
    Ensures the player only sees and renders the island they are currently on.
    Inactive maps are moved to a local ClientHiddenMaps storage folder on the client,
    completely eliminating background clutter, draw calls, and rendering overhead.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local ZoneConfig = require(ReplicatedStorage.Shared.Config.ZoneConfig)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local localPlayer = Players.LocalPlayer

local SPATIAL_PRIMARY_MAPS: { [string]: boolean } = {
	["main map"] = true,
	["mainmap"] = true,
	["treadmillisland"] = true,
	["grass course obby"] = true,
	["grasscourseobby"] = true,
	["frost obby"] = true,
	["frostobby"] = true,
	["desertracemap"] = true,
	["grasslandracemap"] = true,
	["magmaracemap"] = true,
}

type MapBounds = {
	Min: Vector3,
	Max: Vector3,
	Center: Vector3,
	Radius: number,
}

type RegisteredMap = {
	Model: Instance,
	ZoneId: string,
	Bounds: MapBounds?,
}

local ZoneController = {}
ZoneController.__index = ZoneController

function ZoneController.new(raceController: any?)
	local self = setmetatable({}, ZoneController)
	self._raceController = raceController
	self._currentZoneId = ZoneConfig.DEFAULT_ZONE_ID
	self._registeredMaps = {} :: { [string]: RegisteredMap }
	self._hiddenStorage = nil :: Folder?
	self._connections = {} :: { RBXScriptConnection }
	self._isCheckingPosition = true
	self._isRaceLocked = false

	self.ZoneChanged = Signal.new() :: Signal.Signal<string, string> -- (newZoneId, oldZoneId)

	return self
end

function ZoneController:Init(): ()
	print("[ZoneController] Initializing client Zone Controller (Map Culling Disabled: all maps stay visible in Workspace)...")

	-- If ClientHiddenMaps already exists from previous runs, restore all maps back to Workspace
	local existingHidden = ReplicatedStorage:FindFirstChild("ClientHiddenMaps")
	if existingHidden then
		for _, child in existingHidden:GetChildren() do
			child.Parent = Workspace
		end
		existingHidden:Destroy()
	end
	self._hiddenStorage = nil

	-- 1. Discover and register all existing maps in Workspace
	self:_scanWorkspaceMaps()

	-- 2. Listen for new maps added dynamically to Workspace
	table.insert(
		self._connections,
		Workspace.ChildAdded:Connect(function(child)
			self:_tryRegisterMap(child)
		end)
	)

	-- 3. Hook into RaceController lifecycle for zone tracking
	if self._raceController then
		self._raceController.CountdownStarted:Connect(function(_duration: number, mapName: string)
			self:_onRaceStarted(mapName)
		end)

		self._raceController.RaceStarted:Connect(function(_duration: number, mapName: string)
			self:_onRaceStarted(mapName)
		end)

		self._raceController.RaceEnded:Connect(function()
			self:_onRaceEnded()
		end)

		self._raceController.IdleCountdownStarted:Connect(function()
			self:_onRaceEnded()
		end)
	end
end

function ZoneController:Start(): ()
	print("[ZoneController] ZoneController started with all maps persistently visible.")

	-- Lightweight spatial loop (tracks which zone the player is standing on for audio/ambient state)
	task.spawn(function()
		while self._isCheckingPosition do
			task.wait(0.5)
			self:_checkPlayerZone()
		end
	end)
end

--[[
    Scans Workspace for any recognized map folders/models.
]]
function ZoneController:_scanWorkspaceMaps(): ()
	for _, child in Workspace:GetChildren() do
		self:_tryRegisterMap(child)
	end
end

--[[
    Attempts to match an instance to a known zone in ZoneConfig.
    All maps remain in Workspace at all times.
]]
function ZoneController:_tryRegisterMap(inst: Instance): ()
	if not inst:IsA("Model") and not inst:IsA("Folder") and not inst:IsA("BasePart") then
		return
	end

	local zone = ZoneConfig.getZoneForMapName(inst.Name)
	if not zone then
		return
	end

	-- Only compute spatial bounds for actual primary islands/tracks
	local isSpatialPrimary = SPATIAL_PRIMARY_MAPS[string.lower(inst.Name)] == true
	local bounds = if isSpatialPrimary then self:_computeBounds(inst) else nil

	if not self._registeredMaps[inst.Name] then
		self._registeredMaps[inst.Name] = {
			Model = inst,
			ZoneId = zone.Id,
			Bounds = bounds,
		}
		print(`[ZoneController] Registered map '{inst.Name}' -> Zone: {zone.Id} (All maps stay visible)`)
	else
		self._registeredMaps[inst.Name].Model = inst
		if bounds then
			self._registeredMaps[inst.Name].Bounds = bounds
		end
	end

	-- Ensure map is in Workspace
	if inst.Parent ~= Workspace then
		inst.Parent = Workspace
	end
end

--[[
    Computes the 3D bounding box, centroid center, and bounding radius of a map.
]]
function ZoneController:_computeBounds(inst: Instance): MapBounds?
	local minX, minY, minZ = math.huge, math.huge, math.huge
	local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
	local hasParts = false

	for _, desc in inst:GetDescendants() do
		if desc:IsA("BasePart") then
			hasParts = true
			local p = desc.Position
			local s = desc.Size * 0.5
			minX = math.min(minX, p.X - s.X)
			minY = math.min(minY, p.Y - s.Y)
			minZ = math.min(minZ, p.Z - s.Z)
			maxX = math.max(maxX, p.X + s.X)
			maxY = math.max(maxY, p.Y + s.Y)
			maxZ = math.max(maxZ, p.Z + s.Z)
		end
	end

	if not hasParts then
		return nil
	end

	local minV = Vector3.new(minX, minY, minZ)
	local maxV = Vector3.new(maxX, maxY, maxZ)
	local center = (minV + maxV) * 0.5
	local radius = (maxV - center).Magnitude

	return {
		Min = minV,
		Max = maxV,
		Center = center,
		Radius = radius,
	}
end

--[[
    Switches active zone state without reparenting or hiding any models.
]]
function ZoneController:SetActiveZone(zoneId: string): ()
	local oldZoneId = self._currentZoneId
	self._currentZoneId = zoneId

	-- Ensure all registered maps remain in Workspace
	for _, mapData in pairs(self._registeredMaps) do
		local inst = mapData.Model
		if inst.Parent ~= Workspace then
			inst.Parent = Workspace
		end
	end

	if oldZoneId ~= zoneId then
		print(`[ZoneController] Active Zone changed to: '{zoneId}' (All maps visible)`)
		self.ZoneChanged:Fire(zoneId, oldZoneId)
	end
end

--[[
    Spatial check running periodically to auto-detect which island the player is currently standing on.
]]
function ZoneController:_checkPlayerZone(): ()
	-- Do NOT run spatial zone switching while the player is in an active race!
	if self._isRaceLocked then
		return
	end

	if self._raceController and self._raceController:IsJoined() then
		local state = self._raceController:GetCurrentState()
		if state == "Countdown" or state == "ActiveRace" or state == "Podium" then
			return
		end
	end

	local character = localPlayer.Character
	if not character then
		return
	end

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end

	local pos = root.Position
	local detectedZoneId: string? = nil

	-- 1. Check if inside AABB bounds of any primary island (+35 studs padding)
	for _, data in pairs(self._registeredMaps) do
		local b = data.Bounds
		if b then
			local pad = 35
			if
				pos.X >= (b.Min.X - pad)
				and pos.X <= (b.Max.X + pad)
				and pos.Y >= (b.Min.Y - 60)
				and pos.Y <= (b.Max.Y + 150)
				and pos.Z >= (b.Min.Z - pad)
				and pos.Z <= (b.Max.Z + pad)
			then
				detectedZoneId = data.ZoneId
				break
			end
		end
	end

	-- 2. If not strictly inside AABB, check closest centroid within radius
	if not detectedZoneId then
		local closestDist = math.huge
		local closestZone: string? = nil
		for _, data in pairs(self._registeredMaps) do
			local b = data.Bounds
			if b then
				local dist = (pos - b.Center).Magnitude
				if dist < closestDist and dist <= (b.Radius + 60) then
					closestDist = dist
					closestZone = data.ZoneId
				end
			end
		end
		detectedZoneId = closestZone
	end

	-- 3. If detected a valid zone different from current, switch immediately
	if detectedZoneId and detectedZoneId ~= self._currentZoneId then
		self:SetActiveZone(detectedZoneId)
	end
end

--[[
    Race Lifecycle: Called when countdown or active race starts.
]]
function ZoneController:_onRaceStarted(mapName: string): ()
	-- Only lock and switch map if the player joined the race!
	if self._raceController and not self._raceController:IsJoined() then
		print(`[ZoneController] Player not joined in race '{mapName}'. Remaining on current map.`)
		return
	end

	local zone = ZoneConfig.getZoneForMapName(mapName)
	if zone then
		self._isRaceLocked = true
		print(`[ZoneController] Race started for '{mapName}' -> Locking & Activating zone '{zone.Id}'`)
		self:SetActiveZone(zone.Id)
	else
		-- Try directly matching race map names
		for _, z in pairs(ZoneConfig.ZONES) do
			if z.IsRaceMap and string.find(string.lower(z.DisplayName), string.lower(mapName)) then
				self._isRaceLocked = true
				self:SetActiveZone(z.Id)
				return
			end
		end
	end
end

--[[
    Race Lifecycle: Called when race ends or returns to hub.
]]
function ZoneController:_onRaceEnded(): ()
	self._isRaceLocked = false
	local currentDef = ZoneConfig.ZONES[self._currentZoneId]
	if currentDef and currentDef.IsRaceMap then
		print("[ZoneController] Race ended -> Restoring Main Map")
		self:SetActiveZone("MAIN_MAP")
	end
end

function ZoneController:GetCurrentZoneId(): string
	return self._currentZoneId
end

function ZoneController:Destroy(): ()
	self._isCheckingPosition = false
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)

	-- Restore all hidden maps back to Workspace on cleanup
	if self._hiddenStorage then
		for _, child in self._hiddenStorage:GetChildren() do
			child.Parent = Workspace
		end
		self._hiddenStorage:Destroy()
	end
end

return ZoneController
