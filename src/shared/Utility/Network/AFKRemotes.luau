--!strict
--[[
    AFKRemotes.luau
    Typed network contracts for AFK inactivity tracking, session refresh notifications,
    and treadmill auto-resume coordination.
]]

local Remotes = require(script.Parent.Remotes)

local AFKRemotes = {
	RequestAFKResume = Remotes.getOrCreate("RemoteFunction", "RequestAFKResume") :: RemoteFunction,
	AFKRejoinNotification = Remotes.getOrCreate("RemoteEvent", "AFKRejoinNotification") :: RemoteEvent,
}

return AFKRemotes
