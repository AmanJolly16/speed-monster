# Data Persistence

Never call `DataStoreService` directly, scattered across Services. Use a
single session-locked wrapper, ideally **ProfileStore** (maintained
successor to the well-known ProfileService), installed via Wally as
`madstudioroblox/profilestore`. If the project can't add a Wally dependency,
fall back to a hand-rolled wrapper with the same guarantees below — don't
skip session locking and retry logic just because the library isn't
available. Remember profile store library will definitely be available when running this in roblox engine. In local project profile store most likely will be missing. Assume imports like in roblox studio

## Why not raw DataStoreService calls in each Service

- No session locking → duping/rollback bugs when a player rejoins across
  servers quickly, or two servers hold the same profile.
- No retry/backoff → transient DataStore errors silently lose data.
- No safe-shutdown handling → data written mid-`BindToClose` gets cut off.

## Schema module

Define the save shape once, with a version number and migration hook:

```lua
-- ServerStorage/Server/Data/PlayerDataSchema.luau
--!strict
export type PlayerData = {
	schemaVersion: number,
	currency: number,
	inventory: { string },
	settings: {
		musicEnabled: boolean,
	},
}

local DEFAULT_DATA: PlayerData = {
	schemaVersion: 1,
	currency: 0,
	inventory: {},
	settings: {
		musicEnabled: true,
	},
}

return {
	DEFAULT_DATA = DEFAULT_DATA,
}
```

Bump `schemaVersion` and add an explicit migration step whenever the shape
changes — never silently assume old saves match the new shape.

## Store setup (ProfileStore)

```lua
-- ServerStorage/Server/Data/PlayerStore.luau
--!strict
local ProfileStore = require(ReplicatedStorage.Shared.Packages.ProfileStore)
local Schema = require(script.Parent.PlayerDataSchema)

local store = ProfileStore.New("PlayerData_v1", Schema.DEFAULT_DATA)

return store
```

## Loading a profile on join

```lua
local Players = game:GetService("Players")

local activeProfiles: { [Player]: any } = {}

Players.PlayerAdded:Connect(function(player)
	local profile = PlayerStore:StartSessionAsync(`Player_{player.UserId}`, {
		Cancel = function()
			return player.Parent ~= Players
		end,
	})

	if profile == nil then
		player:Kick("Failed to load your data — please rejoin.")
		return
	end

	profile:AddUserId(player.UserId)
	profile:Reconcile() -- fills in any newly-added default fields
	profile.OnSessionEnd:Connect(function()
		activeProfiles[player] = nil
		player:Kick("Your session ended unexpectedly — please rejoin.")
	end)

	if player.Parent ~= Players then
		-- player left while the session was loading
		profile:EndSession()
		return
	end

	activeProfiles[player] = profile
end)

Players.PlayerRemoving:Connect(function(player)
	local profile = activeProfiles[player]
	if profile then
		profile:EndSession()
	end
end)
```

## Rules

- **Always** handle the `nil`/failure case on load (kick with a clear
  message; never silently give the player default/empty data, which looks
  like data loss).
- **Always** release the session on `PlayerRemoving` and handle
  `OnSessionEnd` for the case where another server steals the session.
- **Never** read/write player data as a side effect deep inside gameplay
  code — go through one accessor (`PlayerDataService:Get(player)`,
  `:Mutate(player, fn)`) so every mutation is centralized and easy to audit.
- **Never** trust the client with raw profile data beyond what it needs to
  render UI — send a filtered view over the `Network` layer, not the whole
  profile table.
- Wrap `BindToClose` to give ProfileStore/DataStore time to finish pending
  saves before the server actually shuts down:

  ```lua
  game:BindToClose(function()
  	if RunService:IsStudio() then
  		return
  	end
  	for _, profile in activeProfiles do
  		profile:EndSession()
  	end
  end)
  ```

- Test data changes against Studio's "Enable Studio Access to API Services"
  + a real (non-production) DataStore key, not just `pcall`-and-guess —
  DataStore behavior in local Studio play-testing without that setting
  enabled is mocked and can hide real bugs.
