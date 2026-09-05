--!strict
--[[
    NotificationBadgeUtil.luau
    Centralized utility for discovering Studio-designed notification badges (!),
    managing their visibility state, and playing smooth left-to-right wiggle animations.
]]

local TweenService = game:GetService("TweenService")

local NotificationBadgeUtil = {}

local _originalPositions: { [GuiObject]: UDim2 } = {}
local _originalRotations: { [GuiObject]: number } = {}
local _activeBadges: { [GuiObject]: boolean } = {}
local _isGlobalLoopRunning = false
local _loggedBadges: { [string]: boolean } = {}

--[[
    Finds the user's custom notification badge / exclamation mark element inside or adjacent to a button.
]]
function NotificationBadgeUtil.findBadge(button: Instance?, buttonType: string?): GuiObject?
	if not button then
		return nil
	end

	local result: GuiObject? = nil
	local parent = button.Parent
	local btnName = button.Name

	-- 1. Direct match with exact Studio naming conventions (e.g. ExclamationMarkFortune, ExclamationMarkQuests)
	if parent then
		local exactCandidates = {
			`ExclamationMark{btnName}`,
			`Exclamation{btnName}`,
			`ExclamationMark{string.gsub(btnName, "Button", "")}`,
			`ExclamationMark{string.gsub(btnName, "OpenButton", "")}`,
			`Exclamation{string.gsub(btnName, "Button", "")}`,
			`Exclamation{string.gsub(btnName, "OpenButton", "")}`,
		}

		if buttonType then
			table.insert(exactCandidates, `ExclamationMark{buttonType}`)
			table.insert(exactCandidates, `Exclamation{buttonType}`)
			table.insert(exactCandidates, `ExclamationMark_{buttonType}`)
			table.insert(exactCandidates, `Notification_{buttonType}`)
		end

		for _, name in exactCandidates do
			local sibling = parent:FindFirstChild(name)
			if sibling and sibling:IsA("GuiObject") then
				result = sibling
				break
			end
		end
	end

	-- 2. Direct search by common names inside button descendants
	if not result then
		local nameCandidates = {
			"Exclamation", "ExclamationMark", "ExclamationPoint", "ExclamationIcon",
			"NotificationBadge", "Notification", "NotificationIcon", "Notif", "NotifBadge",
			"Badge", "Alert", "RedDot", "Dot", "Notice", "Mark", "Indicator", "Warn", "Warning",
			"Point", "Exclam", "!", "IconBadge", "AlertIcon", "AlertDot", "NotifDot"
		}

		for _, name in nameCandidates do
			local direct = button:FindFirstChild(name, true)
			if direct and direct:IsA("GuiObject") then
				result = direct
				break
			end
		end
	end

	-- 3. Search descendants for keywords in name or Text == "!"
	if not result then
		for _, desc in button:GetDescendants() do
			if desc:IsA("GuiObject") then
				local nameLower = string.lower(desc.Name)
				if
					string.find(nameLower, "exclamation")
					or string.find(nameLower, "notif")
					or string.find(nameLower, "badge")
					or string.find(nameLower, "alert")
					or string.find(nameLower, "indicator")
					or string.find(nameLower, "dot")
					or string.find(nameLower, "mark")
				then
					result = desc
					break
				end
				if desc:IsA("TextLabel") and (desc.Text == "!" or string.find(desc.Text, "!")) then
					if desc.Parent and desc.Parent:IsA("GuiObject") and desc.Parent ~= button then
						result = desc.Parent
					else
						result = desc
					end
					break
				end
			end
		end
	end

	-- 4. Check siblings in button.Parent for partial matches
	if not result and parent then
		local typeLower = string.lower(buttonType or btnName)
		for _, sibling in parent:GetChildren() do
			if sibling:IsA("GuiObject") and string.find(string.lower(sibling.Name), "exclamation") then
				if string.find(string.lower(sibling.Name), typeLower) then
					result = sibling
					break
				end
			end
		end
	end

	-- Diagnostic logging
	local logKey = `{btnName}_{buttonType or ""}`
	if not _loggedBadges[logKey] and result then
		_loggedBadges[logKey] = true
		print(`[NotificationBadgeUtil] Successfully linked '{btnName}' -> Badge: '{result:GetFullName()}'`)
	end

	return result
end

--[[
    Centralized animation runner: shakes ALL currently active notification badges together in lockstep unison.
]]
local function _runGlobalSynchronizedLoop(): ()
	if _isGlobalLoopRunning then
		return
	end
	_isGlobalLoopRunning = true

	task.spawn(function()
		local tweenInfo = TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
		local offset = 4

		while true do
			-- Check if any badges are currently active
			local hasActive = false
			for badge in pairs(_activeBadges) do
				if badge and badge.Parent and badge.Visible then
					hasActive = true
				else
					_activeBadges[badge] = nil
				end
			end

			if not hasActive then
				_isGlobalLoopRunning = false
				break
			end

			-- 3 synchronized left-right wiggle cycles across all active badges together
			for _ = 1, 3 do
				-- 1. Move Left + tilt on ALL active badges simultaneously
				for badge in pairs(_activeBadges) do
					if badge and badge.Parent and badge.Visible then
						local origPos = _originalPositions[badge] or badge.Position
						_originalPositions[badge] = origPos
						local origRot = _originalRotations[badge] or badge.Rotation
						_originalRotations[badge] = origRot

						TweenService:Create(badge, tweenInfo, {
							Position = UDim2.new(origPos.X.Scale, origPos.X.Offset - offset, origPos.Y.Scale, origPos.Y.Offset),
							Rotation = origRot - 8,
						}):Play()
					end
				end

				task.wait(0.09)

				-- 2. Move Right + tilt on ALL active badges simultaneously
				for badge in pairs(_activeBadges) do
					if badge and badge.Parent and badge.Visible then
						local origPos = _originalPositions[badge] or badge.Position
						local origRot = _originalRotations[badge] or badge.Rotation

						TweenService:Create(badge, tweenInfo, {
							Position = UDim2.new(origPos.X.Scale, origPos.X.Offset + offset, origPos.Y.Scale, origPos.Y.Offset),
							Rotation = origRot + 8,
						}):Play()
					end
				end

				task.wait(0.09)
			end

			-- Reset ALL active badges to rest center simultaneously
			for badge in pairs(_activeBadges) do
				if badge and badge.Parent then
					local origPos = _originalPositions[badge]
					local origRot = _originalRotations[badge]
					if origPos and origRot then
						TweenService:Create(badge, tweenInfo, {
							Position = origPos,
							Rotation = origRot,
						}):Play()
					end
				end
			end

			task.wait(0.09)

			-- 4.5 second interval before next synchronized burst
			task.wait(4.5)
		end
	end)
end

-- Backward compatible alias
function NotificationBadgeUtil.playWiggle(badge: GuiObject): ()
	if not badge then
		return
	end
	_activeBadges[badge] = true
	_runGlobalSynchronizedLoop()
end

--[[
    Updates the visibility of a badge and synchronizes its animation with all other active badges.
]]
function NotificationBadgeUtil.update(badge: GuiObject?, isVisible: boolean): ()
	if not badge then
		return
	end

	badge.Visible = isVisible

	if isVisible then
		if not _originalPositions[badge] then
			_originalPositions[badge] = badge.Position
		end
		if not _originalRotations[badge] then
			_originalRotations[badge] = badge.Rotation
		end
		_activeBadges[badge] = true
		_runGlobalSynchronizedLoop()
	else
		_activeBadges[badge] = nil
		local origPos = _originalPositions[badge]
		local origRot = _originalRotations[badge]
		if origPos then
			badge.Position = origPos
		end
		if origRot then
			badge.Rotation = origRot
		end
	end
end

return NotificationBadgeUtil
