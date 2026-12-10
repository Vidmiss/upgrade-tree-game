-- Store (ModuleScript in ReplicatedStorage)
-- Game passes (bought once, kept forever) and Energy packs (developer
-- products, bought as often as you like). The server grants them and the
-- client draws the store from this list.
--
-- Setting up: create each pass and product on the Creator Dashboard
-- (your experience > Monetization > Passes / Developer Products), then paste
-- its ID into `id` below. Anything left at 0 shows as "Coming soon" in the
-- store and can only be tried with the DEV panel. Prices come from Roblox,
-- so change them on the dashboard; `price` here is just a suggestion.

local Tree = require(script.Parent:WaitForChild("UpgradeTree"))

local Store = {}

export type Effect = { stat: string, add: number?, mul: number? }
export type Pass = { key: string, id: number, name: string, desc: string, price: number, effects: { Effect } }
export type Product = { key: string, id: number, name: string, seconds: number, min: number, price: number }

local function add(stat: string, v: number): Effect
	return { stat = stat, add = v }
end
local function mul(stat: string, v: number): Effect
	return { stat = stat, mul = v }
end

-- Every reset currency's gain (Rebirth Points up to Prism), x2.
local resetGains = {}
for k = 2, #Tree.Layers do
	table.insert(resetGains, mul(Tree.Layers[k].gainStat, 2))
end

Store.Passes = {
	{ key = "DoubleEnergy", id = 0, price = 199, name = "2x Energy",
		desc = "Double all Energy, from clicks and passive income.", effects = { mul("EnergyMult", 2) } },
	{ key = "AutoClicker", id = 0, price = 149, name = "Auto Clicker",
		desc = "The crystal clicks itself every second instead of every 5.", effects = { mul("AutoClickSeconds", 0.2) } },
	{ key = "LuckyCrits", id = 0, price = 99, name = "Lucky Crits",
		desc = "+10% crit chance and +1x crit damage.", effects = { add("CritChance", 0.1), add("CritMult", 1) } },
	{ key = "DoubleResets", id = 0, price = 299, name = "2x Reset Rewards",
		desc = "Double the Rebirth Points, Shards, Aether, Umbra and Prism every reset pays.", effects = resetGains },
	{ key = "SpeedBoots", id = 0, price = 49, name = "Speed Boots",
		desc = "+8 walk speed and +10 jump power.", effects = { add("WalkSpeed", 8), add("JumpPower", 10) } },
} :: { Pass }

-- An Energy pack gives `seconds` of your current Energy income (clicking at
-- full speed plus passive), but never less than `min`, so it stays worth
-- buying at any point in the game.
Store.Products = {
	{ key = "EnergySmall", id = 0, price = 25, name = "Energy Pouch", seconds = 10 * 60, min = 1_000 },
	{ key = "EnergyMedium", id = 0, price = 99, name = "Energy Crate", seconds = 60 * 60, min = 25_000 },
	{ key = "EnergyLarge", id = 0, price = 399, name = "Energy Vault", seconds = 6 * 60 * 60, min = 500_000 },
} :: { Product }

Store.PassByKey = {} :: { [string]: Pass }
Store.PassById = {} :: { [number]: Pass }
for _, pass in ipairs(Store.Passes) do
	Store.PassByKey[pass.key] = pass
	if pass.id ~= 0 then
		Store.PassById[pass.id] = pass
	end
	for _, e in ipairs(pass.effects) do
		assert(Tree.BaseStats[e.stat] ~= nil, ("Pass %s uses unknown stat %s"):format(pass.key, e.stat))
	end
end
Store.ProductByKey = {} :: { [string]: Product }
Store.ProductById = {} :: { [number]: Product }
for _, product in ipairs(Store.Products) do
	Store.ProductByKey[product.key] = product
	if product.id ~= 0 then
		Store.ProductById[product.id] = product
	end
end

-- The extra stat effects from the passes a player owns ({ [key] = true }).
function Store.EffectsFor(owned: { [string]: boolean }?): { Effect }
	local list = {}
	for key in pairs(owned or {}) do
		local pass = Store.PassByKey[key]
		if pass then
			table.move(pass.effects, 1, #pass.effects, #list + 1, list)
		end
	end
	return list
end

-- How much Energy a pack gives right now, for stats from Tree.ComputeStats.
function Store.EnergyPackAmount(product: Product, stats: { [string]: number }): number
	local perSecond = stats.ClickValue / stats.ClickCooldown + stats.PassiveValue
	return math.floor(math.max(product.min, perSecond * product.seconds))
end

return Store
