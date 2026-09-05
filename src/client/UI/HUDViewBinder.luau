--!strict
--[[
    HUDViewBinder.luau
    Binds the TopBar (Speed, Gems) and BottomPanel (Level, XP Bar fill, XP counters)
    to real-time DataController signals with smooth tweening, smart number formatting,
    multi-strategy auto-discovery, Heartbeat self-healing, and 100% resilience to character respawns.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local MathUtil = require(ReplicatedStorage.Shared.Utility.MathUtil)

local localPlayer = Players.LocalPlayer

-- Helper to identify if an instance belongs to a modal/popup/settings frame that should NOT be bound as main HUD
local function isExcludedModalDescendant(instance: Instance): boolean
	local excluded = {
		"daily",
		"timed",
		"rewards",
		"wheel",
		"quest",
		"rebirth",
		"trail",
		"aura",
		"pack",
		"store",
		"shop",
		"setting",
		"popup",
		"milestone",
		"feedback",
		"racegui",
		"podium",
		"dialog",
		"prompt",
		"confirm",
		"inventory",
		"codes",
		"trade",
	}
	local curr: Instance? = instance
	while curr and curr ~= game do
		local nameLower = string.lower(curr.Name)
		for _, ex in ipairs(excluded) do
			if string.find(nameLower, ex) then
				return true
			end
		end
		curr = curr.Parent
	end
	return false
end

-- Helper to check if a TextLabel is a button label or title rather than a numerical stat
local function isButtonOrStaticTitle(label: TextLabel): boolean
	local textLower = string.lower(label.Text)
	local staticWords = { "claim", "claimed", "exit", "close", "buy", "spin", "equip", "open", "rebirth", "settings", "quests", "rewards", "shop", "menu" }
	for _, word in ipairs(staticWords) do
		if textLower == word then
			return true
		end
	end
	return false
end

local HUDViewBinder = {}
HUDViewBinder.__index = HUDViewBinder

function HUDViewBinder.new(dataController: any)
	local self = setmetatable({}, HUDViewBinder)
	self._dataController = dataController
	self._playerGui = nil :: PlayerGui?
	self._connections = {} :: { RBXScriptConnection }

	-- Cached Top elements (supports multiple labels for multi-viewport/mobile/desktop HUDs)
	self._speedLabels = {} :: { [TextLabel]: boolean }
	self._gemsLabels = {} :: { [TextLabel]: boolean }

	-- Single highest-confidence primary references
	self._primarySpeedLabel = nil :: TextLabel?
	self._primaryGemsLabel = nil :: TextLabel?

	-- Cached Bottom elements
	self._xpBars = {} :: { [GuiObject]: boolean }
	self._levelNumbers = {} :: { [TextLabel]: boolean }
	self._levelTexts = {} :: { [TextLabel]: boolean }
	self._xpNeededs = {} :: { [TextLabel]: boolean }
	self._xpYouHaves = {} :: { [TextLabel]: boolean }

	self._lastHeartbeatCheck = 0
	self._isBound = false

	return self
end

function HUDViewBinder:Init(): ()
	self._playerGui = localPlayer:WaitForChild("PlayerGui") :: PlayerGui

	-- Prevent any existing ScreenGuis from resetting on spawn
	self:_enforceNoResetOnSpawn()

	-- Re-bind and immediately update on character spawn / respawns at multiple micro-intervals
	table.insert(
		self._connections,
		localPlayer.CharacterAdded:Connect(function()
			self:_enforceNoResetOnSpawn()
			task.defer(function()
				self:_attemptBind()
				self:_updateHUD()
			end)
			task.delay(0.05, function()
				self:_enforceNoResetOnSpawn()
				self:_attemptBind()
				self:_updateHUD()
			end)
			task.delay(0.15, function()
				self:_attemptBind()
				self:_updateHUD()
			end)
			task.delay(0.35, function()
				self:_attemptBind()
				self:_updateHUD()
			end)
			task.delay(0.75, function()
				self:_attemptBind()
				self:_updateHUD()
			end)
		end)
	)

	-- Auto-detect newly added GUI elements or ScreenGuis dynamically
	local updateScheduled = false
	table.insert(
		self._connections,
		self._playerGui.DescendantAdded:Connect(function(descendant)
			if descendant:IsA("ScreenGui") then
				descendant.ResetOnSpawn = false
			end
			if descendant:IsA("TextLabel") or descendant:IsA("GuiObject") or descendant:IsA("ScreenGui") then
				if not updateScheduled then
					updateScheduled = true
					task.defer(function()
						updateScheduled = false
						self:_attemptBind()
						self:_updateHUD()
					end)
				end
			end
		end)
	)

	table.insert(
		self._connections,
		self._playerGui.DescendantRemoving:Connect(function(descendant)
			if descendant:IsA("TextLabel") or descendant:IsA("GuiObject") then
				if self._speedLabels[descendant :: any] or self._gemsLabels[descendant :: any] or self._xpBars[descendant :: any] then
					task.defer(function()
						self:_attemptBind()
						self:_updateHUD()
					end)
				end
			end
		end)
	)

	-- Continuous self-healing loop: guarantees live values even if Studio resets UI or misses an event
	table.insert(
		self._connections,
		RunService.Heartbeat:Connect(function()
			local now = os.clock()
			if now - self._lastHeartbeatCheck >= 0.25 then
				self._lastHeartbeatCheck = now
				self:_checkAndSelfHeal()
			end
		end)
	)

	-- Data change listeners
	self._dataController.SpeedChanged:Connect(function()
		self:_updateHUD()
	end)

	self._dataController.GemsChanged:Connect(function()
		self:_updateHUD()
	end)

	self._dataController.LevelChanged:Connect(function()
		self:_updateHUD()
	end)

	self._dataController.RebirthsChanged:Connect(function()
		self:_updateHUD()
	end)

	self._dataController.ProfileLoaded:Connect(function()
		self:_updateHUD()
	end)

	self._dataController.DataChanged:Connect(function()
		self:_updateHUD()
	end)
end

function HUDViewBinder:Start(): ()
	self:_enforceNoResetOnSpawn()
	self:_attemptBind()
	self:_updateHUD()
end

function HUDViewBinder:_enforceNoResetOnSpawn(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end
	for _, child in ipairs(playerGui:GetChildren()) do
		if child:IsA("ScreenGui") and child.Name ~= "Chat" and child.Name ~= "Freecam" then
			child.ResetOnSpawn = false
		end
	end
end

--[[
    Scans PlayerGui using a multi-tiered heuristic scoring engine to discover all Speed,
    Gems, Level, and XP bar elements.
]]
function HUDViewBinder:_attemptBind(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end
	self._playerGui = playerGui
	self:_enforceNoResetOnSpawn()

	local newSpeedLabels: { [TextLabel]: boolean } = {}
	local newGemsLabels: { [TextLabel]: boolean } = {}
	local newXpBars: { [GuiObject]: boolean } = {}
	local newLevelNumbers: { [TextLabel]: boolean } = {}
	local newLevelTexts: { [TextLabel]: boolean } = {}
	local newXpNeededs: { [TextLabel]: boolean } = {}
	local newXpYouHaves: { [TextLabel]: boolean } = {}

	local bestSpeedScore = 0
	local bestGemsScore = 0
	local primarySpeed: TextLabel? = nil
	local primaryGems: TextLabel? = nil

	-- Search entire PlayerGui for HUD elements
	for _, desc in ipairs(playerGui:GetDescendants()) do
		if isExcludedModalDescendant(desc) then
			continue
		end

		if desc:IsA("TextLabel") then
			local label = desc
			if isButtonOrStaticTitle(label) then
				continue
			end

			local name = string.lower(label.Name)
			local parent = label.Parent
			local parentName = parent and string.lower(parent.Name) or ""
			local grandParent = parent and parent.Parent
			local grandParentName = grandParent and string.lower(grandParent.Name) or ""

			-- Check ancestor names for top context
			local inTopContext = false
			local inBottomContext = false
			local curr: Instance? = label
			while curr and curr ~= playerGui do
				local cName = string.lower(curr.Name)
				if string.find(cName, "top") or string.find(cName, "header") or string.find(cName, "stat") or string.find(cName, "currency") then
					inTopContext = true
				end
				if string.find(cName, "bottom") or string.find(cName, "level") or string.find(cName, "xp") then
					inBottomContext = true
				end
				curr = curr.Parent
			end

			--------------------------------------------------------------------
			-- 1. SPEED LABEL SCORING
			--------------------------------------------------------------------
			local speedScore = 0
			-- Direct exact matches on label name
			if name == "speed" or name == "speedlabel" or name == "speedamount" or name == "speedvalue" or name == "speedtext" or name == "speedcount" or name == "steps" or name == "stepcount" or name == "stepsamount" or name == "stepslabel" or name == "stepsvalue" or name == "walkspeed" or name == "speednumber" or name == "speednum" or name == "stepsval" or name == "speedval" or name == "stepstext" then
				speedScore = 100
			-- Parent is speed container
			elseif parentName == "speed" or parentName == "steps" or parentName == "step" or parentName == "speedcontainer" or parentName == "speedframe" or parentName == "speedholder" or parentName == "speedicon" or parentName == "walkspeed" or parentName == "speedbar" or parentName == "stepsholder" or parentName == "speedpanel" or parentName == "stepspanel" or parentName == "speedbox" then
				if name == "value" or name == "amount" or name == "textlabel" or name == "label" or name == "text" or name == "count" or name == "number" or name == "val" or name == "amt" or name == "display" or name == "stat" or name == "num" or string.find(name, "val") or string.find(name, "amt") then
					speedScore = 95
				else
					speedScore = 85
				end
			-- Grandparent is speed container
			elseif grandParentName == "speed" or grandParentName == "steps" or grandParentName == "speedcontainer" or grandParentName == "speedframe" then
				speedScore = 80
			-- Top context with speed / steps keyword
			elseif inTopContext and (string.find(name, "speed") or string.find(name, "step") or string.find(parentName, "speed") or string.find(parentName, "step")) then
				speedScore = 75
			end

			-- Disqualify if it explicitly matches gems, diamonds, level, or xp
			if string.find(name, "gem") or string.find(name, "diamond") or string.find(parentName, "gem") or string.find(parentName, "diamond") or string.find(name, "level") or string.find(name, "xp") then
				speedScore = 0
			end

			if speedScore >= 70 then
				newSpeedLabels[label] = true
				if speedScore > bestSpeedScore then
					bestSpeedScore = speedScore
					primarySpeed = label
				end
			end

			--------------------------------------------------------------------
			-- 2. GEMS LABEL SCORING
			--------------------------------------------------------------------
			local gemsScore = 0
			-- Direct exact matches on label name
			if name == "gems" or name == "gemslabel" or name == "gemsamount" or name == "gemsvalue" or name == "gemstext" or name == "gemcount" or name == "gemscount" or name == "gem" or name == "diamonds" or name == "diamond" or name == "diamondcount" or name == "gemsnumber" or name == "gemsnum" or name == "coins" or name == "coinslabel" or name == "gemsval" or name == "gemval" or name == "gemstotal" then
				gemsScore = 100
			-- Parent is gems container
			elseif parentName == "gems" or parentName == "gem" or parentName == "diamond" or parentName == "diamonds" or parentName == "gemscontainer" or parentName == "gemsframe" or parentName == "gemsholder" or parentName == "gemsicon" or parentName == "diamondcontainer" or parentName == "diamondframe" or parentName == "diamondicon" or parentName == "coins" or parentName == "currency" or parentName == "gemspanel" or parentName == "gemsbox" then
				if name == "value" or name == "amount" or name == "textlabel" or name == "label" or name == "text" or name == "count" or name == "number" or name == "val" or name == "amt" or name == "display" or name == "stat" or name == "num" or string.find(name, "val") or string.find(name, "amt") then
					gemsScore = 95
				else
					gemsScore = 85
				end
			-- Grandparent is gems container
			elseif grandParentName == "gems" or grandParentName == "diamond" or grandParentName == "diamonds" or grandParentName == "gemscontainer" or grandParentName == "gemsframe" then
				gemsScore = 80
			-- Top context with gem / diamond keyword
			elseif inTopContext and (string.find(name, "gem") or string.find(name, "diamond") or string.find(parentName, "gem") or string.find(parentName, "diamond")) then
				gemsScore = 75
			end

			-- Disqualify if it explicitly matches speed, steps, level, or xp
			if string.find(name, "speed") or string.find(name, "step") or string.find(parentName, "speed") or string.find(parentName, "step") or string.find(name, "level") or string.find(name, "xp") then
				gemsScore = 0
			end

			if gemsScore >= 70 then
				newGemsLabels[label] = true
				if gemsScore > bestGemsScore then
					bestGemsScore = gemsScore
					primaryGems = label
				end
			end

			--------------------------------------------------------------------
			-- 3. LEVEL & XP TEXT LABELS
			--------------------------------------------------------------------
			if name == "levelnumber" or name == "levelcount" or name == "lvlcount" or name == "lvlnumber" or name == "levelval" or name == "levelamount" or ((parentName == "level" or parentName == "levelbar" or parentName == "levelcontainer") and (name == "number" or name == "count" or name == "value" or name == "val")) then
				newLevelNumbers[label] = true
			elseif name == "leveltext" or name == "level" or name == "levellabel" or name == "lvl" or name == "leveltitle" or name == "levelheader" then
				newLevelTexts[label] = true
			elseif name == "xpneeded" or name == "maxxp" or name == "targetxp" or name == "xpmax" or name == "xptotal" or name == "neededxp" or name == "xpgoal" then
				newXpNeededs[label] = true
			elseif name == "xpyouhave" or name == "currentxp" or name == "xp" or name == "xpcount" or name == "havexp" or name == "curxp" then
				newXpYouHaves[label] = true
			end
		end

		--------------------------------------------------------------------
		-- 4. XP BAR PROGRESS FILL (GuiObject)
		--------------------------------------------------------------------
		if desc:IsA("GuiObject") and not desc:IsA("ScreenGui") then
			local obj = desc
			local objName = string.lower(obj.Name)
			local parentName = obj.Parent and string.lower(obj.Parent.Name) or ""

			if objName == "xpbar" or objName == "xpfill" or objName == "progressbar" or (string.find(parentName, "level") and (objName == "bar" or objName == "fill" or objName == "progress")) or (string.find(parentName, "xp") and (objName == "bar" or objName == "fill" or objName == "progress")) then
				newXpBars[obj] = true
			end
		end
	end

	-- Fallback for LevelBar container if specific sub-elements were not found by descendant loop
	local levelBar = playerGui:FindFirstChild("LevelBar", true)
	if levelBar then
		local bar = levelBar:FindFirstChild("XpBar", true) or levelBar:FindFirstChild("Bar", true) or levelBar:FindFirstChild("Fill", true)
		if bar and bar:IsA("GuiObject") then
			newXpBars[bar] = true
		end
		local lvlNum = levelBar:FindFirstChild("LevelNumber", true) or levelBar:FindFirstChild("LevelCount", true) or levelBar:FindFirstChild("Number", true)
		if lvlNum and lvlNum:IsA("TextLabel") then
			newLevelNumbers[lvlNum] = true
		end
		local lvlTxt = levelBar:FindFirstChild("LevelText", true) or levelBar:FindFirstChild("Level", true)
		if lvlTxt and lvlTxt:IsA("TextLabel") then
			newLevelTexts[lvlTxt] = true
		end
		local xpNeed = levelBar:FindFirstChild("XpNeeded", true) or levelBar:FindFirstChild("MaxXp", true) or levelBar:FindFirstChild("TargetXp", true)
		if xpNeed and xpNeed:IsA("TextLabel") then
			newXpNeededs[xpNeed] = true
		end
		local xpHave = levelBar:FindFirstChild("XpYouHave", true) or levelBar:FindFirstChild("CurrentXp", true) or levelBar:FindFirstChild("Xp", true)
		if xpHave and xpHave:IsA("TextLabel") then
			newXpYouHaves[xpHave] = true
		end
	end

	self._speedLabels = newSpeedLabels
	self._gemsLabels = newGemsLabels
	self._primarySpeedLabel = primarySpeed
	self._primaryGemsLabel = primaryGems
	self._xpBars = newXpBars
	self._levelNumbers = newLevelNumbers
	self._levelTexts = newLevelTexts
	self._xpNeededs = newXpNeededs
	self._xpYouHaves = newXpYouHaves

	local speedCount = 0
	for _ in pairs(newSpeedLabels) do
		speedCount += 1
	end
	local gemsCount = 0
	for _ in pairs(newGemsLabels) do
		gemsCount += 1
	end
	local xpBarCount = 0
	for _ in pairs(newXpBars) do
		xpBarCount += 1
	end
	local levelCount = 0
	for _ in pairs(newLevelNumbers) do
		levelCount += 1
	end
	for _ in pairs(newLevelTexts) do
		levelCount += 1
	end

	if speedCount > 0 or gemsCount > 0 or xpBarCount > 0 then
		self._isBound = true
	else
		-- Diagnostic print if nothing found
		print(`[HUDViewBinder] Warning: Binding search yielded 0 Speed and 0 Gems labels in PlayerGui. Hierarchy:`)
		for _, sg in ipairs(playerGui:GetChildren()) do
			if sg:IsA("ScreenGui") then
				print(`  - ScreenGui: {sg.Name} (Enabled={sg.Enabled}, ResetOnSpawn={sg.ResetOnSpawn})`)
				for _, child in ipairs(sg:GetChildren()) do
					print(`    * {child.ClassName}: {child.Name}`)
				end
			end
		end
	end
end

--[[
    Periodic check to heal any out-of-sync or disconnected UI elements.
]]
function HUDViewBinder:_checkAndSelfHeal(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	-- Check if any cached label is destroyed/disconnected
	local needsRebind = false
	local speedCount = 0
	for label in pairs(self._speedLabels) do
		if not label.Parent or not label:IsDescendantOf(playerGui) then
			needsRebind = true
			break
		end
		speedCount += 1
	end
	if speedCount == 0 then
		needsRebind = true
	end

	local gemsCount = 0
	for label in pairs(self._gemsLabels) do
		if not label.Parent or not label:IsDescendantOf(playerGui) then
			needsRebind = true
			break
		end
		gemsCount += 1
	end
	if gemsCount == 0 then
		needsRebind = true
	end

	if needsRebind then
		self:_attemptBind()
	end

	self:_updateHUD()
end

--[[
    Authoritative state update that writes live Speed, Gems, Level, and XP data to all bound UI instances.
]]
function HUDViewBinder:_updateHUD(): ()
	local playerGui = self._playerGui or localPlayer:FindFirstChild("PlayerGui") :: PlayerGui?
	if not playerGui then
		return
	end

	local profile = self._dataController:GetProfile()
	if not profile then
		return
	end

	local currentSpeed = profile.Speed or 0
	local currentGems = profile.Gems or 0
	local currentLevel = profile.Level or 1
	local currentRebirths = profile.Rebirths or 0

	local formattedSpeed = FormatUtil.formatNumber(currentSpeed)
	local formattedGems = FormatUtil.formatNumber(currentGems)

	-- 1. Update all Speed Labels
	for label in pairs(self._speedLabels) do
		if label.Parent and label:IsDescendantOf(playerGui) then
			if label.Text ~= formattedSpeed then
				label.Text = formattedSpeed
			end
		end
	end
	if self._primarySpeedLabel and self._primarySpeedLabel.Parent and self._primarySpeedLabel:IsDescendantOf(playerGui) then
		if self._primarySpeedLabel.Text ~= formattedSpeed then
			self._primarySpeedLabel.Text = formattedSpeed
		end
	end

	-- 2. Update all Gems Labels
	for label in pairs(self._gemsLabels) do
		if label.Parent and label:IsDescendantOf(playerGui) then
			if label.Text ~= formattedGems then
				label.Text = formattedGems
			end
		end
	end
	if self._primaryGemsLabel and self._primaryGemsLabel.Parent and self._primaryGemsLabel:IsDescendantOf(playerGui) then
		if self._primaryGemsLabel.Text ~= formattedGems then
			self._primaryGemsLabel.Text = formattedGems
		end
	end

	-- 3. Update BottomPanel (Level & XP Bar progress)
	local maxLevel = MathUtil.calculateMaxLevel(currentRebirths)
	local hasDoubleLevels = (profile.OwnedGamepasses and (profile.OwnedGamepasses["DoubleLevels"] == true or profile.OwnedGamepasses["1967460331"] == true)) or false
	local currentLevelBase, nextLevelBase = MathUtil.calculateLevelXpBounds(currentLevel, hasDoubleLevels)

	local currentXp = math.max(0, currentSpeed - currentLevelBase)
	local neededXp = math.max(1, nextLevelBase - currentLevelBase)

	local hasUnlimitedLevels = (profile.OwnedGamepasses and (profile.OwnedGamepasses["UnlimitedLevels"] == true or profile.OwnedGamepasses["1963957856"] == true)) or false
	local isMaxLevel = not hasUnlimitedLevels and (currentLevel >= maxLevel)
	local progressRatio = isMaxLevel and 1.0 or math.clamp(currentXp / neededXp, 0, 1.0)

	local formattedCurrentXp = isMaxLevel and "MAX" or FormatUtil.formatNumber(currentXp)
	local formattedNeededXp = isMaxLevel and "MAX" or FormatUtil.formatNumber(neededXp)
	local levelStr = tostring(currentLevel)

	-- Update Level numbers & texts
	local hasSeparateNumber = false
	for lbl in pairs(self._levelNumbers) do
		if lbl.Parent and lbl:IsDescendantOf(playerGui) then
			hasSeparateNumber = true
			if lbl.Text ~= levelStr then
				lbl.Text = levelStr
			end
		end
	end

	for lbl in pairs(self._levelTexts) do
		if lbl.Parent and lbl:IsDescendantOf(playerGui) then
			local targetText = hasSeparateNumber and "Level:" or `Level: {levelStr}`
			if lbl.Text ~= targetText then
				lbl.Text = targetText
			end
		end
	end

	-- Update XP numbers
	local hasSeparateXpLabels = false
	for lbl in pairs(self._xpYouHaves) do
		if lbl.Parent and lbl:IsDescendantOf(playerGui) then
			hasSeparateXpLabels = true
			if lbl.Text ~= formattedCurrentXp then
				lbl.Text = formattedCurrentXp
			end
		end
	end

	for lbl in pairs(self._xpNeededs) do
		if lbl.Parent and lbl:IsDescendantOf(playerGui) then
			local targetText = hasSeparateXpLabels and formattedNeededXp or (isMaxLevel and "MAX" or `{formattedCurrentXp} / {formattedNeededXp}`)
			if lbl.Text ~= targetText then
				lbl.Text = targetText
			end
		end
	end

	-- Smooth XP Bar fill tween across all bound XP bars
	for bar in pairs(self._xpBars) do
		if bar.Parent and bar:IsDescendantOf(playerGui) then
			local currentSizeY = bar.Size.Y
			local targetSize = UDim2.new(progressRatio, 0, currentSizeY.Scale, currentSizeY.Offset)
			TweenService:Create(bar, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Size = targetSize,
			}):Play()
		end
	end
end

function HUDViewBinder:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
	table.clear(self._speedLabels)
	table.clear(self._gemsLabels)
	table.clear(self._xpBars)
	table.clear(self._levelNumbers)
	table.clear(self._levelTexts)
	table.clear(self._xpNeededs)
	table.clear(self._xpYouHaves)
end

return HUDViewBinder

