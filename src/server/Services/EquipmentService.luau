--!strict
--[[
    EquipmentService.luau
    Authoritative server service managing Shoes, Trails, purchases, character visual attachments,
    auto-equipping better shoes, and equipment multiplier calculations.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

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
				local waited = 0
				while not self._playerDataService:Get(player) and waited < 3 and player.Parent == Players do
					task.wait(0.1)
					waited += 0.1
				end
				self:_applyCharacterVisuals(player, character)
				self:CheckAutoEquipBestShoe(player)
			end
		end)
	end

	-- Apply visuals & auto-equip check when profile finishes loading from DataStore
	table.insert(
		self._connections,
		self._playerDataService.ProfileLoaded:Connect(function(player: Player, _profile: any)
			if player.Character then
				self:_applyCharacterVisuals(player, player.Character)
			end
			self:CheckAutoEquipBestShoe(player)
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

	-- Periodic auto-equip check (every 0.5 seconds for all active players)
	task.spawn(function()
		while true do
			task.wait(0.5)
			for _, player in Players:GetPlayers() do
				self:CheckAutoEquipBestShoe(player)
			end
		end
	end)
end

--[[
    Evaluates player speed and owned inventory to auto-equip the highest-tier eligible shoe.
]]
function EquipmentService:CheckAutoEquipBestShoe(player: Player): boolean
	local profile = self._playerDataService:Get(player)
	if not profile then
		return false
	end

	local bestShoe = ShoeData.getBestEligibleShoe(profile.Speed, profile.OwnedShoes)
	local currentShoe = ShoeData.getShoe(profile.EquippedShoe or "Default")
	local currentMultiplier = currentShoe and currentShoe.Multiplier or 1.0

	if bestShoe and bestShoe.Multiplier > currentMultiplier then
		self._playerDataService:Mutate(player, function(p)
			p.OwnedShoes[bestShoe.Id] = true
			p.EquippedShoe = bestShoe.Id
		end)

		self.ShoeEquipped:Fire(player, bestShoe.Id)
		EquipmentRemotes.EquipmentChanged:FireClient(player, {
			Type = "Shoe",
			Id = bestShoe.Id,
			AutoEquipped = true,
			DisplayName = bestShoe.DisplayName,
			Multiplier = bestShoe.Multiplier,
		})

		print(`[EquipmentService] ⚡ Auto-equipped better shoe '{bestShoe.DisplayName}' ({bestShoe.Multiplier}x) for {player.Name}!`)
		return true
	end

	return false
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

	-- Robux vs Speed requirement validation
	if shoeDef.IsRobux == true then
		local isOwned = profile.OwnedShoes and profile.OwnedShoes[shoeId] == true
		if not isOwned then
			return {
				success = false,
				isLocked = true,
				message = `{shoeDef.DisplayName} is a VIP Robux shoe!`,
			}
		end
	elseif profile.Speed < shoeDef.RequiredSpeed then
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

	return {
		success = true,
		message = `Purchased and equipped {trailDef.DisplayName}! (+{trailDef.Multiplier}x Speed Multiplier)`,
	}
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

	if profile.OwnedTrails[trailId] ~= true then
		return { success = false, message = "You do not own this trail." }
	end

	local isCurrentlyEquipped = profile.EquippedTrail == trailId
	local newEquippedTrail = if isCurrentlyEquipped then "None" else trailId

	self._playerDataService:Mutate(player, function(p)
		p.EquippedTrail = newEquippedTrail
	end)

	if player.Character then
		self:_applyCharacterVisuals(player, player.Character)
	end

	self.TrailEquipped:Fire(player, newEquippedTrail)
	EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Trail", Id = newEquippedTrail })

	local returnMessage = if isCurrentlyEquipped
		then `Unequipped {trailDef.DisplayName}.`
		else `Equipped {trailDef.DisplayName} (+{trailDef.Multiplier}x Speed Multiplier)!`

	return {
		success = true,
		message = returnMessage,
	}
end

function EquipmentService:GetMultipliers(player: Player): { ShoeMultiplier: number, TrailMultiplier: number }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { ShoeMultiplier = 1.0, TrailMultiplier = 0.0 }
	end

	local shoeDef = ShoeData.getShoe(profile.EquippedShoe or "Default")
	local trailDef = TrailData.getTrail(profile.EquippedTrail or "None")

	return {
		ShoeMultiplier = shoeDef and shoeDef.Multiplier or 1.0,
		TrailMultiplier = trailDef and trailDef.Multiplier or 0.0,
	}
end

function EquipmentService:_applyCharacterVisuals(player: Player, character: Model): ()
	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	local trailId = profile.EquippedTrail or "None"
	local trailDef = TrailData.getTrail(trailId)

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		return
	end

	-- Remove existing trail instances
	for _, child in rootPart:GetChildren() do
		if child.Name == "PlayerSpeedTrail" or child.Name == "TrailAttachment0" or child.Name == "TrailAttachment1" then
			child:Destroy()
		end
	end

	local trailColor = trailDef.Color or (trailDef :: any).ColorSequence
	if not trailDef or trailId == "None" or not trailColor then
		return
	end

	-- Attachments for Trail rendering (wider spread for long stream)
	local attach0 = Instance.new("Attachment")
	attach0.Name = "TrailAttachment0"
	attach0.Position = Vector3.new(0, 1.4, 0)
	attach0.Parent = rootPart

	local attach1 = Instance.new("Attachment")
	attach1.Name = "TrailAttachment1"
	attach1.Position = Vector3.new(0, -1.4, 0)
	attach1.Parent = rootPart

	local trail = Instance.new("Trail")
	trail.Name = "PlayerSpeedTrail"
	trail.Attachment0 = attach0
	trail.Attachment1 = attach1
	trail.Color = trailColor
	trail.Lifetime = trailDef.Lifetime or 2.0 -- Lasts for full 2.0s!
	trail.MinLength = 0.05
	trail.MaxLength = 0 -- Continuous infinite length
	trail.Transparency = trailDef.Transparency or NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.05),
		NumberSequenceKeypoint.new(0.8, 0.35),
		NumberSequenceKeypoint.new(1, 1.0),
	})
	trail.WidthScale = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1.8),
		NumberSequenceKeypoint.new(0.7, 1.2),
		NumberSequenceKeypoint.new(1, 0.0),
	})
	trail.LightEmission = trailDef.LightEmission or 0.8
	trail.LightInfluence = 0.0
	trail.FaceCamera = true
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
