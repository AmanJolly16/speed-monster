--!strict
--[[
    RaceUIViewBinder.luau
    Manages client race UI flows:
    - Between Races (Idle Phase):
      - Shows "Race starting in {TIME}..." continuous countdown on screen.
    - During Race Transitions & Active Race:
      - As soon as "Race starting in {TIME}..." ends, immediately displays "Race in progress...".
      - Displays the 10-second invite popup "A race is starting on {MAP}, want to join? ({TIME})".
      - If player clicks NO or invite finishes, stays on "Race in progress...".
    - For Racers (Joined):
      - Displays dynamic 5-4-3-2-1-GO! countdown UI in the center of the screen, auto-deleted after GO!.
      - Displays "Race in progress..." in top status box throughout.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)

local localPlayer = Players.LocalPlayer

local RaceUIViewBinder = {}
RaceUIViewBinder.__index = RaceUIViewBinder

function RaceUIViewBinder.new(raceController: any)
	local self = setmetatable({}, RaceUIViewBinder)
	self._raceController = raceController
	self._playerGui = nil :: PlayerGui?

	-- Studio RaceUi components
	self._raceMapAndJoin = nil :: Frame?
	self._noRaceButton = nil :: GuiButton?
	self._yesRaceButton = nil :: GuiButton?
	self._racePrompt = nil :: TextLabel?

	self._raceTimerAndProgress = nil :: Frame?
	self._raceInProgress = nil :: TextLabel?
	self._raceTimer = nil :: TextLabel?

	self._connections = {} :: { RBXScriptConnection }
	self._activeCountdownThread = nil :: thread?
	self._activeSpectatorThread = nil :: thread?
	self._activeCenterCountdownGui = nil :: ScreenGui?

	return self
end

function RaceUIViewBinder:Init(): ()
	print("[RaceUIViewBinder] Initializing RaceUIViewBinder...")
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	self:_attemptBind()

	if self._playerGui then
		table.insert(
			self._connections,
			self._playerGui.DescendantAdded:Connect(function(descendant)
				if descendant.Name == "RaceUi" or descendant.Name == "RaceMapAndJoin" or descendant.Name == "RaceTimerAndRaceInProgress" or descendant.Name == "RaceTimer" or descendant.Name == "RacePrompt" then
					task.defer(function()
						self:_attemptBind()
					end)
				end
			end)
		)
	end

	-- Race event connections
	self._raceController.IdleCountdownStarted:Connect(function(duration: number, nextMapName: string)
		print(`[RaceUIViewBinder] Received IdleCountdownStarted: {duration}s, next: {nextMapName}`)
		self:_onIdleStarted(duration, nextMapName)
	end)

	self._raceController.InviteStarted:Connect(function(duration: number, mapName: string)
		print(`[RaceUIViewBinder] Received InviteStarted: {duration}s, map: {mapName}`)
		self:_onInviteStarted(duration, mapName)
	end)

	self._raceController.CountdownStarted:Connect(function(duration: number, mapName: string)
		print(`[RaceUIViewBinder] Received CountdownStarted: {duration}s, map: {mapName}`)
		self:_onCountdownStarted(duration, mapName)
	end)

	self._raceController.RaceStarted:Connect(function(duration: number, mapName: string)
		print(`[RaceUIViewBinder] Received RaceStarted: {duration}s, map: {mapName}`)
		self:_onRaceStarted(duration, mapName)
	end)

	self._raceController.RaceEnded:Connect(function()
		print("[RaceUIViewBinder] Received RaceEnded")
		self:_onRaceEnded()
	end)

	self._raceController.RaceCancelled:Connect(function(duration: number, mapName: string, wasJoined: boolean)
		print(`[RaceUIViewBinder] Received RaceCancelled: {duration}s, map: {mapName}, wasJoined: {wasJoined}`)
		self:_onRaceCancelled(duration, mapName, wasJoined)
	end)
end

function RaceUIViewBinder:Start(): ()
	self:_attemptBind()
end

function RaceUIViewBinder:_attemptBind(): ()
	if not self._playerGui then
		return
	end

	-- 1. Locate RaceMapAndJoin
	if not self._raceMapAndJoin or not self._raceMapAndJoin.Parent then
		local mapAndJoin = self._playerGui:FindFirstChild("RaceMapAndJoin", true) :: Frame?
		if mapAndJoin then
			self._raceMapAndJoin = mapAndJoin
			self._noRaceButton = mapAndJoin:FindFirstChild("NoRaceButton", true) :: GuiButton?
			self._yesRaceButton = mapAndJoin:FindFirstChild("YesRaceButton", true) :: GuiButton?
			self._racePrompt = mapAndJoin:FindFirstChild("RacePrompt", true) :: TextLabel?
			self:_wireInviteButtons()
			print("[RaceUIViewBinder] Bound RaceMapAndJoin:", mapAndJoin:GetFullName())
		end
	end

	-- 2. Locate RaceTimerAndRaceInProgress
	if not self._raceTimerAndProgress or not self._raceTimerAndProgress.Parent then
		local timerAndProgress = self._playerGui:FindFirstChild("RaceTimerAndRaceInProgress", true) :: Frame?
		if timerAndProgress then
			self._raceTimerAndProgress = timerAndProgress
			self._raceInProgress = timerAndProgress:FindFirstChild("RaceInProgress", true) :: TextLabel?
			self._raceTimer = timerAndProgress:FindFirstChild("RaceTimer", true) :: TextLabel?
			timerAndProgress.Visible = true
			print("[RaceUIViewBinder] Bound RaceTimerAndRaceInProgress:", timerAndProgress:GetFullName(), "TimerLabel:", self._raceTimer)
		end
	end
end

function RaceUIViewBinder:_wireInviteButtons(): ()
	if self._yesRaceButton then
		table.insert(
			self._connections,
			self._yesRaceButton.Activated:Connect(function()
				SoundUtil.playSound("ClickOnUi")
				local success, _msg = self._raceController:JoinRace()
				if success then
					if self._yesRaceButton then
						self._yesRaceButton.Visible = false
					end
					if self._noRaceButton then
						self._noRaceButton.Visible = false
					end
				end
			end)
		)
	end

	if self._noRaceButton then
		table.insert(
			self._connections,
			self._noRaceButton.Activated:Connect(function()
				SoundUtil.playSound("ClickOnUi")
				if self._raceMapAndJoin then
					self._raceMapAndJoin.Visible = false
				end
				if self._raceTimerAndProgress then
					self._raceTimerAndProgress.Visible = true
				end
				if self._raceTimer then
					self._raceTimer.Visible = true
					self._raceTimer.Text = "Race starting soon..."
				end
				if self._raceInProgress then
					self._raceInProgress.Visible = false
				end
			end)
		)
	end
end

function RaceUIViewBinder:_showRaceInProgress(): ()
	if self._raceTimerAndProgress then
		self._raceTimerAndProgress.Visible = true
	end
	if self._raceTimer then
		self._raceTimer.Visible = false
	end
	if self._raceInProgress then
		self._raceInProgress.Visible = true
		self._raceInProgress.Text = "Race in progress..."
	end
end

-- 1. Idle Phase: "Race starting in {TIME}..." continuously ticking for spectators
function RaceUIViewBinder:_onIdleStarted(duration: number, nextMapName: string): ()
	self:_attemptBind()
	self:_cancelCountdownThread()
	self:_cancelSpectatorThread()
	self:_cleanupCenterCountdown()

	if self._raceMapAndJoin then
		self._raceMapAndJoin.Visible = false
	end

	if self._raceTimerAndProgress then
		self._raceTimerAndProgress.Visible = true
	end
	if self._raceInProgress then
		self._raceInProgress.Visible = false
	end
	if self._raceTimer then
		self._raceTimer.Visible = true
	end

	local startTime = os.clock()

	self._activeSpectatorThread = task.spawn(function()
		while true do
			local elapsed = os.clock() - startTime
			local remaining = math.max(0, math.ceil(duration - elapsed))

			if self._raceTimerAndProgress then
				self._raceTimerAndProgress.Visible = true
			end
			if self._raceInProgress then
				self._raceInProgress.Visible = false
			end
			if self._raceTimer then
				self._raceTimer.Visible = true
				if remaining > 0 then
					self._raceTimer.Text = `Race starting in {remaining}...`
				else
					self._raceTimer.Text = "Race starting soon..."
				end
			end

			if remaining <= 0 then
				break
			end

			task.wait(0.2)
		end
	end)
end

-- 2. Invite Phase: 10s popup "A race is starting on {MAP}, want to join? ({TIME})"
function RaceUIViewBinder:_onInviteStarted(duration: number, mapName: string): ()
	self:_attemptBind()
	self:_cancelSpectatorThread()
	self:_cancelCountdownThread()
	self:_cleanupCenterCountdown()

	-- Keep RaceTimerAndRaceInProgress ALWAYS visible even when invite modal is displayed
	if self._raceTimerAndProgress then
		self._raceTimerAndProgress.Visible = true
	end
	if self._raceInProgress then
		self._raceInProgress.Visible = false
	end
	if self._raceTimer then
		self._raceTimer.Visible = true
	end

	if self._raceMapAndJoin then
		if self._yesRaceButton then
			self._yesRaceButton.Visible = true
		end
		if self._noRaceButton then
			self._noRaceButton.Visible = true
		end
		self._raceMapAndJoin.Visible = true
	end

	local startTime = os.clock()

	self._activeCountdownThread = task.spawn(function()
		while true do
			local elapsed = os.clock() - startTime
			local remaining = math.max(0, math.ceil(duration - elapsed))

			-- Update the top RaceTimer bar simultaneously
			if self._raceTimerAndProgress then
				self._raceTimerAndProgress.Visible = true
			end
			if self._raceInProgress then
				self._raceInProgress.Visible = false
			end
			if self._raceTimer then
				self._raceTimer.Visible = true
				if remaining > 0 then
					self._raceTimer.Text = `Race starting in {remaining}...`
				else
					self._raceTimer.Text = "Race starting soon..."
				end
			end

			-- Update modal prompt
			if self._racePrompt then
				if self._raceController:IsJoined() then
					self._racePrompt.Text = `Joined! Waiting for race on {mapName}...  ({remaining})`
				else
					self._racePrompt.Text = `A race is starting on {mapName}, want to join?  ({remaining})`
				end
			end

			if remaining <= 0 then
				break
			end

			task.wait(0.2)
		end

		if self._raceMapAndJoin then
			self._raceMapAndJoin.Visible = false
		end
	end)
end

-- 3. Countdown Phase (5s)
function RaceUIViewBinder:_onCountdownStarted(duration: number, mapName: string): ()
	self:_attemptBind()
	self:_cancelCountdownThread()

	if self._raceMapAndJoin then
		self._raceMapAndJoin.Visible = false
	end

	if self._raceTimerAndProgress then
		self._raceTimerAndProgress.Visible = true
	end

	if self._raceController:IsJoined() then
		-- RACER: Show procedural Center-Screen Countdown (5 -> 4 -> 3 -> 2 -> 1 -> GO!)
		self:_spawnCenterCountdown(duration)
		if self._raceTimer then
			self._raceTimer.Visible = true
			self._raceTimer.Text = "Starting in a moment..."
		end
		if self._raceInProgress then
			self._raceInProgress.Visible = false
		end
	else
		-- SPECTATOR: Show "Race starting soon..." in status box
		if self._raceTimer then
			self._raceTimer.Visible = true
			self._raceTimer.Text = "Starting in a moment..."
		end
		if self._raceInProgress then
			self._raceInProgress.Visible = false
		end
	end
end

-- 4. Active Race Phase (30s)
function RaceUIViewBinder:_onRaceStarted(duration: number, mapName: string): ()
	self:_attemptBind()
	self:_cancelCountdownThread()
	self:_cancelSpectatorThread()

	if self._raceMapAndJoin then
		self._raceMapAndJoin.Visible = false
	end

	-- Always show "Race in progress..." for everyone (racers and spectators)
	self:_showRaceInProgress()

	local startTime = os.clock()
	self._activeSpectatorThread = task.spawn(function()
		while true do
			local elapsed = os.clock() - startTime
			local remaining = math.max(0, math.ceil(duration - elapsed))

			self:_showRaceInProgress()

			if remaining <= 0 then
				break
			end

			task.wait(0.5)
		end
	end)
end

-- 5. Race Ended
function RaceUIViewBinder:_onRaceEnded(): ()
	self:_cancelCountdownThread()
	self:_cleanupCenterCountdown()

	if self._raceMapAndJoin then
		self._raceMapAndJoin.Visible = false
	end
end

-- 6. Race Cancelled (Only 1 player joined / not enough participants)
function RaceUIViewBinder:_onRaceCancelled(duration: number, mapName: string, wasJoined: boolean): ()
	self:_attemptBind()
	self:_cancelCountdownThread()
	self:_cancelSpectatorThread()
	self:_cleanupCenterCountdown()

	-- Hide invite popup
	if self._raceMapAndJoin then
		self._raceMapAndJoin.Visible = false
	end

	-- Show "No one else joined" in the top text box
	if self._raceTimerAndProgress then
		self._raceTimerAndProgress.Visible = true
	end
	if self._raceInProgress then
		self._raceInProgress.Visible = false
	end
	if self._raceTimer then
		self._raceTimer.Visible = true
		self._raceTimer.Text = "No one else joined"
	end

	-- Auto-hide text box after 3 seconds if not replaced by next state
	task.delay(duration or 3, function()
		if self._raceController:GetCurrentState() == "Cancelled" then
			if self._raceTimerAndProgress then
				self._raceTimerAndProgress.Visible = false
			end
		end
	end)
end

-- Procedural Center-Screen Countdown for Racers (5 -> 4 -> 3 -> 2 -> 1 -> GO! -> Deleted)
function RaceUIViewBinder:_spawnCenterCountdown(duration: number): ()
	self:_cleanupCenterCountdown()
	if not self._playerGui then
		return
	end

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "CenterRaceCountdownGui"
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	screenGui.DisplayOrder = 150
	screenGui.Parent = self._playerGui
	self._activeCenterCountdownGui = screenGui

	local container = Instance.new("Frame")
	container.Name = "CountdownContainer"
	container.AnchorPoint = Vector2.new(0.5, 0.5)
	container.Position = UDim2.new(0.5, 0, 0.42, 0)
	container.Size = UDim2.new(0, 320, 0, 160)
	container.BackgroundTransparency = 1
	container.Parent = screenGui

	local uiScale = Instance.new("UIScale")
	uiScale.Scale = 1.0
	uiScale.Parent = container

	local label = Instance.new("TextLabel")
	label.Name = "CountLabel"
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 220, 40)
	label.Text = "5"
	label.Parent = container

	local stroke = Instance.new("UIStroke")
	stroke.Thickness = 6
	stroke.Color = Color3.fromRGB(15, 15, 20)
	stroke.Parent = label

	task.spawn(function()
		local countdownNumbers = { "5", "4", "3", "2", "1" }

		for i = 1, #countdownNumbers do
			if not screenGui or not screenGui.Parent then
				return
			end

			label.Text = countdownNumbers[i]
			label.TextColor3 = Color3.fromRGB(255, 215, 30)

			-- Pop scale animation
			uiScale.Scale = 1.7
			local tween = TweenService:Create(uiScale, TweenInfo.new(0.4, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
				Scale = 1.0,
			})
			tween:Play()

			-- Play countdown beep
			task.spawn(function()
				local sound = Instance.new("Sound")
				sound.SoundId = "rbxassetid://9114223170"
				sound.Volume = 0.75
				sound.PlaybackSpeed = 1.0 + (i * 0.1)
				sound.Parent = SoundService
				sound:Play()
				sound.Ended:Once(function()
					sound:Destroy()
				end)
			end)

			task.wait(1.0)
		end

		if not screenGui or not screenGui.Parent then
			return
		end

		-- GO! Banner
		label.Text = "GO!"
		label.TextColor3 = Color3.fromRGB(80, 255, 100)
		uiScale.Scale = 2.2

		local goTween = TweenService:Create(uiScale, TweenInfo.new(0.45, Enum.EasingStyle.Bounce, Enum.EasingDirection.Out), {
			Scale = 1.2,
		})
		goTween:Play()

		task.spawn(function()
			local sound = Instance.new("Sound")
			sound.SoundId = "rbxassetid://9114223170"
			sound.Volume = 0.9
			sound.PlaybackSpeed = 1.8
			sound.Parent = SoundService
			sound:Play()
			sound.Ended:Once(function()
				sound:Destroy()
			end)
		end)

		task.wait(0.8)

		-- Fade out & delete
		local fadeTween = TweenService:Create(uiScale, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Scale = 0.05,
		})
		fadeTween:Play()
		fadeTween.Completed:Once(function()
			if screenGui and screenGui.Parent then
				screenGui:Destroy()
			end
			self._activeCenterCountdownGui = nil
		end)
	end)
end

function RaceUIViewBinder:_cleanupCenterCountdown(): ()
	if self._activeCenterCountdownGui and self._activeCenterCountdownGui.Parent then
		self._activeCenterCountdownGui:Destroy()
		self._activeCenterCountdownGui = nil
	end
end

function RaceUIViewBinder:_cancelCountdownThread(): ()
	if self._activeCountdownThread then
		task.cancel(self._activeCountdownThread)
		self._activeCountdownThread = nil
	end
end

function RaceUIViewBinder:_cancelSpectatorThread(): ()
	if self._activeSpectatorThread then
		task.cancel(self._activeSpectatorThread)
		self._activeSpectatorThread = nil
	end
end

function RaceUIViewBinder:Destroy(): ()
	self:_cancelCountdownThread()
	self:_cancelSpectatorThread()
	self:_cleanupCenterCountdown()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
end

return RaceUIViewBinder
