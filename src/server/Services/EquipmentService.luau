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

	if auraId == "RainbowAura" or auraDef.GemCost <= 0 then
		return {
			success = false,
			message = `{auraDef.DisplayName} is an exclusive Godly Aura! Win it from the Fortune Wheel or buy with Robux.`,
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

local AURA_SCALE = 1.6
local AURA_RATE_MULT = 1.45
local AURA_LIGHT_RANGE = 18
local AURA_LIGHT_BRIGHTNESS = 1.2

--[[
    Attaches a dramatic data-driven cosmetic Aura to the player character if equipped,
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

	local scale = AURA_SCALE
	local rateMult = AURA_RATE_MULT

	-- 1. Full-Body Subtle & Aesthetic Glow Highlight (Character mesh & clothes remain crisp)
	if auraDef.HighlightFillColor and auraDef.HighlightOutlineColor then
		local highlight = Instance.new("Highlight")
		highlight.Name = "PlayerAuraHighlight"
		highlight.FillColor = auraDef.HighlightFillColor
		highlight.OutlineColor = auraDef.HighlightOutlineColor
		highlight.FillTransparency = auraDef.HighlightFillTransparency or 0.88
		highlight.OutlineTransparency = auraDef.HighlightOutlineTransparency or 0.20
		highlight.DepthMode = Enum.HighlightDepthMode.Occluded
		highlight.Adornee = character
		highlight.Parent = character
	end

	-- 2. Torso Energy Attachment
	local torsoAttach = Instance.new("Attachment")
	torsoAttach.Name = "PlayerAuraAttachment"
	torsoAttach.Position = Vector3.new(0, 0, 0)
	torsoAttach.Parent = torso

	-- 3. Layer A: Inner Ascending Plasma Core (Soft fade-in flame pillar)
	if auraDef.CoreParticleColor then
		local corePlasma = Instance.new("ParticleEmitter")
		corePlasma.Name = "PlayerAuraCore"
		corePlasma.Texture = "rbxassetid://243098098"
		corePlasma.Color = auraDef.CoreParticleColor
		corePlasma.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 1.2 * scale),
			NumberSequenceKeypoint.new(0.4, 4.0 * scale),
			NumberSequenceKeypoint.new(1.0, 0.8 * scale),
		})
		corePlasma.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 1.0),
			NumberSequenceKeypoint.new(0.15, 0.15),
			NumberSequenceKeypoint.new(0.65, 0.35),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		corePlasma.Lifetime = NumberRange.new(0.65, 1.05)
		corePlasma.Rate = math.floor(55 * rateMult)
		corePlasma.Speed = NumberRange.new(3.5 * scale, 8.0 * scale)
		corePlasma.SpreadAngle = Vector2.new(28, 28)
		corePlasma.Acceleration = Vector3.new(0, 18 * scale, 0)
		corePlasma.LightEmission = 0.4
		corePlasma.LightInfluence = 0.0
		corePlasma.Drag = 1.2
		corePlasma.Rotation = NumberRange.new(-180, 180)
		corePlasma.RotSpeed = NumberRange.new(-90, 90)
		corePlasma.ZOffset = 0.5
		corePlasma.Enabled = true
		corePlasma.Parent = torsoAttach

		-- Layer B: Outer Dramatic Energy Plume Burst (Ethereal outer aura)
		local auraBurst = Instance.new("ParticleEmitter")
		auraBurst.Name = "PlayerAuraBurst"
		auraBurst.Texture = "rbxassetid://243098098"
		auraBurst.Color = auraDef.CoreParticleColor
		auraBurst.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 2.0 * scale),
			NumberSequenceKeypoint.new(0.5, 5.8 * scale),
			NumberSequenceKeypoint.new(1.0, 1.4 * scale),
		})
		auraBurst.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 1.0),
			NumberSequenceKeypoint.new(0.2, 0.35),
			NumberSequenceKeypoint.new(0.6, 0.60),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		auraBurst.Lifetime = NumberRange.new(0.55, 0.95)
		auraBurst.Rate = math.floor(40 * rateMult)
		auraBurst.Speed = NumberRange.new(5.0 * scale, 13.0 * scale)
		auraBurst.SpreadAngle = Vector2.new(45, 45)
		auraBurst.Acceleration = Vector3.new(0, 24 * scale, 0)
		auraBurst.LightEmission = 0.35
		auraBurst.LightInfluence = 0.0
		auraBurst.Drag = 1.4
		auraBurst.Rotation = NumberRange.new(-180, 180)
		auraBurst.RotSpeed = NumberRange.new(-140, 140)
		auraBurst.ZOffset = 0.8
		auraBurst.Enabled = true
		auraBurst.Parent = torsoAttach
	end

	-- 4. Layer C: Orbiting Electric Sparks & Stellar Discharge (360-degree sparkling burst)
	if auraDef.SparksParticleColor then
		local sparks = Instance.new("ParticleEmitter")
		sparks.Name = "PlayerAuraSparks"
		sparks.Texture = "rbxassetid://6034177478"
		sparks.Color = auraDef.SparksParticleColor
		sparks.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.75 * scale),
			NumberSequenceKeypoint.new(0.55, 0.45 * scale),
			NumberSequenceKeypoint.new(1.0, 0.0),
		})
		sparks.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.0),
			NumberSequenceKeypoint.new(0.75, 0.15),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		sparks.Lifetime = NumberRange.new(0.85, 1.55)
		sparks.Rate = math.floor(45 * rateMult)
		sparks.Speed = NumberRange.new(7.0 * scale, 17.0 * scale)
		sparks.SpreadAngle = Vector2.new(180, 180)
		sparks.Acceleration = Vector3.new(0, 22 * scale, 0)
		sparks.LightEmission = 1.0
		sparks.LightInfluence = 0.0
		sparks.Drag = 0.8
		sparks.Rotation = NumberRange.new(-180, 180)
		sparks.RotSpeed = NumberRange.new(-220, 220)
		sparks.ZOffset = 1.0
		sparks.Enabled = true
		sparks.Parent = torsoAttach
	end

	-- 5. Ground Foot Vortex & Radiating Shockwave Rings
	local groundAttach = Instance.new("Attachment")
	groundAttach.Name = "PlayerAuraGround"
	groundAttach.Position = Vector3.new(0, -2.6, 0)
	groundAttach.Parent = rootPart

	-- Layer D: Expanding Ground Plasma Vortex Rings
	if auraDef.GroundParticleColor then
		local groundEnergy = Instance.new("ParticleEmitter")
		groundEnergy.Name = "PlayerAuraGroundEnergy"
		groundEnergy.Texture = "rbxassetid://243098098"
		groundEnergy.Color = auraDef.GroundParticleColor
		groundEnergy.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 1.2 * scale),
			NumberSequenceKeypoint.new(0.45, 4.2 * scale),
			NumberSequenceKeypoint.new(1.0, 0.4 * scale),
		})
		groundEnergy.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 1.0),
			NumberSequenceKeypoint.new(0.15, 0.1),
			NumberSequenceKeypoint.new(0.65, 0.45),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		groundEnergy.Lifetime = NumberRange.new(0.55, 0.9)
		groundEnergy.Rate = math.floor(35 * rateMult)
		groundEnergy.Speed = NumberRange.new(2.5 * scale, 6.5 * scale)
		groundEnergy.SpreadAngle = Vector2.new(90, 90)
		groundEnergy.Acceleration = Vector3.new(0, 12 * scale, 0)
		groundEnergy.LightEmission = 0.4
		groundEnergy.LightInfluence = 0.0
		groundEnergy.Drag = 1.0
		groundEnergy.Rotation = NumberRange.new(-180, 180)
		groundEnergy.RotSpeed = NumberRange.new(-110, 110)
		groundEnergy.ZOffset = 0.2
		groundEnergy.Enabled = true
		groundEnergy.Parent = groundAttach
	end

	-- Layer E: Rising Ground Embers
	if auraDef.SparksParticleColor then
		local groundEmbers = Instance.new("ParticleEmitter")
		groundEmbers.Name = "PlayerAuraGroundEmbers"
		groundEmbers.Texture = "rbxassetid://6034177478"
		groundEmbers.Color = auraDef.SparksParticleColor
		groundEmbers.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.5 * scale),
			NumberSequenceKeypoint.new(0.65, 0.3 * scale),
			NumberSequenceKeypoint.new(1.0, 0.0),
		})
		groundEmbers.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0.0, 0.0),
			NumberSequenceKeypoint.new(0.75, 0.2),
			NumberSequenceKeypoint.new(1.0, 1.0),
		})
		groundEmbers.Lifetime = NumberRange.new(0.8, 1.4)
		groundEmbers.Rate = math.floor(25 * rateMult)
		groundEmbers.Speed = NumberRange.new(4.0 * scale, 9.5 * scale)
		groundEmbers.SpreadAngle = Vector2.new(50, 50)
		groundEmbers.Acceleration = Vector3.new(0, 20 * scale, 0)
		groundEmbers.LightEmission = 1.0
		groundEmbers.LightInfluence = 0.0
		groundEmbers.Drag = 0.6
		groundEmbers.Rotation = NumberRange.new(-180, 180)
		groundEmbers.RotSpeed = NumberRange.new(-180, 180)
		groundEmbers.ZOffset = 0.3
		groundEmbers.Enabled = true
		groundEmbers.Parent = groundAttach
	end

	-- 6. Ambient Radiant PointLight (Soft cinematic illumination)
	if auraDef.LightColor then
		local light = Instance.new("PointLight")
		light.Name = "PlayerAuraLight"
		light.Color = auraDef.LightColor
		light.Range = auraDef.LightRange or AURA_LIGHT_RANGE
		light.Brightness = auraDef.LightBrightness or AURA_LIGHT_BRIGHTNESS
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
