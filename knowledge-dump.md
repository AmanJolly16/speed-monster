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

### C. Collectibles & Level Progression
* **Orb Base Rewards & Multipliers** (`OrbConfig.luau`):
  * 🔴 **Red Orb**: **20 Speed** (scaled by player multiplier)
  * 🟠 **Orange Orb**: **15 Speed** (scaled by player multiplier)
  * 🟡 **Yellow / Gold Orb**: **10 Speed** (scaled by player multiplier)
  * 🔵 **Blue Orb**: **5 Speed** (scaled by player multiplier)
  * 💎 **Gem**: **3 Gems** (scaled ONLY by 2x Gems gamepass, unaffected by speed multipliers!)
  * **Burst Collection Feedback (`CollectibleController.luau`)**:
    * **3D In-World Burst**: Spawns an expanding neon shockwave sphere ($0.5 \to 6.0\text{ studs}$ in $0.24\text{s}$), explosive radial particle emitter burst ($24\text{ diamond sparks}$ in $360^\circ$), and dynamic lighting flash colored to the orb type.
    * **Floating Text Toast**: Clean floating text (`+{amount} Speed` / `+{amount} Gems`) in orb color with FredokaOne font and dark drop-shadow stroke.
    * **0ms Client Prediction**: Orbs hide instantaneously upon touch, play audio (`CollectingOrbs` / `CollectingGems`), and calculate accurate multiplier rewards before non-blocking server confirmation.
* **Level to Speed Progression ($1.15\text{x}$ per Level)** (`GameConfig.luau` & `MathUtil.luau`):
  * **Level 1**: Requires **$100\text{ Speed}$** (Speed $0 \to 100$)
  * **Level 2**: Requires **$115\text{ Speed}$** (Total speed to reach Level 3: $215$)
  * **Level 3**: Requires **$132\text{ Speed}$** (Total speed to reach Level 4: $347$)
  * **Rebirth Frequency**: Every **25 Levels** (`BASE_LEVEL_CAP = 25`, `LEVEL_CAP_PER_REBIRTH = 25`).
  * **General Formula**: $\text{SpeedForLevel}(L) = \lfloor 100 \times 1.15^{L-1} \rfloor$
  * **Total Speed Formula**: $\text{TotalSpeed}(L) = \lfloor 100 \times \frac{1.15^{L-1} - 1}{0.15} \rfloor$
* **Physical WalkSpeed Progression (`MathUtil.calculateWalkSpeed`)**:
  * **Initial Speed**: **$6\text{ WalkSpeed}$** (Starts off slow and deliberate).
  * **Early Game ($< 50\text{k Speed}$)**: $\text{Base} + \sqrt{\text{Speed}} \times 0.45$.
  * **High Tier ($1\text{M} \to 1\text{B+ Speed}$)**: Smooth logarithmic expansion with distinct **$+130\text{ WalkSpeed}$** steps per $10\text{x}$ order of magnitude:
    * $1\text{M Speed} \to \mathbf{275\text{ WalkSpeed}}$
    * $10\text{M Speed} \to \mathbf{405\text{ WalkSpeed}}$
    * $100\text{M Speed} \to \mathbf{535\text{ WalkSpeed}}$
    * $1\text{B Speed} \to \mathbf{665\text{ WalkSpeed}}$
  * **Max WalkSpeed Cap**: $\mathbf{1,000\text{ WalkSpeed}}$.

### D. Day & Night Lighting Cycle (`DayNightService.luau`)
* **Timing**: **3 minutes Day / 3 minutes Night** ($360\text{s}$ full cycle).
* **Night Illumination**:
  * `Lighting.Brightness = 2.6 - 3.4` (high visibility).
  * `Lighting.Ambient = (115, 130, 165)` (prevents dark shadows on terrain).
  * `Lighting.ColorShift_Top = (200, 225, 255)` (crisp silver moonlight).

### E. UI Hierarchy & Persistent Feedback Engine
* `PlayerGui.SpeedMonsterFeedbackGui`:
  * **Dedicated Feedback Layer**: Persistent `ScreenGui` (`ResetOnSpawn = false`, `DisplayOrder = 999`, `IgnoreGuiInset = true`).
  * Houses `StepFeedbackContainer` which displays all floating reward numbers (+Speed, +Gems, +Hoops) and gradient pill toasts with absolute visual priority over all modal dialogs, race screens, and respawn cycles.
* `PlayerGui.RaceUi`:
  * `RaceMapAndJoin`: Frame with `RacePrompt` (TextLabel), `YesRaceButton` (GuiButton), `NoRaceButton` (GuiButton).
  * `RaceTimerAndRaceInProgress`: Frame with `RaceTimer` (TextLabel), `RaceInProgress` (TextLabel).
* `PlayerGui.ScreenGui`:
  * Holds HUD buttons (Store, Rebirth, Trails, Pets, Quests, Fortune, Rewards, Settings, etc.).

### F. Multiplier Stacking Engine (`MultiplierUtil.luau`)
* **Multiplicative Stacking Mode (`USE_MULTIPLICATIVE_STACKING = true`)**:
  $$\text{TotalSpeedMultiplier} = \text{RebirthMult} \times \text{ShoeMult} \times \text{TrailMult} \times \text{GamepassMult} \times \text{PotionMult} \times \text{FriendMult} \times \text{EventMult}$$
  * *Example*: $2.0\text{x}$ (Rebirth) $\times 5.0\text{x}$ (Shoe) $\times 3.0\text{x}$ (Trail) = $\mathbf{30.0\text{x}\text{ Total}}$!
* **Where Multipliers Apply**:
  1. **Step Walking** (`SpeedService.luau` & `MovementController.luau`): Base speed per step multiplied by total multiplier.
  2. **Speed Orbs** (`CollectibleService.luau` & `CollectibleController.luau`): Base orb value multiplied by total multiplier with 0ms client prediction matching server payouts.
  3. **Gem Orbs** (`CollectibleService.luau` & `CollectibleController.luau`): Base gem value ($\times 2$ if 2x Gems gamepass owned).
  4. **Aerial Hoops** (`ChestService.luau`): Base hoop speed reward multiplied by total multiplier.
  5. **Treadmills** (`TreadmillService.luau`): AFK speed ticks multiplied by total multiplier.

### G. TreadmillIsland AFK Speed Grind System (`TreadmillService.luau` & `TreadmillController.luau`)
* **Hierarchy**: `Workspace.TreadMillIsland.FullTreadMillArea.AllTreadmills`
* **Exact Treadmill Models in Studio (Left to Right)**:
  1. `GreenTreadmill` (Free Starter — **$1\text{x}$ Multiplier**, $2\text{ steps/sec}$, 0 Rebirths)
  2. `BlueTreadmill` (Free — **$2\text{x}$ Multiplier**, $4\text{ steps/sec}$, 1 Rebirth)
  3. `RedTreadmill` (Free — **$4\text{x}$ Multiplier**, $6\text{ steps/sec}$, 3 Rebirths)
  4. `BlackTreadmill` (Free — **$6\text{x}$ Multiplier**, $8\text{ steps/sec}$, 6 Rebirths)
  5. `PurpleTreadmill` (Free — **$10\text{x}$ Multiplier**, $12\text{ steps/sec}$, 10 Rebirths)
  6. `SilverTreadmillRobux` (Robux DevProduct — **$5\text{x}$ Multiplier**, $15\text{ steps/sec}$, 99 R$)
  7. `MagentaTreadmillRobux` / Pink (Robux DevProduct — **$20\text{x}$ Multiplier**, $25\text{ steps/sec}$, 249 R$)
  8. `GoldenTreadmillRobux` (Robux DevProduct — **$50\text{x}$ Multiplier**, $40\text{ steps/sec}$, 499 R$)
* **Conveyor Belts**: Named `ConveyorBelt` on each treadmill model.
* **Concurrent Multi-Player Access**: Multiple players can now simultaneously grind on any treadmill without blocking each other.
* **Walk-in-Place Mechanics**: Aligns player onto the belt, locks physical translation and velocity damping, and loops a walk/run animation with playback speed scaled to the treadmill tier.
* **Batched Tick Processing**: High-frequency steps (up to 40 steps/sec) are batched server-side and client-side to prevent network packet drops, remote queue saturation, and UI freeze.
* **2-Way State Synchronization**: Server-initiated dismounts immediately fire `RequestTreadmillDismount` to the client so client and server states never drift or desync.
* **Dismount Detection**: Moving (WASD/thumbstick) or jumping immediately terminates the AFK loop, destroys the animation track, restores natural WalkSpeed, and frees the active state.
### H. TreadmillIsland Shoe Selection System (`ShoeData.luau`, `ShoePadHandler.luau` & `ShoePadController.luau`)
* **Hierarchy**: `Workspace.TreadMillIsland["FULL SHOE AREA"]["Shoe Areas"]` (`Shoe Area 1` to `Shoe Area 10` for physical pads + Auto-Equip tiers 11 to 20).
* **20-Tier Multiplier & Speed Progression**:
  1. `Shoe_1` (*Starter Sneakers*): **$1\text{x}$ Multiplier** — Free ($0\text{ Speed}$)
  2. `Shoe_2` (*Runner Spikes*): **$2\text{x}$ Multiplier** — $100\text{ Speed}$
  3. `Shoe_3` (*VIP Turbo Striders*): **$4\text{x}$ Multiplier** — Robux
  4. `Shoe_4` (*Plasma Dashers*): **$5\text{x}$ Multiplier** — $500\text{ Speed}$
  5. `Shoe_5` (*Cyber Jets*): **$10\text{x}$ Multiplier** — $2,000\text{ Speed}$ ($2\text{k}$)
  6. `Shoe_6` (*Inferno Kicks*): **$25\text{x}$ Multiplier** — $10,000\text{ Speed}$ ($10\text{k}$)
  7. `Shoe_7` (*Lightning Boosters*): **$50\text{x}$ Multiplier** — $25,000\text{ Speed}$ ($25\text{k}$)
  8. `Shoe_8` (*Quantum Striders*): **$100\text{x}$ Multiplier** — $50,000\text{ Speed}$ ($50\text{k}$)
  9. `Shoe_9` (*Celestial Walkers*): **$250\text{x}$ Multiplier** — $250,000\text{ Speed}$ ($250\text{k}$)
  10. `Shoe_10` (*Godspeed Boots*): **$500\text{x}$ Multiplier** — $1,000,000\text{ Speed}$ ($1\text{M}$)
  11. `Shoe_11` (*Sonic Striders*): **$800\text{x}$ Multiplier** — $10,000,000\text{ Speed}$ ($10\text{M}$)
  12. `Shoe_12` (*Hyper Voiders*): **$1,500\text{x}$ Multiplier** — $100,000,000\text{ Speed}$ ($100\text{M}$)
  13. `Shoe_13` (*Galaxy Runners*): **$3,000\text{x}$ Multiplier** — $1,000,000,000\text{ Speed}$ ($1\text{B}$)
  14. `Shoe_14` (*Solar Jets*): **$7,500\text{x}$ Multiplier** — $10,000,000,000\text{ Speed}$ ($10\text{B}$)
  15. `Shoe_15` (*Supernova Boosters*): **$20,000\text{x}$ Multiplier** — $100,000,000,000\text{ Speed}$ ($100\text{B}$)
  16. `Shoe_16` (*Chronos Walkers*): **$70,000\text{x}$ Multiplier** — $1,000,000,000,000\text{ Speed}$ ($1\text{T}$)
  17. `Shoe_17` (*Infinity Kicks*): **$250,000\text{x}$ Multiplier** — $10,000,000,000,000\text{ Speed}$ ($10\text{T}$)
  18. `Shoe_18` (*Overlord Striders*): **$1,000,000\text{x}$ Multiplier** — $100,000,000,000,000\text{ Speed}$ ($100\text{T}$)
  19. `Shoe_19` (*Omni Dashers*): **$4,500,000\text{x}$ Multiplier** — $1,000,000,000,000,000\text{ Speed}$ ($1\text{Q}$)
  20. `Shoe_20` (*Titanium God Boots*): **$20,000,000\text{x}$ Multiplier** — $10,000,000,000,000,000\text{ Speed}$ ($10\text{Q}$)
* **Trails Progression (`TrailData.luau` & `TrailsViewBinder.luau`)**:
  1. `GreenTrail`: **$2\text{x}$ Multiplier** — $100\text{ Gems}$
  2. `BlueTrail`: **$3\text{x}$ Multiplier** — $500\text{ Gems}$
  3. `RedTrail`: **$5\text{x}$ Multiplier** — $1,000\text{ Gems}$ ($1\text{k}$)
  4. `BlackTrail`: **$8\text{x}$ Multiplier** — $5,000\text{ Gems}$ ($5\text{k}$)
  5. `PurpleTrail`: **$12\text{x}$ Multiplier** — $15,000\text{ Gems}$ ($15\text{k}$)
  6. `RainbowTrail`: **$25\text{x}$ Multiplier** — $50,000\text{ Gems}$ ($50\text{k}$)
* **Auto-Equip Best Shoe Mechanic**:
  * As soon as a player earns enough speed to unlock a higher-tier shoe (or purchases a Robux shoe), `EquipmentService` immediately auto-equips the best available shoe and notifies the client with an **`⚡ AUTO-EQUIPPED BEST SHOE`** toast notification!
* **Dynamic 3-Tier Per-Player Pad Colors (Client-Only Rendering)**:
  * **GOLDEN (`Color3.fromRGB(255, 215, 0)`)**: The shoe currently **EQUIPPED** by the local player.
  * **LIME GREEN (`Color3.fromRGB(0, 255, 0)`)**: Shoes that are **UNLOCKED & EQUIPPABLE** ($\text{Player Speed} \ge \text{RequiredSpeed}$).
  * **RED (`Color3.fromRGB(255, 50, 50)`)**: Shoes that are **LOCKED** ($\text{Player Speed} < \text{RequiredSpeed}$).
  * **Per-Player Visibility**: Because colors are updated locally in `ShoePadController`, each player in the server sees their own progression and equipped shoe highlighted without overriding other players!
* **Unequip on Re-step**: Stepping on the currently equipped (Golden) shoe pad again unequips it back to Default sneakers and turns the pad Lime Green.
* **Auto-Unequip on Rebirth**: When a player performs a Rebirth (speed resets to 0), `RebirthService` automatically unequips their shoe back to `Default` and fires `EquipmentChanged` so all locked pads turn Red immediately.
* **Persistent Saving**: `profile.EquippedShoe` is saved in `PlayerDataService` and restored on login.

### I. Aerial Hoops Color-Tiered Rewards & Calibrated Jumping
* **Color-Tiered Base Rewards**:
  * **Orange Hoops**: **+150 Speed** (`Color3.fromRGB(255, 140, 0)`)
  * **Blue / Light Blue Hoops**: **+200 Speed** (`Color3.fromRGB(0, 190, 255)`)
  * **Green Hoops**: **+400 Speed** (`Color3.fromRGB(0, 255, 100)`)
  * **Purple Hoops**: **+600 Speed** (`Color3.fromRGB(185, 60, 255)`)
* **Billboard Display Distances & Sleek Sizing**:
  * **Sleek Compact Size**: Reduced to `(0, 130, 0, 36)` with $3.0\text{px}$ crisp border outline, sitting neatly in the hoop center.
  * **Ready State**: `+X Speed` displayed in matching hoop theme color at an island-wide **$300\text{ stud}$** view distance so runners can easily see and target aerial jumps from anywhere on the map.
  * **Cooldown State**: Live countdown (`5:00` $\to$ `0:00`) visible at **$140\text{ studs}$**.
* **Calibrated Jump Physics**:
  * `MAX_JUMP_HEIGHT` maintained at $\mathbf{120\text{ studs}}$ with `JUMP_SCALING_FACTOR = 0.20` and `MAX_JUMP_POWER = 280` so jump increases moderately and steadily per speed gain while preserving the high max ceiling.
  * Ramp lip jump impulse calibrated to $\max 140\text{ studs}$.

### J. Daily & Weekly Quests System (`QuestData.luau`, `QuestService.luau` & `QuestsViewBinder.luau`)
* **Hierarchy**: `PlayerGui.ScreenGui.QuestsPanel` with `QuestContainer` and `RewardCotainer` under `ScrollingFrame`.
* **Dynamic Instantiation**: Clones `ReplicatedStorage.UiElements.Quest` and `UiElements.Reward` (with fallback to Studio panel templates).
* **Categories & Specifications**:
  * **Daily Quests (24-Hour Expiration)**:
    1. `daily_hoops_30` (*Ring Collector*): **30 Hoops** $\to$ **750 Gems**
    2. `daily_speed_50k` (*Speed Runner*): **50k Speed** $\to$ **750 Gems**
    3. `daily_ramps_30` (*Ramp Jumper*): **30 Speed Ramps** $\to$ **500 Gems**
    4. `daily_races_3` (*Race Competitor*): **3 Races** $\to$ **250 Gems**
    5. `daily_playtime_20m` (*Dedicated Runner*): **20 Mins** $\to$ **1,000 Gems**
  * **Weekly Quests (7-Day Expiration)**:
    1. `weekly_hoops_250` (*Master Ring Collector*): **250 Hoops** $\to$ **5,000 Gems**
    2. `weekly_speed_500k` (*Supersonic Sprinter*): **500k Speed** $\to$ **5,000 Gems**
    3. `weekly_ramps_250` (*Master Ramp Jumper*): **250 Speed Ramps** $\to$ **3,000 Gems**
    4. `weekly_races_25` (*Champion Racer*): **25 Races** $\to$ **1,500 Gems**
    5. `weekly_playtime_120m` (*Marathon Legend*): **120 Mins** $\to$ **8,000 Gems**
* **Automated Event Tracking**:
  * Tracks Speed Gained (`SpeedService.SpeedGained`), Hoops (`ChestService.HoopPassed`), Ramps (`WorldRemotes.RampLaunched`), Races (`RaceService.PlayerParticipatedInRace`), and Playtime (server 60s ticker).
* **Interactive UI**:
  * Orange `Daily` and Purple `Weekly` toggle tabs with live `23:59:59` / `6d 23h 59m` countdown timers.
  * 3-state `Collect` buttons: *Disabled* (Muted), *Ready to Claim* (Vibrant Green with bounce animation), and *Claimed* (Gray).
  * Plays celebration sound and triggers `StepFeedbackViewBinder:DisplayGradientPillToast` upon reward claim.

### K. Data-Driven Auras & Multiplier System (`AuraData.luau` & `EquipmentService.luau`)
* **Default State**: Players start with `EquippedAura = "None"` (No aura attached by default).
* **Speed Multipliers & Catalog**:
  1. `None`: Base $1.0\text{x}$ (Free)
  2. `GreenAura` (*Emerald Surge*): $+2.0\text{x}$ Multiplier ($250\text{ Gems}$) — Luminous Neon Emerald highlight & plasma.
  3. `BlueAura` (*Sapphire Frost*): $+3.5\text{x}$ Multiplier ($1,000\text{ Gems}$) — Sub-zero Azure Blizzard plasma.
  4. `RedAura` (*Inferno Blaze*): $+6.0\text{x}$ Multiplier ($3,500\text{ Gems}$) — Volcanic Crimson Flame.
  5. `PurpleAura` (*Void Singularity*): $+12.0\text{x}$ Multiplier ($12,000\text{ Gems}$) — Cosmic Shadow Plasma.
  6. `GoldenAura` (*Solar Radiance*): $+25.0\text{x}$ Multiplier ($35,000\text{ Gems}$) — Celestial Solar Radiance.
  7. `DiamondAura` (*Celestial Prism*): $+60.0\text{x}$ Multiplier ($100,000\text{ Gems}$) — Crystalline Prism Starlight.
  8. `DarkMatterAura` (*Quantum Supernova*): $+150.0\text{x}$ Multiplier ($350,000\text{ Gems}$) — Singularity Obsidian/Violet Void.
* **Stacking Engine**: Integrated into `MultiplierUtil.calculateTotalSpeedMultiplier` with full Multiplicative/Additive support.
* **Server Authority**: Attached via `EquipmentService:_applyAura(character, auraId)` on character spawn/respawn.

### L. Fortune Wheel (Spin the Wheel) Engine (`WheelService.luau`, `WheelController.luau`, `WheelViewBinder.luau`)
* **6-Slot Drop Table (`MonetizationConfig.luau`)**:
  1. `Slot 1` ($0^\circ$ / Top): **$+5\text{K STEPS}$** (Cyan, $25\text{ wt}$)
  2. `Slot 2` ($60^\circ$ / Top-Right): **$\text{OP AURA (Inferno)}$** (Red, $5\text{ wt}$)
  3. `Slot 3` ($120^\circ$ / Bottom-Right): **$+1\text{K GEMS}$** (Royal Blue, $25\text{ wt}$)
  4. `Slot 4` ($180^\circ$ / Bottom): **$+500\text{ STEPS}$** (Blue, $30\text{ wt}$)
  5. `Slot 5` ($240^\circ$ / Bottom-Left): **$\mathbf{+35K\text{ GEMS (Jackpot)}}$** (Gold, $2\text{ wt}$)
  6. `Slot 6` ($300^\circ$ / Top-Left): **$+5\text{K GEMS}$** (Purple, $13\text{ wt}$)
* **Physics & Deceleration**:
  * $6\text{ full revolutions} + \text{Target Angle} + \text{micro-jitter}$ executed via `TweenInfo(5.0s, Cubic, Out)` angular deceleration.
  * Real-time needle ticking with kickback animation ($-18^\circ$) and sound effect (`ClickOnUi`) whenever passing slice pegs.
* **Cooldown & 2-Phase Deferred Prize Payout**:
  * 4-hour free spin cooldown with live countdown timer label (`Free Spin in: 03:59:59`).
  * Instant free spin notification badge on HUD button.
  * **2-Phase Spin Lifecycle**: Cooldown/spin is consumed on initial click, but reward stats (Gems, Speed, Level, Spins) are strictly applied **when the spin deceleration finishes and the celebration popup pops up** via `RetentionRemotes.ClaimWheelPrize`. Disconnect fallback ensures pending prizes are never lost.
* **Studio / Testing Commands**:
  * `/spin` or `/freespin`: Instantly resets the 4-hour cooldown and adds $+5$ available extra spins for testing!
  * `/gems`: Grants $+50,000\text{ Gems}$.
  * `/max`: Sets max level.
  * `/reset` or `/nuke`: Clears player profile to default.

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
