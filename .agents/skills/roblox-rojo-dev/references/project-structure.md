# Project Structure

## Folder tree

```
project-root/
├── default.project.json        # Rojo project — maps src/ folders to Roblox services
├── wally.toml                  # Wally dependencies (optional but recommended)
├── wally.lock
├── selene.toml                 # Luau linter config
├── stylua.toml                 # Luau formatter config
├── .luaurc                     # Luau language config (aliases, strict mode default)
├── .gitignore                  # ignore /out, /Packages, /DevPackages, *.rbxl
├── README.md
│
├── src/
│   ├── ReplicatedStorage/
│   │   └── Shared/
│   │       ├── Types/           # pure type definitions (.luau, exports only)
│   │       ├── Constants/       # game-wide constant tables (item defs, configs)
│   │       ├── Modules/         # pure logic usable by both server & client
│   │       ├── Network/         # typed Remote wrapper (see networking.md)
│   │       └── Packages/        # Wally-installed shared deps (generated)
│   │
│   ├── ServerScriptService/
│   │   └── Server/
│   │       ├── Main.server.lua      # bootstraps all services
│   │       ├── Services/            # one ModuleScript per domain
│   │       ├── Components/          # server-side CollectionService components
│   │       └── ThirdParty/          # vendored server-only modules
│   │
│   ├── ServerStorage/
│   │   └── Server/
│   │       ├── Data/                 # DataStore/ProfileStore schemas + store setup
│   │       └── Assets/               # server-only models/templates never sent to client
│   │
│   ├── StarterPlayer/
│   │   ├── StarterPlayerScripts/
│   │   │   └── Client/
│   │   │       ├── Main.client.lua   # bootstraps all controllers
│   │   │       ├── Controllers/      # one ModuleScript per client concern
│   │   │       ├── Components/       # client-side CollectionService components
│   │   │       └── UI/               # UI logic (see below)
│   │   └── StarterCharacterScripts/  # per-character local scripts (rare)
│   │
│   ├── StarterGui/
│   │   └── ScreenGuis/            # actual GuiObjects built in Studio or via code,
│   │                               # synced as .rbxmx/.rbxm if using Rojo's non-Lua sync,
│   │                               # or built at runtime from UI/ modules
│   │
│   └── Workspace/
│       └── (only for things that MUST be workspace instances synced from disk,
│            e.g. Terrain regions or map pieces exported as .rbxm — most
│            Workspace content should stay authored in Studio, not text-synced)
│
├── tests/                       # TestEZ specs, one per Service/Controller
└── docs/                        # design docs, ADRs
```

## Naming rules for the tree

- Every folder that becomes a Roblox `Folder` instance is `PascalCase` and
  matches the Roblox service name exactly where it maps 1:1 (`Services`,
  `Controllers`, `Modules`, `Types`, `Constants`).
- `*.server.lua` (or `.server.luau`) → Script, `*.client.lua` → LocalScript,
  everything else with no suffix → ModuleScript. This is a Rojo convention —
  keep it exact or the instance type sync breaks.
- Prefer `.luau` extension over `.lua` for new files — same behavior, but
  signals Luau (typed) rather than legacy Lua, and is what most modern Rojo
  templates and tooling (Selene, StyLua, Luau LSP) expect by default.

## `default.project.json` starter

This maps the tree above 1:1. Adjust `name` to the actual game name.

```json
{
  "name": "MyGame",
  "tree": {
    "$className": "DataModel",
    "ReplicatedStorage": {
      "Shared": {
        "$path": "src/ReplicatedStorage/Shared"
      },
      "Packages": {
        "$path": "Packages"
      }
    },
    "ServerScriptService": {
      "Server": {
        "$path": "src/ServerScriptService/Server"
      }
    },
    "ServerStorage": {
      "Server": {
        "$path": "src/ServerStorage/Server"
      }
    },
    "StarterPlayer": {
      "StarterPlayerScripts": {
        "Client": {
          "$path": "src/StarterPlayer/StarterPlayerScripts/Client"
        }
      },
      "StarterCharacterScripts": {
        "$path": "src/StarterPlayer/StarterCharacterScripts"
      }
    },
    "StarterGui": {
      "$path": "src/StarterGui"
    },
    "Workspace": {
      "$path": "src/Workspace",
      "$properties": {
        "FilteringEnabled": true
      }
    }
  }
}
```

Notes:

- `$path` folders auto-include every file added underneath them — you
  usually do **not** need to edit `default.project.json` when adding a new
  Service/Controller module. Only edit it when adding a brand-new top-level
  mapped folder, or a non-script asset that needs a `$path` of its own.
- Keep `Packages/` (Wally) outside `src/` at the repo root — Wally installs
  there by convention and it should not be hand-edited or duplicated under
  `ReplicatedStorage/Shared/Packages` unless you specifically re-map it.
- If the project also syncs built UI or map pieces as binary files
  (`.rbxm`/`.rbxmx`), add a dedicated `$path` for that rather than mixing
  binary assets into a Lua-only folder.

## `.gitignore` starter

```
/out
/Packages
/DevPackages
/ServerPackages
*.rbxl
*.rbxlx.lock
.DS_Store
```
