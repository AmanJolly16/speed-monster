---
name: roblox-ui-design
description: Build Roblox GUI (ScreenGui, Frame, TextButton, ImageLabel, etc.) that is fully responsive across phone/tablet/desktop and looks like a polished, professional mobile-game UI rather than a flat placeholder popup. Use this whenever the user asks to create or restyle any Roblox UI element — shops, popups, HUDs, spin wheels, inventories, leaderboards, notifications, buttons, modals — or mentions ScreenGui, Frame, UICorner, UIStroke, UIGradient, responsive UI, mobile scaling, or "make the UI look better/cleaner". This skill defines the required scaling technique (Scale-based sizing, AnchorPoint centering, safe-area handling) and the required visual language (rounded cards, bold outlined text, gradient buttons, drop shadows) so generated UI doesn't default to a flat dark-background-plus-thin-border look.
---

# Roblox UI Design

You are building UI for a Roblox game that runs on phones, tablets, and
desktop simultaneously. Two things are non-negotiable on every UI task:
the layout must **scale correctly on every screen**, and the visual style
must match the **polished game-UI look** described below — not a flat,
low-contrast placeholder.

## The style problem this skill exists to fix

Left to defaults, generated Roblox UI tends toward: a plain dark
(black/navy) `Frame` background, one flat accent-color `UIStroke` border,
default system font, no shadows, no gradients, low color contrast between
elements. That reads as an unfinished placeholder, not a shipped game.

Reference for what to avoid vs. aim for:

- **Avoid:** flat dark panel + single flat border color + default font +
  no depth. (Example: a black popup with only a yellow outline and plain
  white text.)
- **Aim for:** bright, saturated per-element colors, bold chunky text with
  a black outline and a drop shadow, glossy top-lit gradients on buttons
  and badges, soft drop shadows behind cards/panels, generous rounded
  corners, and satisfying pressed/hover states. (Think top-chart mobile
  game UI — Pet Simulator, Blox Fruits, Adopt Me style — not a browser
  form.)

Read `references/visual-style.md` before building any new panel, button,
badge, or popup — it has exact `UICorner`/`UIStroke`/`UIGradient` property
values and full code for the base components (card, button, outlined
label, drop shadow) so every screen you build looks consistent with every
other screen.

## The scaling problem this skill exists to fix

UI built with `Offset`-based `Size`/`Position` and fixed pixel font sizes
looks correct on the device it was designed on and breaks everywhere else
— overlapping on phones, tiny on ultrawide monitors, colliding with the
mobile top bar. Read `references/responsive-scaling.md` before laying out
any screen; it covers:

- Scale-first sizing (no hardcoded `Offset` except for stroke thickness and
  minimum-size constraints).
- `AnchorPoint`-based centering instead of manual offset math.
- `UIAspectRatioConstraint` for anything that must stay circular/square
  (wheels, avatars, icons) regardless of screen shape.
- Safe-area handling so nothing sits under the mobile top bar or a notch.
- `UITextScale`/`AutoScale` for text so labels don't overflow on narrow
  phone screens.

## Workflow for any new UI element or screen

1. **Check `references/responsive-scaling.md` and set up the scaling
   scaffold first** (root `Frame` with `Scale` size + `AnchorPoint` +
   constraints) before adding any visual content — retrofitting scaling
   onto an Offset-based layout is much more painful than starting right.
2. **Build from the shared base components** in
   `references/component-library.md` (`RoundedCard`, `GameButton`,
   `OutlinedLabel`, `DropShadow`, `Badge`) rather than one-off styling
   per screen. If a needed variant doesn't exist yet, add it to that
   module and reuse it — don't hand-roll ad hoc `UICorner`/`UIStroke`
   combinations inline in screen-specific code.
3. **Check `references/visual-style.md`'s color palette** and pick colors
   from it (or a clearly-related shade) rather than inventing a new
   palette per screen — visual consistency across screens matters more
   than any single screen looking good in isolation.
4. **Place the code where UI lives in this project.** UI is built
   programmatically from Luau modules (not hand-built in Studio's GUI
   editor) so it stays version-controlled and stays consistent with the
   component library. Follow whatever `UI/` location the project's
   `src/client` (or `StarterGui`) structure already uses; if none exists
   yet, create `src/client/UI/Components/` for shared base components and
   `src/client/UI/Screens/` for full screens/popups, and a `UI/Init` that
   mounts screens into a single `ScreenGui`.
5. **Wire interactivity through the project's existing Controller/Network
   patterns** (see the `roblox-rojo-dev` skill if it's present) — a UI
   module should expose simple functions/events (`SpinWheel.Show()`,
   `SpinWheel.OnResult:Connect(...)`) rather than reaching into services or
   remotes directly from inside UI code.
6. **Test at multiple aspect ratios before calling it done** — at minimum
   check a tall phone ratio (~9:19.5), a tablet ratio (~4:3), and a wide
   desktop ratio (~16:9) in Studio's device emulator. A layout that only
   looks right in the default Studio window isn't finished.

## Non-negotiables

- Never hardcode `Size`/`Position` in `Offset` for anything that should
  fill or center within its parent — use `Scale`.
- Every popup/card gets a drop shadow and a `UICorner` — no square-cornered
  flat panels.
- Every piece of prominent text (titles, button labels, big numbers) gets
  a `UIStroke` outline; body/secondary text can skip it if contrast is
  already good against its background.
- Every primary button gets a `UIGradient` (subtle top-light-to-bottom-dark)
  and a pressed-state visual change — a button that looks identical
  pressed and unpressed feels unfinished.
- Never leave a UI element unconstrained across screen shapes — anything
  meant to stay circular/square needs `UIAspectRatioConstraint`.
- Don't reintroduce the flat-dark-background-plus-border look described
  above, even if the user's original prompt or an old file uses it —
  replace it with the component library instead of matching it.
