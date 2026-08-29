--!strict
--[[
    CollectibleController.luau
    Client-side visual engine for floating map orbs:
    Smooth 60 FPS sine-wave levitation, rotation, glowing aura, touch detection,
    and colored floating reward toast notifications (+X Speed, +X Gems).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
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

local CollectibleController = {}
CollectibleController.__index = CollectibleController

function CollectibleController.new()
	local self = setmetatable({}, CollectibleController)
	self._orbs = {} :: { [string]: TrackedOrb }
	self._connections = {} :: { RBXScriptConnection }
	self._claimDebounce = {} :: { [string]: number }

	self.Collected = Signal.new() :: Signal.Signal<string, number> -- (type, amount)

	return self
end

function CollectibleController:Init(): ()
	-- Broadcasted collection effects (sparkle + sound)
	WorldRemotes.CollectibleCollected.OnClientEvent:Connect(function(orbId: unknown, position: unknown, orbType: unknown, _amount: unknown)
		if typeof(orbId) == "string" then
			self:_onOrbCollected(orbId :: string, position, orbType)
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

	-- Hook touch detection on all parts of the orb
	for _, part in instance:GetDescendants() do
		if part:IsA("BasePart") then
			table.insert(
				self._connections,
				part.Touched:Connect(function(hit)
					if hit.Parent == localPlayer.Character then
						self:_attemptClaim(orbId)
					end
				end)
			)
		end
	end

	if instance:IsA("BasePart") then
		table.insert(
			self._connections,
			instance.Touched:Connect(function(hit)
				if hit.Parent == localPlayer.Character then
					self:_attemptClaim(orbId)
				end
			end)
		)
	end
end

function CollectibleController:_attemptClaim(orbId: string): ()
	local orb = self._orbs[orbId]
	if not orb or orb.IsClaimed then
		return
	end

	local now = os.clock()
	local lastClaim = self._claimDebounce[orbId] or 0
	if (now - lastClaim) < 0.3 then
		return
	end
	self._claimDebounce[orbId] = now
	orb.IsClaimed = true

	local orbDef = orb.OrbDef

	task.spawn(function()
		local result = WorldRemotes.ClaimCollectible:InvokeServer(orbId)
		if typeof(result) == "table" and result.success == true then
			if result.type and result.reward then
				self.Collected:Fire(result.type, result.reward)
				self:_showFloatingReward(orbDef, result.reward)
			end
		else
			-- Unblock if claim was rejected
			if orb then
				orb.IsClaimed = false
			end
		end
	end)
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

	local randOffsetX = (math.random() - 0.5) * 120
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

	-- Tween floating up and fading away
	local targetY = startY - 0.12
	local tweenInfo = TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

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

function CollectibleController:_onOrbCollected(orbId: string, position: unknown, orbType: unknown): ()
	local orb = self._orbs[orbId]
	if orb then
		orb.IsClaimed = true
		self._orbs[orbId] = nil
	end

	local pos = (typeof(position) == "Vector3") and position or (orb and orb.PrimaryPart.Position)
	if not pos then
		return
	end

	-- Procedural pickup sparkle & pop sound effect
	task.spawn(function()
		local sound = Instance.new("Sound")
		sound.SoundId = "rbxassetid://9114223170" -- Cheerful pop chime
		sound.Volume = 0.5
		sound.RollOffMaxDistance = 80
		sound.Parent = SoundService
		sound:Play()
		sound.Ended:Once(function()
			sound:Destroy()
		end)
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
