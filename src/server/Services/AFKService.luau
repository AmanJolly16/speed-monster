--!strict
--[[
    AFKService.luau
    Authoritative server service handling AFK reconnect session handshakes
    and automated treadmill resumption for seamless overnight grinding.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AFKRemotes = require(ReplicatedStorage.Shared.Utility.Network.AFKRemotes)

local AFKService = {}
AFKService.__index = AFKService

function AFKService.new(playerDataService: any, treadmillService: any)
	local self = setmetatable({}, AFKService)
	self._playerDataService = playerDataService
	self._treadmillService = treadmillService
	self._pendingResumes = {} :: { [Player]: string }
	self._connections = {} :: { RBXScriptConnection }

	return self
end

function AFKService:Init(): ()
	print("[AFKService] Initializing server AFK Reconnect & Auto-Resume Service...")

	-- Client notification of impending AFK Rejoin
	AFKRemotes.AFKRejoinNotification.OnServerEvent:Connect(function(player: Player, treadmillId: unknown)
		if typeof(treadmillId) == "string" and treadmillId ~= "" then
			print(`[AFKService] Player '{player.Name}' signaled AFK reconnect for treadmill '{treadmillId}'.`)
		end
	end)

	-- Handle player connection & inspect TeleportData
	local function onPlayerAdded(player: Player)
		local joinData = player:GetJoinData()
		local teleportData = joinData and joinData.TeleportData

		if typeof(teleportData) == "table" and (teleportData :: any).isAfkRejoin == true then
			local targetTreadmillId = (teleportData :: any).autoResumeTreadmillId
			if typeof(targetTreadmillId) == "string" and targetTreadmillId ~= "" then
				print(`[AFKService] Player '{player.Name}' joined from AFK Rejoin session. Target Treadmill: '{targetTreadmillId}'`)
				self._pendingResumes[player] = targetTreadmillId
				self:_scheduleResume(player, targetTreadmillId)
			end
		end
	end

	table.insert(self._connections, Players.PlayerAdded:Connect(onPlayerAdded))
	table.insert(self._connections, Players.PlayerRemoving:Connect(function(player)
		self._pendingResumes[player] = nil
	end))

	for _, p in ipairs(Players:GetPlayers()) do
		task.spawn(function()
			onPlayerAdded(p)
		end)
	end
end

function AFKService:Start(): ()
	print("[AFKService] AFK Service started.")
end

function AFKService:_scheduleResume(player: Player, treadmillId: string): ()
	task.spawn(function()
		-- Wait for player profile to be loaded
		local waited = 0
		while waited < 10 and player.Parent == Players do
			if self._playerDataService:Get(player) then
				break
			end
			waited += task.wait(0.2)
		end

		if player.Parent ~= Players then
			return
		end

		-- Wait for character
		local character = player.Character or player.CharacterAdded:Wait()
		local rootPart = character:WaitForChild("HumanoidRootPart", 10) :: BasePart?
		local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?

		if not rootPart or not humanoid then
			return
		end

		task.wait(1.0) -- Grace interval for map replication

		if player.Parent == Players and self._treadmillService then
			print(`[AFKService] Executing authoritative AutoMount for '{player.Name}' on treadmill '{treadmillId}'...`)
			self._treadmillService:AutoMountPlayer(player, treadmillId)
		end
	end)
end

function AFKService:Destroy(): ()
	for _, conn in self._connections do
		conn:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._pendingResumes)
end

return AFKService
