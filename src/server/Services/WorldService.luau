--!strict
--[[
    WorldService.luau
    Authoritative server service managing world teleports, portal validation,
    and rebirth gate checks across extensible game worlds.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local WorldConfig = require(ReplicatedStorage.Shared.Config.WorldConfig)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local PORTAL_TAG = "WorldPortal"

local WorldService = {}
WorldService.__index = WorldService

function WorldService.new(playerDataService: any)
	local self = setmetatable({}, WorldService)
	self._playerDataService = playerDataService
	self._connections = {} :: { RBXScriptConnection }
	self._teleportDebounce = {} :: { [Player]: number }

	self.PlayerTeleported = Signal.new() :: Signal.Signal<Player, string>

	return self
end

function WorldService:Init(): ()
	WorldRemotes.TeleportWorld.OnServerInvoke = function(player: Player, worldId: unknown)
		if typeof(worldId) ~= "string" then
			return { success = false, message = "Invalid world ID." }
		end
		return self:TeleportPlayerToWorld(player, worldId :: string)
	end

	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal(PORTAL_TAG):Connect(function(portal)
			self:_setupPortal(portal)
		end)
	)

	for _, portal in CollectionService:GetTagged(PORTAL_TAG) do
		self:_setupPortal(portal)
	end
end

function WorldService:Start(): ()
	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._teleportDebounce[player] = nil
		end)
	)
end

function WorldService:TeleportPlayerToWorld(player: Player, worldId: string): { success: boolean, message: string }
	local worldDef = WorldConfig.getWorld(worldId)
	if not worldDef then
		return { success = false, message = "World does not exist." }
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	if profile.Rebirths < worldDef.RequiredRebirths then
		return {
			success = false,
			message = `Requires {worldDef.RequiredRebirths} Rebirths to unlock {worldDef.DisplayName}! (You have {profile.Rebirths})`,
		}
	end

	local character = player.Character
	if not character then
		return { success = false, message = "Character not spawned." }
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		return { success = false, message = "RootPart not found." }
	end

	-- Safe teleport
	rootPart.CFrame = CFrame.new(worldDef.SpawnPosition)
	self.PlayerTeleported:Fire(player, worldId)

	return { success = true, message = `Teleported to {worldDef.DisplayName}!` }
end

function WorldService:_setupPortal(portal: Instance): ()
	if not portal:IsA("BasePart") then
		return
	end

	table.insert(
		self._connections,
		portal.Touched:Connect(function(hit)
			local character = hit.Parent
			if not character then
				return
			end

			local player = Players:GetPlayerFromCharacter(character)
			if not player then
				return
			end

			local now = os.clock()
			local lastTeleport = self._teleportDebounce[player] or 0
			if (now - lastTeleport) < 2.0 then
				return
			end
			self._teleportDebounce[player] = now

			local targetWorld = portal:GetAttribute("TargetWorld")
			if typeof(targetWorld) == "string" then
				self:TeleportPlayerToWorld(player, targetWorld)
			end
		end)
	)
end

function WorldService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._teleportDebounce)
	self.PlayerTeleported:Destroy()
end

return WorldService
