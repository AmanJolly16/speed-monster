--!strict
--[[
    RetentionRemotes.luau
    Typed network contracts for Daily Login, Playtime Rewards, Quests, Fortune Wheel, and Shop purchases.
]]

local Remotes = require(script.Parent.Remotes)

local RetentionRemotes = {
	ClaimDailyReward = Remotes.getOrCreate("RemoteFunction", "ClaimDailyReward") :: RemoteFunction,
	ClaimPlaytimeReward = Remotes.getOrCreate("RemoteFunction", "ClaimPlaytimeReward") :: RemoteFunction,
	ResetPlaytimeCycle = Remotes.getOrCreate("RemoteFunction", "ResetPlaytimeCycle") :: RemoteFunction,
	ClaimQuest = Remotes.getOrCreate("RemoteFunction", "ClaimQuest") :: RemoteFunction,
	SpinWheel = Remotes.getOrCreate("RemoteFunction", "SpinWheel") :: RemoteFunction,
	ClaimWheelPrize = Remotes.getOrCreate("RemoteEvent", "ClaimWheelPrize") :: RemoteEvent,
	QuestsUpdated = Remotes.getOrCreate("RemoteEvent", "QuestsUpdated") :: RemoteEvent,
}

return RetentionRemotes
