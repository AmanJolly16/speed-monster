--!strict
--[[
    RaceRemotes.luau
    Typed network contracts for the Multiplayer Race Minigame.
]]

local Remotes = require(script.Parent.Remotes)

local RaceRemotes = {
	JoinRace = Remotes.getOrCreate("RemoteFunction", "JoinRace") :: RemoteFunction,
	RaceStateChanged = Remotes.getOrCreate("RemoteEvent", "RaceStateChanged") :: RemoteEvent,
	RaceFinished = Remotes.getOrCreate("RemoteEvent", "RaceFinished") :: RemoteEvent,
	RaceCheckpoint = Remotes.getOrCreate("RemoteEvent", "RaceCheckpoint") :: RemoteEvent,
}

return RaceRemotes
