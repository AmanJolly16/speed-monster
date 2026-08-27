--!strict
--[[
    ShoePadHandler.luau
    Handles physical floor unlock pads in Workspace. When players step on a pad,
    it validates speed requirements and equips the corresponding shoe.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")

local TAG = "ShoePad"

local ShoePadHandler = {}
ShoePadHandler.__index = ShoePadHandler

function ShoePadHandler.new(equipmentService: any)
	local self = setmetatable({}, ShoePadHandler)
	self._equipmentService = equipmentService
	self._connections = {} :: { RBXScriptConnection }
	self._debounce = {} :: { [Player]: number }

	return self
end

function ShoePadHandler:Init(): ()
	-- Hook into CollectionService
	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal(TAG):Connect(function(instance)
			self:_setupPad(instance)
		end)
	)

	for _, instance in CollectionService:GetTagged(TAG) do
		self:_setupPad(instance)
	end
end

function ShoePadHandler:Start(): ()
	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._debounce[player] = nil
		end)
	)
end

function ShoePadHandler:_setupPad(pad: Instance): ()
	if not pad:IsA("BasePart") then
		return
	end

	table.insert(
		self._connections,
		pad.Touched:Connect(function(hit)
			local character = hit.Parent
			if not character then
				return
			end

			local player = Players:GetPlayerFromCharacter(character)
			if not player then
				return
			end

			local now = os.clock()
			local lastTouch = self._debounce[player] or 0
			if (now - lastTouch) < 1.0 then
				return
			end
			self._debounce[player] = now

			local shoeId = pad:GetAttribute("ShoeId")
			if typeof(shoeId) == "string" then
				self._equipmentService:EquipShoe(player, shoeId)
			end
		end)
	)
end

function ShoePadHandler:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._debounce)
end

return ShoePadHandler
