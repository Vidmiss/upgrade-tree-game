-- UpgradeTree (ModuleScript in ReplicatedStorage)
-- Single source of truth for the upgrade tree. Both the server (to validate
-- purchases) and the client (to draw the tree) read from this module.
--
-- To add a new upgrade: add an entry to Tree.Nodes. `pos` is a grid cell
-- (column, row) used for drawing; `requires` lists node ids that must be at
-- least level 1 before this node can be bought.

local Tree = {}

Tree.SHARD_BONUS = 0.10 -- each Ascension shard = +10% to all income
Tree.ASCEND_MIN = 1_000_000 -- energy earned this run needed to ascend

-- Starting values for every stat. Upgrades add to these.
Tree.BaseStats = {
	ClickPower = 1, -- energy per crystal click
	Passive = 0, -- energy per second
	Multiplier = 1, -- additive income multiplier
	FinalMult = 1, -- capstone multiplier (multiplicative with everything)
	CritChance = 0, -- 0..1
	CritMult = 2, -- crit click = click * CritMult
	WalkSpeed = 16,
	JumpPower = 50,
	OrbRate = 0, -- energy orbs spawned per minute
	OrbValue = 1, -- orb reward multiplier
	MagnetRange = 6, -- studs at which orbs are collected
}

export type Effect = { stat: string, add: number }
export type Node = {
	id: string,
	name: string,
	icon: string,
	desc: string,
	branch: string,
	pos: Vector2,
	baseCost: number,
	costGrowth: number,
	maxLevel: number,
	requires: { string },
	effects: { Effect },
	tree: string?, -- which platform it's on; defaults to "Points"
}

Tree.Nodes = {
	-- ROOT ---------------------------------------------------------------
	{
		id = "spark", name = "First Spark", icon = "✨", branch = "Core",
		desc = "+1 Energy per click.",
		pos = Vector2.new(0, 0), baseCost = 10, costGrowth = 1.6, maxLevel = 5,
		requires = {}, effects = { { stat = "ClickPower", add = 1 } },
	},

	-- POWER BRANCH (left): clicking & crits ------------------------------
	{
		id = "strike", name = "Power Strike", icon = "👊", branch = "Power",
		desc = "+2 Energy per click.",
		pos = Vector2.new(-3, 1), baseCost = 60, costGrowth = 1.55, maxLevel = 10,
		requires = { "spark" }, effects = { { stat = "ClickPower", add = 2 } },
	},
	{
		id = "lucky", name = "Lucky Hit", icon = "🍀", branch = "Power",
		desc = "+5% chance for a critical click.",
		pos = Vector2.new(-4, 2), baseCost = 300, costGrowth = 1.8, maxLevel = 6,
		requires = { "strike" }, effects = { { stat = "CritChance", add = 0.05 } },
	},
	{
		id = "devastate", name = "Devastate", icon = "💥", branch = "Power",
		desc = "Critical clicks deal +1x more.",
		pos = Vector2.new(-4, 3), baseCost = 2_000, costGrowth = 2.0, maxLevel = 5,
		requires = { "lucky" }, effects = { { stat = "CritMult", add = 1 } },
	},
	{
		id = "ironfist", name = "Iron Fist", icon = "🦾", branch = "Power",
		desc = "+6 Energy per click.",
		pos = Vector2.new(-2, 2), baseCost = 800, costGrowth = 1.6, maxLevel = 10,
		requires = { "strike" }, effects = { { stat = "ClickPower", add = 6 } },
	},
	{
		id = "titan", name = "Titan Touch", icon = "🗿", branch = "Power",
		desc = "+30 Energy per click.",
		pos = Vector2.new(-2, 3), baseCost = 12_000, costGrowth = 1.7, maxLevel = 10,
		requires = { "ironfist" }, effects = { { stat = "ClickPower", add = 30 } },
	},

	-- ECONOMY BRANCH (middle): passive income & multipliers --------------
	{
		id = "generator", name = "Generator", icon = "🔋", branch = "Economy",
		desc = "+1 Energy per second.",
		pos = Vector2.new(0, 1), baseCost = 40, costGrowth = 1.5, maxLevel = 10,
		requires = { "spark" }, effects = { { stat = "Passive", add = 1 } },
	},
	{
		id = "reactor", name = "Reactor", icon = "⚛️", branch = "Economy",
		desc = "+8 Energy per second.",
		pos = Vector2.new(0, 2), baseCost = 1_000, costGrowth = 1.6, maxLevel = 10,
		requires = { "generator" }, effects = { { stat = "Passive", add = 8 } },
	},
	{
		id = "amplifier", name = "Amplifier", icon = "📡", branch = "Economy",
		desc = "+15% to ALL Energy income.",
		pos = Vector2.new(0, 3), baseCost = 5_000, costGrowth = 1.9, maxLevel = 10,
		requires = { "reactor" }, effects = { { stat = "Multiplier", add = 0.15 } },
	},
	{
		id = "fusion", name = "Fusion Core", icon = "☀️", branch = "Economy",
		desc = "+60 Energy per second.",
		pos = Vector2.new(1, 3), baseCost = 20_000, costGrowth = 1.7, maxLevel = 10,
		requires = { "reactor" }, effects = { { stat = "Passive", add = 60 } },
	},
	{
		id = "overcharge", name = "Overcharge", icon = "⚡", branch = "Economy",
		desc = "+50% to ALL Energy income.",
		pos = Vector2.new(0, 4), baseCost = 60_000, costGrowth = 2.2, maxLevel = 5,
		requires = { "amplifier" }, effects = { { stat = "Multiplier", add = 0.5 } },
	},

	-- EXPLORER BRANCH (right): movement & energy orbs ---------------------
	{
		id = "swift", name = "Swift Feet", icon = "👟", branch = "Explorer",
		desc = "+3 Walk Speed.",
		pos = Vector2.new(3, 1), baseCost = 100, costGrowth = 1.7, maxLevel = 5,
		requires = { "spark" }, effects = { { stat = "WalkSpeed", add = 3 } },
	},
	{
		id = "orbs", name = "Energy Orbs", icon = "🔮", branch = "Explorer",
		desc = "Orbs spawn around the map (+4 per minute). Walk into them for a burst of Energy!",
		pos = Vector2.new(2, 2), baseCost = 400, costGrowth = 1.9, maxLevel = 5,
		requires = { "swift" }, effects = { { stat = "OrbRate", add = 4 } },
	},
	{
		id = "spring", name = "Spring Legs", icon = "🦘", branch = "Explorer",
		desc = "+10 Jump Power.",
		pos = Vector2.new(4, 2), baseCost = 350, costGrowth = 1.8, maxLevel = 5,
		requires = { "swift" }, effects = { { stat = "JumpPower", add = 10 } },
	},
	{
		id = "richorbs", name = "Rich Orbs", icon = "💎", branch = "Explorer",
		desc = "Orbs are worth +50% more.",
		pos = Vector2.new(2, 3), baseCost = 3_000, costGrowth = 2.0, maxLevel = 6,
		requires = { "orbs" }, effects = { { stat = "OrbValue", add = 0.5 } },
	},
	{
		id = "magnet", name = "Orb Magnet", icon = "🧲", branch = "Explorer",
		desc = "Collect orbs from +5 studs further away.",
		pos = Vector2.new(3, 3), baseCost = 2_000, costGrowth = 1.8, maxLevel = 5,
		requires = { "orbs" }, effects = { { stat = "MagnetRange", add = 5 } },
	},
	{
		id = "rocket", name = "Rocket Boots", icon = "🚀", branch = "Explorer",
		desc = "+5 Walk Speed and +15 Jump Power.",
		pos = Vector2.new(4, 3), baseCost = 10_000, costGrowth = 2.0, maxLevel = 3,
		requires = { "spring" },
		effects = { { stat = "WalkSpeed", add = 5 }, { stat = "JumpPower", add = 15 } },
	},

	-- CAPSTONE ------------------------------------------------------------
	{
		id = "singularity", name = "Singularity", icon = "🌌", branch = "Capstone",
		desc = "DOUBLES all Energy income. Requires mastery of all three branches.",
		pos = Vector2.new(0, 5), baseCost = 1_000_000, costGrowth = 1, maxLevel = 1,
		requires = { "titan", "overcharge", "richorbs" },
		effects = { { stat = "FinalMult", add = 1 } },
	},
} :: { Node }

-- Each tree is its own glowing platform in the world. A node's `tree` field
-- picks its platform (default "Points"). `origin` is where the tree's row-0,
-- column-0 node sits; rows grow toward -Z, columns run along X.
Tree.Trees = {
	Points = {
		title = "MAIN TREE",
		subtitle = "⚡ ENERGY",
		origin = Vector3.new(0, 0, -60),
		color = Color3.fromRGB(80, 200, 255),
	},
}

-- World layout, in studs. The server builds the 3D tree from these.
Tree.Layout = {
	SpacingX = 14,
	SpacingZ = 12,
	PanelSize = Vector3.new(10, 0.6, 6),
	PlatformTop = 1, -- height of the platform's top surface
	Margin = 8, -- platform border around the outer panels
	NearMargin = 18, -- extra room at the start end for the floor label
}

Tree.ById = {} :: { [string]: Node }
for _, node in ipairs(Tree.Nodes) do
	assert(Tree.ById[node.id] == nil, "Duplicate upgrade id: " .. node.id)
	node.tree = node.tree or "Points"
	assert(Tree.Trees[node.tree], ("Upgrade %s is in unknown tree %s"):format(node.id, node.tree))
	Tree.ById[node.id] = node
end
for _, node in ipairs(Tree.Nodes) do
	for _, req in ipairs(node.requires) do
		assert(Tree.ById[req], ("Upgrade %s requires unknown id %s"):format(node.id, req))
		assert(Tree.ById[req].tree == node.tree, ("Upgrade %s requires %s from another tree"):format(node.id, req))
	end
end

-- Centre of a node's panel in the world.
function Tree.NodeWorldPosition(node: Node): Vector3
	local L = Tree.Layout
	local origin = Tree.Trees[node.tree].origin
	return origin + Vector3.new(node.pos.X * L.SpacingX, L.PlatformTop + L.PanelSize.Y / 2, -node.pos.Y * L.SpacingZ)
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

-- Returns ok, reasonIfNot
function Tree.CanPurchase(node: Node, levels: { [string]: number }, energy: number): (boolean, string?)
	local level = levels[node.id] or 0
	if level >= node.maxLevel then
		return false, "Already maxed"
	end
	if #Tree.MissingRequirements(node, levels) > 0 then
		return false, "Locked: unlock the connected upgrades first"
	end
	if energy < Tree.GetCost(node, level) then
		return false, "Not enough Energy"
	end
	return true, nil
end

function Tree.ComputeStats(levels: { [string]: number }, shards: number?): { [string]: number }
	local s: { [string]: number } = {}
	for k, v in pairs(Tree.BaseStats) do
		s[k] = v
	end
	for _, node in ipairs(Tree.Nodes) do
		local lvl = levels[node.id] or 0
		if lvl > 0 then
			for _, e in ipairs(node.effects) do
				s[e.stat] += e.add * lvl
			end
		end
	end
	s.CritChance = math.min(s.CritChance, 1)
	local mult = s.Multiplier * s.FinalMult * (1 + Tree.SHARD_BONUS * (shards or 0))
	s.TotalMult = mult
	s.ClickValue = s.ClickPower * mult
	s.PassiveValue = s.Passive * mult
	s.OrbReward = (s.ClickPower * 15 + s.Passive * 10) * s.OrbValue * mult
	return s
end

function Tree.ShardsForRun(runEarned: number): number
	if runEarned < Tree.ASCEND_MIN then
		return 0
	end
	return math.floor(math.sqrt(runEarned / 250_000))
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
	local i = 1
	while n >= 1000 and i < #SUFFIXES do
		n /= 1000
		i += 1
	end
	local fmt = if n >= 100 then "%.0f%s" elseif n >= 10 then "%.1f%s" else "%.2f%s"
	return string.format(fmt, n, SUFFIXES[i])
end

return Tree
