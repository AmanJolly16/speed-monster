# Networking (RemoteEvents / RemoteFunctions)

Never scatter `Instance.new("RemoteEvent")` calls or raw
`:FireServer()`/`:FireClient()` calls through the codebase. Route everything
through one typed `Network` module in `ReplicatedStorage/Shared/Network/`.

## Why a wrapper module

- One place to see every client↔server contract and its payload shape.
- One place to add rate limiting / logging / validation helpers.
- Typos in remote names become compile-time `require` errors instead of
  silent runtime no-ops.

## Remote folder convention

Create RemoteEvents/RemoteFunctions once, at server startup, under
`ReplicatedStorage.Shared.Network.Remotes` (a plain `Folder`, created in
code so it doesn't need to be hand-built in Studio):

```lua
-- Shared/Network/Remotes.luau
--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local remotesFolder = ReplicatedStorage.Shared:FindFirstChild("Remotes")

if RunService:IsServer() and not remotesFolder then
	remotesFolder = Instance.new("Folder")
	remotesFolder.Name = "Remotes"
	remotesFolder.Parent = ReplicatedStorage.Shared
end

local function getOrCreate(className: "RemoteEvent" | "RemoteFunction", name: string): Instance
	local folder = remotesFolder :: Folder
	local existing = folder:FindFirstChild(name)
	if existing then
		return existing
	end
	if RunService:IsServer() then
		local remote = Instance.new(className)
		remote.Name = name
		remote.Parent = folder
		return remote
	end
	return folder:WaitForChild(name)
end

return {
	getOrCreate = getOrCreate,
}
```

## Typed contract module (one per feature)

```lua
-- Shared/Network/CurrencyRemotes.luau
--!strict
local Remotes = require(script.Parent.Remotes)

export type PurchaseRequest = {
	itemId: string,
}

export type PurchaseResult = {
	success: boolean,
	newBalance: number?,
	errorMessage: string?,
}

return {
	RequestPurchase = Remotes.getOrCreate("RemoteFunction", "RequestPurchase") :: RemoteFunction,
}
```

Client call site:

```lua
local CurrencyRemotes = require(ReplicatedStorage.Shared.Network.CurrencyRemotes)

local result = CurrencyRemotes.RequestPurchase:InvokeServer({ itemId = "sword_01" }) :: CurrencyRemotes.PurchaseResult
```

Server handler (in the owning Service's `Init`):

```lua
CurrencyRemotes.RequestPurchase.OnServerInvoke = function(player: Player, payload: unknown)
	-- 1. Validate shape
	if typeof(payload) ~= "table" or typeof(payload.itemId) ~= "string" then
		return { success = false, errorMessage = "Malformed request" }
	end
	local itemId = payload.itemId :: string

	-- 2. Validate against real data (item exists, player can afford it, owns
	--    the slot, isn't on cooldown, etc.) — never trust the client's math.
	-- 3. Apply the mutation server-side.
	-- 4. Return only what the client needs to know.
end
```

## Server-side validation checklist (apply to every remote handler)

- [ ] Reject if the payload isn't the expected type/shape (`typeof` checks,
      not `pcall`-and-hope).
- [ ] Reject out-of-range values (negative amounts, absurd quantities,
      ids that don't exist in the item table).
- [ ] Re-derive state from server data — never accept a client-sent balance,
      price, damage number, or position as ground truth.
- [ ] Rate-limit per player for anything that could be spammed (a simple
      per-player timestamp table is enough for most cases; see below).
- [ ] Confirm the player is actually eligible (owns the tool, is alive, is
      in the right zone/state) before applying an effect.
- [ ] Log/flag suspicious patterns (repeated invalid payloads) rather than
      just silently rejecting — that signal is useful for catching
      exploiters.

## Simple per-player rate limiting

```lua
local lastRequestAt: { [Player]: number } = {}
local MIN_INTERVAL = 0.25 -- seconds

local function isRateLimited(player: Player): boolean
	local now = os.clock()
	local last = lastRequestAt[player]
	lastRequestAt[player] = now
	return last ~= nil and (now - last) < MIN_INTERVAL
end
```

Clear the player's entry on `Players.PlayerRemoving` to avoid a slow memory
leak in long-running servers.

## RemoteEvent vs RemoteFunction

- Prefer **RemoteEvents** (fire-and-forget) for anything that doesn't need
  an immediate return value — they're cheaper and don't yield the caller.
- Use **RemoteFunctions** only when the client genuinely needs a synchronous
  result (e.g. a purchase confirmation). Never use a client-invoked
  RemoteFunction for anything performance-sensitive — `OnServerInvoke`
  yields the calling client's thread and a slow/hanging handler can be
  abused. Add a timeout/guard or convert to an event + callback pattern for
  anything that might be slow (DataStore calls, HTTP calls).
- Never expose a `RemoteFunction` that lets the client ask the server to run
  arbitrary logic based on a string/function name it supplies.
