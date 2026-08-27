--!strict
--[[
    Main Server Entry Point (init.server.luau)
    Bootstraps all server services using a two-phase lifecycle (Init -> Start).
]]

local ServerScriptService = game:GetService("ServerScriptService")

local ServicesFolder = ServerScriptService:WaitForChild("Server"):WaitForChild("Services")

local PlayerDataServiceModule = require(ServicesFolder:WaitForChild("PlayerDataService") :: ModuleScript)
local SpeedServiceModule = require(ServicesFolder:WaitForChild("SpeedService") :: ModuleScript)

print("[Server] Initializing SpeedMonster backend services...")

-- 1. Construction & Dependency Injection
local playerDataService = PlayerDataServiceModule.new()
local speedService = SpeedServiceModule.new(playerDataService)

local services = {
	playerDataService,
	speedService,
}

-- 2. Init phase (wire remotes & event connections)
for _, service in services do
	if typeof(service.Init) == "function" then
		service:Init()
	end
end

-- 3. Start phase (start game loops & lifecycle tracking)
for _, service in services do
	if typeof(service.Start) == "function" then
		service:Start()
	end
end

print(`[Server] Successfully started {#services} services!`)
