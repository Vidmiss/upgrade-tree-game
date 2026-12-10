# ⚡ Crystal Ascension: an upgrade tree game for Roblox

Click the Energy Crystal, spend Energy in a branching **upgrade tree**, collect orbs and Ascend for permanent boosts.

## How the game plays

1. **Click the glowing crystal** to earn ⚡ Energy.
2. Walk onto the glowing **MAIN TREE** platform behind the crystal. Every upgrade is a panel on the floor.
3. **Click or tap a panel** to buy a level. **Hold** to keep buying. Press **F** (or the on-screen **MAX** button) to buy as many levels as you can afford of the panel you're standing on or pointing at. A panel unlocks once every panel connected below it is at least level 1. Grey means locked, blue means unlocked, green means affordable and gold means maxed.
4. The tree starts at **First Spark** and splits into three branches:
   | Branch | What it does |
   |---|---|
   | 🔴 **Power** | More Energy per click, crit chance and crit damage |
   | 🔵 **Economy** | Passive Energy per second and income multipliers |
   | 🟢 **Explorer** | Walk speed, jump power, **Energy Orbs** that spawn around the map, orb value and orb magnet range |
5. **🌌 Singularity**, the capstone node, needs the end of all three branches and doubles all income.
6. **Ascend:** after earning 1M Energy in one run, you can reset your tree for **Shards**. Each Shard gives +10% income forever.

Progress saves with DataStores: on leave, every 60 seconds, and on server shutdown.

## Files

```
default.project.json              Rojo project file (optional)
src/shared/UpgradeTree.lua        ModuleScript: every upgrade, its cost and its effects
src/server/GameServer.server.lua  Script: data, saving, clicks, orbs, purchases
src/client/TreeUI.client.lua      LocalScript: HUD, tree view, details panel, effects
```

The scripts build everything they need themselves, including the crystal, remotes, GUI and leaderstats, so any place works. The **Baseplate** template is the easiest start.

## Install option A: copy and paste (no extra tools)

In Roblox Studio, open a new **Baseplate** place, then:

| Create this… | …in | Named | Paste the contents of |
|---|---|---|---|
| **ModuleScript** | ReplicatedStorage | `UpgradeTree` | `src/shared/UpgradeTree.lua` |
| **Script** | ServerScriptService | `GameServer` | `src/server/GameServer.server.lua` |
| **LocalScript** | StarterPlayer → StarterPlayerScripts | `TreeUI` | `src/client/TreeUI.client.lua` |

The ModuleScript has to be named exactly `UpgradeTree`. Press **Play**.

## Install option B: Rojo

```bash
rojo serve        # then press "Connect" in the Rojo Studio plugin
# or
rojo build -o UpgradeTreeGame.rbxlx
```

## Turn on saving

Saving needs DataStore access. Publish the place, then turn on **Game Settings → Security → Enable Studio Access to API Services**. If access is off, the game still runs and only prints a warning. It never overwrites saved data after a failed load.

## Customising the tree

All upgrades live in the `Tree.Nodes` table in `UpgradeTree.lua`. The server builds the 3D platform, panels and beams from it, and `pos` is the panel's (column, row) on the platform: row 0 is the start, and rows grow away from it. To add one:

```lua
{
    id = "overclock", name = "Overclock", icon = "🔧", branch = "Economy",
    desc = "+200 Energy per second.",
    pos = Vector2.new(1, 4),          -- (column, row) on the platform
    baseCost = 250_000, costGrowth = 1.8, maxLevel = 10,
    requires = { "fusion" },          -- connecting lines are drawn automatically
    effects = { { stat = "Passive", add = 200 } },
},
```

The server and the UI both read this table, so the new node is drawn, connected, priced and checked by the server with no other changes. You can use any stat in `Tree.BaseStats`. Use `costGrowth` and `maxLevel` to balance it, and `ASCEND_MIN` and `SHARD_BONUS` to tune prestige.

To use your own crystal model, put a Part named **`EnergyCrystal`** in Workspace. The server uses it instead of building one.

## Anti-cheat notes

* The client only *requests* purchases. The server checks the cost, the max level and the requirements.
* Crystal clicks go through a server ClickDetector and are capped at 15 per second.
* Orbs are spawned and collected on the server, using the player's distance and magnet stat.
