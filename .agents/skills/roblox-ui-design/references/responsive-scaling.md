# Responsive Scaling

Roblox UI runs on phones (tall, ~9:19.5), tablets (~4:3), and desktop
monitors (wide, 16:9 or wider) with wildly different pixel densities. The
techniques below are what makes one layout work correctly on all of them.

## 1. Scale, not Offset

Every `Size` and `Position` should use the `Scale` component, not `Offset`,
for anything that should be a proportion of its parent:

```lua
frame.Size = UDim2.fromScale(0.8, 0.5)      -- 80% width, 50% height of parent
frame.Position = UDim2.fromScale(0.5, 0.5)  -- combine with AnchorPoint below
```

`Offset` is only appropriate for:
- Stroke/border thickness (`UIStroke.Thickness`), which should stay a
  constant pixel width regardless of screen size.
- A `UISizeConstraint`'s min/max pixel bounds (see §4) — not the element's
  actual `Size`.

## 2. AnchorPoint instead of manual centering math

```lua
frame.AnchorPoint = Vector2.new(0.5, 0.5)
frame.Position = UDim2.fromScale(0.5, 0.5) -- true center, any screen size
```

Set `AnchorPoint` to match how the element should pin: `(0.5, 0.5)` for
centered popups, `(1, 0)` for a top-right badge, `(0, 1)` for a
bottom-left HUD element, etc. This replaces error-prone
`Position = UDim2.new(0.5, -width/2, 0.5, -height/2)` math entirely.

## 3. UIAspectRatioConstraint for anything that must not distort

Wheels, circular icons, square avatar frames, and square item slots must
keep their aspect ratio no matter how the parent stretches on a different
screen shape:

```lua
local aspectRatio = Instance.new("UIAspectRatioConstraint")
aspectRatio.AspectRatio = 1 -- 1:1 for circles/squares
aspectRatio.DominantAxis = Enum.DominantAxis.Width
aspectRatio.Parent = wheelFrame
```

Without this, a circular spin wheel sized with `Scale` alone will stretch
into an oval on a tall phone screen vs. a wide monitor.

## 4. UISizeConstraint for sane min/max bounds

Pure `Scale` sizing can make things absurdly tiny on a small phone or
absurdly huge on an ultrawide monitor. Clamp with pixel bounds on top of
scale sizing:

```lua
local sizeConstraint = Instance.new("UISizeConstraint")
sizeConstraint.MinSize = Vector2.new(280, 200)
sizeConstraint.MaxSize = Vector2.new(600, 500)
sizeConstraint.Parent = popupFrame
```

## 5. Safe area / top bar clearance

Roblox reserves screen space for its own top bar (chat, leaderboard icons,
etc.) and, on some devices, a notch/home-indicator safe area. Don't parent
critical UI so it can end up under either:

```lua
local GuiService = game:GetService("GuiService")

-- Get the current inset (updates on rotation/resize)
local topLeftInset, bottomRightInset = GuiService:GetGuiInset()
```

Prefer leaving `ScreenGui.IgnoreGuiInset` at its default (`false`) so
Roblox automatically keeps your top-anchored elements below the top bar,
rather than setting it `true` and hand-computing insets — only set it
`true` if you specifically need full-screen coverage (e.g. a full-screen
loading overlay), and in that case still keep interactive elements padded
away from the very top edge (roughly `0.06` scale of screen height is a
safe minimum top padding).

## 6. Responsive text

- Prefer `TextScaled = true` combined with a `UITextSizeConstraint` (set
  `MaxTextSize` so text doesn't become absurdly large on big screens) over
  a fixed `TextSize`.
- For multi-line body text where `TextScaled` can shrink text too far on
  long strings, use a fixed reasonable `TextSize` combined with
  `TextWrapped = true` and make sure the parent's height is `Scale`-based
  with enough room, rather than fighting `TextScaled` shrinkage.

```lua
label.TextScaled = true
local textConstraint = Instance.new("UITextSizeConstraint")
textConstraint.MaxTextSize = 36
textConstraint.MinTextSize = 12
textConstraint.Parent = label
```

## 7. Layout containers over manual positioning

For any list/grid of similar items (inventory slots, wheel prize legend,
shop items), use `UIListLayout` or `UIGridLayout` with `Scale`-based
`CellSize`/`CellPadding` instead of manually positioning each child —
manual positions don't adapt when the number of items changes or the
screen is resized:

```lua
local grid = Instance.new("UIGridLayout")
grid.CellSize = UDim2.fromScale(0.3, 0.3)
grid.CellPadding = UDim2.fromScale(0.02, 0.02)
grid.SortOrder = Enum.SortOrder.LayoutOrder
grid.Parent = shopItemsFrame
```

## 8. Optional: global UI scale for very small/large screens

For an extra layer of polish beyond per-element `Scale` sizing, some
games add one `UIScale` instance at the root of each screen and adjust its
`.Scale` factor based on the player's actual viewport size (slightly
shrinking everything on very small phones, slightly growing it on very
large monitors). Only add this if plain `Scale` sizing plus the
constraints above isn't giving good enough results after testing — it's
an extra layer of complexity, not a default requirement.

```lua
local uiScale = Instance.new("UIScale")
uiScale.Parent = screenRootFrame

local function updateScale()
	local viewportSize = workspace.CurrentCamera.ViewportSize
	local referenceHeight = 800 -- the height this design was built against
	uiScale.Scale = math.clamp(viewportSize.Y / referenceHeight, 0.75, 1.25)
end

workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
updateScale()
```

## Checklist before calling a screen "responsive"

- [ ] No `Offset` used for content sizing/positioning (only stroke
      thickness and constraint bounds).
- [ ] Root frame uses `AnchorPoint` + `Scale` position, not manual offsets.
- [ ] Anything that must stay circular/square has
      `UIAspectRatioConstraint`.
- [ ] A `UISizeConstraint` prevents absurdly tiny or huge results at
      screen extremes.
- [ ] Nothing critical sits under the mobile top bar.
- [ ] Tested in Studio's device emulator at a phone, tablet, and desktop
      aspect ratio — not just the default window.
