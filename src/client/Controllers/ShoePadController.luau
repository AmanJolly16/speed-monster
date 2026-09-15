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
	self._activeToastGui = nil :: GuiObject?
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
			self:_showColorfulToast({
				Tag = "💎 STARTER PACK EXCLUSIVE",
				Title = `{shoeDef.DisplayName} ({shoeDef.Multiplier}x Multiplier) - Unlocks in Starter Pack!`,
				Icon = "💎",
				GradientColor0 = Color3.fromRGB(240, 160, 0),
				GradientColor1 = Color3.fromRGB(255, 210, 40),
			})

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
		self:_showColorfulToast({
			Tag = "🔒 SHOE LOCKED",
			Title = `Requires {FormatUtil.formatNumber(shoeDef.RequiredSpeed)} Speed for {shoeDef.DisplayName}! (You have {FormatUtil.formatNumber(profile.Speed)})`,
			Icon = "🔒",
			GradientColor0 = Color3.fromRGB(225, 45, 65),
			GradientColor1 = Color3.fromRGB(255, 90, 110),
		})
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
				self:_showColorfulToast({
					Tag = "👟 SHOE UNEQUIPPED",
					Title = `Unequipped {shoeDef.DisplayName} (Reverted to Default).`,
					Icon = "👟",
					GradientColor0 = Color3.fromRGB(0, 130, 225),
					GradientColor1 = Color3.fromRGB(40, 185, 255),
				})
			end

			self:_refreshAllPadColors()
			self.ShoeToggled:Fire(response.action or "equip", shoeDef.Id)
		end
	end)
end

type ColorfulToastConfig = {
	Tag: string,
	Title: string,
	Icon: string,
	GradientColor0: Color3,
	GradientColor1: Color3,
}

--[[
    Displays a vibrant, colorful, game-styled gradient pill toast notification.
]]
function ShoePadController:_showColorfulToast(toast: ColorfulToastConfig): ()
	local playerGui = localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	local feedbackGui = playerGui:FindFirstChild("SpeedMonsterFeedbackGui") :: ScreenGui?
	if not feedbackGui then
		local newGui = Instance.new("ScreenGui")
		newGui.Name = "SpeedMonsterFeedbackGui"
		newGui.ResetOnSpawn = false
		newGui.DisplayOrder = 999
		newGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		newGui.IgnoreGuiInset = true
		newGui.Enabled = true
		newGui.Parent = playerGui
		feedbackGui = newGui
	end

	feedbackGui.Enabled = true

	-- Cleanup previous active toast
	if self._activeToastGui and self._activeToastGui.Parent then
		self._activeToastGui:Destroy()
		self._activeToastGui = nil
	end

	local card = Instance.new("Frame")
	card.Name = "ShoeToastCard"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.new(0.5, 0, 0.79, 0)
	card.Size = UDim2.new(0, 440, 0, 52)
	card.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	card.BackgroundTransparency = 0.0
	card.ZIndex = 250
	card.Parent = feedbackGui
	self._activeToastGui = card

	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, toast.GradientColor0),
		ColorSequenceKeypoint.new(1, toast.GradientColor1),
	})
	gradient.Rotation = 45
	gradient.Parent = card

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2.5
	stroke.Color = Color3.fromRGB(255, 255, 255)
	stroke.Transparency = 0.25
	stroke.Parent = card

	-- Left Translucent Icon Badge
	local iconBadge = Instance.new("Frame")
	iconBadge.Name = "IconBadge"
	iconBadge.Size = UDim2.new(0, 36, 0, 36)
	iconBadge.Position = UDim2.new(0, 8, 0.5, -18)
	iconBadge.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	iconBadge.BackgroundTransparency = 0.78
	iconBadge.ZIndex = 251
	iconBadge.Parent = card

	local iconCorner = Instance.new("UICorner")
	iconCorner.CornerRadius = UDim.new(1, 0)
	iconCorner.Parent = iconBadge

	local iconLabel = Instance.new("TextLabel")
	iconLabel.Size = UDim2.new(1, 0, 1, 0)
	iconLabel.BackgroundTransparency = 1
	iconLabel.Font = Enum.Font.FredokaOne
	iconLabel.TextScaled = true
	iconLabel.Text = toast.Icon
	iconLabel.ZIndex = 252
	iconLabel.Parent = iconBadge

	-- Text Container
	local textContainer = Instance.new("Frame")
	textContainer.Name = "TextContainer"
	textContainer.Position = UDim2.new(0, 52, 0, 5)
	textContainer.Size = UDim2.new(1, -60, 1, -10)
	textContainer.BackgroundTransparency = 1
	textContainer.ZIndex = 251
	textContainer.Parent = card

	-- Top Tag
	local tagLabel = Instance.new("TextLabel")
	tagLabel.Name = "TagLabel"
	tagLabel.Size = UDim2.new(1, 0, 0, 15)
	tagLabel.Position = UDim2.new(0, 0, 0, 0)
	tagLabel.BackgroundTransparency = 1
	tagLabel.Font = Enum.Font.FredokaOne
	tagLabel.TextSize = 11
	tagLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	tagLabel.TextTransparency = 0.05
	tagLabel.TextXAlignment = Enum.TextXAlignment.Left
	tagLabel.Text = string.upper(toast.Tag)
	tagLabel.ZIndex = 252
	tagLabel.Parent = textContainer

	-- Main Message
	local titleLabel = Instance.new("TextLabel")
	titleLabel.Name = "TitleLabel"
	titleLabel.Size = UDim2.new(1, 0, 0, 22)
	titleLabel.Position = UDim2.new(0, 0, 0, 16)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Enum.Font.FredokaOne
	titleLabel.TextSize = 15
	titleLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.Text = toast.Title
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.ZIndex = 252
	titleLabel.Parent = textContainer

	local textStroke = Instance.new("UIStroke")
	textStroke.Thickness = 1.8
	textStroke.Color = Color3.fromRGB(15, 20, 30)
	textStroke.Transparency = 0.65
	textStroke.Parent = titleLabel

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 0.3
	uiScale.Parent = card

	local popTween = TweenService:Create(uiScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1.0,
	})
	popTween:Play()

	task.delay(3.0, function()
		if card and card.Parent then
			local fadeTween = TweenService:Create(uiScale, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Scale = 0.05,
			})
			fadeTween:Play()
			fadeTween.Completed:Once(function()
				card:Destroy()
				if self._activeToastGui == card then
					self._activeToastGui = nil
				end
			end)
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
