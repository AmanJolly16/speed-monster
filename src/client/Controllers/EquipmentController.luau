--!strict
--[[
    EquipmentController.luau
    Handles client equipment requests (Shoes, Trails), updates nearby Shoe Pad visual indicators
    (Red if locked, Green if unlocked), and notifies UI.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ShoeData = require(ReplicatedStorage.Shared.Config.ShoeData)
local TrailData = require(ReplicatedStorage.Shared.Config.TrailData)
local EquipmentRemotes = require(ReplicatedStorage.Shared.Utility.Network.EquipmentRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local SHOE_PAD_TAG = "ShoePad"
local COLOR_LOCKED = Color3.fromRGB(230, 40, 40)
local COLOR_UNLOCKED = Color3.fromRGB(40, 230, 80)
local COLOR_EQUIPPED = Color3.fromRGB(0, 180, 255)

local EquipmentController = {}
EquipmentController.__index = EquipmentController

function EquipmentController.new(dataController: any)
	local self = setmetatable({}, EquipmentController)
	self._dataController = dataController
	self._connections = {} :: { RBXScriptConnection }

	self.EquipmentChanged = Signal.new() :: Signal.Signal<string, string> -- (Type: "Shoe" | "Trail", Id: string)

	return self
end

function EquipmentController:Init(): ()
	EquipmentRemotes.EquipmentChanged.OnClientEvent:Connect(function(payload: unknown)
		if typeof(payload) == "table" and typeof((payload :: any).Type) == "string" and typeof((payload :: any).Id) == "string" then
			self.EquipmentChanged:Fire((payload :: any).Type, (payload :: any).Id)
		end
	end)

	self._dataController.SpeedChanged:Connect(function()
		self:_updateAllPadVisuals()
	end)

	self._dataController.ProfileLoaded:Connect(function()
		self:_updateAllPadVisuals()
	end)
end

function EquipmentController:Start(): ()
	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal(SHOE_PAD_TAG):Connect(function(pad)
			self:_updatePadVisual(pad)
		end)
	)

	self:_updateAllPadVisuals()
end

function EquipmentController:EquipShoe(shoeId: string): (boolean, string)
	local result = EquipmentRemotes.EquipShoe:InvokeServer(shoeId)
	if typeof(result) == "table" then
		return result.success == true, result.message or ""
	end
	return false, "Network error."
end

function EquipmentController:BuyTrail(trailId: string): (boolean, string)
	local result = EquipmentRemotes.BuyTrail:InvokeServer(trailId)
	if typeof(result) == "table" then
		return result.success == true, result.message or ""
	end
	return false, "Network error."
end

function EquipmentController:EquipTrail(trailId: string): (boolean, string)
	local result = EquipmentRemotes.EquipTrail:InvokeServer(trailId)
	if typeof(result) == "table" then
		return result.success == true, result.message or ""
	end
	return false, "Network error."
end

function EquipmentController:BuyAura(auraId: string): (boolean, string)
	local result = EquipmentRemotes.BuyAura:InvokeServer(auraId)
	if typeof(result) == "table" then
		return result.success == true, result.message or ""
	end
	return false, "Network error."
end

function EquipmentController:EquipAura(auraId: string): (boolean, string)
	local result = EquipmentRemotes.EquipAura:InvokeServer(auraId)
	if typeof(result) == "table" then
		return result.success == true, result.message or ""
	end
	return false, "Network error."
end

function EquipmentController:_updateAllPadVisuals(): ()
	for _, pad in CollectionService:GetTagged(SHOE_PAD_TAG) do
		self:_updatePadVisual(pad)
	end
end

function EquipmentController:_updatePadVisual(pad: Instance): ()
	if not pad:IsA("BasePart") then
		return
	end

	local shoeId = pad:GetAttribute("ShoeId")
	if typeof(shoeId) ~= "string" then
		return
	end

	local shoeDef = ShoeData.getShoe(shoeId)
	if not shoeDef then
		return
	end

	local profile = self._dataController:GetProfile()
	if not profile then
		pad.Color = COLOR_LOCKED
		return
	end

	local isEquipped = profile.EquippedShoe == shoeId
	local isOwned = profile.OwnedShoes[shoeId] == true
	local meetsRequirement = profile.Speed >= shoeDef.RequiredSpeed

	if isEquipped then
		pad.Color = COLOR_EQUIPPED
	elseif isOwned or meetsRequirement then
		pad.Color = COLOR_UNLOCKED
	else
		pad.Color = COLOR_LOCKED
	end
end

function EquipmentController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	self.EquipmentChanged:Destroy()
end

return EquipmentController
