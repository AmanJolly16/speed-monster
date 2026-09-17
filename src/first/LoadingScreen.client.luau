--!strict
--[[
    LoadingScreen.client.luau
    ReplicatedFirst early-stage asset preloader and branded loading screen for SpeedMonster.
    Dismisses Roblox default loading spinner, displays a custom responsive splash screen
    with the custom background (rbxassetid://75646143054452), crawls all raw asset URLs,
    preloads all UI textures, audio, and particles via ContentProvider:PreloadAsync,
    executes background UI warm-up across all modal frames, and smoothly fades into the game.
    
    Guarantees strictly monotonic progress: progress ONLY advances forward from 0% -> 100%
    and NEVER resets, jumps backwards, or bounces.
]]

local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ContentProvider = game:GetService("ContentProvider")
local TweenService = game:GetService("TweenService")
local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")

-- 1. Immediately dismiss Roblox default low-res loading screen
pcall(function()
	ReplicatedFirst:RemoveDefaultLoadingScreen()
end)

-- 2. Enforce Landscape orientation for mobile devices
pcall(function()
	StarterGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
end)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:WaitForChild("PlayerGui", 10) :: PlayerGui?
if not playerGui then
	playerGui = localPlayer:FindFirstChildOfClass("PlayerGui")
end

if playerGui then
	pcall(function()
		playerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
	end)
end

-- Temporarily hide CoreGui while loading
pcall(function()
	StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, false)
end)

-- 3. Asset Registry for Preloading
local BACKGROUND_ASSET_ID = "rbxassetid://75646143054452"
local MIN_LOADING_TIME = 2.8

local CORE_ASSET_IDS: { string } = {
	BACKGROUND_ASSET_ID,
	-- Audio Assets
	"rbxassetid://5153734608", -- LevelUp / Rebirth
	"rbxassetid://9069609200", -- Pickup / Reward chime
	"rbxassetid://6895079853", -- UI Click / Wheel tick
	"rbxassetid://9114223170", -- Ramp jump / Countdown chime
	-- Quest Icons
	"rbxassetid://139677123216321", -- Ramps Icon
	"rbxassetid://122153682917865", -- Hoops Icon
	"rbxassetid://139861420653800", -- Playtime Icon
	"rbxassetid://99216454320853",  -- Speed Icon
	"rbxassetid://72566372852000",  -- Races Icon
	-- Particle & World Textures
	"rbxassetid://6034177478", -- Sparks / Orbs
	"rbxassetid://243098098",  -- Plasma Aura
	"rbxassetid://9068037389", -- Race Checkered Finish Line
	"rbxassetid://6014261993", -- Soft Drop Shadow
}

local TIPS: { string } = {
	"⚡ Tip: Step on Shoe Pads to equip massive Speed multipliers!",
	"🌀 Tip: Jump through air Hoops to supercharge your Speed instantly!",
	"🏎️ Tip: Join the Race every 2 minutes to win huge Gem jackpots!",
	"🔥 Tip: Rebirth when you max your level to unlock OP multiplier boosts!",
	"🎡 Tip: Spin the Fortune Wheel every 12 hours for rare trails & auras!",
	"💎 Tip: Complete daily quests and open world chests for free Gems!",
}

-- 4. Construct Modern Polished Loading Screen UI
local screenGui = Instance.new("ScreenGui")
screenGui.Name = "SpeedMonsterLoadingScreen"
screenGui.DisplayOrder = 999999
screenGui.IgnoreGuiInset = true
screenGui.ScreenInsets = Enum.ScreenInsets.None
screenGui.ResetOnSpawn = false
screenGui:SetAttribute("PreloadStarted", true)

local rootContainer = Instance.new("CanvasGroup")
rootContainer.Name = "RootContainer"
rootContainer.Size = UDim2.new(1, 0, 1, 0)
rootContainer.Position = UDim2.new(0.5, 0, 0.5, 0)
rootContainer.AnchorPoint = Vector2.new(0.5, 0.5)
rootContainer.BackgroundColor3 = Color3.fromRGB(10, 8, 20)
rootContainer.BorderSizePixel = 0
rootContainer.GroupTransparency = 0
rootContainer.Parent = screenGui

-- Fullscreen Background Image
local bgImage = Instance.new("ImageLabel")
bgImage.Name = "BackgroundImage"
bgImage.Size = UDim2.new(1, 0, 1, 0)
bgImage.Position = UDim2.new(0.5, 0, 0.5, 0)
bgImage.AnchorPoint = Vector2.new(0.5, 0.5)
bgImage.BackgroundTransparency = 1
bgImage.Image = BACKGROUND_ASSET_ID
bgImage.ScaleType = Enum.ScaleType.Crop
bgImage.Parent = rootContainer

-- Vignette / Dark Contrast Overlay
local vignette = Instance.new("Frame")
vignette.Name = "VignetteOverlay"
vignette.Size = UDim2.new(1, 0, 1, 0)
vignette.Position = UDim2.new(0.5, 0, 0.5, 0)
vignette.AnchorPoint = Vector2.new(0.5, 0.5)
vignette.BackgroundColor3 = Color3.fromRGB(5, 5, 12)
vignette.BackgroundTransparency = 0.35
vignette.BorderSizePixel = 0
vignette.Parent = rootContainer

local vignetteGradient = Instance.new("UIGradient")
vignetteGradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(0, 0, 0)),
	ColorSequenceKeypoint.new(0.5, Color3.fromRGB(15, 10, 25)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(0, 0, 0)),
})
vignetteGradient.Rotation = 90
vignetteGradient.Parent = vignette

-- Content Wrapper
local content = Instance.new("Frame")
content.Name = "Content"
content.Size = UDim2.new(1, 0, 1, 0)
content.Position = UDim2.new(0.5, 0, 0.5, 0)
content.AnchorPoint = Vector2.new(0.5, 0.5)
content.BackgroundTransparency = 1
content.Parent = rootContainer

-- Title: SPEED LEGENDS X
local title = Instance.new("TextLabel")
title.Name = "Title"
title.Size = UDim2.new(0.65, 0, 0.14, 0)
title.Position = UDim2.new(0.5, 0, 0.22, 0)
title.AnchorPoint = Vector2.new(0.5, 0.5)
title.BackgroundTransparency = 1
title.Font = Enum.Font.FredokaOne
title.Text = "SPEED LEGENDS X"
title.TextColor3 = Color3.fromRGB(255, 255, 255)
title.TextScaled = true
title.Parent = content

local titleStroke = Instance.new("UIStroke")
titleStroke.Color = Color3.fromRGB(10, 10, 25)
titleStroke.Thickness = 4.5
titleStroke.Parent = title

local titleGradient = Instance.new("UIGradient")
titleGradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 230, 80)),
	ColorSequenceKeypoint.new(0.45, Color3.fromRGB(255, 160, 40)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 75, 40)),
})
titleGradient.Rotation = 90
titleGradient.Parent = title

-- Title Subtitle
local subtitle = Instance.new("TextLabel")
subtitle.Name = "Subtitle"
subtitle.Size = UDim2.new(0.5, 0, 0.045, 0)
subtitle.Position = UDim2.new(0.5, 0, 0.32, 0)
subtitle.AnchorPoint = Vector2.new(0.5, 0.5)
subtitle.BackgroundTransparency = 1
subtitle.Font = Enum.Font.GothamBold
subtitle.Text = "BECOME THE FASTEST RUNNER IN THE UNIVERSE"
subtitle.TextColor3 = Color3.fromRGB(200, 235, 255)
subtitle.TextScaled = true
subtitle.Parent = content

local subStroke = Instance.new("UIStroke")
subStroke.Color = Color3.fromRGB(0, 0, 0)
subStroke.Thickness = 2
subStroke.Parent = subtitle

-- Status Label
local statusLabel = Instance.new("TextLabel")
statusLabel.Name = "StatusLabel"
statusLabel.Size = UDim2.new(0.5, 0, 0.038, 0)
statusLabel.Position = UDim2.new(0.5, 0, 0.72, 0)
statusLabel.AnchorPoint = Vector2.new(0.5, 0.5)
statusLabel.BackgroundTransparency = 1
statusLabel.Font = Enum.Font.GothamBold
statusLabel.Text = "Preloading game assets & audio..."
statusLabel.TextColor3 = Color3.fromRGB(180, 220, 255)
statusLabel.TextScaled = true
statusLabel.Parent = content

local statusStroke = Instance.new("UIStroke")
statusStroke.Color = Color3.fromRGB(0, 0, 0)
statusStroke.Thickness = 2
statusStroke.Parent = statusLabel

-- Progress Bar Container (Rounded Pill)
local barContainer = Instance.new("Frame")
barContainer.Name = "ProgressBarContainer"
barContainer.Size = UDim2.new(0.48, 0, 0.045, 0)
barContainer.Position = UDim2.new(0.5, 0, 0.78, 0)
barContainer.AnchorPoint = Vector2.new(0.5, 0.5)
barContainer.BackgroundColor3 = Color3.fromRGB(15, 18, 32)
barContainer.BackgroundTransparency = 0.2
barContainer.BorderSizePixel = 0
barContainer.ClipsDescendants = true
barContainer.Parent = content

local barCorner = Instance.new("UICorner")
barCorner.CornerRadius = UDim.new(1, 0)
barCorner.Parent = barContainer

local barStroke = Instance.new("UIStroke")
barStroke.Color = Color3.fromRGB(0, 210, 255)
barStroke.Thickness = 2.5
barStroke.Transparency = 0.25
barStroke.Parent = barContainer

-- Progress Fill
local barFill = Instance.new("Frame")
barFill.Name = "ProgressBarFill"
barFill.Size = UDim2.new(0, 0, 1, 0)
barFill.Position = UDim2.new(0, 0, 0, 0)
barFill.BackgroundColor3 = Color3.fromRGB(255, 255, 255)
barFill.BorderSizePixel = 0
barFill.Parent = barContainer

local fillCorner = Instance.new("UICorner")
fillCorner.CornerRadius = UDim.new(1, 0)
fillCorner.Parent = barFill

local fillGradient = Instance.new("UIGradient")
fillGradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(0, 255, 200)),
	ColorSequenceKeypoint.new(0.6, Color3.fromRGB(0, 180, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(0, 120, 255)),
})
fillGradient.Parent = barFill

-- Progress Text (Inside Bar)
local percentLabel = Instance.new("TextLabel")
percentLabel.Name = "PercentLabel"
percentLabel.Size = UDim2.new(1, 0, 1, 0)
percentLabel.Position = UDim2.new(0.5, 0, 0.5, 0)
percentLabel.AnchorPoint = Vector2.new(0.5, 0.5)
percentLabel.BackgroundTransparency = 1
percentLabel.Font = Enum.Font.FredokaOne
percentLabel.Text = "0%"
percentLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
percentLabel.TextSize = 18
percentLabel.Parent = barContainer

local percentStroke = Instance.new("UIStroke")
percentStroke.Color = Color3.fromRGB(0, 0, 0)
percentStroke.Thickness = 2.5
percentStroke.Parent = percentLabel

-- Tips Label (Cycling)
local tipLabel = Instance.new("TextLabel")
tipLabel.Name = "TipLabel"
tipLabel.Size = UDim2.new(0.6, 0, 0.04, 0)
tipLabel.Position = UDim2.new(0.5, 0, 0.88, 0)
tipLabel.AnchorPoint = Vector2.new(0.5, 0.5)
tipLabel.BackgroundTransparency = 1
tipLabel.Font = Enum.Font.GothamMedium
tipLabel.Text = TIPS[1]
tipLabel.TextColor3 = Color3.fromRGB(255, 240, 180)
tipLabel.TextScaled = true
tipLabel.Parent = content

local tipStroke = Instance.new("UIStroke")
tipStroke.Color = Color3.fromRGB(0, 0, 0)
tipStroke.Thickness = 2
tipStroke.Parent = tipLabel

-- Mount to PlayerGui
if playerGui then
	screenGui.Parent = playerGui
else
	screenGui.Parent = localPlayer:WaitForChild("PlayerGui")
end

-- 5. Animated Visual Effects
-- Title Breathing Pulse
task.spawn(function()
	while screenGui.Parent do
		local pulseUp = TweenService:Create(title, TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
			Size = UDim2.new(0.68, 0, 0.145, 0),
		})
		pulseUp:Play()
		pulseUp.Completed:Wait()

		if not screenGui.Parent then break end

		local pulseDown = TweenService:Create(title, TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut), {
			Size = UDim2.new(0.65, 0, 0.14, 0),
		})
		pulseDown:Play()
		pulseDown.Completed:Wait()
	end
end)

-- Cycling Tips
task.spawn(function()
	local tipIndex = 1
	while screenGui.Parent do
		task.wait(2.8)
		if not screenGui.Parent then break end

		local fadeOut = TweenService:Create(tipLabel, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			TextTransparency = 1,
		})
		local fadeOutStroke = TweenService:Create(tipStroke, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Transparency = 1,
		})
		fadeOut:Play()
		fadeOutStroke:Play()
		fadeOut.Completed:Wait()

		tipIndex = (tipIndex % #TIPS) + 1
		tipLabel.Text = TIPS[tipIndex]

		local fadeIn = TweenService:Create(tipLabel, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			TextTransparency = 0,
		})
		local fadeInStroke = TweenService:Create(tipStroke, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Transparency = 0,
		})
		fadeIn:Play()
		fadeInStroke:Play()
	end
end)

-- 6. Helper for Asset URL Extraction
local function normalizeAssetUrl(raw: any): string?
	if typeof(raw) == "number" and raw > 0 then
		return `rbxassetid://{raw}`
	elseif typeof(raw) == "string" and raw ~= "" then
		if tonumber(raw) ~= nil then
			return `rbxassetid://{raw}`
		elseif string.find(raw, "rbxassetid://") or string.find(raw, "http") or string.find(raw, "rbxthumb://") or string.find(raw, "rbxasset://") then
			return raw
		end
	end
	return nil
end

--[[
    Background UI Warm-Up:
    Momentarily opens and renders all modal frames behind the loading splash.
]]
local function warmUpAllModals(pGui: PlayerGui)
	local originalScreenGuis: { [ScreenGui]: boolean } = {}
	local originalGuiObjects: { [GuiObject]: boolean } = {}

	pcall(function()
		for _, child in pGui:GetChildren() do
			if child:IsA("ScreenGui") and child.Name ~= "SpeedMonsterLoadingScreen" and child.Name ~= "Chat" and child.Name ~= "Freecam" then
				originalScreenGuis[child] = child.Enabled
				child.Enabled = true
			end
		end
	end)

	local targetModalKeywords = {
		"Wheel", "Fortune", "Spin", "Panel", "Modal", "PopUp", "Popup",
		"Trails", "Aura", "Quest", "Shop", "Rebirth", "Help", "Settings",
		"Premium", "Leaderboard", "PurchaseConfirmation", "Chest"
	}

	pcall(function()
		for _, desc in pGui:GetDescendants() do
			if desc:IsA("GuiObject") and desc.Name ~= "RootContainer" and desc.Name ~= "Content" then
				local name = desc.Name
				local shouldWarmUp = false
				for _, kw in targetModalKeywords do
					if string.find(name, kw) then
						shouldWarmUp = true
						break
					end
				end

				if shouldWarmUp then
					originalGuiObjects[desc] = desc.Visible
					desc.Visible = true
				end
			end
		end
	end)

	task.wait(0.8)

	pcall(function()
		for inst, originalState in pairs(originalGuiObjects) do
			if inst and inst.Parent then
				inst.Visible = originalState
			end
		end

		for gui, originalState in pairs(originalScreenGuis) do
			if gui and gui.Parent then
				gui.Enabled = originalState
			end
		end
	end)
end

-- 7. Preload Engine with Monotonic Progress Guarantee
local function startPreload()
	local startTime = os.clock()
	local highestProgress = 0
	local assetSet: { [string]: boolean } = {}
	local assetList: { string } = {}
	local instanceList: { Instance } = {}

	local function addAssetUrl(url: string?)
		if url and not assetSet[url] then
			assetSet[url] = true
			table.insert(assetList, url)
		end
	end

	-- Add core asset IDs
	for _, assetId in CORE_ASSET_IDS do
		addAssetUrl(normalizeAssetUrl(assetId))
	end

	-- Scan StarterGui, PlayerGui, ReplicatedStorage, Workspace
	local function crawlContainer(container: Instance?)
		if not container then return end
		pcall(function()
			for _, item in container:GetDescendants() do
				if item:IsA("ImageLabel") or item:IsA("ImageButton") then
					table.insert(instanceList, item)
					addAssetUrl(normalizeAssetUrl(item.Image))
					if item:IsA("ImageButton") then
						addAssetUrl(normalizeAssetUrl(item.HoverImage))
						addAssetUrl(normalizeAssetUrl(item.PressedImage))
					end
				elseif item:IsA("Decal") or item:IsA("Texture") then
					table.insert(instanceList, item)
					addAssetUrl(normalizeAssetUrl(item.Texture))
				elseif item:IsA("ParticleEmitter") or item:IsA("Beam") or item:IsA("Trail") then
					table.insert(instanceList, item)
					addAssetUrl(normalizeAssetUrl(item.Texture))
				elseif item:IsA("Sound") then
					table.insert(instanceList, item)
					addAssetUrl(normalizeAssetUrl(item.SoundId))
				elseif item:IsA("MeshPart") then
					table.insert(instanceList, item)
					addAssetUrl(normalizeAssetUrl(item.TextureID))
				elseif item:IsA("SpecialMesh") then
					table.insert(instanceList, item)
					addAssetUrl(normalizeAssetUrl(item.TextureId))
				end
			end
		end)
	end

	crawlContainer(StarterGui)
	crawlContainer(playerGui)
	crawlContainer(ReplicatedStorage)
	crawlContainer(Workspace)

	local preloadPayload: { Instance | string } = {}
	for _, url in assetList do
		table.insert(preloadPayload, url)
	end
	for _, inst in instanceList do
		table.insert(preloadPayload, inst)
	end

	local totalAssets = math.max(#preloadPayload, 1)
	local loadedCount = 0
	local isFinished = false

	local function updateProgress(ratio: number)
		local clampedRatio = math.clamp(ratio, 0, 1)
		-- Strictly Monotonic: NEVER allow progress to decrease or go backwards
		if clampedRatio < highestProgress then
			return
		end
		highestProgress = clampedRatio
		local percent = math.floor(clampedRatio * 100)

		percentLabel.Text = `{percent}%`
		TweenService:Create(barFill, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = UDim2.new(clampedRatio, 0, 1, 0),
		}):Play()

		if clampedRatio >= 1 then
			statusLabel.Text = "Ready! Entering Speed Monster..."
		elseif clampedRatio > 0.6 then
			statusLabel.Text = "Preloading spin wheel, trails & auras..."
		elseif clampedRatio > 0.3 then
			statusLabel.Text = "Preloading game sounds & world models..."
		else
			statusLabel.Text = "Preloading game assets & audio..."
		end
	end

	-- Run ContentProvider:PreloadAsync
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync(preloadPayload, function(_contentId: string, _status: Enum.AssetFetchStatus)
				loadedCount += 1
				local ratio = loadedCount / totalAssets
				updateProgress(ratio * 0.8)
			end)
		end)

		if not game:IsLoaded() then
			pcall(function()
				game.Loaded:Wait()
			end)
		end

		isFinished = true
	end)

	-- Safety timeout (Max 5.0 seconds)
	while not isFinished and (os.clock() - startTime) < 5.0 do
		task.wait(0.1)
	end

	-- Background UI Warm-Up
	if playerGui then
		statusLabel.Text = "Warming up UI & Spin Wheel..."
		updateProgress(0.88)
		warmUpAllModals(playerGui)
		updateProgress(0.96)
	end

	-- GPU Texture Pre-Warming
	if playerGui and screenGui then
		local prewarmFolder = Instance.new("Folder")
		prewarmFolder.Name = "GPU_Prewarm_Cache"
		prewarmFolder.Parent = screenGui

		for i, url in ipairs(assetList) do
			if string.find(url, "rbxassetid://") or string.find(url, "http") then
				local prewarmImg = Instance.new("ImageLabel")
				prewarmImg.Name = `Prewarm_{i}`
				prewarmImg.Size = UDim2.new(0, 1, 0, 1)
				prewarmImg.Position = UDim2.new(0, -100, 0, -100)
				prewarmImg.BackgroundTransparency = 1
				prewarmImg.Image = url
				prewarmImg.Parent = prewarmFolder
			end
		end

		RunService.RenderStepped:Wait()
		RunService.RenderStepped:Wait()

		prewarmFolder:Destroy()
	end

	-- Enforce Minimum Duration
	while (os.clock() - startTime) < MIN_LOADING_TIME do
		task.wait(0.1)
	end

	-- Smooth finish to 100%
	updateProgress(1.0)
	percentLabel.Text = "100%"
	statusLabel.Text = "Ready!"
	task.wait(0.3)

	-- 8. Smooth Fade Out & Cleanup
	local fadeTween = TweenService:Create(rootContainer, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		GroupTransparency = 1,
	})
	fadeTween:Play()
	fadeTween.Completed:Wait()

	-- Restore CoreGui
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.All, true)
	end)

	screenGui:Destroy()
	print("[LoadingScreen] Asset preloading, UI warm-up & GPU pre-warming complete! Screen dismissed.")
end

task.spawn(startPreload)
