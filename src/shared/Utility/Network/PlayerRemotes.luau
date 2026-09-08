--!strict
--[[
    PlayerRemotes.luau
    Typed network contracts for player speed, profile data synchronization, and settings.
]]

local Remotes = require(script.Parent.Remotes)

local PlayerRemotes = {
	SpeedTick = Remotes.getOrCreate("RemoteEvent", "SpeedTick") :: RemoteEvent,
	SyncData = Remotes.getOrCreate("RemoteEvent", "SyncData") :: RemoteEvent,
	UpdateSetting = Remotes.getOrCreate("RemoteEvent", "UpdateSetting") :: RemoteEvent,
	RequestProfile = Remotes.getOrCreate("RemoteFunction", "RequestProfile") :: RemoteFunction,
	RedeemCode = Remotes.getOrCreate("RemoteFunction", "RedeemCode") :: RemoteFunction,
	DevResetData = Remotes.getOrCreate("RemoteFunction", "DevResetData") :: RemoteFunction,
}

return PlayerRemotes
