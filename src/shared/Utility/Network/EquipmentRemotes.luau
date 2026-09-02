--!strict
--[[
    EquipmentRemotes.luau
    Typed network contracts for shoes, trails, and auras purchasing and equipping.
]]

local Remotes = require(script.Parent.Remotes)

local EquipmentRemotes = {
	EquipShoe = Remotes.getOrCreate("RemoteFunction", "EquipShoe") :: RemoteFunction,
	BuyTrail = Remotes.getOrCreate("RemoteFunction", "BuyTrail") :: RemoteFunction,
	EquipTrail = Remotes.getOrCreate("RemoteFunction", "EquipTrail") :: RemoteFunction,
	BuyAura = Remotes.getOrCreate("RemoteFunction", "BuyAura") :: RemoteFunction,
	EquipAura = Remotes.getOrCreate("RemoteFunction", "EquipAura") :: RemoteFunction,
	EquipmentChanged = Remotes.getOrCreate("RemoteEvent", "EquipmentChanged") :: RemoteEvent,
}

return EquipmentRemotes
