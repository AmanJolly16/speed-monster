--!strict
--[[
    LeaderboardRemotes.luau
    Network contracts for Global Leaderboard data synchronization and updates.
]]

local Remotes = require(script.Parent.Remotes)

local LeaderboardRemotes = {
	GetLeaderboardData = Remotes.getOrCreate("RemoteFunction", "GetLeaderboardData") :: RemoteFunction,
	LeaderboardDataUpdated = Remotes.getOrCreate("RemoteEvent", "LeaderboardDataUpdated") :: RemoteEvent,
}

return LeaderboardRemotes
