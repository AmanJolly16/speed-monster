# Visual Style Guide

This defines the "polished mobile-game UI" look this skill targets, as a
concrete alternative to a flat dark-panel-plus-border default.

## What separates polished from flat

Looking at the two reference styles side by side:

- **Flat/placeholder style:** one dark background color for the whole
  popup, a single flat-color thin border, plain system font with no
  outline or shadow, muted low-saturation accent colors, no gradients, no
  depth cues. Buttons look the same pressed or not.
- **Polished style:** each element (wheel segment, button, badge) gets its
  own saturated color rather than sharing one dark background, text is
  bold and chunky with a black outline plus a subtle drop shadow so it
  reads clearly over any background, buttons and badges have a glossy
  top-to-bottom gradient suggesting a light source, panels sit on soft
  drop shadows that separate them from the game world behind them, and
  buttons visually compress or darken when pressed.

Every component in `component-library.md` implements the polished side of
this list. Don't fall back to the flat style even if it's faster to build.

## Color palette

Use saturated, high-contrast colors per semantic role rather than one
neutral palette for everything. Suggested starting palette (adjust hue to
match the game's theme, keep the saturation/contrast approach):

| Role                | Fill color        | Notes |
|---------------------|--------------------|-------|
| Primary action (Spin/Confirm/Buy) | `Color3.fromRGB(70, 200, 90)` (green) | gradient lighter on top |
| Secondary action (Cancel/Close)   | `Color3.fromRGB(235, 90, 90)` (red)   | same gradient treatment |
| Currency: gems/gems-like          | `Color3.fromRGB(80, 170, 240)` (blue) | pair with a gem icon |
| Currency: soft currency/coins     | `Color3.fromRGB(250, 200, 60)` (gold) | pair with a coin icon |
| Rare/legendary highlight          | `Color3.fromRGB(230, 90, 230)` (magenta/pink) or gold | reserve for rare rewards only, so it stands out |
| Neutral panel background          | `Color3.fromRGB(255, 255, 255)` at high transparency, or a soft off-white/blue-gray `Color3.fromRGB(235, 240, 250)` | avoid pure black panels |
| Outline (on text and shapes)      | `Color3.fromRGB(20, 20, 30)` (near-black) | consistent across every element |

Reserve pure black/near-black for outlines and shadows only — not for
large panel backgrounds. A white or soft pastel panel with colorful
accent elements reads as more polished than an all-dark panel in this
style.

## Corners

`UICorner` on every panel, card, button, and badge. Larger radius reads as
friendlier/more casual (mobile-game style), smaller radius reads as more
serious/utilitarian — default to generous rounding unless the game's tone
calls for something sharper:

```lua
local corner = Instance.new("UICorner")
corner.CornerRadius = UDim.new(0, 16) -- or UDim.new(0.5, 0) for a full pill/circle
corner.Parent = frame
```

## Outlines (UIStroke)

Apply to both shapes and text:

```lua
local stroke = Instance.new("UIStroke")
stroke.Color = Color3.fromRGB(20, 20, 30)
stroke.Thickness = 2
stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
stroke.Parent = frame -- or a TextLabel/TextButton
```

For text specifically, set `LineJoinMode = Enum.LineJoinMode.Round` on the
`UIStroke` so the outline follows rounded letterforms cleanly instead of
producing sharp spikes at corners.

## Gradients (glossy/3D feel)

A subtle top-light gradient on buttons and colored badges is what makes
them look glossy/tappable instead of flat:

```lua
local gradient = Instance.new("UIGradient")
gradient.Color = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)), -- lighter at top
	ColorSequenceKeypoint.new(1, Color3.fromRGB(180, 180, 180)), -- darker at bottom
})
gradient.Rotation = 90
gradient.Transparency = NumberSequence.new({
	NumberSequenceKeypoint.new(0, 0.35), -- subtle — this tints, doesn't repaint
	NumberSequenceKeypoint.new(1, 0.55),
})
gradient.Parent = button
```

Keep the gradient subtle (high transparency values) — it should read as a
sheen over the base fill color, not a strong two-tone banner.

## Drop shadows

Every floating panel/card/popup needs a soft shadow behind it so it
visually separates from the 3D game world or background it's over.
Simplest reliable approach: a slightly-larger, blurred, semi-transparent
black `ImageLabel` (using Roblox's built-in rounded-blur shadow asset)
parented behind the panel, offset down-and-right slightly:

```lua
local shadow = Instance.new("ImageLabel")
shadow.Name = "DropShadow"
shadow.BackgroundTransparency = 1
shadow.Image = "rbxassetid://6014261993" -- soft round shadow (or another shadow asset from the game's asset set)
shadow.ImageColor3 = Color3.new(0, 0, 0)
shadow.ImageTransparency = 0.6
shadow.ScaleType = Enum.ScaleType.Slice
shadow.SliceCenter = Rect.new(49, 49, 450, 450)
shadow.AnchorPoint = Vector2.new(0.5, 0.5)
shadow.Position = UDim2.fromScale(0.5, 0.56) -- slightly lower than the panel's center
shadow.Size = UDim2.fromScale(1.08, 1.12)
shadow.ZIndex = 0 -- behind the panel it belongs to
shadow.Parent = panel.Parent
```

If the project already has a preferred shadow asset id, use that instead
for visual consistency — don't mix multiple different shadow images across
screens.

## Typography

- Prefer a rounded, bold display font for titles, buttons, and big numbers
  — e.g. `Enum.Font.FredokaOne`, `Enum.Font.GothamBlack`, or
  `Enum.Font.Bangers` (verify availability/desired look in Studio's font
  picker; fall back to `Enum.Font.GothamBold` if none of those fit the
  game's tone).
- Body/secondary text can use a plain readable font
  (`Enum.Font.Gotham`/`Enum.Font.GothamMedium`) without a stroke, as long
  as it has enough contrast against its background.
- Always pair bold display text with a `UIStroke` (see above) plus a
  cheap drop-shadow effect (a duplicate `TextLabel` behind the real one,
  offset by a couple pixels, colored near-black, lower `ZIndex`) for
  large titles and reward numbers — this is what makes text pop against
  busy or bright backgrounds.

## Buttons: pressed/hover feedback

A button that looks identical in every state feels unfinished. At minimum,
darken the fill slightly and shrink the gradient's highlight on press:

```lua
button.MouseButton1Down:Connect(function()
	button.BackgroundColor3 = darken(baseColor, 0.15)
	buttonScale.Scale = 0.96 -- slight squash via a UIScale on the button
end)

button.MouseButton1Up:Connect(function()
	button.BackgroundColor3 = baseColor
	buttonScale.Scale = 1
end)
```

(`darken` is a small helper — see `component-library.md`.)
