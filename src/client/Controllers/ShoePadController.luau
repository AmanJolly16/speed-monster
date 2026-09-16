--!strict
--[[
    ShoePadController.luau
    Client-side controller managing interactive Shoe Station floor pads on TreadMillIsland:
    - Scans Workspace.TreadMillIsland["FULL SHOE AREA"]["Shoe Areas"] for all 10 shoe models
    - Identifies ONLY the center pad part inside each model (the top/green pad part)
    - Dynamic 3-Tier Per-Player Color System:
      1. GOLDEN (255, 215, 0): Currently EQUIPPED shoe
      2. LIME GREEN (0, 255, 0): UNLOCKED & EQUIPPABLE shoe (Player has >= RequiredSpeed)
      3. RED (255, 50, 50): LOCKED shoe (Player has < RequiredSpeed)
      * Rendered strictly on the client so each player sees their own custom visual state on the shared map!
    - Spatial Proximity State Machine: Replaces noisy .Touched events with robust continuous geometric bounding box checks.
    - Speed Validation & Vibrant Gradient Pill Toast feedback
    - Re-syncs pad colors automatically whenever profile, speed, or equipment changes
]]

local CollectionService = game:GetService("CollectionService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local ShoeData = require(ReplicatedStorage.Shared.Config.ShoeData)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local EquipmentRemotes = require(ReplicatedStorage.Shared.Utility.Network.EquipmentRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local localPlayer = Players.LocalPlayer

type ShoeStation = {
	Model: Instance,
	Index: number,
	ShoeDef: ShoeData.ShoeDefinition,
	PadPart: BasePart,
}

local COLOR_GOLD = Color3.fromRGB(255, 215, 0) -- Golden (Currently Equipped)
local COLOR_LIME = Color3.fromRGB(0, 255, 0) -- Lime Green (Unlocked & Equippable)
local COLOR_RED = Color3.fromRGB(255, 50, 50) -- Red (Locked / Insufficient Speed)

local ShoePadController = {}
ShoePadController.__index = ShoePadController

function ShoePadController.new(dataController: any, monetizationController: any?)
	local self = setmetatable({}, ShoePadController)
	self._dataController = dataController
	self._monetizationController = monetizationController
	self._stations = {} :: { [number]: ShoeStation } -- [Index 1..10]
	self._connections = {} :: { RBXScriptConnection }
	self._currentOccupiedIndex = nil :: number? -- Station index the player is currently standing inside
	self._armed = true -- Arm flag: must step off before triggering next toggle

	self.ShoeToggled = Signal.new() :: Signal.Signal<string, string> -- (action, shoeId)

	return self
end

function ShoePadController:Init(): ()
	-- Listen for server equipment changes to update floor pad indicators
	EquipmentRemotes.EquipmentChanged.OnClientEvent:Connect(function(payload: any)
		if payload and payload.Type == "Shoe" then
			self:_refreshAllPadColors()
		end
	end)

	-- Listen for data profile updates and Speed stat progression
	if self._dataController then
		if self._dataController.SpeedChanged then
			self._dataController.SpeedChanged:Connect(function()
				self:_refreshAllPadColors()
			end)
		end
		if self._dataController.DataChanged then
			self._dataController.DataChanged:Connect(function()
				self:_refreshAllPadColors()
			end)
		end
		if self._dataController.ProfileLoaded then
			self._dataController.ProfileLoaded:Connect(function()
				self:_refreshAllPadColors()
			end)
		end
	end
end

function ShoePadController:Start(): ()
	self:_discoverAndSetupStations()

	table.insert(
		self._connections,
		Workspace.DescendantAdded:Connect(function(descendant)
			if descendant.Name == "Shoe Areas" or descendant.Name == "FULL SHOE AREA" or descendant.Name == "TreadMillIsland" then
				task.defer(function()
					self:_discoverAndSetupStations()
				end)
			end
		end)
	)

	-- Continuous spatial proximity state machine running on Heartbeat
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function()
			self:_updateSpatialProximity()
		end)
	)

	-- Initial color refresh once profile is ready
	task.spawn(function()
		task.wait(0.5)
		self:_refreshAllPadColors()
	end)
end

--[[
    Identifies the single center pad part among the parts in a Shoe Area model.
    Prioritizes: green initial color, top Y position (the button on top of the base), or name.
]]
local function findCenterPad(model: Instance): BasePart?
	local parts: { BasePart } = {}
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			table.insert(parts, desc)
		end
	end

	if #parts == 0 then
		return nil
	end
	if #parts == 1 then
		return parts[1]
	end

	-- 1. Check explicit pad name
	for _, part in parts do
		local name = string.lower(part.Name)
		if name == "pad" or name == "button" or name == "center" or name == "top" or name == "plate" then
			return part
		end
	end

	-- 2. Check green dominant initial color
	for _, part in parts do
		local g = part.Color.G
		local r = part.Color.R
		local b = part.Color.B
		if g > 0.45 and g > (r + 0.12) and g > (b + 0.12) then
			return part
		end
	end

	-- 3. Topmost part in Y (the center step/button on top of the base frame)
	local topPart = parts[1]
	for i = 2, #parts do
		if parts[i].Position.Y > topPart.Position.Y then
			topPart = parts[i]
		end
	end

	return topPart
end

--[[
    Discovers all 10 shoe area models and binds the center pad part.
]]
function ShoePadController:_discoverAndSetupStations(): ()
	local island = Workspace:FindFirstChild("TreadMillIsland", true) or Workspace:FindFirstChild("TreadmillIsland", true)
	if not island then
		return
	end

	local fullShoeArea = island:FindFirstChild("FULL SHOE AREA", true) or island:FindFirstChild("FullShoeArea", true)
	if not fullShoeArea then
		return
	end

	local shoeAreasFolder = fullShoeArea:FindFirstChild("Shoe Areas", true) or fullShoeArea:FindFirstChild("ShoeAreas", true)
	if not shoeAreasFolder then
		return
	end

	for _, child in shoeAreasFolder:GetChildren() do
		local shoeDef = ShoeData.getShoeByAreaName(child.Name)
		if shoeDef then
			local centerPad = findCenterPad(child)
			if centerPad then
				self._stations[shoeDef.Index] = {
					Model = child,
					Index = shoeDef.Index,
					ShoeDef = shoeDef,
					PadPart = centerPad,
				}
			end
		end
	end

	self:_refreshAllPadColors()
end

--[[
    Robust Geometric Spatial Proximity State Machine:
    Evaluates exact player root position against pad bounds every frame.
    Guarantees that moving inside a pad will NEVER accidentally unequip it.
]]
function ShoePadController:_updateSpatialProximity(): ()
	local character = localPlayer.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not character or not rootPart then
		self._currentOccupiedIndex = nil
		self._armed = true
		return
	end

	local insideIndex: number? = nil

	-- Test player against all 10 shoe pad 3D bounds
	for index, station in pairs(self._stations) do
		if station.PadPart and station.PadPart.Parent then
			local padPos = station.PadPart.Position
			local padSize = station.PadPart.Size

			local dx = math.abs(rootPart.Position.X - padPos.X)
			local dz = math.abs(rootPart.Position.Z - padPos.Z)
			local dy = rootPart.Position.Y - padPos.Y

			-- Inside bounding area
			local halfW = (padSize.X / 2) + 0.6
			local halfD = (padSize.Z / 2) + 0.6
			if dx <= halfW and dz <= halfD and dy >= -1.2 and dy <= 5.5 then
				insideIndex = index
				break
			end
		end
	end

	-- State Machine Transitions
	if insideIndex ~= nil then
		-- Player is inside pad `insideIndex`
		if self._currentOccupiedIndex ~= insideIndex and self._armed then
			-- Brand new pad entry!
			self._currentOccupiedIndex = insideIndex
			self._armed = false -- Disarm until fully stepped off

			local station = self._stations[insideIndex]
			if station then
				self:_triggerShoeAction(station.ShoeDef)
			end
		end
	else
		-- Player is outside all pads
		if self._currentOccupiedIndex ~= nil then
			local prevStation = self._stations[self._currentOccupiedIndex]
			if prevStation and prevStation.PadPart and prevStation.PadPart.Parent then
				local padPos = prevStation.PadPart.Position
				local padSize = prevStation.PadPart.Size
				local distXZ = Vector2.new(rootPart.Position.X - padPos.X, rootPart.Position.Z - padPos.Z).Magnitude
				local clearRadius = math.max(padSize.X, padSize.Z) * 0.5 + 2.0
				local dy = rootPart.Position.Y - padPos.Y

				-- Re-arm only once player has genuinely stepped away or jumped high
				if distXZ > clearRadius or dy > 6.0 or dy < -3.0 then
					self._currentOccupiedIndex = nil
					self._armed = true
				end
			else
				self._currentOccupiedIndex = nil
				self._armed = true
			end
		else
			self._armed = true
		end
	end
end

--[[
    Updates all 10 center pad colors based on per-player eligibility:
    - GOLDEN (255, 215, 0): Currently EQUIPPED shoe
    - LIME GREEN (0, 255, 0): UNLOCKED & EQUIPPABLE shoe (Player has >= RequiredSpeed)
    - RED (255, 50, 50): LOCKED shoe (Player has < RequiredSpeed)
]]
function ShoePadController:_refreshAllPadColors(): ()
	local profile = self._dataController:GetProfile()
	local equippedShoe = profile and profile.EquippedShoe or "Default"
	local currentSpeed = profile and profile.Speed or 0
	local ownedShoes = profile and profile.OwnedShoes or {}

	for _, station in pairs(self._stations) do
		local isEquipped = station.ShoeDef.Id == equippedShoe
		local isUnlocked = false
		if station.ShoeDef.IsRobux == true then
			isUnlocked = ownedShoes[station.ShoeDef.Id] == true
				or (station.ShoeDef.Id == "Shoe_3" and (ownedShoes["TurboStrider"] == true or ownedShoes["Shoe_3"] == true or (profile and profile.OwnedGamepasses and (profile.OwnedGamepasses["StarterPack"] == true or profile.OwnedGamepasses["1968013303"] == true))))
		else
			isUnlocked = currentSpeed >= station.ShoeDef.RequiredSpeed
		end

		local targetColor: Color3
		if isEquipped then
			targetColor = COLOR_GOLD
		elseif isUnlocked then
			targetColor = COLOR_LIME
		else
			targetColor = COLOR_RED
		end

		-- Smooth local client-only color transition on center pad part
		TweenService:Create(station.PadPart, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Color = targetColor,
		}):Play()
	end
end

--[[
    Executes the shoe equip / unequip action with Speed requirement validation.
]]
function ShoePadController:_triggerShoeAction(shoeDef: ShoeData.ShoeDefinition): ()
	local profile = self._dataController:GetProfile()
	if not profile then
		return
	end

	-- 1. Robux vs Speed requirement check
	if shoeDef.IsRobux == true then
		local isOwned = (profile.OwnedShoes and (profile.OwnedShoes[shoeDef.Id] == true or profile.OwnedShoes["Shoe_3"] == true or profile.OwnedShoes["TurboStrider"] == true))
			or (profile.OwnedGamepasses and (profile.OwnedGamepasses["StarterPack"] == true or profile.OwnedGamepasses["1968013303"] == true))
		if not isOwned then
			print(`[ShoePadController] 💎 Pad touched: {shoeDef.DisplayName} is Starter Pack VIP Robux shoe.`)
			SoundUtil.playSound("ClickOnUi", 0.4)

			-- Prompt Starter Pack Confirmation
			if self._monetizationController then
				self._monetizationController:PromptStarterPack("StarterPack")
			else
				pcall(function()
					MarketplaceService:PromptGamePassPurchase(localPlayer, 1968013303)
				end)
			end
			return
		end
	elseif profile.Speed < shoeDef.RequiredSpeed then
		print(`[ShoePadController] 🔒 Pad touched: {shoeDef.DisplayName} locked (requires {shoeDef.RequiredSpeed} Speed).`)
		SoundUtil.playSound("ClickOnUi", 0.4)
		return
	end

	print(`[ShoePadController] 👟 Step entry detected on '{shoeDef.DisplayName}'. Invoking server toggle...`)

	-- 2. Invoke server to equip/unequip
	task.spawn(function()
		local response = EquipmentRemotes.EquipShoe:InvokeServer(shoeDef.Id)
		if typeof(response) ~= "table" then
			return
		end

		if response.success == true then
			local isEquip = response.action == "equip"

			if isEquip then
				print(`[ShoePadController] ✅ Successfully equipped {shoeDef.DisplayName}!`)
			else
				print(`[ShoePadController] 🛑 Successfully unequipped {shoeDef.DisplayName}.`)
				SoundUtil.playSound("ClickOnUi", 0.2)
			end

			self:_refreshAllPadColors()
			self.ShoeToggled:Fire(response.action or "equip", shoeDef.Id)
		end
	end)
end

function ShoePadController:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._stations)
	self.ShoeToggled:Destroy()
end

return ShoePadController
