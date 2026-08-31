--!strict
--[[
    EquipmentService.luau
    Authoritative server service managing Shoes, Trails, purchases, character visual attachments,
    and equipment multiplier calculations.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ShoeData = require(ReplicatedStorage.Shared.Config.ShoeData)
local TrailData = require(ReplicatedStorage.Shared.Config.TrailData)
local EquipmentRemotes = require(ReplicatedStorage.Shared.Utility.Network.EquipmentRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)

local EquipmentService = {}
EquipmentService.__index = EquipmentService

function EquipmentService.new(playerDataService: any)
	local self = setmetatable({}, EquipmentService)
	self._playerDataService = playerDataService
	self._connections = {} :: { RBXScriptConnection }

	self.ShoeEquipped = Signal.new() :: Signal.Signal<Player, string>
	self.TrailEquipped = Signal.new() :: Signal.Signal<Player, string>
	self.TrailPurchased = Signal.new() :: Signal.Signal<Player, string>

	return self
end

function EquipmentService:Init(): ()
	-- Shoe Equip Remote
	EquipmentRemotes.EquipShoe.OnServerInvoke = function(player: Player, shoeId: unknown)
		if typeof(shoeId) ~= "string" then
			return { success = false, message = "Invalid shoe ID." }
		end
		return self:EquipShoe(player, shoeId :: string)
	end

	-- Trail Purchase Remote
	EquipmentRemotes.BuyTrail.OnServerInvoke = function(player: Player, trailId: unknown)
		if typeof(trailId) ~= "string" then
			return { success = false, message = "Invalid trail ID." }
		end
		return self:BuyTrail(player, trailId :: string)
	end

	-- Trail Equip Remote
	EquipmentRemotes.EquipTrail.OnServerInvoke = function(player: Player, trailId: unknown)
		if typeof(trailId) ~= "string" then
			return { success = false, message = "Invalid trail ID." }
		end
		return self:EquipTrail(player, trailId :: string)
	end
end

function EquipmentService:Start(): ()
	local function onCharacterAdded(player: Player, character: Model)
		task.spawn(function()
			local rootPart = character:WaitForChild("HumanoidRootPart", 5) :: BasePart?
			if rootPart then
				-- Wait up to 3s if profile is still loading
				local waited = 0
				while not self._playerDataService:Get(player) and waited < 3 and player.Parent == Players do
					task.wait(0.1)
					waited += 0.1
				end
				self:_applyCharacterVisuals(player, character)
			end
		end)
	end

	-- Apply visuals when profile finishes loading from DataStore
	table.insert(
		self._connections,
		self._playerDataService.ProfileLoaded:Connect(function(player: Player, _profile: any)
			if player.Character then
				self:_applyCharacterVisuals(player, player.Character)
			end
		end)
	)

	table.insert(
		self._connections,
		Players.PlayerAdded:Connect(function(player)
			player.CharacterAdded:Connect(function(character)
				onCharacterAdded(player, character)
			end)
		end)
	)

	for _, player in Players:GetPlayers() do
		if player.Character then
			onCharacterAdded(player, player.Character)
		end
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
	end
end

function EquipmentService:EquipShoe(player: Player, shoeId: string): { success: boolean, action: string?, isLocked: boolean?, equippedShoe: string?, message: string }
	local shoeDef = ShoeData.getShoe(shoeId)
	if not shoeDef then
		return { success = false, message = "Shoe does not exist." }
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	-- Speed requirement validation
	if profile.Speed < shoeDef.RequiredSpeed then
		return {
			success = false,
			isLocked = true,
			message = `Requires {shoeDef.RequiredSpeed} Speed to unlock {shoeDef.DisplayName}! (You have {profile.Speed})`,
		}
	end

	local isCurrentlyEquipped = profile.EquippedShoe == shoeId
	local newEquippedShoe = if isCurrentlyEquipped then "Default" else shoeId
	local action = if isCurrentlyEquipped then "unequip" else "equip"

	self._playerDataService:Mutate(player, function(p)
		p.OwnedShoes[shoeId] = true
		p.EquippedShoe = newEquippedShoe
	end)

	self.ShoeEquipped:Fire(player, newEquippedShoe)
	EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Shoe", Id = newEquippedShoe })

	local returnMessage = if isCurrentlyEquipped
		then `Unequipped {shoeDef.DisplayName} (Reverted to Default).`
		else `Equipped {shoeDef.DisplayName} ({shoeDef.Multiplier}x Speed Multiplier)!`

	return {
		success = true,
		action = action,
		equippedShoe = newEquippedShoe,
		message = returnMessage,
	}
end

function EquipmentService:BuyTrail(player: Player, trailId: string): { success: boolean, message: string }
	local trailDef = TrailData.getTrail(trailId)
	if not trailDef then
		return { success = false, message = "Trail does not exist." }
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	if profile.OwnedTrails[trailId] == true then
		return { success = false, message = "You already own this trail." }
	end

	if profile.Gems < trailDef.GemCost then
		return {
			success = false,
			message = `Not enough gems! Requires {trailDef.GemCost} Gems (You have {profile.Gems}).`,
		}
	end

	self._playerDataService:Mutate(player, function(p)
		p.Gems -= trailDef.GemCost
		p.OwnedTrails[trailId] = true
		p.EquippedTrail = trailId
	end)

	if player.Character then
		self:_applyCharacterVisuals(player, player.Character)
	end

	self.TrailPurchased:Fire(player, trailId)
	self.TrailEquipped:Fire(player, trailId)
	EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Trail", Id = trailId })
	return { success = true, message = `Purchased and equipped {trailDef.DisplayName}!` }
end

function EquipmentService:EquipTrail(player: Player, trailId: string): { success: boolean, message: string }
	local trailDef = TrailData.getTrail(trailId)
	if not trailDef then
		return { success = false, message = "Trail does not exist." }
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	if trailId ~= "None" and profile.OwnedTrails[trailId] ~= true then
		return { success = false, message = "You do not own this trail." }
	end

	self._playerDataService:Mutate(player, function(p)
		p.EquippedTrail = trailId
	end)

	if player.Character then
		self:_applyCharacterVisuals(player, player.Character)
	end

	self.TrailEquipped:Fire(player, trailId)
	EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Trail", Id = trailId })
	return { success = true, message = `Equipped {trailDef.DisplayName}!` }
end

function EquipmentService:GetMultipliers(player: Player): { ShoeMultiplier: number, TrailMultiplier: number }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { ShoeMultiplier = 1.0, TrailMultiplier = 1.0 }
	end

	local shoeDef = ShoeData.getShoe(profile.EquippedShoe or "Default")
	local trailDef = TrailData.getTrail(profile.EquippedTrail or "None")

	return {
		ShoeMultiplier = shoeDef and shoeDef.Multiplier or 1.0,
		TrailMultiplier = trailDef and trailDef.Multiplier or 0.0,
	}
end

function EquipmentService:_applyCharacterVisuals(player: Player, character: Model): ()
	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		return
	end

	-- Clean existing trail
	local existingTrail = rootPart:FindFirstChild("SpeedTrail")
	if existingTrail then
		existingTrail:Destroy()
	end
	local att0 = rootPart:FindFirstChild("TrailAtt0")
	if att0 then
		att0:Destroy()
	end
	local att1 = rootPart:FindFirstChild("TrailAtt1")
	if att1 then
		att1:Destroy()
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	local trailDef = TrailData.getTrail(profile.EquippedTrail or "None")
	if not trailDef or trailDef.Id == "None" then
		return
	end

	-- Create trail attachments
	local newAtt0 = Instance.new("Attachment")
	newAtt0.Name = "TrailAtt0"
	newAtt0.Position = Vector3.new(0, 1.2, 0)
	newAtt0.Parent = rootPart

	local newAtt1 = Instance.new("Attachment")
	newAtt1.Name = "TrailAtt1"
	newAtt1.Position = Vector3.new(0, -1.2, 0)
	newAtt1.Parent = rootPart

	local trail = Instance.new("Trail")
	trail.Name = "SpeedTrail"
	trail.Attachment0 = newAtt0
	trail.Attachment1 = newAtt1
	trail.Color = trailDef.Color
	trail.Lifetime = trailDef.Lifetime
	trail.MinLength = 0.1
	trail.FaceCamera = true
	trail.LightEmission = trailDef.LightEmission ~= nil and trailDef.LightEmission or 0.8
	trail.LightInfluence = 0
	if trailDef.Transparency then
		trail.Transparency = trailDef.Transparency
	end
	trail.Parent = rootPart
end

function EquipmentService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	self.ShoeEquipped:Destroy()
	self.TrailEquipped:Destroy()
	self.TrailPurchased:Destroy()
end

return EquipmentService
