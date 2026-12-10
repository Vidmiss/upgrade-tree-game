-- GameServer (Script in ServerScriptService)
-- Owns all player data. The client can only *ask* to buy an upgrade; the
-- server checks requirements and cost using the shared UpgradeTree module.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")

local Tree = require(ReplicatedStorage:WaitForChild("UpgradeTree"))

local DATASTORE_NAME = "UpgradeTreeData_v1"
local AUTOSAVE_INTERVAL = 60
local MAX_CLICKS_PER_SECOND = 15
local MAX_ORBS_PER_PLAYER = 12
local CRYSTAL_POSITION = Vector3.new(0, 0, -30)

---------------------------------------------------------------------------
-- Remotes
---------------------------------------------------------------------------
local remotes = Instance.new("Folder")
remotes.Name = "TreeRemotes"

local function makeRemote(className: string, name: string)
	local r = Instance.new(className)
	r.Name = name
	r.Parent = remotes
	return r
end

local PurchaseRF = makeRemote("RemoteFunction", "Purchase") :: RemoteFunction
local AscendRF = makeRemote("RemoteFunction", "Ascend") :: RemoteFunction
local GetStateRF = makeRemote("RemoteFunction", "GetState") :: RemoteFunction
local StateUpdateRE = makeRemote("RemoteEvent", "StateUpdate") :: RemoteEvent
local GainFxRE = makeRemote("RemoteEvent", "GainFx") :: RemoteEvent
remotes.Parent = ReplicatedStorage

---------------------------------------------------------------------------
-- World: the Energy Crystal and the orb folder
---------------------------------------------------------------------------
local function buildCrystal(): BasePart
	local existing = workspace:FindFirstChild("EnergyCrystal")
	if existing and existing:IsA("BasePart") then
		return existing
	end

	local pedestal = Instance.new("Part")
	pedestal.Name = "CrystalPedestal"
	pedestal.Anchored = true
	pedestal.Shape = Enum.PartType.Cylinder
	pedestal.Size = Vector3.new(2, 14, 14)
	pedestal.CFrame = CFrame.new(CRYSTAL_POSITION + Vector3.new(0, 1, 0)) * CFrame.Angles(0, 0, math.rad(90))
	pedestal.Material = Enum.Material.Slate
	pedestal.Color = Color3.fromRGB(45, 45, 60)
	pedestal.Parent = workspace

	local crystal = Instance.new("Part")
	crystal.Name = "EnergyCrystal"
	crystal.Anchored = true
	crystal.Size = Vector3.new(6, 6, 6)
	crystal.CFrame = CFrame.new(CRYSTAL_POSITION + Vector3.new(0, 7, 0))
		* CFrame.Angles(math.rad(45), math.rad(45), 0)
	crystal.Material = Enum.Material.Neon
	crystal.Color = Color3.fromRGB(80, 200, 255)
	crystal.Parent = workspace

	local light = Instance.new("PointLight")
	light.Color = crystal.Color
	light.Range = 24
	light.Brightness = 2
	light.Parent = crystal

	local billboard = Instance.new("BillboardGui")
	billboard.Size = UDim2.fromOffset(220, 50)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 6, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 120
	billboard.Parent = crystal
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = "⚡ CLICK THE CRYSTAL ⚡"
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.3
	label.Font = Enum.Font.GothamBlack
	label.TextScaled = true
	label.Parent = billboard

	return crystal
end

local crystal = buildCrystal()
local detector = crystal:FindFirstChildOfClass("ClickDetector") or Instance.new("ClickDetector")
detector.MaxActivationDistance = 60
detector.Parent = crystal

local orbFolder = Instance.new("Folder")
orbFolder.Name = "TreeOrbs"
orbFolder.Parent = workspace

---------------------------------------------------------------------------
-- World: one glowing platform per tree, generated from UpgradeTree.lua.
-- Panels are shared parts; each client colours them for its own progress.
---------------------------------------------------------------------------
local function makePart(props: { [string]: any }): BasePart
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Material = Enum.Material.SmoothPlastic
	local parent = props.Parent
	props.Parent = nil
	for k, v in pairs(props) do
		(p :: any)[k] = v
	end
	p.Parent = parent
	return p
end

local function buildTree(treeId: string, def, parent: Instance)
	local L = Tree.Layout
	local model = Instance.new("Model")
	model.Name = treeId
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent -- clients always have the whole tree

	local nodes = {}
	local minCol, maxCol, maxRow = math.huge, -math.huge, 0
	for _, node in ipairs(Tree.Nodes) do
		if node.tree == treeId then
			table.insert(nodes, node)
			minCol = math.min(minCol, node.pos.X)
			maxCol = math.max(maxCol, node.pos.X)
			maxRow = math.max(maxRow, node.pos.Y)
		end
	end

	-- Platform + neon rails
	local o = def.origin
	local left = o.X + minCol * L.SpacingX - L.PanelSize.X / 2 - L.Margin
	local right = o.X + maxCol * L.SpacingX + L.PanelSize.X / 2 + L.Margin
	local near = o.Z + L.PanelSize.Z / 2 + L.NearMargin
	local far = o.Z - maxRow * L.SpacingZ - L.PanelSize.Z / 2 - L.Margin
	local w, d = right - left, near - far
	local cx, cz = (left + right) / 2, (near + far) / 2
	local top = L.PlatformTop

	makePart({
		Name = "Platform",
		Size = Vector3.new(w, 1, d),
		Position = Vector3.new(cx, top - 0.5, cz),
		Color = def.color:Lerp(Color3.new(0, 0, 0.08), 0.82),
		CanQuery = false,
		Parent = model,
	})
	local rails = {
		{ Vector3.new(w + 1, 1.2, 1), Vector3.new(cx, top - 0.4, near) },
		{ Vector3.new(w + 1, 1.2, 1), Vector3.new(cx, top - 0.4, far) },
		{ Vector3.new(1, 1.2, d + 1), Vector3.new(left, top - 0.4, cz) },
		{ Vector3.new(1, 1.2, d + 1), Vector3.new(right, top - 0.4, cz) },
	}
	for _, r in ipairs(rails) do
		makePart({
			Name = "Rail", Size = r[1], Position = r[2], Color = def.color,
			Material = Enum.Material.Neon, CanQuery = false, Parent = model,
		})
	end

	-- Big floor label in the near-left corner
	local labelPart = makePart({
		Name = "FloorLabel",
		Size = Vector3.new(44, 0.05, 12),
		Position = Vector3.new(left + 24, top + 0.03, near - 8),
		Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false,
		Parent = model,
	})
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Top
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 25
	sg.LightInfluence = 0
	sg.Parent = labelPart
	for i, info in ipairs({ { def.title, 0, 0.62, Enum.Font.GothamBlack }, { def.subtitle, 0.62, 0.38, Enum.Font.GothamBold } }) do
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1
		t.Position = UDim2.fromScale(0, info[2])
		t.Size = UDim2.fromScale(1, info[3])
		t.Text = info[1]
		t.Font = info[4]
		t.TextScaled = true
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.TextColor3 = def.color
		t.TextTransparency = if i == 1 then 0.15 else 0.4
		t.Parent = sg
	end

	-- Beams to each requirement (lie flat under the panels)
	local beams = Instance.new("Folder")
	beams.Name = "Beams"
	beams.Parent = model
	for _, node in ipairs(nodes) do
		for _, reqId in ipairs(node.requires) do
			local a = Tree.NodeWorldPosition(Tree.ById[reqId])
			local b = Tree.NodeWorldPosition(node)
			a = Vector3.new(a.X, top + 0.05, a.Z)
			b = Vector3.new(b.X, top + 0.05, b.Z)
			local beam = makePart({
				Name = reqId .. "->" .. node.id,
				Size = Vector3.new(0.8, 0.1, (b - a).Magnitude),
				CFrame = CFrame.lookAt((a + b) / 2, b),
				CanCollide = false, CanQuery = false, CanTouch = false,
				Color = Color3.fromRGB(55, 58, 75),
				Parent = beams,
			})
			beam:SetAttribute("BeamFrom", reqId)
			beam:SetAttribute("BeamTo", node.id)
		end
	end

	-- Panels: the clickable/standable part, plus a wider glowing rim under it
	local panels = Instance.new("Folder")
	panels.Name = "Panels"
	panels.Parent = model
	for _, node in ipairs(nodes) do
		local pos = Tree.NodeWorldPosition(node)
		local panel = makePart({
			Name = node.id,
			Size = L.PanelSize,
			Position = pos,
			Color = Color3.fromRGB(34, 36, 48),
			Parent = panels,
		})
		panel:SetAttribute("NodeId", node.id)
		makePart({
			Name = "Rim",
			Size = L.PanelSize + Vector3.new(1, -0.2, 1),
			Position = Vector3.new(pos.X, top + (L.PanelSize.Y - 0.2) / 2, pos.Z),
			Color = Color3.fromRGB(60, 62, 78),
			CanCollide = false, CanQuery = false, CanTouch = false,
			Parent = panel,
		})
	end

	model.Parent = parent
end

local treesFolder = Instance.new("Folder")
treesFolder.Name = "UpgradeTrees"
for treeId, def in pairs(Tree.Trees) do
	buildTree(treeId, def, treesFolder)
end
treesFolder.Parent = workspace

---------------------------------------------------------------------------
-- Sessions
---------------------------------------------------------------------------
type Session = {
	energy: number,
	runEarned: number,
	totalEarned: number,
	shards: number,
	levels: { [string]: number },
	stats: { [string]: number },
	loaded: boolean,
	loadFailed: boolean,
	clickWindow: number,
	clicks: number,
	orbTimer: number,
	orbs: { BasePart },
	energyValue: NumberValue,
	shardValue: IntValue,
}

local sessions: { [Player]: Session } = {}
-- GetDataStore can throw in an unpublished place or when Studio API access is
-- off. Without this pcall that error would stop the whole script, so the
-- crystal would show up but clicks would never count.
local store: DataStore? = nil
do
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(DATASTORE_NAME)
	end)
	if ok then
		store = result
	else
		warn("[UpgradeTree] DataStores unavailable; progress will NOT be saved:", result)
	end
end

-- Errors that retrying won't fix (unpublished place, API access off).
local function isPermanentStoreError(err: any): boolean
	local msg = tostring(err)
	return msg:find("publish") ~= nil or msg:find("StudioAccessToApisNotAllowed") ~= nil
end

local function keyFor(player: Player)
	return "player_" .. player.UserId
end

local function pushState(player: Player, s: Session)
	StateUpdateRE:FireClient(player, {
		levels = s.levels,
		shards = s.shards,
		runEarned = s.runEarned,
		energy = s.energy,
	})
end

local function applyCharacterStats(player: Player, s: Session)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.UseJumpPower = true
		humanoid.WalkSpeed = s.stats.WalkSpeed
		humanoid.JumpPower = s.stats.JumpPower
	end
end

local function recompute(player: Player, s: Session)
	s.stats = Tree.ComputeStats(s.levels, s.shards)
	applyCharacterStats(player, s)
end

local function syncLeaderstats(s: Session)
	s.energyValue.Value = math.floor(s.energy)
	s.shardValue.Value = s.shards
end

local function addEnergy(s: Session, amount: number)
	s.energy += amount
	s.runEarned += amount
	s.totalEarned += amount
	syncLeaderstats(s)
end

local function clearOrbs(s: Session)
	for _, orb in ipairs(s.orbs) do
		orb:Destroy()
	end
	table.clear(s.orbs)
end

local function save(player: Player, s: Session)
	if not store or not s.loaded or s.loadFailed then
		return -- never overwrite good data with a session that failed to load
	end
	local data = {
		energy = s.energy,
		runEarned = s.runEarned,
		totalEarned = s.totalEarned,
		shards = s.shards,
		levels = s.levels,
	}
	local ds = store :: DataStore
	local ok, err = pcall(function()
		ds:SetAsync(keyFor(player), data)
	end)
	if not ok then
		warn("[UpgradeTree] Save failed for", player.Name, err)
	end
end

local function load(player: Player): (boolean, any)
	local ds = store
	if not ds then
		return false, nil -- no DataStores: play unsaved, starting from zero
	end
	for attempt = 1, 3 do
		local ok, result = pcall(function()
			return ds:GetAsync(keyFor(player))
		end)
		if ok then
			return true, result
		end
		warn(("[UpgradeTree] Load attempt %d failed for %s: %s"):format(attempt, player.Name, tostring(result)))
		if isPermanentStoreError(result) then
			break -- don't make the player wait (with clicks ignored) for retries that can't work
		end
		task.wait(1)
	end
	return false, nil
end

local function onPlayerAdded(player: Player)
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local energyValue = Instance.new("NumberValue")
	energyValue.Name = "Energy"
	energyValue.Parent = leaderstats
	local shardValue = Instance.new("IntValue")
	shardValue.Name = "Shards"
	shardValue.Parent = leaderstats

	local s: Session = {
		energy = 0,
		runEarned = 0,
		totalEarned = 0,
		shards = 0,
		levels = {},
		stats = Tree.ComputeStats({}, 0),
		loaded = false,
		loadFailed = false,
		clickWindow = 0,
		clicks = 0,
		orbTimer = 0,
		orbs = {},
		energyValue = energyValue,
		shardValue = shardValue,
	}

	local ok, data = load(player)
	if not player.Parent then
		return -- left while loading
	end
	if ok then
		if type(data) == "table" then
			s.energy = tonumber(data.energy) or 0
			s.runEarned = tonumber(data.runEarned) or 0
			s.totalEarned = tonumber(data.totalEarned) or 0
			s.shards = tonumber(data.shards) or 0
			if type(data.levels) == "table" then
				for id, lvl in pairs(data.levels) do
					local node = Tree.ById[id]
					if node and type(lvl) == "number" then
						s.levels[id] = math.clamp(math.floor(lvl), 0, node.maxLevel)
					end
				end
			end
		end
	else
		s.loadFailed = true
		warn("[UpgradeTree] Could not load data for " .. player.Name .. "; progress this session will NOT be saved.")
	end
	s.loaded = true

	sessions[player] = s
	leaderstats.Parent = player
	recompute(player, s)
	syncLeaderstats(s)
	pushState(player, s)

	player.CharacterAdded:Connect(function(character)
		character:WaitForChild("Humanoid")
		applyCharacterStats(player, s)
	end)
	applyCharacterStats(player, s)
end

local function onPlayerRemoving(player: Player)
	local s = sessions[player]
	if not s then
		return
	end
	sessions[player] = nil
	clearOrbs(s)
	save(player, s)
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)
for _, p in ipairs(Players:GetPlayers()) do
	task.spawn(onPlayerAdded, p)
end

game:BindToClose(function()
	for player, s in pairs(sessions) do
		task.spawn(save, player, s)
	end
	task.wait(3) -- give the saves time to finish before the server shuts down
end)

---------------------------------------------------------------------------
-- Remote handlers
---------------------------------------------------------------------------
GetStateRF.OnServerInvoke = function(player: Player)
	local s = sessions[player]
	if not s then
		return nil
	end
	return { levels = s.levels, shards = s.shards, runEarned = s.runEarned, energy = s.energy }
end

-- Returns true, levelsBought  or  false, reason. buyMax keeps buying while affordable.
PurchaseRF.OnServerInvoke = function(player: Player, id: any, buyMax: any)
	local s = sessions[player]
	if not s then
		return false, "Still loading..."
	end
	if type(id) ~= "string" then
		return false, "Invalid upgrade"
	end
	local node = Tree.ById[id]
	if not node then
		return false, "Unknown upgrade"
	end
	local ok, reason = Tree.CanPurchase(node, s.levels, s.energy)
	if not ok then
		return false, reason
	end
	local bought = 0
	repeat -- bounded by maxLevel: CanPurchase fails once the node is maxed
		s.energy -= Tree.GetCost(node, s.levels[id] or 0)
		s.levels[id] = (s.levels[id] or 0) + 1
		bought += 1
	until buyMax ~= true or not Tree.CanPurchase(node, s.levels, s.energy)
	recompute(player, s)
	syncLeaderstats(s)
	pushState(player, s)
	return true, bought
end

AscendRF.OnServerInvoke = function(player: Player)
	local s = sessions[player]
	if not s then
		return false, "Still loading..."
	end
	local gain = Tree.ShardsForRun(s.runEarned)
	if gain <= 0 then
		return false, ("Earn %s Energy this run to Ascend"):format(Tree.Format(Tree.ASCEND_MIN))
	end
	s.shards += gain
	s.energy = 0
	s.runEarned = 0
	s.levels = {}
	clearOrbs(s)
	recompute(player, s)
	syncLeaderstats(s)
	pushState(player, s)
	save(player, s)
	return true, gain
end

---------------------------------------------------------------------------
-- Clicking the crystal
---------------------------------------------------------------------------
detector.MouseClick:Connect(function(player: Player)
	local s = sessions[player]
	if not s then
		return
	end
	local now = os.clock()
	if now - s.clickWindow >= 1 then
		s.clickWindow = now
		s.clicks = 0
	end
	s.clicks += 1
	if s.clicks > MAX_CLICKS_PER_SECOND then
		return -- autoclicker guard
	end

	local amount = s.stats.ClickValue
	local crit = math.random() < s.stats.CritChance
	if crit then
		amount *= s.stats.CritMult
	end
	addEnergy(s, amount)
	GainFxRE:FireClient(player, amount, crit, nil)
end)

---------------------------------------------------------------------------
-- Energy orbs
---------------------------------------------------------------------------
local orbRng = Random.new()

local function spawnOrb(player: Player, s: Session)
	local angle = orbRng:NextNumber(0, math.pi * 2)
	local dist = orbRng:NextNumber(20, 90)
	local origin = CRYSTAL_POSITION + Vector3.new(math.cos(angle) * dist, 50, math.sin(angle) * dist)

	-- Drop the orb onto whatever ground is below it.
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { orbFolder }
	params.FilterType = Enum.RaycastFilterType.Exclude
	local hit = workspace:Raycast(origin, Vector3.new(0, -200, 0), params)
	local groundY = if hit then hit.Position.Y else CRYSTAL_POSITION.Y

	local orb = Instance.new("Part")
	orb.Name = "EnergyOrb"
	orb.Shape = Enum.PartType.Ball
	orb.Size = Vector3.new(2.5, 2.5, 2.5)
	orb.Material = Enum.Material.Neon
	orb.Color = Color3.fromRGB(255, 215, 80)
	orb.Anchored = true
	orb.CanCollide = false
	orb.CanQuery = false
	orb.CanTouch = false
	orb.Position = Vector3.new(origin.X, groundY + 2.5, origin.Z)
	orb:SetAttribute("Owner", player.UserId) -- client hides orbs that aren't yours
	orb.Parent = orbFolder
	table.insert(s.orbs, orb)
end

task.spawn(function()
	while true do
		local dt = task.wait(0.2)
		for player, s in pairs(sessions) do
			-- spawning
			if s.stats.OrbRate > 0 then
				s.orbTimer += dt
				local interval = 60 / s.stats.OrbRate
				if s.orbTimer >= interval then
					s.orbTimer -= interval
					if #s.orbs < MAX_ORBS_PER_PLAYER then
						spawnOrb(player, s)
					end
				end
			end

			-- collecting (distance check = built-in magnet)
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
			if root then
				for i = #s.orbs, 1, -1 do
					local orb = s.orbs[i]
					if not orb.Parent then
						table.remove(s.orbs, i)
					elseif (orb.Position - root.Position).Magnitude <= s.stats.MagnetRange then
						local pos = orb.Position
						table.remove(s.orbs, i)
						orb:Destroy()
						local reward = s.stats.OrbReward
						addEnergy(s, reward)
						GainFxRE:FireClient(player, reward, false, pos)
					end
				end
			end
		end
	end
end)

---------------------------------------------------------------------------
-- Passive income + autosave
---------------------------------------------------------------------------
task.spawn(function()
	local sinceSave = 0
	while true do
		task.wait(1)
		sinceSave += 1
		for player, s in pairs(sessions) do
			if s.stats.PassiveValue > 0 then
				addEnergy(s, s.stats.PassiveValue)
			end
			pushState(player, s)
		end
		if sinceSave >= AUTOSAVE_INTERVAL then
			sinceSave = 0
			for player, s in pairs(sessions) do
				task.spawn(save, player, s)
			end
		end
	end
end)
