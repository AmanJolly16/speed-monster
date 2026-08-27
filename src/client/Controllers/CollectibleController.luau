--!strict
--[[
    CollectibleController.luau
    Client-side rendering, floating sine-wave animation, rotation, and touch collection
    for Speed Orbs and Gem Crystals.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local COLLECTIBLE_TAG = "Collectible"
local localPlayer = Players.LocalPlayer

type TrackedPart = {
	Part: BasePart,
	NodeId: string,
	OriginalCFrame: CFrame,
	Seed: number,
	IsAvailable: boolean,
}

local CollectibleController = {}
CollectibleController.__index = CollectibleController

function CollectibleController.new()
	local self = setmetatable({}, CollectibleController)
	self._collectibles = {} :: { [string]: TrackedPart }
	self._connections = {} :: { RBXScriptConnection }
	self._claimDebounce = {} :: { [string]: number }

	self.Collected = Signal.new() :: Signal.Signal<string, number> -- (type, amount)

	return self
end

function CollectibleController:Init(): ()
	WorldRemotes.CollectibleCollected.OnClientEvent:Connect(function(nodeId: unknown)
		if typeof(nodeId) == "string" then
			self:_setNodeVisibility(nodeId :: string, false)
		end
	end)

	WorldRemotes.CollectibleSpawned.OnClientEvent:Connect(function(nodeId: unknown)
		if typeof(nodeId) == "string" then
			self:_setNodeVisibility(nodeId :: string, true)
		end
	end)

	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal(COLLECTIBLE_TAG):Connect(function(instance)
			self:_setupCollectible(instance)
		end)
	)

	for _, instance in CollectionService:GetTagged(COLLECTIBLE_TAG) do
		self:_setupCollectible(instance)
	end
end

function CollectibleController:Start(): ()
	-- Visual animation loop: smooth sine-wave bobbing and rotation
	table.insert(
		self._connections,
		RunService.RenderStepped:Connect(function()
			local now = os.clock()
			for _, item in self._collectibles do
				if item.IsAvailable and item.Part.Parent then
					local bob = math.sin(now * 3.0 + item.Seed) * 0.4
					local rot = CFrame.Angles(0, now * 2.0, 0)
					item.Part.CFrame = (item.OriginalCFrame + Vector3.new(0, bob, 0)) * rot
				end
			end
		end)
	)
end

function CollectibleController:_setupCollectible(instance: Instance): ()
	if not instance:IsA("BasePart") then
		return
	end

	local nodeId = instance:GetAttribute("NodeId") or instance.Name .. "_" .. tostring(instance:GetDebugId(0))
	local tracked: TrackedPart = {
		Part = instance,
		NodeId = nodeId,
		OriginalCFrame = instance.CFrame,
		Seed = math.random() * 10,
		IsAvailable = true,
	}

	self._collectibles[nodeId] = tracked

	table.insert(
		self._connections,
		instance.Touched:Connect(function(hit)
			if hit.Parent ~= localPlayer.Character then
				return
			end
			self:_attemptClaim(nodeId)
		end)
	)
end

function CollectibleController:_attemptClaim(nodeId: string): ()
	local item = self._collectibles[nodeId]
	if not item or not item.IsAvailable then
		return
	end

	local now = os.clock()
	local lastClaim = self._claimDebounce[nodeId] or 0
	if (now - lastClaim) < 1.0 then
		return
	end
	self._claimDebounce[nodeId] = now

	task.spawn(function()
		local result = WorldRemotes.ClaimCollectible:InvokeServer(nodeId)
		if typeof(result) == "table" and result.success == true then
			self:_setNodeVisibility(nodeId, false)
			if result.type and result.reward then
				self.Collected:Fire(result.type, result.reward)
			end
		end
	end)
end

function CollectibleController:_setNodeVisibility(nodeId: string, isVisible: boolean): ()
	local item = self._collectibles[nodeId]
	if not item then
		return
	end

	item.IsAvailable = isVisible
	item.Part.Transparency = isVisible and 0 or 1
	item.Part.CanTouch = isVisible
end

function CollectibleController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._collectibles)
	table.clear(self._claimDebounce)
	self.Collected:Destroy()
end

return CollectibleController
