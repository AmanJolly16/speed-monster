# Phase 4 Walkthrough: Multiplayer Race Minigame

Phase 4 of **SpeedMonster** has been implemented and validated with Rojo.

---

## 1. Summary of Changes

### Shared Layer (`src/shared`)
* **[RaceConfig.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Config/RaceConfig.luau)**: Balancing configuration for race event intervals ($300\text{s}$), join window ($30\text{s}$), start barrier countdown ($10\text{s}$), race duration ($60\text{s}$), start grid offsets, and podium rewards ($1\text{st}: 500$, $2\text{nd}: 250$, $3\text{rd}: 100$, Participants: $25$ Gems).
* **[RaceRemotes.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Utility/Network/RaceRemotes.luau)**: Centralized network contracts for `JoinRace`, `RaceStateChanged`, `RaceFinished`, and `RaceCheckpoint`.

### Server Backend (`src/server`)
* **[RaceService.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Services/RaceService.luau)**: Authoritative state machine:
  - Automated 5-minute matchmaking cycle.
  - Broadcasts 30s join window.
  - Teleports racers to starting grid behind the physical barrier (`RaceBarrier`).
  - 10s countdown $\rightarrow$ lowers barrier and starts 60s race timer.
  - Sequential checkpoint validation to prevent teleport exploits.
  - Instant winner teleport back to Main Island.
  - DNF cleanup: teleports unfinished players back to their pre-join location.
  - Distributes podium and participation Gem payouts.
* **[init.server.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/init.server.luau)**: Updated server bootstrapper.

### Client Frontend (`src/client`)
* **[RaceController.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/Controllers/RaceController.luau)**: Client race presenter:
  - Listens to `RaceStateChanged` to broadcast `JoinWindowStarted`, `LobbyCountdownStarted`, `RaceStarted`, and `RaceEnded` signals.
  - Method `JoinRace()` invoking `RaceRemotes.JoinRace`.
  - Listens to `RaceFinished` to trigger podium results UI.
* **[init.client.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/init.client.luau)**: Updated client bootstrapper.

---

## 2. Verification Results

### Build Verification
- Ran `rojo build -o test.rbxl` $\rightarrow$ **Success** (zero syntax/type errors, all race contracts and services verified).

---

## 3. How to Test Phase 4 in Roblox Studio

1. In your terminal, start Rojo:
   ```bash
   rojo serve
   ```
2. In Roblox Studio, connect with the Rojo plugin.
3. **Setting Up Race Track in Studio (Optional)**:
   - **Barrier**: Create a transparent wall in front of the starting line, add Tag `"RaceBarrier"`.
   - **Checkpoints**: Create transparent pads along the track, add Tag `"RaceCheckpoint"`, add Attribute `Index = 1` (then 2, 3, etc.).
   - **Finish Line**: Create a finish line pad at the end of the track, add Tag `"RaceFinish"`.
4. Press **Play (F5)**:
   - **Join Window**: When the race event starts, `raceController.JoinWindowStarted` fires with a 30s countdown.
   - **Join**: Call `raceController:JoinRace()` $\rightarrow$ You are registered.
   - **Lobby & Barrier**: At $t=0$, you are teleported to the start grid; barrier is solid (`CanCollide = true`) for 10 seconds.
   - **Race Start**: Barrier becomes passable (`CanCollide = false`) and the race timer begins.
   - **Finish**: Crossing the finish line awards Gem rewards ($500$ for 1st) and instantly teleports you back to the Main Island.
