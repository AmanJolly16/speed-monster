--!strict
--[[
    QuestController.luau
    Client controller managing active Daily and Weekly quest queries,
    progress change signals, and reward claims.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RetentionRemotes = require(ReplicatedStorage.Shared.Utility.Network.RetentionRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local QuestController = {}
QuestController.__index = QuestController

function QuestController.new(dataController: any)
	local self = setmetatable({}, QuestController)
	self._dataController = dataController

	self.QuestsUpdated = Signal.new() :: Signal.Signal<void>
	self.QuestClaimed = Signal.new() :: Signal.Signal<string, number> -- (questId, gemsAwarded)

	return self
end

function QuestController:Init(): ()
	RetentionRemotes.QuestsUpdated.OnClientEvent:Connect(function()
		self.QuestsUpdated:Fire()
	end)
end

function QuestController:Start(): ()
	-- Runtime lifecycle
end

function QuestController:ClaimQuest(questId: string): (boolean, string, number?)
	local result = RetentionRemotes.ClaimQuest:InvokeServer(questId)
	if typeof(result) == "table" then
		if result.success == true and result.gemReward then
			self.QuestClaimed:Fire(questId, result.gemReward)
		end
		return result.success == true, result.message or "", result.gemReward
	end
	return false, "Network error.", nil
end

function QuestController:Destroy(): ()
	self.QuestsUpdated:Destroy()
	self.QuestClaimed:Destroy()
end

return QuestController
