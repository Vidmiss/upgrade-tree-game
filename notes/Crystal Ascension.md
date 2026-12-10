# Crystal Ascension

The main note for the project. Notes: [[progress]] (where we are, what to test) · [[upgrades]] (all 132 upgrades) · [[store]] (game passes and Energy packs)

## The game in one paragraph

Click the Energy Crystal for ⚡ Energy, then walk onto panels on the ground to buy upgrades. Six trees stand in a row behind the crystal. Buying a tree's capstone opens a reset that pays the next currency, which you spend in that currency's own tree. Every higher tree boosts the currencies below it.

| # | Tree | Currency | Reset | Colour |
|---|---|---|---|---|
| 1 | Main | Energy | (by playing) | blue |
| 2 | Rebirth | Rebirth Points | Rebirth | orange |
| 3 | Ascension | Shards | Ascend | purple |
| 4 | Aether | Aether | Transcend | green |
| 5 | Umbra | Umbra | Eclipse | pink |
| 6 | Prism | Prism | Genesis | gold |

## Files

| File | In Studio | Job |
|---|---|---|
| `src/shared/UpgradeTree.lua` | ReplicatedStorage › `UpgradeTree` (ModuleScript) | **Where every rule lives**: currencies, upgrades, costs, effects, resets and layout |
| `src/shared/Store.lua` | ReplicatedStorage › `Store` (ModuleScript) | Game passes and Energy packs for Robux, see [[store]] |
| `src/server/GameServer.server.lua` | ServerScriptService | Player data, saving, clicks, purchases, resets. Builds the crystal and the panels |
| `src/server/Valley.server.lua` | ServerScriptService | The world: sky, valley, mountains, fence and the hill over trees you haven't reached |
| `src/client/TreeUI.client.lua` | StarterPlayerScripts | HUD, panel colours, buying input, info card, effects, DEV panel |

The scripts build everything they need themselves, so any Baseplate place works. Sync with `rojo serve` (Rojo 7.7.1 through Rokit, `rokit.toml`).

## Rules to keep in mind when changing code

- **The server decides everything.** The client only *asks* through the remotes in `ReplicatedStorage.TreeRemotes`: `Purchase`, `Reset`, `GetState`, `Admin` (RemoteFunctions), and `StateUpdate`, `GainFx` and `StoreNotice` (RemoteEvents). Every check uses `UpgradeTree.lua`, so add new rules there.
- **Don't rename Main Tree upgrade ids** (`spark`, `strike`, `generator`, and so on). They match the earlier version of the game, so old saves keep their levels. Ids in the higher trees are `<tree>_<slot>`, for example `rebirth_l3`.
- **Saving**: the DataStore is `UpgradeTreeData_v1`. It saves on leave, every 60 s (`AUTOSAVE_INTERVAL`) and on shutdown. Old saves are converted when they load. If a load fails, the game **never** saves over that player's data. Without Studio API access the game still runs and prints a warning.
- **The module checks itself** on load. It throws an error if a tree is missing a slot, or if an upgrade names an unknown stat or upgrade. So a broken edit shows up as soon as you press Play.
- **DEV panel**: works in Studio, for the place's owner, and for UserIds in `ADMIN_USER_IDS` (in GameServer). It gives 1T Energy or 1M of another currency per click (`DEV_GRANT_ENERGY` and `DEV_GRANT_OTHER`). The server checks every request.

## Maths

- **Stats**: start from `Tree.BaseStats`. Game pass effects count once each (see [[store]]). All `add` effects are applied first, then every `mul` effect is multiplied in once per level.
- **Energy per click** = ClickPower × Multiplier × FinalMult × EnergyMult. Energy per second works the same way with Passive.
- **Crit**: the chance to deal ClickPower × CritMult (CritMult starts at 2).
- **Limits**: click cooldown no lower than 0.2 s (it starts at 1 s), walk speed at most 60, jump power at most 75, crit chance at most 100%.
- **The crystal clicks itself** every 5 s for free (the `AutoClickSeconds` stat, starting at `AUTO_CLICK_SECONDS`; 1 s with the Auto Clicker pass). The server gives each click 0.05 s of slack on the cooldown (`CLICK_GRACE`).
- **Upgrade cost**: `floor(baseCost × growth^level)`. Growth is x2 for upgrades with 5 levels or fewer, otherwise x1.6 in Main and x1.5 in the other trees. Base costs are rounded to 2 significant figures.
- **Reset needs**: the lower tree's capstone, plus enough of the lower currency earned **this run**. Rebirth starts at 10M Energy and goes up x3 per Rebirth. The others start at 500 and go up x2.5 per reset.
- **Reset pays**: `max(1, floor(sqrt(earned / requirement) × gain stat))`.
- **A reset wipes** every lower tree's currency, its this-run total, its reset count and its upgrades. Then Energy is set to `StartEnergy`, which comes from the Head Start upgrades.

## The shared 22-slot layout

```
row 0                     root
row 1        l1            m1            r1
row 2   x1   l2   ls1      m2      rs1   r2   x2
row 3        l3   ls2      m3      rs2   r3
row 4   x3   l4            m4            r4   x4
row 6                     cap
```

- Power (`l`) and Explorer (`r`) each split into a main path and a side path (`ls`, `rs`), which join again at row 4.
- Economy needs a side path from each of them: `m3` needs `ls1`, and `m4` needs `rs2`.
- `cap` needs `l4`, `m4` and `r4`.
- Unlock slots: `x1` to `x4` in a tree are revealed by `root`, `m2`, `l3` and `r3` of the **next tree up**. Prism is the top tree, so its unlock slots are ordinary upgrades.

## World

- The crystal is at (0, 0, -30). It stands on a light limestone pedestal (`CrystalPedestal`, 6 studs tall) and hovers just above it. Tree *k* starts at z = -60 - (k-1) × 216, and its rows go toward -Z (`Tree.Layout`).
- All six trees have to fit on a 2048-stud Baseplate.
- A tree stays hidden until you first reach its currency.
- One big hill covers every tree you haven't reached. Its sections sink, for that player only, as they reach each currency.
- To use your own crystal, put a Part named `EnergyCrystal` in Workspace.
