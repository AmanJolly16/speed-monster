--!strict
--[[
    LeaderboardViewBinder.luau
    Client ViewBinder managing in-world SurfaceGui Leaderboard boards on MAIN MAP:
    - LEADERBOARDSpeed   -> Top Speed (Cumulative Total)
    - LEADERBOARDGems    -> Top Gems (Cumulative Total)
    - LEADERBOARDRebirth -> Top Rebirths
    - LEADERBOARDRaces   -> Top Race Wins
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local FormatUtil = require(ReplicatedStorage.Shared.Utility.FormatUtil)
local LeaderboardConfig = require(ReplicatedStorage.Shared.Config.LeaderboardConfig)
local Types = require(ReplicatedStorage.Shared.Types.PlayerTypes)

export type LeaderboardEntry = Types.LeaderboardEntry
export type LeaderboardCategoryData = Types.LeaderboardCategoryData

local BOARD_NAME_MAP: { [string]: string } = {
	["LEADERBOARDSpeed"] = "Speed",
	["LeaderboardSpeed"] = "Speed",
	["SpeedLeaderboard"] = "Speed",

	["LEADERBOARDGems"] = "Gems",
	["LeaderboardGems"] = "Gems",
	["GemsLeaderboard"] = "Gems",

	["LEADERBOARDRebirth"] = "Rebirths",
	["LeaderboardRebirth"] = "Rebirths",
	["LEADERBOARDRebirths"] = "Rebirths",
	["LeaderboardRebirths"] = "Rebirths",
	["RebirthLeaderboard"] = "Rebirths",

	["LEADERBOARDRaces"] = "RacesWon",
	["LeaderboardRaces"] = "RacesWon",
	["LEADERBOARDRacesWon"] = "RacesWon",
	["LeaderboardRacesWon"] = "RacesWon",
	["RacesLeaderboard"] = "RacesWon",
}

local CATEGORY_TO_BOARD_NAMES: { [string]: { string } } = {
	Speed = { "LEADERBOARDSpeed", "LeaderboardSpeed", "SpeedLeaderboard" },
	Gems = { "LEADERBOARDGems", "LeaderboardGems", "GemsLeaderboard" },
	Rebirths = { "LEADERBOARDRebirth", "LeaderboardRebirth", "LEADERBOARDRebirths", "LeaderboardRebirths" },
	RacesWon = { "LEADERBOARDRaces", "LeaderboardRaces", "LEADERBOARDRacesWon", "LeaderboardRacesWon" },
}

-- Rank Colors
local COLOR_RANK_1 = Color3.fromRGB(255, 235, 35) -- 1st Place: Vivid Yellow (#FFEB23)
local COLOR_RANK_2 = Color3.fromRGB(185, 195, 205) -- 2nd Place: Silverish Grey (#B9C3CD)
local COLOR_RANK_3 = Color3.fromRGB(255, 180, 40) -- 3rd Place: Warm Goldenish (#FFB428)
local COLOR_RANK_REST = Color3.fromRGB(255, 255, 255) -- 4th to 100th: White (#FFFFFF)
local COLOR_STROKE = Color3.fromRGB(12, 12, 18) -- Dark outline for crisp contrast

-- Helper for ordinal rank display (1st, 2nd, 3rd, 4th, etc.)
local function getOrdinalRank(n: number): string
	local lastTwo = n % 100
	if lastTwo >= 11 and lastTwo <= 13 then
		return `{n}th`
	end
	local lastOne = n % 10
	if lastOne == 1 then
		return `{n}st`
	elseif lastOne == 2 then
		return `{n}nd`
	elseif lastOne == 3 then
		return `{n}rd`
	else
		return `{n}th`
	end
end

local LeaderboardViewBinder = {}
LeaderboardViewBinder.__index = LeaderboardViewBinder

function LeaderboardViewBinder.new(leaderboardController: any)
	local self = setmetatable({}, LeaderboardViewBinder)
	self._leaderboardController = leaderboardController
	self._rowTemplate = nil :: GuiObject?
	self._templateSource = "NONE"
	self._scrollingFrames = {} :: { [string]: ScrollingFrame } -- [Category] -> ScrollingFrame
	self._statusLabels = {} :: { [string]: TextLabel } -- [Category] -> LIVEOrUPDATING TextLabel
	self._lastRefreshTimes = {} :: { [string]: number } -- [Category] -> os.clock() timestamp
	self._connections = {} :: { RBXScriptConnection }
	self._isDestroyed = false

	return self
end

function LeaderboardViewBinder:Init(): ()
	print("[LeaderboardViewBinder] 🚀 Initializing LeaderboardViewBinder...")

	-- Print ReplicatedStorage children diagnostic
	local repChildren = {}
	for _, c in ipairs(ReplicatedStorage:GetChildren()) do
		table.insert(repChildren, `{c.Name} ({c.ClassName})`)
	end
	print("[LeaderboardViewBinder] 📦 ReplicatedStorage root children:", table.concat(repChildren, ", "))

	-- 1. Locate and cache row template
	self:_locateRowTemplate()

	-- 2. Discover in-world leaderboards
	self:_discoverLeaderboards()

	-- 3. Connect to LeaderboardController real-time updates
	if self._leaderboardController then
		table.insert(
			self._connections,
			self._leaderboardController.LeaderboardUpdated:Connect(function(category: string, data: LeaderboardCategoryData)
				print(`[LeaderboardViewBinder] 📡 Event LeaderboardUpdated received for '{category}' with {#data.Entries or 0} entries.`)
				self:_renderBoard(category, data.Entries or {})
			end)
		)

		table.insert(
			self._connections,
			self._leaderboardController.AllLeaderboardsUpdated:Connect(function(payload: { [string]: LeaderboardCategoryData })
				print(`[LeaderboardViewBinder] 📡 Event AllLeaderboardsUpdated received with {#payload} categories.`)
				for cat, data in pairs(payload) do
					self:_renderBoard(cat, data.Entries or {})
				end
			end)
		)
	end

	-- 4. Listen for Workspace/Map hierarchy changes (e.g. when MAIN MAP is reparented)
	table.insert(
		self._connections,
		Workspace.DescendantAdded:Connect(function(desc: Instance)
			if desc:IsA("SurfaceGui") or desc.Name == "LEADERBOARDS" or desc.Name:match("^LEADERBOARD") or desc.Name == "Bottom leaderboard part" or desc.Name == "LeaderboardUiRow" then
				task.defer(function()
					self:_discoverLeaderboards()
					self:_refreshFromCache()
				end)
			end
		end)
	)

	-- 5. Watch for ReplicatedStorage template appearance if streaming delayed
	table.insert(
		self._connections,
		ReplicatedStorage.DescendantAdded:Connect(function(desc: Instance)
			if desc.Name:lower():find("leaderboard") and desc.Name:lower():find("row") then
				print(`[LeaderboardViewBinder] 📥 New descendant in ReplicatedStorage: {desc:GetFullName()} ({desc.ClassName})`)
				self:_locateRowTemplate()
				self:_refreshFromCache()
			end
		end)
	)

	-- 6. Start the real-time LIVE / UPDATING... status ticker loop
	self:_startStatusLoop()
end

function LeaderboardViewBinder:Start(): ()
	task.spawn(function()
		task.wait(0.5)
		self:_discoverLeaderboards()
		self:_refreshFromCache()
	end)
end

--[[
    Locates the LeaderboardUiRow template from ReplicatedStorage.UiElements or existing boards.
]]
function LeaderboardViewBinder:_locateRowTemplate(): ()
	if self._rowTemplate then
		return
	end

	print("[LeaderboardViewBinder] 🔍 Searching for LeaderboardUiRow template...")

	-- 1. Check ReplicatedStorage.UiElements / UIElements
	local candidates = { "UiElements", "UIElements", "uiElements", "Ui_Elements", "UI_Elements" }
	local uiElementsFolder: Instance? = nil

	for _, name in ipairs(candidates) do
		local folder = ReplicatedStorage:FindFirstChild(name)
		if folder then
			uiElementsFolder = folder
			break
		end
	end

	if uiElementsFolder then
		print(`[LeaderboardViewBinder] 📁 Found folder: {uiElementsFolder:GetFullName()}`)
		local folderItems = {}
		for _, child in ipairs(uiElementsFolder:GetChildren()) do
			table.insert(folderItems, `{child.Name} ({child.ClassName})`)
		end
		print(`[LeaderboardViewBinder] 📁 Children inside {uiElementsFolder.Name}:`, table.concat(folderItems, ", "))

		local template = uiElementsFolder:FindFirstChild("LeaderboardUiRow")
			or uiElementsFolder:FindFirstChild("LeaderboardUIRow")
			or uiElementsFolder:FindFirstChild("LeaderboardRow")
		if template and template:IsA("GuiObject") then
			self._rowTemplate = template:Clone()
			self._rowTemplate.Visible = true
			self._templateSource = `ReplicatedStorage.{uiElementsFolder.Name}.{template.Name}`
			self:_logTemplateDetails(self._rowTemplate, self._templateSource)
			return
		end
	else
		print("[LeaderboardViewBinder] ⚠️ No UiElements folder found directly in ReplicatedStorage root.")
	end

	-- 2. Search anywhere in ReplicatedStorage recursively
	local directTemplate = ReplicatedStorage:FindFirstChild("LeaderboardUiRow", true)
		or ReplicatedStorage:FindFirstChild("LeaderboardUIRow", true)
		or ReplicatedStorage:FindFirstChild("LeaderboardRow", true)

	if directTemplate and directTemplate:IsA("GuiObject") then
		self._rowTemplate = directTemplate:Clone()
		self._rowTemplate.Visible = true
		self._templateSource = `ReplicatedStorage Recursive ({directTemplate:GetFullName()})`
		self:_logTemplateDetails(self._rowTemplate, self._templateSource)
		return
	end

	-- 3. Search inside Workspace boards
	local boardRow = Workspace:FindFirstChild("LeaderboardUiRow", true)
		or Workspace:FindFirstChild("LeaderboardUIRow", true)
	if boardRow and boardRow:IsA("GuiObject") then
		self._rowTemplate = boardRow:Clone()
		self._rowTemplate.Visible = true
		self._templateSource = `Workspace ({boardRow:GetFullName()})`
		self:_logTemplateDetails(self._rowTemplate, self._templateSource)
		return
	end

	print("[LeaderboardViewBinder] ⚠️ Template not found yet during _locateRowTemplate.")
end

--[[
    Prints complete hierarchy and properties of the captured template for diagnostics.
]]
function LeaderboardViewBinder:_logTemplateDetails(template: GuiObject, source: string): ()
	local childList = {}
	for _, c in ipairs(template:GetChildren()) do
		local extra = ""
		if c:IsA("TextLabel") then
			extra = ` [Text="{c.Text}", Size={tostring(c.Size)}, Pos={tostring(c.Position)}, TextScaled={tostring(c.TextScaled)}]`
		elseif c:IsA("UIAspectRatioConstraint") then
			extra = ` [Ratio={c.AspectRatio}, DominantAxis={c.DominantAxis.Name}]`
		else
			extra = ` [Class={c.ClassName}]`
		end
		table.insert(childList, `{c.Name}{extra}`)
	end

	print(`[LeaderboardViewBinder] ✅ TEMPLATE ACQUIRED from [{source}]:`)
	print(`  - Name: {template.Name}, Class: {template.ClassName}`)
	print(`  - Size: {tostring(template.Size)}, AbsoluteSize: {tostring(template.AbsoluteSize)}`)
	print(`  - BackgroundColor3: {tostring(template.BackgroundColor3)}, BackgroundTransparency: {template.BackgroundTransparency}`)
	print(`  - Children ({#childList}):`, table.concat(childList, "\n    * "))
end

--[[
    Returns the cached row template or searches all possible sources before clearing scrolling frames.
]]
function LeaderboardViewBinder:_getRowTemplate(scrollingFrame: ScrollingFrame?): (GuiObject?, string)
	if self._rowTemplate then
		return self._rowTemplate, self._templateSource
	end

	-- 1. Try finding in the current ScrollingFrame before it gets cleared
	if scrollingFrame then
		local sfRow = scrollingFrame:FindFirstChild("LeaderboardUiRow", true)
			or scrollingFrame:FindFirstChild("LeaderboardUIRow", true)
			or scrollingFrame:FindFirstChild("LeaderboardRow", true)
		if sfRow and sfRow:IsA("GuiObject") then
			self._rowTemplate = sfRow:Clone()
			self._rowTemplate.Visible = true
			self._templateSource = `ScrollingFrame ({sfRow:GetFullName()})`
			self:_logTemplateDetails(self._rowTemplate, self._templateSource)
			return self._rowTemplate, self._templateSource
		end

		for _, child in ipairs(scrollingFrame:GetChildren()) do
			if child:IsA("GuiObject") and not child.Name:match("^Row_") and (child:FindFirstChild("RankNumber") or child:FindFirstChild("NameOfPlayer") or child:FindFirstChild("Data")) then
				self._rowTemplate = child:Clone()
				self._rowTemplate.Visible = true
				self._templateSource = `Candidate child in ScrollingFrame ({child:GetFullName()})`
				self:_logTemplateDetails(self._rowTemplate, self._templateSource)
				return self._rowTemplate, self._templateSource
			end
		end
	end

	-- 2. Try locating from ReplicatedStorage / Workspace
	self:_locateRowTemplate()
	if self._rowTemplate then
		return self._rowTemplate, self._templateSource
	end

	return nil, "FALLBACK_GENERATED"
end

--[[
    Discovers all in-world leaderboard SurfaceGuis in Workspace under MAIN MAP -> LEADERBOARDS.
]]
function LeaderboardViewBinder:_discoverLeaderboards(): ()
	for category, names in pairs(CATEGORY_TO_BOARD_NAMES) do
		local boardModel: Instance? = nil

		-- Try matching board names in Workspace
		for _, name in ipairs(names) do
			boardModel = Workspace:FindFirstChild(name, true)
			if boardModel then
				break
			end
		end

		if boardModel then
			-- 1. Discover ScrollingFrame for Top 100 rows
			local sf = self:_findScrollingFrame(boardModel)
			if sf then
				self._scrollingFrames[category] = sf

				-- Capture template from scrolling frame if not yet captured
				if not self._rowTemplate then
					local sampleRow = sf:FindFirstChild("LeaderboardUiRow", true) :: GuiObject?
					if sampleRow then
						self._rowTemplate = sampleRow:Clone()
						self._rowTemplate.Visible = true
						self._templateSource = `Workspace Board '{boardModel.Name}'`
						self:_logTemplateDetails(self._rowTemplate, self._templateSource)
					end
				end
			else
				warn(`[LeaderboardViewBinder] ⚠️ Board '{boardModel.Name}' found, but no ScrollingFrame detected inside!`)
			end

			-- 2. Discover Bottom leaderboard part -> LIVEOrUPDATING TextLabel
			local statusLabel = self:_findStatusLabel(boardModel)
			if statusLabel then
				self._statusLabels[category] = statusLabel
				if not self._lastRefreshTimes[category] then
					self._lastRefreshTimes[category] = os.clock()
				end
			end
		end
	end
end

--[[
    Finds the LIVEOrUPDATING TextLabel inside Bottom leaderboard part of a Leaderboard Model.
]]
function LeaderboardViewBinder:_findStatusLabel(boardInstance: Instance): TextLabel?
	-- 1. Check inside Bottom leaderboard part specifically
	local bottomPart = boardInstance:FindFirstChild("Bottom leaderboard part", true)
	if bottomPart then
		local liveLabel = bottomPart:FindFirstChild("LIVEOrUPDATING", true) :: TextLabel?
		if liveLabel and liveLabel:IsA("TextLabel") then
			return liveLabel
		end

		local fallbackLabel = bottomPart:FindFirstChildWhichIsA("TextLabel", true)
		if fallbackLabel then
			return fallbackLabel
		end
	end

	-- 2. Check for any direct descendant named LIVEOrUPDATING
	local directLabel = boardInstance:FindFirstChild("LIVEOrUPDATING", true) :: TextLabel?
	if directLabel and directLabel:IsA("TextLabel") then
		return directLabel
	end

	return nil
end

--[[
    Runs a real-time ticker that displays:
    - LIVE for the first 45 seconds of the 60s cycle
    - UPDATING... for the last 15 seconds of the 60s cycle
    Preserves exact color, font, and styling configured in Studio.
]]
function LeaderboardViewBinder:_startStatusLoop(): ()
	task.spawn(function()
		while not self._isDestroyed do
			local now = os.clock()
			local refreshInterval = LeaderboardConfig.GLOBAL_REFRESH_INTERVAL or 60
			local liveDuration = 45 -- 45 seconds LIVE, remaining 15 seconds UPDATING...

			for category, label in pairs(self._statusLabels) do
				if label and label.Parent then
					local lastRefresh = self._lastRefreshTimes[category]
					if not lastRefresh then
						lastRefresh = now
						self._lastRefreshTimes[category] = now
					end

					local elapsed = now - lastRefresh
					local cycleTime = elapsed % refreshInterval

					if cycleTime < liveDuration then
						if label.Text ~= "LIVE" then
							label.Text = "LIVE"
						end
					else
						if label.Text ~= "UPDATING..." then
							label.Text = "UPDATING..."
						end
					end
				end
			end

			task.wait(0.5)
		end
	end)
end

--[[
    Finds the primary ScrollingFrame inside a Leaderboard Model/Part SurfaceGui.
]]
function LeaderboardViewBinder:_findScrollingFrame(boardInstance: Instance): ScrollingFrame?
	-- 1. Look for ScrollingFrame in SurfaceGui
	local sf = boardInstance:FindFirstChildWhichIsA("ScrollingFrame", true)
	if sf then
		return sf
	end

	-- 2. Look for SurfaceGui specifically
	local surfaceGui = boardInstance:FindFirstChildWhichIsA("SurfaceGui", true)
	if surfaceGui then
		local innerSf = surfaceGui:FindFirstChildWhichIsA("ScrollingFrame", true)
		if innerSf then
			return innerSf
		end
	end

	return nil
end

--[[
    Calculates responsive row height and padding dynamically based on ScrollingFrame viewport height.
    Target: ~7 rows visible per viewport on any resolution/device.
]]
function LeaderboardViewBinder:_calculateRowDimensions(sf: ScrollingFrame): (number, number)
	local vpHeight = sf.AbsoluteSize.Y
	if vpHeight <= 50 then
		-- Fallback default for 500px standard board viewport
		return 68, 10
	end

	local rowHeight = math.clamp(math.round(vpHeight / 7.2), 36, 140)
	local padding = math.clamp(math.round(vpHeight / 50), 6, 20)
	return rowHeight, padding
end

--[[
    Configures ScrollingFrame CanvasSize and UIListLayout padding between rows.
    Enforces AutomaticCanvasSize on Y and layout ordering.
]]
function LeaderboardViewBinder:_adjustCanvasSize(sf: ScrollingFrame, rowCount: number, template: GuiObject?, dynamicPadding: number?): ()
	local padVal = dynamicPadding or 10

	local layout = sf:FindFirstChildWhichIsA("UIListLayout")
	if not layout then
		layout = Instance.new("UIListLayout")
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout.Padding = UDim.new(0, padVal)
		layout.Parent = sf
	else
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout.Padding = UDim.new(0, padVal)
	end

	-- Top & Bottom padding inside ScrollingFrame so first and last rows have breathing room
	local padding = sf:FindFirstChildWhichIsA("UIPadding")
	if not padding then
		padding = Instance.new("UIPadding")
		padding.PaddingTop = UDim.new(0, math.max(4, math.round(padVal * 0.6)))
		padding.PaddingBottom = UDim.new(0, padVal)
		padding.PaddingLeft = UDim.new(0, 0)
		padding.PaddingRight = UDim.new(0, 0)
		padding.Parent = sf
	else
		padding.PaddingTop = UDim.new(0, math.max(4, math.round(padVal * 0.6)))
		padding.PaddingBottom = UDim.new(0, padVal)
	end

	-- Enforce AutomaticCanvasSize = Y so ScrollingFrame dynamically expands canvas height based on children
	sf.AutomaticCanvasSize = Enum.AutomaticSize.Y
	sf.CanvasSize = UDim2.new(0, 0, 0, 0)
end

--[[
    Renders Top 100 rows into the specified category's ScrollingFrame.
]]
function LeaderboardViewBinder:_renderBoard(category: string, entries: { LeaderboardEntry }): ()
	-- Reset cycle timer for this category when refreshed data arrives
	self._lastRefreshTimes[category] = os.clock()

	local scrollingFrame = self._scrollingFrames[category]
	if not scrollingFrame or not scrollingFrame.Parent then
		self:_discoverLeaderboards()
		scrollingFrame = self._scrollingFrames[category]
	end

	if not scrollingFrame then
		warn(`[LeaderboardViewBinder] ⚠️ Cannot render '{category}': ScrollingFrame is nil or missing!`)
		return
	end

	-- Retrieve or capture row template BEFORE deleting children
	local template, source = self:_getRowTemplate(scrollingFrame)
	print(`[LeaderboardViewBinder] 🎨 Rendering board '{category}' with {#entries} entries. Row template source: [{source}]`)

	-- 1. Clean up older entries (preserving UIListLayout, UICorner, UIPadding, UIAspectRatioConstraint)
	local removedCount = 0
	for _, child in ipairs(scrollingFrame:GetChildren()) do
		if child:IsA("GuiObject") and not child:IsA("UIConstraint") and not child:IsA("UIPadding") and not child:IsA("UICorner") and not child:IsA("UIGradient") then
			if child.Name:match("^Row_") or child.Name:match("Leaderboard") or child:FindFirstChild("RankNumber") or child:FindFirstChild("NameOfPlayer") then
				child:Destroy()
				removedCount += 1
			end
		end
	end

	-- 2. Populate up to top 100 entries
	local maxCount = math.min(#entries, 100)

	-- Dynamically calculate responsive dimensions
	local rowHeight, padding = self:_calculateRowDimensions(scrollingFrame)

	-- Adjust CanvasSize appropriately so rows expand dynamically
	self:_adjustCanvasSize(scrollingFrame, maxCount, template, padding)

	print(`[LeaderboardViewBinder] 📐 ScrollingFrame status: Size={tostring(scrollingFrame.Size)}, AbsoluteSize={tostring(scrollingFrame.AbsoluteSize)}, CanvasSize={tostring(scrollingFrame.CanvasSize)}, AutoCanvas={scrollingFrame.AutomaticCanvasSize.Name}, RowHeight={rowHeight}px, Padding={padding}px`)

	for i = 1, maxCount do
		local entry = entries[i]
		local row = self:_createRow(i, entry, template, rowHeight)
		row.Parent = scrollingFrame

		if i == 1 then
			print(`[LeaderboardViewBinder] 🥇 Row 1 created: Name={row.Name}, Size={tostring(row.Size)}, AbsoluteSize={tostring(row.AbsoluteSize)}, Text="{entry.DisplayName or entry.Username}"`)
		end
	end
end

--[[
    Creates and styles a single leaderboard row according to rank (Gold, Silver, Bronze, White).
    Preserves all native size, font, layout, and aspect ratio properties from the template.
]]
function LeaderboardViewBinder:_createRow(rankIndex: number, entry: LeaderboardEntry, template: GuiObject?, rowHeight: number?): GuiObject
	local targetHeight = rowHeight or 68
	local row: GuiObject

	if template then
		row = template:Clone()
	elseif self._rowTemplate then
		row = self._rowTemplate:Clone()
	else
		-- Fallback row frame only if no template exists anywhere
		warn(`[LeaderboardViewBinder] ⚠️ Fallback row frame generated for rank {rankIndex}!`)
		local fallbackFrame = Instance.new("Frame")
		fallbackFrame.Size = UDim2.new(0.96, 0, 0, targetHeight)
		fallbackFrame.BackgroundColor3 = Color3.fromRGB(30, 25, 20)
		fallbackFrame.BackgroundTransparency = 0.2

		local rLabel = Instance.new("TextLabel")
		rLabel.Name = "RankNumber"
		rLabel.Size = UDim2.new(0.20, 0, 1, 0)
		rLabel.BackgroundTransparency = 1
		rLabel.Font = Enum.Font.FredokaOne
		rLabel.TextScaled = true
		rLabel.Parent = fallbackFrame

		local nLabel = Instance.new("TextLabel")
		nLabel.Name = "NameOfPlayer"
		nLabel.Size = UDim2.new(0.50, 0, 1, 0)
		nLabel.Position = UDim2.new(0.20, 0, 0, 0)
		nLabel.BackgroundTransparency = 1
		nLabel.Font = Enum.Font.FredokaOne
		nLabel.TextScaled = true
		nLabel.Parent = fallbackFrame

		local dLabel = Instance.new("TextLabel")
		dLabel.Name = "Data"
		dLabel.Size = UDim2.new(0.30, 0, 1, 0)
		dLabel.Position = UDim2.new(0.70, 0, 0, 0)
		dLabel.BackgroundTransparency = 1
		dLabel.Font = Enum.Font.FredokaOne
		dLabel.TextScaled = true
		dLabel.Parent = fallbackFrame

		row = fallbackFrame
	end

	row.Name = string.format("Row_%03d", rankIndex)
	row.LayoutOrder = rankIndex -- CRITICAL: Strict LayoutOrder so ordering is always 100% accurate
	row.Visible = true

	-- CRITICAL SIZING FIX:
	-- Remove UIAspectRatioConstraint from row root to prevent Roblox AutomaticCanvasSize 0,0 collapse
	for _, child in ipairs(row:GetChildren()) do
		if child:IsA("UIAspectRatioConstraint") then
			child:Destroy()
		end
	end

	-- Explicit responsive dimensions matching the board viewport
	row.Size = UDim2.new(0.96, 0, 0, targetHeight)

	-- Determine Color Theme
	local textColor: Color3
	local strokeThickness: number

	if rankIndex == 1 then
		-- 1st Place: Vivid Yellow
		textColor = COLOR_RANK_1
		strokeThickness = 2.0
	elseif rankIndex == 2 then
		-- 2nd Place: Silverish Grey
		textColor = COLOR_RANK_2
		strokeThickness = 1.8
	elseif rankIndex == 3 then
		-- 3rd Place: Warm Goldenish
		textColor = COLOR_RANK_3
		strokeThickness = 2.0
	else
		-- 4th - 100th Place: White
		textColor = COLOR_RANK_REST
		strokeThickness = 1.2
	end

	-- 1. RankNumber (1st, 2nd, 3rd, 4th, etc.)
	local rankLabel = row:FindFirstChild("RankNumber", true) :: TextLabel?
	if rankLabel and rankLabel:IsA("TextLabel") then
		rankLabel.Text = getOrdinalRank(rankIndex)
		rankLabel.TextColor3 = textColor
		self:_applyStroke(rankLabel, COLOR_STROKE, strokeThickness)
	end

	-- 2. NameOfPlayer
	local nameLabel = row:FindFirstChild("NameOfPlayer", true) :: TextLabel?
	if nameLabel and nameLabel:IsA("TextLabel") then
		local displayName = entry.DisplayName
		local username = entry.Username
		local nameText = if displayName and displayName ~= "" then displayName else (username or "Player")
		nameLabel.Text = nameText
		nameLabel.TextColor3 = textColor
		self:_applyStroke(nameLabel, COLOR_STROKE, strokeThickness)
	end

	-- 3. Data (Score)
	local dataLabel = row:FindFirstChild("Data", true) :: TextLabel?
	if dataLabel and dataLabel:IsA("TextLabel") then
		local formattedVal = entry.FormattedValue or FormatUtil.formatNumber(entry.Value or 0)
		dataLabel.Text = formattedVal
		dataLabel.TextColor3 = textColor
		self:_applyStroke(dataLabel, COLOR_STROKE, strokeThickness)
	end

	-- 4. Avatar Thumbnail (if row contains an ImageLabel for avatar icon)
	local avatarImg = row:FindFirstChild("AvatarImage", true)
		or row:FindFirstChild("Avatar", true)
		or row:FindFirstChild("PlayerIcon", true)
		or row:FindFirstChild("ImageLabel", true) :: ImageLabel?
	if avatarImg and avatarImg:IsA("ImageLabel") and entry.UserId and entry.UserId > 0 then
		avatarImg.Image = `rbxthumb://type=AvatarHeadShot&id={entry.UserId}&w=100&h=100`
	end

	return row
end

--[[
    Helper to apply or update a UIStroke for text readability.
]]
function LeaderboardViewBinder:_applyStroke(label: TextLabel, color: Color3, thickness: number): ()
	local stroke = label:FindFirstChildOfClass("UIStroke")
	if not stroke then
		stroke = Instance.new("UIStroke")
		stroke.Parent = label
	end
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.Transparency = 0
end

--[[
    Refreshes all boards with currently cached data from LeaderboardController.
]]
function LeaderboardViewBinder:_refreshFromCache(): ()
	if not self._leaderboardController then
		return
	end

	local allData = self._leaderboardController:GetAllLeaderboards()
	if typeof(allData) == "table" then
		for cat, data in pairs(allData) do
			if typeof(data) == "table" and data.Entries then
				self:_renderBoard(cat, data.Entries)
			end
		end
	end
end

function LeaderboardViewBinder:Destroy(): ()
	self._isDestroyed = true
	for _, conn in ipairs(self._connections) do
		conn:Disconnect()
	end
	table.clear(self._connections)
	if self._rowTemplate then
		self._rowTemplate:Destroy()
	end
end

return LeaderboardViewBinder
