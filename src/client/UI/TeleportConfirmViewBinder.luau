--!strict
--[[
    TeleportConfirmViewBinder.luau
    Authoritative View Binder for Teleport Confirmation Dialogs & Full-Screen Flash Transition.
    - Hybrid binder: connects seamlessly to custom Studio UI if present, or creates a polished procedural modal
    - Responsive scaling across mobile, tablet, and desktop
    - Displays prompt: "Are you sure you want to go to [Destination]?" with YES / NO buttons
    - YES: Plays click sound, triggers white screen flash transition, and executes authoritative server teleport
    - NO: Plays click sound, closes modal, and applies a 3.0s rejection debounce
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local PortalConfig = require(ReplicatedStorage.Shared.Config.PortalConfig)
local ModalUtil = require(script.Parent.ModalUtil)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)

local localPlayer = Players.LocalPlayer

local TeleportConfirmViewBinder = {}
TeleportConfirmViewBinder.__index = TeleportConfirmViewBinder

function TeleportConfirmViewBinder.new(zoneController: any?)
	local self = setmetatable({}, TeleportConfirmViewBinder)
	self._zoneController = zoneController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- Studio UI references
	self._screenGui = nil :: ScreenGui?
	self._modalFrame = nil :: GuiObject?
	self._promptLabel = nil :: TextLabel?
	self._yesButton = nil :: GuiButton?
	self._noButton = nil :: GuiButton?
	self._closeButton = nil :: GuiButton?
	self._yesConn = nil :: RBXScriptConnection?
	self._noConn = nil :: RBXScriptConnection?
	self._closeConn = nil :: RBXScriptConnection?

	-- Transition ScreenGui
	self._transitionGui = nil :: ScreenGui?
	self._flashFrame = nil :: Frame?

	-- Active prompt state
	self._activeRoute = nil :: PortalConfig.PortalRoute?
	self._onConfirmed = nil :: (() -> ())?
	self._onCancelled = nil :: (() -> ())?
	self._lastRejectionTime = {} :: { [string]: number }
	self._isTeleporting = false

	return self
end

function TeleportConfirmViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
	self:_setupTransitionGui()
	self:_attemptBind()

	-- Rebind on character spawn
	table.insert(
		self._connections,
		localPlayer.CharacterAdded:Connect(function()
			task.defer(function()
				self:_setupTransitionGui()
				self:_attemptBind()
			end)
		end)
	)

	-- Dynamic DescendantAdded for Studio UI
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("ScreenGui") or descendant:IsA("GuiObject") then
				local nameLower = string.lower(descendant.Name)
				if string.find(nameLower, "teleport") or string.find(nameLower, "confirm") or string.find(nameLower, "portal") then
					task.defer(function()
						self:_attemptBind()
					end)
				end
			end
		end)
	)

	-- Listen for server-confirmed portal teleport events
	table.insert(
		self._connections,
		WorldRemotes.PortalTeleportedEvent.OnClientEvent:Connect(function(targetZone: string)
			print(`[TeleportConfirmViewBinder] Server confirmed teleport to zone '{targetZone}'.`)
			if self._zoneController then
				self._zoneController:SetActiveZone(targetZone)
			end
		end)
	)
end

function TeleportConfirmViewBinder:Start(): ()
	self:_attemptBind()
end

--[[
    Creates or reuses the high-display-order transition ScreenGui for full-screen white flash effects.
]]
function TeleportConfirmViewBinder:_setupTransitionGui(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	local existing = playerGui:FindFirstChild("SpeedMonsterTransitionGui") :: ScreenGui?
	if existing then
		self._transitionGui = existing
		self._flashFrame = existing:FindFirstChild("FlashFrame") :: Frame?
		return
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "SpeedMonsterTransitionGui"
	screenGui.DisplayOrder = 999
	screenGui.IgnoreGuiInset = true
	screenGui.ResetOnSpawn = false
	screenGui.Enabled = true
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.Parent = playerGui

	local flashFrame = Instance.new("Frame")
	flashFrame.Name = "FlashFrame"
	flashFrame.Size = UDim2.new(1, 0, 1, 0)
	flashFrame.Position = UDim2.new(0, 0, 0, 0)
	flashFrame.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
	flashFrame.BackgroundTransparency = 1.0
	flashFrame.BorderSizePixel = 0
	flashFrame.ZIndex = 1000
	flashFrame.Parent = screenGui

	self._transitionGui = screenGui
	self._flashFrame = flashFrame
end

--[[
    Plays a smooth full-screen white flash transition with a callback triggered at peak opacity.
]]
function TeleportConfirmViewBinder:PlayFlashTransition(onPeak: (() -> ())?): ()
	self:_setupTransitionGui()
	local frame = self._flashFrame
	if not frame then
		if onPeak then
			onPeak()
		end
		return
	end

	-- Flash In (Transparency 1 -> 0 over 0.15s)
	frame.BackgroundTransparency = 1.0
	local flashIn = TweenService:Create(frame, TweenInfo.new(0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundTransparency = 0.0,
	})

	flashIn.Completed:Once(function()
		if onPeak then
			onPeak()
		end
		-- Flash Out (Transparency 0 -> 1 over 0.28s)
		task.wait(0.05)
		local flashOut = TweenService:Create(frame, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			BackgroundTransparency = 1.0,
		})
		flashOut:Play()
	end)

	flashIn:Play()
end

--[[
    Attempts to discover pre-made Studio confirmation UI (TeleportConfirm -> TeleportFromPortalFrame) or creates procedural UI.
]]
function TeleportConfirmViewBinder:_attemptBind(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	-- 1. Search for custom Studio GUI
	local candidates = {
		"TeleportConfirm",
		"TeleportConfirmGui",
		"TeleportPromptGui",
		"TeleportPrompt",
		"TeleportDialog",
		"PortalConfirmGui",
		"PortalConfirm",
		"ConfirmDialog",
	}

	local foundGui: ScreenGui? = nil
	for _, name in ipairs(candidates) do
		local g = playerGui:FindFirstChild(name)
		if g and g:IsA("ScreenGui") then
			foundGui = g
			break
		end
	end

	if foundGui then
		foundGui.ResetOnSpawn = false
		foundGui.Enabled = true
		self._screenGui = foundGui

		local modalFrame = foundGui:FindFirstChild("TeleportFromPortalFrame", true)
			or foundGui:FindFirstChild("ModalFrame", true)
			or foundGui:FindFirstChild("Frame", true)
			or foundGui:FindFirstChildWhichIsA("Frame", true)

		if modalFrame and modalFrame:IsA("GuiObject") then
			self._modalFrame = modalFrame

			-- Find TextLabel: Check inside ImageLabel first (user's exact hierarchy), then fallbacks
			local promptLabel: TextLabel? = nil
			local imgLabel = modalFrame:FindFirstChild("ImageLabel", true)
			if imgLabel then
				promptLabel = imgLabel:FindFirstChild("TextLabel", true) :: TextLabel?
					or imgLabel:FindFirstChildOfClass("TextLabel")
			end
			if not promptLabel then
				promptLabel = modalFrame:FindFirstChild("TextLabel", true) :: TextLabel?
					or modalFrame:FindFirstChild("PromptLabel", true) :: TextLabel?
					or modalFrame:FindFirstChild("Prompt", true) :: TextLabel?
					or modalFrame:FindFirstChild("Message", true) :: TextLabel?
					or modalFrame:FindFirstChild("Title", true) :: TextLabel?
					or modalFrame:FindFirstChildOfClass("TextLabel")
			end
			if promptLabel and promptLabel:IsA("TextLabel") then
				self._promptLabel = promptLabel
			end

			-- Find YesButton
			local yesBtn = modalFrame:FindFirstChild("YesButton", true)
				or modalFrame:FindFirstChild("Yes", true)
				or modalFrame:FindFirstChild("ConfirmButton", true)
				or modalFrame:FindFirstChild("Confirm", true)
			if yesBtn and yesBtn:IsA("GuiButton") then
				if self._yesConn then
					self._yesConn:Disconnect()
					self._yesConn = nil
				end
				self._yesButton = yesBtn
				self._yesConn = yesBtn.Activated:Connect(function()
					self:_onYesClicked()
				end)
			end

			-- Find NoButton
			local noBtn = modalFrame:FindFirstChild("NoButton", true)
				or modalFrame:FindFirstChild("No", true)
				or modalFrame:FindFirstChild("CancelButton", true)
				or modalFrame:FindFirstChild("Cancel", true)
			if noBtn and noBtn:IsA("GuiButton") then
				if self._noConn then
					self._noConn:Disconnect()
					self._noConn = nil
				end
				self._noButton = noBtn
				self._noConn = noBtn.Activated:Connect(function()
					self:_onNoClicked()
				end)
			end

			-- Find optional CloseButton
			local closeBtn = modalFrame:FindFirstChild("Close", true) or modalFrame:FindFirstChild("Exit", true) or modalFrame:FindFirstChild("CloseButton", true)
			if closeBtn and closeBtn:IsA("GuiButton") then
				if self._closeConn then
					self._closeConn:Disconnect()
					self._closeConn = nil
				end
				self._closeButton = closeBtn
				self._closeConn = closeBtn.Activated:Connect(function()
					self:_onNoClicked()
				end)
			end

			-- Ensure modal starts hidden until prompted
			modalFrame.Visible = false
			return
		end
	end

	-- 2. If no Studio UI found, build procedural modal
	self:_buildProceduralModal()
end

--[[
    Constructs a polished, responsive procedural confirmation dialog matching roblox-ui-design.
]]
function TeleportConfirmViewBinder:_buildProceduralModal(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	local existingGui = playerGui:FindFirstChild("SpeedMonsterTeleportGui") :: ScreenGui?
	if existingGui then
		self._screenGui = existingGui
		self._modalFrame = existingGui:FindFirstChild("Card") :: GuiObject?
		return
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "SpeedMonsterTeleportGui"
	screenGui.DisplayOrder = 900
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.IgnoreGuiInset = true
	screenGui.Enabled = true
	screenGui.Parent = playerGui
	self._screenGui = screenGui

	-- Modal Card Frame
	local card = Instance.new("Frame")
	card.Name = "Card"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.new(0.5, 0, 0.5, 0)
	card.Size = UDim2.new(0, 440, 0, 230)
	card.BackgroundColor3 = Color3.fromRGB(24, 28, 42)
	card.BackgroundTransparency = 0.05
	card.Visible = false
	card.ZIndex = 100
	card.Parent = screenGui
	self._modalFrame = card

	local cardCorner = Instance.new("UICorner")
	cardCorner.CornerRadius = UDim.new(0, 18)
	cardCorner.Parent = card

	local cardStroke = Instance.new("UIStroke")
	cardStroke.Thickness = 3
	cardStroke.Color = Color3.fromRGB(60, 130, 245)
	cardStroke.Transparency = 0.2
	cardStroke.Parent = card

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 1.0
	uiScale.Parent = card

	-- Responsive scale constraint for mobile / small viewports
	local function adjustScale()
		local viewport = Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize or Vector2.new(1920, 1080)
		if viewport.X < 600 then
			uiScale.Scale = math.clamp(viewport.X / 500, 0.72, 1.0)
		else
			uiScale.Scale = 1.0
		end
	end
	adjustScale()
	if Workspace.CurrentCamera then
		Workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(adjustScale)
	end

	-- Top Header Badge
	local headerBadge = Instance.new("Frame")
	headerBadge.Name = "HeaderBadge"
	headerBadge.AnchorPoint = Vector2.new(0.5, 0)
	headerBadge.Position = UDim2.new(0.5, 0, 0, -18)
	headerBadge.Size = UDim2.new(0, 200, 0, 36)
	headerBadge.BackgroundColor3 = Color3.fromRGB(0, 140, 255)
	headerBadge.ZIndex = 102
	headerBadge.Parent = card

	local badgeCorner = Instance.new("UICorner")
	badgeCorner.CornerRadius = UDim.new(0, 12)
	badgeCorner.Parent = headerBadge

	local badgeGradient = Instance.new("UIGradient")
	badgeGradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(40, 180, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(0, 110, 240)),
	})
	badgeGradient.Rotation = 90
	badgeGradient.Parent = headerBadge

	local badgeStroke = Instance.new("UIStroke")
	badgeStroke.Thickness = 2
	badgeStroke.Color = Color3.fromRGB(255, 255, 255)
	badgeStroke.Transparency = 0.3
	badgeStroke.Parent = headerBadge

	local headerLabel = Instance.new("TextLabel")
	headerLabel.Name = "HeaderLabel"
	headerLabel.Size = UDim2.new(1, 0, 1, 0)
	headerLabel.BackgroundTransparency = 1
	headerLabel.Font = Enum.Font.FredokaOne
	headerLabel.TextSize = 16
	headerLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	headerLabel.Text = "PORTAL TELEPORT"
	headerLabel.ZIndex = 103
	headerLabel.Parent = headerBadge

	local headerStroke = Instance.new("UIStroke")
	headerStroke.Thickness = 1.8
	headerStroke.Color = Color3.fromRGB(10, 25, 60)
	headerStroke.Parent = headerLabel

	-- Close 'X' Button in Top Right
	local closeBtn = Instance.new("TextButton")
	closeBtn.Name = "CloseButton"
	closeBtn.AnchorPoint = Vector2.new(1, 0)
	closeBtn.Position = UDim2.new(1, -12, 0, 10)
	closeBtn.Size = UDim2.new(0, 30, 0, 30)
	closeBtn.BackgroundColor3 = Color3.fromRGB(50, 55, 75)
	closeBtn.Font = Enum.Font.FredokaOne
	closeBtn.TextSize = 16
	closeBtn.TextColor3 = Color3.fromRGB(220, 220, 230)
	closeBtn.Text = "X"
	closeBtn.ZIndex = 104
	closeBtn.Parent = card
	self._closeButton = closeBtn

	local closeCorner = Instance.new("UICorner")
	closeCorner.CornerRadius = UDim.new(1, 0)
	closeCorner.Parent = closeBtn

	closeBtn.Activated:Connect(function()
		self:_onNoClicked()
	end)

	-- Question Prompt Label
	local promptLabel = Instance.new("TextLabel")
	promptLabel.Name = "PromptLabel"
	promptLabel.Position = UDim2.new(0, 24, 0, 38)
	promptLabel.Size = UDim2.new(1, -48, 0, 96)
	promptLabel.BackgroundTransparency = 1
	promptLabel.Font = Enum.Font.FredokaOne
	promptLabel.TextSize = 20
	promptLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	promptLabel.TextWrapped = true
	promptLabel.Text = "Are you sure you want to go to the Frost Obby?"
	promptLabel.ZIndex = 102
	promptLabel.Parent = card
	self._promptLabel = promptLabel

	local promptStroke = Instance.new("UIStroke")
	promptStroke.Thickness = 2
	promptStroke.Color = Color3.fromRGB(12, 16, 28)
	promptStroke.Parent = promptLabel

	-- Buttons Container (Side by Side)
	local buttonContainer = Instance.new("Frame")
	buttonContainer.Name = "ButtonContainer"
	buttonContainer.Position = UDim2.new(0, 24, 1, -72)
	buttonContainer.Size = UDim2.new(1, -48, 0, 52)
	buttonContainer.BackgroundTransparency = 1
	buttonContainer.ZIndex = 102
	buttonContainer.Parent = card

	-- 1. NO Button (Red / Cancel)
	local noBtn = Instance.new("TextButton")
	noBtn.Name = "NoButton"
	noBtn.Size = UDim2.new(0.47, 0, 1, 0)
	noBtn.Position = UDim2.new(0, 0, 0, 0)
	noBtn.BackgroundColor3 = Color3.fromRGB(225, 45, 65)
	noBtn.Font = Enum.Font.FredokaOne
	noBtn.TextSize = 18
	noBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	noBtn.Text = "NO"
	noBtn.ZIndex = 103
	noBtn.Parent = buttonContainer
	self._noButton = noBtn

	local noCorner = Instance.new("UICorner")
	noCorner.CornerRadius = UDim.new(0, 12)
	noCorner.Parent = noBtn

	local noGradient = Instance.new("UIGradient")
	noGradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 80, 100)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 30, 50)),
	})
	noGradient.Rotation = 90
	noGradient.Parent = noBtn

	local noStroke = Instance.new("UIStroke")
	noStroke.Thickness = 2
	noStroke.Color = Color3.fromRGB(255, 255, 255)
	noStroke.Transparency = 0.4
	noStroke.Parent = noBtn

	local noTextStroke = Instance.new("UIStroke")
	noTextStroke.Thickness = 1.8
	noTextStroke.Color = Color3.fromRGB(60, 10, 20)
	noTextStroke.Parent = noBtn

	noBtn.Activated:Connect(function()
		self:_onNoClicked()
	end)

	-- 2. YES Button (Green / Travel)
	local yesBtn = Instance.new("TextButton")
	yesBtn.Name = "YesButton"
	yesBtn.Size = UDim2.new(0.47, 0, 1, 0)
	yesBtn.Position = UDim2.new(0.53, 0, 0, 0)
	yesBtn.BackgroundColor3 = Color3.fromRGB(0, 180, 80)
	yesBtn.Font = Enum.Font.FredokaOne
	yesBtn.TextSize = 18
	yesBtn.TextColor3 = Color3.fromRGB(255, 255, 255)
	yesBtn.Text = "YES"
	yesBtn.ZIndex = 103
	yesBtn.Parent = buttonContainer
	self._yesButton = yesBtn

	local yesCorner = Instance.new("UICorner")
	yesCorner.CornerRadius = UDim.new(0, 12)
	yesCorner.Parent = yesBtn

	local yesGradient = Instance.new("UIGradient")
	yesGradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(30, 230, 120)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(0, 150, 60)),
	})
	yesGradient.Rotation = 90
	yesGradient.Parent = yesBtn

	local yesStroke = Instance.new("UIStroke")
	yesStroke.Thickness = 2
	yesStroke.Color = Color3.fromRGB(255, 255, 255)
	yesStroke.Transparency = 0.4
	yesStroke.Parent = yesBtn

	local yesTextStroke = Instance.new("UIStroke")
	yesTextStroke.Thickness = 1.8
	yesTextStroke.Color = Color3.fromRGB(10, 50, 20)
	yesTextStroke.Parent = yesBtn

	yesBtn.Activated:Connect(function()
		self:_onYesClicked()
	end)
end

--[[
    Opens the confirmation dialog for a specific portal route.
]]
function TeleportConfirmViewBinder:PromptTeleport(
	route: PortalConfig.PortalRoute,
	onConfirmed: (() -> ())?,
	onCancelled: (() -> ())?
): ()
	if self._isTeleporting then
		return
	end

	-- Check rejection cooldown
	local now = os.clock()
	local lastRejection = self._lastRejectionTime[route.Id] or 0
	if (now - lastRejection) < PortalConfig.REJECTION_DEBOUNCE_SECONDS then
		return
	end

	self._activeRoute = route
	self._onConfirmed = onConfirmed
	self._onCancelled = onCancelled

	if not self._modalFrame or not self._modalFrame.Parent then
		self:_attemptBind()
	end

	if self._promptLabel then
		self._promptLabel.Text = route.PromptText or `Are you sure you want to go to {route.DisplayName}?`
	end

	if self._modalFrame then
		if self._screenGui and self._screenGui.Name == "SpeedMonsterTeleportGui" then
			ModalUtil.open(self._modalFrame)
		else
			self._modalFrame.Visible = true
			if self._screenGui then
				self._screenGui.Enabled = true
			end
		end
	end
end

--[[
    Handles click on "YES" button.
]]
function TeleportConfirmViewBinder:_onYesClicked(): ()
	local route = self._activeRoute
	if not route or self._isTeleporting then
		return
	end
	self._isTeleporting = true

	SoundUtil.playSound("ClickOnUi")
	if self._modalFrame then
		if self._screenGui and self._screenGui.Name == "SpeedMonsterTeleportGui" then
			ModalUtil.close(self._modalFrame)
		else
			self._modalFrame.Visible = false
		end
	end

	-- Play white flash transition effect
	self:PlayFlashTransition(function()
		-- Authoritative server teleport
		local result = WorldRemotes.RequestPortalTeleport:InvokeServer(route.Id)
		if typeof(result) == "table" and result.success == true then
			local targetZone = result.targetZone or route.TargetZone
			if self._zoneController then
				self._zoneController:SetActiveZone(targetZone)
			end
		end

		if self._onConfirmed then
			self._onConfirmed()
		end

		self._isTeleporting = false
		self._activeRoute = nil
	end)
end

--[[
    Handles click on "NO" / Cancel / Close button.
]]
function TeleportConfirmViewBinder:_onNoClicked(): ()
	local route = self._activeRoute
	if route then
		self._lastRejectionTime[route.Id] = os.clock()
	end

	SoundUtil.playSound("ClickOnUi")
	if self._modalFrame then
		if self._screenGui and self._screenGui.Name == "SpeedMonsterTeleportGui" then
			ModalUtil.close(self._modalFrame)
		else
			self._modalFrame.Visible = false
		end
	end

	if self._onCancelled then
		self._onCancelled()
	end

	self._activeRoute = nil
end

--[[
    Checks if a portal route is currently on rejection cooldown.
]]
function TeleportConfirmViewBinder:IsOnRejectionCooldown(routeId: string): boolean
	local lastRejection = self._lastRejectionTime[routeId] or 0
	return (os.clock() - lastRejection) < PortalConfig.REJECTION_DEBOUNCE_SECONDS
end

--[[
    Applies an explicit arrival lock to prevent immediate exit prompt when spawning at an entry portal.
]]
function TeleportConfirmViewBinder:ApplyArrivalDebounce(routeId: string, duration: number?): ()
	self._lastRejectionTime[routeId] = os.clock() + ((duration or PortalConfig.ENTRY_ARRIVAL_LOCK_SECONDS) - PortalConfig.REJECTION_DEBOUNCE_SECONDS)
end

function TeleportConfirmViewBinder:Destroy(): ()
	for _, conn in ipairs(self._connections) do
		conn:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._lastRejectionTime)

	if self._yesConn then
		self._yesConn:Disconnect()
		self._yesConn = nil
	end
	if self._noConn then
		self._noConn:Disconnect()
		self._noConn = nil
	end
	if self._closeConn then
		self._closeConn:Disconnect()
		self._closeConn = nil
	end

	if self._screenGui and self._screenGui.Name == "SpeedMonsterTeleportGui" then
		self._screenGui:Destroy()
	end
	if self._transitionGui then
		self._transitionGui:Destroy()
	end
end

return TeleportConfirmViewBinder
