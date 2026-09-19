--!strict
--[[
    RampAndHoopController.luau
    Handles physical Speed Ramps (sustained LinearVelocity launch propulsion)
    and Aerial Hoops (swept-trajectory proximity + touch collection, Stepped Motor6D 360°
    front flip acrobatic somersaults, PlayerGui BillboardGui color-matched live 5:00 ms
    countdown timers visible only in close proximity, and 5-second cooldowns).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local MultiplierUtil = require(ReplicatedStorage.Shared.Utility.MultiplierUtil)
local ShoeData = require(ReplicatedStorage.Shared.Config.ShoeData)
local TrailData = require(ReplicatedStorage.Shared.Config.TrailData)
local AuraData = require(ReplicatedStorage.Shared.Config.AuraData)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local WorldConfig = require(ReplicatedStorage.Shared.Config.WorldConfig)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local localPlayer = Players.LocalPlayer

local RAMP_TAGS = { "SpeedRamp", "Ramp" }
local HOOP_TAGS = { "AerialHoop", "Hoop" }

type HoopData = {
	center: Vector3,
	radius: number,
	primaryPart: BasePart,
	model: Instance,
	color: Color3,
}

type RampData = {
	part: BasePart,
	cframe: CFrame,
	size: Vector3,
	radius: number,
}

local RampAndHoopController = {}
RampAndHoopController.__index = RampAndHoopController

local function distanceToSegment(point: Vector3, segA: Vector3, segB: Vector3): number
	local ab = segB - segA
	local abLenSq = ab.X * ab.X + ab.Y * ab.Y + ab.Z * ab.Z
	if abLenSq < 0.0001 then
		return (point - segA).Magnitude
	end
	local ap = point - segA
	local t = math.clamp((ap.X * ab.X + ap.Y * ab.Y + ap.Z * ab.Z) / abLenSq, 0, 1)
	local closest = segA + (ab * t)
	return (point - closest).Magnitude
end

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

local function isPotentialRamp(name: string): boolean
	return string.find(name, "ramp") ~= nil or string.find(name, "speedramp") ~= nil
end

local function isPotentialHoop(name: string): boolean
	if string.find(name, "aerialhoop") or string.find(name, "aerial_hoop") then
		return true
	end
	if string.find(name, "hoop") then
		return true
	end
	-- For ring/torus, avoid partial substring matching on English words (e.g. spring, string, during, earring)
	if name == "ring" or name:match("^ring[%s_%-]?%d*$") or name:match("[%s_%-]ring[%s_%-]?%d*$") or name:match("aerial_ring") or name:match("speedring") or name:match("speed_ring") then
		return true
	end
	if name == "torus" or name:match("^torus[%s_%-]?%d*$") or name:match("[%s_%-]torus[%s_%-]?%d*$") then
		return true
	end
	return false
end

local function extractHoopColor(inst: Instance, primaryPart: BasePart?): Color3
	local _, themeColor = WorldConfig.getHoopBaseRewardAndTheme(inst, primaryPart)
	return themeColor
end

local function getRampLaunchDirection(rampPart: BasePart): Vector3
	-- 1. If part is not a WedgePart, check if its parent model has a WedgePart
	local wedgePart: BasePart? = nil
	if rampPart:IsA("WedgePart") then
		wedgePart = rampPart
	elseif rampPart.Parent and rampPart.Parent:IsA("Model") then
		wedgePart = rampPart.Parent:FindFirstChildWhichIsA("WedgePart", true)
	end

	local targetPart = wedgePart or rampPart

	if targetPart:IsA("WedgePart") then
		-- In local space for a standard Roblox WedgePart:
		-- Bottom-front edge center: (0, -Y/2, -Z/2)
		-- Top-back edge center: (0, Y/2, Z/2)
		local pLow = targetPart.CFrame:PointToWorldSpace(Vector3.new(0, -targetPart.Size.Y * 0.5, -targetPart.Size.Z * 0.5))
		local pHigh = targetPart.CFrame:PointToWorldSpace(Vector3.new(0, targetPart.Size.Y * 0.5, targetPart.Size.Z * 0.5))

		local slopeVec: Vector3
		if pHigh.Y >= pLow.Y then
			slopeVec = pHigh - pLow
		else
			slopeVec = pLow - pHigh
		end

		local horizontal = Vector3.new(slopeVec.X, 0, slopeVec.Z)
		if horizontal.Magnitude > 0.001 then
			return horizontal.Unit
		end
	else
		-- For a tilted Part or MeshPart, determine the axis with the highest elevation difference
		local size = targetPart.Size
		local pZ1 = targetPart.CFrame:PointToWorldSpace(Vector3.new(0, 0, -size.Z * 0.5))
		local pZ2 = targetPart.CFrame:PointToWorldSpace(Vector3.new(0, 0, size.Z * 0.5))
		local deltaZ = math.abs(pZ2.Y - pZ1.Y)

		local pX1 = targetPart.CFrame:PointToWorldSpace(Vector3.new(-size.X * 0.5, 0, 0))
		local pX2 = targetPart.CFrame:PointToWorldSpace(Vector3.new(size.X * 0.5, 0, 0))
		local deltaX = math.abs(pX2.Y - pX1.Y)

		local pY1 = targetPart.CFrame:PointToWorldSpace(Vector3.new(0, -size.Y * 0.5, 0))
		local pY2 = targetPart.CFrame:PointToWorldSpace(Vector3.new(0, size.Y * 0.5, 0))
		local deltaY = math.abs(pY2.Y - pY1.Y)

		local slopeVec: Vector3
		if deltaZ >= deltaX and deltaZ >= deltaY and deltaZ > 0.3 then
			slopeVec = (pZ2.Y >= pZ1.Y) and (pZ2 - pZ1) or (pZ1 - pZ2)
		elseif deltaX >= deltaY and deltaX > 0.3 then
			slopeVec = (pX2.Y >= pX1.Y) and (pX2 - pX1) or (pX1 - pX2)
		elseif deltaY > 0.3 then
			slopeVec = (pY2.Y >= pY1.Y) and (pY2 - pY1) or (pY1 - pY2)
		else
			slopeVec = -targetPart.CFrame.LookVector
		end

		local horizontal = Vector3.new(slopeVec.X, 0, slopeVec.Z)
		if horizontal.Magnitude > 0.001 then
			return horizontal.Unit
		end
	end

	-- Ultimate fallback: -LookVector or LookVector
	local fallback = Vector3.new(-targetPart.CFrame.LookVector.X, 0, -targetPart.CFrame.LookVector.Z)
	if fallback.Magnitude > 0.001 then
		return fallback.Unit
	end

	return Vector3.new(0, 0, 1)
end

function RampAndHoopController.new(dataController: any?, monetizationController: any?)
	local self = setmetatable({}, RampAndHoopController)
	self._dataController = dataController
	self._monetizationController = monetizationController
	self._connections = {} :: { RBXScriptConnection }
	self._lastJumpTime = 0
	self._rampDebounce = 0
	self._hoopDebounces = {} :: { [Instance]: number }
	self._registeredRamps = {} :: { [Instance]: boolean }
	self._registeredHoops = {} :: { [Instance]: boolean }
	self._rampRegistry = {} :: { [BasePart]: RampData }
	self._hoopRegistry = {} :: { [Instance]: HoopData }
	self._hoopBillboards = {} :: { [Instance]: BillboardGui }
	self._lastRootPos = nil :: Vector3?
	self._isFlipping = false

	-- Screen edge vignette glow on hoop collection
	self._screenGlowGui = nil :: ScreenGui?
	self._glowCanvasGroup = nil :: CanvasGroup?
	self._glowEdgeFrames = {} :: { Frame }
	self._glowStroke = nil :: UIStroke?
	self._glowThread = nil :: thread?

	self.RampLaunched = Signal.new() :: Signal.Signal<boolean> -- (isSuperBoost)
	self.HoopPassed = Signal.new() :: Signal.Signal<BasePart>

	return self
end

function RampAndHoopController:Init(): ()
	-- Track jump timing for super-boost jumps off the ramp lip
	table.insert(
		self._connections,
		UserInputService.JumpRequest:Connect(function()
			self._lastJumpTime = os.clock()
		end)
	)

	-- Re-check/refresh hoop billboards on character respawn
	table.insert(
		self._connections,
		localPlayer.CharacterAdded:Connect(function()
			task.defer(function()
				self:_refreshAllHoopBillboards()
			end)
		end)
	)

	-- Tag-based registration
	for _, tag in ipairs(RAMP_TAGS) do
		table.insert(
			self._connections,
			CollectionService:GetInstanceAddedSignal(tag):Connect(function(ramp)
				self:_handleTaggedInstance(ramp, "Ramp")
			end)
		)
		for _, ramp in CollectionService:GetTagged(tag) do
			self:_handleTaggedInstance(ramp, "Ramp")
		end
	end

	for _, tag in ipairs(HOOP_TAGS) do
		table.insert(
			self._connections,
			CollectionService:GetInstanceAddedSignal(tag):Connect(function(hoop)
				self:_handleTaggedInstance(hoop, "Hoop")
			end)
		)
		for _, hoop in CollectionService:GetTagged(tag) do
			self:_handleTaggedInstance(hoop, "Hoop")
		end
	end

	-- Auto-discovery by name in Workspace & "MAIN MAP"
	self:_scanWorkspaceForRampsAndHoops()

	table.insert(
		self._connections,
		Workspace.DescendantAdded:Connect(function(descendant)
			self:_checkInstanceForRampOrHoop(descendant)
		end)
	)

	-- High-speed continuous swept trajectory flight check
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function()
			self:_onHeartbeat()
		end)
	)
end

function RampAndHoopController:Start(): ()
	self:_refreshAllHoopBillboards()
end

function RampAndHoopController:_handleTaggedInstance(inst: Instance, category: "Ramp" | "Hoop"): ()
	if isCharacterOrDescendant(inst) then
		return
	end

	if category == "Ramp" then
		if inst:IsA("BasePart") then
			self:_setupRamp(inst)
		elseif inst:IsA("Model") or inst:IsA("Folder") then
			for _, desc in inst:GetDescendants() do
				if desc:IsA("BasePart") and not isCharacterOrDescendant(desc) then
					self:_setupRamp(desc)
				end
			end
		end
	else
		self:_setupHoop(inst)
	end
end

function RampAndHoopController:_scanWorkspaceForRampsAndHoops(): ()
	for _, desc in Workspace:GetDescendants() do
		self:_checkInstanceForRampOrHoop(desc)
	end
end

function RampAndHoopController:_checkInstanceForRampOrHoop(inst: Instance): ()
	if isCharacterOrDescendant(inst) then
		return
	end

	if inst:IsA("Model") then
		local name = string.lower(inst.Name)
		if isPotentialRamp(name) then
			for _, desc in inst:GetDescendants() do
				if desc:IsA("BasePart") and not isCharacterOrDescendant(desc) then
					self:_setupRamp(desc)
				end
			end
		elseif isPotentialHoop(name) then
			self:_setupHoop(inst)
		end
	elseif inst:IsA("Folder") then
		local name = string.lower(inst.Name)
		if isPotentialRamp(name) then
			for _, desc in inst:GetDescendants() do
				if desc:IsA("BasePart") and not isCharacterOrDescendant(desc) then
					self:_setupRamp(desc)
				end
			end
		elseif isPotentialHoop(name) then
			for _, child in inst:GetChildren() do
				if (child:IsA("Model") or child:IsA("BasePart")) and not isCharacterOrDescendant(child) then
					self:_setupHoop(child)
				end
			end
		end
	elseif inst:IsA("BasePart") then
		local parent = inst.Parent
		if parent and parent:IsA("Model") and not isCharacterOrDescendant(parent) then
			local parentName = string.lower(parent.Name)
			if isPotentialHoop(parentName) then
				self:_setupHoop(parent)
				return
			elseif isPotentialRamp(parentName) then
				self:_setupRamp(inst)
				return
			end
		end

		local name = string.lower(inst.Name)
		if isPotentialRamp(name) then
			self:_setupRamp(inst)
		elseif isPotentialHoop(name) then
			self:_setupHoop(inst)
		end
	end
end

function RampAndHoopController:_setupRamp(ramp: Instance): ()
	if isCharacterOrDescendant(ramp) then
		return
	end
	if not ramp:IsA("BasePart") or self._registeredRamps[ramp] then
		return
	end
	self._registeredRamps[ramp] = true

	local maxDim = math.max(ramp.Size.X, ramp.Size.Y, ramp.Size.Z)
	self._rampRegistry[ramp] = {
		part = ramp,
		cframe = ramp.CFrame,
		size = ramp.Size,
		radius = maxDim * 0.75 + 8,
	}

	table.insert(
		self._connections,
		ramp.Touched:Connect(function(hit)
			local character = hit:FindFirstAncestorOfClass("Model")
			if character ~= localPlayer.Character then
				return
			end

			local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if not rootPart or not humanoid then
				return
			end

			self:_triggerRampLaunch(ramp, rootPart, humanoid)
		end)
	)
end

function RampAndHoopController:_triggerRampLaunch(ramp: BasePart, rootPart: BasePart, humanoid: Humanoid): ()
	local now = os.clock()
	if (now - self._rampDebounce) < 0.35 then
		return
	end
	self._rampDebounce = now

	local isSuperBoost = (now - self._lastJumpTime) <= 0.45
	local multiplier = isSuperBoost and WorldConfig.RAMP_SUPER_BOOST_MULTIPLIER or 1.0

	-- Determine launch direction strictly from ramp wedge incline direction (where the ramp wedge goes up)
	local forwardDir = getRampLaunchDirection(ramp)

	-- Calculate launch speed preserving high-speed player momentum while scaling boost
	local currentSpeed = rootPart.AssemblyLinearVelocity.Magnitude
	local baseLaunchSpeed = math.max(135, currentSpeed * 1.05)
	local launchSpeed = baseLaunchSpeed * multiplier
	local upwardSpeed = math.clamp(56 * multiplier + (currentSpeed * 0.05), 56, 120)
	local launchVector = (forwardDir * launchSpeed) + Vector3.new(0, upwardSpeed, 0)

	-- Orient character to face ramp launch direction and cancel sideways momentum
	rootPart.CFrame = CFrame.lookAt(rootPart.Position, rootPart.Position + forwardDir)
	rootPart.AssemblyLinearVelocity = launchVector

	-- Attach sustained LinearVelocity with infinite MaxForce so friction/inertia does not alter the path
	local attach = rootPart:FindFirstChild("RampLaunchAttachment") :: Attachment?
	if not attach then
		attach = Instance.new("Attachment")
		attach.Name = "RampLaunchAttachment"
		attach.Parent = rootPart
	end

	local linVel = rootPart:FindFirstChild("RampLinearVelocity") :: LinearVelocity?
	if not linVel then
		linVel = Instance.new("LinearVelocity")
		linVel.Name = "RampLinearVelocity"
		linVel.Attachment0 = attach
		linVel.MaxForce = 100000000
		linVel.RelativeTo = Enum.ActuatorRelativeTo.World
		linVel.Parent = rootPart
	end
	linVel.MaxForce = 100000000
	linVel.VectorVelocity = launchVector

	humanoid:ChangeState(Enum.HumanoidStateType.Freefall)

	-- Sustained propulsion lasts for 0.55s to ensure clean launch off lip
	task.delay(0.55, function()
		if linVel and linVel.Parent then
			linVel:Destroy()
		end
	end)

	-- Give temporary jump lift boost
	task.spawn(function()
		local origJump = humanoid.JumpHeight
		humanoid.JumpHeight = math.min(origJump + 35, 140)
		task.wait(WorldConfig.RAMP_JUMP_BOOST_DURATION)
		if humanoid and humanoid.Parent then
			humanoid.JumpHeight = origJump
		end
	end)

	-- Play RampSound from SoundService (exact name in SoundService)
	SoundUtil.playSound("RampSound")

	self.RampLaunched:Fire(isSuperBoost)
	WorldRemotes.RampLaunched:FireServer(isSuperBoost)
end

function RampAndHoopController:_setupHoop(inst: Instance): ()
	if isCharacterOrDescendant(inst) then
		return
	end
	if self._registeredHoops[inst] then
		return
	end
	self._registeredHoops[inst] = true

	local center: Vector3
	local primaryPart: BasePart?
	local radius = 8.5

	if inst:IsA("Model") then
		local cf, size = inst:GetBoundingBox()
		center = cf.Position
		primaryPart = inst.PrimaryPart or inst:FindFirstChildWhichIsA("BasePart")
		radius = math.max(size.X, size.Y) * 0.5
		if radius < 6 then
			radius = 8.5
		end

		for _, part in inst:GetDescendants() do
			if part:IsA("BasePart") then
				table.insert(
					self._connections,
					part.Touched:Connect(function(hit)
						self:_handleHoopHit(inst, primaryPart or part, hit)
					end)
				)
			end
		end
	elseif inst:IsA("BasePart") then
		center = inst.Position
		primaryPart = inst
		radius = math.max(inst.Size.X, inst.Size.Y) * 0.5
		if radius < 6 then
			radius = 8.5
		end

		table.insert(
			self._connections,
			inst.Touched:Connect(function(hit)
				self:_handleHoopHit(inst, inst, hit)
			end)
		)
	else
		return
	end

	if primaryPart then
		local color = extractHoopColor(inst, primaryPart)
		self._hoopRegistry[inst] = {
			center = center,
			radius = radius,
			primaryPart = primaryPart,
			model = inst,
			color = color,
		}

		-- Setup center BillboardGui countdown timer inside PlayerGui
		self:_setupHoopBillboard(inst, primaryPart, color)
	end
end

local function getHoopRewardInfo(inst: Instance, primaryPart: BasePart?): (number, Color3, string)
	local baseReward, themeColor = WorldConfig.getHoopBaseRewardAndTheme(inst, primaryPart)
	return baseReward, themeColor, `+{FormatUtil.formatNumber(baseReward)} Speed`
end

function RampAndHoopController:_setupHoopBillboard(inst: Instance, primaryPart: BasePart, _color: Color3?): BillboardGui?
	local cached = self._hoopBillboards[inst]
	if cached and cached.Parent then
		return cached
	end

	local _, hoopColor, readyText = getHoopRewardInfo(inst, primaryPart)
	local hoopData = self._hoopRegistry[inst]
	local radius = hoopData and hoopData.radius or 12

	local bbWidth = math.clamp(radius * 1.8, 20.0, 36.0)
	local bbHeight = math.clamp(radius * 0.6, 6.5, 12.0)

	-- 1. Check if there is already a BillboardGui inside primaryPart or inst (e.g. from Studio or previous creation)
	local existingBillboard = primaryPart:FindFirstChildWhichIsA("BillboardGui")
		or (inst:IsA("Model") and inst:FindFirstChildWhichIsA("BillboardGui", true))
		or (primaryPart.Parent and primaryPart.Parent:FindFirstChildWhichIsA("BillboardGui"))

	local billboard = existingBillboard
	if not billboard then
		billboard = Instance.new("BillboardGui")
		billboard.Name = `HoopBillboard_{inst.Name}`
		billboard.Size = UDim2.new(bbWidth, 0, bbHeight, 0)
		billboard.AlwaysOnTop = true
		billboard.MaxDistance = 250
		billboard.LightInfluence = 0
		billboard.Enabled = true
		billboard.Parent = primaryPart -- Parented directly to the 3D hoop part in Workspace!
	else
		billboard.Enabled = true
		billboard.AlwaysOnTop = true
		billboard.MaxDistance = 250
		billboard.LightInfluence = 0
		billboard.Size = UDim2.new(bbWidth, 0, bbHeight, 0)
		if billboard.Parent ~= primaryPart and not billboard:IsDescendantOf(inst) then
			billboard.Parent = primaryPart
		end
	end

	billboard.Adornee = primaryPart

	-- Find or create TimerLabel
	local label = billboard:FindFirstChild("TimerLabel") :: TextLabel?
		or billboard:FindFirstChildWhichIsA("TextLabel", true)

	if not label then
		label = Instance.new("TextLabel")
		label.Name = "TimerLabel"
		label.Size = UDim2.new(1, 0, 1, 0)
		label.BackgroundTransparency = 1
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.TextColor3 = hoopColor
		label.Text = readyText

		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 3.5
		stroke.Color = Color3.fromRGB(10, 10, 15)
		stroke.Parent = label

		label.Parent = billboard
	else
		label.Text = readyText
		label.TextColor3 = hoopColor
		label.TextScaled = true
		label.Font = Enum.Font.FredokaOne
		label.BackgroundTransparency = 1
	end

	self._hoopBillboards[inst] = billboard
	return billboard
end

function RampAndHoopController:_refreshAllHoopBillboards(): ()
	for inst, hoopData in pairs(self._hoopRegistry) do
		if inst.Parent and hoopData.primaryPart and hoopData.primaryPart.Parent then
			local bb = self._hoopBillboards[inst]
			if not bb or not bb.Parent then
				self._hoopBillboards[inst] = nil
				self:_setupHoopBillboard(inst, hoopData.primaryPart, hoopData.color)
			else
				bb.Enabled = true
				local label = bb:FindFirstChild("TimerLabel") :: TextLabel? or bb:FindFirstChildWhichIsA("TextLabel", true)
				if label then
					local _, _, readyText = getHoopRewardInfo(inst, hoopData.primaryPart)
					local lastPass = self._hoopDebounces[inst] or 0
					if (os.clock() - lastPass) >= self:_getHoopCooldown() then
						label.Text = readyText
						label.TextColor3 = hoopData.color
					end
				end
			end
		end
	end
end

function RampAndHoopController:_getHoopCooldown(): number
	if self._monetizationController and self._monetizationController:HasFasterHoops() then
		return 2.5
	end
	if self._dataController then
		local profile = self._dataController:GetProfile()
		if profile and profile.OwnedGamepasses and (profile.OwnedGamepasses["FasterHoops"] or profile.OwnedGamepasses["1963435858"]) then
			return 2.5
		end
	end
	return WorldConfig.HOOP_COOLDOWN_PER_PLAYER
end

function RampAndHoopController:_onHeartbeat(): ()
	local character = localPlayer.Character
	if not character then
		self._lastRootPos = nil
		return
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		self._lastRootPos = nil
		return
	end

	local currentPos = rootPart.Position
	local lastPos = self._lastRootPos or currentPos
	self._lastRootPos = currentPos

	local now = os.clock()
	local hoopCooldown = self:_getHoopCooldown()

	-- Swept trajectory check for ramps (guarantees detection at high speeds)
	if (now - self._rampDebounce) >= 0.35 then
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.Health > 0 then
			for rampPart, rampData in pairs(self._rampRegistry) do
				if rampPart.Parent then
					local dist = distanceToSegment(rampData.cframe.Position, lastPos, currentPos)
					if dist <= rampData.radius then
						local localPos = rampData.cframe:PointToObjectSpace(currentPos)
						local halfSize = rampData.size * 0.5 + Vector3.new(4, 6, 4)
						if math.abs(localPos.X) <= halfSize.X and math.abs(localPos.Y) <= halfSize.Y and math.abs(localPos.Z) <= halfSize.Z then
							self:_triggerRampLaunch(rampPart, rootPart, humanoid)
							break
						end
					end
				end
			end
		end
	end

	-- Swept trajectory distance check (detects high-speed flight straight through hollow hole)
	for inst, hoopData in pairs(self._hoopRegistry) do
		local lastPass = self._hoopDebounces[inst] or 0
		if (now - lastPass) >= hoopCooldown then
			local dist = distanceToSegment(hoopData.center, lastPos, currentPos)
			if dist <= hoopData.radius then
				self._hoopDebounces[inst] = now
				self:_triggerHoopSuccess(inst, hoopData.primaryPart, character, hoopData.center, hoopData.color)
			end
		end
	end
end

function RampAndHoopController:_handleHoopHit(inst: Instance, primaryPart: BasePart, hit: Instance): ()
	local character = hit:FindFirstAncestorOfClass("Model")
	if character ~= localPlayer.Character then
		return
	end

	local now = os.clock()
	local hoopCooldown = self:_getHoopCooldown()
	local lastPass = self._hoopDebounces[inst] or 0
	if (now - lastPass) < hoopCooldown then
		return
	end
	self._hoopDebounces[inst] = now

	local center = primaryPart.Position
	local color = Color3.fromRGB(255, 200, 40)
	local hoopData = self._hoopRegistry[inst]
	if hoopData then
		center = hoopData.center
		color = hoopData.color
	end

	self:_triggerHoopSuccess(inst, primaryPart, character, center, color)
end

function RampAndHoopController:_triggerHoopSuccess(inst: Instance, primaryPart: BasePart, character: Model, center: Vector3, color: Color3): ()
	-- Notify Server to award scaled speed
	local targetToSend = (primaryPart and primaryPart:IsA("BasePart") and primaryPart) or inst
	WorldRemotes.HoopPassed:FireServer(targetToSend)
	self.HoopPassed:Fire(targetToSend)

	-- Trigger 360-degree front flip acrobatic somersault
	self:_triggerAcrobaticFlip(character)

	local baseReward, hoopColor, _ = getHoopRewardInfo(inst, primaryPart)

	-- Trigger local visual reward effects & floating toast
	self:_onHoopCollected(center, hoopColor, baseReward)

	-- Trigger matching screen edge color vignette glow (1.5 - 2.0s duration)
	self:_showHoopScreenEdgeGlow(hoopColor)

	-- Start local 5-second cooldown and countdown timer
	self:_startHoopCooldownCountdown(inst, primaryPart, hoopColor)
end

function RampAndHoopController:_triggerAcrobaticFlip(character: Model): ()
	if self._isFlipping then
		return
	end
	self._isFlipping = true

	task.spawn(function()
		local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local lowerTorso = character:FindFirstChild("LowerTorso") :: BasePart?
		local rootJoint = lowerTorso and lowerTorso:FindFirstChild("Root") :: Motor6D?
			or rootPart and rootPart:FindFirstChild("RootJoint") :: Motor6D?

		local duration = 0.50
		local startTime = os.clock()

		local conn: RBXScriptConnection?
		conn = RunService.Stepped:Connect(function()
			local elapsed = os.clock() - startTime
			local progress = math.clamp(elapsed / duration, 0, 1)

			-- Smooth 360-degree pitch forward rotation (front flip)
			local angle = progress * (math.pi * 2)
			if rootJoint and rootJoint.Parent then
				rootJoint.Transform = rootJoint.Transform * CFrame.Angles(-angle, 0, 0)
			end

			if progress >= 1 then
				if conn then
					conn:Disconnect()
				end
			end
		end)

		task.delay(duration + 0.05, function()
			if conn then
				conn:Disconnect()
			end
			self._isFlipping = false
		end)
	end)
end

function RampAndHoopController:_startHoopCooldownCountdown(inst: Instance, primaryPart: BasePart, color: Color3?): ()
	local partsToDim: { BasePart } = {}

	if inst:IsA("Model") then
		for _, desc in inst:GetDescendants() do
			if desc:IsA("BasePart") and desc.Name ~= "HoopCenterTrigger" then
				table.insert(partsToDim, desc)
			end
		end
	elseif inst:IsA("BasePart") and inst.Name ~= "HoopCenterTrigger" then
		table.insert(partsToDim, inst)
	end

	-- Dim hoop parts
	for _, part in partsToDim do
		part.Transparency = math.clamp(part.Transparency + 0.45, 0.45, 0.85)
	end

	local _, hoopColor, readyText = getHoopRewardInfo(inst, primaryPart)

	-- Activate Billboard countdown timer from PlayerGui
	local billboard = self._hoopBillboards[inst]
	if not billboard then
		billboard = self:_setupHoopBillboard(inst, primaryPart, hoopColor)
	end

	if billboard then
		local timerLabel = billboard:FindFirstChild("TimerLabel") :: TextLabel?
		billboard.MaxDistance = 250 -- Cooldown visible when approaching
		billboard.Enabled = true

		local duration = self:_getHoopCooldown()
		local startTime = os.clock()

		task.spawn(function()
			while true do
				local elapsed = os.clock() - startTime
				local remaining = math.max(0, duration - elapsed)

				if remaining <= 0 or not billboard.Parent then
					break
				end

				local seconds = math.floor(remaining)
				local centis = math.floor((remaining - seconds) * 100)
				if timerLabel then
					timerLabel.Text = string.format("%d:%02d", seconds, centis)
					timerLabel.TextColor3 = hoopColor
				end

				task.wait(0.03) -- 30 FPS update for live millisecond precision (5:00, 4:99 or 2:50, 2:49...)
			end

			-- Cooldown finished: restore "+X Speed" label and viewing distance (250 studs)
			billboard.MaxDistance = 250
			if timerLabel then
				timerLabel.Text = readyText
				timerLabel.TextColor3 = hoopColor
			end

			-- Restore hoop visual transparency
			for _, part in partsToDim do
				if part and part.Parent then
					part.Transparency = math.max(0, part.Transparency - 0.45)
				end
			end
		end)
	else
		-- Fallback timer without billboard
		local duration = self:_getHoopCooldown()
		task.delay(duration, function()
			for _, part in partsToDim do
				if part and part.Parent then
					part.Transparency = math.max(0, part.Transparency - 0.45)
				end
			end
		end)
	end
end

function RampAndHoopController:_onHoopCollected(position: Vector3, color: Color3?, baseReward: number?): ()
	-- Play ClaimingHoop sound effect from SoundService with high-energy punchy volume
	SoundUtil.playSound("ClaimingHoop", 5.0, 1.10)

	local base = baseReward or 150
	local finalSpeedReward = base

	if self._dataController then
		local profile = self._dataController:GetProfile()
		if profile then
			local shoeDef = ShoeData.getShoe(profile.EquippedShoe or "Default")
			local trailDef = TrailData.getTrail(profile.EquippedTrail or "None")
			local auraDef = AuraData.getAura(profile.EquippedAura or "None")
			local shoeMult = shoeDef and shoeDef.Multiplier or 1.0
			local trailMult = trailDef and trailDef.Multiplier or 1.0
			local auraMult = auraDef and auraDef.Multiplier or 1.0
			local speedPassMult = self._monetizationController and self._monetizationController:GetSpeedMultiplier() or 1.0

			finalSpeedReward = MultiplierUtil.calculateSpeedGain(base, {
				Rebirths = profile.Rebirths,
				ShoeMultiplier = shoeMult,
				TrailMultiplier = trailMult,
				AuraMultiplier = auraMult,
				GamepassMultiplier = speedPassMult,
			})
		end
	end

	-- Show floating toast on screen with exact multiplier-scaled Speed and matching hoop color
	self:_showFloatingToast(`+{FormatUtil.formatNumber(finalSpeedReward)} Speed! 🎯`, color or Color3.fromRGB(255, 140, 0))
end

function RampAndHoopController:_showFloatingToast(text: string, color: Color3): ()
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
		pcall(function()
			newGui.ScreenInsets = Enum.ScreenInsets.None
		end)
		newGui.Enabled = true
		newGui.Parent = playerGui
		feedbackGui = newGui
	else
		feedbackGui.IgnoreGuiInset = true
		pcall(function()
			feedbackGui.ScreenInsets = Enum.ScreenInsets.None
		end)
	end

	feedbackGui.Enabled = true

	local container = feedbackGui:FindFirstChild("StepFeedbackContainer") :: Frame?
	if not container then
		local newContainer = Instance.new("Frame")
		newContainer.Name = "StepFeedbackContainer"
		newContainer.Size = UDim2.new(1, 0, 1, 0)
		newContainer.Position = UDim2.new(0, 0, 0, 0)
		newContainer.BackgroundTransparency = 1
		newContainer.ZIndex = 250
		newContainer.Parent = feedbackGui
		container = newContainer
	end

	local label = Instance.new("TextLabel")
	label.Name = "HoopToast"
	label.AnchorPoint = Vector2.new(0.5, 0.5)

	local randOffsetX = (math.random() - 0.5) * 220
	local startY = 0.52
	label.Position = UDim2.new(0.5, randOffsetX, startY, 0)
	label.Size = UDim2.new(0, 240, 0, 52)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = color
	label.Text = text
	label.TextTransparency = 0
	label.ZIndex = 252

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3.5
	stroke.Color = Color3.fromRGB(15, 15, 20)
	stroke.Transparency = 0
	stroke.Parent = label

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 0.8
	uiScale.Parent = label

	label.Parent = container

	local targetY = startY - 0.16
	local targetPos = UDim2.new(0.5, randOffsetX, targetY, 0)

	-- 1. Pop and rise solid
	TweenService:Create(label, TweenInfo.new(0.95, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = targetPos,
	}):Play()
	TweenService:Create(uiScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1.3,
	}):Play()

	-- 2. Fade out
	task.delay(0.65, function()
		if not label or not label.Parent then
			return
		end
		local fadeTween = TweenService:Create(label, TweenInfo.new(0.30, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			TextTransparency = 1,
		})
		local strokeFade = TweenService:Create(stroke, TweenInfo.new(0.30, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Transparency = 1,
		})
		fadeTween:Play()
		strokeFade:Play()
		fadeTween.Completed:Once(function()
			label:Destroy()
		end)
	end)
end

--[[
    Ensures the ScreenGui and CanvasGroup containing the 4 directional screen-edge gradient frames
    and border stroke exist and are ready for color-matched hoop vignette flares.
]]
function RampAndHoopController:_ensureScreenGlowGui(): (ScreenGui, CanvasGroup, { Frame }, UIStroke?)
	local playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
	if self._screenGlowGui and self._screenGlowGui.Parent == playerGui and self._glowCanvasGroup and #self._glowEdgeFrames == 4 then
		return self._screenGlowGui, self._glowCanvasGroup, self._glowEdgeFrames, self._glowStroke
	end

	local screenGui = playerGui:FindFirstChild("HoopScreenGlowGui") :: ScreenGui?
	if not screenGui then
		screenGui = Instance.new("ScreenGui")
		screenGui.Name = "HoopScreenGlowGui"
		screenGui.DisplayOrder = 500
		screenGui.IgnoreGuiInset = true
		pcall(function()
			screenGui.ScreenInsets = Enum.ScreenInsets.None
		end)
		screenGui.ResetOnSpawn = false
		screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
		screenGui.Parent = playerGui
	else
		screenGui.IgnoreGuiInset = true
		pcall(function()
			screenGui.ScreenInsets = Enum.ScreenInsets.None
		end)
		screenGui.DisplayOrder = 500
	end

	local canvasGroup = screenGui:FindFirstChild("GlowCanvasGroup") :: CanvasGroup?
	if not canvasGroup then
		canvasGroup = Instance.new("CanvasGroup")
		canvasGroup.Name = "GlowCanvasGroup"
		canvasGroup.Size = UDim2.new(1, 0, 1, 0)
		canvasGroup.Position = UDim2.new(0, 0, 0, 0)
		canvasGroup.BackgroundTransparency = 1
		canvasGroup.GroupTransparency = 1
		canvasGroup.Parent = screenGui
	else
		canvasGroup.Size = UDim2.new(1, 0, 1, 0)
		canvasGroup.Position = UDim2.new(0, 0, 0, 0)
	end

	local edgeFrames: { Frame } = {}

	-- 1. Top Edge (12% height gradient tapering down)
	local topEdge = canvasGroup:FindFirstChild("TopEdge") :: Frame?
	if not topEdge then
		topEdge = Instance.new("Frame")
		topEdge.Name = "TopEdge"
		topEdge.AnchorPoint = Vector2.new(0, 0)
		topEdge.Size = UDim2.new(1, 0, 0.12, 0)
		topEdge.Position = UDim2.new(0, 0, 0, 0)
		topEdge.BorderSizePixel = 0
		topEdge.BackgroundColor3 = Color3.fromRGB(195, 80, 255)
		local grad = Instance.new("UIGradient")
		grad.Rotation = 90
		grad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(0.45, 0.65),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		grad.Parent = topEdge
		topEdge.Parent = canvasGroup
	else
		topEdge.AnchorPoint = Vector2.new(0, 0)
		topEdge.Size = UDim2.new(1, 0, 0.12, 0)
		topEdge.Position = UDim2.new(0, 0, 0, 0)
		topEdge.BorderSizePixel = 0
	end
	table.insert(edgeFrames, topEdge)

	-- 2. Bottom Edge (12% height gradient tapering up)
	local bottomEdge = canvasGroup:FindFirstChild("BottomEdge") :: Frame?
	if not bottomEdge then
		bottomEdge = Instance.new("Frame")
		bottomEdge.Name = "BottomEdge"
		bottomEdge.AnchorPoint = Vector2.new(0, 1)
		bottomEdge.Size = UDim2.new(1, 0, 0.12, 0)
		bottomEdge.Position = UDim2.new(0, 0, 1, 0)
		bottomEdge.BorderSizePixel = 0
		bottomEdge.BackgroundColor3 = Color3.fromRGB(195, 80, 255)
		local grad = Instance.new("UIGradient")
		grad.Rotation = -90
		grad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(0.45, 0.65),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		grad.Parent = bottomEdge
		bottomEdge.Parent = canvasGroup
	else
		bottomEdge.AnchorPoint = Vector2.new(0, 1)
		bottomEdge.Size = UDim2.new(1, 0, 0.12, 0)
		bottomEdge.Position = UDim2.new(0, 0, 1, 0)
		bottomEdge.BorderSizePixel = 0
	end
	table.insert(edgeFrames, bottomEdge)

	-- 3. Left Edge (10% width gradient tapering right)
	local leftEdge = canvasGroup:FindFirstChild("LeftEdge") :: Frame?
	if not leftEdge then
		leftEdge = Instance.new("Frame")
		leftEdge.Name = "LeftEdge"
		leftEdge.AnchorPoint = Vector2.new(0, 0)
		leftEdge.Size = UDim2.new(0.10, 0, 1, 0)
		leftEdge.Position = UDim2.new(0, 0, 0, 0)
		leftEdge.BorderSizePixel = 0
		leftEdge.BackgroundColor3 = Color3.fromRGB(195, 80, 255)
		local grad = Instance.new("UIGradient")
		grad.Rotation = 0
		grad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(0.45, 0.65),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		grad.Parent = leftEdge
		leftEdge.Parent = canvasGroup
	else
		leftEdge.AnchorPoint = Vector2.new(0, 0)
		leftEdge.Size = UDim2.new(0.10, 0, 1, 0)
		leftEdge.Position = UDim2.new(0, 0, 0, 0)
		leftEdge.BorderSizePixel = 0
	end
	table.insert(edgeFrames, leftEdge)

	-- 4. Right Edge (10% width gradient tapering left)
	local rightEdge = canvasGroup:FindFirstChild("RightEdge") :: Frame?
	if not rightEdge then
		rightEdge = Instance.new("Frame")
		rightEdge.Name = "RightEdge"
		rightEdge.AnchorPoint = Vector2.new(1, 0)
		rightEdge.Size = UDim2.new(0.10, 0, 1, 0)
		rightEdge.Position = UDim2.new(1, 0, 0, 0)
		rightEdge.BorderSizePixel = 0
		rightEdge.BackgroundColor3 = Color3.fromRGB(195, 80, 255)
		local grad = Instance.new("UIGradient")
		grad.Rotation = 180
		grad.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.15),
			NumberSequenceKeypoint.new(0.45, 0.65),
			NumberSequenceKeypoint.new(1, 1.0),
		})
		grad.Parent = rightEdge
		rightEdge.Parent = canvasGroup
	else
		rightEdge.AnchorPoint = Vector2.new(1, 0)
		rightEdge.Size = UDim2.new(0.10, 0, 1, 0)
		rightEdge.Position = UDim2.new(1, 0, 0, 0)
		rightEdge.BorderSizePixel = 0
	end
	table.insert(edgeFrames, rightEdge)

	-- 5. Border Frame with subtle UIStroke flush with viewport
	local borderFrame = canvasGroup:FindFirstChild("BorderFrame") :: Frame?
	if not borderFrame then
		borderFrame = Instance.new("Frame")
		borderFrame.Name = "BorderFrame"
		borderFrame.AnchorPoint = Vector2.new(0.5, 0.5)
		borderFrame.Size = UDim2.new(1, 0, 1, 0)
		borderFrame.Position = UDim2.new(0.5, 0, 0.5, 0)
		borderFrame.BackgroundTransparency = 1
		borderFrame.BorderSizePixel = 0
		local stroke = Instance.new("UIStroke")
		stroke.Name = "BorderStroke"
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Thickness = 3
		stroke.Transparency = 0.35
		stroke.Color = Color3.fromRGB(195, 80, 255)
		stroke.Parent = borderFrame
		borderFrame.Parent = canvasGroup
	else
		borderFrame.AnchorPoint = Vector2.new(0.5, 0.5)
		borderFrame.Size = UDim2.new(1, 0, 1, 0)
		borderFrame.Position = UDim2.new(0.5, 0, 0.5, 0)
		borderFrame.BackgroundTransparency = 1
		borderFrame.BorderSizePixel = 0
	end

	local stroke = borderFrame:FindFirstChild("BorderStroke") :: UIStroke?
		or borderFrame:FindFirstChildWhichIsA("UIStroke")
	if stroke then
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Thickness = 3
		stroke.Transparency = 0.35
	end

	self._screenGlowGui = screenGui
	self._glowCanvasGroup = canvasGroup
	self._glowEdgeFrames = edgeFrames
	self._glowStroke = stroke

	return screenGui, canvasGroup, edgeFrames, stroke
end

--[[
    Triggers a vibrant, color-matched screen edge vignette glow when collecting a hoop.
    Lasts for ~1.65 seconds (0.15s soft flare + 0.65s hold + 0.85s smooth fade out).
]]
function RampAndHoopController:_showHoopScreenEdgeGlow(color: Color3): ()
	local _, canvasGroup, edgeFrames, borderStroke = self:_ensureScreenGlowGui()

	-- Update all edges and border stroke to the exact hoop color
	for _, frame in ipairs(edgeFrames) do
		frame.BackgroundColor3 = color
	end
	if borderStroke then
		borderStroke.Color = color
	end

	-- Cancel any existing animation to gracefully handle multiple hoops collected in sequence
	if self._glowThread then
		task.cancel(self._glowThread)
		self._glowThread = nil
	end

	self._glowThread = task.spawn(function()
		-- Phase 1: Soft vibrant flare pop (0.15s) - capped at subtle 0.20 transparency
		local fadeIn = TweenService:Create(canvasGroup, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			GroupTransparency = 0.20,
		})
		fadeIn:Play()
		task.wait(0.15)

		-- Phase 2: Hold subtle edge glow (0.65s)
		task.wait(0.65)

		-- Phase 3: Smooth gradual fade back to transparent (0.85s)
		-- Total duration: 0.15 + 0.65 + 0.85 = 1.65s (in 1.5 - 2.0s range)
		local fadeOut = TweenService:Create(canvasGroup, TweenInfo.new(0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), {
			GroupTransparency = 1.0,
		})
		fadeOut:Play()
		fadeOut.Completed:Wait()
	end)
end

function RampAndHoopController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._hoopDebounces)
	table.clear(self._registeredRamps)
	table.clear(self._registeredHoops)
	table.clear(self._rampRegistry)
	table.clear(self._hoopRegistry)
	for _, bb in pairs(self._hoopBillboards) do
		bb:Destroy()
	end
	table.clear(self._hoopBillboards)

	if self._glowThread then
		task.cancel(self._glowThread)
		self._glowThread = nil
	end
	if self._screenGlowGui then
		self._screenGlowGui:Destroy()
		self._screenGlowGui = nil
	end

	self.RampLaunched:Destroy()
	self.HoopPassed:Destroy()
end

return RampAndHoopController
