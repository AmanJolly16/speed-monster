# Component Library

Shared, reusable builder functions implementing `visual-style.md` and
`responsive-scaling.md` so every screen is visually consistent and every
element is responsive by construction. Place this module at
`src/client/UI/Components/UIKit.luau` (or wherever the project's UI code
already lives) and build screens on top of it rather than writing raw
`Instance.new` + manual styling per screen.

```lua
--!strict
-- src/client/UI/Components/UIKit.luau
local UIKit = {}

export type ColorRole = "Primary" | "Secondary" | "Neutral" | "Gem" | "Coin" | "Rare"

local PALETTE: { [ColorRole]: Color3 } = {
	Primary = Color3.fromRGB(70, 200, 90),
	Secondary = Color3.fromRGB(235, 90, 90),
	Neutral = Color3.fromRGB(235, 240, 250),
	Gem = Color3.fromRGB(80, 170, 240),
	Coin = Color3.fromRGB(250, 200, 60),
	Rare = Color3.fromRGB(230, 90, 230),
}

local OUTLINE_COLOR = Color3.fromRGB(20, 20, 30)

function UIKit.color(role: ColorRole): Color3
	return PALETTE[role]
end

local function darken(color: Color3, amount: number): Color3
	local h, s, v = color:ToHSV()
	return Color3.fromHSV(h, s, math.clamp(v - amount, 0, 1))
end
UIKit.darken = darken

-- Adds a UICorner. radius in scale (0-1) for pill/circle, or pixels via UDim.new(0, px).
function UIKit.applyCorner(instance: GuiObject, radiusOffset: number?): UICorner
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, radiusOffset or 16)
	corner.Parent = instance
	return corner
end

function UIKit.applyStroke(instance: GuiObject, thickness: number?): UIStroke
	local stroke = Instance.new("UIStroke")
	stroke.Color = OUTLINE_COLOR
	stroke.Thickness = thickness or 2
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	stroke.LineJoinMode = Enum.LineJoinMode.Round
	stroke.Parent = instance
	return stroke
end

function UIKit.applyGlossGradient(instance: GuiObject): UIGradient
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(180, 180, 180)),
	})
	gradient.Rotation = 90
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 0.55),
	})
	gradient.Parent = instance
	return gradient
end

function UIKit.addDropShadow(target: GuiObject, sizeBoost: number?): ImageLabel
	local shadow = Instance.new("ImageLabel")
	shadow.Name = "DropShadow"
	shadow.BackgroundTransparency = 1
	shadow.Image = "rbxassetid://6014261993"
	shadow.ImageColor3 = Color3.new(0, 0, 0)
	shadow.ImageTransparency = 0.6
	shadow.ScaleType = Enum.ScaleType.Slice
	shadow.SliceCenter = Rect.new(49, 49, 450, 450)
	shadow.AnchorPoint = Vector2.new(0.5, 0.5)
	shadow.Position = UDim2.fromScale(0.5, 0.55)
	shadow.Size = UDim2.fromScale(1 + (sizeBoost or 0.1), 1 + (sizeBoost or 0.1) + 0.03)
	shadow.ZIndex = target.ZIndex - 1
	shadow.Parent = target.Parent
	return shadow
end

-- A rounded card/panel with a drop shadow, ready to hold content.
function UIKit.createCard(props: {
	Name: string?,
	Size: UDim2,
	Position: UDim2?,
	AnchorPoint: Vector2?,
	FillColor: Color3?,
	Parent: Instance?,
}): Frame
	local card = Instance.new("Frame")
	card.Name = props.Name or "Card"
	card.Size = props.Size
	card.Position = props.Position or UDim2.fromScale(0.5, 0.5)
	card.AnchorPoint = props.AnchorPoint or Vector2.new(0.5, 0.5)
	card.BackgroundColor3 = props.FillColor or PALETTE.Neutral
	card.BorderSizePixel = 0

	UIKit.applyCorner(card, 20)
	UIKit.applyStroke(card, 3)
	UIKit.addDropShadow(card)

	if props.Parent then
		card.Parent = props.Parent
	end

	return card
end

-- A colorful gradient button with outline, outlined bold label, and press feedback.
function UIKit.createButton(props: {
	Name: string?,
	Text: string,
	Size: UDim2,
	Position: UDim2?,
	AnchorPoint: Vector2?,
	ColorRole: ColorRole?,
	Parent: Instance?,
	OnActivated: (() -> ())?,
}): TextButton
	local baseColor = PALETTE[props.ColorRole or "Primary"]

	local button = Instance.new("TextButton")
	button.Name = props.Name or "Button"
	button.Size = props.Size
	button.Position = props.Position or UDim2.fromScale(0.5, 0.5)
	button.AnchorPoint = props.AnchorPoint or Vector2.new(0.5, 0.5)
	button.BackgroundColor3 = baseColor
	button.AutoButtonColor = false
	button.BorderSizePixel = 0
	button.Text = props.Text
	button.Font = Enum.Font.FredokaOne
	button.TextColor3 = Color3.new(1, 1, 1)
	button.TextScaled = true

	local textSizeConstraint = Instance.new("UITextSizeConstraint")
	textSizeConstraint.MaxTextSize = 28
	textSizeConstraint.MinTextSize = 14
	textSizeConstraint.Parent = button

	UIKit.applyCorner(button, 14)
	local stroke = UIKit.applyStroke(button, 3)
	UIKit.applyGlossGradient(button)

	local textStroke = Instance.new("UIStroke")
	textStroke.Color = OUTLINE_COLOR
	textStroke.Thickness = 1.5
	textStroke.LineJoinMode = Enum.LineJoinMode.Round
	textStroke.Parent = button

	local scale = Instance.new("UIScale")
	scale.Parent = button

	button.MouseButton1Down:Connect(function()
		button.BackgroundColor3 = darken(baseColor, 0.15)
		scale.Scale = 0.96
	end)

	local function reset()
		button.BackgroundColor3 = baseColor
		scale.Scale = 1
	end
	button.MouseButton1Up:Connect(reset)
	button.MouseLeave:Connect(reset)

	if props.OnActivated then
		button.Activated:Connect(props.OnActivated)
	end

	if props.Parent then
		button.Parent = props.Parent
	end

	return button
end

-- Bold outlined label for titles/big numbers, with a cheap drop-shadow duplicate.
function UIKit.createOutlinedLabel(props: {
	Name: string?,
	Text: string,
	Size: UDim2,
	Position: UDim2?,
	AnchorPoint: Vector2?,
	TextColor: Color3?,
	Parent: Instance?,
}): TextLabel
	local shadowLabel = Instance.new("TextLabel")
	shadowLabel.Name = "TextShadow"
	shadowLabel.BackgroundTransparency = 1
	shadowLabel.Size = props.Size
	shadowLabel.Position = (props.Position or UDim2.fromScale(0.5, 0.5)) + UDim2.fromOffset(2, 3)
	shadowLabel.AnchorPoint = props.AnchorPoint or Vector2.new(0.5, 0.5)
	shadowLabel.Text = props.Text
	shadowLabel.Font = Enum.Font.FredokaOne
	shadowLabel.TextScaled = true
	shadowLabel.TextColor3 = Color3.new(0, 0, 0)
	shadowLabel.TextTransparency = 0.5
	shadowLabel.ZIndex = 1

	local label = Instance.new("TextLabel")
	label.Name = props.Name or "Label"
	label.BackgroundTransparency = 1
	label.Size = props.Size
	label.Position = props.Position or UDim2.fromScale(0.5, 0.5)
	label.AnchorPoint = props.AnchorPoint or Vector2.new(0.5, 0.5)
	label.Text = props.Text
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = props.TextColor or Color3.new(1, 1, 1)
	label.ZIndex = 2
	UIKit.applyStroke(label, 2)

	if props.Parent then
		shadowLabel.Parent = props.Parent
		label.Parent = props.Parent
	end

	return label
end

return UIKit
```

## Using it to build a screen

```lua
--!strict
-- src/client/UI/Screens/SpinWheelScreen.luau
local UIKit = require(script.Parent.Parent.Components.UIKit)

local function build(screenGui: ScreenGui)
	local card = UIKit.createCard({
		Name = "SpinWheelCard",
		Size = UDim2.fromScale(0.85, 0.6),
		Parent = screenGui,
	})

	local aspectRatio = Instance.new("UIAspectRatioConstraint")
	aspectRatio.AspectRatio = 0.85
	aspectRatio.Parent = card

	local sizeConstraint = Instance.new("UISizeConstraint")
	sizeConstraint.MinSize = Vector2.new(300, 350)
	sizeConstraint.MaxSize = Vector2.new(560, 660)
	sizeConstraint.Parent = card

	UIKit.createOutlinedLabel({
		Name = "Title",
		Text = "FORTUNE WHEEL",
		Size = UDim2.fromScale(0.9, 0.12),
		Position = UDim2.fromScale(0.5, 0.08),
		Parent = card,
	})

	UIKit.createButton({
		Name = "SpinButton",
		Text = "SPIN",
		Size = UDim2.fromScale(0.5, 0.12),
		Position = UDim2.fromScale(0.5, 0.88),
		ColorRole = "Primary",
		Parent = card,
		OnActivated = function()
			-- fire the spin request through the project's Network module
		end,
	})

	return card
end

return { build = build }
```

Notice: no `Offset` sizing except stroke thickness (handled inside
`UIKit`), an `AnchorPoint`-centered card, an aspect ratio lock so the wheel
card doesn't distort, a `UISizeConstraint` so it isn't microscopic on a
small phone or enormous on an ultrawide monitor, and every visual element
(card, button, title) coming from the shared style-compliant builders
instead of one-off `Instance.new` + manual property setting.

## Extending the kit

Add new builder functions here (e.g. `createBadge`, `createProgressBar`,
`createModalBackdrop`) as new screens need them, following the same
pattern: accept a `props` table, apply corner/stroke/gradient/shadow per
`visual-style.md`, return the created instance. Don't duplicate this
styling logic inline inside individual screen files.
