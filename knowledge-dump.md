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

---

## 4. Player Data & Schema (`PlayerDataService.luau`)

* Utilizes `ProfileStore` (ProfileService) with automatic session locking and save queues.
* **Default Schema**:
  ```luau
  {
      Speed = 10,
      Gems = 0,
      Rebirths = 0,
      Level = 1,
      Exp = 0,
      RacesWon = 0,
      RacesCompleted = 0,
      EquippedShoe = "Default",
      EquippedTrail = "None",
      Inventory = {
          Shoes = { "Default" },
          Trails = {},
          Pets = {},
      },
      Settings = {
          MuteMusic = false,
          MuteSFX = false,
          LowGraphics = false,
      },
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
