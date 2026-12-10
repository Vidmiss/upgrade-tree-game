-- Valley (Script in ServerScriptService)
-- The world around the upgrade trees: daytime sky, a green studded valley
-- floor that is flat under the trees and rolls gently around them, blocky
-- hills and mountains on every side, blocky trees, a fence with an invisible
-- wall behind it so players stay in the valley, and one big hill over every
-- tree not yet reached, which opens section by section with each new currency.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Tree = require(ReplicatedStorage:WaitForChild("UpgradeTree"))
local L = Tree.Layout

local CELL = 20 -- width of one ground block on the valley floor
local MOUNTAIN_CELL = 10 -- smaller blocks on the mountains, for a pixelated look (4x the parts per area)
local STEP = 4 -- block heights snap to this, for blocky terraces
local VALLEY = 90 -- rolling floor between the flat area and the fence
local MOUNTAINS = 200 -- depth of the hills and mountains past the fence
local TREE_COUNT = 220
local SEED = 7
local GROUND_MAX = 2048 -- largest a single part can be

local GRASS = Color3.fromRGB(120, 215, 60) -- the flat floor; blocks drift between the two greens below
local GRASS_LIGHT = Color3.fromRGB(165, 230, 70)
local GRASS_DEEP = Color3.fromRGB(70, 180, 75)
local FLOWER_COUNT = 400
local FLOWERS = {
	Color3.fromRGB(255, 80, 90), Color3.fromRGB(255, 210, 60), Color3.fromRGB(255, 140, 200),
	Color3.fromRGB(250, 250, 255), Color3.fromRGB(170, 110, 255), Color3.fromRGB(80, 180, 255),
}
local STONE = { Color3.fromRGB(125, 125, 135), Color3.fromRGB(145, 145, 152), Color3.fromRGB(108, 106, 115), Color3.fromRGB(160, 155, 150) }
local SNOW = { Color3.fromRGB(248, 250, 255), Color3.fromRGB(232, 238, 248), Color3.fromRGB(220, 230, 245) }
local STONE_LINE = 50 -- block heights above this (give or take noise) are stone...
local SNOW_LINE = 150 -- ...and above this, snow
local WOOD = Color3.fromRGB(150, 95, 55)
-- Mostly green, with some blossom, autumn and golden trees.
local LEAVES = {
	Color3.fromRGB(165, 225, 40), Color3.fromRGB(130, 205, 45), Color3.fromRGB(185, 235, 70), Color3.fromRGB(110, 190, 60),
	Color3.fromRGB(255, 160, 200), Color3.fromRGB(255, 140, 50), Color3.fromRGB(255, 205, 60), Color3.fromRGB(235, 90, 70),
}

---------------------------------------------------------------------------
-- Daytime
---------------------------------------------------------------------------
Lighting.ClockTime = 14
Lighting.Brightness = 3
Lighting.Ambient = Color3.fromRGB(90, 90, 100)
Lighting.OutdoorAmbient = Color3.fromRGB(150, 150, 160)
-- Voxel/Compatibility lighting draws PointLight glow in blocky 4-stud cells; Future is smooth.
if not pcall(function()
	Lighting.Technology = Enum.Technology.Future
end) then
	warn("[UpgradeTree] Set Lighting.Technology to Future in Studio for smooth panel glow.")
end
local sky = Lighting:FindFirstChildOfClass("Sky") or Instance.new("Sky")
sky.CelestialBodiesShown = true
sky.Parent = Lighting
local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
atmosphere.Density = 0.25
atmosphere.Offset = 0.2
atmosphere.Color = Color3.fromRGB(200, 230, 255)
atmosphere.Decay = Color3.fromRGB(120, 170, 255)
atmosphere.Glare = 0
atmosphere.Haze = 0.5
atmosphere.Parent = Lighting
local clouds = workspace.Terrain:FindFirstChildOfClass("Clouds") or Instance.new("Clouds")
clouds.Cover = 0.55
clouds.Density = 0.7
clouds.Color = Color3.new(1, 1, 1)
clouds.Parent = workspace.Terrain

---------------------------------------------------------------------------
-- Shape of the land
---------------------------------------------------------------------------
-- Flat area: every tree panel (and its floor label), the spawn and the crystal, with room to spare.
local maxCol = 0
for _, node in ipairs(Tree.Nodes) do
	maxCol = math.max(maxCol, math.abs(node.pos.X))
end
local lastTree = Tree.Layers[#Tree.Layers]
local FLAT_X = maxCol * L.SpacingX + L.PanelSize.X / 2 + L.Margin + 20
local FLAT_NEAR = 80 -- behind the spawn (z > 0)
local FLAT_FAR = lastTree.origin.Z - L.ResetRow * L.SpacingZ - 40 -- a little past the last reset panel

-- Studs outside the flat area. Square rather than round, so the fence is a rectangle.
local function outside(x: number, z: number): number
	return math.max(math.abs(x) - FLAT_X, z - FLAT_NEAR, FLAT_FAR - z, 0)
end

-- Small-scale crags (roughly -0.75..0.75), so slopes facing the valley look
-- rugged instead of like a smooth ramp.
local function crags(x: number, z: number): number
	return math.noise(x / 18, z / 18, SEED + 8) + math.noise(x / 7, z / 7, SEED + 9) * 0.5
end

-- Front edge of the big hill over tree k (k >= 2): just past the previous tree's reset panel.
local function hillFront(k: number): number
	return Tree.Layers[k - 1].origin.Z - L.ResetRow * L.SpacingZ - L.PanelSize.Z / 2 - 6
end

-- Unsnapped height of a mountainside `d` studs from the flat area: `foot`
-- studs of rolling floor, then hills, then rugged mountains.
local function slope(x: number, z: number, d: number, foot: number): number
	local bump = math.noise(x / 60, z / 60, SEED) + 0.5 -- roughly 0..1
	local h = bump * 10 * math.min(d / 30, 1) -- rolling floor, eased in from the flat area
	local rise = d - foot
	if rise > 0 then
		local m = math.noise(x / 110, z / 110, SEED + 1) + 0.5
		h += rise * 0.5 + rise * rise / 300 * (0.4 + m) -- hills, then mountains
		h += crags(x, z) * 40 * math.clamp(rise / 40, 0, 1) -- eased in, so the foot of the slope stays gentle
	end
	return h
end

local function snap(h: number): number
	return math.max(0, math.floor(h / STEP + 0.5) * STEP)
end

-- The big hill, u studs behind its front: the same foothills and slope as the
-- valley's sides, up to a range of noisy peaks. Its front wall stops players.
local HILL_FOOT = 24 -- walkable foothills before each hill's invisible wall
local function hillHeight(x: number, z: number, u: number): number
	local peaks = 50 + (math.noise(x / 90, z / 90, SEED + 2) + 0.5) * 130 + crags(x, z) * 30
	return snap(math.min(slope(x, z, u, HILL_FOOT), peaks))
end

local function groundHeight(x: number, z: number): number
	local d = outside(x, z)
	if d <= 0 then
		return 0
	end
	return snap(slope(x, z, d, VALLEY))
end

-- Beside a closed hill section with its front at zNear, the side mountains rise
-- to meet the hill so the two read as one range. That extra height is built
-- into the section, so it goes away when the section opens.
local function sideBoost(x: number, z: number, zNear: number): number
	return snap(hillHeight(x, z, zNear - z) - (outside(x, z) - VALLEY) * 0.6)
end

-- The ground is built from CELL-wide blocks, and MOUNTAIN_CELL-wide ones where
-- the mountains start; this is the top of the block under (x, z).
local function cellCenter(v: number, size: number): number
	return (math.floor(v / size) + 0.5) * size
end
local function isMountain(x: number, z: number): boolean
	return outside(x, z) > VALLEY
end
local function surfaceAt(x: number, z: number): number
	local fx, fz = cellCenter(x, MOUNTAIN_CELL), cellCenter(z, MOUNTAIN_CELL)
	if isMountain(fx, fz) then
		return L.GroundY + groundHeight(fx, fz)
	end
	return L.GroundY + groundHeight(cellCenter(x, CELL), cellCenter(z, CELL))
end

local valley = Instance.new("Model")
valley.Name = "Valley"
valley.ModelStreamingMode = Enum.ModelStreamingMode.Persistent -- mountains never pop in and out

-- Grass in broad patches of lighter and deeper green (never a checkerboard),
-- a little deeper the higher it is.
local function grassAt(x: number, z: number, h: number): Color3
	local patch = math.clamp(math.noise(x / 150, z / 150, SEED + 5) + 0.5, 0, 1)
	return GRASS_LIGHT:Lerp(GRASS_DEEP, math.clamp(patch * 0.8 + h / 400, 0, 1))
end

local function block(props: { [string]: any }): BasePart
	local p = Instance.new("Part")
	p.Anchored = true
	p.Material = Enum.Material.Plastic
	p.TopSurface = Enum.SurfaceType.Studs
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CanTouch = false
	for k, v in pairs(props) do
		(p :: any)[k] = v
	end
	p.Parent = valley
	return p
end

---------------------------------------------------------------------------
-- Baseplate: one green studded floor. Parts max out at 2048 studs a side, so
-- it is centred on the whole valley. A place without a Baseplate gets one.
---------------------------------------------------------------------------
local EDGE = VALLEY + MOUNTAINS
local minX, maxX = -(FLAT_X + EDGE), FLAT_X + EDGE
local minZ, maxZ = FLAT_FAR - EDGE, FLAT_NEAR + EDGE
do
	local span = math.max(maxX - minX, maxZ - minZ)
	if span > GROUND_MAX then
		warn(("[UpgradeTree] The valley needs %d studs of ground but one part maxes out at %d; the end will overhang."):format(span, GROUND_MAX))
	end
	local existing = workspace:FindFirstChild("Baseplate")
	local baseplate: BasePart = if existing and existing:IsA("BasePart") then existing else Instance.new("Part")
	local thickness = math.max(baseplate.Size.Y, 16)
	baseplate.Name = "Baseplate"
	baseplate.Anchored = true
	baseplate.Size = Vector3.new(GROUND_MAX, thickness, GROUND_MAX)
	baseplate.Position = Vector3.new(0, L.GroundY - thickness / 2, (minZ + maxZ) / 2)
	baseplate.Color = GRASS
	baseplate.Material = Enum.Material.Plastic
	baseplate.TopSurface = Enum.SurfaceType.Studs
	for _, child in ipairs(baseplate:GetChildren()) do
		if child:IsA("Decal") then -- Texture is a Decal subclass: removes the template's grid
			child:Destroy()
		end
	end
	baseplate.Parent = workspace
end

---------------------------------------------------------------------------
-- Ground blocks: rolling floor, then pixelated mountains of grass, stone and snow
---------------------------------------------------------------------------
local pixelRng = Random.new(SEED + 4)
-- Grass low down, stone higher up, snow on the peaks. The lines wobble with
-- noise, and every block gets its own shade so the slopes look pixelated.
local function mountainColor(x: number, z: number, h: number): Color3
	local wobble = (math.noise(x / 50, z / 50, SEED + 6)) * 40
	local c = if h > SNOW_LINE + wobble then SNOW[pixelRng:NextInteger(1, #SNOW)]
		elseif h > STONE_LINE + wobble then STONE[pixelRng:NextInteger(1, #STONE)]
		else grassAt(x, z, h)
	return c:Lerp(if pixelRng:NextNumber() < 0.5 then Color3.new(0, 0, 0) else Color3.new(1, 1, 1), pixelRng:NextNumber(0, 0.06))
end

for gx = math.floor(minX / MOUNTAIN_CELL), math.floor(maxX / MOUNTAIN_CELL) do
	for gz = math.floor(minZ / MOUNTAIN_CELL), math.floor(maxZ / MOUNTAIN_CELL) do
		local x, z = (gx + 0.5) * MOUNTAIN_CELL, (gz + 0.5) * MOUNTAIN_CELL
		local h = if isMountain(x, z) then groundHeight(x, z) else 0
		if h > 0 then
			block({
				Name = "Mountain",
				Size = Vector3.new(MOUNTAIN_CELL, h, MOUNTAIN_CELL),
				Position = Vector3.new(x, L.GroundY + h / 2, z),
				Color = mountainColor(x, z, h),
			})
		end
	end
end

for gx = math.floor(minX / CELL), math.floor(maxX / CELL) do
	for gz = math.floor(minZ / CELL), math.floor(maxZ / CELL) do
		local x, z = (gx + 0.5) * CELL, (gz + 0.5) * CELL
		local h = groundHeight(x, z)
		if h > 0 and not isMountain(x, z) then
			block({
				Name = "Ground",
				Size = Vector3.new(CELL, h, CELL),
				Position = Vector3.new(x, L.GroundY + h / 2, z),
				Color = grassAt(x, z, h),
			})
		end
	end
end

---------------------------------------------------------------------------
-- Fences: posts and rails. The valley's fence is built after the hill
-- sections (below), so each section's fence can join it.
---------------------------------------------------------------------------
local FENCE = VALLEY - 6 -- studs outside the flat area
local FENCE_X = FLAT_X + FENCE -- where the side fences run
local POST_GAP = 10
local HILL_FENCE_U = HILL_FOOT - 6 -- how far into a hill section its fence runs

-- A post whose base is at height y; returns the point its rails attach to.
local function fencePost(x: number, y: number, z: number): (Vector3, BasePart)
	local p = block({ Name = "FencePost", Size = Vector3.new(1.6, 5, 1.6), Position = Vector3.new(x, y + 2.5, z), Color = WOOD })
	return Vector3.new(x, y + 3.5, z), p
end
local function fenceRail(a: Vector3, b: Vector3): BasePart
	return block({
		Name = "FenceRail",
		Size = Vector3.new(0.8, 0.8, (b - a).Magnitude),
		CFrame = CFrame.lookAt((a + b) / 2, b),
		Color = WOOD,
		TopSurface = Enum.SurfaceType.Smooth,
	})
end
-- Where a rail meets the valley fence's post at (x, z), on the valley floor.
local function valleyRailPoint(x: number, z: number): Vector3
	return Vector3.new(x, surfaceAt(x, z) + 3.5, z)
end

---------------------------------------------------------------------------
-- One big hill over everything not yet reached, built like the mountains. It is built in sections, one
-- per tree after the first, running from just past the previous tree's reset
-- panel to the next section. Each client removes a section for good once that
-- player has reached its tree's currency (TreeUI.client.lua), so the valley
-- opens up bit by bit. Scenery trees inside a section appear when it opens.
---------------------------------------------------------------------------
local OVERLAP = 4 * MOUNTAIN_CELL -- each section runs over the next one's low front steps, so closed sections read as one hill
local sections: { { zNear: number, zEnd: number, fenceZ: number, model: Model } } = {}
do
	local gates = Instance.new("Model")
	gates.Name = "ValleyGates"
	gates.ModelStreamingMode = Enum.ModelStreamingMode.Persistent
	local halfWidth = FLAT_X + VALLEY -- out to the invisible side walls, just past the side fences
	local outerEnd = FLAT_FAR - VALLEY -- where the far mountains start
	local fronts = {}
	for k = 2, #Tree.Layers do
		fronts[k] = hillFront(k)
	end
	for k = 2, #Tree.Layers do
		local layer = Tree.Layers[k]
		local zNear = fronts[k]
		local zEnd = if fronts[k + 1] then fronts[k + 1] - OVERLAP else outerEnd
		local hill = Instance.new("Model")
		hill.Name = "Gate_" .. layer.id
		hill:SetAttribute("GateLayer", layer.id)
		hill:SetAttribute("FrontZ", zNear) -- where clients put the smoke when it sinks
		hill:SetAttribute("EndZ", zEnd)
		hill:SetAttribute("HalfWidth", halfWidth)
		local fenceZ = zNear - HILL_FENCE_U
		table.insert(sections, { zNear = zNear, zEnd = zEnd, fenceZ = fenceZ, model = hill })

		-- Same pixel blocks, heights and grass/stone/snow colours as the mountains around it.
		local rows = math.max(1, math.floor((zNear - zEnd) / MOUNTAIN_CELL))
		local depth = (zNear - zEnd) / rows
		for gx = math.floor(-halfWidth / MOUNTAIN_CELL), math.floor(halfWidth / MOUNTAIN_CELL) do
			local x = (gx + 0.5) * MOUNTAIN_CELL
			for r = 0, rows - 1 do -- r = 0 is the front row, facing the open valley
				local u = (r + 0.5) * depth
				local z = zNear - u
				local h = hillHeight(x, z, u)
				if h <= 0 then
					continue
				end
				local p = block({
					Name = "Hill",
					Size = Vector3.new(MOUNTAIN_CELL, h, depth),
					Position = Vector3.new(x, L.GroundY + h / 2, z),
					Color = mountainColor(x, z, h),
				})
				p.Parent = hill
			end
		end

		-- The side mountains' extra height beside this section, on the same grid as the mountains.
		for gx = math.floor(minX / MOUNTAIN_CELL), math.floor(maxX / MOUNTAIN_CELL) do
			local x = (gx + 0.5) * MOUNTAIN_CELL
			if math.abs(x) > halfWidth then
				for gz = math.floor(zEnd / MOUNTAIN_CELL), math.floor(zNear / MOUNTAIN_CELL) do
					local z = (gz + 0.5) * MOUNTAIN_CELL
					local base = groundHeight(x, z)
					local top = if z > zEnd and z <= zNear and isMountain(x, z) then sideBoost(x, z, zNear) else 0
					if top > base then
						block({
							Name = "SideRise",
							Size = Vector3.new(MOUNTAIN_CELL, top - base, MOUNTAIN_CELL),
							Position = Vector3.new(x, L.GroundY + (base + top) / 2, z),
							Color = mountainColor(x, z, top),
						}).Parent = hill
					end
				end
			end
		end

		-- Like the valley's sides: a fence along the foot of the slope, then an invisible wall.
		-- The fence runs from one side fence to the other and ends on their posts
		-- (the valley fence puts a post at fenceZ), so the corners join up.
		local function surface(x: number, u: number): number
			local r = math.clamp(math.floor(u / depth), 0, rows - 1)
			local uc = (r + 0.5) * depth
			return L.GroundY + hillHeight(cellCenter(x, MOUNTAIN_CELL), zNear - uc, uc)
		end
		local steps = math.ceil(2 * FENCE_X / POST_GAP)
		local prev = valleyRailPoint(-FENCE_X, fenceZ)
		for i = 1, steps do
			local x = -FENCE_X + 2 * FENCE_X * i / steps
			local here
			if i == steps then
				here = valleyRailPoint(FENCE_X, fenceZ)
			else
				local post
				here, post = fencePost(x, surface(x, HILL_FENCE_U), fenceZ)
				post.Parent = hill
			end
			fenceRail(prev, here).Parent = hill
			prev = here
		end
		block({
			Name = "HillWall",
			Size = Vector3.new(2 * halfWidth, 600, 2),
			Position = Vector3.new(0, L.GroundY + 300, zNear - HILL_FOOT),
			Transparency = 1,
			CanQuery = false,
		}).Parent = hill
		hill.Parent = gates
	end
	gates.Parent = workspace
end

---------------------------------------------------------------------------
-- Fence along the valley's edge, with an invisible wall just behind it.
-- Each side fence has a post where a hill section's fence meets it. The
-- stretch behind a closed section's fence is hidden with that section's
-- scenery and shows when it opens, so a closed hill's fence reads as the
-- valley's corner instead of crossing a fence that runs on into the hill.
---------------------------------------------------------------------------
do
	-- The section whose fence is the nearest one in front of z, if z is behind any.
	local function behindFence(z: number): Model?
		local owner = nil
		for _, sec in ipairs(sections) do -- nearest first
			if z < sec.fenceZ - 0.01 then
				owner = sec.model
			end
		end
		return owner
	end
	local function place(part: BasePart, z: number)
		local hill = behindFence(z)
		if hill then
			part:SetAttribute("ShowWhenOpen", true)
			part.Parent = hill
		end
	end

	local x1, x2 = -FENCE_X, FENCE_X
	local z1, z2 = FLAT_FAR - FENCE, FLAT_NEAR + FENCE
	local corners = { Vector3.new(x1, 0, z2), Vector3.new(x2, 0, z2), Vector3.new(x2, 0, z1), Vector3.new(x1, 0, z1) }
	for i, a in ipairs(corners) do
		local b = corners[i % 4 + 1]
		-- Fixed posts: both corners, plus every hill fence that meets this side.
		local stops = { 0, 1 }
		if a.X == b.X then
			for _, sec in ipairs(sections) do
				local t = (sec.fenceZ - a.Z) / (b.Z - a.Z)
				if t > 0 and t < 1 then
					table.insert(stops, t)
				end
			end
		end
		table.sort(stops)
		local function post(t: number): Vector3
			local p = a:Lerp(b, t)
			local top, part = fencePost(p.X, surfaceAt(p.X, p.Z), p.Z)
			place(part, p.Z)
			return top
		end
		local prev = post(0)
		for n = 2, #stops do
			local t0, t1 = stops[n - 1], stops[n]
			local steps = math.ceil((b - a).Magnitude * (t1 - t0) / POST_GAP)
			for s = 1, steps do
				local here = post(t0 + (t1 - t0) * s / steps)
				place(fenceRail(prev, here), (prev.Z + here.Z) / 2)
				prev = here
			end
		end
	end

	local WALL = VALLEY -- just behind the fence, where the hills start
	local wx, wz1, wz2 = FLAT_X + WALL, FLAT_FAR - WALL, FLAT_NEAR + WALL
	local height = 600 -- well past the highest jump
	local function wall(pos: Vector3, size: Vector3)
		block({
			Name = "ValleyWall",
			Size = size,
			Position = pos + Vector3.new(0, L.GroundY + height / 2, 0),
			Transparency = 1,
			CanQuery = false,
		})
	end
	wall(Vector3.new(-wx, 0, (wz1 + wz2) / 2), Vector3.new(2, height, wz2 - wz1))
	wall(Vector3.new(wx, 0, (wz1 + wz2) / 2), Vector3.new(2, height, wz2 - wz1))
	wall(Vector3.new(0, 0, wz1), Vector3.new(2 * wx, height, 2))
	wall(Vector3.new(0, 0, wz2), Vector3.new(2 * wx, height, 2))
end

-- The hill section covering (x, z), if any: on the valley floor, or where a
-- section's extra side-mountain height buries the ground.
local function sectionAt(x: number, z: number): Model?
	for i = #sections, 1, -1 do -- furthest first, so overlap rows belong to the section behind them
		local sec = sections[i]
		if z <= sec.zNear then
			if outside(x, z) < VALLEY or sideBoost(x, z, sec.zNear) > groundHeight(x, z) then
				return sec.model
			end
			return nil
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- Blocky trees on the valley floor and the lower slopes
---------------------------------------------------------------------------
do
	local rng = Random.new(SEED)
	local placed = 0
	for _ = 1, TREE_COUNT * 10 do
		if placed >= TREE_COUNT then
			break
		end
		local x, z = rng:NextNumber(minX, maxX), rng:NextNumber(minZ, maxZ)
		local d = outside(x, z)
		local y = surfaceAt(x, z)
		-- Not on the flat area, not on the fence line, not up on the stone and snow.
		if d > 15 and math.abs(d - FENCE) > 10 and y - L.GroundY <= STONE_LINE - 10 then -- grass only
			placed += 1
			local s = rng:NextNumber(0.8, 1.4)
			local trunkH = 10 * s
			local leaves = LEAVES[rng:NextInteger(1, #LEAVES)]
			local turn = CFrame.Angles(0, math.rad(rng:NextNumber(0, 90)), 0)
			local leaf = 12 * s
			local parts = {
				block({ Name = "TreeTrunk", Size = Vector3.new(3, trunkH, 3) * Vector3.new(s, 1, s), CFrame = CFrame.new(x, y + trunkH / 2, z) * turn, Color = WOOD }),
				block({ Name = "TreeLeaves", Size = Vector3.one * leaf, CFrame = CFrame.new(x, y + trunkH + leaf / 2 - 1, z) * turn, Color = leaves }),
				block({ Name = "TreeTop", Size = Vector3.one * leaf * 0.55, CFrame = CFrame.new(x, y + trunkH + leaf + leaf * 0.27 - 2, z) * turn, Color = leaves }),
			}
			local hill = sectionAt(x, z)
			if hill then -- under the hill: shown once that section opens
				for _, part in ipairs(parts) do
					part:SetAttribute("ShowWhenOpen", true)
					part.Parent = hill
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Flowers: small coloured blocks scattered over the valley floor
---------------------------------------------------------------------------
do
	local rng = Random.new(SEED + 3)
	local placed = 0
	for _ = 1, FLOWER_COUNT * 10 do
		if placed >= FLOWER_COUNT then
			break
		end
		local x, z = rng:NextNumber(minX, maxX), rng:NextNumber(minZ, maxZ)
		local d = outside(x, z)
		if d > 6 and d < FENCE - 4 then -- off the flat area, inside the fence
			placed += 1
			local size = rng:NextNumber(1.2, 2)
			local flower = block({
				Name = "Flower",
				Size = Vector3.one * size,
				CFrame = CFrame.new(x, surfaceAt(x, z) + size / 2, z) * CFrame.Angles(0, math.rad(rng:NextNumber(0, 90)), 0),
				Color = FLOWERS[rng:NextInteger(1, #FLOWERS)],
				TopSurface = Enum.SurfaceType.Smooth,
				CanCollide = false,
				CanQuery = false,
			})
			local hill = sectionAt(x, z)
			if hill then
				flower:SetAttribute("ShowWhenOpen", true)
				flower.Parent = hill
			end
		end
	end
end

valley.Parent = workspace
