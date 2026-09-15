--!strict
--[[
    RacePodiumViewBinder.luau
    Authoritative binder for Studio RaceUi -> RaceWinners hierarchy:
    - Binds to:
        RaceUi (ScreenGui) -> RaceWinners (Frame)
            -> Winner1 (Frame) -> AvatarImage (ImageLabel), NameLabel (TextLabel)
            -> Winner2 (Frame) -> AvatarImage (ImageLabel), NameLabel (TextLabel)
            -> Winner3 (Frame) -> AvatarImage (ImageLabel), NameLabel (TextLabel)
    - Dynamically displays 1, 2, or 3 winners based on active race finishers.
    - Only updates the avatar profile picture (AvatarHeadShot) and player name.
    - Preserves all other Studio styling, colors, UIStrokes, and RankLabels untouched.
    - Auto-dismisses after 5.0 seconds of celebration display.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)

local localPlayer = Players.LocalPlayer

export type PodiumEntry = {
	PlayerName: string,
	DisplayName: string?,
	UserId: number?,
	Placing: number,
	Gems: number,
}

local RacePodiumViewBinder = {}
RacePodiumViewBinder.__index = RacePodiumViewBinder

function RacePodiumViewBinder.new(raceController: any)
	local self = setmetatable({}, RacePodiumViewBinder)
	self._raceController = raceController
	self._playerGui = nil :: PlayerGui?
	self._raceWinnersFrame = nil :: Frame?
	self._raceRewardsFrame = nil :: Frame?
	self._connections = {} :: { RBXScriptConnection }
	self._lastShowTimestamp = 0

	return self
end

function RacePodiumViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	self:_bindUI()

	-- Dynamic UI discovery on character respawn / UI reconstruction
	if self._playerGui then
		table.insert(
			self._connections,
			self._playerGui.DescendantAdded:Connect(function(descendant)
				if descendant.Name == "RaceUi" or descendant.Name == "RaceWinners" or descendant.Name == "RaceRewards" or descendant.Name == "Winner1" then
					task.defer(function()
						self:_bindUI()
					end)
				end
			end)
		)
	end

	-- Race event connections
	if self._raceController then
		self._raceController.PodiumReceived:Connect(function(podiumList: { PodiumEntry }, mapName: string)
			self:_showPodium(podiumList, mapName)
		end)

		self._raceController.InviteStarted:Connect(function()
			self:_hidePodium()
		end)

		self._raceController.CountdownStarted:Connect(function()
			self:_hidePodium()
		end)

		self._raceController.RaceStarted:Connect(function()
			self:_hidePodium()
		end)
	end
end

function RacePodiumViewBinder:Start(): ()
	self:_bindUI()
	self:_hidePodium()
end

--[[
    Discovers and binds to Studio RaceUi -> RaceWinners and RaceRewards Frames.
]]
function RacePodiumViewBinder:_bindUI(): ()
	if not self._playerGui then
		return
	end

	local raceWinners: Frame? = nil
	local raceRewards: Frame? = nil

	-- 1. Look directly in RaceUi
	local raceUi = self._playerGui:FindFirstChild("RaceUi")
	if raceUi then
		local foundWinners = raceUi:FindFirstChild("RaceWinners")
		if foundWinners and foundWinners:IsA("Frame") then
			raceWinners = foundWinners
		end

		local foundRewards = raceUi:FindFirstChild("RaceRewards")
		if foundRewards and foundRewards:IsA("Frame") then
			raceRewards = foundRewards
		end
	end

	-- 2. Fallback search across all descendants
	if not raceWinners then
		for _, desc in self._playerGui:GetDescendants() do
			if desc:IsA("Frame") and desc.Name == "RaceWinners" then
				raceWinners = desc
				break
			end
		end
	end

	if not raceRewards then
		for _, desc in self._playerGui:GetDescendants() do
			if desc:IsA("Frame") and desc.Name == "RaceRewards" then
				raceRewards = desc
				break
			end
		end
	end

	if raceWinners then
		self._raceWinnersFrame = raceWinners
	end

	if raceRewards then
		self._raceRewardsFrame = raceRewards
	end
end

--[[
    Populates an individual Winner card (Winner1, Winner2, or Winner3)
    Strictly updates ONLY AvatarImage.Image and NameLabel.Text.
]]
local function populateWinnerCard(card: GuiObject, entry: PodiumEntry?)
	if not entry then
		card.Visible = false
		return
	end

	card.Visible = true

	-- 1. Resolve Player UserId for Avatar Thumbnail
	local userId = entry.UserId
	if not userId or userId <= 0 then
		local playerObj = Players:FindFirstChild(entry.PlayerName)
		if playerObj then
			userId = playerObj.UserId
		end
	end

	-- 2. Populate AvatarImage
	local avatarImage = card:FindFirstChild("AvatarImage", true) :: ImageLabel?
		or card:FindFirstChildWhichIsA("ImageLabel", true)

	if avatarImage then
		if userId and userId > 0 then
			avatarImage.Image = string.format("rbxthumb://type=AvatarHeadShot&id=%d&w=150&h=150", userId)
		end
	end

	-- 3. Populate NameLabel
	local nameLabel = card:FindFirstChild("NameLabel", true) :: TextLabel?
	if not nameLabel then
		for _, desc in card:GetDescendants() do
			if desc:IsA("TextLabel") and desc.Name ~= "RankLabel" then
				nameLabel = desc
				break
			end
		end
	end

	if nameLabel then
		nameLabel.Text = entry.DisplayName or entry.PlayerName
	end
end

--[[
    Displays the RaceWinners and RaceRewards screens with the top finishers (1, 2, or 3).
]]
function RacePodiumViewBinder:_showPodium(podiumList: { PodiumEntry }, mapName: string): ()
	self:_bindUI()

	local raceWinners = self._raceWinnersFrame
	local raceRewards = self._raceRewardsFrame

	-- Filter finishers who placed 1st, 2nd, or 3rd
	local finishers: { PodiumEntry } = {}
	for _, entry in ipairs(podiumList) do
		if entry.Placing >= 1 and entry.Placing <= 3 then
			table.insert(finishers, entry)
		end
	end

	table.sort(finishers, function(a, b)
		return a.Placing < b.Placing
	end)

	-- 1. Populate RaceWinners (1, 2, or 3 winners)
	if raceWinners then
		if #finishers == 0 then
			raceWinners.Visible = false
		else
			local winner1 = raceWinners:FindFirstChild("Winner1") :: GuiObject?
			local winner2 = raceWinners:FindFirstChild("Winner2") :: GuiObject?
			local winner3 = raceWinners:FindFirstChild("Winner3") :: GuiObject?

			if winner1 then
				populateWinnerCard(winner1, finishers[1])
			end

			if winner2 then
				populateWinnerCard(winner2, finishers[2])
			end

			if winner3 then
				populateWinnerCard(winner3, finishers[3])
			end

			raceWinners.Visible = true
		end
	end

	-- 2. Populate RaceRewards (ONLY for 1st, 2nd, and 3rd place local player)
	local myResult: PodiumEntry? = nil
	for _, entry in ipairs(podiumList) do
		if entry.PlayerName == localPlayer.Name or (entry.UserId and entry.UserId == localPlayer.UserId) then
			myResult = entry
			break
		end
	end

	if raceRewards then
		if myResult and myResult.Placing >= 1 and myResult.Placing <= 3 then
			local positionLabel = raceRewards:FindFirstChild("Position", true) :: TextLabel?
			local gemsEarnedLabel = raceRewards:FindFirstChild("GemsEarned", true) :: TextLabel?

			if positionLabel then
				if myResult.Placing == 1 then
					positionLabel.Text = "FIRST PLACE"
				elseif myResult.Placing == 2 then
					positionLabel.Text = "SECOND PLACE"
				elseif myResult.Placing == 3 then
					positionLabel.Text = "THIRD PLACE"
				end
			end

			if gemsEarnedLabel then
				local gemAmount = myResult.Gems or 0
				gemsEarnedLabel.Text = `+{FormatUtil.formatNumber(gemAmount)} Gems`
			end

			raceRewards.Visible = true
		else
			raceRewards.Visible = false
		end
	end

	-- Play celebration sound
	SoundUtil.playSound("ClaimingHoop")

	-- Auto-hide after 5.0 seconds
	local currentTimestamp = os.clock()
	self._lastShowTimestamp = currentTimestamp

	task.delay(5.0, function()
		if self._lastShowTimestamp == currentTimestamp then
			if raceWinners and raceWinners.Parent then
				raceWinners.Visible = false
			end
			if raceRewards and raceRewards.Parent then
				raceRewards.Visible = false
			end
		end
	end)
end

function RacePodiumViewBinder:_hidePodium(): ()
	if self._raceWinnersFrame then
		self._raceWinnersFrame.Visible = false
	end
	if self._raceRewardsFrame then
		self._raceRewardsFrame.Visible = false
	end
end

function RacePodiumViewBinder:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	self:_hidePodium()
end

return RacePodiumViewBinder
