--!strict
--[[
    UIController.luau
    Centralized UI coordinator for SpeedMonster.
    Manages HUD views and provides extensibility for future modal binders.
]]

local Players = game:GetService("Players")
local localPlayer = Players.LocalPlayer

local PlayerScripts = localPlayer:WaitForChild("PlayerScripts")
local ClientFolder = PlayerScripts:WaitForChild("Client")
local UIFolder = ClientFolder:WaitForChild("UI")

local HUDViewBinderModule = require(UIFolder:WaitForChild("HUDViewBinder") :: ModuleScript)
local RebirthViewBinderModule = require(UIFolder:WaitForChild("RebirthViewBinder") :: ModuleScript)
local TrailsViewBinderModule = require(UIFolder:WaitForChild("TrailsViewBinder") :: ModuleScript)
local StepFeedbackViewBinderModule = require(UIFolder:WaitForChild("StepFeedbackViewBinder") :: ModuleScript)

local UIController = {}
UIController.__index = UIController

function UIController.new(dataController: any, rebirthController: any, equipmentController: any)
	local self = setmetatable({}, UIController)
	self._dataController = dataController
	self._rebirthController = rebirthController
	self._equipmentController = equipmentController
	self._hudBinder = HUDViewBinderModule.new(dataController)
	self._rebirthBinder = RebirthViewBinderModule.new(dataController, rebirthController)
	self._trailsBinder = TrailsViewBinderModule.new(dataController, equipmentController)
	self._stepFeedbackBinder = StepFeedbackViewBinderModule.new(dataController)

	return self
end

function UIController:Init(): ()
	self._hudBinder:Init()
	self._rebirthBinder:Init()
	self._trailsBinder:Init()
	self._stepFeedbackBinder:Init()
end

function UIController:Start(): ()
	self._hudBinder:Start()
	self._rebirthBinder:Start()
	self._trailsBinder:Start()
	self._stepFeedbackBinder:Start()
	print("[UIController] Initialized HUD, Rebirth, Trails, and Step Feedback view binders.")
end

function UIController:Destroy(): ()
	self._hudBinder:Destroy()
	self._rebirthBinder:Destroy()
	self._trailsBinder:Destroy()
	self._stepFeedbackBinder:Destroy()
end

return UIController
