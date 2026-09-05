--!strict
--[[
    ChatController.luau
    Client controller managing TextChatService formatting and chat tags in SpeedMonster:
    - Automatically attaches "[👑VIP]" yellow tag and colors the player's name yellow for VIP gamepass owners
    - Fully compatible with Roblox TextChatService and RichText styling
]]

local Players = game:GetService("Players")
local TextChatService = game:GetService("TextChatService")

local VIP_COLOR_HEX = "#FFD700" -- Vibrant Yellow / Gold
local VIP_TAG = "👑VIP"

local ChatController = {}
ChatController.__index = ChatController

function ChatController.new(dataController: any?, monetizationController: any?)
	local self = setmetatable({}, ChatController)
	self._dataController = dataController
	self._monetizationController = monetizationController
	self._connections = {} :: { RBXScriptConnection }

	return self
end

function ChatController:Init(): ()
	self:_setupTextChatService()
	print("[ChatController] Initialized TextChatService VIP chat tag integration.")
end

function ChatController:Start(): ()
end

local CATEGORY_COLORS: { [string]: string } = {
	Speed = "#FFB300", -- Amber / Lightning Gold (⚡)
	Gems = "#00E5FF", -- Diamond Cyan (💎)
	Rebirths = "#00FF88", -- Emerald Green (🔄)
	RacesWon = "#FF5500", -- Fire Orange / Trophy (🏆)
}

function ChatController:_setupTextChatService(): ()
	local function formatChatPrefix(sender: Player, originalPrefix: string?): string
		local nameText = if originalPrefix and originalPrefix ~= "" then originalPrefix else sender.DisplayName
		local isVIP = sender:GetAttribute("IsVIP") == true
		local lbTag = sender:GetAttribute("LeaderboardTag") :: string?
		local lbCategory = sender:GetAttribute("LeaderboardCategory") :: string?

		-- Fallback check for local player VIP
		if not isVIP and sender == Players.LocalPlayer then
			if self._monetizationController and self._monetizationController:UserOwnsGamepass("VIP") then
				isVIP = true
			end
		end

		local prefixParts: { string } = {}

		-- 1. Leaderboard Rank Tag (e.g. [⚡ #5], [💎 #17], [🔄 #3], [🏆 #1])
		if lbTag and lbTag ~= "" then
			local tagColor = (lbCategory and CATEGORY_COLORS[lbCategory]) or "#00E5FF"
			table.insert(prefixParts, `<font color="{tagColor}"><b>{lbTag}</b></font>`)
		end

		-- 2. VIP Tag & Player Name
		if isVIP then
			table.insert(prefixParts, `<font color="{VIP_COLOR_HEX}"><b>[{VIP_TAG}]</b> {nameText}</font>`)
		else
			if #prefixParts > 0 then
				table.insert(prefixParts, nameText)
			else
				return originalPrefix or nameText
			end
		end

		return table.concat(prefixParts, " ")
	end

	pcall(function()
		TextChatService.OnIncomingMessage = function(message: TextChatMessage)
			local properties = Instance.new("TextChatMessageProperties")

			if message.TextSource then
				local sender = Players:GetPlayerByUserId(message.TextSource.UserId)
				if sender then
					properties.PrefixText = formatChatPrefix(sender, message.PrefixText)
				end
			end

			return properties
		end
	end)
end

function ChatController:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
end

return ChatController
