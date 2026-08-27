# Luau Conventions

## File header

Every new file starts with:

```lua
--!strict
```

Use `--!strict` by default. Only drop to `--!nonstrict` for a file that
genuinely can't be typed yet (e.g. wrapping an untyped third-party module),
and note why in a comment.

## Naming

| Thing                          | Convention        | Example                          |
|---------------------------------|--------------------|-----------------------------------|
| ModuleScript / Service / Controller | `PascalCase`   | `CurrencyService`, `HotbarController` |
| Script / LocalScript file        | `PascalCase.server.luau` / `.client.luau` | `Main.server.luau` |
| Variables, function params       | `camelCase`        | `playerData`, `itemId`            |
| Functions / methods               | `camelCase`        | `applyDamage()`, `getProfile()`   |
| Constants                        | `SCREAMING_SNAKE_CASE` inside a `Constants` module | `MAX_STACK_SIZE` |
| Types                             | `PascalCase`, often suffixed clearly | `type PlayerData`, `type ItemId` |
| Private/internal fields on a module | prefix `_` | `self._connections` |
| Booleans                          | prefixed `is`/`has`/`can`/`should` | `isAlive`, `canAfford` |
| Instances found via `WaitForChild`/attributes | match the actual instance name | — |

Never abbreviate ambiguously (`plr` is fine and common; `pd` for
`playerData` is not). Match whichever convention already exists in the
codebase if there's a conflict with a rule above — consistency with the
existing project beats a style guide.

## Module shape

Every Service/Controller/utility module follows this shape:

```lua
--!strict
--[[
    CurrencyService
    Owns player currency balances: reads, writes, and persistence hooks.
    Server-only. Never trust client-reported balances.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerScriptService = game:GetService("ServerScriptService")

local Types = require(ReplicatedStorage.Shared.Types.PlayerTypes)
local Network = require(ReplicatedStorage.Shared.Network)

type PlayerData = Types.PlayerData

local CurrencyService = {}
CurrencyService.__index = CurrencyService

function CurrencyService.new()
	local self = setmetatable({}, CurrencyService)
	self._connections = {} :: { RBXScriptConnection }
	return self
end

function CurrencyService:Init(): ()
	-- wire up Remote listeners, register with other services here
end

function CurrencyService:Start(): ()
	-- begin any runtime behavior (loops, timers) here — not in Init
end

function CurrencyService:AddCurrency(player: Player, amount: number): boolean
	if amount <= 0 then
		return false
	end
	-- ... validated mutation here
	return true
end

function CurrencyService:Destroy(): ()
	for _, connection in self._connections do
		connection:Disconnect()
	end
	table.clear(self._connections)
end

return CurrencyService
```

Key rules embedded above:

- **Doc comment block** at the top of every module: what it owns, what it
  explicitly does *not* trust.
- **`Init()` vs `Start()`** are separate: `Init` wires dependencies/remotes
  synchronously with no side effects that depend on other services being
  ready; `Start` runs after all services are initialized. This avoids
  order-of-require bugs.
- **`Destroy()`** on anything that holds connections, even server Services
  that in practice never get destroyed — it documents ownership and makes
  the module testable/reusable.
- Return the module table itself (`return CurrencyService`), not an
  already-constructed singleton, unless the module is genuinely a pure
  stateless utility (then just return a plain table of functions).

## Types

Define shared types once in `ReplicatedStorage/Shared/Types/`, export them,
and `require` + destructure via `type X = Types.X` at the top of consuming
modules. Example:

```lua
-- Shared/Types/PlayerTypes.luau
--!strict
export type PlayerData = {
	userId: number,
	currency: number,
	inventory: { ItemId },
	joinedAt: number,
}

export type ItemId = string

return {}
```

Type every public function signature, including return type, even when it's
`(): ()`. Avoid `any`; if a boundary genuinely can't be typed (raw
`RemoteEvent` payloads before validation), type it as `unknown` and narrow
it explicitly rather than casting to `any`.

## Formatting & linting

- **StyLua** for formatting — run on save. Starter `stylua.toml`:

  ```toml
  column_width = 100
  line_endings = "Unix"
  indent_type = "Tabs"
  quote_style = "AutoPreferDouble"
  call_parentheses = "Always"
  ```

- **Selene** for linting — starter `selene.toml`:

  ```toml
  std = "roblox"

  [lints]
  global_usage = "deny"
  incorrect_standard_library_use = "deny"
  deprecated = "deny"
  ```

  Fetch the current Roblox standard library definitions with
  `selene update-roblox-std` (or the pinned version the project already
  uses) rather than assuming an old one is current.

## Banned patterns

- `wait()`, `spawn()`, `delay()` → use `task.wait`, `task.spawn`,
  `task.delay`.
- `Instance:remove()` → use `Instance:Destroy()`.
- Loose global variables (`_G`, undeclared globals) — `global_usage = deny`
  in Selene should catch these; fix, don't suppress.
- String-keyed "magic" remote names scattered across files — define them
  once as constants in the `Network` module (see `networking.md`).
- Deeply nested `if/else` for item/ability dispatch — prefer data-driven
  tables keyed by id, looked up and dispatched.
