--!strict
--[[
    WorldController.luau
    Manages client world navigation, treadmill AFK zone detection, in-world Chest rewards,
    and In-World Teleport Portals across Main Map, Frost Obby, Grass Obby, and Treadmill Island:
    1. Natural walk-away exit gate: players spawning into a portal area must step away (>18 studs)
       and wait at least 5.0s before the portal can trigger a return prompt upon re-entry
    2. Instant client & server water/hazard fall death reset when inside Obbies
    3. Proximity & Touch detection for all in-world portal triggers
    4. Triggers confirmation dialog box & white flash transition via TeleportConfirmViewBinder
    5. Binds HUD Treadmill Island button to confirmation teleport prompt
]]

local CollectionService = game:GetService("CollectionService")
local GroupService = game:GetService("GroupService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local ChestConfig = require(ReplicatedStorage.Shared.Config.ChestConfig)
local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local PortalConfig = require(ReplicatedStorage.Shared.Config.PortalConfig)
local SoundUtil = require(ReplicatedStorage.Shared.Utility.SoundUtil)
local WorldRemotes = require(ReplicatedStorage.Shared.Utility.Network.WorldRemotes)
local Signal = require(ReplicatedStorage.Shared.Utility.Signal)
local StepFeedbackViewBinder = require(script.Parent.Parent.UI.StepFeedbackViewBinder)

local TREADMILL_PAD_TAG = "TreadmillPad"
local localPlayer = Players.LocalPlayer

type ChestTarget = {
	Part: BasePart,
	ChestDef: ChestConfig.ChestDefinition,
}

type PortalTarget = {
	Part: BasePart,
	Route: PortalConfig.PortalRoute,
}

local function isGroupMember(groupId: number): boolean
	if localPlayer:GetAttribute("IsGroupMember") == true then
		return true
	end

	local inGroup = false
	local success = pcall(function()
		inGroup = localPlayer:GetRankInGroup(groupId) > 0 or localPlayer:IsInGroup(groupId)
	end)
	if success and inGroup then
		localPlayer:SetAttribute("IsGroupMember", true)
		return true
	end
	return false
end

local function isNearPart(playerPos: Vector3, part: BasePart, padding: number): boolean
	if not part or not part.Parent then
		return false
	end
	local rel = part.CFrame:PointToObjectSpace(playerPos)
	local halfSize = (part.Size * 0.5) + Vector3.new(padding, padding + 4, padding)
	if math.abs(rel.X) <= halfSize.X and math.abs(rel.Y) <= halfSize.Y and math.abs(rel.Z) <= halfSize.Z then
		return true
	end
	local dist = (playerPos - part.Position).Magnitude
	local maxRadius = (math.max(part.Size.X, part.Size.Z) * 0.5) + padding
	return dist <= maxRadius
end

local WorldController = {}
WorldController.__index = WorldController

function WorldController.new(dataController: any, zoneController: any?)
	local self = setmetatable({}, WorldController)
	self._dataController = dataController
	self._zoneController = zoneController
	self._teleportConfirmBinder = nil :: any?
	self._chestRewardBinder = nil :: any?
	self._currentTreadmillTier = nil :: number?
	self._connections = {} :: { RBXScriptConnection }

	self._chestTargets = {} :: { ChestTarget }
	self._registeredChestParts = {} :: { [BasePart]: boolean }
	self._portalTargets = {} :: { PortalTarget }
	self._registeredPortalParts = {} :: { [BasePart]: boolean }
	self._touchDebounces = {} :: { [string]: number }
	self._groupPromptCooldown = {} :: { [string]: number }
	self._inChestArea = {} :: { [string]: boolean }
	self._portalDebounces = {} :: { [string]: number }
	self._lastToastTime = {} :: { [string]: number }
	self._isPromptingGroup = false

	-- Natural Walk-Away Arrival State
	self._hasExitedArrivalPortal = true
	self._arrivalPosition = nil :: Vector3?
	self._arrivalTimestamp = 0

	-- HUD Treadmill button
	self._treadmillHudButton = nil :: GuiButton?
	self._treadmillHudConn = nil :: RBXScriptConnection?

	self.TreadmillStateChanged = Signal.new() :: Signal.Signal<boolean, number?>

	return self
end

function WorldController:SetTeleportConfirmBinder(binder: any): ()
	self._teleportConfirmBinder = binder
end

function WorldController:SetChestRewardBinder(binder: any): ()
	self._chestRewardBinder = binder
end

function WorldController:Init(): ()
	-- 1. Treadmill pads
	table.insert(
		self._connections,
		CollectionService:GetInstanceAddedSignal(TREADMILL_PAD_TAG):Connect(function(pad)
			self:_setupTreadmillPad(pad)
		end)
	)

	for _, pad in CollectionService:GetTagged(TREADMILL_PAD_TAG) do
		self:_setupTreadmillPad(pad)
	end

	-- 2. Chest scanning & dynamic discovery
	self:_scanWorkspaceChests()

	-- 3. Portal scanning & dynamic discovery
	self:_scanWorkspacePortals()

	table.insert(
		self._connections,
		Workspace.DescendantAdded:Connect(function(desc)
			self:_checkInstanceForChest(desc)
			self:_checkInstanceForPortal(desc)
		end)
	)

	-- 4. Listen to Server-awarded Chest Claim event
	table.insert(
		self._connections,
		WorldRemotes.ChestClaimedEvent.OnClientEvent:Connect(function(chestId: string, gemReward: number)
			local now = os.clock()
			if (now - (self._lastToastTime[chestId] or 0)) < 1.0 then
				return
			end
			self._lastToastTime[chestId] = now

			if self._chestRewardBinder then
				self._chestRewardBinder:ShowReward(chestId, gemReward)
			else
				SoundUtil.playSound("RewardCollection")
			end
		end)
	)

	-- 5. Server-confirmed Portal Teleport event -> Lock arrival portal until player walks away
	table.insert(
		self._connections,
		WorldRemotes.PortalTeleportedEvent.OnClientEvent:Connect(function(targetZone: string, arrivalCFrame: unknown)
			self:_onPlayerArrivedAtPortal(targetZone, arrivalCFrame)
		end)
	)

	-- 6. Discover and bind HUD Treadmill Button (RightPanel.RightBar.TreadmillIslandTeleportButton)
	self:_bindHUDTreadmillButton()
	local playerGui = localPlayer:FindFirstChild("PlayerGui")
	if playerGui then
		table.insert(
			self._connections,
			playerGui.DescendantAdded:Connect(function(desc)
				if desc:IsA("GuiButton") or desc:IsA("GuiObject") then
					local nameLower = string.lower(desc.Name)
					if string.find(nameLower, "treadmill") or string.find(nameLower, "island") or desc.Name == "TreadmillIslandTeleportButton" then
						task.defer(function()
							self:_bindHUDTreadmillButton()
						end)
					end
				end
			end)
		)
	end

	-- 7. Hook Character for instant water and hazard resets
	table.insert(
		self._connections,
		localPlayer.CharacterAdded:Connect(function(char)
			self:_setupCharacterWaterResets(char)
		end)
	)
	if localPlayer.Character then
		self:_setupCharacterWaterResets(localPlayer.Character)
	end
end

function WorldController:Start(): ()
	self:_bindHUDTreadmillButton()

	-- Proximity sweeper: checks every 0.25s if player character is near any chest or portal
	local elapsed = 0
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function(dt)
			elapsed += dt
			if elapsed >= 0.25 then
				elapsed = 0
				self:_checkProximityToChests()
				self:_checkProximityToPortals()
			end
			self:_checkLiveWaterHazard()
		end)
	)
end

--[[
    Handles arrival at a teleport destination: locks portal triggers until player steps away.
]]
function WorldController:_onPlayerArrivedAtPortal(targetZone: string, arrivalCFrame: unknown): ()
	self._hasExitedArrivalPortal = false
	self._arrivalTimestamp = os.clock()

	local character = localPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?

	if typeof(arrivalCFrame) == "CFrame" then
		self._arrivalPosition = (arrivalCFrame :: CFrame).Position
	elseif root then
		self._arrivalPosition = root.Position
	end

	print(`[WorldController] Arrived at '{targetZone}'. Arrival portal locked until player walks >18 studs away.`)

	if self._teleportConfirmBinder then
		self._teleportConfirmBinder:ApplyArrivalDebounce("FROST_ENTRY_TO_MAIN", 5.0)
		self._teleportConfirmBinder:ApplyArrivalDebounce("GRASS_ENTRY_TO_MAIN", 5.0)
	end
end

--[[
    Client-side instant water and hazard fall reset.
]]
function WorldController:_setupCharacterWaterResets(character: Model): ()
	local humanoid = character:WaitForChild("Humanoid", 5) :: Humanoid?
	if not humanoid then
		return
	end

	local root = character:FindFirstChild("HumanoidRootPart") :: BasePart?

	humanoid.StateChanged:Connect(function(_oldState, newState)
		if newState == Enum.HumanoidStateType.Swimming then
			local currentZone = self._zoneController and self._zoneController:GetCurrentZoneId() or ""
			if PortalConfig.isObbyZone(currentZone) or string.find(string.lower(currentZone), "obby") then
				if root then
					root.AssemblyLinearVelocity = Vector3.zero
					root.AssemblyAngularVelocity = Vector3.zero
				end
				humanoid.PlatformStand = false
				humanoid.Sit = false
				humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
			end
		end
	end)

	humanoid:GetPropertyChangedSignal("FloorMaterial"):Connect(function()
		if humanoid.FloorMaterial == Enum.Material.Water then
			local currentZone = self._zoneController and self._zoneController:GetCurrentZoneId() or ""
			if PortalConfig.isObbyZone(currentZone) or string.find(string.lower(currentZone), "obby") then
				if root then
					root.AssemblyLinearVelocity = Vector3.zero
					root.AssemblyAngularVelocity = Vector3.zero
				end
				humanoid.PlatformStand = false
				humanoid.Sit = false
				humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
			end
		end
	end)

	for _, part in ipairs(character:GetChildren()) do
		if part:IsA("BasePart") then
			part.Touched:Connect(function(hit)
				if hit then
					local currentZone = self._zoneController and self._zoneController:GetCurrentZoneId() or ""
					local isObbyContext = PortalConfig.isObbyZone(currentZone)
						or string.find(string.lower(currentZone), "obby")
						or PortalConfig.isObbyPart(hit)

					if isObbyContext then
						if hit.Material == Enum.Material.Water or string.find(string.lower(hit.Name), "water") then
							if root then
								root.AssemblyLinearVelocity = Vector3.zero
								root.AssemblyAngularVelocity = Vector3.zero
							end
							if humanoid and humanoid.Health > 0 then
								humanoid.PlatformStand = false
								humanoid.Sit = false
								humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
							end
						end
					end
				end
			end)
		end
	end
end

function WorldController:_checkLiveWaterHazard(): ()
	local currentZone = self._zoneController and self._zoneController:GetCurrentZoneId() or ""
	if not PortalConfig.isObbyZone(currentZone) and not string.find(string.lower(currentZone), "obby") then
		return
	end

	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?

	if humanoid and humanoid.Health > 0 and root then
		if humanoid:GetState() == Enum.HumanoidStateType.Swimming or humanoid.FloorMaterial == Enum.Material.Water then
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
			humanoid.PlatformStand = false
			humanoid.Sit = false
			humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
	end
end

function WorldController:TeleportToWorld(worldId: string): (boolean, string)
	local result = WorldRemotes.TeleportWorld:InvokeServer(worldId)
	if typeof(result) == "table" then
		return result.success == true, result.message or ""
	end
	return false, "Network error."
end

function WorldController:ClaimChest(chestId: string): (boolean, string, number?)
	local result = WorldRemotes.ClaimChest:InvokeServer(chestId)
	if typeof(result) == "table" then
		return result.success == true, result.message or "", result.gemReward
	end
	return false, "Network error.", nil
end

--[[
    Binds any Treadmill Island button in HUD / RightPanel.RightBar to open confirmation modal.
]]
function WorldController:_bindHUDTreadmillButton(): ()
	local playerGui = localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	if self._treadmillHudButton and self._treadmillHudButton:IsDescendantOf(playerGui) then
		return
	end

	local candidates = {
		"TreadmillIslandTeleportButton",
		"TreadmillIslandButton",
		"TreadmillTeleportButton",
		"TreadmillButton",
		"TreadmillIsland",
		"TreadmillBtn",
		"IslandButton",
	}

	local foundBtn: Instance? = nil
	for _, name in ipairs(candidates) do
		local btn = playerGui:FindFirstChild(name, true)
		if btn and (btn:IsA("GuiButton") or btn:IsA("GuiObject")) then
			foundBtn = btn
			break
		end
	end

	-- Fallback: Search in RightPanel / RightBar or playerGui for treadmill teleport keywords
	if not foundBtn then
		local rightBar = playerGui:FindFirstChild("RightBar", true) or playerGui:FindFirstChild("RightPanel", true)
		local searchRoot = rightBar or playerGui
		for _, desc in ipairs(searchRoot:GetDescendants()) do
			if desc:IsA("GuiButton") or desc:IsA("GuiObject") then
				local nLower = string.lower(desc.Name)
				if (string.find(nLower, "treadmill") and string.find(nLower, "teleport")) or string.find(nLower, "treadmillisland") then
					foundBtn = desc
					break
				end
			end
		end
	end

	if foundBtn then
		local targetGuiObj = (if foundBtn:IsA("GuiButton") then foundBtn else (foundBtn:FindFirstChildWhichIsA("GuiButton", true) or foundBtn)) :: GuiObject

		self._treadmillHudButton = if targetGuiObj:IsA("GuiButton") then targetGuiObj else nil
		if self._treadmillHudConn then
			self._treadmillHudConn:Disconnect()
			self._treadmillHudConn = nil
		end

		local function triggerTreadmillPrompt()
			SoundUtil.playSound("ClickOnUi")
			local route = PortalConfig.ROUTES["HUD_TO_TREADMILL"]
			if route and self._teleportConfirmBinder then
				self._teleportConfirmBinder:PromptTeleport(route)
			end
		end

		if targetGuiObj:IsA("GuiButton") then
			self._treadmillHudConn = targetGuiObj.Activated:Connect(triggerTreadmillPrompt)
		else
			self._treadmillHudConn = targetGuiObj.InputBegan:Connect(function(input)
				if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
					triggerTreadmillPrompt()
				end
			end)
		end

		print(`[WorldController] Successfully bound Treadmill Island teleport button '{foundBtn.Name}' in RightBar!`)
	end
end

--[[
    Recursively scans Workspace for Portal trigger parts.
]]
function WorldController:_scanWorkspacePortals(): ()
	for _, desc in ipairs(Workspace:GetDescendants()) do
		self:_checkInstanceForPortal(desc)
	end
end

function WorldController:_checkInstanceForPortal(inst: Instance): ()
	local currentZone = self._zoneController and self._zoneController:GetCurrentZoneId()
	local route = PortalConfig.findRouteByPart(inst, currentZone)
	if not route then
		return
	end

	if inst:IsA("BasePart") then
		self:_setupPortal(inst, route)
	elseif inst:IsA("Model") or inst:IsA("Folder") then
		for _, desc in ipairs(inst:GetDescendants()) do
			if desc:IsA("BasePart") then
				local childRoute = PortalConfig.findRouteByPart(desc, currentZone)
				if childRoute then
					self:_setupPortal(desc, childRoute)
				end
			end
		end
	end
end

function WorldController:_setupPortal(part: BasePart, route: PortalConfig.PortalRoute): ()
	if self._registeredPortalParts[part] then
		return
	end
	self._registeredPortalParts[part] = true
	part.CanTouch = true

	table.insert(self._portalTargets, {
		Part = part,
		Route = route,
	})

	table.insert(
		self._connections,
		part.Touched:Connect(function(hit)
			if not hit or not hit.Parent then
				return
			end
			if hit.Parent ~= localPlayer.Character then
				return
			end

			-- Check if still inside arrival lock
			if not self._hasExitedArrivalPortal or (os.clock() - self._arrivalTimestamp) < 5.0 then
				return
			end

			self:_onPlayerTriggeredPortal(part, route)
		end)
	)
end

--[[
    Checks local player distance to all registered portal parts and tracks walking away from arrival portal.
]]
function WorldController:_checkProximityToPortals(): ()
	local character = localPlayer.Character
	if not character then
		return
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		return
	end

	local pos = rootPart.Position
	local currentZone = self._zoneController and self._zoneController:GetCurrentZoneId()

	-- Check if player has walked away from the arrival portal (>18 studs)
	if not self._hasExitedArrivalPortal then
		local arrivalPos = self._arrivalPosition or pos
		local distFromArrival = (pos - arrivalPos).Magnitude
		local elapsedSinceArrival = os.clock() - self._arrivalTimestamp

		if distFromArrival >= 18 and elapsedSinceArrival >= 1.0 then
			self._hasExitedArrivalPortal = true
			print("[WorldController] Player walked away from arrival portal area. Re-entry prompts are now enabled.")
		else
			-- Still in or near arrival portal -> do not trigger any confirmation prompt
			return
		end
	end

	-- Minimum 5-second arrival safety lock
	if (os.clock() - self._arrivalTimestamp) < 5.0 then
		return
	end

	for _, target in ipairs(self._portalTargets) do
		if target.Part and target.Part.Parent then
			if isNearPart(pos, target.Part, 4) then
				local activeRoute = PortalConfig.findRouteByPart(target.Part, currentZone) or target.Route
				self:_onPlayerTriggeredPortal(target.Part, activeRoute)
			end
		end
	end
end

--[[
    Handles player entering a portal area -> opens confirmation dialog box.
]]
function WorldController:_onPlayerTriggeredPortal(_part: BasePart, route: PortalConfig.PortalRoute): ()
	if not self._teleportConfirmBinder then
		return
	end

	-- Enforce walk-away requirement
	if not self._hasExitedArrivalPortal or (os.clock() - self._arrivalTimestamp) < 5.0 then
		return
	end

	-- Check rejection debounce
	if self._teleportConfirmBinder:IsOnRejectionCooldown(route.Id) then
		return
	end

	local now = os.clock()
	local lastTrigger = self._portalDebounces[route.Id] or 0
	if (now - lastTrigger) < 1.0 then
		return
	end
	self._portalDebounces[route.Id] = now

	-- Open confirmation dialog
	self._teleportConfirmBinder:PromptTeleport(route)
end

--[[
    Recursively scans Workspace for Chest models and Reward Area parts.
]]
function WorldController:_scanWorkspaceChests(): ()
	for _, desc in ipairs(Workspace:GetDescendants()) do
		self:_checkInstanceForChest(desc)
	end
end

function WorldController:_checkInstanceForChest(inst: Instance): ()
	local chestDef = ChestConfig.identifyChestByHierarchy(inst)
	if not chestDef then
		return
	end

	if inst:IsA("BasePart") then
		self:_setupChest(inst, chestDef)
	elseif inst:IsA("Model") or inst:IsA("Folder") then
		for _, desc in ipairs(inst:GetDescendants()) do
			if desc:IsA("BasePart") then
				local childChestDef = ChestConfig.identifyChestByHierarchy(desc)
				if childChestDef then
					self:_setupChest(desc, childChestDef)
				end
			end
		end
	end
end

--[[
    Configures client-side touch interaction & proximity registration for a Chest.
]]
function WorldController:_setupChest(rewardPart: BasePart, chestDef: ChestConfig.ChestDefinition): ()
	if self._registeredChestParts[rewardPart] then
		return
	end
	self._registeredChestParts[rewardPart] = true
	rewardPart.CanTouch = true

	table.insert(self._chestTargets, {
		Part = rewardPart,
		ChestDef = chestDef,
	})

	-- Physical touch listener on client
	table.insert(
		self._connections,
		rewardPart.Touched:Connect(function(hit)
			if not hit or not hit.Parent then
				return
			end
			if hit.Parent ~= localPlayer.Character then
				return
			end

			local chestId = chestDef.Id
			if not self._inChestArea[chestId] then
				self._inChestArea[chestId] = true
				self:_onPlayerSteppedOnChest(chestDef)
			end
		end)
	)
end

--[[
    Checks local player distance to all registered chest parts.
]]
function WorldController:_checkProximityToChests(): ()
	local character = localPlayer.Character
	if not character then
		return
	end

	local rootPart = character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not rootPart then
		return
	end

	local pos = rootPart.Position
	for _, target in ipairs(self._chestTargets) do
		if target.Part and target.Part.Parent then
			local chestId = target.ChestDef.Id
			local isNear = isNearPart(pos, target.Part, 4)

			if isNear then
				if not self._inChestArea[chestId] then
					self._inChestArea[chestId] = true
					self:_onPlayerSteppedOnChest(target.ChestDef)
				end
			else
				self._inChestArea[chestId] = false
			end
		end
	end
end

--[[
    Handles player stepping into a chest area with a debounce and natural exit gate.
]]
function WorldController:_onPlayerSteppedOnChest(chestDef: ChestConfig.ChestDefinition): ()
	local now = os.clock()
	local lastTrigger = self._touchDebounces[chestDef.Id] or 0
	if (now - lastTrigger) < 2.0 then
		return
	end
	self._touchDebounces[chestDef.Id] = now

	-- For group-locked chests, check group membership
	if chestDef.RequireGroup and chestDef.GroupId then
		if not isGroupMember(chestDef.GroupId) then
			if self._isPromptingGroup then
				return
			end

			local lastGroupPrompt = self._groupPromptCooldown[chestDef.Id] or 0
			if (now - lastGroupPrompt) < 30.0 then
				return
			end
			self._groupPromptCooldown[chestDef.Id] = now
			self._isPromptingGroup = true

			task.spawn(function()
				local success, result = pcall(function()
					return GroupService:PromptJoinAsync(chestDef.GroupId :: number)
				end)
				self._isPromptingGroup = false

				if success then
					if
						result == Enum.GroupMembershipStatus.Joined
						or result == Enum.GroupMembershipStatus.AlreadyMember
					then
						localPlayer:SetAttribute("IsGroupMember", true)
						task.wait(0.3)
						self:_sendClaimRequest(chestDef)
					end
				end
			end)
			return
		end
	end

	-- Proceed to claim
	self:_sendClaimRequest(chestDef)
end

function WorldController:_sendClaimRequest(chestDef: ChestConfig.ChestDefinition): ()
	task.spawn(function()
		local result = WorldRemotes.ClaimChest:InvokeServer(chestDef.Id)
		if typeof(result) ~= "table" then
			return
		end

		local now = os.clock()

		if result.success == true then
			if (now - (self._lastToastTime[chestDef.Id] or 0)) >= 1.0 then
				self._lastToastTime[chestDef.Id] = now
				local gemAmount = result.gemReward or chestDef.GemReward
				if self._chestRewardBinder then
					self._chestRewardBinder:ShowReward(chestDef.Id, gemAmount)
				else
					SoundUtil.playSound("RewardCollection")
				end
			end
		elseif result.reason == "COOLDOWN" then
			if (now - (self._lastToastTime[chestDef.Id] or 0)) >= 2.0 then
				self._lastToastTime[chestDef.Id] = now
				SoundUtil.playClick()

				local timeRemaining = result.timeRemaining
				if not timeRemaining or timeRemaining <= 0 then
					local profile = self._dataController and self._dataController:GetProfile()
					local lastClaim = profile and profile.CompletedObbyChests and profile.CompletedObbyChests[chestDef.Id] or 0
					timeRemaining = math.max(0, (lastClaim + chestDef.CooldownSeconds) - os.time())
				end

				StepFeedbackViewBinder.showCooldownFeedback(timeRemaining or 0)
			end
		elseif result.reason == "NOT_IN_GROUP" then
			print(`[WorldController] Group requirement not met for chest '{chestDef.DisplayName}'`)
		end
	end)
end

function WorldController:_setupTreadmillPad(pad: Instance): ()
	if not pad:IsA("BasePart") then
		return
	end

	local tier = pad:GetAttribute("Tier")
	if typeof(tier) ~= "number" then
		tier = 1
	end

	table.insert(
		self._connections,
		pad.Touched:Connect(function(hit)
			if hit.Parent ~= localPlayer.Character then
				return
			end
			if self._currentTreadmillTier ~= tier then
				self._currentTreadmillTier = tier
				WorldRemotes.TreadmillState:FireServer(tier, true)
				self.TreadmillStateChanged:Fire(true, tier)
			end
		end)
	)

	table.insert(
		self._connections,
		pad.TouchEnded:Connect(function(hit)
			if hit.Parent ~= localPlayer.Character then
				return
			end
			if self._currentTreadmillTier == tier then
				self._currentTreadmillTier = nil
				WorldRemotes.TreadmillState:FireServer(tier, false)
				self.TreadmillStateChanged:Fire(false, nil)
			end
		end)
	)
end

function WorldController:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._chestTargets)
	table.clear(self._registeredChestParts)
	table.clear(self._portalTargets)
	table.clear(self._registeredPortalParts)
	table.clear(self._touchDebounces)
	table.clear(self._portalDebounces)
	table.clear(self._lastToastTime)
	if self._treadmillHudConn then
		self._treadmillHudConn:Disconnect()
		self._treadmillHudConn = nil
	end
	self.TreadmillStateChanged:Destroy()
end

return WorldController
