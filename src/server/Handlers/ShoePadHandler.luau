--!strict
--[[
    ShoePadHandler.luau
    Authoritative server handler discovering and registering all 10 shoe stations
    under Workspace.TreadMillIsland["FULL SHOE AREA"]["Shoe Areas"].
    Applies metadata attributes and tags ONLY to the center pad part.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local ShoeData = require(ReplicatedStorage.Shared.Config.ShoeData)

local TAG = "ShoeAreaPad"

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
	self:_discoverShoeAreas()

	table.insert(
		self._connections,
		Workspace.DescendantAdded:Connect(function(descendant)
			if descendant.Name == "Shoe Areas" or descendant.Name == "FULL SHOE AREA" or descendant.Name == "TreadMillIsland" then
				task.defer(function()
					self:_discoverShoeAreas()
				end)
			end
		end)
	)
end

function ShoePadHandler:Start(): ()
	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self._debounce[player] = nil
		end)
	)
end

local function findCenterPad(model: Instance): BasePart?
	local parts: { BasePart } = {}
	for _, desc in model:GetDescendants() do
		if desc:IsA("BasePart") then
			table.insert(parts, desc)
		end
	end

	if #parts == 0 then
		return nil
	end
	if #parts == 1 then
		return parts[1]
	end

	-- Check explicit pad name
	for _, part in parts do
		local name = string.lower(part.Name)
		if name == "pad" or name == "button" or name == "center" or name == "top" or name == "plate" then
			return part
		end
	end

	-- Check green dominant initial color
	for _, part in parts do
		local g = part.Color.G
		local r = part.Color.R
		local b = part.Color.B
		if g > 0.45 and g > (r + 0.12) and g > (b + 0.12) then
			return part
		end
	end

	-- Topmost part in Y
	local topPart = parts[1]
	for i = 2, #parts do
		if parts[i].Position.Y > topPart.Position.Y then
			topPart = parts[i]
		end
	end

	return topPart
end

function ShoePadHandler:_discoverShoeAreas(): ()
	local island = Workspace:FindFirstChild("TreadMillIsland", true) or Workspace:FindFirstChild("TreadmillIsland", true)
	if not island then
		return
	end

	local fullShoeArea = island:FindFirstChild("FULL SHOE AREA", true) or island:FindFirstChild("FullShoeArea", true)
	if not fullShoeArea then
		return
	end

	local shoeAreasFolder = fullShoeArea:FindFirstChild("Shoe Areas", true) or fullShoeArea:FindFirstChild("ShoeAreas", true)
	if not shoeAreasFolder then
		return
	end

	local registeredCount = 0
	for _, child in shoeAreasFolder:GetChildren() do
		local shoeDef = ShoeData.getShoeByAreaName(child.Name)
		if shoeDef then
			child:SetAttribute("ShoeId", shoeDef.Id)
			child:SetAttribute("ShoeIndex", shoeDef.Index)
			child:SetAttribute("DisplayName", shoeDef.DisplayName)
			child:SetAttribute("RequiredSpeed", shoeDef.RequiredSpeed)
			child:SetAttribute("Multiplier", shoeDef.Multiplier)

			local centerPad = findCenterPad(child)
			if centerPad then
				centerPad:SetAttribute("ShoeId", shoeDef.Id)
				centerPad:SetAttribute("ShoeIndex", shoeDef.Index)
				centerPad:SetAttribute("RequiredSpeed", shoeDef.RequiredSpeed)
				CollectionService:AddTag(centerPad, TAG)
				registeredCount += 1
			end
		end
	end

	if registeredCount > 0 then
		print(`[ShoePadHandler] Successfully registered {registeredCount} center shoe pads in '{shoeAreasFolder:GetFullName()}'.`)
	end
end

function ShoePadHandler:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._debounce)
end

return ShoePadHandler
