--!strict
--[[
    OverheadController.luau
    Client-side controller that manages floating overhead BillboardGuis above player characters:
    - Top Line: Rank Title (e.g. "Lightning", "Pro Circuit", "Multiverse Racer") rendered in official tier color
    - Bottom Line: Player DisplayName / Username in bold white (or VIP gold) with crisp black outline
    - Hides default grey Roblox Humanoid display names
    - Dynamically updates in real-time on attribute changes and character respawns
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RankConfig = require(ReplicatedStorage.Shared.Config.RankConfig)

local localPlayer = Players.LocalPlayer

local OverheadController = {}
OverheadController.__index = OverheadController

function OverheadController.new()
	local self = setmetatable({}, OverheadController)
	self._playerConnections = {} :: { [Player]: { RBXScriptConnection } }
	self._characterGuis = {} :: { [Model]: BillboardGui }
	self._connections = {} :: { RBXScriptConnection }
	return self
end

function OverheadController:Init(): ()
	-- Listen for all current and future players
	table.insert(
		self._connections,
		Players.PlayerAdded:Connect(function(player)
			self:_bindPlayer(player)
		end)
	)

	table.insert(
		self._connections,
		Players.PlayerRemoving:Connect(function(player)
			self:_unbindPlayer(player)
		end)
	)

	for _, player in Players:GetPlayers() do
		self:_bindPlayer(player)
	end
end

function OverheadController:Start(): ()
	for _, player in Players:GetPlayers() do
		if player.Character then
			task.spawn(function()
				self:_setupCharacterOverhead(player, player.Character)
			end)
		end
	end
end

--[[
    Binds a player's character spawn and attribute changes.
]]
function OverheadController:_bindPlayer(player: Player): ()
	if self._playerConnections[player] then
		self:_unbindPlayer(player)
	end

	local conns: { RBXScriptConnection } = {}
	self._playerConnections[player] = conns

	-- Character added listener
	table.insert(
		conns,
		player.CharacterAdded:Connect(function(character)
			self:_setupCharacterOverhead(player, character)
		end)
	)

	-- Character removing listener
	table.insert(
		conns,
		player.CharacterRemoving:Connect(function(character)
			local existingGui = self._characterGuis[character]
			if existingGui then
				existingGui:Destroy()
				self._characterGuis[character] = nil
			end
		end)
	)

	-- Attribute changed listeners for real-time visual updates
	local function onAttributeChanged()
		if player.Character then
			self:_updateCharacterOverhead(player, player.Character)
		end
	end

	table.insert(conns, player:GetAttributeChangedSignal("RankTitle"):Connect(onAttributeChanged))
	table.insert(conns, player:GetAttributeChangedSignal("RankColor"):Connect(onAttributeChanged))
	table.insert(conns, player:GetAttributeChangedSignal("RankTextColor"):Connect(onAttributeChanged))
	table.insert(conns, player:GetAttributeChangedSignal("RankStrokeColor"):Connect(onAttributeChanged))
	table.insert(conns, player:GetAttributeChangedSignal("RacesWon"):Connect(onAttributeChanged))
	table.insert(conns, player:GetAttributeChangedSignal("IsVIP"):Connect(onAttributeChanged))

	-- If character already exists, setup immediately
	if player.Character then
		task.spawn(function()
			self:_setupCharacterOverhead(player, player.Character)
		end)
	end
end

--[[
    Cleans up all connections for a disconnecting player.
]]
function OverheadController:_unbindPlayer(player: Player): ()
	local conns = self._playerConnections[player]
	if conns then
		for _, conn in ipairs(conns) do
			conn:Disconnect()
		end
		self._playerConnections[player] = nil
	end

	if player.Character then
		local gui = self._characterGuis[player.Character]
		if gui then
			gui:Destroy()
			self._characterGuis[player.Character] = nil
		end
	end
end

--[[
    Creates and attaches the overhead BillboardGui to a player's character head.
]]
function OverheadController:_setupCharacterOverhead(player: Player, character: Model): ()
	-- Wait for Head and Humanoid
	local head = character:WaitForChild("Head", 5) :: BasePart?
	local humanoid = character:WaitForChild("Humanoid", 5) :: Humanoid?

	if not head or not humanoid or not character.Parent then
		return
	end

	-- Hide Roblox's default grey display name & health bar
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None

	-- Destroy previous overhead if exists
	local oldGui = character:FindFirstChild("OverheadRankGui")
	if oldGui then
		oldGui:Destroy()
	end
	if self._characterGuis[character] then
		self._characterGuis[character]:Destroy()
		self._characterGuis[character] = nil
	end

	-- Create BillboardGui (sized in 3D World Studs so it scales proportionally with the character on zoom)
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "OverheadRankGui"
	billboard.Adornee = head
	billboard.Size = UDim2.new(5.0, 0, 1.25, 0)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 2.2, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 180
	billboard.ResetOnSpawn = false
	billboard.ClipsDescendants = false
	billboard.LightInfluence = 0

	-- Container frame
	local container = Instance.new("Frame")
	container.Name = "Container"
	container.BackgroundTransparency = 1
	container.Size = UDim2.new(1, 0, 1, 0)
	container.Position = UDim2.new(0, 0, 0, 0)
	container.Parent = billboard

	local listLayout = Instance.new("UIListLayout")
	listLayout.FillDirection = Enum.FillDirection.Vertical
	listLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	listLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Padding = UDim.new(0, 0)
	listLayout.Parent = container

	-- 1. Rank Title Label (Top Line)
	local rankLabel = Instance.new("TextLabel")
	rankLabel.Name = "RankTitleLabel"
	rankLabel.LayoutOrder = 1
	rankLabel.Size = UDim2.new(1, 0, 0.52, 0)
	rankLabel.BackgroundTransparency = 1
	rankLabel.Font = Enum.Font.FredokaOne
	rankLabel.TextScaled = true
	rankLabel.Text = "Rookie"
	rankLabel.TextColor3 = Color3.fromRGB(160, 160, 160)
	rankLabel.Parent = container

	local rankStroke = Instance.new("UIStroke")
	rankStroke.Name = "UIStroke"
	rankStroke.Color = Color3.fromRGB(0, 0, 0)
	rankStroke.Thickness = 1.8
	rankStroke.Transparency = 0
	rankStroke.Parent = rankLabel

	-- 2. Player Name Label (Bottom Line)
	local nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "PlayerNameLabel"
	nameLabel.LayoutOrder = 2
	nameLabel.Size = UDim2.new(1, 0, 0.48, 0)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.FredokaOne
	nameLabel.TextScaled = true
	nameLabel.Text = player.DisplayName
	nameLabel.TextColor3 = Color3.fromRGB(255, 255, 255)
	nameLabel.Parent = container

	local nameStroke = Instance.new("UIStroke")
	nameStroke.Name = "UIStroke"
	nameStroke.Color = Color3.fromRGB(0, 0, 0)
	nameStroke.Thickness = 1.8
	nameStroke.Transparency = 0
	nameStroke.Parent = nameLabel

	billboard.Parent = character
	self._characterGuis[character] = billboard

	-- Populate live values
	self:_updateCharacterOverhead(player, character)
end

--[[
    Updates text, colors, and formatting on the character's BillboardGui.
]]
function OverheadController:_updateCharacterOverhead(player: Player, character: Model): ()
	local billboard = self._characterGuis[character] or character:FindFirstChild("OverheadRankGui") :: BillboardGui?
	if not billboard then
		return
	end

	local container = billboard:FindFirstChild("Container")
	if not container then
		return
	end

	local rankLabel = container:FindFirstChild("RankTitleLabel") :: TextLabel?
	local nameLabel = container:FindFirstChild("PlayerNameLabel") :: TextLabel?

	if not rankLabel or not nameLabel then
		return
	end

	-- Resolve Rank Title and Colors
	local rankTitle = player:GetAttribute("RankTitle") :: string?
	local rankTextColor = player:GetAttribute("RankTextColor") :: Color3?
	local rankStrokeColor = player:GetAttribute("RankStrokeColor") :: Color3?

	if not rankTitle or not rankTextColor or not rankStrokeColor then
		local racesWon = (player:GetAttribute("RacesWon") :: number?)
		if not racesWon then
			local leaderstats = player:FindFirstChild("leaderstats")
			local racesStat = leaderstats and leaderstats:FindFirstChild("Races Won") :: IntValue?
			racesWon = racesStat and racesStat.Value or 0
		end
		local rankDef = RankConfig.getRankForRaces(racesWon or 0)
		rankTitle = rankDef.Title
		rankTextColor = rankDef.TextColor
		rankStrokeColor = rankDef.StrokeColor
	end

	rankLabel.Text = rankTitle or "Rookie"
	rankLabel.TextColor3 = rankTextColor or Color3.fromRGB(160, 160, 160)

	local rankStroke = rankLabel:FindFirstChild("UIStroke") :: UIStroke?
	if rankStroke then
		rankStroke.Color = rankStrokeColor or Color3.fromRGB(0, 0, 0)
		rankStroke.Thickness = if rankTextColor == Color3.fromRGB(0, 0, 0) then 2.0 else 1.8
	end

	-- Resolve Player Name
	local displayName = player.DisplayName
	if not displayName or displayName == "" then
		displayName = player.Name
	end

	nameLabel.Text = displayName

	local isVIP = (player:GetAttribute("IsVIP") == true)
	if isVIP then
		nameLabel.TextColor3 = Color3.fromRGB(255, 215, 0) -- Gold VIP color
	else
		nameLabel.TextColor3 = Color3.fromRGB(255, 255, 255) -- Pure White
	end
end

function OverheadController:Destroy(): ()
	for _, conn in ipairs(self._connections) do
		conn:Disconnect()
	end
	table.clear(self._connections)

	for player in pairs(self._playerConnections) do
		self:_unbindPlayer(player)
	end
	table.clear(self._playerConnections)

	for _, gui in pairs(self._characterGuis) do
		if gui and gui.Parent then
			gui:Destroy()
		end
	end
	table.clear(self._characterGuis)
end

return OverheadController
