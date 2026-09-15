--!strict
--[[
    MonetizationRemotes.luau
    Typed network contracts for Gamepasses, Developer Products, and purchase events.
]]

local Remotes = require(script.Parent.Remotes)

local MonetizationRemotes = {
	GamePassPurchased = Remotes.getOrCreate("RemoteEvent", "GamePassPurchased") :: RemoteEvent,
	PromptBuyGamePass = Remotes.getOrCreate("RemoteEvent", "PromptBuyGamePass") :: RemoteEvent,
	ProductPurchased = Remotes.getOrCreate("RemoteEvent", "ProductPurchased") :: RemoteEvent,
	GiftReceived = Remotes.getOrCreate("RemoteEvent", "GiftReceived") :: RemoteEvent,
	SetPendingGift = Remotes.getOrCreate("RemoteFunction", "SetPendingGift") :: RemoteFunction,
	DevToggleGamePass = Remotes.getOrCreate("RemoteFunction", "DevToggleGamePass") :: RemoteFunction,
}

return MonetizationRemotes
