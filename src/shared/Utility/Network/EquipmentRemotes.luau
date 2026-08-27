--!strict
--[[
    EquipmentRemotes.luau
    Typed network contracts for shoes and trails purchasing and equipping.
]]

local Remotes = require(script.Parent.Remotes)

local EquipmentRemotes = {
	EquipShoe = Remotes.getOrCreate("RemoteFunction", "EquipShoe") :: RemoteFunction,
	BuyTrail = Remotes.getOrCreate("RemoteFunction", "BuyTrail") :: RemoteFunction,
	EquipTrail = Remotes.getOrCreate("RemoteFunction", "EquipTrail") :: RemoteFunction,
	EquipmentChanged = Remotes.getOrCreate("RemoteEvent", "EquipmentChanged") :: RemoteEvent,
}

return EquipmentRemotes
