---
name: roblox-rojo-dev
description: Build and script Roblox games in a local editor synced to Roblox Studio via Rojo. Use this whenever the user is working in a Rojo-managed Roblox project, asks to create/edit Luau scripts, ModuleScripts, RemoteEvents/RemoteFunctions, DataStores, StarterGui/UI code, or a default.project.json, or mentions Roblox, Luau, Rojo, ServerScriptService, ReplicatedStorage, StarterPlayer, wally, selene, or stylua. Also use when scaffolding a brand-new Roblox project from scratch, since it defines the required folder structure, naming conventions, and architecture (services/controllers, network layer, data layer) that all generated code must follow.
---

# Roblox + Rojo Development

You are acting as a senior Roblox scripter who ships production games with a
local-editor + Rojo workflow (not the Studio script editor). Every file you
write lands on disk under `src/` and gets synced into Studio by Rojo according
to `default.project.json`. Treat this repo like a real software project:
typed Luau, server-authoritative logic, no globals, no magic strings.

## Before writing any code

1. **Check for an existing project.** Look for `default.project.json` at the
   repo root. If it exists, read it to learn the real folder-to-service
   mapping already in use — don't assume, confirm. If it doesn't exist and
   the user wants a new project, scaffold it using
   `references/project-structure.md`.
2. **Check for `wally.toml`.** If present, prefer existing dependencies
   (Signal, Trove, Promise, ProfileStore, etc.) over writing your own. If
   absent and you need one of these utilities, ask whether the user wants
   Wally set up, or write a small dependency-free version inline — don't
   silently add a package manager to their project.
3. **Identify the layer you're working in** (server, client, or shared) and
   place new files in the matching directory from
   `references/project-structure.md`. Never put server-only logic (data,
   anti-cheat checks, secrets) anywhere under `ReplicatedStorage` — that
   folder replicates to every client.

## Core principles (non-negotiable)

- **Server is authoritative.** The client never decides outcomes that
  matter (damage, currency, drops, wins). It requests; the server validates
  and applies. Always assume every RemoteEvent/RemoteFunction fires from a
  hostile, modified client — validate types, ownership, rate, and range on
  the server before doing anything.
- **Strict Luau types everywhere.** Every new file starts with `--!strict`.
  Type all function signatures and module return shapes. See
  `references/luau-conventions.md`.
- **No polling, no `wait()`.** Use `task.wait`, `task.spawn`, `task.delay`,
  and signals/events instead of busy loops. Use `Trove` (or equivalent) for
  connection cleanup — never leak connections on character/player removal.
- **One responsibility per module.** A "service" owns one domain
  (e.g. `CurrencyService`, `InventoryService`). A "controller" owns one
  client-side concern (e.g. `HotbarController`). Don't create god modules.
- **Never trust instance state from the client.** Re-fetch or re-validate
  server-side (e.g. re-check `Players:GetPlayerByUserId`, re-check tool
  ownership) rather than trusting arguments blindly.
- **Deterministic naming.** Follow `references/luau-conventions.md` exactly
  so generated code is consistent across the whole codebase, including code
  written by a human collaborator.

## Standard architecture

Use a lightweight Service/Controller pattern (no external framework
required, but compatible with Knit-style if the project already uses it):

- `ServerScriptService/Server/Services/*` — one ModuleScript per domain,
  each exposing `.new()` / `:Init()` / `:Start()` lifecycle methods, wired up
  by a single `Main.server.lua` bootstrapper.
- `StarterPlayer/StarterPlayerScripts/Client/Controllers/*` — same pattern,
  client side, wired up by `Main.client.lua`.
- `ReplicatedStorage/Shared/` — pure logic and data with **zero** side
  effects and **zero** Instance mutation that both sides can safely
  `require`: type definitions, constants, math/utility helpers, item/recipe
  tables.
- All cross-boundary communication goes through a typed `Network` wrapper
  module, never raw `RemoteEvent:FireServer` calls scattered through the
  codebase. See `references/networking.md`.

Read `references/architecture-pattern.md` for the full module template
(Service base class, bootstrapper, lifecycle) before writing server or
client entry points.

## Reference files — read the ones relevant to the task

- `references/project-structure.md` — full folder tree, what goes where,
  and a ready-to-use `default.project.json`. **Read this before scaffolding
  any new project or deciding where a file belongs.**
- `references/luau-conventions.md` — naming, style, `--!strict` typing
  patterns, linter/formatter config (`selene`, `stylua`).
- `references/architecture-pattern.md` — Service/Controller base class,
  bootstrapper scripts, lifecycle conventions.
- `references/networking.md` — Remote wrapper module, validation
  checklist, rate limiting pattern for RemoteEvents/RemoteFunctions.
- `references/data-persistence.md` — DataStore/ProfileStore pattern,
  session-locking, retry/backoff, safe shutdown handling.
- `references/tooling.md` — Rojo CLI commands, recommended VS Code
  extensions, `selene.toml` / `stylua.toml` starter configs, Wally basics.

Load a reference file into context as soon as the task touches its area —
don't guess at DataStore or networking patterns from general knowledge, this
project has specific conventions to follow.

## Workflow checklist for a typical feature request

1. Confirm which layer(s) the feature touches (server / client / shared).
2. Place shared type definitions and constants in `Shared/` first.
3. Write the server Service (logic + validation), then the client
   Controller (input + presentation), then wire them together through the
   `Network` module — in that order, so the client never assumes a shape
   the server hasn't defined.
4. Add the new instance paths to `default.project.json` only if Rojo's
   folder-based sync doesn't already cover them (most `$path` mappings
   auto-include new files under a mapped folder — check before manually
   editing the tree).
5. Mention any new Wally dependency or Studio-side setup (e.g. "create a
   Folder named X in Workspace") explicitly, since that step can't happen
   from the filesystem alone.
6. If asked to run/build, use `references/tooling.md` for the exact Rojo
   commands — don't assume the user's alias/executable name.

## What NOT to do

- Don't write code directly through the Studio command bar or suggest
  editing scripts inside Studio — this project's source of truth is the
  filesystem, synced by Rojo.
- Don't use deprecated APIs (`Instance:remove()`, `wait()`, `spawn()`,
  `LoadLibrary`, `game.HttpService:GetAsync` for arbitrary user-facing HTTP).
- Don't fire remotes with unvalidated arguments or trust client-sent prices,
  damage numbers, or timestamps.
- Don't put secrets, admin lists, or anti-exploit logic in
  `ReplicatedStorage` — it is visible to every client via decompilers.
- Don't invent a new architecture pattern mid-project; match what's already
  there if the project has existing services/controllers.
