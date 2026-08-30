--!strict
--[[
    RacePodiumViewBinder.luau
    Renders the 5-second celebratory Winners Podium screen and personal reward popup:
    - Displays top 3 winners with gold, silver, and bronze podium cards and avatar headshots
    - Plays energetic personal reward bounce animation (+500 GEMS 💎) with flying gem burst
    - Smooth pop-in animation and victory celebration sounds
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)

local localPlayer = Players.LocalPlayer

type PodiumEntry = {
	PlayerName: string,
	DisplayName: string?,
	UserId: number?,
	Placing: number,
	Gems: number,
}

local PODIUM_THEMES = {
	[1] = {
		Title = "🥇 1st Place",
		Color = Color3.fromRGB(255, 215, 0),
		BgColor = Color3.fromRGB(45, 38, 15),
		StrokeColor = Color3.fromRGB(255, 220, 60),
		Order = 2, -- Center in flex
		Height = 220,
	},
	[2] = {
		Title = "🥈 2nd Place",
		Color = Color3.fromRGB(200, 210, 225),
		BgColor = Color3.fromRGB(30, 35, 45),
		StrokeColor = Color3.fromRGB(180, 195, 215),
		Order = 1, -- Left
		Height = 195,
	},
	[3] = {
		Title = "🥉 3rd Place",
		Color = Color3.fromRGB(220, 140, 75),
		BgColor = Color3.fromRGB(40, 28, 20),
		StrokeColor = Color3.fromRGB(205, 125, 65),
		Order = 3, -- Right
		Height = 180,
	},
}

local RacePodiumViewBinder = {}
RacePodiumViewBinder.__index = RacePodiumViewBinder

function RacePodiumViewBinder.new(raceController: any)
	local self = setmetatable({}, RacePodiumViewBinder)
	self._raceController = raceController
	self._playerGui = nil :: PlayerGui?
	self._screenGui = nil :: ScreenGui?
	self._mainContainer = nil :: Frame?
	self._cardsContainer = nil :: Frame?
	self._titleLabel = nil :: TextLabel?
	self._uiScale = nil :: UIScale?
	self._connections = {} :: { RBXScriptConnection }

	return self
end

function RacePodiumViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
	self:_setupUI()

	self._raceController.PodiumReceived:Connect(function(podiumList: { PodiumEntry }, mapName: string)
		self:_showPodium(podiumList, mapName)
	end)

	self._raceController.RaceEnded:Connect(function()
		-- Cleanup fallback
	end)
end

function RacePodiumViewBinder:Start(): ()
	-- Runtime lifecycle
end

function RacePodiumViewBinder:_setupUI(): ()
	if not self._playerGui then
		return
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "RacePodiumGui"
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 110
	screenGui.Enabled = false
	screenGui.Parent = self._playerGui
	self._screenGui = screenGui

	local main = Instance.new("Frame")
	main.Name = "MainModal"
	main.AnchorPoint = Vector2.new(0.5, 0.5)
	main.Position = UDim2.new(0.5, 0, 0.45, 0)
	main.Size = UDim2.new(0, 560, 0, 310)
	main.BackgroundColor3 = Color3.fromRGB(18, 22, 34)
	main.BackgroundTransparency = 0.08
	main.Parent = screenGui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 16)
	corner.Parent = main

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3.5
	stroke.Color = Color3.fromRGB(255, 205, 50)
	stroke.Parent = main

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 1.0
	uiScale.Parent = main
	self._uiScale = uiScale

	-- Header Title
	local title = Instance.new("TextLabel")
	title.Name = "TitleLabel"
	title.AnchorPoint = Vector2.new(0.5, 0)
	title.Position = UDim2.new(0.5, 0, 0, 12)
	title.Size = UDim2.new(1, -20, 0, 36)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.FredokaOne
	title.TextScaled = true
	title.TextColor3 = Color3.fromRGB(255, 220, 60)
	title.Text = "🏆 RACE WINNERS 🏆"
	title.Parent = main

	local titleStroke = Instance.new("UIStroke")
	titleStroke.Thickness = 2.5
	titleStroke.Color = Color3.fromRGB(15, 15, 20)
	titleStroke.Parent = title

	-- Cards container
	local cardsContainer = Instance.new("Frame")
	cardsContainer.Name = "CardsContainer"
	cardsContainer.AnchorPoint = Vector2.new(0.5, 1)
	cardsContainer.Position = UDim2.new(0.5, 0, 1, -16)
	cardsContainer.Size = UDim2.new(1, -24, 0, 235)
	cardsContainer.BackgroundTransparency = 1
	cardsContainer.Parent = main

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Bottom
	layout.Padding = UDim.new(0, 12)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = cardsContainer

	self._mainContainer = main
	self._cardsContainer = cardsContainer
	self._titleLabel = title
end

function RacePodiumViewBinder:_showPodium(podiumList: { PodiumEntry }, mapName: string): ()
	if not self._screenGui or not self._cardsContainer or not self._uiScale then
		return
	end

	-- Clear previous cards
	for _, child in self._cardsContainer:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	-- Update title
	if self._titleLabel then
		self._titleLabel.Text = `🏆 {string.upper(mapName)} RACE WINNERS 🏆`
	end

	-- Separate finishers from participants
	local finishers: { PodiumEntry } = {}
	for _, entry in ipairs(podiumList) do
		if entry.Placing > 0 and entry.Placing <= 3 then
			table.insert(finishers, entry)
		end
	end

	-- If nobody finished, display fallback notice
	if #finishers == 0 then
		local noWinnerLabel = Instance.new("TextLabel")
		noWinnerLabel.Size = UDim2.new(1, 0, 0, 120)
		noWinnerLabel.BackgroundTransparency = 1
		noWinnerLabel.Font = Enum.Font.FredokaOne
		noWinnerLabel.TextSize = 22
		noWinnerLabel.TextColor3 = Color3.fromRGB(220, 220, 220)
		noWinnerLabel.Text = "No racers completed the course in time!"
		noWinnerLabel.Parent = self._cardsContainer
	else
		for _, entry in ipairs(finishers) do
			local theme = PODIUM_THEMES[entry.Placing] or PODIUM_THEMES[3]
			local card = self:_createPodiumCard(entry, theme)
			card.Parent = self._cardsContainer
		end
	end

	-- Play fanfare sound
	task.spawn(function()
		local sound = Instance.new("Sound")
		sound.SoundId = "rbxassetid://5153734608" -- Fanfare chime
		sound.Volume = 0.85
		sound.Parent = SoundService
		sound:Play()
		sound.Ended:Once(function()
			sound:Destroy()
		end)
	end)

	-- Pop-in animation
	self._screenGui.Enabled = true
	self._uiScale.Scale = 0.3

	local popTween = TweenService:Create(self._uiScale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1.0,
	})
	popTween:Play()

	-- Check for local player reward feedback
	local myResult: PodiumEntry?
	for _, entry in ipairs(podiumList) do
		if entry.PlayerName == localPlayer.Name or (entry.UserId and entry.UserId == localPlayer.UserId) then
			myResult = entry
			break
		end
	end

	if myResult then
		self:_playPersonalRewardTween(myResult)
	end

	-- Auto-dismiss after 5 seconds
	task.delay(5.0, function()
		if self._screenGui and self._screenGui.Enabled then
			local closeTween = TweenService:Create(self._uiScale, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Scale = 0.1,
			})
			closeTween:Play()
			closeTween.Completed:Once(function()
				self._screenGui.Enabled = false
			end)
		end
	end)
end

function RacePodiumViewBinder:_playPersonalRewardTween(entry: PodiumEntry): ()
	if not self._playerGui then
		return
	end

	local rewardGui = Instance.new("ScreenGui")
	rewardGui.Name = "PersonalRaceRewardGui"
	rewardGui.ResetOnSpawn = false
	rewardGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	rewardGui.DisplayOrder = 140
	rewardGui.Parent = self._playerGui

	local banner = Instance.new("Frame")
	banner.Name = "RewardBanner"
	banner.AnchorPoint = Vector2.new(0.5, 0.5)
	banner.Position = UDim2.new(0.5, 0, 0.76, 0)
	banner.Size = UDim2.new(0, 390, 0, 95)
	banner.BackgroundColor3 = Color3.fromRGB(20, 25, 40)
	banner.BackgroundTransparency = 0.1
	banner.Parent = rewardGui

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 16)
	corner.Parent = banner

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 3.5
	if entry.Placing == 1 then
		stroke.Color = Color3.fromRGB(255, 215, 0)
	elseif entry.Placing == 2 then
		stroke.Color = Color3.fromRGB(200, 210, 230)
	elseif entry.Placing == 3 then
		stroke.Color = Color3.fromRGB(220, 140, 75)
	else
		stroke.Color = Color3.fromRGB(0, 215, 255)
	end
	stroke.Parent = banner

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 0.1
	uiScale.Parent = banner

	local titleLabel = Instance.new("TextLabel")
	titleLabel.Size = UDim2.new(1, 0, 0, 32)
	titleLabel.Position = UDim2.new(0, 0, 0, 10)
	titleLabel.BackgroundTransparency = 1
	titleLabel.Font = Enum.Font.FredokaOne
	titleLabel.TextScaled = true
	if entry.Placing == 1 then
		titleLabel.Text = "🏆 1ST PLACE WINNER! 🏆"
		titleLabel.TextColor3 = Color3.fromRGB(255, 215, 0)
	elseif entry.Placing == 2 then
		titleLabel.Text = "🥈 2ND PLACE WINNER! 🥈"
		titleLabel.TextColor3 = Color3.fromRGB(210, 220, 235)
	elseif entry.Placing == 3 then
		titleLabel.Text = "🥉 3RD PLACE WINNER! 🥉"
		titleLabel.TextColor3 = Color3.fromRGB(235, 150, 85)
	else
		titleLabel.Text = "🎉 RACE COMPLETED! 🎉"
		titleLabel.TextColor3 = Color3.fromRGB(0, 225, 255)
	end
	titleLabel.Parent = banner

	local titleStroke = Instance.new("UIStroke")
	titleStroke.Thickness = 2.5
	titleStroke.Color = Color3.fromRGB(10, 10, 15)
	titleStroke.Parent = titleLabel

	local gemLabel = Instance.new("TextLabel")
	gemLabel.Size = UDim2.new(1, 0, 0, 40)
	gemLabel.Position = UDim2.new(0, 0, 0, 44)
	gemLabel.BackgroundTransparency = 1
	gemLabel.Font = Enum.Font.FredokaOne
	gemLabel.TextScaled = true
	gemLabel.TextColor3 = Color3.fromRGB(0, 235, 255)
	gemLabel.Text = `+{FormatUtil.formatNumber(entry.Gems)} GEMS 💎`
	gemLabel.Parent = banner

	local gemStroke = Instance.new("UIStroke")
	gemStroke.Thickness = 3
	gemStroke.Color = Color3.fromRGB(10, 10, 15)
	gemStroke.Parent = gemLabel

	-- 1. Pop & Bounce Animation
	local popTween = TweenService:Create(uiScale, TweenInfo.new(0.45, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Scale = 1.0,
	})
	popTween:Play()

	-- 2. Play reward sound
	SoundUtil.playSound("CollectingGems")

	-- 3. Flying Gem Particles Burst
	self:_spawnFlyingGems(banner.Position, rewardGui)

	-- 4. Slide up & Fade out after 4 seconds
	task.delay(4.0, function()
		if rewardGui and rewardGui.Parent then
			local fadeTween = TweenService:Create(uiScale, TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Scale = 0.1,
			})
			fadeTween:Play()
			fadeTween.Completed:Once(function()
				rewardGui:Destroy()
			end)
		end
	end)
end

function RacePodiumViewBinder:_spawnFlyingGems(startPos: UDim2, parentGui: ScreenGui): ()
	local targetPos = UDim2.new(0.55, 0, 0.05, 0) -- Target near HUD Gems display
	local gemCount = 8

	for i = 1, gemCount do
		task.delay(0.08 * (i - 1), function()
			if not parentGui or not parentGui.Parent then
				return
			end

			local gemToken = Instance.new("TextLabel")
			gemToken.Name = "FlyingGem"
			gemToken.Size = UDim2.new(0, 32, 0, 32)
			gemToken.AnchorPoint = Vector2.new(0.5, 0.5)
			gemToken.BackgroundTransparency = 1
			gemToken.Font = Enum.Font.FredokaOne
			gemToken.TextScaled = true
			gemToken.Text = "💎"

			-- Initial scatter offset
			local angle = (i / gemCount) * math.pi * 2
			local dist = math.random(50, 90)
			local scatterX = math.cos(angle) * dist
			local scatterY = math.sin(angle) * dist

			gemToken.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + scatterX, startPos.Y.Scale, startPos.Y.Offset + scatterY)
			gemToken.Parent = parentGui

			local tokenScale = Instance.new("UIScale")
			tokenScale.Scale = 1.4
			tokenScale.Parent = gemToken

			-- Tween to target top HUD
			local flyTween = TweenService:Create(gemToken, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut), {
				Position = targetPos,
			})
			local scaleTween = TweenService:Create(tokenScale, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Scale = 0.6,
			})

			flyTween:Play()
			scaleTween:Play()

			flyTween.Completed:Once(function()
				SoundUtil.playSound("CollectingGems")
				gemToken:Destroy()
			end)
		end)
	end
end

function RacePodiumViewBinder:_createPodiumCard(entry: PodiumEntry, theme: any): Frame
	local card = Instance.new("Frame")
	card.Name = `Card_{entry.Placing}`
	card.LayoutOrder = theme.Order
	card.Size = UDim2.new(0, 165, 0, theme.Height)
	card.BackgroundColor3 = theme.BgColor
	card.BackgroundTransparency = 0.15

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 2.5
	stroke.Color = theme.StrokeColor
	stroke.Parent = card

	local cardLayout = Instance.new("UIListLayout")
	cardLayout.FillDirection = Enum.FillDirection.Vertical
	cardLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	cardLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	cardLayout.Padding = UDim.new(0, 4)
	cardLayout.Parent = card

	-- Placing Badge
	local placingLabel = Instance.new("TextLabel")
	placingLabel.Size = UDim2.new(1, 0, 0, 22)
	placingLabel.BackgroundTransparency = 1
	placingLabel.Font = Enum.Font.FredokaOne
	placingLabel.TextSize = 16
	placingLabel.TextColor3 = theme.Color
	placingLabel.Text = theme.Title
	placingLabel.Parent = card

	-- Avatar Thumbnail
	local avatarImage = Instance.new("ImageLabel")
	avatarImage.Size = UDim2.new(0, 68, 0, 68)
	avatarImage.BackgroundColor3 = Color3.fromRGB(15, 18, 25)
	avatarImage.BackgroundTransparency = 0.2
	avatarImage.Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", entry.UserId or 1)
	avatarImage.Parent = card

	local imgCorner = Instance.new("UICorner")
	imgCorner.CornerRadius = UDim.new(1, 0) -- Circular avatar
	imgCorner.Parent = avatarImage

	local imgStroke = Instance.new("UIStroke")
	imgStroke.Thickness = 2.0
	imgStroke.Color = theme.Color
	imgStroke.Parent = avatarImage

	-- Player Name
	local nameLabel = Instance.new("TextLabel")
	nameLabel.Size = UDim2.new(1, -10, 0, 20)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.FredokaOne
	nameLabel.TextScaled = true
	nameLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	nameLabel.Text = entry.DisplayName or entry.PlayerName
	nameLabel.Parent = card

	-- Reward Gems
	local gemLabel = Instance.new("TextLabel")
	gemLabel.Size = UDim2.new(1, 0, 0, 20)
	gemLabel.BackgroundTransparency = 1
	gemLabel.Font = Enum.Font.FredokaOne
	gemLabel.TextSize = 15
	gemLabel.TextColor3 = Color3.fromRGB(0, 215, 255)
	gemLabel.Text = `+{FormatUtil.formatNumber(entry.Gems)} Gems 💎`
	gemLabel.Parent = card

	return card
end

function RacePodiumViewBinder:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	if self._screenGui then
		self._screenGui:Destroy()
	end
end

return RacePodiumViewBinder
