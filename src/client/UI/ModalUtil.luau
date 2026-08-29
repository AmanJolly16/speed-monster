--!strict
--[[
    ModalUtil.luau
    Centralized modal window manager.
    Ensures only one modal is open at a time, providing smooth tweened
    fade-in/fade-out and position transitions.
]]

local TweenService = game:GetService("TweenService")

local TWEEN_TIME = 0.25
local EASE_STYLE = Enum.EasingStyle.Quad
local EASE_DIRECTION_OUT = Enum.EasingDirection.Out
local EASE_DIRECTION_IN = Enum.EasingDirection.In

local ModalUtil = {}
local activeModal: GuiObject? = nil
local originalPositions: { [GuiObject]: UDim2 } = {}

--[[
    Smoothly opens a target modal and automatically closes any currently active modal.
]]
function ModalUtil.open(modal: GuiObject): ()
	if activeModal == modal and modal.Visible then
		return
	end

	-- Ensure parent ScreenGui is enabled if applicable
	local screenGui = modal:FindFirstAncestorOfClass("ScreenGui")
	if screenGui then
		screenGui.Enabled = true
	end

	-- Close currently active modal if different
	if activeModal and activeModal ~= modal then
		ModalUtil.close(activeModal)
	end

	activeModal = modal

	-- Cache original position
	if not originalPositions[modal] then
		originalPositions[modal] = modal.Position
	end
	local origPos = originalPositions[modal]

	modal.Visible = true
	modal.Position = UDim2.new(
		origPos.X.Scale,
		origPos.X.Offset,
		origPos.Y.Scale + 0.04,
		origPos.Y.Offset
	)

	TweenService:Create(modal, TweenInfo.new(TWEEN_TIME, EASE_STYLE, EASE_DIRECTION_OUT), {
		Position = origPos,
	}):Play()
end

--[[
    Smoothly closes the specified modal (or current active modal).
]]
function ModalUtil.close(modal: GuiObject?): ()
	local target = modal or activeModal
	if not target then
		return
	end

	if activeModal == target then
		activeModal = nil
	end

	local origPos = originalPositions[target] or target.Position
	local targetPos = UDim2.new(
		origPos.X.Scale,
		origPos.X.Offset,
		origPos.Y.Scale + 0.04,
		origPos.Y.Offset
	)

	local tween = TweenService:Create(target, TweenInfo.new(TWEEN_TIME * 0.7, EASE_STYLE, EASE_DIRECTION_IN), {
		Position = targetPos,
	})

	tween:Play()
	tween.Completed:Once(function()
		target.Visible = false
		target.Position = origPos
	end)
end

--[[
    Toggles the open/close state of a modal.
]]
function ModalUtil.toggle(modal: GuiObject): ()
	if activeModal == modal and modal.Visible then
		ModalUtil.close(modal)
	else
		ModalUtil.open(modal)
	end
end

--[[
    Gets the currently active modal, if any.
]]
function ModalUtil.getActiveModal(): GuiObject?
	return activeModal
end

return ModalUtil
