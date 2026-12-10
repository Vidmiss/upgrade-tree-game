# Upgrades

Every upgrade in Crystal Ascension, worked out from `src/shared/UpgradeTree.lua`. If the code changes, rebuild this list from the code. Don't edit the numbers by hand. Back to [[Crystal Ascension]] · [[progress]].

## How to read the tables

- **Slot**: the upgrade's place in the 22-slot layout that every tree shares. `root` is the start, `l*` is the Power branch, `m*` Economy, `r*` Explorer, `x1`-`x4` are unlock slots and `cap` is the capstone. `ls*` and `rs*` are the side paths of Power and Explorer.
- **Branch**: the branch the code gives it. Unlock slots (`x1`-`x4`) count as **Core** in the code, so they get the white Core colour.
- **Cost (lvl 1)**: the price of the first level, in that tree's currency. Each later level costs **Growth** times more: `cost = floor(base × growth^level)`. Growth is x2 for any upgrade with 5 levels or fewer, otherwise x1.6 in the Main Tree and x1.5 in the other trees.
- **Total to max**: the cost of buying every level.
- **Effect per level**: `+` adds once per level. `x` multiplies once per level, so 3 levels of x1.5 give x3.375. All additions are applied first, then the multipliers.
- **Needs**: every one of these must be at least level 1 before the panel appears. A name in **bold** is in the next tree up. That is how a higher tree reveals the unlock slots of the tree below it.

Limits: click cooldown never goes below 0.2 s, walk speed stops at 60, jump power at 75 and crit chance at 100%. Energy income = Energy per click (or Energy/s) × income multiplier × final multiplier × Energy gain.

## Overview

| Tree | Currency | Reset to earn it | Prefix | Full tree costs | Without unlock slots |
|---|---|---|---|---|---|
| [[#Main Tree (Energy)]] | Energy | (by playing) | none | ~97.4M | ~22.6M |
| [[#Rebirth Tree (Rebirth Points)]] | Rebirth Points | Rebirth | Ember | 1,360 | 808 |
| [[#Ascension Tree (Shards)]] | Shards | Ascend | Astral | 1,360 | 808 |
| [[#Aether Tree (Aether)]] | Aether | Transcend | Aether | 1,360 | 808 |
| [[#Umbra Tree (Umbra)]] | Umbra | Eclipse | Umbral | 1,360 | 808 |
| [[#Prism Tree (Prism)]] | Prism | Genesis | Prism | 1,360 | 808 |

The five higher trees are built from one recipe (`prestigeRecipe`). They have the same names (plus the tree's prefix), the same costs and the same shape. Only which currencies they boost goes up the chain. The Prism Tree is the top tree, so its unlock slots need nothing from a tree above them.

Things to look at when balancing (see [[progress#Ideas and open questions]]):
- All five higher trees cost exactly the same: 1,360 to buy everything. Costs don't grow as you go up the chain.
- What a reset pays: `max(1, floor(sqrt(earned / requirement) × gain))`. The requirement starts at 10M Energy for Rebirth (x3 per Rebirth) and at 500 for the others (x2.5 per reset).

## Main Tree (Energy)

| Slot | Upgrade | Branch | Max | Cost (lvl 1) | Growth | Total to max | Effect per level | Needs |
|---|---|---|---|---|---|---|---|---|
| root | First Spark | Core | 5 | 6 | x2 | 186 | +1 Energy per click | - |
| l1 | Power Strike | Power | 10 | 80 | x1.6 | 14.5K | +2 Energy per click | First Spark |
| l2 | Iron Fist | Power | 10 | 1.5K | x1.6 | 272K | +8 Energy per click | Power Strike |
| ls1 | Quick Hands | Power | 8 | 1.5K | x1.6 | 105K | -0.1 s click cooldown | Power Strike |
| l3 | Titan Touch | Power | 10 | 25K | x1.6 | 4.54M | +60 Energy per click | Iron Fist |
| ls2 | Lucky Hit | Power | 6 | 25K | x1.6 | 657K | +5% crit chance; +0.5 crit damage | Quick Hands |
| l4 | Overdrive | Power | 3 | 300K | x2 | 2.1M | x2 Energy per click | Titan Touch, Lucky Hit |
| m1 | Generator | Economy | 10 | 80 | x1.6 | 14.5K | +1 Energy/s | First Spark |
| m2 | Reactor | Economy | 10 | 1.5K | x1.6 | 272K | +10 Energy/s; +0.1 income multiplier | Generator |
| m3 | Fusion Core | Economy | 10 | 25K | x1.6 | 4.54M | +100 Energy/s; +0.2 income multiplier | Reactor, Quick Hands |
| m4 | Grid Mastery | Economy | 3 | 300K | x2 | 2.1M | +1 income multiplier | Fusion Core, Rocket Boots |
| r1 | Swift Feet | Explorer | 5 | 80 | x2 | 2.48K | +3 walk speed | First Spark |
| r2 | Fortune | Explorer | 5 | 1.5K | x2 | 46.5K | +4% crit chance | Swift Feet |
| rs1 | Spring Legs | Explorer | 5 | 1.5K | x2 | 46.5K | +10 jump power | Swift Feet |
| r3 | Momentum | Explorer | 6 | 25K | x1.6 | 657K | +0.1 income multiplier | Fortune |
| rs2 | Rocket Boots | Explorer | 3 | 25K | x2 | 175K | +5 walk speed; +15 jump power | Spring Legs |
| r4 | Lucky Star | Explorer | 3 | 300K | x2 | 2.1M | +5% crit chance; +1 crit damage | Momentum, Rocket Boots |
| x1 | Reborn Fist | Core | 5 | 6K | x2 | 186K | x1.5 Energy per click | Power Strike, **Ember Core** (Rebirth Tree) |
| x2 | Fortune's Favor | Core | 5 | 6K | x2 | 186K | +3% crit chance; +0.5 crit damage | Swift Feet, **Ember Refinery** (Rebirth Tree) |
| x3 | Shatter | Core | 5 | 1.2M | x2 | 37.2M | +2 crit damage | Titan Touch, **Ember Engine** (Rebirth Tree) |
| x4 | Reborn Engine | Core | 5 | 1.2M | x2 | 37.2M | x1.5 Energy/s | Momentum, **Ember Momentum** (Rebirth Tree) |
| cap | Singularity | Capstone | 1 | 5M | x2 | 5M | +1 final multiplier | Overdrive, Grid Mastery, Lucky Star |

## Rebirth Tree (Rebirth Points)

| Slot | Upgrade | Branch | Max | Cost (lvl 1) | Growth | Total to max | Effect per level | Needs |
|---|---|---|---|---|---|---|---|---|
| root | Ember Core | Core | 1 | 1 | x2 | 1 | x2 Energy gain. Reveals Reborn Fist in the Main Tree | - |
| l1 | Ember Surge | Power | 5 | 1 | x2 | 31 | x1.5 Energy gain | Ember Core |
| l2 | Ember Strike | Power | 5 | 2 | x2 | 62 | x1.5 Energy per click; +1 crit damage | Ember Surge |
| ls1 | Ember Head Start | Power | 5 | 2 | x2 | 62 | +1K starting Energy after a reset | Ember Surge |
| l3 | Ember Engine | Power | 5 | 3 | x2 | 93 | x1.5 Energy/s. Reveals Shatter in the Main Tree | Ember Strike |
| ls2 | Ember Fortune | Power | 5 | 3 | x2 | 93 | +4% crit chance | Ember Head Start |
| l4 | Ember Dominion | Power | 2 | 4 | x2 | 12 | x3 Energy gain | Ember Engine, Ember Fortune |
| m1 | Ember Harvest | Economy | 8 | 1 | x1.5 | 47 | +0.25 Rebirth Point gain | Ember Core |
| m2 | Ember Refinery | Economy | 5 | 2 | x2 | 62 | x1.5 Energy gain. Reveals Fortune's Favor in the Main Tree | Ember Harvest |
| m3 | Ember Hoard | Economy | 5 | 3 | x2 | 93 | +0.5 Rebirth Point gain | Ember Refinery, Ember Head Start |
| m4 | Ember Mastery | Economy | 2 | 4 | x2 | 12 | x2 Rebirth Point gain | Ember Hoard, Ember Bound |
| r1 | Ember Stride | Explorer | 5 | 1 | x2 | 31 | +4 walk speed | Ember Core |
| r2 | Ember Gale | Explorer | 5 | 2 | x2 | 62 | x1.25 Energy/s | Ember Stride |
| rs1 | Ember Tempo | Explorer | 4 | 2 | x2 | 30 | -0.05 s click cooldown | Ember Stride |
| r3 | Ember Momentum | Explorer | 4 | 3 | x2 | 45 | x1.25 Energy gain. Reveals Reborn Engine in the Main Tree | Ember Gale |
| rs2 | Ember Bound | Explorer | 3 | 3 | x2 | 21 | +15 jump power | Ember Tempo |
| r4 | Ember Zenith | Explorer | 3 | 4 | x2 | 28 | x2 Energy gain | Ember Momentum, Ember Bound |
| x1 | Ember Ascendant Surge | Core | 5 | 4 | x2 | 124 | x2 Energy gain | Ember Surge, **Astral Core** (Ascension Tree) |
| x2 | Ember Ascendant Echo | Core | 5 | 4 | x2 | 124 | x1.5 Rebirth Point gain | Ember Stride, **Astral Refinery** (Ascension Tree) |
| x3 | Ember Distill | Core | 3 | 8 | x2 | 56 | x2 Energy gain | Ember Engine, **Astral Engine** (Ascension Tree) |
| x4 | Ember Cascade | Core | 5 | 8 | x2 | 248 | x1.5 Energy gain | Ember Momentum, **Astral Momentum** (Ascension Tree) |
| cap | Ember Apex | Capstone | 1 | 23 | x2 | 23 | x3 Energy gain; x2 Rebirth Point gain | Ember Dominion, Ember Mastery, Ember Zenith |

## Ascension Tree (Shards)

| Slot | Upgrade | Branch | Max | Cost (lvl 1) | Growth | Total to max | Effect per level | Needs |
|---|---|---|---|---|---|---|---|---|
| root | Astral Core | Core | 1 | 1 | x2 | 1 | x2 Energy gain; x2 Rebirth Point gain. Reveals Ember Ascendant Surge in the Rebirth Tree | - |
| l1 | Astral Surge | Power | 5 | 1 | x2 | 31 | x1.5 Energy gain | Astral Core |
| l2 | Astral Strike | Power | 5 | 2 | x2 | 62 | x1.5 Energy per click; +1 crit damage | Astral Surge |
| ls1 | Astral Head Start | Power | 5 | 2 | x2 | 62 | +100K starting Energy after a reset | Astral Surge |
| l3 | Astral Engine | Power | 5 | 3 | x2 | 93 | x1.5 Energy/s. Reveals Ember Distill in the Rebirth Tree | Astral Strike |
| ls2 | Astral Fortune | Power | 5 | 3 | x2 | 93 | +4% crit chance | Astral Head Start |
| l4 | Astral Dominion | Power | 2 | 4 | x2 | 12 | x3 Energy gain | Astral Engine, Astral Fortune |
| m1 | Astral Harvest | Economy | 8 | 1 | x1.5 | 47 | +0.25 Shard gain | Astral Core |
| m2 | Astral Refinery | Economy | 5 | 2 | x2 | 62 | x1.5 Rebirth Point gain. Reveals Ember Ascendant Echo in the Rebirth Tree | Astral Harvest |
| m3 | Astral Hoard | Economy | 5 | 3 | x2 | 93 | +0.5 Shard gain | Astral Refinery, Astral Head Start |
| m4 | Astral Mastery | Economy | 2 | 4 | x2 | 12 | x2 Shard gain | Astral Hoard, Astral Bound |
| r1 | Astral Stride | Explorer | 5 | 1 | x2 | 31 | +4 walk speed | Astral Core |
| r2 | Astral Gale | Explorer | 5 | 2 | x2 | 62 | x1.25 Energy/s | Astral Stride |
| rs1 | Astral Tempo | Explorer | 4 | 2 | x2 | 30 | -0.05 s click cooldown | Astral Stride |
| r3 | Astral Momentum | Explorer | 4 | 3 | x2 | 45 | x1.25 Energy gain. Reveals Ember Cascade in the Rebirth Tree | Astral Gale |
| rs2 | Astral Bound | Explorer | 3 | 3 | x2 | 21 | +15 jump power | Astral Tempo |
| r4 | Astral Zenith | Explorer | 3 | 4 | x2 | 28 | x2 Energy gain; x2 Rebirth Point gain | Astral Momentum, Astral Bound |
| x1 | Astral Ascendant Surge | Core | 5 | 4 | x2 | 124 | x2 Energy gain | Astral Surge, **Aether Core** (Aether Tree) |
| x2 | Astral Ascendant Echo | Core | 5 | 4 | x2 | 124 | x1.5 Shard gain | Astral Stride, **Aether Refinery** (Aether Tree) |
| x3 | Astral Distill | Core | 3 | 8 | x2 | 56 | x2 Rebirth Point gain | Astral Engine, **Aether Engine** (Aether Tree) |
| x4 | Astral Cascade | Core | 5 | 8 | x2 | 248 | x1.5 Energy gain; x1.5 Rebirth Point gain | Astral Momentum, **Aether Momentum** (Aether Tree) |
| cap | Astral Apex | Capstone | 1 | 23 | x2 | 23 | x3 Energy gain; x3 Rebirth Point gain; x2 Shard gain | Astral Dominion, Astral Mastery, Astral Zenith |

## Aether Tree (Aether)

| Slot | Upgrade | Branch | Max | Cost (lvl 1) | Growth | Total to max | Effect per level | Needs |
|---|---|---|---|---|---|---|---|---|
| root | Aether Core | Core | 1 | 1 | x2 | 1 | x2 Energy gain; x2 Rebirth Point gain; x2 Shard gain. Reveals Astral Ascendant Surge in the Ascension Tree | - |
| l1 | Aether Surge | Power | 5 | 1 | x2 | 31 | x1.5 Energy gain | Aether Core |
| l2 | Aether Strike | Power | 5 | 2 | x2 | 62 | x1.5 Energy per click; +1 crit damage | Aether Surge |
| ls1 | Aether Head Start | Power | 5 | 2 | x2 | 62 | +10M starting Energy after a reset | Aether Surge |
| l3 | Aether Engine | Power | 5 | 3 | x2 | 93 | x1.5 Energy/s. Reveals Astral Distill in the Ascension Tree | Aether Strike |
| ls2 | Aether Fortune | Power | 5 | 3 | x2 | 93 | +4% crit chance | Aether Head Start |
| l4 | Aether Dominion | Power | 2 | 4 | x2 | 12 | x3 Energy gain | Aether Engine, Aether Fortune |
| m1 | Aether Harvest | Economy | 8 | 1 | x1.5 | 47 | +0.25 Aether gain | Aether Core |
| m2 | Aether Refinery | Economy | 5 | 2 | x2 | 62 | x1.5 Shard gain. Reveals Astral Ascendant Echo in the Ascension Tree | Aether Harvest |
| m3 | Aether Hoard | Economy | 5 | 3 | x2 | 93 | +0.5 Aether gain | Aether Refinery, Aether Head Start |
| m4 | Aether Mastery | Economy | 2 | 4 | x2 | 12 | x2 Aether gain | Aether Hoard, Aether Bound |
| r1 | Aether Stride | Explorer | 5 | 1 | x2 | 31 | +4 walk speed | Aether Core |
| r2 | Aether Gale | Explorer | 5 | 2 | x2 | 62 | x1.25 Energy/s | Aether Stride |
| rs1 | Aether Tempo | Explorer | 4 | 2 | x2 | 30 | -0.05 s click cooldown | Aether Stride |
| r3 | Aether Momentum | Explorer | 4 | 3 | x2 | 45 | x1.25 Energy gain. Reveals Astral Cascade in the Ascension Tree | Aether Gale |
| rs2 | Aether Bound | Explorer | 3 | 3 | x2 | 21 | +15 jump power | Aether Tempo |
| r4 | Aether Zenith | Explorer | 3 | 4 | x2 | 28 | x2 Energy gain; x2 Rebirth Point gain; x2 Shard gain | Aether Momentum, Aether Bound |
| x1 | Aether Ascendant Surge | Core | 5 | 4 | x2 | 124 | x2 Energy gain | Aether Surge, **Umbral Core** (Umbra Tree) |
| x2 | Aether Ascendant Echo | Core | 5 | 4 | x2 | 124 | x1.5 Aether gain | Aether Stride, **Umbral Refinery** (Umbra Tree) |
| x3 | Aether Distill | Core | 3 | 8 | x2 | 56 | x2 Shard gain | Aether Engine, **Umbral Engine** (Umbra Tree) |
| x4 | Aether Cascade | Core | 5 | 8 | x2 | 248 | x1.5 Energy gain; x1.5 Rebirth Point gain; x1.5 Shard gain | Aether Momentum, **Umbral Momentum** (Umbra Tree) |
| cap | Aether Apex | Capstone | 1 | 23 | x2 | 23 | x3 Energy gain; x3 Rebirth Point gain; x3 Shard gain; x2 Aether gain | Aether Dominion, Aether Mastery, Aether Zenith |

## Umbra Tree (Umbra)

| Slot | Upgrade | Branch | Max | Cost (lvl 1) | Growth | Total to max | Effect per level | Needs |
|---|---|---|---|---|---|---|---|---|
| root | Umbral Core | Core | 1 | 1 | x2 | 1 | x2 Energy gain; x2 Rebirth Point gain; x2 Shard gain; x2 Aether gain. Reveals Aether Ascendant Surge in the Aether Tree | - |
| l1 | Umbral Surge | Power | 5 | 1 | x2 | 31 | x1.5 Energy gain | Umbral Core |
| l2 | Umbral Strike | Power | 5 | 2 | x2 | 62 | x1.5 Energy per click; +1 crit damage | Umbral Surge |
| ls1 | Umbral Head Start | Power | 5 | 2 | x2 | 62 | +1B starting Energy after a reset | Umbral Surge |
| l3 | Umbral Engine | Power | 5 | 3 | x2 | 93 | x1.5 Energy/s. Reveals Aether Distill in the Aether Tree | Umbral Strike |
| ls2 | Umbral Fortune | Power | 5 | 3 | x2 | 93 | +4% crit chance | Umbral Head Start |
| l4 | Umbral Dominion | Power | 2 | 4 | x2 | 12 | x3 Energy gain | Umbral Engine, Umbral Fortune |
| m1 | Umbral Harvest | Economy | 8 | 1 | x1.5 | 47 | +0.25 Umbra gain | Umbral Core |
| m2 | Umbral Refinery | Economy | 5 | 2 | x2 | 62 | x1.5 Aether gain. Reveals Aether Ascendant Echo in the Aether Tree | Umbral Harvest |
| m3 | Umbral Hoard | Economy | 5 | 3 | x2 | 93 | +0.5 Umbra gain | Umbral Refinery, Umbral Head Start |
| m4 | Umbral Mastery | Economy | 2 | 4 | x2 | 12 | x2 Umbra gain | Umbral Hoard, Umbral Bound |
| r1 | Umbral Stride | Explorer | 5 | 1 | x2 | 31 | +4 walk speed | Umbral Core |
| r2 | Umbral Gale | Explorer | 5 | 2 | x2 | 62 | x1.25 Energy/s | Umbral Stride |
| rs1 | Umbral Tempo | Explorer | 4 | 2 | x2 | 30 | -0.05 s click cooldown | Umbral Stride |
| r3 | Umbral Momentum | Explorer | 4 | 3 | x2 | 45 | x1.25 Energy gain. Reveals Aether Cascade in the Aether Tree | Umbral Gale |
| rs2 | Umbral Bound | Explorer | 3 | 3 | x2 | 21 | +15 jump power | Umbral Tempo |
| r4 | Umbral Zenith | Explorer | 3 | 4 | x2 | 28 | x2 Energy gain; x2 Rebirth Point gain; x2 Shard gain; x2 Aether gain | Umbral Momentum, Umbral Bound |
| x1 | Umbral Ascendant Surge | Core | 5 | 4 | x2 | 124 | x2 Energy gain | Umbral Surge, **Prism Core** (Prism Tree) |
| x2 | Umbral Ascendant Echo | Core | 5 | 4 | x2 | 124 | x1.5 Umbra gain | Umbral Stride, **Prism Refinery** (Prism Tree) |
| x3 | Umbral Distill | Core | 3 | 8 | x2 | 56 | x2 Aether gain | Umbral Engine, **Prism Engine** (Prism Tree) |
| x4 | Umbral Cascade | Core | 5 | 8 | x2 | 248 | x1.5 Energy gain; x1.5 Rebirth Point gain; x1.5 Shard gain; x1.5 Aether gain | Umbral Momentum, **Prism Momentum** (Prism Tree) |
| cap | Umbral Apex | Capstone | 1 | 23 | x2 | 23 | x3 Energy gain; x3 Rebirth Point gain; x3 Shard gain; x3 Aether gain; x2 Umbra gain | Umbral Dominion, Umbral Mastery, Umbral Zenith |

## Prism Tree (Prism)

| Slot | Upgrade | Branch | Max | Cost (lvl 1) | Growth | Total to max | Effect per level | Needs |
|---|---|---|---|---|---|---|---|---|
| root | Prism Core | Core | 1 | 1 | x2 | 1 | x2 Energy gain; x2 Rebirth Point gain; x2 Shard gain; x2 Aether gain; x2 Umbra gain. Reveals Umbral Ascendant Surge in the Umbra Tree | - |
| l1 | Prism Surge | Power | 5 | 1 | x2 | 31 | x1.5 Energy gain | Prism Core |
| l2 | Prism Strike | Power | 5 | 2 | x2 | 62 | x1.5 Energy per click; +1 crit damage | Prism Surge |
| ls1 | Prism Head Start | Power | 5 | 2 | x2 | 62 | +100B starting Energy after a reset | Prism Surge |
| l3 | Prism Engine | Power | 5 | 3 | x2 | 93 | x1.5 Energy/s. Reveals Umbral Distill in the Umbra Tree | Prism Strike |
| ls2 | Prism Fortune | Power | 5 | 3 | x2 | 93 | +4% crit chance | Prism Head Start |
| l4 | Prism Dominion | Power | 2 | 4 | x2 | 12 | x3 Energy gain | Prism Engine, Prism Fortune |
| m1 | Prism Harvest | Economy | 8 | 1 | x1.5 | 47 | +0.25 Prism gain | Prism Core |
| m2 | Prism Refinery | Economy | 5 | 2 | x2 | 62 | x1.5 Umbra gain. Reveals Umbral Ascendant Echo in the Umbra Tree | Prism Harvest |
| m3 | Prism Hoard | Economy | 5 | 3 | x2 | 93 | +0.5 Prism gain | Prism Refinery, Prism Head Start |
| m4 | Prism Mastery | Economy | 2 | 4 | x2 | 12 | x2 Prism gain | Prism Hoard, Prism Bound |
| r1 | Prism Stride | Explorer | 5 | 1 | x2 | 31 | +4 walk speed | Prism Core |
| r2 | Prism Gale | Explorer | 5 | 2 | x2 | 62 | x1.25 Energy/s | Prism Stride |
| rs1 | Prism Tempo | Explorer | 4 | 2 | x2 | 30 | -0.05 s click cooldown | Prism Stride |
| r3 | Prism Momentum | Explorer | 4 | 3 | x2 | 45 | x1.25 Energy gain. Reveals Umbral Cascade in the Umbra Tree | Prism Gale |
| rs2 | Prism Bound | Explorer | 3 | 3 | x2 | 21 | +15 jump power | Prism Tempo |
| r4 | Prism Zenith | Explorer | 3 | 4 | x2 | 28 | x2 Energy gain; x2 Rebirth Point gain; x2 Shard gain; x2 Aether gain; x2 Umbra gain | Prism Momentum, Prism Bound |
| x1 | Prism Ascendant Surge | Core | 5 | 4 | x2 | 124 | x2 Energy gain | Prism Surge |
| x2 | Prism Ascendant Echo | Core | 5 | 4 | x2 | 124 | x1.5 Prism gain | Prism Stride |
| x3 | Prism Distill | Core | 3 | 8 | x2 | 56 | x2 Umbra gain | Prism Engine |
| x4 | Prism Cascade | Core | 5 | 8 | x2 | 248 | x1.5 Energy gain; x1.5 Rebirth Point gain; x1.5 Shard gain; x1.5 Aether gain; x1.5 Umbra gain | Prism Momentum |
| cap | Prism Apex | Capstone | 1 | 23 | x2 | 23 | x3 Energy gain; x3 Rebirth Point gain; x3 Shard gain; x3 Aether gain; x3 Umbra gain; x2 Prism gain | Prism Dominion, Prism Mastery, Prism Zenith |
