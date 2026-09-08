--!strict
--[[
    EquipmentService.luau
    Authoritative server service managing Shoes, Trails, purchases, character visual attachments,
    auto-equipping better shoes, and equipment multiplier calculations.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AuraData = require(ReplicatedStorage.Shared.Config.AuraData)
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
	self.AuraEquipped = Signal.new() :: Signal.Signal<Player, string>
	self.AuraPurchased = Signal.new() :: Signal.Signal<Player, string>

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

	-- Aura Purchase Remote
	EquipmentRemotes.BuyAura.OnServerInvoke = function(player: Player, auraId: unknown)
		if typeof(auraId) ~= "string" then
			return { success = false, message = "Invalid aura ID." }
		end
		return self:BuyAura(player, auraId :: string)
	end

	-- Aura Equip Remote
	EquipmentRemotes.EquipAura.OnServerInvoke = function(player: Player, auraId: unknown)
		if typeof(auraId) ~= "string" then
			return { success = false, message = "Invalid aura ID." }
		end
		return self:EquipAura(player, auraId :: string)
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
				self:BackfillOwnedShoes(player)
			end
		end)
	end

	-- Apply visuals & backfill owned shoes when profile finishes loading from DataStore
	table.insert(
		self._connections,
		self._playerDataService.ProfileLoaded:Connect(function(player: Player, _profile: any)
			if player.Character then
				self:_applyCharacterVisuals(player, player.Character)
			end
			self:BackfillOwnedShoes(player)
		end)
	)

	-- Check for newly unlocked shoes immediately whenever player gains Speed
	if self._playerDataService and self._playerDataService.SpeedGained then
		table.insert(
			self._connections,
			self._playerDataService.SpeedGained:Connect(function(player: Player)
				self:CheckNewlyUnlockedShoes(player)
			end)
		)
	end

	if self._playerDataService and self._playerDataService.DataReset then
		table.insert(
			self._connections,
			self._playerDataService.DataReset:Connect(function(player: Player)
				if player.Character then
					self:_applyCharacterVisuals(player, player.Character)
				end
				EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Shoe", Id = "Default" })
				EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Trail", Id = "None" })
				EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Aura", Id = "None" })
				print(`[EquipmentService] 💣 Reset equipment visuals and inventory for '{player.Name}'`)
			end)
		)
	end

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

	-- Periodic newly-unlocked shoe check (every 0.5s safety tick)
	task.spawn(function()
		while true do
			task.wait(0.5)
			for _, player in Players:GetPlayers() do
				self:CheckNewlyUnlockedShoes(player)
			end
		end
	end)
end

--[[
    Backfills OwnedShoes for all shoes the player currently qualifies for upon session login.
    Strictly preserves whatever shoe the player has currently equipped (profile.EquippedShoe).
]]
function EquipmentService:BackfillOwnedShoes(player: Player): ()
	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	local owned = profile.OwnedShoes or {}
	local currentSpeed = profile.Speed or 0
	local unownedQualifying: { string } = {}

	for _, shoe in ipairs(ShoeData.OrderedList) do
		local isEligible = false
		if shoe.IsRobux == true then
			isEligible = owned[shoe.Id] == true
				or (shoe.Id == "Shoe_3" and (owned["TurboStrider"] == true or owned["TurboStriders"] == true or (profile.OwnedGamepasses and (profile.OwnedGamepasses["StarterPack"] == true or profile.OwnedGamepasses["1968013303"] == true))))
		else
			isEligible = currentSpeed >= shoe.RequiredSpeed
		end

		if isEligible and owned[shoe.Id] ~= true then
			table.insert(unownedQualifying, shoe.Id)
		end
	end

	if #unownedQualifying > 0 then
		self._playerDataService:Mutate(player, function(p)
			if not p.OwnedShoes then
				p.OwnedShoes = {}
			end
			for _, shoeId in ipairs(unownedQualifying) do
				p.OwnedShoes[shoeId] = true
			end
		end)
	end
end

--[[
    Evaluates player speed and checks if ANY brand-new shoe has been unlocked for the first time.
    Only auto-equips when a genuinely new shoe milestone is reached.
    If a player manually equipped a different shoe at Treadmill Island, that choice is preserved!
]]
function EquipmentService:CheckNewlyUnlockedShoes(player: Player): boolean
	local profile = self._playerDataService:Get(player)
	if not profile then
		return false
	end

	local owned = profile.OwnedShoes or {}
	local currentSpeed = profile.Speed or 0
	local newlyUnlocked: { ShoeData.ShoeDefinition } = {}

	for _, shoe in ipairs(ShoeData.OrderedList) do
		local isEligible = false
		if shoe.IsRobux == true then
			isEligible = owned[shoe.Id] == true
				or (shoe.Id == "Shoe_3" and (owned["TurboStrider"] == true or owned["TurboStriders"] == true or (profile.OwnedGamepasses and (profile.OwnedGamepasses["StarterPack"] == true or profile.OwnedGamepasses["1968013303"] == true))))
		else
			isEligible = currentSpeed >= shoe.RequiredSpeed
		end

		-- Newly unlocked shoe that is not yet in OwnedShoes!
		if isEligible and owned[shoe.Id] ~= true then
			table.insert(newlyUnlocked, shoe)
		end
	end

	if #newlyUnlocked > 0 then
		-- Highest multiplier newly unlocked shoe
		local bestNewShoe = newlyUnlocked[#newlyUnlocked]

		self._playerDataService:Mutate(player, function(p)
			if not p.OwnedShoes then
				p.OwnedShoes = {}
			end
			for _, shoe in ipairs(newlyUnlocked) do
				p.OwnedShoes[shoe.Id] = true
			end
			p.EquippedShoe = bestNewShoe.Id
		end)

		self.ShoeEquipped:Fire(player, bestNewShoe.Id)
		EquipmentRemotes.EquipmentChanged:FireClient(player, {
			Type = "Shoe",
			Id = bestNewShoe.Id,
			AutoEquipped = true,
			DisplayName = bestNewShoe.DisplayName,
			Multiplier = bestNewShoe.Multiplier,
		})

		print(`[EquipmentService] ⚡ Auto-equipped newly unlocked shoe '{bestNewShoe.DisplayName}' ({bestNewShoe.Multiplier}x) for {player.Name}!`)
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
		local isOwned = (profile.OwnedShoes and (profile.OwnedShoes[shoeId] == true or profile.OwnedShoes["Shoe_3"] == true or profile.OwnedShoes["TurboStrider"] == true))
			or (profile.OwnedGamepasses and (profile.OwnedGamepasses["StarterPack"] == true or profile.OwnedGamepasses["1968013303"] == true))
		if not isOwned then
			return {
				success = false,
				isLocked = true,
				message = `{shoeDef.DisplayName} is unlocked with the Starter Pack!`,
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

	if trailId == "YellowTrail" or trailDef.GemCost <= 0 then
		return {
			success = false,
			message = `{trailDef.DisplayName} is an exclusive Weekly Reward! Claim it on Day 3 of Daily Login.`,
		}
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

function EquipmentService:BuyAura(player: Player, auraId: string): { success: boolean, message: string }
	local auraDef = AuraData.getAura(auraId)
	if not auraDef then
		return { success = false, message = "Aura does not exist." }
	end

	if auraId == "RainbowAura" then
		return {
			success = false,
			message = `{auraDef.DisplayName} is an exclusive Godly Aura! Win it from the Fortune Wheel or buy with Robux.`,
		}
	end

	if auraId == "YellowAura" or auraDef.GemCost <= 0 then
		return {
			success = false,
			message = `{auraDef.DisplayName} is an exclusive Weekly Reward! Claim it on Day 7 of Daily Login.`,
		}
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	if profile.OwnedAuras[auraId] == true then
		return { success = false, message = "You already own this aura." }
	end

	if profile.Gems < auraDef.GemCost then
		return {
			success = false,
			message = `Not enough gems! Requires {auraDef.GemCost} Gems (You have {profile.Gems}).`,
		}
	end

	self._playerDataService:Mutate(player, function(p)
		p.Gems -= auraDef.GemCost
		p.OwnedAuras[auraId] = true
		p.EquippedAura = auraId
	end)

	if player.Character then
		self:_applyCharacterVisuals(player, player.Character)
	end

	self.AuraPurchased:Fire(player, auraId)
	self.AuraEquipped:Fire(player, auraId)
	EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Aura", Id = auraId })

	return {
		success = true,
		message = `Purchased and equipped {auraDef.DisplayName}! (+{auraDef.Multiplier}x Speed Multiplier)`,
	}
end

function EquipmentService:EquipAura(player: Player, auraId: string): { success: boolean, message: string }
	local auraDef = AuraData.getAura(auraId)
	if not auraDef then
		return { success = false, message = "Aura does not exist." }
	end

	local profile = self._playerDataService:Get(player)
	if not profile then
		return { success = false, message = "Profile not loaded." }
	end

	if auraId ~= "None" and profile.OwnedAuras[auraId] ~= true then
		return { success = false, message = "You do not own this aura." }
	end

	local isCurrentlyEquipped = profile.EquippedAura == auraId
	local newEquippedAura = if isCurrentlyEquipped then "None" else auraId

	self._playerDataService:Mutate(player, function(p)
		p.EquippedAura = newEquippedAura
	end)

	if player.Character then
		self:_applyCharacterVisuals(player, player.Character)
	end

	self.AuraEquipped:Fire(player, newEquippedAura)
	EquipmentRemotes.EquipmentChanged:FireClient(player, { Type = "Aura", Id = newEquippedAura })

	local returnMessage = if isCurrentlyEquipped
		then `Unequipped {auraDef.DisplayName}.`
		else `Equipped {auraDef.DisplayName} (+{auraDef.Multiplier}x Speed Multiplier)!`

	return {
		success = true,
		message = returnMessage,
	}
end

function EquipmentService:GetMultipliers(player: Player): { ShoeMultiplier: number, TrailMultiplier: number, AuraMultiplier: number }
	local profile = self._playerDataService:Get(player)
	if not profile then
		return { ShoeMultiplier = 1.0, TrailMultiplier = 1.0, AuraMultiplier = 1.0 }
	end

	local shoeDef = ShoeData.getShoe(profile.EquippedShoe or "Default")
	local trailDef = TrailData.getTrail(profile.EquippedTrail or "None")
	local auraDef = AuraData.getAura(profile.EquippedAura or "None")

	return {
		ShoeMultiplier = shoeDef and shoeDef.Multiplier or 1.0,
		TrailMultiplier = trailDef and trailDef.Multiplier or 1.0,
		AuraMultiplier = auraDef and auraDef.Multiplier or 1.0,
	}
end

function EquipmentService:_applyCharacterVisuals(player: Player, character: Model): ()
	local profile = self._playerDataService:Get(player)
	if not profile then
		return
	end

	-- 1. Apply Aura (if equipped, otherwise clean up)
	local auraId = profile.EquippedAura or "None"
	self:_applyAura(character, auraId)

	-- 2. Apply Speed Trail (if equipped, otherwise clean up)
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

	local trailColor = trailDef and (trailDef.Color or (trailDef :: any).ColorSequence)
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

--[[
    Attaches a data-driven cosmetic Aura to the player character if equipped,
    or cleanly removes any existing aura if auraId is "None".
]]
function EquipmentService:_applyAura(character: Model, auraId: string): ()
	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		return
	end

	local torso = (character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso") or rootPart) :: BasePart

	-- Remove any existing aura instances
	for _, child in character:GetChildren() do
		if string.find(child.Name, "Aura") or child.Name == "PlayerAuraHighlight" then
			child:Destroy()
		end
	end
	for _, child in rootPart:GetChildren() do
		if string.find(child.Name, "Aura") or string.find(child.Name, "Flame") then
			child:Destroy()
		end
	end
	for _, child in torso:GetChildren() do
		if string.find(child.Name, "Aura") or string.find(child.Name, "Flame") then
			child:Destroy()
		end
	end

	if auraId == "None" then
		return
	end

	local auraDef = AuraData.getAura(auraId)
	if not auraDef then
		return
	end

	-- 1. Full-Body Subtle Highlight Halo
	if auraDef.HighlightFillColor and auraDef.HighlightOutlineColor then
		local highlight = Instance.new("Highlight")
		highlight.Name = "PlayerAuraHighlight"
		highlight.FillColor = auraDef.HighlightFillColor
		highlight.OutlineColor = auraDef.HighlightOutlineColor
		highlight.FillTransparency = auraDef.HighlightFillTransparency or 0.92
		highlight.OutlineTransparency = auraDef.HighlightOutlineTransparency or 0.45
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.Adornee = character
		highlight.Parent = character
	end

	-- 2. Torso Energy Attachment
	local torsoAttach = Instance.new("Attachment")
	torsoAttach.Name = "PlayerAuraAttachment"
	torsoAttach.Position = Vector3.new(0, 0, 0)
	torsoAttach.Parent = torso

	-- 3. Core Plasma Particle Emitter
	if auraDef.CoreParticleColor then
		local corePlasma = Instance.new("ParticleEmitter")
		corePlasma.Name = "PlayerAuraCore"
		corePlasma.Texture = "rbxassetid://243098098"
		corePlasma.Color = auraDef.CoreParticleColor
		corePlasma.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 1.2),
			NumberSequenceKeypoint.new(0.45, 2.8),
			NumberSequenceKeypoint.new(1.0, 0.4),
		})
		corePlasma.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.05),
			NumberSequenceKeypoint.new(0.65, 0.25),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		corePlasma.Lifetime = NumberRange.new(0.65, 1.05)
		corePlasma.Rate = 50
		corePlasma.Speed = NumberRange.new(3.0, 7.0)
		corePlasma.SpreadAngle = Vector2.new(30, 30)
		corePlasma.Acceleration = Vector3.new(0, 14, 0)
		corePlasma.LightEmission = 1.0
		corePlasma.LightInfluence = 0.0
		corePlasma.Drag = 1.2
		corePlasma.Rotation = NumberRange.new(-180, 180)
		corePlasma.RotSpeed = NumberRange.new(-90, 90)
		corePlasma.ZOffset = 0.6
		corePlasma.Enabled = true
		corePlasma.Parent = torsoAttach
	end

	-- 4. Sparks Particle Emitter
	if auraDef.SparksParticleColor then
		local sparks = Instance.new("ParticleEmitter")
		sparks.Name = "PlayerAuraSparks"
		sparks.Texture = "rbxassetid://6034177478"
		sparks.Color = auraDef.SparksParticleColor
		sparks.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.5),
			NumberSequenceKeypoint.new(0.6, 0.35),
			NumberSequenceKeypoint.new(1.0, 0.0),
		})
		sparks.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.0),
			NumberSequenceKeypoint.new(0.8, 0.15),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		sparks.Lifetime = NumberRange.new(1.0, 1.8)
		sparks.Rate = 32
		sparks.Speed = NumberRange.new(4.0, 11.0)
		sparks.SpreadAngle = Vector2.new(40, 40)
		sparks.Acceleration = Vector3.new(0, 18, 0)
		sparks.LightEmission = 1.0
		sparks.LightInfluence = 0.0
		sparks.Drag = 0.6
		sparks.Rotation = NumberRange.new(-180, 180)
		sparks.RotSpeed = NumberRange.new(-120, 120)
		sparks.ZOffset = 0.8
		sparks.Enabled = true
		sparks.Parent = torsoAttach
	end

	-- 5. Ground Energy Swirls
	if auraDef.GroundParticleColor then
		local groundAttach = Instance.new("Attachment")
		groundAttach.Name = "PlayerAuraGround"
		groundAttach.Position = Vector3.new(0, -2.4, 0)
		groundAttach.Parent = rootPart

		local groundEnergy = Instance.new("ParticleEmitter")
		groundEnergy.Name = "PlayerAuraGroundEnergy"
		groundEnergy.Texture = "rbxassetid://243098098"
		groundEnergy.Color = auraDef.GroundParticleColor
		groundEnergy.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.6),
			NumberSequenceKeypoint.new(0.5, 2.0),
			NumberSequenceKeypoint.new(1.0, 0.2),
		})
		groundEnergy.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.1),
			NumberSequenceKeypoint.new(0.7, 0.4),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		groundEnergy.Lifetime = NumberRange.new(0.5, 0.8)
		groundEnergy.Rate = 25
		groundEnergy.Speed = NumberRange.new(1.5, 4.0)
		groundEnergy.SpreadAngle = Vector2.new(45, 45)
		groundEnergy.Acceleration = Vector3.new(0, 10, 0)
		groundEnergy.LightEmission = 1.0
		groundEnergy.LightInfluence = 0.0
		groundEnergy.Drag = 1.0
		groundEnergy.Enabled = true
		groundEnergy.Parent = groundAttach
	end

	-- 6. Ambient Radiant PointLight
	if auraDef.LightColor then
		local light = Instance.new("PointLight")
		light.Name = "PlayerAuraLight"
		light.Color = auraDef.LightColor
		light.Range = auraDef.LightRange or 20
		light.Brightness = auraDef.LightBrightness or 2.6
		light.Shadows = false
		light.Parent = rootPart
	end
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
