# SpeedMonster - Game Design & Technical Architecture Document (GDD)

---

## 1. Executive Summary & Vision

**SpeedMonster** is a fast-paced Roblox simulator game where players accumulate speed with every step they take, unlocking greater physical mobility, aesthetic perks, new zones, and competitive glory. 

### Core Game Loop
```mermaid
flowchart LR
    A[Step & Move / Collect Orbs / AFK Treadmills] -->|Gain Speed| B[Level Up & Increase Stats]
    B -->|Reach Thresholds| C[Rebirth & Unlock New Worlds / Gear]
    C -->|Earn Gems & Rebirth Multipliers| D[Buy Shoes, Trails & Upgrades]
    D -->|Compete in Races & Quests| A
```

---

## 2. Architecture for Traditional Software Engineers

Coming from an **Express.js / Spring Boot / React** background, here is how the Roblox architecture translates:

| Web / Enterprise Concept | Roblox Architecture Equivalent in SpeedMonster |
|---|---|
| **Backend / REST Server (Spring / Express)** | `ServerScriptService/Server` running **Services** (authoritative backend logic, data persistence, validation). |
| **Frontend / Client SPA (React)** | `StarterPlayerScripts/Client` running **Controllers** (view-controllers, input handling, visual tweening). |
| **API Endpoints (HTTP / WebSockets)** | **`RemoteEvents`** (one-way message / pub-sub) and **`RemoteFunctions`** (two-way async request-response RPC). |
| **Database & ORM (PostgreSQL / MongoDB)** | **ProfileStore** (Roblox `DataStoreService` wrapper with session locking, atomic saves, and migrations). |
| **Shared Models & DTOs** | `ReplicatedStorage/Shared` (Luau types, configuration tables, math & time utilities). |
| **DOM / JSX View Trees** | **`StarterGui` (ScreenGuis)** created visually in Roblox Studio, hydrated and manipulated by Luau UI Controllers. |

```mermaid
graph TD
    subgraph Client [Client / StarterPlayerScripts]
        UI[Studio ScreenGuis in PlayerGui] <--> UIController[UI Controllers]
        UIController <--> MovementCtrl[Movement / Camera Controller]
        MovementCtrl <--> NetClient[Network Manager]
    end

    subgraph Network [Roblox Network Bridge]
        NetClient <== Remotes (Events & Functions) ==> NetServer[Remote Dispatcher]
    end

    subgraph Server [Server / ServerScriptService]
        NetServer <--> SpeedSvc[Speed & Level Service]
        NetServer <--> RaceSvc[Race Service]
        NetServer <--> WorldSvc[Zone & World Service]
        SpeedSvc <--> DataSvc[PlayerDataService (ProfileStore)]
        RaceSvc <--> DataSvc
        WorldSvc <--> DataSvc
    end

    subgraph Storage [Persistent Storage]
        DataSvc <--> ProfileStore[(Roblox DataStore)]
    end
```

---

## 3. Player Data Architecture (ProfileStore)

All persistent player data will be managed using **ProfileStore** (the modern, official successor to ProfileService by Madwork/loleris), providing automated session locking, crash protection, and clean schema migrations.

### 3.1 Data Schema (`PlayerProfileTemplate.luau`)
```lua
return {
    -- Core Progression
    Speed = 0,               -- Total accumulated speed stat
    Level = 1,               -- Current level (capped by rebirths)
    Rebirths = 0,            -- Total rebirths
    Gems = 0,                -- Secondary/Hard currency

    -- Equipment & Inventory
    EquippedShoe = "Default",
    OwnedShoes = { ["Default"] = true },
    EquippedTrail = "None",
    OwnedTrails = { ["None"] = true },

    -- World Progression
    UnlockedWorlds = { ["MainIsland"] = true, ["TreadmillWorld"] = true },
    CompletedObbyChests = {}, -- [ObbyId] = lastClaimUnixTimestamp

    -- Retention & Time Systems
    DailyLogin = {
        CurrentDay = 1,
        LastClaimTimestamp = 0,
        Streak = 1,
    },
    PlaytimeRewards = {
        ClaimedTiers = {},    -- e.g. { [1] = true, [2] = true }
        SessionStart = 0,
    },
    Wheel = {
        LastFreeSpinTimestamp = 0,
        AvailablePaidSpins = 0,
    },

    -- Quest Engine
    Quests = {
        Daily = {
            LastResetTimestamp = 0,
            List = {}, -- { { Id = "daily_steps_1000", Progress = 0, Target = 1000, Claimed = false } }
        },
        Weekly = {
            LastResetTimestamp = 0,
            List = {}, -- { { Id = "weekly_races_5", Progress = 0, Target = 5, Claimed = false } }
        },
    },

    -- Player Preferences
    Settings = {
        SpeedScalePercent = 100, -- 1 to 100 (%) visual/physical speed damping
        FOVToggle = true,
        MusicVolume = 100,
        SFXVolume = 100,
    },
}
```

---

## 4. Core Gameplay Mechanics & Scaling

### 4.1 Step & Speed Gain System
Speed is gained per step moved or distance covered.

$$\text{SpeedPerStep} = (1 + \text{BonusBase}) \times \text{ShoeMult} \times \text{TrailMult} \times \text{RebirthMult} \times \text{GamepassMult}$$

* **Step Validation**:
  * Client sends movement heartbeat tick.
  * Server validates that position displacement matches the player's physical WalkSpeed before awarding the tick, preventing fly/teleport hacks.

### 4.2 Physical WalkSpeed & FOV Scaling
To provide a sense of progression without uncontrollable motion sickness:
* **Stat Speed to Physical WalkSpeed Formula**:
  $$\text{TargetWalkSpeed} = 16 + \left( \sqrt{\text{SpeedStat}} \times \text{ScalingFactor} \right) \times \left(\frac{\text{SpeedScalePercent}}{100}\right)$$
  * *Default ScalingFactor*: `1.5` (Configurable in `GameConfig.luau`).
  * *WalkSpeed Range*: Minimum `16` (Roblox default) to maximum capped value (e.g., `350`).

* **Dynamic Camera FOV**:
  * Scaled smoothly via `TweenService` between `70` (base) and `105` (max) depending on character velocity.

* **Settings Damping Slider (1% - 100%)**:
  * Allows the player to scale down physical `WalkSpeed` while preserving their actual `Speed` stat and level calculations.

### 4.3 Leveling & Level Caps
* **XP Requirement**: Level is directly determined by total speed thresholds.
  $$\text{SpeedRequiredForLevel}(N) = 100 \times N^{1.8}$$
* **Level Cap**:
  $$\text{MaxLevel} = \text{BaseLevelCap} + (\text{Rebirths} \times \text{LevelCapPerRebirth})$$
  * *BaseLevelCap*: `50`
  * *LevelCapPerRebirth*: `25`
  * Reaching the level cap stops Level gains until the player rebirths.

### 4.4 Rebirth System
* **Requirements**: Must reach current Max Level and pay a Rebirth Speed/Gem fee.
* **Effects**:
  1. Resets Speed stat and Level back to 1.
  2. Increases `Rebirths` count by +1.
  3. Raises Max Level cap.
  4. Grants permanent global Speed Multiplier:
     $$\text{RebirthMult} = 1 + (\text{Rebirths} \times 0.5)$$
  5. Grants immediate Gem bonus ($100 \times \text{Rebirths}$).
  6. Unlocks higher-tier treadmills and world zones.

---

## 5. World & Zone Architecture (Config-Driven & Extensible)

To support expanding from the initial **Main Island + Treadmill World** to dozens of future worlds without code refactoring, all worlds and zones are defined in a centralized data table:

```lua
-- shared/Config/WorldConfig.luau
return {
    ["MainIsland"] = {
        DisplayName = "Main Island",
        RequiredRebirths = 0,
        SpawnCFrame = CFrame.new(0, 5, 0),
        AmbientColor = Color3.fromRGB(200, 230, 255),
        OrbTiers = { "Tier1_Speed", "Tier1_Gem" },
    },
    ["TreadmillWorld"] = {
        DisplayName = "Treadmill Sanctuary",
        RequiredRebirths = 0,
        SpawnCFrame = CFrame.new(1000, 5, 0),
        AmbientColor = Color3.fromRGB(255, 220, 180),
        Treadmills = {
            { Tier = 1, MinRebirths = 0, SpeedMultiplier = 2, PadColor = Color3.fromRGB(0, 200, 0) },
            { Tier = 2, MinRebirths = 2, SpeedMultiplier = 5, PadColor = Color3.fromRGB(0, 150, 255) },
            { Tier = 3, MinRebirths = 5, SpeedMultiplier = 12, PadColor = Color3.fromRGB(180, 0, 255) },
            { Tier = 4, MinRebirths = 10, SpeedMultiplier = 30, PadColor = Color3.fromRGB(255, 180, 0) },
        },
    },
    -- Future Worlds (Plug-and-Play)
    ["CyberCity"] = {
        DisplayName = "Cyber City",
        RequiredRebirths = 5,
        SpawnCFrame = CFrame.new(2000, 5, 0),
        AmbientColor = Color3.fromRGB(150, 50, 255),
        OrbTiers = { "Tier2_Speed", "Tier2_Gem" },
    },
}
```

### 5.1 Interactive Elements in Worlds
* **Collectibles (Orbs & Gems)**:
  * Floating, gentle bobbing animation, neon glow.
  * Speed Orbs grant $+X$ Speed; Gem Crystals grant $+X$ Gems.
  * Server manages respawn cooldowns and verifies touch distance.
* **Speed Ramps & Aerial Hoops**:
  * Stepping on ramps triggers forward/upward vector impulse.
  * Timing a jump at the ramp tip grants a **Super Launch (1.5x velocity)** into aerial hoops.
* **Shoe Unlock Floor Pads**:
  * 🔴 **Red Pad**: Requirement not met (shows prompt).
  * 🟢 **Green Pad**: Unlocked / owned (step on it to equip).
* **Obbies & Treasure Chests**:
  * Platforming obstacle courses with final Chest rewarding large Gem payouts (12-24h cooldown).

---

## 6. Multiplayer Races

### 6.1 State Machine
```mermaid
stateDiagram-v2
    [*] --> Idle: Wait 5 min Interval
    Idle --> Announcement: Broadcast Race Notification
    Announcement --> LobbyJoining: UI Popup (30s Join Window)
    LobbyJoining --> Countdown: Teleport Players to Race Lobby (10s Barrier Active)
    Countdown --> ActiveRace: Barrier Lowers, 60s Race Timer Starts
    ActiveRace --> FinishLine: Player Reaches End
    FinishLine --> InstantTeleportBack: Rewarded & Teleported to Main Island
    ActiveRace --> Timeout: Timer Reaches 0
    Timeout --> Cleanup: DNF Players Teleported Back to Pre-Join Location
    Cleanup --> Idle: Podium Results & Gems Distributed
```

### 6.2 Rewards Matrix
* **1st Place**: $500$ Gems + Gold Podium Tag
* **2nd Place**: $250$ Gems + Silver Podium Tag
* **3rd Place**: $100$ Gems + Bronze Podium Tag
* **Participants**: $25$ Gems

---

## 7. Retention, Economy & Monetization

### 7.1 7-Day Login Streak
* **Day 1**: 100 Gems
* **Day 2**: 250 Gems + 10-min 2x Speed Potion
* **Day 3**: 500 Gems
* **Day 4**: Exclusive Shoe (*"Neon Dashers"*)
* **Day 5**: 1,000 Gems
* **Day 6**: 2x Free Wheel Spins
* **Day 7**: Exclusive Legendary Trail (*"Lightning Phantom"*)

### 7.2 Session Playtime Timed Rewards
* 2m, 5m, 10m, 15m, 30m, 60m incremental tiers (resets on disconnect).

### 7.3 Quests Engine
* **Daily Quests** (24h refresh): Walk steps, collect orbs, complete races, pass hoops.
* **Weekly Quests** (7-day refresh): Rebirth targets, podium race finishes, obby completions.

### 7.4 Spin the Wheel
* Free spin every 4 hours + Robux DevProduct extra spins.
* Drop chances: Common Gems (40%), Speed Bundles (30%), 2x Boosts (15%), Rare Trails (10%), Jackpot Item (5%).

---

## 8. UI / UX Design & Studio ScreenGui Integration

Since UIs will be built directly in **Roblox Studio ScreenGuis**, the client architecture separates visual layout from code logic cleanly:

```
StarterGui/
├── MainHUD/              -- Level bar, Speed counter, Gem counter, Speed slider
├── Menus/
│   ├── ShopModal/        -- Gamepasses & DevProducts
│   ├── ShoesModal/       -- Shoe inventory & stat multipliers
│   ├── TrailsModal/      -- Trail inventory
│   ├── RebirthModal/     -- Rebirth confirmation & perk previews
│   ├── QuestsModal/      -- Daily & Weekly quest lists
│   ├── WheelModal/       -- Spinning wheel interactive UI
│   ├── RewardsModal/     -- Daily Login & Playtime reward grids
│   └── SettingsModal/    -- Speed damping (1-100%), audio, camera FOV toggles
└── Popups/
    ├── RaceJoinPopup/    -- 30s race invite banner with Join button
    └── Notification/     -- Toast alerts for unlocks, rewards, level ups
```

**Luau UI Controllers** (`src/client/Controllers/UIController.luau`, etc.) listen to state changes from Services via Remotes and update text labels, progress bars, open/close animations, and button connections cleanly.

---

## 9. Project Directory Structure (Rojo & Luau)

```
SpeedMonster/
├── default.project.json
├── aftman.toml
├── design.md
├── src/
│   ├── client/
│   │   ├── init.client.luau               -- Client bootstrap
│   │   └── Controllers/
│   │       ├── MovementController.luau     -- Step detection, WalkSpeed calculation, FOV
│   │       ├── UIController.luau           -- ScreenGui state binder & modal manager
│   │       ├── RaceController.luau         -- Race client HUD, countdowns, barriers
│   │       ├── CollectibleController.luau  -- Orb/Gem bobbing, sound effects, particle FX
│   │       ├── RewardController.luau       -- Playtime & daily login countdown timers
│   │       └── AudioController.luau        -- Music and sound effects
│   │
│   ├── server/
│   │   ├── init.server.luau               -- Server bootstrap
│   │   └── Services/
│   │       ├── PlayerDataService.luau      -- ProfileStore session management
│   │       ├── SpeedService.luau           -- Authoritative speed gain & step validation
│   │       ├── LevelService.luau           -- Level curves & Rebirth logic
│   │       ├── WorldService.luau           -- Portals, zones, and treadmill tick loops
│   │       ├── RaceService.luau            -- Matchmaking, barrier, timers & payouts
│   │       ├── CollectibleService.luau     -- Server-side spawner & touch validation
│   │       ├── EquipmentService.luau       -- Shoe & Trail purchasing and equipping
│   │       ├── QuestService.luau           -- Daily & Weekly quest tracker
│   │       ├── RewardService.luau          -- Login streaks, session playtime & wheel
│   │       └── MonetizationService.luau    -- MarketplaceService gamepass & product handler
│   │
│   └── shared/
│       ├── Config/
│       │   ├── GameConfig.luau             -- Global tuning variables & balance constants
│       │   ├── WorldConfig.luau            -- Zones, portals, treadmill tiers
│       │   ├── ShoeData.luau               -- Shoe multipliers, speed reqs, models
│       │   ├── TrailData.luau              -- Trail multipliers, gem costs, assets
│       │   ├── QuestData.luau              -- Daily & Weekly quest definitions
│       │   └── RewardData.luau             -- 7-Day & Timed reward tables
│       ├── Types/
│       │   └── PlayerTypes.luau            -- Luau type definitions for profile & events
│       └── Utility/
│           ├── Network/
│           │   └── Remotes.luau            -- Centralized RemoteEvent & RemoteFunction registry
│           ├── MathUtil.luau               -- Scaling formulas and clamp functions
│           └── TimeUtil.luau               -- Timestamp & countdown helpers
```

---

## 10. Security & Anti-Cheat Measures

1. **Authoritative Movement Heartbeats**:
   * Server validates distance traveled against max physical WalkSpeed over the elapsed delta time ($\Delta t$).
2. **Proximity-Checked Interactions**:
   * Collectibles, treadmills, shoe pads, and chests enforce strict server-side `(PlayerPos - TargetPos).Magnitude <= AllowedRadius`.
3. **Race Checkpoint Sequence Validation**:
   * Race finish line checks that the racer hit all sequential race waypoints, preventing teleport-to-finish exploits.
4. **Session Locking**:
   * ProfileStore automatically prevents concurrent multi-server data corruption or item dupes.
