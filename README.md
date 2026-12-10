# ⚡ Crystal Ascension: an upgrade tree game for Roblox

Click the Energy Crystal, spend Energy in a branching **upgrade tree**, then Rebirth, Ascend and beyond for new currencies and trees.

## How the game plays

1. **Click the glowing crystal** to earn ⚡ Energy. It also clicks itself once every 5 seconds, so Energy trickles in even when you're idle.
2. Walk to the **MAIN TREE** behind the crystal. Every upgrade is a panel lying on the ground.
3. **Walk onto a panel** to buy as many levels as you can afford. You can also **click or tap** a panel to buy one level, **hold** to keep buying, or press **F** (or the on-screen **MAX** button) to buy max of the panel you're standing on or pointing at. At first only **First Spark** is on the floor. A panel appears once every panel it connects to is at least level 1. In the Main Tree, blue-grey means not bought yet, dark blue means owned but the next level is too expensive, glowing blue means you can afford it and yellow means maxed. The other trees use the same scheme in their own currency's colour, with a pale, softly glowing panel for maxed.
4. The Main Tree starts at **First Spark** and splits into three branches that meet at **Singularity**. Power and Explorer each fork into two paths that join again, and Economy needs a side path from each of them:
   | Branch | What it does |
   |---|---|
   | 🔴 **Power** | More Energy per click, crit chance and crit damage, a faster crystal |
   | 🔵 **Economy** | Passive Energy per second and income multipliers |
   | 🟢 **Explorer** | Walk speed, jump power, crit chance and a little extra income |
5. **Resets.** Buying a tree's last upgrade reveals a reset panel just past it. Click it twice to reset everything before it for a new currency, which you spend in that currency's own tree. Each reset needs more than the last.

   | Currency | Earned by | Needs |
   |---|---|---|
   | Energy | Clicking and passive income | |
   | Rebirth Points | **Rebirth** (end of the Main Tree) | Singularity, plus 10M Energy earned this run (x3 per Rebirth) |
   | Shards | **Ascend** (end of the Rebirth Tree) | Ember Apex, plus Rebirth Points earned this run |
   | Aether | **Transcend** (end of the Ascension Tree) | Astral Apex, plus Shards earned this run |
   | Umbra | **Eclipse** (end of the Aether Tree) | Aether Apex, plus Aether earned this run |
   | Prism | **Genesis** (end of the Umbra Tree) | Umbral Apex, plus Umbra earned this run |

   Every higher tree boosts the currencies below it, and four of its upgrades also reveal a new upgrade in the tree below (their info card says which). Those branch off to the sides of that tree. The six trees stand one after another behind the crystal, each a little past the previous one's reset panel, with no line joining them. A tree stays hidden until you first reach its currency. Every tree you haven't reached yet is buried under one big hill. The section over a tree opens for good the first time you reach that tree's currency, so the valley grows with every new currency. When it opens, it sinks into the ground with a rumble and smoke.

Progress saves with DataStores: on leave, every 60 seconds, and on server shutdown.

## Files

```
default.project.json              Rojo project file (optional)
src/shared/UpgradeTree.lua        ModuleScript: currencies, every upgrade, costs, effects and resets
src/shared/Store.lua              ModuleScript: game passes and Energy packs sold for Robux
src/server/GameServer.server.lua  Script: data, saving, clicks, purchases, resets
src/server/Valley.server.lua      Script: daytime sky, the valley, mountains, trees and the fence around it
src/client/TreeUI.client.lua      LocalScript: currency HUD, panel colours, buying, info card, effects
```

The scripts build everything they need themselves, including the crystal, remotes, GUI and leaderstats, so any place works. The **Baseplate** template is the easiest start.

## Install option A: copy and paste (no extra tools)

In Roblox Studio, open a new **Baseplate** place, then:

| Create this… | …in | Named | Paste the contents of |
|---|---|---|---|
| **ModuleScript** | ReplicatedStorage | `UpgradeTree` | `src/shared/UpgradeTree.lua` |
| **ModuleScript** | ReplicatedStorage | `Store` | `src/shared/Store.lua` |
| **Script** | ServerScriptService | `GameServer` | `src/server/GameServer.server.lua` |
| **Script** | ServerScriptService | `Valley` | `src/server/Valley.server.lua` |
| **LocalScript** | StarterPlayer → StarterPlayerScripts | `TreeUI` | `src/client/TreeUI.client.lua` |

The ModuleScripts have to be named exactly `UpgradeTree` and `Store`. Press **Play**.

## Install option B: Rojo

```bash
rojo serve        # then press "Connect" in the Rojo Studio plugin
# or
rojo build -o UpgradeTreeGame.rbxlx
```

## Turn on saving

Saving needs DataStore access. Publish the place, then turn on **Game Settings → Security → Enable Studio Access to API Services**. If access is off, the game still runs and only prints a warning. It never overwrites saved data after a failed load.

## Customising the trees

Everything lives in `UpgradeTree.lua`, and the server builds the 3D trees from it:

* `Tree.Layers`: the six currencies in order, with each one's colour, position, cost curve and reset requirement (`reqBase`, `reqGrowth`).
* `SLOTS`: the 22-slot layout every tree shares (column, row and which slots each one requires).
* `UNLOCKERS`: which upgrade in the tree above reveals each of the four unlock slots (`x1`-`x4`).
* `MAIN`: what sits in each slot of the Main Tree (id, name, max level, effects).
* `prestigeRecipe`: what sits in each slot of the five higher trees, scaled to the tree's place in the chain.

An effect either adds to a stat (`add`) or multiplies it per level (`mul`). You can use any stat in `Tree.BaseStats`. The module checks itself on load and errors if a tree is missing a slot or names an unknown stat or upgrade.

To use your own crystal model, put a Part named **`EnergyCrystal`** in Workspace. The server uses it instead of building one.

## Store: game passes and Energy packs

The **STORE** button on the left of the screen opens a shop that sells things for Robux:

| Game pass (bought once) | Effect |
|---|---|
| 2x Energy | Double all Energy |
| Auto Clicker | The crystal clicks itself every second instead of every 5 |
| Lucky Crits | +10% crit chance, +1x crit damage |
| 2x Reset Rewards | Double what every reset pays |
| Speed Boots | +8 walk speed, +10 jump power |

| Energy pack (buy any time) | Gives |
|---|---|
| Energy Pouch | 10 min of your income (at least 1K) |
| Energy Crate | 1 h of your income (at least 25K) |
| Energy Vault | 6 h of your income (at least 500K) |

"Income" means Energy per second while clicking at full speed, plus passive income. That way a pack is worth the same at any point in the game.

**To put them on sale:**
1. Publish the place.
2. On the [Creator Dashboard](https://create.roblox.com/dashboard/creations), open the experience. Under **Monetization**, create each **Pass** and each **Developer Product**, and set its price there.
3. Paste each one's ID into its `id` in `src/shared/Store.lua`.

Until it has an ID, an item shows **SOON** in the store. Prices come from Roblox. The `price` values in `Store.lua` are only suggestions.

How purchases are handled:
* The server checks which passes a player owns when they join, and grants a pass the moment it's bought. Owned passes are also saved, so a failed check with Roblox doesn't take a pass away.
* Energy packs go through `ProcessReceipt`. Each purchase ID is saved with the Energy. If the save fails, the Energy is taken back and Roblox retries the purchase later, so a pack is never lost or given twice.

## Developer panel

A **DEV** button at the top-left opens buttons that add a lot of any currency (1T Energy, or 1M of the others, per click) and reveal every tree. It can also turn any game pass on or off and give any Energy pack for free, so you can try the store before it's set up. Only you see it: in Studio, and in live servers for the place's owner. To let someone else use it, add their UserId to `ADMIN_USER_IDS` in `GameServer.server.lua`. The server checks every request, so no one else can call it. Change the amounts with `DEV_GRANT_ENERGY` and `DEV_GRANT_OTHER` in `UpgradeTree.lua`.

Resources from the panel are saved like any others. In Studio that means your test save, but only if Studio has API access.

## Anti-cheat notes

* The client only *requests* purchases and resets. The server checks the cost, the max level, the requirements and the reset rules.
* Crystal clicks go through a server ClickDetector and obey a cooldown on the server: 1 second at first, down to 0.2 s with **Quick Hands**.
