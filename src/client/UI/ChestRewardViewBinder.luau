--!strict
--[[
    ChestRewardViewBinder.luau
    Manages:
    1. The 'ChestRewardPopUp' ScreenGui modal displayed when claiming any of the 3 chests:
       - MAIN MAP Daily Group Chest
       - Frost Obby Chest
       - Grass Course Obby Chest
       Displays '+X' formatted Gems reward, dynamic 'Check back in [time] for your next reward!',
       plays 'RewardCollection' sound from SoundService, and hooks the 'Exit' button.
    2. In-World Live Countdown Billboards ('ChestBillboard -> RewardTimer -> BillboardGui -> TextLabel')
       across MainMap, FrostObby, and GrassCourseObby:
       - Shows 'COLLECT' (neon green) when available to claim.
       - Shows live countdown 'hh:mm:ss' (warm yellow) when on cooldown.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local ChestConfig = require(ReplicatedStorage.Shared.Config.ChestConfig)
local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local ModalUtil = require(script.Parent.ModalUtil)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)

local localPlayer = Players.LocalPlayer

type ChestBillboardData = {
	BillboardGui: BillboardGui,
	TextLabel: TextLabel,
	ChestDef: ChestConfig.ChestDefinition,
}

local ChestRewardViewBinder = {}
ChestRewardViewBinder.__index = ChestRewardViewBinder

function ChestRewardViewBinder.new(dataController: any)
	local self = setmetatable({}, ChestRewardViewBinder)
	self._dataController = dataController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- Cached Popup UI references
	self._screenGui = nil :: ScreenGui?
	self._rewardFrame = nil :: Frame?
	self._exitButton = nil :: GuiButton?
	self._exitConn = nil :: RBXScriptConnection?
	self._amountLabel = nil :: TextLabel?
	self._checkBackLabel = nil :: TextLabel?

	-- In-World Billboard Tracking
	self._registeredBillboards = {} :: { [TextLabel]: ChestBillboardData }
	self._lastHeartbeatTick = 0

	return self
end

function ChestRewardViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui
	self:_enforceNoResetOnSpawn()

	-- Dynamic DescendantAdded for UI & Billboards
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(desc)
			if desc:IsA("ScreenGui") and string.find(string.lower(desc.Name), "chestreward") then
				desc.ResetOnSpawn = false
				task.defer(function()
					self:_attemptBindPopup()
				end)
			end
		end)
	)

	table.insert(
		self._connections,
		Workspace.DescendantAdded:Connect(function(desc)
			if desc:IsA("BillboardGui") or desc:IsA("TextLabel") or desc:IsA("Folder") or desc:IsA("Model") then
				task.defer(function()
					self:_checkInstanceForBillboard(desc)
				end)
			end
		end)
	)

	-- Respawn handler
	table.insert(
		self._connections,
		localPlayer.CharacterAdded:Connect(function()
			self:_enforceNoResetOnSpawn()
			task.defer(function()
				self:_attemptBindPopup()
			end)
		end)
	)

	-- Real-time Heartbeat ticker for live in-world countdown billboards
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function(dt)
			self._lastHeartbeatTick += dt
			if self._lastHeartbeatTick >= 0.25 then
				self._lastHeartbeatTick = 0
				self:_updateLiveBillboards()
			end
		end)
	)
end

function ChestRewardViewBinder:Start(): ()
	self:_enforceNoResetOnSpawn()
	self:_attemptBindPopup()
	self:_scanWorkspaceBillboards()
	self:_updateLiveBillboards()
end

function ChestRewardViewBinder:_enforceNoResetOnSpawn(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end
	for _, child in ipairs(playerGui:GetChildren()) do
		if child:IsA("ScreenGui") and string.find(string.lower(child.Name), "chestreward") then
			child.ResetOnSpawn = false
		end
	end
end

--[[
    Helper to extract a clickable button from an instance.
]]
local function findClickableButton(instance: Instance): GuiButton?
	if instance:IsA("GuiButton") then
		return instance
	end
	local buyBtn = instance:FindFirstChild("BuyButton", true)
	if buyBtn and buyBtn:IsA("GuiButton") then
		return buyBtn
	end
	local childBtn = instance:FindFirstChildWhichIsA("GuiButton", true)
	if childBtn then
		return childBtn
	end
	return nil
end

--[[
    Discovers and binds the ChestRewardPopUp ScreenGui modal elements.
]]
function ChestRewardViewBinder:_attemptBindPopup(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end
	self._playerGui = playerGui
	self:_enforceNoResetOnSpawn()

	local popupGui = playerGui:FindFirstChild("ChestRewardPopUp") :: ScreenGui?
	if not popupGui then
		for _, child in ipairs(playerGui:GetChildren()) do
			if child:IsA("ScreenGui") and string.find(string.lower(child.Name), "chestreward") then
				popupGui = child
				break
			end
		end
	end

	if popupGui then
		popupGui.ResetOnSpawn = false
		self._screenGui = popupGui

		local rewardFrame = popupGui:FindFirstChild("Reward") :: Frame?
			or popupGui:FindFirstChildWhichIsA("Frame") :: Frame?

		if rewardFrame then
			self._rewardFrame = rewardFrame

			-- Bind Exit button
			local exitBtn = rewardFrame:FindFirstChild("Exit", true)
			if exitBtn then
				local clickBtn = findClickableButton(exitBtn) or (exitBtn:IsA("GuiButton") and exitBtn or nil)
				if clickBtn then
					self._exitButton = clickBtn
					if self._exitConn then
						self._exitConn:Disconnect()
					end
					self._exitConn = clickBtn.Activated:Connect(function()
						SoundUtil.playClick()
						ModalUtil.close(rewardFrame)
					end)
				end
			end

			-- Find AmountOfReward label (inside GemIconAndAmountOfReward or RewardHolder)
			local amountLabel = rewardFrame:FindFirstChild("AmountOfReward", true) :: TextLabel?
			if not amountLabel then
				for _, desc in ipairs(rewardFrame:GetDescendants()) do
					if desc:IsA("TextLabel") and string.find(string.lower(desc.Name), "amount") then
						amountLabel = desc
						break
					end
				end
			end
			if amountLabel then
				self._amountLabel = amountLabel
			end

			-- Find CheckBackText label
			local checkBackLabel = rewardFrame:FindFirstChild("CheckBackText", true) :: TextLabel?
			if not checkBackLabel then
				for _, desc in ipairs(rewardFrame:GetDescendants()) do
					if desc:IsA("TextLabel") and string.find(string.lower(desc.Name), "checkback") then
						checkBackLabel = desc
						break
					end
				end
			end
			if checkBackLabel then
				self._checkBackLabel = checkBackLabel
			end
		end
	end
end

--[[
    Displays the reward popup feedback for a claimed chest:
    - Sets '+X' amount
    - Sets 'Check back in [time] for your next reward!'
    - Plays 'RewardCollection' sound
    - Opens modal with smooth entrance
]]
function ChestRewardViewBinder:ShowReward(chestId: string, gemAmount: number?): ()
	self:_attemptBindPopup()

	local chestDef = ChestConfig.getChestById(chestId)
	local amount = gemAmount or (chestDef and chestDef.GemReward) or 500

	-- Format amount label: +X (e.g. +500 or +1,000)
	if self._amountLabel then
		self._amountLabel.Text = `+{FormatUtil.formatNumber(amount)}`
	end

	-- Format check back text based on configured cooldown
	if self._checkBackLabel then
		local cd = chestDef and chestDef.CooldownSeconds or (30 * 60)
		local timeDesc: string
		if cd >= 86400 then
			local hours = math.floor(cd / 3600)
			timeDesc = if hours == 1 then "1 hour" else `{hours} hours`
		elseif cd >= 3600 then
			local hours = math.floor(cd / 3600)
			timeDesc = if hours == 1 then "1 hour" else `{hours} hours`
		elseif cd >= 60 then
			local mins = math.floor(cd / 60)
			timeDesc = if mins == 1 then "1 minute" else `{mins} minutes`
		else
			timeDesc = if cd == 1 then "1 second" else `{cd} seconds`
		end
		self._checkBackLabel.Text = `Check back in {timeDesc} for your next reward!`
	end

	-- Play custom reward sound from SoundService
	SoundUtil.playSound("RewardCollection", 1.0)

	-- Open modal
	if self._rewardFrame then
		ModalUtil.open(self._rewardFrame)
	end
end

local TARGET_MAP_CHESTS: { { mapNames: { string }, chestId: string } } = {
	{
		mapNames = { "MainMap", "MAIN MAP", "Main Map", "MainIsland", "Main" },
		chestId = "MainMapGroupChest",
	},
	{
		mapNames = { "FrostObby", "Frost Obby", "Frost", "Frost_Obby" },
		chestId = "FrostObbyChest",
	},
	{
		mapNames = { "GrassCourseObby", "GrassCourtsObby", "Grass Course Obby", "Grass Obby", "Grass" },
		chestId = "GrassCourseObbyChest",
	},
}

--[[
    Scans Workspace strictly for the exact billboard path:
    [Map] -> ChestBillboard -> RewardTimer -> BillboardGui -> TextLabel
]]
function ChestRewardViewBinder:_scanWorkspaceBillboards(): ()
	for _, config in ipairs(TARGET_MAP_CHESTS) do
		local chestDef = ChestConfig.getChestById(config.chestId)
		if not chestDef then
			continue
		end

		for _, mapName in ipairs(config.mapNames) do
			local mapInst = Workspace:FindFirstChild(mapName, true)
			if mapInst then
				local chestBillboard = mapInst:FindFirstChild("ChestBillboard", true)
				if chestBillboard then
					local rewardTimer = chestBillboard:FindFirstChild("RewardTimer", true)
					if rewardTimer then
						local bbGui = rewardTimer:FindFirstChild("BillboardGui")
							or rewardTimer:FindFirstChildWhichIsA("BillboardGui", true)
							or (rewardTimer:IsA("BillboardGui") and rewardTimer or nil)
						if bbGui then
							local textLabel = bbGui:FindFirstChild("TextLabel") :: TextLabel?
								or bbGui:FindFirstChildWhichIsA("TextLabel", true)
							if textLabel and not self._registeredBillboards[textLabel] then
								self._registeredBillboards[textLabel] = {
									BillboardGui = bbGui,
									TextLabel = textLabel,
									ChestDef = chestDef,
								}
							end
						end
					end
				end
			end
		end
	end
end

--[[
    Inspects newly added instances to discover ChestBillboard paths.
]]
function ChestRewardViewBinder:_checkInstanceForBillboard(inst: Instance): ()
	local nameLower = string.lower(inst.Name)
	if string.find(nameLower, "chestbillboard") or string.find(nameLower, "rewardtimer") or string.find(nameLower, "billboard") then
		self:_scanWorkspaceBillboards()
	end
end

--[[
    Updates all in-world live countdown billboards:
    - Sets text to 'COLLECT' when ready
    - Sets text to 'hh:mm:ss' when on cooldown
    - Leaves all text colors, fonts, strokes, and studio properties completely untouched
]]
function ChestRewardViewBinder:_updateLiveBillboards(): ()
	local profile = self._dataController and self._dataController:GetProfile()
	local now = os.time()

	for textLabel, data in pairs(self._registeredBillboards) do
		if not textLabel.Parent or not data.BillboardGui.Parent then
			self._registeredBillboards[textLabel] = nil
			continue
		end

		local chestId = data.ChestDef.Id
		local lastClaim = profile and profile.CompletedObbyChests and profile.CompletedObbyChests[chestId] or 0
		local timeRemaining = math.max(0, (lastClaim + data.ChestDef.CooldownSeconds) - now)

		if timeRemaining <= 0 then
			if textLabel.Text ~= "COLLECT" then
				textLabel.Text = "COLLECT"
			end
		else
			local hours = math.floor(timeRemaining / 3600)
			local minutes = math.floor((timeRemaining % 3600) / 60)
			local seconds = timeRemaining % 60
			local newText = string.format("%02d:%02d:%02d", hours, minutes, seconds)
			if textLabel.Text ~= newText then
				textLabel.Text = newText
			end
		end
	end
end

function ChestRewardViewBinder:Destroy(): ()
	for _, conn in ipairs(self._connections) do
		conn:Disconnect()
	end
	table.clear(self._connections)

	if self._exitConn then
		self._exitConn:Disconnect()
		self._exitConn = nil
	end
	table.clear(self._registeredBillboards)
end

return ChestRewardViewBinder
