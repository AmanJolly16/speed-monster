# Phase 5 Walkthrough: Retention, Quests, Fortune Wheel & Monetization

Phase 5 of **SpeedMonster** has been implemented and validated with Rojo.

---

## 1. Summary of Changes

### Shared Layer (`src/shared`)
* **[RewardData.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Config/RewardData.luau)**: 7-Day cyclical login streak calendar and session playtime milestone tiers ($2\text{m}$, $5\text{m}$, $10\text{m}$, $15\text{m}$, $30\text{m}$, $60\text{m}$).
* **[QuestData.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Config/QuestData.luau)**: Daily ($24\text{h}$) and Weekly ($7\text{d}$) quest definitions with event-driven targets (Steps, Collectibles, Hoops, Races, Rebirths).
* **[MonetizationConfig.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Config/MonetizationConfig.luau)**: Gamepasses (`DoubleSpeed`, `DoubleGems`, `VIP`), Developer Products (Extra Spins, Gem Packs), and Fortune Wheel weighted drop rates ($40\%$ Gems, $30\%$ Speed, $15\%$ Mega Gems, $10\%$ Void Smoke Trail, $5\%$ Jackpot).
* **[RetentionRemotes.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Utility/Network/RetentionRemotes.luau)**: Typed network contracts for daily claims, playtime milestones, quest claims, and wheel spins.

### Server Backend (`src/server`)
* **[RewardService.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Services/RewardService.luau)**: Manages 20h daily cooldowns, streak retention ($48\text{h}$ expiration window), and session playtime milestone claims.
* **[QuestService.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Services/QuestService.luau)**: Automatically increments quest progress by hooking into `SpeedGained`, `CollectibleClaimed`, `PlayerRebirthed`, `HoopPassed`, and `RaceCompleted` events.
* **[WheelService.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Services/WheelService.luau)**: Enforces 4-hour free spin cooldown, manages paid spins inventory, and rolls server-side weighted RNG prizes.
* **[MonetizationService.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Services/MonetizationService.luau)**: Idempotent `MarketplaceService.ProcessReceipt` callback and gamepass multiplier queries.
* **[SpeedService.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Services/SpeedService.luau)**: Updated to factor `MonetizationService` gamepass multipliers into authoritative speed gain.
* **[init.server.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/init.server.luau)**: Updated server bootstrapper.

### Client Frontend (`src/client`)
* **[RewardController.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/Controllers/RewardController.luau)**: Manages daily login state, playtime session stopwatch, and milestone claims.
* **[QuestController.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/Controllers/QuestController.luau)**: Manages quest list queries, progress update signals, and reward claims.
* **[WheelController.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/Controllers/WheelController.luau)**: Manages wheel spin invocations and winning prize presentation signals.
* **[MonetizationController.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/Controllers/MonetizationController.luau)**: Triggers Roblox purchase dialogs (`PromptGamePassPurchase`, `PromptProductPurchase`).
* **[init.client.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/init.client.luau)**: Updated client bootstrapper.

---

## 2. Verification Results

### Build Verification
- Ran `rojo build -o test.rbxl` $\rightarrow$ **Success** (zero syntax/type errors, all 13 server and 13 client services/controllers resolved).

---

## 3. How to Test Phase 5 in Roblox Studio

1. In your terminal, start Rojo:
   ```bash
   rojo serve
   ```
2. In Roblox Studio, connect with the Rojo plugin.
3. Press **Play (F5)**:
   - **Daily Login Claim**: Call `rewardController:ClaimDailyReward()` $\rightarrow$ Day 1 reward (100 Gems) is awarded and 20h cooldown is set.
   - **Session Playtime**: Stay connected for 2 minutes $\rightarrow$ Call `rewardController:ClaimPlaytimeReward(1)` $\rightarrow$ Tier 1 reward (50 Speed) is awarded.
   - **Quest Progression**: Walk 1,000 steps or collect orbs $\rightarrow$ Call `questController:ClaimQuest("daily_steps_1000")` $\rightarrow$ +100 Gems awarded.
   - **Fortune Wheel**: Call `wheelController:SpinWheel()` $\rightarrow$ A weighted prize is chosen by the server and awarded, and a 4-hour cooldown begins.
