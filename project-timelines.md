# SpeedMonster - Features Breakdown & Project Delivery Plan

---

## 1. Feature Breakdown & Difficulty Rating

Each feature is evaluated based on architectural complexity, server-client synchronization, anti-cheat validation, and asset integration requirements.

| Feature ID | Feature Name | Category | Description | Difficulty Rating | Estimated Effort |
|---|---|---|---|---|---|
| **F-01** | **Service-Controller Architecture & Remotes** | Core Architecture | Modular singletons for Server and Client, Dependency Registry, centralized `Remotes.luau`. | 🟡 **Medium (3/5)** | 1 - 2 Days |
| **F-02** | **ProfileStore Data Persistence** | Data Layer | Session-locking, auto-saving, schema migrations, client data replication. | 🟡 **Medium (3/5)** | 2 Days |
| **F-03** | **Authoritative Step & Speed Gain Engine** | Gameplay Core | Client movement heartbeat + Server velocity validation to award speed points per step. | 🔴 **High (4/5)** | 2 - 3 Days |
| **F-04** | **WalkSpeed Scaling & Speed Damping Slider** | Gameplay Core | Mathematical formula mapping speed stat to physical walkspeed + 1%-100% comfort setting. | 🟢 **Low (2/5)** | 1 Day |
| **F-05** | **Dynamic Camera FOV & Visual Speed Effects** | Client / FX | Velocity-based smooth camera FOV tweening (70 to 105) and speed lines / wind audio. | 🟢 **Low (2/5)** | 1 Day |
| **F-06** | **Leveling & Exponential Curve** | Progression | XP/Speed thresholds calculation, dynamic Level bar updates. | 🟢 **Low (2/5)** | 1 Day |
| **F-07** | **Rebirth System & Multipliers** | Progression | Max Level cap check, stat reset, permanent multiplier increment (+50%/rebirth), gem rewards. | 🟡 **Medium (3/5)** | 1 - 2 Days |
| **F-08** | **Extensible World & Portal System** | World Engine | Data-driven zones (`WorldConfig.luau`), teleport portals, rebirth requirement checks. | 🟡 **Medium (3/5)** | 1 - 2 Days |
| **F-09** | **AFK Treadmill World** | World Engine | Treadmill stations with rebirth tiers, periodic tick loop awarding passive speed multipliers. | 🟡 **Medium (3/5)** | 1 - 2 Days |
| **F-10** | **Floating Collectibles (Orbs & Gems)** | World Engine | Server-managed spawners, client-side bobbing/glow rendering, touch validation & respawn timers. | 🟡 **Medium (3/5)** | 2 Days |
| **F-11** | **Speed Ramps & Aerial Hoops** | World Engine | Physics launch pads (impulse vectors), jump timing boost, aerial ring pass detection & combos. | 🔴 **High (4/5)** | 2 - 3 Days |
| **F-12** | **Shoe Floor Pads & Equipment System** | Equipment | Red/Green floor pads, speed requirement checks, shoe multiplier stacking, character attachments. | 🟡 **Medium (3/5)** | 2 Days |
| **F-13** | **Trail Shop & Cosmetic System** | Equipment | Gem-purchasable trails, beam/particle visual attachments to character, multiplier bonuses. | 🟡 **Medium (3/5)** | 1 - 2 Days |
| **F-14** | **Obby Courses & Treasure Chests** | World Engine | Anti-skip checkpoint tracking, completion chests with 12-24h cooldowns and gem payouts. | 🟡 **Medium (3/5)** | 1 - 2 Days |
| **F-15** | **Multiplayer Race Event Engine** | Multiplayer | Periodic 5-min race scheduler, join popup (30s), lobby countdown barrier (10s), 60s race timer. | 🔴 **High (4/5)** | 3 - 4 Days |
| **F-16** | **Race Waypoints, Finish Line & Payouts** | Multiplayer | Checkpoint validation, instant finisher teleport, timeout teleport back, tiered gem rewards (1st-3rd). | 🔴 **High (4/5)** | 2 - 3 Days |
| **F-17** | **7-Day Login Streak Matrix** | Retention | Daily login tracking, streak progression, 7-day cyclical reward calendar with exclusive gear. | 🟢 **Low (2/5)** | 1 Day |
| **F-18** | **Session Playtime Timed Rewards** | Retention | In-session playtime tracker (2m, 5m, 10m, 15m, 30m, 60m), claimable milestones, disconnect reset. | 🟢 **Low (2/5)** | 1 Day |
| **F-19** | **Daily & Weekly Quest Engine** | Retention | Progress tracking for steps, orbs, races, hoops; 24h & 7d automated reset schedules; gem rewards. | 🟡 **Medium (3/5)** | 2 - 3 Days |
| **F-20** | **Spin the Wheel System** | Monetization | 4-hour free spin cooldown, Robux paid spins, weighted RNG drop table, interactive spinning UI. | 🟡 **Medium (3/5)** | 2 Days |
| **F-21** | **Gamepasses & Developer Products** | Monetization | `MarketplaceService` integration (2x Speed, 2x Gems, Auto-Rebirth, VIP tag, Gem packs). | 🟡 **Medium (3/5)** | 1 - 2 Days |
| **F-22** | **ScreenGui HUD & Modal Controller Bindings** | UI / UX | Binding Roblox Studio ScreenGuis to Luau controllers (HUD, Shops, Inventory, Settings, Alerts). | 🟡 **Medium (3/5)** | 3 - 4 Days |
| **F-23** | **Anti-Cheat & Security Hardening** | Security | Server-side sanity checks for speed hacking, teleport exploits, and remote spamming. | 🔴 **High (4/5)** | 2 Days |

---

## 2. Phased Project Delivery Plan

```mermaid
gantt
    title SpeedMonster Delivery Timeline
    dateFormat  YYYY-MM-DD
    section Phase 1: Core Architecture & Movement
    Architecture & ProfileStore Setup (F-01, F-02)        :p1_1, 2026-09-01, 3d
    Step Tracking, WalkSpeed & Camera FOV (F-03, F-04, F-05):p1_2, after p1_1, 3d
    section Phase 2: Progression & Economy
    Leveling & Rebirth System (F-06, F-07)                :p2_1, after p1_2, 3d
    Equipment (Shoes & Trails) System (F-12, F-13)        :p2_2, after p2_1, 3d
    section Phase 3: World & Environment
    Collectibles (Orbs/Gems) & Obbies (F-10, F-14)        :p3_1, after p2_2, 3d
    Speed Ramps, Hoops & AFK Treadmills (F-08, F-09, F-11):p3_2, after p3_1, 4d
    section Phase 4: Multiplayer Races
    Race Matchmaker, Lobby & Barrier (F-15)               :p4_1, after p3_2, 4d
    Race Validation, Checkpoints & Payouts (F-16)         :p4_2, after p4_1, 3d
    section Phase 5: Retention & Monetization
    Daily Login & Playtime Rewards (F-17, F-18)           :p5_1, after p4_2, 2d
    Quests Engine & Spin the Wheel (F-19, F-20)           :p5_2, after p5_1, 4d
    Gamepasses & DevProducts (F-21)                       :p5_3, after p5_2, 2d
    section Phase 6: UI Polish & Audio
    Studio ScreenGui Bindings & HUD (F-22)                :p6_1, after p5_3, 4d
    Audio, VFX & Settings Controller                      :p6_2, after p6_1, 2d
    section Phase 7: QA, Anti-Cheat & Release
    Security Hardening & Stress Testing (F-23)            :p7_1, after p6_2, 3d
    Alpha/Beta Testing & Launch Readiness                 :p7_2, after p7_1, 2d
```

---

## 3. Detailed Milestone Descriptions

### 🎯 Milestone 1: Core Foundation & Movement (Week 1)
* **Goal**: Establish clean server-client structure, secure persistent player profiles with ProfileStore, and complete the core movement/step loop.
* **Deliverables**:
  - `src/shared/Types/PlayerTypes.luau` & `GameConfig.luau`
  - `src/server/Services/PlayerDataService.luau` (ProfileStore integration)
  - `src/server/Services/SpeedService.luau` (step detection & validation)
  - `src/client/Controllers/MovementController.luau` (WalkSpeed mapping, FOV, 1-100% damping slider)
* **Success Criteria**: Stepping moves the character, increments speed stat, increases walkspeed dynamically, saves data reliably on leave, and allows damping via settings.

---

### 🎯 Milestone 2: Progression, Rebirths & Gear (Week 2)
* **Goal**: Implement the simulator progression loop and equipment multipliers.
* **Deliverables**:
  - `LevelService.luau` (XP curve, level caps)
  - `RebirthService.luau` (rebirth flow, multiplier boost, gem bonus)
  - `EquipmentService.luau` (Shoe & Trail purchases, multiplier stacking)
  - Floor unlock pads (Red/Green state transitions)
* **Success Criteria**: Players level up from speed, hit level caps, rebirth to increase caps and multipliers, and purchase shoes/trails that boost speed gains.

---

### 🎯 Milestone 3: World Mechanics & AFK Farming (Week 3)
* **Goal**: Populate the world with interactive mechanics, active gameplay incentives, and AFK zones.
* **Deliverables**:
  - `CollectibleService.luau` & `CollectibleController.luau` (Speed Orbs & Gem Crystals with client visual bobbing/glow)
  - `WorldService.luau` & `TreadmillService.luau` (AFK Treadmill world with Rebirth tier gates)
  - Speed Ramps with impulse physics and aerial hoop detection
  - Obby checkpoint system and timed treasure chests
* **Success Criteria**: Orbs/gems respawn cleanly; treadmills award passive speed according to rebirth tier; speed ramps launch players through hoops smoothly.

---

### 🎯 Milestone 4: Multiplayer Race Minigame (Week 4)
* **Goal**: Build the real-time multiplayer race event.
* **Deliverables**:
  - `RaceService.luau` (matchmaking scheduler, countdown timers, barrier lowering)
  - `RaceController.luau` (join popup, barrier client effects, race progress UI)
  - Checkpoint verification & finish line trigger
  - Instant winner teleport & DNF timeout handling
* **Success Criteria**: 5-minute automated race cycles prompt all players; players teleport to lobby; countdown barrier releases racers; podium results award gems accurately.

---

### 🎯 Milestone 5: Retention, Quests & Monetization (Week 5)
* **Goal**: Implement engagement systems that drive daily returns, long sessions, and monetization.
* **Deliverables**:
  - `RewardService.luau` (7-day cyclical login rewards + session playtime rewards)
  - `QuestService.luau` (24h Daily and 7d Weekly quests)
  - `WheelService.luau` (4-hour free spin + paid Robux spins with weighted probabilities)
  - `MonetizationService.luau` (`MarketplaceService` gamepasses: 2x Speed, 2x Gems, Auto-Rebirth, VIP)
* **Success Criteria**: Timers tick accurately; daily/weekly quests update on actions; wheel spins randomly award items; gamepasses apply multipliers on purchase.

---

### 🎯 Milestone 6: UI Bindings, Visual Polish & Audio (Week 6)
* **Goal**: Connect all Studio ScreenGui interfaces and add audiovisual polish.
* **Deliverables**:
  - `UIController.luau` with modular view binders (HUD, Shops, Inventory, Quests, Wheel, Settings)
  - Tweened modal animations (popups, smooth open/close)
  - `AudioController.luau` (footstep sounds, pickup chimes, level up fanfares, wind rush audio)
  - Particle effects for trails, ramps, hoops, and rebirths
* **Success Criteria**: Complete, cohesive UI and audiovisual feedback for every gameplay action.

---

### 🎯 Milestone 7: Anti-Cheat, QA & Production Launch (Week 7)
* **Goal**: Security audits, stress testing, edge case handling, and deployment readiness.
* **Deliverables**:
  - Server validation audits (speed clipping, remote event spam, checkpoint bypasses)
  - Network stress tests (20+ concurrent players in race events)
  - Production DataStore validation & migration tests
* **Success Criteria**: Zero duplicate item vulnerabilities, no exploit bypasses in races/orbs, smooth 60 FPS performance on PC, Mobile, and Console.
