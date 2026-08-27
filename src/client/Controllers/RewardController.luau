--!strict
--[[
    RewardController.luau
    Client controller managing 7-Day Login Streak claims, session playtime tracking,
    and milestone reward claim requests.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local RewardData = require(ReplicatedStorage.Shared.Config.RewardData)
local RetentionRemotes = require(ReplicatedStorage.Shared.Utility.Network.RetentionRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local RewardController = {}
RewardController.__index = RewardController

function RewardController.new(dataController: any)
	local self = setmetatable({}, RewardController)
	self._dataController = dataController
	self._sessionStart = os.clock()
	self._connections = {} :: { RBXScriptConnection }

	self.DailyClaimed = Signal.new() :: Signal.Signal<RewardData.DailyReward>
	self.PlaytimeClaimed = Signal.new() :: Signal.Signal<number> -- tier
	self.PlaytimeTick = Signal.new() :: Signal.Signal<number> -- seconds elapsed

	return self
end

function RewardController:Init(): ()
	-- Initialization
end

function RewardController:Start(): ()
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function()
			local elapsed = math.floor(os.clock() - self._sessionStart)
			self.PlaytimeTick:Fire(elapsed)
		end)
	)
end

function RewardController:ClaimDailyReward(): (boolean, string, RewardData.DailyReward?)
	local result = RetentionRemotes.ClaimDailyReward:InvokeServer()
	if typeof(result) == "table" then
		if result.success and result.reward then
			self.DailyClaimed:Fire(result.reward)
		end
		return result.success == true, result.message or "", result.reward
	end
	return false, "Network error.", nil
end

function RewardController:ClaimPlaytimeReward(tierNumber: number): (boolean, string)
	local result = RetentionRemotes.ClaimPlaytimeReward:InvokeServer(tierNumber)
	if typeof(result) == "table" then
		if result.success then
			self.PlaytimeClaimed:Fire(tierNumber)
		end
		return result.success == true, result.message or ""
	end
	return false, "Network error."
end

function RewardController:GetSessionSeconds(): number
	return math.floor(os.clock() - self._sessionStart)
end

function RewardController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	self.DailyClaimed:Destroy()
	self.PlaytimeClaimed:Destroy()
	self.PlaytimeTick:Destroy()
end

return RewardController
