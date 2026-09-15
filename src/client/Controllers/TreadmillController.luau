--!strict
--[[
    TreadmillController.luau
    Client-side controller managing player interaction with TreadmillIsland AFK Speed Stations:
    - Detects conveyor belt ("ConveyorBelt") touch and proximity on TreadMillIsland
    - Requests authoritative server mount with occupancy and Robux verification
    - Directly triggers native MarketplaceService:PromptProductPurchase when stepping on Robux treadmills
    - Aligns player onto the conveyor belt facing North (+X axis) and plays realistic walk-in-place animation (Action4 priority)
    - Locks physical position on the belt during AFK grind with velocity damping
    - Detects player movement input (WASD / Thumbstick / Jump) to seamlessly dismount and resume normal gameplay
    - Listens for server-initiated dismount events to stay 100% in sync
    - Displays beautiful, colorful vibrant gradient pill notifications
]]

local CollectionService = game:GetService("CollectionService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local localPlayer = Players.LocalPlayer

local RUN_ANIMATION_FALLBACK_R15 = "http://www.roblox.com/asset/?id=507767714"
local RUN_ANIMATION_FALLBACK_R6 = "http://www.roblox.com/asset/?id=180426354"

-- Direction player should face while on the treadmill (North = +X in place coordinate system)
local NORTH_VECTOR = Vector3.new(1, 0, 0)

local TreadmillController = {}
TreadmillController.__index = TreadmillController

function TreadmillController.new(dataController: any, settingsController: any?, monetizationController: any?)
	local self = setmetatable({}, TreadmillController)
	self._dataController = dataController
	self._settingsController = settingsController
	self._monetizationController = monetizationController

	self._mountedTreadmillId = nil :: string?
	self._activeBeltPart = nil :: BasePart?
	self._activeAnimTrack = nil :: AnimationTrack?
	self._activeToastGui = nil :: GuiObject?
	self._lastInteractedBelt = nil :: BasePart?
	self._mountDebounce = 0
	self._connections = {} :: { RBXScriptConnection }

	self.Mounted = Signal.new() :: Signal.Signal<string>
	self.Dismounted = Signal.new() :: Signal.Signal<()>

	return self
end

function TreadmillController:Init(): ()
	-- Server-initiated dismount synchronization
	WorldRemotes.RequestTreadmillDismount.OnClientEvent:Connect(function()
		if self._mountedTreadmillId ~= nil then
			print("[TreadmillController] Received server dismount event. Synchronizing dismount...")
			self:Dismount()
		end
	end)

	-- Auto-mount upon completing a DevProduct purchase in-game
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, productId: number, isPurchased: boolean)
		if userId == localPlayer.UserId and isPurchased then
			print(`[TreadmillController] DevProduct purchase completed for Product {productId}!`)
			task.wait(0.5)
			if self._lastInteractedBelt and not self._mountedTreadmillId then
				self:_attemptMount(self._lastInteractedBelt)
			end
		end
	end)

	-- Auto-mount upon completing a GamePass purchase in-game
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, passId: number, isPurchased: boolean)
		if player == localPlayer and isPurchased then
			print(`[TreadmillController] GamePass purchase completed for Pass {passId}!`)
			task.wait(0.5)
			if self._lastInteractedBelt and not self._mountedTreadmillId then
				self:_attemptMount(self._lastInteractedBelt)
			end
		end
	end)
end

function TreadmillController:Start(): ()
	-- 1. Bind conveyor belts tagged by CollectionService
	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal("TreadmillBelt"):Connect(function(part)
			if part:IsA("BasePart") then
				self:_bindBelt(part)
			end
		end)
	)

	for _, part in CollectionService:GetTagged("TreadmillBelt") do
		if part:IsA("BasePart") then
			self:_bindBelt(part)
		end
	end

	-- 2. Scan Workspace.TreadMillIsland for any ConveyorBelt parts directly
	self:_scanWorkspaceBelts()

	table.insert(
		self._connections,
		Workspace.DescendantAdded:Connect(function(descendant)
			if descendant.Name == "ConveyorBelt" and descendant:IsA("BasePart") then
				self:_bindBelt(descendant)
			end
		end)
	)

	-- 3. Movement input detection for dismounting
	table.insert(
		self._connections,
		UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if gameProcessed then
				return
			end
			if self._mountedTreadmillId ~= nil then
				local inputType = input.UserInputType
				local keyCode = input.KeyCode

				if
					inputType == Enum.UserInputType.Keyboard
					and (
						keyCode == Enum.KeyCode.W
						or keyCode == Enum.KeyCode.A
						or keyCode == Enum.KeyCode.S
						or keyCode == Enum.KeyCode.D
						or keyCode == Enum.KeyCode.Space
						or keyCode == Enum.KeyCode.Up
						or keyCode == Enum.KeyCode.Down
						or keyCode == Enum.KeyCode.Left
						or keyCode == Enum.KeyCode.Right
					)
				then
					self:Dismount()
				elseif
					inputType == Enum.UserInputType.Gamepad1
					and (
						keyCode == Enum.KeyCode.Thumbstick1
						or keyCode == Enum.KeyCode.ButtonA
						or keyCode == Enum.KeyCode.DPadUp
						or keyCode == Enum.KeyCode.DPadDown
					)
				then
					self:Dismount()
				elseif inputType == Enum.UserInputType.Touch then
					self:Dismount()
				end
			end
		end)
	)

	-- 4. Heartbeat loop to maintain AFK grind position & velocity lock
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function(_dt)
			self:_checkDismountInput()
		end)
	)
end

function TreadmillController:_scanWorkspaceBelts(): ()
	local island = Workspace:FindFirstChild("TreadMillIsland", true) or Workspace:FindFirstChild("TreadmillIsland", true)
	if island then
		for _, desc in island:GetDescendants() do
			if desc:IsA("BasePart") and string.lower(desc.Name) == "conveyorbelt" then
				self:_bindBelt(desc)
			end
		end
	end
end

function TreadmillController:_bindBelt(beltPart: BasePart): ()
	table.insert(
		self._connections,
		beltPart.Touched:Connect(function(hit)
			if self._mountedTreadmillId ~= nil then
				return
			end

			local character = hit:FindFirstAncestorOfClass("Model")
			if character ~= localPlayer.Character then
				return
			end

			local now = os.clock()
			if (now - self._mountDebounce) < 1.0 then
				return
			end
			self._mountDebounce = now

			self:_attemptMount(beltPart)
		end)
	)
end

function TreadmillController:_attemptMount(beltPart: BasePart): ()
	self._lastInteractedBelt = beltPart
	local treadmillId = beltPart:GetAttribute("TreadmillId")
	if not treadmillId then
		local parent = beltPart.Parent
		treadmillId = parent and (parent:GetAttribute("TreadmillId") or parent.Name) or beltPart.Name
	end

	print(`[TreadmillController] Attempting to mount treadmill '{treadmillId}'...`)

	task.spawn(function()
		local response = WorldRemotes.RequestTreadmillMount:InvokeServer(treadmillId)
		if typeof(response) ~= "table" then
			warn("[TreadmillController] Invalid response from server for RequestTreadmillMount:", response)
			return
		end

		if response.success == true then
			self:_startAFKGrind(treadmillId, beltPart, response.stepsPerSecond or 4)
		else
			local isRobux = response.isRobux == true
			local targetId = response.devProductId

			-- Open native Roblox purchase modal with full diagnostics
			if isRobux and targetId and targetId > 0 then
				task.spawn(function()
					print(`\n========== [Treadmill Purchase Diagnostics] ==========`)
					print(`Target ID: {targetId} for Treadmill: {treadmillId}`)

					-- 1. Test InfoType.Product (Developer Product)
					local infoProdSuccess, prodInfo = pcall(function()
						return MarketplaceService:GetProductInfo(targetId, Enum.InfoType.Product)
					end)

					-- 2. Test InfoType.GamePass (Game Pass)
					local infoPassSuccess, passInfo = pcall(function()
						return MarketplaceService:GetProductInfo(targetId, Enum.InfoType.GamePass)
					end)

					print(`Developer Product lookup: success={infoProdSuccess}, info=`, prodInfo)
					print(`GamePass lookup: success={infoPassSuccess}, info=`, passInfo)

					if infoPassSuccess and passInfo and (not infoProdSuccess or (prodInfo and prodInfo.ProductType ~= "Developer Product")) then
						-- Check if already owned before prompting to prevent "You already own this item" error
						local alreadyOwns = false
						local checkOk, owns = pcall(function()
							return MarketplaceService:UserOwnsGamePassAsync(localPlayer.UserId, targetId)
						end)
						if checkOk and owns then
							alreadyOwns = true
						end

						if alreadyOwns then
							print(`[TreadmillController] Player already owns GamePass {targetId}! Retrying mount...`)
							task.wait(0.2)
							local retryRes = WorldRemotes.RequestTreadmillMount:InvokeServer(treadmillId)
							if retryRes and retryRes.success == true then
								self:_startAFKGrind(treadmillId, beltPart, retryRes.stepsPerSecond or 4)
								return
							end
						else
							print(`[TreadmillController] Detected GamePass ID {targetId}. Prompting purchase confirmation...`)
							if self._monetizationController then
								self._monetizationController:OpenPurchaseConfirmation(treadmillId, "Treadmill")
							else
								pcall(function()
									MarketplaceService:PromptGamePassPurchase(localPlayer, targetId)
								end)
							end
						end
					else
						print(`[TreadmillController] Prompting purchase confirmation for Developer Product ID {targetId}...`)
						if self._monetizationController then
							self._monetizationController:OpenPurchaseConfirmation(treadmillId, "Treadmill")
						else
							pcall(function()
								MarketplaceService:PromptProductPurchase(localPlayer, targetId)
							end)
						end
					end
					print(`====================================================\n`)
				end)
			end

			if response.message and response.message ~= "" then
				self:_showColorfulToast({
					Tag = if isRobux then "ROBUX TREADMILL" else "TREADMILL LOCKED",
					Title = response.message,
					Icon = if isRobux then "💎" else "🔒",
					GradientColor0 = if isRobux then Color3.fromRGB(240, 160, 0) else Color3.fromRGB(225, 45, 65),
					GradientColor1 = if isRobux then Color3.fromRGB(255, 210, 40) else Color3.fromRGB(255, 90, 110),
				})
			end
		end
	end)
end

--[[
    Extracts the character's active run/walk animation from the local Animate script
    or returns an official Roblox default run animation.
]]
local function getCharacterRunAnimation(character: Model): string
	local animateScript = character:FindFirstChild("Animate")
	if animateScript then
		local runObj = animateScript:FindFirstChild("run")
		if runObj then
			local runAnim = runObj:FindFirstChildOfClass("Animation") or runObj:FindFirstChild("RunAnim") :: Animation?
			if runAnim and runAnim.AnimationId ~= "" then
				return runAnim.AnimationId
			end
		end
		local walkObj = animateScript:FindFirstChild("walk")
		if walkObj then
			local walkAnim = walkObj:FindFirstChildOfClass("Animation") or walkObj:FindFirstChild("WalkAnim") :: Animation?
			if walkAnim and walkAnim.AnimationId ~= "" then
				return walkAnim.AnimationId
			end
		end
	end

	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.RigType == Enum.RigType.R6 then
		return RUN_ANIMATION_FALLBACK_R6
	else
		return RUN_ANIMATION_FALLBACK_R15
	end
end

function TreadmillController:_startAFKGrind(treadmillId: string, beltPart: BasePart, stepsPerSecond: number): ()
	self._mountedTreadmillId = treadmillId
	self._activeBeltPart = beltPart

	local character = localPlayer.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not rootPart or not humanoid then
		return
	end

	-- 1. Align character onto the center of the conveyor belt facing NORTH (+X)
	local topY = beltPart.Position.Y + (beltPart.Size.Y * 0.5)
	local hipHeight = humanoid.HipHeight > 0 and humanoid.HipHeight or 2.0
	local targetPos = Vector3.new(beltPart.Position.X, topY + hipHeight + 1.2, beltPart.Position.Z)
	local targetCFrame = CFrame.lookAt(targetPos, targetPos + NORTH_VECTOR)

	character:PivotTo(targetCFrame)
	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero

	-- 2. Lock physical movement on belt so character stays in place
	humanoid.WalkSpeed = 0
	humanoid.AutoRotate = false

	-- 3. Load and play walk-in-place animation on Humanoid.Animator
	local animator = humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		animator = Instance.new("Animator")
		animator.Parent = humanoid
	end

	local animId = getCharacterRunAnimation(character)
	local anim = Instance.new("Animation")
	anim.AnimationId = animId

	local success, track = pcall(function()
		return animator:LoadAnimation(anim)
	end)

	if success and track then
		track.Looped = true
		track.Priority = Enum.AnimationPriority.Action4 -- Highest priority to override core idle
		track:AdjustSpeed(math.clamp(1.0 + (stepsPerSecond * 0.05), 1.0, 2.5))
		track:Play(0.1)
		self._activeAnimTrack = track
		print(`[TreadmillController] Playing walk-in-place animation: {animId}`)
	else
		warn("[TreadmillController] Failed to load walk animation track:", track)
	end

	self.Mounted:Fire(treadmillId)
	self:_showColorfulToast({
		Tag = "⚡ AFK SPEED GRIND STARTED",
		Title = "Running in place! (Press WASD or Jump to exit)",
		Icon = "🏃",
		GradientColor0 = Color3.fromRGB(0, 165, 85),
		GradientColor1 = Color3.fromRGB(0, 220, 130),
	})
end

function TreadmillController:_checkDismountInput(): ()
	if not self._mountedTreadmillId then
		return
	end

	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local rootPart = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?

	if not character or not humanoid or not rootPart or humanoid.Health <= 0 then
		self:Dismount()
		return
	end

	-- Lock physical velocity while mounted to prevent accidental drift/pushing
	rootPart.AssemblyLinearVelocity = Vector3.zero
	rootPart.AssemblyAngularVelocity = Vector3.zero

	-- Check for player movement input (WASD / Thumbstick or Jump)
	local isMoving = humanoid.MoveDirection.Magnitude > 0.05
	local isJumping = humanoid.Jump or UserInputService:IsKeyDown(Enum.KeyCode.Space)

	if isMoving or isJumping then
		self:Dismount()
	end
end

function TreadmillController:Dismount(): ()
	if not self._mountedTreadmillId then
		return
	end

	local treadmillId = self._mountedTreadmillId
	self._mountedTreadmillId = nil
	self._activeBeltPart = nil

	-- 1. Stop walk animation
	if self._activeAnimTrack then
		self._activeAnimTrack:Stop(0.2)
		self._activeAnimTrack:Destroy()
		self._activeAnimTrack = nil
	end

	-- 2. Restore normal WalkSpeed & AutoRotate
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.AutoRotate = true
		local speedStat = self._dataController and self._dataController:GetSpeed() or 10
		local damping = self._settingsController and self._settingsController:GetSpeedScale() or 100
		humanoid.WalkSpeed = MathUtil.calculateWalkSpeed(speedStat, damping)
	end

	-- 3. Notify server
	WorldRemotes.RequestTreadmillDismount:FireServer()

	self.Dismounted:Fire()
	self:_showColorfulToast({
		Tag = "🛑 TREADMILL DISMOUNTED",
		Title = "Resumed normal running.",
		Icon = "👟",
		GradientColor0 = Color3.fromRGB(0, 130, 225),
		GradientColor1 = Color3.fromRGB(40, 185, 255),
	})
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
function TreadmillController:_showColorfulToast(toast: ColorfulToastConfig): ()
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
	card.Name = "TreadmillToastCard"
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

function TreadmillController:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	self.Mounted:Destroy()
	self.Dismounted:Destroy()
end

return TreadmillController
