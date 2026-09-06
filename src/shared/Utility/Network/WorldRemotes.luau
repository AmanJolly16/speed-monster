--!strict
--[[
    WorldRemotes.luau
    Typed network contracts for world teleports, collectibles, obby chests, ramps, hoops, and treadmills.
]]

local Remotes = require(script.Parent.Remotes)

local WorldRemotes = {
	TeleportWorld = Remotes.getOrCreate("RemoteFunction", "TeleportWorld") :: RemoteFunction,
	ClaimCollectible = Remotes.getOrCreate("RemoteFunction", "ClaimCollectible") :: RemoteFunction,
	ClaimCollectibleEvent = Remotes.getOrCreate("RemoteEvent", "ClaimCollectibleEvent") :: RemoteEvent,
	ClaimChest = Remotes.getOrCreate("RemoteFunction", "ClaimChest") :: RemoteFunction,
	ChestClaimedEvent = Remotes.getOrCreate("RemoteEvent", "ChestClaimedEvent") :: RemoteEvent,
	TreadmillState = Remotes.getOrCreate("RemoteEvent", "TreadmillState") :: RemoteEvent,
	RequestTreadmillMount = Remotes.getOrCreate("RemoteFunction", "RequestTreadmillMount") :: RemoteFunction,
	RequestTreadmillDismount = Remotes.getOrCreate("RemoteEvent", "RequestTreadmillDismount") :: RemoteEvent,
	TreadmillStep = Remotes.getOrCreate("RemoteEvent", "TreadmillStep") :: RemoteEvent,
	TreadmillOccupancyChanged = Remotes.getOrCreate("RemoteEvent", "TreadmillOccupancyChanged") :: RemoteEvent,
	HoopPassed = Remotes.getOrCreate("RemoteEvent", "HoopPassed") :: RemoteEvent,
	RampLaunched = Remotes.getOrCreate("RemoteEvent", "RampLaunched") :: RemoteEvent,
	CollectibleSpawned = Remotes.getOrCreate("RemoteEvent", "CollectibleSpawned") :: RemoteEvent,
	CollectibleCollected = Remotes.getOrCreate("RemoteEvent", "CollectibleCollected") :: RemoteEvent,
	RequestPortalTeleport = Remotes.getOrCreate("RemoteFunction", "RequestPortalTeleport") :: RemoteFunction,
	PortalTeleportedEvent = Remotes.getOrCreate("RemoteEvent", "PortalTeleportedEvent") :: RemoteEvent,
}

return WorldRemotes
