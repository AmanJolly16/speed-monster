--!strict
--[[
    CollectibleController.luau
    Client-side visual engine and instantaneous proximity vacuum for floating map orbs:
    Smooth 60 FPS sine-wave levitation, rotation, glowing aura, high-speed swept-trajectory
    proximity magnet, instant client-side prediction with full multiplier scaling (Rebirths + Shoes + Trails),
    and colored floating reward toast notifications.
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
local MultiplierUtil = require(ReplicatedStorage.Shared.Utility.MultiplierUtil)
local ShoeData = require(ReplicatedStorage.Shared.Config.ShoeData)
local TrailData = require(ReplicatedStorage.Shared.Config.TrailData)
local AuraData = require(ReplicatedStorage.Shared.Config.AuraData)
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

function CollectibleController.new(dataController: any?, monetizationController: any?)
	local self = setmetatable({}, CollectibleController)
	self._dataController = dataController
	self._monetizationController = monetizationController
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
end

function CollectibleController:Start(): ()
	-- Listen for dynamically spawned orbs in Workspace
	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal("ActiveOrb"):Connect(function(instance)
			self:_trackOrb(instance)
		end)
	)

	table.insert(
		self._connections,
		CollectionService:GetInstanceRemovedSignal("ActiveOrb"):Connect(function(instance)
			local orbId = instance:GetAttribute("OrbId") :: string?
			if orbId then
				self._orbs[orbId] = nil
			end
		end)
	)

	for _, instance in CollectionService:GetTagged("ActiveOrb") do
		self:_trackOrb(instance)
	end

	-- Visual levitation, rotation, and high-speed swept vacuum loop
	table.insert(
		self._connections,
		RunService.RenderStepped:Connect(function(dt: number)
			local now = os.clock()
			local character = localPlayer.Character
			local rootPart = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			local currentRootPos = rootPart and rootPart.Position or nil
			local lastRootPos = self._lastRootPos or currentRootPos
			self._lastRootPos = currentRootPos

			-- Natural collection radius calibrated for precise proximity (reduced by half)
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			local currentSpeed = humanoid and humanoid.WalkSpeed or 16
			local vacuumRadius = math.clamp(4.25 + (currentSpeed * 0.04), 4.25, 11.0)
			local vacuumRadiusSq = vacuumRadius * vacuumRadius

			for id, orb in pairs(self._orbs) do
				if orb.IsClaimed or not orb.PrimaryPart or not orb.PrimaryPart.Parent or not orb.PrimaryPart:IsDescendantOf(Workspace) then
					continue
				end

				local def = orb.OrbDef

				-- 1. Visual floating animation
				if def.LevitationSpeed > 0 or def.RotationSpeed > 0 then
					local bobOffset = math.sin(now * def.LevitationSpeed + orb.Seed) * def.BobHeight
					local rotCFrame = CFrame.Angles(0, (now * def.RotationSpeed + orb.Seed) % (math.pi * 2), 0)
					local newCFrame = orb.InitialCFrame * CFrame.new(0, bobOffset, 0) * rotCFrame

					if orb.Instance:IsA("Model") then
						orb.Instance:PivotTo(newCFrame)
					else
						orb.PrimaryPart.CFrame = newCFrame
					end
				end

				-- 2. Swept-trajectory proximity magnet
				if currentRootPos and lastRootPos then
					local dist: number
					if (currentRootPos - lastRootPos).Magnitude > 2 then
						dist = distanceToSegment(orb.InitialCFrame.Position, lastRootPos, currentRootPos)
					else
						dist = (currentRootPos - orb.InitialCFrame.Position).Magnitude
					end

					if dist <= vacuumRadius then
						self:_claimOrb(orb)
					end
				end
			end
		end)
	)
end

function CollectibleController:_trackOrb(instance: Instance): ()
	local orbId = instance:GetAttribute("OrbId") :: string?
	local orbTypeId = instance:GetAttribute("OrbType") :: string?

	if not orbId or not orbTypeId then
		return
	end

	local orbDef = OrbConfig.getOrb(orbTypeId)
	if not orbDef then
		return
	end

	local primaryPart: BasePart? = nil
	if instance:IsA("Model") then
		primaryPart = instance.PrimaryPart or instance:FindFirstChildOfClass("BasePart")
	elseif instance:IsA("BasePart") then
		primaryPart = instance
	end

	if not primaryPart then
		return
	end

	local initialCFrame = if instance:IsA("Model") then instance:GetPivot() else primaryPart.CFrame
	local seed = math.random() * 100

	self._orbs[orbId] = {
		Id = orbId,
		Instance = instance,
		PrimaryPart = primaryPart,
		InitialCFrame = initialCFrame,
		Seed = seed,
		OrbDef = orbDef,
		IsClaimed = false,
	}
end

function CollectibleController:_claimOrb(orb: TrackedOrb): ()
	if orb.IsClaimed then
		return
	end

	local now = os.clock()
	local lastClaim = self._claimDebounce[orb.Id] or 0
	if (now - lastClaim) < 0.5 then
		return
	end
	self._claimDebounce[orb.Id] = now

	local orbDef = orb.OrbDef

	-- Calculate Reward (Speed scaled by speed multipliers, Gems scaled ONLY by 2x Gems gamepass)
	local finalReward = orbDef.BaseReward
	if orbDef.Type == "Speed" and self._dataController then
		local profile = self._dataController:GetProfile()
		if profile then
			local shoeDef = ShoeData.getShoe(profile.EquippedShoe or "Default")
			local trailDef = TrailData.getTrail(profile.EquippedTrail or "None")
			local auraDef = AuraData.getAura(profile.EquippedAura or "None")
			local shoeMult = shoeDef and shoeDef.Multiplier or 1.0
			local trailMult = trailDef and trailDef.Multiplier or 1.0
			local auraMult = auraDef and auraDef.Multiplier or 1.0
			local speedPassMult = self._monetizationController and self._monetizationController:GetSpeedMultiplier() or 1.0

			finalReward = MultiplierUtil.calculateSpeedGain(orbDef.BaseReward, {
				Rebirths = profile.Rebirths,
				ShoeMultiplier = shoeMult,
				TrailMultiplier = trailMult,
				AuraMultiplier = auraMult,
				GamepassMultiplier = speedPassMult,
			})
		end
	elseif orbDef.Type == "Gem" then
		local gemPassMult = self._monetizationController and self._monetizationController:GetGemsMultiplier() or 1.0
		finalReward = math.floor(orbDef.BaseReward * gemPassMult)
	end

	-- 1. 0ms Instant Client Feedback: Play SFX & animate disappearance immediately
	self:_animateOrbDestruction(orb)
	self:_showFloatingReward(orbDef, finalReward)
	self.Collected:Fire(orbDef.Type, finalReward)

	-- 2. Non-blocking FireServer (instant network dispatch, never blocks or drops)
	WorldRemotes.ClaimCollectibleEvent:FireServer(orb.Id)
end

function CollectibleController:_animateOrbDestruction(orb: TrackedOrb): ()
	orb.IsClaimed = true
	self._orbs[orb.Id] = nil

	local orbDef = orb.OrbDef
	local orbPos = if orb.PrimaryPart then orb.PrimaryPart.Position else orb.InitialCFrame.Position

	-- 1. Spawn dynamic 3D in-world burst particles, shockwave, and flash light
	self:_spawnInWorldBurst(orbPos, orbDef)

	-- 2. Play collection sound from SoundService (CollectingGems for Gem orbs, CollectingOrbs for Speed orbs)
	if orbDef.Type == "Gem" or string.find(string.lower(orbDef.Id), "gem") then
		SoundUtil.playSound("CollectingGems", 0.7)
	else
		SoundUtil.playSound("CollectingOrbs", 0.65)
	end

	-- 3. Shrink and destroy orb model smoothly
	if orb.Instance and orb.PrimaryPart and orb.PrimaryPart.Parent then
		local targetPart = orb.PrimaryPart

		local scaleTween = TweenService:Create(targetPart, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.In), {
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

--[[
    Spawns high-impact 3D in-world particle explosions, expanding neon shockwaves, and luminous lighting flares.
]]
function CollectibleController:_spawnInWorldBurst(position: Vector3, orbDef: OrbConfig.OrbDefinition): ()
	local effectFolder = Workspace:FindFirstChild("TemporaryEffects")
	if not effectFolder then
		local newFolder = Instance.new("Folder")
		newFolder.Name = "TemporaryEffects"
		newFolder.Parent = Workspace
		effectFolder = newFolder
	end

	local burstModel = Instance.new("Model")
	burstModel.Name = "OrbBurstEffect"

	-- 1. Center Anchor Part
	local anchor = Instance.new("Part")
	anchor.Name = "BurstAnchor"
	anchor.Size = Vector3.new(0.1, 0.1, 0.1)
	anchor.Position = position
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanTouch = false
	anchor.CanQuery = false
	anchor.Transparency = 1
	anchor.Parent = burstModel

	-- 2. Expanding Neon Shockwave Sphere
	local shockwave = Instance.new("Part")
	shockwave.Name = "Shockwave"
	shockwave.Shape = Enum.PartType.Ball
	shockwave.Material = Enum.Material.Neon
	shockwave.Color = orbDef.LightColor
	shockwave.Size = Vector3.new(0.5, 0.5, 0.5)
	shockwave.Position = position
	shockwave.Anchored = true
	shockwave.CanCollide = false
	shockwave.CanTouch = false
	shockwave.CanQuery = false
	shockwave.Transparency = 0.25
	shockwave.Parent = burstModel

	-- 3. Dynamic Flash PointLight
	local flashLight = Instance.new("PointLight")
	flashLight.Name = "BurstLight"
	flashLight.Color = orbDef.LightColor
	flashLight.Range = 16
	flashLight.Brightness = 7.0
	flashLight.Shadows = false
	flashLight.Parent = anchor

	-- 4. Multi-directional Sparkles / Shards Particle Emitter
	local attachment = Instance.new("Attachment")
	attachment.Parent = anchor

	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "BurstSparks"
	emitter.Texture = "rbxassetid://6034177478"
	emitter.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.0, Color3.fromRGB(255, 255, 255)),
		ColorSequenceKeypoint.new(0.4, orbDef.LightColor),
		ColorSequenceKeypoint.new(1.0, orbDef.LightColor),
	})
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.70),
		NumberSequenceKeypoint.new(0.6, 0.45),
		NumberSequenceKeypoint.new(1.0, 0.0),
	})
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.0, 0.0),
		NumberSequenceKeypoint.new(0.7, 0.2),
		NumberSequenceKeypoint.new(1.0, 1.0),
	})
	emitter.Lifetime = NumberRange.new(0.65, 1.05)
	emitter.Speed = NumberRange.new(12.0, 24.0)
	emitter.SpreadAngle = Vector2.new(180, 180) -- Full spherical explosion
	emitter.Acceleration = Vector3.new(0, 2.5, 0)
	emitter.LightEmission = 1.0
	emitter.LightInfluence = 0.0
	emitter.Drag = 2.8
	emitter.Rotation = NumberRange.new(-180, 180)
	emitter.RotSpeed = NumberRange.new(-180, 180)
	emitter.Enabled = false
	emitter.Parent = attachment

	burstModel.Parent = effectFolder

	-- Emit explosive particle burst immediately
	emitter:Emit(26)

	-- Tween Shockwave expansion and light fade
	TweenService:Create(shockwave, TweenInfo.new(0.52, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.new(7.0, 7.0, 7.0),
		Transparency = 1.0,
	}):Play()

	TweenService:Create(flashLight, TweenInfo.new(0.48, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Brightness = 0,
		Range = 4,
	}):Play()

	-- Clean up temporary burst model after particles dissolve
	task.delay(1.25, function()
		if burstModel and burstModel.Parent then
			burstModel:Destroy()
		end
	end)
end

function CollectibleController:_showFloatingReward(orbDef: OrbConfig.OrbDefinition, amount: number): ()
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
	label.Name = "RewardToast"
	label.AnchorPoint = Vector2.new(0.5, 0.5)

	local randOffsetX = (math.random() - 0.5) * 260
	local startY = 0.58
	label.Position = UDim2.new(0.5, randOffsetX, startY, 0)
	label.Size = UDim2.new(0, 200, 0, 40)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = orbDef.LightColor
	label.Text = if orbDef.Type == "Speed" then `+{FormatUtil.formatNumber(amount)} Speed` else `+{FormatUtil.formatNumber(amount)} Gems`
	label.TextTransparency = 0
	label.ZIndex = 252

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2.8
	stroke.Color = Color3.fromRGB(15, 15, 20)
	stroke.Transparency = 0
	stroke.Parent = label

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 0.65
	uiScale.Parent = label

	label.Parent = container

	local targetY = startY - 0.16
	local targetPos = UDim2.new(0.5, randOffsetX, targetY, 0)

	-- 1. Pop and rise solid for 0.65s
	TweenService:Create(label, TweenInfo.new(0.95, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = targetPos,
	}):Play()
	TweenService:Create(uiScale, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1.0,
	}):Play()

	-- 2. Fade out over 0.30s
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

function CollectibleController:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._orbs)
	table.clear(self._claimDebounce)
	self.Collected:Destroy()
end

return CollectibleController
