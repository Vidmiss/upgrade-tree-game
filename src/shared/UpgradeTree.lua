-- UpgradeTree (ModuleScript in ReplicatedStorage)
-- Single source of truth: the currency layers, every upgrade, its cost and
-- effects, and the reset (Rebirth, Ascend, ...) rules. The server validates
-- with it and the client draws from it.
--
-- Layers: Energy is earned by playing. Every later currency is earned by
-- resetting the layer below it, after buying that layer's capstone. A reset
-- wipes all lower currencies and trees and pays out the new currency, which is
-- spent in its own tree on boosts to the layers below.

local Tree = {}

Tree.MIN_CLICK_COOLDOWN = 0.2
Tree.MAX_WALK_SPEED = 60
Tree.MAX_JUMP_POWER = 75
Tree.AUTO_CLICK_SECONDS = 5 -- the crystal clicks itself this often, for free (slow automatic Energy)

-- Developer panel: how much one click of a currency's button gives.
Tree.DEV_GRANT_ENERGY = 1e12
Tree.DEV_GRANT_OTHER = 1e6

-- Starting values for every stat. Upgrades add to these, then multiply.
Tree.BaseStats = {
	ClickPower = 1, -- energy per crystal click
	ClickCooldown = 1, -- seconds between crystal clicks
	Passive = 0, -- energy per second
	Multiplier = 1, -- additive Energy income multiplier
	FinalMult = 1, -- Singularity
	CritChance = 0, -- 0..1
	CritMult = 2, -- crit click = click * CritMult
	WalkSpeed = 16,
	JumpPower = 50,
	StartEnergy = 0, -- Energy you start with after any reset
	AutoClickSeconds = Tree.AUTO_CLICK_SECONDS, -- the free automatic crystal click (the Auto Clicker pass speeds it up)
	-- One gain multiplier per layer (see Tree.Layers[].gainStat)
	EnergyMult = 1,
	RebirthGain = 1,
	ShardGain = 1,
	AetherGain = 1,
	UmbraGain = 1,
	PrismGain = 1,
}

export type Effect = { stat: string, add: number?, mul: number? }
export type Node = {
	id: string,
	name: string,
	tree: string, -- layer id
	slot: string, -- key in the shared layout (SLOTS)
	branch: string,
	pos: Vector2, -- (column, row) in the tree
	baseCost: number,
	costGrowth: number,
	maxLevel: number,
	requires: { string },
	effects: { Effect },
	desc: string?, -- only for upgrades without stat effects (unlocks)
}

-- World layout, in studs. The server builds the 3D trees from these.
Tree.Layout = {
	SpacingX = 26,
	SpacingZ = 18, -- rows; all six trees must still fit on a 2048-stud Baseplate
	PanelSize = Vector3.new(17.5, 1, 10), -- 1 stud tall: sticks out of the ground a little, still easy to step onto
	GroundY = 0, -- trees lie on the ground (the Baseplate's top surface)
	Margin = 8, -- gap between the outer panels and the floor label
	NearMargin = 20, -- extra room at the start end for the floor label
	ResetRow = 7.6, -- where a tree's reset panel sits, just past its capstone (row 6)
	TreeRows = 12, -- each tree's length in rows, including the gap for the hills between trees (Valley.server.lua)
}

-- The trees stand in a row: each starts a little past the previous one's reset panel.
local function treeOrigin(k: number): Vector3
	local L = Tree.Layout
	return Vector3.new(0, 0, -60 - (k - 1) * L.TreeRows * L.SpacingZ)
end

---------------------------------------------------------------------------
-- Currency layers, in order. `origin` is where the tree's first upgrade sits;
-- rows grow toward -Z, and each tree continues where the previous one ends.
---------------------------------------------------------------------------
local function geometric(base: number, step: number)
	return function(row: number): number
		return base * step ^ row
	end
end

-- By row (row 0 first). Rows 1-4 are the three branches, row 6 is Singularity.
local MAIN_ROW_COST = { 6, 80, 1_500, 25_000, 300_000, 1_500_000, 5_000_000 }

Tree.Layers = {
	{
		id = "Main", name = "Main Tree", currency = "Energy", gainStat = "EnergyMult",
		color = Color3.fromRGB(80, 200, 255), origin = treeOrigin(1),
		rowCost = function(row: number): number
			return MAIN_ROW_COST[math.floor(row) + 1] or MAIN_ROW_COST[#MAIN_ROW_COST]
		end,
		growth = 1.6,
		description = "Earn Energy at the crystal, then spend it here.",
	},
	{
		id = "Rebirth", name = "Rebirth Tree", currency = "Rebirth Points", resetName = "Rebirth", gainStat = "RebirthGain",
		color = Color3.fromRGB(255, 140, 50), origin = treeOrigin(2), prefix = "Ember",
		rowCost = geometric(1, 1.4), growth = 1.5,
		reqBase = 10_000_000, reqGrowth = 3, -- Energy earned this run: 10M, then x3 per Rebirth
	},
	{
		id = "Ascension", name = "Ascension Tree", currency = "Shards", resetName = "Ascend", gainStat = "ShardGain",
		color = Color3.fromRGB(180, 110, 255), origin = treeOrigin(3), prefix = "Astral",
		rowCost = geometric(1, 1.4), growth = 1.5,
		reqBase = 500, reqGrowth = 2.5,
	},
	{
		id = "Aether", name = "Aether Tree", currency = "Aether", resetName = "Transcend", gainStat = "AetherGain",
		color = Color3.fromRGB(80, 230, 140), origin = treeOrigin(4), prefix = "Aether",
		rowCost = geometric(1, 1.4), growth = 1.5,
		reqBase = 500, reqGrowth = 2.5,
	},
	{
		id = "Umbra", name = "Umbra Tree", currency = "Umbra", resetName = "Eclipse", gainStat = "UmbraGain",
		color = Color3.fromRGB(255, 80, 160), origin = treeOrigin(5), prefix = "Umbral",
		rowCost = geometric(1, 1.4), growth = 1.5,
		reqBase = 500, reqGrowth = 2.5,
	},
	{
		id = "Prism", name = "Prism Tree", currency = "Prism", resetName = "Genesis", gainStat = "PrismGain",
		color = Color3.fromRGB(255, 220, 90), origin = treeOrigin(6), prefix = "Prism",
		rowCost = geometric(1, 1.4), growth = 1.5,
		reqBase = 500, reqGrowth = 2.5,
	},
}

Tree.LayerById = {}
Tree.LayerIndex = {}
for i, layer in ipairs(Tree.Layers) do
	Tree.LayerById[layer.id] = layer
	Tree.LayerIndex[layer.id] = i
end

---------------------------------------------------------------------------
-- Shared layout: every tree has the same 22 slots. A root, then three branches
-- (Power, Economy, Explorer) that join at a capstone. Power and Explorer each
-- split into two paths that meet again; Economy needs a side path from each
-- of them. Four "unlock" slots (x1-x4) sit off to the sides and are revealed
-- by upgrades in the next tree up (see UNLOCKERS).
---------------------------------------------------------------------------
type Slot = { key: string, col: number, row: number, req: { string } }
local SLOTS: { Slot } = {
	{ key = "root", col = 0, row = 0, req = {} },
	-- Power: main path down column -2, side path down column -1, merging at l4
	{ key = "l1", col = -2, row = 1, req = { "root" } },
	{ key = "l2", col = -2, row = 2, req = { "l1" } },
	{ key = "ls1", col = -1, row = 2, req = { "l1" } },
	{ key = "l3", col = -2, row = 3, req = { "l2" } },
	{ key = "ls2", col = -1, row = 3, req = { "ls1" } },
	{ key = "l4", col = -2, row = 4, req = { "l3", "ls2" } },
	-- Economy: straight down the middle, pulling in both side paths
	{ key = "m1", col = 0, row = 1, req = { "root" } },
	{ key = "m2", col = 0, row = 2, req = { "m1" } },
	{ key = "m3", col = 0, row = 3, req = { "m2", "ls1" } },
	{ key = "m4", col = 0, row = 4, req = { "m3", "rs2" } },
	-- Explorer: mirror of Power
	{ key = "r1", col = 2, row = 1, req = { "root" } },
	{ key = "r2", col = 2, row = 2, req = { "r1" } },
	{ key = "rs1", col = 1, row = 2, req = { "r1" } },
	{ key = "r3", col = 2, row = 3, req = { "r2" } },
	{ key = "rs2", col = 1, row = 3, req = { "rs1" } },
	{ key = "r4", col = 2, row = 4, req = { "r3", "rs2" } },
	-- Unlock slots, also gated by the tree above
	{ key = "x1", col = -3, row = 2, req = { "l1" } },
	{ key = "x2", col = 3, row = 2, req = { "r1" } },
	{ key = "x3", col = -3, row = 4, req = { "l3" } },
	{ key = "x4", col = 3, row = 4, req = { "r3" } },
	{ key = "cap", col = 0, row = 6, req = { "l4", "m4", "r4" } },
}

-- Unlock slot in a tree -> the slot in the next tree up that reveals it.
local UNLOCKERS = { x1 = "root", x2 = "m2", x3 = "l3", x4 = "r3" }

local function add(stat: string, v: number): Effect
	return { stat = stat, add = v }
end
local function mul(stat: string, v: number): Effect
	return { stat = stat, mul = v }
end

-- Main tree contents: slot = { id, name, maxLevel, effects, costMultiplier? }.
-- Ids match the earlier version of the game so old saves keep their levels.
local MAIN = {
	root = { "spark", "First Spark", 5, { add("ClickPower", 1) } },
	-- Power: clicking and crits
	l1 = { "strike", "Power Strike", 10, { add("ClickPower", 2) } },
	l2 = { "ironfist", "Iron Fist", 10, { add("ClickPower", 8) } },
	ls1 = { "quickhands", "Quick Hands", 8, { add("ClickCooldown", -0.1) } },
	l3 = { "titan", "Titan Touch", 10, { add("ClickPower", 60) } },
	ls2 = { "lucky", "Lucky Hit", 6, { add("CritChance", 0.05), add("CritMult", 0.5) } },
	l4 = { "overdrive", "Overdrive", 3, { mul("ClickPower", 2) } },
	-- Economy: passive income and multipliers
	m1 = { "generator", "Generator", 10, { add("Passive", 1) } },
	m2 = { "reactor", "Reactor", 10, { add("Passive", 10), add("Multiplier", 0.1) } },
	m3 = { "fusion", "Fusion Core", 10, { add("Passive", 100), add("Multiplier", 0.2) } },
	m4 = { "gridmastery", "Grid Mastery", 3, { add("Multiplier", 1) } },
	-- Explorer: movement, luck and a little income
	r1 = { "swift", "Swift Feet", 5, { add("WalkSpeed", 3) } },
	r2 = { "fortune", "Fortune", 5, { add("CritChance", 0.04) } },
	rs1 = { "spring", "Spring Legs", 5, { add("JumpPower", 10) } },
	r3 = { "momentum", "Momentum", 6, { add("Multiplier", 0.1) } },
	rs2 = { "rocket", "Rocket Boots", 3, { add("WalkSpeed", 5), add("JumpPower", 15) } },
	r4 = { "luckystar", "Lucky Star", 3, { add("CritChance", 0.05), add("CritMult", 1) } },
	-- Revealed by upgrades in the Rebirth Tree
	x1 = { "rebornfist", "Reborn Fist", 5, { mul("ClickPower", 1.5) }, 4 },
	x2 = { "fortunefavor", "Fortune's Favor", 5, { add("CritChance", 0.03), add("CritMult", 0.5) }, 4 },
	x3 = { "shatter", "Shatter", 5, { add("CritMult", 2) }, 4 },
	x4 = { "rebornengine", "Reborn Engine", 5, { mul("Passive", 1.5) }, 4 },
	cap = { "singularity", "Singularity", 1, { add("FinalMult", 1) } },
}

-- Every prestige tree follows one recipe, scaled to its place in the chain:
-- the left branch boosts Energy, the middle boosts this currency and the one
-- below it, the right is movement, speed and boosts to every lower currency.
-- Slot = { role name, maxLevel, effects, costMultiplier? }.
local function prestigeRecipe(k: number)
	local own = Tree.Layers[k].gainStat
	local prev = Tree.Layers[k - 1].gainStat
	local function lower(m: number, extra: Effect?): { Effect }
		local list = {}
		for j = 1, k - 1 do
			table.insert(list, mul(Tree.Layers[j].gainStat, m))
		end
		if extra then
			table.insert(list, extra)
		end
		return list
	end
	local start = 1000 * 100 ^ (k - 2)
	return {
		root = { "Core", 1, lower(2) },
		l1 = { "Surge", 5, { mul("EnergyMult", 1.5) } },
		l2 = { "Strike", 5, { mul("ClickPower", 1.5), add("CritMult", 1) } },
		ls1 = { "Head Start", 5, { add("StartEnergy", start) } },
		l3 = { "Engine", 5, { mul("Passive", 1.5) } },
		ls2 = { "Fortune", 5, { add("CritChance", 0.04) } },
		l4 = { "Dominion", 2, { mul("EnergyMult", 3) } },
		m1 = { "Harvest", 8, { add(own, 0.25) } },
		m2 = { "Refinery", 5, { mul(prev, 1.5) } },
		m3 = { "Hoard", 5, { add(own, 0.5) } },
		m4 = { "Mastery", 2, { mul(own, 2) } },
		r1 = { "Stride", 5, { add("WalkSpeed", 4) } },
		r2 = { "Gale", 5, { mul("Passive", 1.25) } },
		rs1 = { "Tempo", 4, { add("ClickCooldown", -0.05) } },
		r3 = { "Momentum", 4, { mul("EnergyMult", 1.25) } },
		rs2 = { "Bound", 3, { add("JumpPower", 15) } },
		r4 = { "Zenith", 3, lower(2) },
		x1 = { "Ascendant Surge", 5, { mul("EnergyMult", 2) }, 2 },
		x2 = { "Ascendant Echo", 5, { mul(own, 1.5) }, 2 },
		x3 = { "Distill", 3, { mul(prev, 2) }, 2 },
		x4 = { "Cascade", 5, lower(1.5), 2 },
		cap = { "Apex", 1, lower(3, mul(own, 2)), 3 },
	}
end

local BRANCH_BY_PREFIX = { l = "Power", m = "Economy", r = "Explorer", x = "Core" }

-- Round to two significant figures, so costs read cleanly.
local function nice(x: number): number
	if x < 10 then
		return math.max(1, math.floor(x + 0.5))
	end
	local p = 10 ^ (math.floor(math.log10(x)) - 1)
	return math.floor(x / p + 0.5) * p
end

Tree.Nodes = {} :: { Node }
Tree.ById = {} :: { [string]: Node }

for k, layer in ipairs(Tree.Layers) do
	local recipe = if k == 1 then MAIN else prestigeRecipe(k)
	local idByKey = {}
	for _, slot in ipairs(SLOTS) do
		local spec = recipe[slot.key]
		assert(spec, ("Tree %s has nothing in slot %s"):format(layer.id, slot.key))
		local id, name, maxLevel, effects, costMul
		if k == 1 then
			id, name, maxLevel, effects, costMul = spec[1], spec[2], spec[3], spec[4], spec[5]
		else
			id = layer.id:lower() .. "_" .. slot.key
			name, maxLevel, effects, costMul = layer.prefix .. " " .. spec[1], spec[2], spec[3], spec[4]
		end
		assert(Tree.ById[id] == nil, "Duplicate upgrade id: " .. id)
		local node: Node = {
			id = id,
			name = name,
			tree = layer.id,
			slot = slot.key,
			branch = if slot.key == "root" then "Core"
				elseif slot.key == "cap" then "Capstone"
				else BRANCH_BY_PREFIX[slot.key:sub(1, 1)],
			pos = Vector2.new(slot.col, slot.row),
			baseCost = nice(layer.rowCost(slot.row) * (costMul or 1)),
			costGrowth = if maxLevel <= 5 then 2 else layer.growth,
			maxLevel = maxLevel,
			requires = {},
			effects = effects,
		}
		idByKey[slot.key] = id
		table.insert(Tree.Nodes, node)
		Tree.ById[id] = node
	end
	for _, slot in ipairs(SLOTS) do
		local node = Tree.ById[idByKey[slot.key]]
		for _, r in ipairs(slot.req) do
			table.insert(node.requires, idByKey[r])
		end
	end
	layer.capstone = idByKey.cap
	layer.idByKey = idByKey
end

-- Upgrades in each tree reveal the unlock slots of the tree below. The top
-- tree has nothing above it, so its unlock slots are ordinary upgrades.
for k = 1, #Tree.Layers - 1 do
	local here, above = Tree.Layers[k], Tree.Layers[k + 1]
	for targetKey, unlockerKey in pairs(UNLOCKERS) do
		local target = Tree.ById[here.idByKey[targetKey]]
		local unlocker = Tree.ById[above.idByKey[unlockerKey]]
		table.insert(target.requires, unlocker.id)
		unlocker.desc = ("Also unlocks %s in the %s."):format(target.name, here.name)
	end
end

-- Explanation on each tree's floor label.
for k = 2, #Tree.Layers do
	local layer, below = Tree.Layers[k], Tree.Layers[k - 1]
	layer.description = ("Buy %s, then %s at the end of the %s. It resets everything before it for %s, spent here on boosts."):format(
		Tree.ById[below.capstone].name,
		layer.resetName,
		below.name,
		layer.currency
	)
end

-- Self-checks: every tree is complete and every requirement exists.
for _, layer in ipairs(Tree.Layers) do
	local count = 0
	for _, node in ipairs(Tree.Nodes) do
		if node.tree == layer.id then
			count += 1
			for _, req in ipairs(node.requires) do
				assert(Tree.ById[req], ("Upgrade %s requires unknown id %s"):format(node.id, req))
			end
			for _, e in ipairs(node.effects) do
				assert(Tree.BaseStats[e.stat] ~= nil, ("Upgrade %s uses unknown stat %s"):format(node.id, e.stat))
			end
		end
	end
	assert(count == #SLOTS, ("Tree %s has %d upgrades, expected %d"):format(layer.id, count, #SLOTS))
end

-- Centre of a node's panel in the world.
function Tree.NodeWorldPosition(node: Node): Vector3
	local L = Tree.Layout
	local origin = Tree.LayerById[node.tree].origin
	return origin + Vector3.new(node.pos.X * L.SpacingX, L.GroundY + L.PanelSize.Y / 2, -node.pos.Y * L.SpacingZ)
end

Tree.BranchColors = {
	Core = Color3.fromRGB(255, 255, 255),
	Power = Color3.fromRGB(255, 110, 90),
	Economy = Color3.fromRGB(90, 200, 255),
	Explorer = Color3.fromRGB(120, 230, 120),
	Capstone = Color3.fromRGB(200, 120, 255),
}

function Tree.GetCost(node: Node, currentLevel: number): number
	return math.floor(node.baseCost * node.costGrowth ^ currentLevel)
end

function Tree.MissingRequirements(node: Node, levels: { [string]: number }): { string }
	local missing = {}
	for _, req in ipairs(node.requires) do
		if (levels[req] or 0) < 1 then
			table.insert(missing, req)
		end
	end
	return missing
end

-- Returns ok, reasonIfNot. `amount` is how much of this tree's currency you have.
function Tree.CanPurchase(node: Node, levels: { [string]: number }, amount: number): (boolean, string?)
	local level = levels[node.id] or 0
	if level >= node.maxLevel then
		return false, "Already maxed"
	end
	if #Tree.MissingRequirements(node, levels) > 0 then
		return false, "Locked: unlock the connected upgrades first"
	end
	if amount < Tree.GetCost(node, level) then
		return false, "Not enough " .. Tree.LayerById[node.tree].currency
	end
	return true, nil
end

-- `extra`: effects from outside the trees (game passes, see Store.lua), applied once each.
function Tree.ComputeStats(levels: { [string]: number }, extra: { Effect }?): { [string]: number }
	local s: { [string]: number } = table.clone(Tree.BaseStats)
	local muls: { [string]: number } = {}
	for _, e in ipairs(extra or {}) do
		if e.add then
			s[e.stat] += e.add
		end
		if e.mul then
			muls[e.stat] = (muls[e.stat] or 1) * e.mul
		end
	end
	for _, node in ipairs(Tree.Nodes) do
		local lvl = levels[node.id] or 0
		if lvl > 0 then
			for _, e in ipairs(node.effects) do
				if e.add then
					s[e.stat] += e.add * lvl
				end
				if e.mul then
					muls[e.stat] = (muls[e.stat] or 1) * e.mul ^ lvl
				end
			end
		end
	end
	for stat, m in pairs(muls) do -- adds first, then multipliers
		s[stat] *= m
	end
	s.CritChance = math.min(s.CritChance, 1)
	s.ClickCooldown = math.max(s.ClickCooldown, Tree.MIN_CLICK_COOLDOWN)
	s.AutoClickSeconds = math.max(s.AutoClickSeconds, 1) -- the server ticks once a second
	s.WalkSpeed = math.min(s.WalkSpeed, Tree.MAX_WALK_SPEED)
	s.JumpPower = math.min(s.JumpPower, Tree.MAX_JUMP_POWER)
	local mult = s.Multiplier * s.FinalMult * s.EnergyMult
	s.TotalMult = mult
	s.ClickValue = s.ClickPower * mult
	s.PassiveValue = s.Passive * mult
	return s
end

---------------------------------------------------------------------------
-- Resets. `p` is a player's progress: { levels, amounts, earned, resets },
-- where amounts/earned/resets are keyed by layer id. `earned` counts what was
-- gained since the last reset that wiped that currency.
---------------------------------------------------------------------------
function Tree.ResetRequirement(k: number, p): number
	local layer = Tree.Layers[k]
	return layer.reqBase * layer.reqGrowth ^ (p.resets[layer.id] or 0)
end

function Tree.CanReset(k: number, p): (boolean, string?)
	local layer, below = Tree.Layers[k], Tree.Layers[k - 1]
	if (p.levels[below.capstone] or 0) < 1 then
		return false, ("Buy %s first"):format(Tree.ById[below.capstone].name)
	end
	local need = Tree.ResetRequirement(k, p)
	local have = p.earned[below.id] or 0
	if have < need then
		return false, ("Earn %s %s this run (%s so far)"):format(Tree.Format(need), below.currency, Tree.Format(math.floor(have)))
	end
	return true, nil
end

-- How much of layer k's currency a reset pays now (call only when CanReset is true).
function Tree.ResetGain(k: number, p, stats): number
	local layer, below = Tree.Layers[k], Tree.Layers[k - 1]
	local ratio = (p.earned[below.id] or 0) / Tree.ResetRequirement(k, p)
	return math.max(1, math.floor(math.sqrt(ratio) * stats[layer.gainStat]))
end

local SUFFIXES = { "", "K", "M", "B", "T", "Qa", "Qi", "Sx", "Sp", "Oc", "No", "Dc" }
function Tree.Format(n: number): string
	n = tonumber(n) or 0
	if n < 1000 then
		if n == math.floor(n) then
			return tostring(math.floor(n))
		end
		return string.format("%.1f", n)
	end
	if n >= 1e36 then
		return string.format("%.2e", n) -- past the named suffixes
	end
	local i = 1
	while n >= 1000 and i < #SUFFIXES do
		n /= 1000
		i += 1
	end
	local fmt = if n >= 100 then "%.0f%s" elseif n >= 10 then "%.1f%s" else "%.2f%s"
	return string.format(fmt, n, SUFFIXES[i])
end

return Tree
