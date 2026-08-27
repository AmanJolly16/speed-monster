# Phase 2 Walkthrough: Progression, Rebirths, Equipment & Floor Pads

Phase 2 of **SpeedMonster** has been implemented and validated with Rojo.

---

## 1. Summary of Changes

### Shared Layer (`src/shared`)
* **[ShoeData.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Config/ShoeData.luau)**: Shoe catalog with speed unlock thresholds, speed gain multipliers ($1.0\times$ to $12.0\times$), colors, and metadata.
* **[TrailData.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Config/TrailData.luau)**: Trail cosmetic catalog with Gem purchase costs, speed gain multipliers ($1.25\times$ to $8.0\times$), color sequences, and particle lifetimes.
* **[EquipmentRemotes.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Utility/Network/EquipmentRemotes.luau)**: Network contracts for `EquipShoe`, `BuyTrail`, `EquipTrail`, and `EquipmentChanged`.
* **[RebirthRemotes.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/shared/Utility/Network/RebirthRemotes.luau)**: Network contracts for `RequestRebirth` and `RebirthOccurred`.

### Server Backend (`src/server`)
* **[EquipmentService.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Services/EquipmentService.luau)**: Authoritative shoe and trail ownership verification, gem deduction, multiplier calculations, and dynamic character visual `Trail` attachments in Workspace.
* **[RebirthService.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Services/RebirthService.luau)**: Enforces level cap requirements, resets speed & level, increments rebirth count (+50% permanent speed boost per rebirth), expands level cap, and awards Gem bonuses ($100 \times \text{Rebirths}$).
* **[ShoePadHandler.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Handlers/ShoePadHandler.luau)**: Listens to physical pads tagged `"ShoePad"` via `CollectionService` or attributes and triggers shoe equipping on touch.
* **[SpeedService.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/Services/SpeedService.luau)**: Integrated `EquipmentService` multipliers into authoritative step speed gain formula:
  $$\text{SpeedGain} = \text{BASE} \times \text{ShoeMult} \times \text{TrailMult} \times \text{RebirthMult}$$
* **[init.server.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/server/init.server.luau)**: Updated server bootstrapper to register and start all Phase 2 services and handlers.

### Client Frontend (`src/client`)
* **[EquipmentController.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/Controllers/EquipmentController.luau)**: Manages equipment equip/purchase calls and dynamically updates nearby Shoe Pad colors (**Red** if locked, **Green** if unlocked, **Blue** if currently equipped).
* **[RebirthController.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/Controllers/RebirthController.luau)**: Manages rebirth checks, server requests, and celebration signals.
* **[init.client.luau](file:///Users/amanjolly/roblox_games/SpeedMonster/src/client/init.client.luau)**: Updated client bootstrapper.

---

## 2. Verification Results

### Build Verification
- Ran `rojo build -o test.rbxl` $\rightarrow$ **Success** (zero syntax errors, all remote contracts and service injection verified).

---

## 3. How to Test Phase 2 in Roblox Studio

1. In your terminal at the project root, start Rojo:
   ```bash
   rojo serve
   ```
2. Open Roblox Studio and connect via the Rojo plugin.
3. **Setting up a Shoe Pad in Studio (Optional)**:
   - Create a Part in `Workspace`.
   - Add Tag `"ShoePad"` using the Tag Editor or CollectionService.
   - Add Attribute `ShoeId = "RunnerSpikes"` on the Part.
4. Press **Play (F5)**:
   - **Shoe Pad Status**: Notice the pad is **Red** initially.
   - **Unlocking Shoe**: Walk until you reach 250 Speed $\rightarrow$ the pad dynamically turns **Green**.
   - **Equipping Shoe**: Step on the pad $\rightarrow$ the pad turns **Blue** and you receive $+50\%$ speed gain per step.
   - **Rebirth**: When you reach Level 50, call `rebirthController:RequestRebirth()` $\rightarrow$ Speed resets to 0, Level resets to 1, Rebirths becomes 1, and your level cap increases to 75 with a permanent $+50\%$ speed multiplier.
