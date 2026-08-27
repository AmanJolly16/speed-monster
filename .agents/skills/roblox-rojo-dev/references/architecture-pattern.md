# Architecture Pattern: Services & Controllers

A small, dependency-free lifecycle system. If the project already has Knit,
Sleitnick's Component library, or another framework installed, match that
instead of introducing this one — don't mix two competing frameworks.

## Lifecycle

1. `Main.server.lua` / `Main.client.lua` requires every Service/Controller
   module.
2. Calls `:Init()` on all of them (synchronous setup, remote wiring,
   registering with each other via a shared registry table — no game loops
   yet).
3. Calls `:Start()` on all of them (game loops, timers, connecting to
   `Heartbeat`/`RenderStepped`, anything that assumes every other
   service/controller already exists).

This two-phase boot avoids the classic bug where `ServiceA:Init()` tries to
call into `ServiceB` before `ServiceB` has been required/constructed.

## Server bootstrapper

```lua
-- ServerScriptService/Server/Main.server.luau
--!strict
local ServerScriptService = game:GetService("ServerScriptService")

local Services = ServerScriptService.Server.Services

local serviceModules = {
	require(Services.CurrencyService),
	require(Services.InventoryService),
	require(Services.CombatService),
}

local runningServices = {}

for _, ServiceModule in serviceModules do
	table.insert(runningServices, ServiceModule.new())
end

for _, service in runningServices do
	service:Init()
end

for _, service in runningServices do
	service:Start()
end

print(`[Server] {#runningServices} services started`)
```

## Client bootstrapper

Same shape, under `StarterPlayerScripts/Client/Main.client.luau`, requiring
from `Controllers/` instead of `Services/`.

## Registry pattern for cross-service calls

Don't `require` one Service directly from another if it creates a require
cycle risk; instead pass a small registry into `Init`:

```lua
type ServiceRegistry = { [string]: any }

function CombatService:Init(registry: ServiceRegistry): ()
	self._currency = registry.CurrencyService :: CurrencyServiceType
end
```

For most small/medium projects direct `require` between
Server-side-only modules is fine and simpler — only reach for the registry
pattern once you actually hit a require cycle or a testing pain point.
Don't add indirection preemptively.

## Component pattern (CollectionService)

For per-instance behavior (a pickup, a hazard, an NPC), prefer a
CollectionService-tagged component over a loose script parented into every
instance:

```lua
--!strict
local CollectionService = game:GetService("CollectionService")

local TAG = "Pickup"

local Pickup = {}
Pickup.__index = Pickup

function Pickup.new(instance: Instance)
	local self = setmetatable({}, Pickup)
	self._instance = instance
	self._connections = {} :: { RBXScriptConnection }
	self:_setup()
	return self
end

function Pickup:_setup(): ()
	-- connect Touched, etc.
end

function Pickup:Destroy(): ()
	for _, c in self._connections do
		c:Disconnect()
	end
end

local active: { [Instance]: typeof(Pickup.new(...)) } = {}

CollectionService:GetInstanceAddedSignal(TAG):Connect(function(instance)
	active[instance] = Pickup.new(instance)
end)

CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(instance)
	local component = active[instance]
	if component then
		component:Destroy()
		active[instance] = nil
	end
end)

for _, instance in CollectionService:GetTagged(TAG) do
	active[instance] = Pickup.new(instance)
end
```

Tag the relevant instances with `Pickup` in Studio (tags live on the
instance, not in Rojo source — document which tags a component expects in
its doc comment).

## Recommended small dependencies (via Wally)

Only add these if `wally.toml` exists or the user agrees to set up Wally —
see `tooling.md`.

- `sleitnick/trove` — connection/instance cleanup (`Trove:Add`,
  `Trove:Clean`).
- `sleitnick/signal` — typed custom signals when a plain `BindableEvent`
  isn't enough (cross-module, no Instance overhead).
- `evaera/promise` — for chaining async work (DataStore retries, HTTP calls)
  without deep callback nesting.
- `madstudioroblox/profilestore` (ProfileStore) — session-locked
  persistence; see `data-persistence.md`.

If Wally isn't set up and only one small utility is needed, it's fine to
vendor a single-file version instead of pulling in a package manager for
one dependency — ask the user which they'd prefer if it's not obvious from
the existing project.
