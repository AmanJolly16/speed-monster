--!strict
--[[
    UIController.luau
    Centralized UI coordinator for SpeedMonster.
    Manages HUD views, modal binders (Rebirth, Trails, Auras, Quests, Fortune Wheel, Rewards),
    Race UI binders, and global UI sound effects.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)

local localPlayer = Players.LocalPlayer

local PlayerScripts = localPlayer:WaitForChild("PlayerScripts")
local ClientFolder = PlayerScripts:WaitForChild("Client")
local UIFolder = ClientFolder:WaitForChild("UI")

local HUDViewBinderModule = require(UIFolder:WaitForChild("HUDViewBinder") :: ModuleScript)
local RebirthViewBinderModule = require(UIFolder:WaitForChild("RebirthViewBinder") :: ModuleScript)
local TrailsViewBinderModule = require(UIFolder:WaitForChild("TrailsViewBinder") :: ModuleScript)
local AurasViewBinderModule = require(UIFolder:WaitForChild("AurasViewBinder") :: ModuleScript)
local QuestsViewBinderModule = require(UIFolder:WaitForChild("QuestsViewBinder") :: ModuleScript)
local StepFeedbackViewBinderModule = require(UIFolder:WaitForChild("StepFeedbackViewBinder") :: ModuleScript)
local RaceUIViewBinderModule = require(UIFolder:WaitForChild("RaceUIViewBinder") :: ModuleScript)
local RacePodiumViewBinderModule = require(UIFolder:WaitForChild("RacePodiumViewBinder") :: ModuleScript)
local WheelViewBinderModule = require(UIFolder:WaitForChild("WheelViewBinder") :: ModuleScript)
local RewardsViewBinderModule = require(UIFolder:WaitForChild("RewardsViewBinder") :: ModuleScript)

local UIController = {}
UIController.__index = UIController

function UIController.new(
	dataController: any,
	rebirthController: any,
	equipmentController: any,
	raceController: any,
	questController: any,
	wheelController: any?,
	rewardController: any?
)
	local self = setmetatable({}, UIController)
	self._dataController = dataController
	self._rebirthController = rebirthController
	self._equipmentController = equipmentController
	self._raceController = raceController
	self._questController = questController
	self._wheelController = wheelController
	self._rewardController = rewardController

	self._hudBinder = HUDViewBinderModule.new(dataController)
	self._rebirthBinder = RebirthViewBinderModule.new(dataController, rebirthController)
	self._trailsBinder = TrailsViewBinderModule.new(dataController, equipmentController)
	self._aurasBinder = AurasViewBinderModule.new(dataController, equipmentController)
	self._questsBinder = QuestsViewBinderModule.new(dataController, questController)
	self._stepFeedbackBinder = StepFeedbackViewBinderModule.new(dataController)
	self._raceUiBinder = RaceUIViewBinderModule.new(raceController)
	self._racePodiumBinder = RacePodiumViewBinderModule.new(raceController)
	self._wheelBinder = WheelViewBinderModule.new(dataController, wheelController)
	self._rewardsBinder = RewardsViewBinderModule.new(dataController, rewardController)

	self._connections = {} :: { RBXScriptConnection }

	return self
end

function UIController:Init(): ()
	self._hudBinder:Init()
	self._rebirthBinder:Init()
	self._trailsBinder:Init()
	self._aurasBinder:Init()
	self._questsBinder:Init()
	self._stepFeedbackBinder:Init()
	self._raceUiBinder:Init()
	self._racePodiumBinder:Init()
	self._wheelBinder:Init()
	self._rewardsBinder:Init()

	-- Global button click sound handler (plays ClickOnUi for any GuiButton in PlayerGui)
	self:_setupGlobalButtonClickSounds()
end

function UIController:Start(): ()
	self._hudBinder:Start()
	self._rebirthBinder:Start()
	self._trailsBinder:Start()
	self._aurasBinder:Start()
	self._questsBinder:Start()
	self._stepFeedbackBinder:Start()
	self._raceUiBinder:Start()
	self._racePodiumBinder:Start()
	self._wheelBinder:Start()
	self._rewardsBinder:Start()
	print("[UIController] Initialized HUD, Rebirth, Trails, Auras, Quests, Fortune Wheel, Rewards (7-Day & Timed), Step Feedback, and Race view binders.")
end

function UIController:_setupGlobalButtonClickSounds(): ()
	local playerGui = localPlayer:FindFirstChild("PlayerGui") or localPlayer:WaitForChild("PlayerGui", 10) :: PlayerGui?
	if not playerGui then
		return
	end

	local function hookButton(instance: Instance)
		if instance:IsA("GuiButton") then
			if instance:GetAttribute("ClickSoundHooked") then
				return
			end
			instance:SetAttribute("ClickSoundHooked", true)

			table.insert(
				self._connections,
				instance.Activated:Connect(function()
					SoundUtil.playSound("ClickOnUi")
				end)
			)
		end
	end

	for _, descendant in playerGui:GetDescendants() do
		hookButton(descendant)
	end

	table.insert(
		self._connections,
		playerGui.DescendantAdded:Connect(function(descendant)
			hookButton(descendant)
		end)
	)
end

function UIController:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)

	self._hudBinder:Destroy()
	self._rebirthBinder:Destroy()
	self._trailsBinder:Destroy()
	self._aurasBinder:Destroy()
	self._questsBinder:Destroy()
	self._stepFeedbackBinder:Destroy()
	self._raceUiBinder:Destroy()
	self._racePodiumBinder:Destroy()
	self._wheelBinder:Destroy()
	self._rewardsBinder:Destroy()
end

return UIController
