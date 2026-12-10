# Progress

Last updated: 2026-12-10. Branch: `3d-tree`. `master` only has the first commit.

See also: [[Crystal Ascension]] (main note: files, rules, maths) · [[upgrades]] (every upgrade, with its cost and effect).

## What the game is

**Crystal Ascension** is a Roblox clicker with an upgrade tree, synced into Studio with Rojo (`rojo serve`, Rojo 7.7.1 through Rokit). You click the Energy Crystal for ⚡ Energy, then walk onto 3D panels lying on the ground to buy upgrades. Resetting a tree pays a new currency, which you spend in that currency's own tree.

Six trees stand in a row behind the crystal: Main → Rebirth → Ascension → Aether → Umbra → Prism. Each one has 22 upgrades in the same layout. See [[upgrades]].

## Stages so far

1. **Stage 1: first game** (`21cfcaa`, also on `master`). A 2D upgrade tree with saving.
2. **Stage 2: 3D platform** (`9b7ce61`). The tree became panels on the ground. DataStores became optional, so the game still runs in an unpublished place.
3. **Stage 3: six trees and the valley** (`1aa8c37`, the current stage). The work is done and committed, but **not tested in this session**. It includes:
   - Six currency layers with resets (Rebirth, Ascend, Transcend, Eclipse, Genesis). Each reset asks for more than the last.
   - All 132 upgrades come from `src/shared/UpgradeTree.lua`. The module checks itself on load.
   - Unlock slots: four upgrades in each higher tree reveal side upgrades in the tree below.
   - Buying: walk onto a panel to buy as many levels as you can afford. Click or tap buys one level, hold keeps buying, F or MAX buys max. A panel shows an info card on hover.
   - Panel colours for each state (locked, can't afford, affordable, maxed), in each tree's own colour.
   - Resets need a second click to confirm.
   - `Valley.server.lua`: daytime sky, a studded valley floor, blocky mountains and trees, flowers, and a fence with an invisible wall behind it. Trees you haven't reached are buried under one big hill. A section of the hill sinks with smoke and a rumble the first time you reach that tree's currency. This is seen per player.
   - A DEV panel to give yourself currency and reveal every tree. It works in Studio, for the place's owner and for anyone in `ADMIN_USER_IDS`.
   - The server checks every purchase and reset. The crystal has a click cooldown on the server.
   - Saving: on leave, every 60 s and on shutdown. A failed load never overwrites the save.

### Since the last commit (not committed, not tested)

- **Fence corners** (`Valley.server.lua`): each hill section's fence used to run past the side fences, out to the invisible walls. It now stops at the side fences and meets them on a shared post, so they form a corner.
  - Each side fence has a post exactly where a hill fence meets it.
  - The side fence stretch behind a closed hill is hidden, like the scenery under the hill (`ShowWhenOpen`). It appears when that section sinks, so no fence runs on into a closed hill.
  - The valley fence is now built **after** the hill sections, because it needs to know where their fences are.

- **Crystal pedestal** (`GameServer.server.lua`, `buildCrystal`): the dark slate disc is now a light limestone pedestal, a `CrystalPedestal` Model 6 studs tall. It has four tiers: a 14-wide plinth, an 11-wide step, a 6-wide column and a 9-wide cap. Each tier is a slightly lighter cream than the one below. The crystal hovers about 1.4 studs above the cap, with its centre at y = 12.5 instead of 7. It's only built when you don't use your own `EnergyCrystal`.

- **Store** (see [[store]]): a STORE button and window selling 5 game passes and 3 Energy packs for Robux.
  - New ModuleScript `src/shared/Store.lua` (ReplicatedStorage › `Store`), added to `default.project.json`. **Restart `rojo serve`** so it syncs.
  - The server checks passes on join, grants passes bought in-game, and handles Energy packs safely in `ProcessReceipt`. Owned passes and purchase IDs are now saved.
  - New stat `AutoClickSeconds` replaces the fixed `AUTO_CLICK_SECONDS` in the server loop.
  - DEV panel buttons to toggle passes and give packs for free.
  - **Half-finished:** every pass and product ID is still 0, so the store shows SOON. Create them on the Creator Dashboard and paste the IDs into `Store.lua`.

`reference.png` is a screenshot of another upgrade-tree game. It is only there as a visual reference for the look: glowing panels on a blue grid, and a list of currencies.

## Half-finished

- **Rumble sound**: the hill-opening rumble is a built-in impact sound slowed down. It's marked `shortcut:` in `src/client/TreeUI.client.lua` (around line 384). Swap in a real rumble sound from the Creator Store.
- **Node.js / npm** aren't installed yet. `sudo pacman -S nodejs npm` was started but hadn't been run when this note was written. Nothing in the project needs Node yet.
- `3d-tree` hasn't been merged into `master`.

## What to test next

In Studio (`rojo serve`, then Connect, then Play):
1. The script output shows no errors. The UpgradeTree self-check runs on load.
2. Clicking the crystal gives Energy, and the free automatic click comes every 5 s.
3. Only First Spark shows at first, and new panels appear once the panels they connect to are bought.
4. Walking onto a panel buys max. Click, hold, F and MAX all work. Each colour state looks right.
5. Use DEV to get 1T Energy, buy Singularity, then Rebirth (two clicks). Check that you get Rebirth Points, the Rebirth Tree appears, and its hill section sinks.
6. Buy Ember Core and check that Reborn Fist appears in the Main Tree. Do the same with Ember Refinery, Ember Engine and Ember Momentum.
7. Go up the chain to Prism with DEV and check every reset and hill section.
8. Saving: publish the place, turn on Studio API access, then leave, rejoin and compare your progress. Also check the game still runs with API access off, with only a warning.
9. **Fence corners**: walk to the first hill. Check that its fence meets both side fences on one post, with no fence sticking into the hill. Open a section with DEV and check that the side fence behind it appears, and that the next hill's fence again meets it at a corner. Do the same for the back fence when Prism opens.
10. **Pedestal**: the crystal floats just above the cap without touching it, also during the squash when clicked. It's easy to click from the ground, and the "CLICK THE CRYSTAL" label isn't too high.
11. **Store** (with the DEV panel, before the IDs are set):
    - STORE opens and closes. Every item shows SOON.
    - Toggle 2x Energy and check that clicks give double, and the info cards show it too.
    - Toggle Auto Clicker and check that the crystal clicks itself every second.
    - Toggle Speed Boots and check that you walk faster.
    - Give a free pack and check that the toast shows and Energy goes up by the amount in the store.
    - Leave and rejoin (with API access on), and check that toggled passes stay on.
    - After the IDs are set, buy each item with a Studio test purchase.
12. Mobile: tapping, the MAX button and the info card at the top of the screen.

## Ideas and open questions

- The five higher trees cost exactly the same: 1,360 each to buy everything (see [[upgrades#Overview]]). Should the costs grow up the chain?
- Balance: how long a first Rebirth takes. The Main Tree without unlock slots costs ~22.6M Energy, and a Rebirth needs 10M Energy earned this run.
