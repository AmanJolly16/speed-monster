# Phase 3 Walkthrough: World Mechanics, Collectibles, Ramps, Hoops & AFK Treadmills

Phase 3 of **SpeedMonster** has been implemented and validated with Rojo.

---

## 1. Summary of Changes

### Shared Layer (`src/shared`)
* **[WorldConfig.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Config/WorldConfig.luau)**: Data-driven configuration for worlds (`MainIsland`, `TreadmillWorld`, `CyberCity`), treadmill tiers, collectible definitions (`SpeedOrb_Small`, `SpeedOrb_Large`, `GemCrystal_Small`, `GemCrystal_Large`), launch speeds, and obby chest settings.
* **[WorldRemotes.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Utility/Network/WorldRemotes.luau)**: Centralized network contracts for `TeleportWorld`, `ClaimCollectible`, `ClaimChest`, `TreadmillState`, `HoopPassed`, `CollectibleSpawned`, and `CollectibleCollected`.

### Server Backend (`src/server`)
* **[WorldService.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Services/WorldService.luau)**: Rebirth requirement gates and player teleports across worlds/zones.
* **[TreadmillService.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Services/TreadmillService.luau)**: Authoritative AFK treadmill loop awarding passive speed multipliers every $0.5\text{s}$.
* **[CollectibleService.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Services/CollectibleService.luau)**: Proximity validation ($\le 15$ studs), dynamic cooldown respawn timers, and speed/gem payouts.
* **[ChestService.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Services/ChestService.luau)**: Obby intermediate checkpoint validation, 12-hour chest cooldowns, and aerial hoop pass rewards.
* **[init.server.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/init.server.luau)**: Updated server bootstrapper.

### Client Frontend (`src/client`)
* **[WorldController.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/Controllers/WorldController.luau)**: Manages world portal navigation and treadmill pad detection.
* **[CollectibleController.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/Controllers/CollectibleController.luau)**: Renders smooth sine-wave floating ($\sin(t)$), rotating animation, and handles touch collection with debounce.
* **[RampAndHoopController.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/Controllers/RampAndHoopController.luau)**: Manages physics speed ramp launches, jump-timing Super Boosts ($1.5\times$), and aerial hoop collision detection.
* **[init.client.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/init.client.luau)**: Updated client bootstrapper.

---

## 2. Verification Results

### Build Verification
- Ran `rojo build -o test.rbxl` $\rightarrow$ **Success** (zero syntax/type errors, all remote contracts, and services resolved).

---

## 3. How to Test Phase 3 in Roblox Studio

1. In your terminal, start Rojo:
   ```bash
   rojo serve
   ```
2. In Roblox Studio, connect with the Rojo plugin.
3. **Setting Up Map Elements (Tags via CollectionService / Tag Editor)**:
   - **Collectible**: Create a Neon sphere/gem part, add Tag `"Collectible"`, add Attribute `CollectibleType = "SpeedOrb_Small"`.
   - **Speed Ramp**: Create a wedge part, add Tag `"SpeedRamp"`.
   - **Aerial Hoop**: Create a ring/cylinder part in the air, add Tag `"AerialHoop"`.
   - **Treadmill Pad**: Create a pad in the treadmill area, add Tag `"TreadmillPad"`, add Attribute `Tier = 1`.
   - **World Portal**: Create a portal archway part, add Tag `"WorldPortal"`, add Attribute `TargetWorld = "TreadmillWorld"`.
4. Press **Play (F5)**:
   - **Collectibles**: Watch the orb gently float up and down and rotate. Walk through it $\rightarrow$ it disappears, awards Speed, and respawns after 5 seconds.
   - **Speed Ramps**: Run onto a ramp $\rightarrow$ get launched into the air. Time your jump right before the edge to get a **Super Launch** into the sky.
   - **Aerial Hoops**: Fly through the hoop $\rightarrow$ gain bonus Speed and Gems.
   - **AFK Treadmill**: Step onto a treadmill $\rightarrow$ your character automatically gains speed without moving!
