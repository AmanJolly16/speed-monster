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

local UIController = {}
UIController.__index = UIController

function UIController.new(dataController: any)
	local self = setmetatable({}, UIController)
	self._dataController = dataController
	self._hudBinder = HUDViewBinderModule.new(dataController)

	return self
end

function UIController:Init(): ()
	self._hudBinder:Init()
end

function UIController:Start(): ()
	self._hudBinder:Start()
	print("[UIController] Initialized and active.")
end

function UIController:Destroy(): ()
	self._hudBinder:Destroy()
end

return UIController
