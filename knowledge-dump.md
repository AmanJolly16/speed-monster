# SpeedMonster — Complete Project Knowledge Dump & System Architecture

This document serves as the exhaustive context, architectural reference, and historical state for the **SpeedMonster** Roblox project. Any incoming agent or developer should read this document to understand the codebase, dependencies, conventions, and active workflows.

---

## 1. Project Overview & Tooling

* **Game Title**: SpeedMonster
* **Platform**: Roblox (Luau `!strict` mode)
* **Development Workflow**: Managed locally and synchronized to Roblox Studio via **Rojo** (`default.project.json`).
* **Architecture Style**: Server-Authoritative Two-Phase Lifecycle (`Init` $\to$ `Start`) for all backend services and client controllers.
* **Workspace Path**: `/Users/amanjolly/roblox_games/SpeedMonster`

---

## 2. Directory Structure & Key Files

```text
SpeedMonster/
├── default.project.json             # Rojo project configuration
├── knowledge-dump.md                # Comprehensive project documentation (this file)
├── pending-tasks.md                 # Granular task tracker
└── src/
    ├── client/
    │   ├── init.client.luau         # Client bootstrap (instantiates & runs all controllers)
    │   ├── Controllers/
    │   │   ├── AudioController.luau
    │   │   ├── CollectibleController.luau # 0ms swept-vacuum collectible prediction
    │   │   ├── DataController.luau        # Local replication of player profile
    │   │   ├── EquipmentController.luau
    │   │   ├── MonetizationController.luau
    │   │   ├── MovementController.luau    # Step detection, jump, velocity mechanics
    │   │   ├── QuestController.luau
    │   │   ├── RaceController.luau        # Client race state replication & signals
    │   │   ├── RampAndHoopController.luau # Launch ramps & aerial hoops
    │   │   ├── RebirthController.luau
    │   │   ├── RewardController.luau
    │   │   ├── SettingsController.luau
    │   │   ├── UIController.luau          # Central UI coordinator + global ClickOnUi hook
    │   │   ├── WheelController.luau
    │   │   └── WorldController.luau
    │   └── UI/
    │       ├── HUDViewBinder.luau
    │       ├── RacePodiumViewBinder.luau   # 5s celebratory winners podium with avatar headshots
    │       ├── RaceUIViewBinder.luau       # Wires Studio RaceUi components & center countdown
    │       ├── RebirthViewBinder.luau
    │       ├── StepFeedbackViewBinder.luau
    │       └── TrailsViewBinder.luau
    ├── server/
    │   ├── init.server.luau         # Server bootstrap (instantiates & runs all services)
    │   ├── Handlers/
    │   │   └── ShoePadHandler.luau
    │   └── Services/
    │       ├── ChestService.luau
    │       ├── CollectibleService.luau
    │       ├── DayNightService.luau       # 3m Day / 3m Moonlit Night cycle
    │       ├── EquipmentService.luau
    │       ├── MonetizationService.luau
    │       ├── PlayerDataService.luau     # ProfileStore authoritative persistence
    │       ├── QuestService.luau
    │       ├── RaceService.luau           # 60s multiplayer race state machine
    │       ├── RebirthService.luau
    │       ├── RewardService.luau
    │       ├── SpeedService.luau
    │       ├── TreadmillService.luau
    │       ├── WheelService.luau
    │       └── WorldService.luau
    └── shared/
        ├── Config/
        │   ├── ChestConfig.luau
        │   ├── CollectibleConfig.luau
        │   ├── EquipmentConfig.luau
        │   ├── LevelConfig.luau
        │   ├── MonetizationConfig.luau
        │   ├── OrbConfig.luau
        │   ├── QuestConfig.luau
        │   ├── RaceConfig.luau
        │   ├── RebirthConfig.luau
        │   ├── RewardConfig.luau
        │   ├── SettingsConfig.luau
        │   ├── TreadmillConfig.luau
        │   └── WheelConfig.luau
        └── Utility/
            ├── FormatUtil.luau
            ├── Signal.luau
            ├── SoundUtil.luau             # Polyphonic SoundService audio player
            └── Network/
                ├── Remotes.luau           # Base network helper (getOrCreate)
                ├── RaceRemotes.luau       # Typed race remotes & functions
                └── WorldRemotes.luau      # World & collectible remotes
```

---

## 3. Implemented Systems & Technical Specifications

### A. Multiplayer Race System
* **Interval**: Automatic recurring cycle every **60 seconds**.
* **Map Rotation**: Round-robin sequence across 3 workspace models:
  $$\mathbf{DesertRaceMap} \longrightarrow \mathbf{GrasslandRaceMap} \longrightarrow \mathbf{MagmaRaceMap} \longrightarrow \text{Repeat}$$
* **Pole Anchoring Geometry**:
  * Each map model contains 4 named parts: `StartPole1`, `StartPole2`, `EndPole1`, `EndPole2` (inside any folder/subfolder).
  * Custom `StartBarrier` and `CheckeredFlagStart` parts are automatically managed at the start line.
  * `StartBarrier` blocks movement (`CanCollide = true`) during countdown, and both `StartBarrier` and `CheckeredFlagStart` turn invisible (`Transparency = 1`) on `GO!`.
  * All maps run `_resetAllMapBarriers()` on boot and at the conclusion of every race cycle, guaranteeing 100% clean state resets for repeated cycles.
  * The finish line and touch trigger span precisely between `EndPole1` and `EndPole2` (or your custom `FinishLine` part).
* **Phases & Timings**:
  1. **Idle / Spectator Phase (60s)**:
     * Non-racers on the main map see `RaceTimerAndRaceInProgress` $\to$ `RaceTimer.Text = "Race starting in {remaining}..."`.
  2. **Invite Window (10s)**:
     * `RaceMapAndJoin` appears on screen: `RacePrompt.Text = "A race is starting on {MAP}, want to join?  ({remaining})"`.
     * `YesRaceButton`: Registers player, caches exact pre-race CFrame, and changes prompt to `"Joined! Waiting for race on {MAP}..."`.
     * `NoRaceButton`: Dismisses the invite cleanly.
  3. **Starting Grid Countdown (5s)**:
     * Joined players teleport behind `StartPole1`/`StartPole2`.
     * Physical start barrier wall holds players at the starting line.
     * Racers see a procedural **Center-Screen Countdown** ($\mathbf{5 \to 4 \to 3 \to 2 \to 1 \to GO!}$) with bounce tweens and audio beeps. The UI is destroyed immediately after `GO!`.
  4. **Active Race (30s max or top 3 finishers)**:
     * Start barrier drops collision (`CanCollide = false`, transparent).
     * Crossing the finish line instantly teleports the finisher back to their saved pre-race coordinates on the main island (preventing roaming the track) while other racers continue competing.
     * All players (both active racers and spectators) see `RaceInProgress.Text = "Race in progress..."`.
  5. **Podium & Celebration (5s)**:
     * Rewards awarded: **1st: 500 Gems**, **2nd: 250 Gems**, **3rd: 125 Gems**, **Participation: 50 Gems**.
     * `RacePodiumViewBinder` displays gold, silver, and bronze podium cards with **Avatar Headshots** via `rbxthumb://type=AvatarHeadShot&id={userId}&w=150&h=150`.
  6. **Return Teleport**:
     * Racers are teleported back to the exact island position where they clicked `YES`.

### B. Sound Effects Engine (`SoundUtil.luau`)
* **Critical Sound Names in `SoundService`**:
  * `ClickOnUi`: Triggered on clicking ANY `GuiButton` across the entire game (auto-hooked in `UIController.luau`).
  * `ClaimingHoop`: Triggered on successfully clearing an aerial ramp/hoop.
  * `CollectingOrbs`: Triggered on collecting normal Speed Orbs.
  * `CollectingGems`: Triggered on collecting Gem collectibles.
* **Mechanism**: Recursive search in `SoundService` with clone-based polyphony and asset ID fallback.

### C. Collectible Vacuum & High-Speed Prediction
* High-speed runners ($300+\text{ WalkSpeed}$) previously experienced missed orbs due to server tick rates.
* Fixed using a **swept-line trajectory vacuum** ($14\text{--}28\text{ studs}$ dynamic radius) and a non-blocking `ClaimCollectibleEvent` RemoteEvent in `CollectibleController.luau`.
* Visual orbs hide client-side in $0\text{ms}$ with full predictive feedback.

### D. Day & Night Lighting Cycle (`DayNightService.luau`)
* **Timing**: **3 minutes Day / 3 minutes Night** ($360\text{s}$ full cycle).
* **Night Illumination**:
  * `Lighting.Brightness = 2.6 - 3.4` (high visibility).
  * `Lighting.Ambient = (115, 130, 165)` (prevents dark shadows on terrain).
  * `Lighting.ColorShift_Top = (200, 225, 255)` (crisp silver moonlight).

### E. UI Hierarchy in Studio
* `PlayerGui.RaceUi`:
  * `RaceMapAndJoin`: Frame with `RacePrompt` (TextLabel), `YesRaceButton` (GuiButton), `NoRaceButton` (GuiButton).
  * `RaceTimerAndRaceInProgress`: Frame with `RaceTimer` (TextLabel), `RaceInProgress` (TextLabel).
* `PlayerGui.ScreenGui`:
  * Holds HUD buttons (Store, Rebirth, Trails, Pets, Quests, Fortune, Rewards, Settings, etc.).

### F. Multiplier Stacking Engine (`MultiplierUtil.luau`)
* **Unified Multiplier Formula**:
  $$\text{TotalSpeedMultiplier} = 1 + (\text{Rebirths} \times 0.5) + \text{TrailMultiplier} + \text{ShoeMultiplier} + \text{GamepassMultiplier}$$
* **Where Multipliers Apply**:
  1. **Step Walking** (`SpeedService.luau` & `MovementController.luau`): Base speed per step multiplied by total multiplier.
  2. **Speed Orbs** (`CollectibleService.luau` & `CollectibleController.luau`): Base orb value multiplied by total multiplier with 0ms client prediction matching server payouts.
  3. **Aerial Hoops** (`ChestService.luau`): Base hoop speed reward multiplied by total multiplier.
  4. **Treadmills** (`TreadmillService.luau`): AFK speed ticks multiplied by total multiplier.

### G. TreadmillIsland AFK Speed Grind System (`TreadmillService.luau` & `TreadmillController.luau`)
* **Hierarchy**: `Workspace.TreadMillIsland.FullTreadMillArea.AllTreadmills`
* **Exact Treadmill Models in Studio**:
  1. `BlackTreadmill` (Free Starter — $2\text{ steps/sec}$, 0 Rebirths)
  2. `BlueTreadmill` (Free — $4\text{ steps/sec}$, 1 Rebirth)
  3. `GreenTreadmill` (Free — $7\text{ steps/sec}$, 3 Rebirths)
  4. `RedTreadmill` (Free — $10\text{ steps/sec}$, 6 Rebirths)
  5. `PurpleTreadmill` (Free — $15\text{ steps/sec}$, 10 Rebirths)
  6. `SilverTreadmillRobux` (Robux DevProduct — $15\text{ steps/sec}$, $2\text{x}$ efficiency)
  7. `GoldenTreadmillRobux` (Robux DevProduct — $25\text{ steps/sec}$, $2\text{x}$ efficiency)
  8. `MagentaTreadmillRobux` (Robux DevProduct — $40\text{ steps/sec}$, $3\text{x}$ efficiency)
* **Conveyor Belts**: Named `ConveyorBelt` on each treadmill model.
* **Concurrent Multi-Player Access**: Multiple players can now simultaneously grind on any treadmill without blocking each other.
* **Walk-in-Place Mechanics**: Aligns player onto the belt, locks physical translation, and loops a walk/run animation with playback speed scaled to the treadmill tier.
* **Dismount Detection**: Moving (WASD/thumbstick) or jumping immediately terminates the AFK loop, destroys the animation track, restores natural WalkSpeed, and frees the active state.
### H. TreadmillIsland Shoe Selection System (`ShoeData.luau`, `ShoePadHandler.luau` & `ShoePadController.luau`)
* **Hierarchy**: `Workspace.TreadMillIsland["FULL SHOE AREA"]["Shoe Areas"]` (`Shoe Area 1` to `Shoe Area 10`).
* **10-Tier Speed Progression**:
  1. `Shoe_1` (*Starter Sneakers*): $0\text{ Speed} \to 1.5\text{x}$ Multiplier ($+0.5\text{x}$)
  2. `Shoe_2` (*Runner Spikes*): $250\text{ Speed} \to 2.0\text{x}$ Multiplier ($+1.0\text{x}$)
  3. `Shoe_3` (*Turbo Striders*): $1,000\text{ Speed} \to 2.8\text{x}$ Multiplier ($+1.8\text{x}$)
  4. `Shoe_4` (*Plasma Dashers*): $3,500\text{ Speed} \to 3.8\text{x}$ Multiplier ($+2.8\text{x}$)
  5. `Shoe_5` (*Cyber Jets*): $10,000\text{ Speed} \to 5.0\text{x}$ Multiplier ($+4.0\text{x}$)
  6. `Shoe_6` (*Inferno Kicks*): $30,000\text{ Speed} \to 6.5\text{x}$ Multiplier ($+5.5\text{x}$)
  7. `Shoe_7` (*Lightning Boosters*): $100,000\text{ Speed} \to 8.5\text{x}$ Multiplier ($+7.5\text{x}$)
  8. `Shoe_8` (*Quantum Striders*): $350,000\text{ Speed} \to 11.0\text{x}$ Multiplier ($+10.0\text{x}$)
  9. `Shoe_9` (*Celestial Walkers*): $1,200,000\text{ Speed} \to 15.0\text{x}$ Multiplier ($+14.0\text{x}$)
  10. `Shoe_10` (*Godspeed Boots*): $5,000,000\text{ Speed} \to 21.0\text{x}$ Multiplier ($+20.0\text{x}$)
* **Dynamic 3-Tier Per-Player Pad Colors (Client-Only Rendering)**:
  * **GOLDEN (`Color3.fromRGB(255, 215, 0)`)**: The shoe currently **EQUIPPED** by the local player.
  * **LIME GREEN (`Color3.fromRGB(0, 255, 0)`)**: Shoes that are **UNLOCKED & EQUIPPABLE** ($\text{Player Speed} \ge \text{RequiredSpeed}$).
  * **RED (`Color3.fromRGB(255, 50, 50)`)**: Shoes that are **LOCKED** ($\text{Player Speed} < \text{RequiredSpeed}$).
  * **Per-Player Visibility**: Because colors are updated locally in `ShoePadController`, each player in the server sees their own progression and equipped shoe highlighted without overriding other players!
  * **Real-Time Speed Transition**: As soon as a player earns enough speed to unlock the next shoe tier, that pad immediately transitions from Red $\to$ Lime Green.
* **Unequip on Re-step**: Stepping on the currently equipped (Golden) shoe pad again unequips it back to Default sneakers and turns the pad Lime Green.
* **Locked Speed Validation**: Stepping on a Red pad triggers a red gradient toast (`🔒 Requires X Speed!`) and does not equip.
* **Auto-Unequip on Rebirth**: When a player performs a Rebirth (speed resets to 0), `RebirthService` automatically unequips their shoe back to `Default` and fires `EquipmentChanged` so all locked pads turn Red immediately.
* **Persistent Saving**: `profile.EquippedShoe` is saved in `PlayerDataService` and restored on login.

---

## 4. Player Data & Schema (`PlayerDataService.luau`)

* Utilizes `ProfileStore` (ProfileService) with automatic session locking and save queues.
* **Default Schema**:
  ```luau
  {
      Speed = 0,
      Level = 1,
      Rebirths = 0,
      Gems = 0,
      EquippedShoe = "Default",
      OwnedShoes = { ["Default"] = true },
      EquippedTrail = "None",
      OwnedTrails = { ["None"] = true },
      UnlockedWorlds = { ["MainIsland"] = true, ["TreadmillWorld"] = true },
      UnlockedTreadmills = {},
      CompletedObbyChests = {},
      DailyLogin = { CurrentDay = 1, LastClaimTimestamp = 0, Streak = 1 },
      PlaytimeRewards = { ClaimedTiers = {}, SessionStart = 0 },
      Wheel = { LastFreeSpinTimestamp = 0, AvailablePaidSpins = 0 },
      Quests = { Daily = { LastResetTimestamp = 0, List = {} }, Weekly = { LastResetTimestamp = 0, List = {} } },
      Settings = { SpeedScalePercent = 100, FOVToggle = true, MusicVolume = 100, SFXVolume = 100 },
  }
  ```

---

## 5. Next Steps & Pending Features

Refer to [pending-tasks.md](file:///Users/amanjolly/roblox_games/SpeedMonster/pending-tasks.md) for remaining tasks:
1. **Modal View Binders**:
   * `StoreModal` (Gamepasses & developer products).
   * `PetsModal` & `PacksModal` (Pet hatching, equipping, inventory).
   * `QuestsModal` (Daily and achievement quests).
   * `FortuneModal` (Daily spin wheel).
   * `RewardsModal` (Playtime gifts / daily streak).
   * `SettingsModal` (SFX/Music mute, performance toggles).
2. **Trading System**: Player-to-player pet and trail trade window.
3. **Leaderboards**: Top Speed, Most Rebirths, Most Race Wins world leaderboards.
