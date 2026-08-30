--!strict
--[[
    WorldRemotes.luau
    Typed network contracts for world teleports, collectibles, obby chests, ramps, and hoops.
]]

local Remotes = require(script.Parent.Remotes)

local WorldRemotes = {
	TeleportWorld = Remotes.getOrCreate("RemoteFunction", "TeleportWorld") :: RemoteFunction,
	ClaimCollectible = Remotes.getOrCreate("RemoteFunction", "ClaimCollectible") :: RemoteFunction,
	ClaimCollectibleEvent = Remotes.getOrCreate("RemoteEvent", "ClaimCollectibleEvent") :: RemoteEvent,
	ClaimChest = Remotes.getOrCreate("RemoteFunction", "ClaimChest") :: RemoteFunction,
	TreadmillState = Remotes.getOrCreate("RemoteEvent", "TreadmillState") :: RemoteEvent,
	HoopPassed = Remotes.getOrCreate("RemoteEvent", "HoopPassed") :: RemoteEvent,
	CollectibleSpawned = Remotes.getOrCreate("RemoteEvent", "CollectibleSpawned") :: RemoteEvent,
	CollectibleCollected = Remotes.getOrCreate("RemoteEvent", "CollectibleCollected") :: RemoteEvent,
}

return WorldRemotes
