--!strict
--[[
    Main Server Entry Point (init.server.luau)
    Bootstraps all server services and handlers using a two-phase lifecycle (Init -> Start).
]]

local ServerScriptService = game:GetService("ServerScriptService")

local ServerFolder = ServerScriptService:WaitForChild("Server")
local ServicesFolder = ServerFolder:WaitForChild("Services")
local HandlersFolder = ServerFolder:WaitForChild("Handlers")

local PlayerDataServiceModule = require(ServicesFolder:WaitForChild("PlayerDataService") :: ModuleScript)
local MonetizationServiceModule = require(ServicesFolder:WaitForChild("MonetizationService") :: ModuleScript)
local EquipmentServiceModule = require(ServicesFolder:WaitForChild("EquipmentService") :: ModuleScript)
local RebirthServiceModule = require(ServicesFolder:WaitForChild("RebirthService") :: ModuleScript)
local SpeedServiceModule = require(ServicesFolder:WaitForChild("SpeedService") :: ModuleScript)
local WorldServiceModule = require(ServicesFolder:WaitForChild("WorldService") :: ModuleScript)
local TreadmillServiceModule = require(ServicesFolder:WaitForChild("TreadmillService") :: ModuleScript)
local CollectibleServiceModule = require(ServicesFolder:WaitForChild("CollectibleService") :: ModuleScript)
local ChestServiceModule = require(ServicesFolder:WaitForChild("ChestService") :: ModuleScript)
local RaceServiceModule = require(ServicesFolder:WaitForChild("RaceService") :: ModuleScript)
local RewardServiceModule = require(ServicesFolder:WaitForChild("RewardService") :: ModuleScript)
local WheelServiceModule = require(ServicesFolder:WaitForChild("WheelService") :: ModuleScript)
local QuestServiceModule = require(ServicesFolder:WaitForChild("QuestService") :: ModuleScript)
local DayNightServiceModule = require(ServicesFolder:WaitForChild("DayNightService") :: ModuleScript)
local LeaderboardServiceModule = require(ServicesFolder:WaitForChild("LeaderboardService") :: ModuleScript)
local CodeServiceModule = require(ServicesFolder:WaitForChild("CodeService") :: ModuleScript)
local BadgeServiceModule = require(ServicesFolder:WaitForChild("BadgeService") :: ModuleScript)
local AFKServiceModule = require(ServicesFolder:WaitForChild("AFKService") :: ModuleScript)

local ShoePadHandlerModule = require(HandlersFolder:WaitForChild("ShoePadHandler") :: ModuleScript)

print("[Server] Initializing SpeedMonster backend services...")

-- 1. Construction & Dependency Injection
local playerDataService = PlayerDataServiceModule.new()
_G.PlayerDataService = playerDataService
local equipmentService = EquipmentServiceModule.new(playerDataService)
local monetizationService = MonetizationServiceModule.new(playerDataService, equipmentService)
local rebirthService = RebirthServiceModule.new(playerDataService, monetizationService)
local speedService = SpeedServiceModule.new(playerDataService, equipmentService, monetizationService)
local worldService = WorldServiceModule.new(playerDataService)
local treadmillService = TreadmillServiceModule.new(playerDataService, equipmentService, monetizationService)
local afkService = AFKServiceModule.new(playerDataService, treadmillService)
local collectibleService = CollectibleServiceModule.new(playerDataService, equipmentService, monetizationService)
local chestService = ChestServiceModule.new(playerDataService, equipmentService, monetizationService)
local raceService = RaceServiceModule.new(playerDataService, monetizationService)
local rewardService = RewardServiceModule.new(playerDataService, equipmentService, rebirthService, monetizationService)
local wheelService = WheelServiceModule.new(playerDataService, equipmentService, monetizationService, rebirthService)
local codeService = CodeServiceModule.new(playerDataService, equipmentService, rebirthService, monetizationService, wheelService)
local dayNightService = DayNightServiceModule.new()
local questService = QuestServiceModule.new(
	playerDataService,
	speedService,
	collectibleService,
	raceService,
	rebirthService,
	chestService
)
local leaderboardService = LeaderboardServiceModule.new(playerDataService)
local badgeService = BadgeServiceModule.new(playerDataService, rebirthService)

local shoePadHandler = ShoePadHandlerModule.new(equipmentService)

local modules = {
	playerDataService,
	monetizationService,
	equipmentService,
	rebirthService,
	speedService,
	worldService,
	treadmillService,
	afkService,
	collectibleService,
	chestService,
	raceService,
	rewardService,
	wheelService,
	codeService,
	dayNightService,
	questService,
	leaderboardService,
	badgeService,
	shoePadHandler,
}

-- 2. Init phase (wire remotes & event connections)
for _, module in modules do
	if typeof(module.Init) == "function" then
		module:Init()
	end
end

-- 3. Start phase (start game loops & lifecycle tracking)
for _, module in modules do
	if typeof(module.Start) == "function" then
		module:Start()
	end
end

print(`[Server] Successfully started {#modules} server modules!`)
