--!strict
--[[
    Main Client Entry Point (init.client.luau)
    Bootstraps all client controllers using a two-phase lifecycle (Init -> Start).
]]

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

-- Force landscape orientation for mobile devices (phones & tablets)
pcall(function()
	StarterGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
end)

local localPlayer = Players.LocalPlayer
local playerGui = localPlayer:FindFirstChildOfClass("PlayerGui") or localPlayer:WaitForChild("PlayerGui", 5) :: PlayerGui?
if playerGui then
	pcall(function()
		playerGui.ScreenOrientation = Enum.ScreenOrientation.LandscapeSensor
	end)
end

local PlayerScripts = localPlayer:WaitForChild("PlayerScripts")
local ClientFolder = PlayerScripts:WaitForChild("Client")
local ControllersFolder = ClientFolder:WaitForChild("Controllers")

local DataControllerModule = require(ControllersFolder:WaitForChild("DataController") :: ModuleScript)
local SettingsControllerModule = require(ControllersFolder:WaitForChild("SettingsController") :: ModuleScript)
local EquipmentControllerModule = require(ControllersFolder:WaitForChild("EquipmentController") :: ModuleScript)
local ShoePadControllerModule = require(ControllersFolder:WaitForChild("ShoePadController") :: ModuleScript)
local RebirthControllerModule = require(ControllersFolder:WaitForChild("RebirthController") :: ModuleScript)
local MovementControllerModule = require(ControllersFolder:WaitForChild("MovementController") :: ModuleScript)
local WorldControllerModule = require(ControllersFolder:WaitForChild("WorldController") :: ModuleScript)
local TreadmillControllerModule = require(ControllersFolder:WaitForChild("TreadmillController") :: ModuleScript)
local CollectibleControllerModule = require(ControllersFolder:WaitForChild("CollectibleController") :: ModuleScript)
local RampAndHoopControllerModule = require(ControllersFolder:WaitForChild("RampAndHoopController") :: ModuleScript)
local RaceControllerModule = require(ControllersFolder:WaitForChild("RaceController") :: ModuleScript)
local RewardControllerModule = require(ControllersFolder:WaitForChild("RewardController") :: ModuleScript)
local QuestControllerModule = require(ControllersFolder:WaitForChild("QuestController") :: ModuleScript)
local WheelControllerModule = require(ControllersFolder:WaitForChild("WheelController") :: ModuleScript)
local MonetizationControllerModule = require(ControllersFolder:WaitForChild("MonetizationController") :: ModuleScript)
local UIControllerModule = require(ControllersFolder:WaitForChild("UIController") :: ModuleScript)
local AudioControllerModule = require(ControllersFolder:WaitForChild("AudioController") :: ModuleScript)
local LeaderboardControllerModule = require(ControllersFolder:WaitForChild("LeaderboardController") :: ModuleScript)
local ChatControllerModule = require(ControllersFolder:WaitForChild("ChatController") :: ModuleScript)
local OverheadControllerModule = require(ControllersFolder:WaitForChild("OverheadController") :: ModuleScript)
local ZoneControllerModule = require(ControllersFolder:WaitForChild("ZoneController") :: ModuleScript)
local LoadingControllerModule = require(ControllersFolder:WaitForChild("LoadingController") :: ModuleScript)
local AFKControllerModule = require(ControllersFolder:WaitForChild("AFKController") :: ModuleScript)

print("[Client] Initializing SpeedMonster controllers...")

-- 0. Initialize & Display Loading Screen immediately
local loadingController = LoadingControllerModule.new()
loadingController:Init()

-- 1. Construction & Dependency Injection
local dataController = DataControllerModule.new()
local settingsController = SettingsControllerModule.new(dataController)
local monetizationController = MonetizationControllerModule.new(dataController)
local equipmentController = EquipmentControllerModule.new(dataController)
local shoePadController = ShoePadControllerModule.new(dataController, monetizationController)
local rebirthController = RebirthControllerModule.new(dataController)
local movementController = MovementControllerModule.new(dataController, settingsController)
local raceController = RaceControllerModule.new()
local zoneController = ZoneControllerModule.new(raceController)
local worldController = WorldControllerModule.new(dataController, zoneController)
local treadmillController = TreadmillControllerModule.new(dataController, settingsController, monetizationController)
local afkController = AFKControllerModule.new(treadmillController)
local collectibleController = CollectibleControllerModule.new(dataController, monetizationController)
local rampAndHoopController = RampAndHoopControllerModule.new(dataController, monetizationController)
local rewardController = RewardControllerModule.new(dataController)
local questController = QuestControllerModule.new(dataController)
local wheelController = WheelControllerModule.new(dataController)
local leaderboardController = LeaderboardControllerModule.new()
local audioController = AudioControllerModule.new(dataController, settingsController, raceController)
local uiController = UIControllerModule.new(
	dataController,
	rebirthController,
	equipmentController,
	raceController,
	questController,
	wheelController,
	rewardController,
	monetizationController,
	leaderboardController,
	zoneController,
	worldController,
	settingsController
)
local chatController = ChatControllerModule.new(dataController, monetizationController)
local overheadController = OverheadControllerModule.new()

local controllers = {
	loadingController,
	dataController,
	settingsController,
	equipmentController,
	shoePadController,
	rebirthController,
	movementController,
	zoneController,
	worldController,
	treadmillController,
	afkController,
	collectibleController,
	rampAndHoopController,
	raceController,
	rewardController,
	questController,
	wheelController,
	leaderboardController,
	monetizationController,
	uiController,
	audioController,
	chatController,
	overheadController,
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
