--!strict
--[[
    RebirthRemotes.luau
    Typed network contracts for rebirth requests and broadcast events.
]]

local Remotes = require(script.Parent.Remotes)

local RebirthRemotes = {
	RequestRebirth = Remotes.getOrCreate("RemoteFunction", "RequestRebirth") :: RemoteFunction,
	RebirthOccurred = Remotes.getOrCreate("RemoteEvent", "RebirthOccurred") :: RemoteEvent,
}

return RebirthRemotes
