# Store

Game passes and Energy packs sold for Robux. Everything is set in `src/shared/Store.lua`. Back to [[Crystal Ascension]] · [[progress]].

## What's for sale

| Game pass | Key | Suggested price (R$) | Effect |
|---|---|---|---|
| 2x Energy | `DoubleEnergy` | 199 | x2 Energy gain |
| Auto Clicker | `AutoClicker` | 149 | Free crystal click every 1 s instead of 5 s (`AutoClickSeconds` x0.2) |
| Lucky Crits | `LuckyCrits` | 99 | +10% crit chance, +1 crit damage |
| 2x Reset Rewards | `DoubleResets` | 299 | x2 Rebirth Point, Shard, Aether, Umbra and Prism gain |
| Speed Boots | `SpeedBoots` | 49 | +8 walk speed, +10 jump power (still capped at 60 and 75) |

| Energy pack | Key | Suggested price (R$) | Gives |
|---|---|---|---|
| Energy Pouch | `EnergySmall` | 25 | 10 min of income, at least 1K |
| Energy Crate | `EnergyMedium` | 99 | 1 h of income, at least 25K |
| Energy Vault | `EnergyLarge` | 399 | 6 h of income, at least 500K |

- **Income** = Energy per click ÷ click cooldown + Energy per second (`Store.EnergyPackAmount`). The free automatic click isn't counted.
- **Prices** are set on the Creator Dashboard. The ones in the code are only suggestions.

## Setup still to do

All IDs are **0**, so every item shows **SOON**. For each item:
1. Create it on the Creator Dashboard: your experience › Monetization › Passes or Developer Products.
2. Paste its ID into `Store.lua`.

Until then, use the DEV panel buttons **Toggle pass: …** and **Free pack: …** to test.

## How it works

- **Pass effects:** `Tree.ComputeStats(levels, extra)` takes the pass effects as `extra`, applied once each. Additions go in first, then multipliers, same as the upgrades. The server and the client both use `Store.EffectsFor(passes)`, so the info cards and pack amounts include the passes.
- **Owned passes:** they are part of the save (`passes`), and the server also asks Roblox on join (`UserOwnsGamePassAsync`). A pass is granted the moment it's bought (`PromptGamePassPurchaseFinished`).
- **Energy packs** go through `ProcessReceipt`:
  - It waits until the player's data has loaded.
  - It grants the pack and saves the purchase ID (`receipts`, the last 100).
  - If the save fails, it takes the Energy back and returns `NotProcessedYet`, so Roblox retries. A pack is never lost or given twice.
  - A session whose load failed never takes a purchase.
- **Purchase messages:** the server sends them on the `StoreNotice` RemoteEvent. The client shows them as a toast at the top of the screen.

## Ideas

- A pass that's on sale could glow or show a badge on the STORE button.
- A refunded pass stays saved as owned. Roblox has no refund event, so fixing that would need a fresh check that can also turn passes off.
- An Energy pack counts toward this run's Energy earned, so buying one also brings a Rebirth closer.
