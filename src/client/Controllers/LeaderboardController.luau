--!strict
--[[
    LeaderboardController.luau
    Client controller managing global leaderboard rankings:
    - Maintains local in-memory cache of Top 100 rankings for Speed, Gems, Rebirths, and RacesWon
    - Listens to 60-second broadcast updates from LeaderboardService
    - Exposes event signals and getter functions for UI binders and in-world leaderboard surface boards
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local LeaderboardConfig = require(ReplicatedStorage.Shared.Config.LeaderboardConfig)
local LeaderboardRemotes = require(ReplicatedStorage.Shared.Utility.Network.LeaderboardRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)
local Types = require(ReplicatedStorage.Shared.Types.PlayerTypes)

export type LeaderboardCategory = LeaderboardConfig.LeaderboardCategory
export type LeaderboardEntry = Types.LeaderboardEntry
export type LeaderboardCategoryData = Types.LeaderboardCategoryData

local LeaderboardController = {}
LeaderboardController.__index = LeaderboardController

function LeaderboardController.new()
	local self = setmetatable({}, LeaderboardController)
	self._cache = {} :: { [string]: LeaderboardCategoryData }
	self._connections = {} :: { RBXScriptConnection }

	self.LeaderboardUpdated = Signal.new() :: Signal.Signal<string, LeaderboardCategoryData>
	self.AllLeaderboardsUpdated = Signal.new() :: Signal.Signal<{ [string]: LeaderboardCategoryData }>

	return self
end

function LeaderboardController:Init(): ()
	-- Listen for real-time 60-second global leaderboard updates broadcast from server
	table.insert(
		self._connections,
		LeaderboardRemotes.LeaderboardDataUpdated.OnClientEvent:Connect(function(payload: { [string]: LeaderboardCategoryData })
			if typeof(payload) == "table" then
				self._cache = payload
				self.AllLeaderboardsUpdated:Fire(payload)

				for cat, data in pairs(payload) do
					self.LeaderboardUpdated:Fire(cat, data)
				end
			end
		end)
	)
end

function LeaderboardController:Start(): ()
	-- Initial query on client boot
	task.spawn(function()
		local data = LeaderboardRemotes.GetLeaderboardData:InvokeServer()
		if typeof(data) == "table" then
			self._cache = data
			self.AllLeaderboardsUpdated:Fire(data)
			for cat, catData in pairs(data) do
				self.LeaderboardUpdated:Fire(cat, catData)
			end
			print("[LeaderboardController] Initialized global leaderboard cache.")
		end
	end)
end

--[[
    Returns the cached Top 100 rankings for a specific category.
]]
function LeaderboardController:GetLeaderboard(category: string): LeaderboardCategoryData?
	return self._cache[category]
end

--[[
    Returns all cached leaderboard categories.
]]
function LeaderboardController:GetAllLeaderboards(): { [string]: LeaderboardCategoryData }
	return self._cache
end

--[[
    Manually requests fresh rankings from server.
]]
function LeaderboardController:RequestRefresh(): ()
	task.spawn(function()
		local data = LeaderboardRemotes.GetLeaderboardData:InvokeServer()
		if typeof(data) == "table" then
			self._cache = data
			self.AllLeaderboardsUpdated:Fire(data)
			for cat, catData in pairs(data) do
				self.LeaderboardUpdated:Fire(cat, catData)
			end
		end
	end)
end

function LeaderboardController:Destroy(): ()
	for _, conn in ipairs(self._connections) do
		conn:Disconnect()
	end
	table.clear(self._connections)
	self.LeaderboardUpdated:Destroy()
	self.AllLeaderboardsUpdated:Destroy()
end

return LeaderboardController
