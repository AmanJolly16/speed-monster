--!strict
--[[
    CollectibleController.luau
    Client-side visual engine and instantaneous proximity vacuum for floating map orbs:
    Smooth 60 FPS sine-wave levitation, rotation, glowing aura, high-speed swept-trajectory
    proximity magnet, instant client-side prediction, and colored floating reward toast notifications.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local OrbConfig = require(ReplicatedStorage.Shared.Config.OrbConfig)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local localPlayer = Players.LocalPlayer

type TrackedOrb = {
	Id: string,
	Instance: Instance,
	PrimaryPart: BasePart,
	InitialCFrame: CFrame,
	Seed: number,
	OrbDef: OrbConfig.OrbDefinition,
	IsClaimed: boolean,
}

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

local CollectibleController = {}
CollectibleController.__index = CollectibleController

function CollectibleController.new()
	local self = setmetatable({}, CollectibleController)
	self._orbs = {} :: { [string]: TrackedOrb }
	self._connections = {} :: { RBXScriptConnection }
	self._claimDebounce = {} :: { [string]: number }
	self._lastRootPos = nil :: Vector3?

	self.Collected = Signal.new() :: Signal.Signal<string, number> -- (type, amount)

	return self
end

function CollectibleController:Init(): ()
	-- Broadcasted collection effects from other players
	WorldRemotes.CollectibleCollected.OnClientEvent:Connect(function(orbId: unknown, position: unknown, orbType: unknown, _amount: unknown)
		if typeof(orbId) == "string" then
			local orb = self._orbs[orbId :: string]
			if orb and not orb.IsClaimed then
				self:_animateOrbDestruction(orb)
			end
		end
	end)

	-- Track new orbs entering Workspace.ActiveOrbs
	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal("ActiveOrb"):Connect(function(instance)
			self:_setupOrb(instance)
		end)
	)

	table.insert(
		self._connections,
		CollectionService:GetInstanceRemovedSignal("ActiveOrb"):Connect(function(instance)
			local orbId = instance:GetAttribute("OrbId")
			if typeof(orbId) == "string" then
				self._orbs[orbId] = nil
			end
		end)
	)

	for _, instance in CollectionService:GetTagged("ActiveOrb") do
		self:_setupOrb(instance)
	end
end

function CollectibleController:Start(): ()
	-- High performance 60 FPS RenderStepped Levitation & Rotation
	table.insert(
		self._connections,
		RunService.RenderStepped:Connect(function()
			local now = os.clock()
			for _, orb in self._orbs do
				if not orb.IsClaimed and orb.PrimaryPart.Parent then
					local def = orb.OrbDef
					local bobOffset = math.sin(now * def.LevitationSpeed + orb.Seed) * def.BobHeight
					local rotCFrame = CFrame.Angles(0, (now * def.RotationSpeed + orb.Seed) % (math.pi * 2), 0)

					local targetCFrame = (orb.InitialCFrame + Vector3.new(0, bobOffset, 0)) * rotCFrame

					if orb.Instance:IsA("Model") then
						orb.Instance:PivotTo(targetCFrame)
					else
						orb.PrimaryPart.CFrame = targetCFrame
					end
				end
			end
		end)
	)

	-- High-speed continuous Swept Trajectory & Proximity Magnet Check (Heartbeat)
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function()
			self:_checkProximityClaims()
		end)
	)
end

function CollectibleController:_checkProximityClaims(): ()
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

	local horizontalVelocity = Vector3.new(rootPart.AssemblyLinearVelocity.X, 0, rootPart.AssemblyLinearVelocity.Z).Magnitude
	-- Generous high-speed vacuum magnet: 14 studs at walking speed, expands up to 28 studs at top speed
	local pickupRadius = math.clamp(14.0 + (horizontalVelocity * 0.12), 14.0, 28.0)

	for _, orb in self._orbs do
		if not orb.IsClaimed and orb.PrimaryPart.Parent then
			local orbPos = orb.InitialCFrame.Position
			local dist = distanceToSegment(orbPos, lastPos, currentPos)

			if dist <= pickupRadius then
				self:_instantClaim(orb)
			end
		end
	end
end

function CollectibleController:_setupOrb(instance: Instance): ()
	local orbId = instance:GetAttribute("OrbId")
	if typeof(orbId) ~= "string" then
		orbId = instance.Name
	end

	if self._orbs[orbId] then
		return
	end

	local orbTypeId = instance:GetAttribute("OrbType") or "BlueOrb"
	local orbDef = OrbConfig.getOrb(tostring(orbTypeId)) or OrbConfig.Orbs["BlueOrb"]

	local primaryPart: BasePart?
	if instance:IsA("Model") then
		primaryPart = instance.PrimaryPart or instance:FindFirstChildWhichIsA("BasePart", true)
	elseif instance:IsA("BasePart") then
		primaryPart = instance
	end

	if not primaryPart then
		return
	end

	local tracked: TrackedOrb = {
		Id = orbId,
		Instance = instance,
		PrimaryPart = primaryPart,
		InitialCFrame = primaryPart.CFrame,
		Seed = math.random() * 10,
		OrbDef = orbDef,
		IsClaimed = false,
	}

	self._orbs[orbId] = tracked

	-- Hook physical touch detection as fallback
	for _, part in instance:GetDescendants() do
		if part:IsA("BasePart") then
			table.insert(
				self._connections,
				part.Touched:Connect(function(hit)
					local hitChar = hit:FindFirstAncestorOfClass("Model")
					if hitChar == localPlayer.Character then
						self:_instantClaim(tracked)
					end
				end)
			)
		end
	end

	if instance:IsA("BasePart") then
		table.insert(
			self._connections,
			instance.Touched:Connect(function(hit)
				local hitChar = hit:FindFirstAncestorOfClass("Model")
				if hitChar == localPlayer.Character then
					self:_instantClaim(tracked)
				end
			end)
		)
	end
end

function CollectibleController:_instantClaim(orb: TrackedOrb): ()
	if orb.IsClaimed then
		return
	end

	local now = os.clock()
	local lastClaim = self._claimDebounce[orb.Id] or 0
	if (now - lastClaim) < 0.20 then
		return
	end
	self._claimDebounce[orb.Id] = now
	orb.IsClaimed = true

	local orbDef = orb.OrbDef

	-- 1. 0ms Instant Client Feedback: Play SFX & animate disappearance immediately
	self:_animateOrbDestruction(orb)
	self:_showFloatingReward(orbDef, orbDef.BaseReward)
	self.Collected:Fire(orbDef.Type, orbDef.BaseReward)

	-- 2. Non-blocking FireServer (instant network dispatch, never blocks or drops)
	WorldRemotes.ClaimCollectibleEvent:FireServer(orb.Id)
end

function CollectibleController:_animateOrbDestruction(orb: TrackedOrb): ()
	orb.IsClaimed = true
	self._orbs[orb.Id] = nil

	-- Play collection sound from SoundService (CollectingGems for Gem orbs, CollectingOrbs for Speed orbs)
	if orb.OrbDef.Type == "Gem" or string.find(string.lower(orb.OrbDef.Id), "gem") then
		SoundUtil.playSound("CollectingGems", 0.7)
	else
		SoundUtil.playSound("CollectingOrbs", 0.65)
	end

	if orb.Instance and orb.PrimaryPart.Parent then
		local targetPart = orb.PrimaryPart

		local scaleTween = TweenService:Create(targetPart, TweenInfo.new(0.20, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
			Size = Vector3.new(0.05, 0.05, 0.05),
			Transparency = 1,
		})
		scaleTween:Play()
		scaleTween.Completed:Once(function()
			if orb.Instance and orb.Instance.Parent then
				orb.Instance:Destroy()
			end
		end)
	end
end

function CollectibleController:_showFloatingReward(orbDef: OrbConfig.OrbDefinition, amount: number): ()
	local playerGui = localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	local screenGui = (playerGui:FindFirstChild("ScreenGui") or playerGui:FindFirstChildOfClass("ScreenGui")) :: ScreenGui?
	if not screenGui then
		return
	end

	local container = screenGui:FindFirstChild("FloatingRewards") :: Frame?
	if not container then
		local newContainer = Instance.new("Frame")
		newContainer.Name = "FloatingRewards"
		newContainer.Size = UDim2.new(1, 0, 1, 0)
		newContainer.Position = UDim2.new(0, 0, 0, 0)
		newContainer.BackgroundTransparency = 1
		newContainer.ZIndex = 200
		newContainer.Parent = screenGui
		container = newContainer
	end

	local label = Instance.new("TextLabel")
	label.Name = "RewardToast"
	label.AnchorPoint = Vector2.new(0.5, 0.5)

	local randOffsetX = (math.random() - 0.5) * 140
	local startY = 0.60
	label.Position = UDim2.new(0.5, randOffsetX, startY, 0)
	label.Size = UDim2.new(0, 220, 0, 45)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = orbDef.LightColor
	label.Text = if orbDef.Type == "Speed" then `+{FormatUtil.formatNumber(amount)} Speed` else `+{FormatUtil.formatNumber(amount)} Gems`
	label.ZIndex = 201

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3
	stroke.Color = Color3.fromRGB(15, 15, 20)
	stroke.Parent = label

	label.Parent = container

	local targetY = startY - 0.14
	local tweenInfo = TweenInfo.new(0.95, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

	local moveTween = TweenService:Create(label, tweenInfo, {
		Position = UDim2.new(0.5, randOffsetX, targetY, 0),
		TextTransparency = 1,
	})
	local strokeTween = TweenService:Create(stroke, tweenInfo, {
		Transparency = 1,
	})

	moveTween:Play()
	strokeTween:Play()

	moveTween.Completed:Once(function()
		label:Destroy()
	end)
end

function CollectibleController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._orbs)
	table.clear(self._claimDebounce)
	self.Collected:Destroy()
end

return CollectibleController
