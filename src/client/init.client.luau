--!strict
--[[
    Main Client Entry Point (init.client.luau)
    Bootstraps all client controllers using a two-phase lifecycle (Init -> Start).
]]

local Players = game:GetService("Players")

local localPlayer = Players.LocalPlayer
local PlayerScripts = localPlayer:WaitForChild("PlayerScripts")
local ClientFolder = PlayerScripts:WaitForChild("Client")
local ControllersFolder = ClientFolder:WaitForChild("Controllers")

local DataControllerModule = require(ControllersFolder:WaitForChild("DataController") :: ModuleScript)
local SettingsControllerModule = require(ControllersFolder:WaitForChild("SettingsController") :: ModuleScript)
local EquipmentControllerModule = require(ControllersFolder:WaitForChild("EquipmentController") :: ModuleScript)
local RebirthControllerModule = require(ControllersFolder:WaitForChild("RebirthController") :: ModuleScript)
local MovementControllerModule = require(ControllersFolder:WaitForChild("MovementController") :: ModuleScript)
local WorldControllerModule = require(ControllersFolder:WaitForChild("WorldController") :: ModuleScript)
local CollectibleControllerModule = require(ControllersFolder:WaitForChild("CollectibleController") :: ModuleScript)
local RampAndHoopControllerModule = require(ControllersFolder:WaitForChild("RampAndHoopController") :: ModuleScript)
local RaceControllerModule = require(ControllersFolder:WaitForChild("RaceController") :: ModuleScript)

print("[Client] Initializing SpeedMonster controllers...")

-- 1. Construction & Dependency Injection
local dataController = DataControllerModule.new()
local settingsController = SettingsControllerModule.new(dataController)
local equipmentController = EquipmentControllerModule.new(dataController)
local rebirthController = RebirthControllerModule.new(dataController)
local movementController = MovementControllerModule.new(dataController, settingsController)
local worldController = WorldControllerModule.new(dataController)
local collectibleController = CollectibleControllerModule.new()
local rampAndHoopController = RampAndHoopControllerModule.new()
local raceController = RaceControllerModule.new()

local controllers = {
	dataController,
	settingsController,
	equipmentController,
	rebirthController,
	movementController,
	worldController,
	collectibleController,
	rampAndHoopController,
	raceController,
}

-- 2. Init phase (wire internal signals & network listeners)
for _, controller in controllers do
	if typeof(controller.Init) == "function" then
		controller:Init()
	end
end

-- 3. Start phase (start loops, connect to character & camera)
for _, controller in controllers do
	if typeof(controller.Start) == "function" then
		controller:Start()
	end
end

print(`[Client] Successfully started {#controllers} controllers!`)
