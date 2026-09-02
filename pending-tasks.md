# SpeedMonster - Pending Tasks, Balancing & Roadmap Log

This document tracks all deferred UI bindings, formula readjustments, multiplier architecture notes, and Studio configuration requirements.

---

## 📌 1. UI & ScreenGui Wiring (Deferred from Phase 6)

The TopBar and Bottom LevelBar are live. The remaining UI modules are queued for connection:

### A. Sidebar Action Buttons
- [ ] **Left Sidebar**:
  - `SettingsButton` $\to$ Opens `SettingsModal`.
  - `HelpButton` $\to$ Opens tutorial / game guide modal.
  - [x] `RebirthPanelOpenButton` $\to$ Opens `RebirthPanel`.
  - `RobuxStoreButton` $\to$ Opens `StoreModal` (Gamepasses & DevProducts).
  - [x] `TrailsPanelOpenButton` $\to$ Opens `TrailsPanel`.
  - [x] `AuraPanelOpenButton` $\to$ Opens `AuraPanel`.
  - `PetsPanelOpenButton` $\to$ Opens `PetsModal`.
- [ ] **Right Sidebar**:
  - `PacksButton` $\to$ Opens developer product bundles.
  - [x] `FortuneButton` $\to$ Opens `FortuneModal` (Spin the Wheel).
  - [x] `QuestsButton` $\to$ Opens `QuestsPanel` (Daily & Weekly tabs).
  - [x] `RewardsButton` $\to$ Opens `RewardsModal` (7-Day Login & Playtime tiers).

### B. Modals & Popup View Binders
- [x] **RebirthPanel**: Dynamic level requirements (`LevelsNeededForRebirth`), gem payouts (`AmountOfGemsYouGet`), multiplier previews, confirm locking/execution, and smooth `ModalUtil` animations.
- [x] **TrailsPanel**: ScrollingFrame cards with Gem & Robux purchases, persistent equipping, dynamic `EQUIP` (Green) and `UNEQUIP` (Red) states, and character color particle beams.
- [x] **AuraPanel / AurasShop**: ScrollingFrame of purchasable Auras (Green, Blue, Red, Black, Purple, Rainbow) giving speed multipliers, Gem/Robux purchases, dynamic equip states, and full-body neon plasma visual effects.
- [x] **QuestsPanel**: Daily & Weekly quest cards dynamically cloned from `ReplicatedStorage.UiElements`, live 24h / 7d countdown timers, automated progress tracking across Hoops, Speed, Ramps, Races, and Playtime, and animated Collect reward claims.
- [x] **FortuneModal**: Procedurally created 8-slot circular wheel, realistic angular cubic deceleration physics, top needle ticking SFX, 4-hour countdown timer, and server-authoritative payouts.
- [ ] **AurasModal / AurasShop**: ScrollingFrame / Grid of purchasable Auras (Emerald, Sapphire, Inferno, Void, Solar, Celestial, Supernova) giving speed multipliers, wired to `AuraData.luau` and `EquipmentService`.
- [ ] **StoreModal / PacksModal**: Displays gamepass cards (2x Speed, 2x Gems, Auto-Rebirth, VIP) and gem pack DevProducts wired to `MonetizationController`.
- [x] **RewardsModal**: 7-Day login calendar grid highlights + Continuous session playtime milestone claims (1m to 60m with daily Free Rebirth on Tier 7).
- [ ] **SettingsModal**: 1%–100% Speed damping slider and Dynamic FOV toggle switch.
- [ ] **Race Popups**: 30-second Join Race invite popup banner with countdown bar, and Podium celebration screen (1st, 2nd, 3rd place results).

### C. Modal Management Rule (Single-Active)
* [x] **`ModalUtil.luau`**: Singleton modal manager. Opening any new modal automatically fades/tweens out the currently active modal to avoid screen clutter.

---

## ⚖️ 2. Formula Readjustments & Progression Balancing

### A. Level XP Target Scaling with Multipliers
* **Current Formula**:
  $$\text{SpeedRequiredForLevel}(N) = 100 \times (N - 1)^{1.8}$$
* **Problem to Address**:
  * In early game, with 1x multiplier, earning 100 Speed takes ~100 steps.
  * In late game, with stacked multipliers (Shoes up to $12\times$, Trails up to $8\times$, Rebirths $+50\%\times$, Gamepasses $2\times$), a single step can award $200+$ Speed, which would blow through 50 levels in just a few seconds.
* **Planned Readjustment Options**:
  1. **Rebirth-Scaling Level Curve**: Scale XP requirement dynamically with rebirth count:
     $$\text{XP}(N, \text{Rebirths}) = 100 \times (N - 1)^{1.8} \times (1 + \text{Rebirths} \times 0.75)$$
  2. **Level Step Threshold Curve**: Increase the exponent from $1.8 \to 2.2$ or incorporate a tiered coefficient so late-game level ups feel rewarding and appropriately paced.

### B. Dynamic Jump Height Scaling
* **Formula Implemented**:
  $$\text{TargetJumpHeight} = \text{BaseJumpHeight} + (\sqrt{\text{SpeedStat}} \times \text{JumpScalingFactor}) \times \left(\frac{\text{Damping}}{100}\right)$$
* **Constants**:
  * `BASE_JUMP_HEIGHT` = `7.2` studs (Roblox default)
  * `MAX_JUMP_HEIGHT` = `50` studs (High super leap)
  * `JUMP_SCALING_FACTOR` = `0.25`
  * Fully supports both `JumpHeight` (modern) and `JumpPower` (classic) rigs.

### C. Shoe Progression & Speed-Gate Rule
* **Rule**: Shoes are NOT permanently purchased/owned with currency.
* **Equip Requirement**: Each shoe requires reaching a minimum raw Speed threshold (e.g. Shoe 1 = 100 Speed, Shoe 2 = 500 Speed).
* **Rebirth Reset Behavior**: Upon Rebirth (when Speed resets to 0), shoes automatically unequip back to `"Default"`. High-tier shoes cannot be equipped again until the player climbs back to the required speed stat.

---

## ⚡ 3. Multiplier Architecture & Extension Points

### Additive Multiplier Stacking Rule (Core Game Design)
* **Rule**: All speed boosts in the game stack by **addition only**.
* **Formula ([MultiplierUtil.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Utility/MultiplierUtil.luau))**:
  $$\text{TotalMultiplier} = \text{RebirthMult} + \text{TrailBoost} + \text{ShoeBoost} + \text{GamepassBoost} + \text{PotionBoost} + \text{FriendBoost} + \text{EventBoost}$$
* **Example**:
  $$\text{Rebirth } (2.5\times) + \text{Trail } (+2.0\times) = \mathbf{4.5\times\text{ Total Speed Gain}}$$

### Active Multiplier Sources:
1. **Rebirth Multiplier**: $1 + (\text{Rebirths} \times 0.5)$ in [GameConfig.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Config/GameConfig.luau#L30).
2. **Trail Boost**: Defined per trail in [TrailData.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Config/TrailData.luau) ($+1.0\times$ to $+8.0\times$).
3. **Shoe Boost**: Defined per shoe in [ShoeData.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Config/ShoeData.luau) ($+0.5\times$ to $+11.0\times$).
4. **Gamepass Boost**: 2x Speed ($+1.0\times$), VIP ($+0.5\times$) in [MonetizationConfig.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Config/MonetizationConfig.luau).

### Planned "Open Place" for Multipliers: `MultiplierService / MultiplierUtil`
To make adding future multipliers (Temporary Boost Potions, Friend Boosts +10%/friend, VIP Gamepass, Roblox Group Member +20% boost, Weekend 2x Events) plug-and-play without touching core game logic:
* Centralized calculator method:
  ```luau
  MultiplierUtil.calculateTotalSpeedMultiplier(player, profile, equipmentService, monetizationService, temporaryBoosts)
  ```

---

## 🛠️ 4. Studio Configuration & Creator Dashboard Checklist

- [ ] **Monetization IDs**: Add real Gamepass and Developer Product IDs in [MonetizationConfig.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Config/MonetizationConfig.luau#L16-L30).
- [ ] **Robux Treadmill DevProduct IDs**: Create Developer Products in the Creator Dashboard / Studio Game Settings and paste their IDs into [TreadmillConfig.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Config/TreadmillConfig.luau):
  - `SilverTreadmillRobux`: Set `DevProductId = YOUR_ID` (99 R$)
  - `GoldenTreadmillRobux`: Set `DevProductId = YOUR_ID` (249 R$)
  - `MagentaTreadmillRobux`: Set `DevProductId = YOUR_ID` (499 R$)
- [ ] **Workspace Tags & Attributes**:
  - `ShoePad` parts with attribute `ShoeId: string`.
  - `TreadmillPad` parts with attribute `Tier: number` (1–4).
  - `WorldPortal` parts with attribute `TargetWorld: string`.
  - `Collectible` parts with attribute `CollectibleType: string`.
  - `SpeedRamp` wedges and `AerialHoop` rings.
  - `ObbyCheckpoint` parts and `ObbyChest` parts.
  - `RaceBarrier`, `RaceCheckpoint`, and `RaceFinish` parts.

---

## 🔒 5. Phase 7: QA & Production Security Checklist

- [ ] Verify DataStore session locking with ProfileStore package.
- [ ] Ensure all debug chat commands (`/nuke`, `/reset`) and test remotes are strictly locked behind `RunService:IsStudio()` or removed prior to public launch.
- [ ] Stress-test multi-player race synchronization and checkpoint anti-cheat.
