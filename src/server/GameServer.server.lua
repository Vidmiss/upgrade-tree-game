-- GameServer (Script in ServerScriptService)
-- Owns all player data. The client can only *ask* to buy an upgrade or to
-- reset; the server checks everything using the shared UpgradeTree module.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")

local Tree = require(ReplicatedStorage:WaitForChild("UpgradeTree"))

local DATASTORE_NAME = "UpgradeTreeData_v1" -- same store as before; old saves are migrated on load
local AUTOSAVE_INTERVAL = 60
local CLICK_GRACE = 0.05 -- seconds of slack so network jitter doesn't eat a click made right as the cooldown ends
local CRYSTAL_POSITION = Vector3.new(0, 0, -30)
local MAIN = Tree.Layers[1].id

-- Developer panel (free currencies, reveal trees). Allowed in Studio, for the
-- place's owner, and for any UserId listed here.
local ADMIN_USER_IDS: { number } = {}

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
local ResetRF = makeRemote("RemoteFunction", "Reset") :: RemoteFunction
local GetStateRF = makeRemote("RemoteFunction", "GetState") :: RemoteFunction
local StateUpdateRE = makeRemote("RemoteEvent", "StateUpdate") :: RemoteEvent
local GainFxRE = makeRemote("RemoteEvent", "GainFx") :: RemoteEvent
local AdminRF = makeRemote("RemoteFunction", "Admin") :: RemoteFunction
remotes.Parent = ReplicatedStorage

---------------------------------------------------------------------------
-- World: the Energy Crystal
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
	label.Text = "CLICK THE CRYSTAL"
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


---------------------------------------------------------------------------
-- World: each tree laid out on the ground, generated from UpgradeTree.lua.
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

-- Lays a part flat with its Front face up and its top edge pointing away from the
-- tree's start (-Z). A Top-face SurfaceGui runs along the part's short side (squished
-- text); a Front-face one is upright and runs along X. Size is then (width, depth, thickness).
local function flatCFrame(pos: Vector3): CFrame
	return CFrame.lookAt(pos, pos + Vector3.yAxis, -Vector3.zAxis)
end

local function groundColor(color: Color3): Color3
	return color:Lerp(Color3.new(0, 0, 0.08), 0.82)
end

local function buildTree(k: number, parent: Instance)
	local layer = Tree.Layers[k]
	local L = Tree.Layout
	local model = Instance.new("Model")
	model.Name = layer.id
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent -- clients always have the whole tree

	local nodes = {}
	local minCol = math.huge
	for _, node in ipairs(Tree.Nodes) do
		if node.tree == layer.id then
			table.insert(nodes, node)
			minCol = math.min(minCol, node.pos.X)
		end
	end

	-- No platform: the tree lies directly on the ground.
	local o = layer.origin
	local left = o.X + minCol * L.SpacingX - L.PanelSize.X / 2 - L.Margin
	local near = o.Z + L.PanelSize.Z / 2 + L.NearMargin
	local top = L.GroundY

	-- Big floor label in the near-left corner: tree name, currency, and how it works
	local labelPart = makePart({
		Name = "FloorLabel",
		Size = Vector3.new(44, 18, 0.05),
		CFrame = flatCFrame(Vector3.new(left + 24, top + 0.03, near - 10)),
		Transparency = 1, CanCollide = false, CanQuery = false, CanTouch = false,
		Parent = model,
	})
	labelPart:SetAttribute("FloorLabelFor", layer.id) -- clients hide it until that tree is reached
	local sg = Instance.new("SurfaceGui")
	sg.Face = Enum.NormalId.Front
	sg.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	sg.PixelsPerStud = 25
	sg.LightInfluence = 0
	sg.Parent = labelPart
	local lines = {
		{ layer.name:upper(), 0, 0.4, Enum.Font.GothamBlack, 0.15 },
		{ layer.currency:upper(), 0.4, 0.16, Enum.Font.GothamBold, 0.4 },
		{ layer.description, 0.6, 0.4, Enum.Font.GothamMedium, 0.3 },
	}
	for _, info in ipairs(lines) do
		local t = Instance.new("TextLabel")
		t.BackgroundTransparency = 1
		t.Position = UDim2.fromScale(0, info[2])
		t.Size = UDim2.fromScale(1, info[3])
		t.Text = info[1]
		t.Font = info[4]
		t.TextScaled = true
		t.TextXAlignment = Enum.TextXAlignment.Left
		t.TextColor3 = layer.color
		t.TextTransparency = info[5]
		t.TextWrapped = true
		t.Parent = sg
	end

	-- Beams to each requirement in this tree (lie flat under the panels).
	-- Requirements from another tree (unlocks) have no beam.
	local beams = Instance.new("Folder")
	beams.Name = "Beams"
	beams.Parent = model
	for _, node in ipairs(nodes) do
		for _, reqId in ipairs(node.requires) do
			local req = Tree.ById[reqId]
			if req.tree == node.tree then
				local a = Tree.NodeWorldPosition(req)
				local b = Tree.NodeWorldPosition(node)
				a = Vector3.new(a.X, top + 0.05, a.Z)
				b = Vector3.new(b.X, top + 0.05, b.Z)
				local beam = makePart({
					Name = reqId .. "->" .. node.id,
					Size = Vector3.new(0.8, 0.1, (b - a).Magnitude),
					CFrame = CFrame.lookAt((a + b) / 2, b),
					CanCollide = false, CanQuery = false, CanTouch = false,
					Color = Color3.fromRGB(55, 58, 75),
					Transparency = 1, -- each client reveals what that player has unlocked
					Parent = beams,
				})
				beam:SetAttribute("BeamFrom", reqId)
				beam:SetAttribute("BeamTo", node.id)
			end
		end
	end

	-- Panels: the clickable/standable part, plus a wider stone rim under it.
	-- Hidden here; each client shows only the ones that player has unlocked.
	local panels = Instance.new("Folder")
	panels.Name = "Panels"
	panels.Parent = model
	for _, node in ipairs(nodes) do
		local pos = Tree.NodeWorldPosition(node)
		local panel = makePart({
			Name = node.id,
			Size = Vector3.new(L.PanelSize.X, L.PanelSize.Z, L.PanelSize.Y),
			CFrame = flatCFrame(pos),
			Color = Color3.fromRGB(34, 36, 48),
			Transparency = 1,
			Parent = panels,
		})
		panel:SetAttribute("NodeId", node.id)
		makePart({
			-- A slightly wider, slightly lower block around the panel: reads as a bevelled border.
			Name = "Rim",
			Size = L.PanelSize + Vector3.new(1.2, -0.15, 1.2),
			Position = Vector3.new(pos.X, top + (L.PanelSize.Y - 0.15) / 2, pos.Z),
			Color = Color3.fromRGB(60, 62, 78),
			Transparency = 1,
			CanCollide = false, CanQuery = false, CanTouch = false,
			Parent = panel,
		})
	end

	-- Reset panel for the next layer, just past this tree's capstone.
	local nextLayer = Tree.Layers[k + 1]
	if nextLayer then
		local pos = o + Vector3.new(0, top + L.PanelSize.Y / 2, -L.ResetRow * L.SpacingZ)
		local resetPanel = makePart({
			Name = "Reset_" .. nextLayer.id,
			Size = Vector3.new(L.PanelSize.X * 1.5, L.PanelSize.Z, L.PanelSize.Y),
			CFrame = flatCFrame(pos),
			Color = groundColor(nextLayer.color),
			Material = Enum.Material.Slate,
			Transparency = 1,
			Parent = panels,
		})
		resetPanel:SetAttribute("ResetLayer", nextLayer.id)
	end

	model.Parent = parent
end

local treesFolder = Instance.new("Folder")
treesFolder.Name = "UpgradeTrees"
for k in ipairs(Tree.Layers) do
	buildTree(k, treesFolder)
end
treesFolder.Parent = workspace

---------------------------------------------------------------------------
-- Sessions
---------------------------------------------------------------------------
type Session = {
	-- progress (saved); amounts/earned/resets are keyed by layer id
	levels: { [string]: number },
	amounts: { [string]: number },
	earned: { [string]: number }, -- gained since that currency was last wiped
	resets: { [string]: number }, -- resets of that layer since a higher reset
	maxLayer: number, -- highest layer ever reached (which currencies the HUD shows)
	totalEarned: number, -- lifetime Energy
	-- runtime
	stats: { [string]: number },
	loaded: boolean,
	loadFailed: boolean,
	lastClick: number,
	autoTimer: number,
	energyValue: NumberValue,
	rebirthValue: IntValue,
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

local function stateFor(s: Session)
	return { levels = s.levels, amounts = s.amounts, earned = s.earned, resets = s.resets, maxLayer = s.maxLayer }
end

local function pushState(player: Player, s: Session)
	StateUpdateRE:FireClient(player, stateFor(s))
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
	s.stats = Tree.ComputeStats(s.levels)
	applyCharacterStats(player, s)
end

local function syncLeaderstats(s: Session)
	s.energyValue.Value = math.floor(s.amounts[MAIN] or 0)
	s.rebirthValue.Value = s.resets.Rebirth or 0
end

local function addEnergy(s: Session, amount: number)
	s.amounts[MAIN] = (s.amounts[MAIN] or 0) + amount
	s.earned[MAIN] = (s.earned[MAIN] or 0) + amount
	s.totalEarned += amount
	syncLeaderstats(s)
end

local function save(player: Player, s: Session)
	if not store or not s.loaded or s.loadFailed then
		return -- never overwrite good data with a session that failed to load
	end
	local data = {
		version = 2,
		levels = s.levels,
		amounts = s.amounts,
		earned = s.earned,
		resets = s.resets,
		maxLayer = s.maxLayer,
		totalEarned = s.totalEarned,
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

-- Copies saved numbers for known layers only, so bad or stale keys are dropped.
local function readLayerNumbers(src: any, dst: { [string]: number })
	if type(src) ~= "table" then
		return
	end
	for _, layer in ipairs(Tree.Layers) do
		local v = tonumber(src[layer.id])
		if v and v == v and v >= 0 then -- v == v rejects NaN
			dst[layer.id] = v
		end
	end
end

local function applySave(s: Session, data: any)
	if type(data) ~= "table" then
		return
	end
	if data.version == 2 then
		readLayerNumbers(data.amounts, s.amounts)
		readLayerNumbers(data.earned, s.earned)
		readLayerNumbers(data.resets, s.resets)
		s.maxLayer = math.clamp(math.floor(tonumber(data.maxLayer) or 1), 1, #Tree.Layers)
	else
		-- Version 1 (before rebirths): one Energy balance plus Shards from the old Ascend.
		s.amounts[MAIN] = tonumber(data.energy) or 0
		s.earned[MAIN] = tonumber(data.runEarned) or 0
		local shards = tonumber(data.shards) or 0
		if shards > 0 then
			s.amounts.Ascension = shards
			s.maxLayer = Tree.LayerIndex.Ascension
		end
	end
	s.totalEarned = tonumber(data.totalEarned) or 0
	if type(data.levels) == "table" then
		for id, lvl in pairs(data.levels) do
			local node = Tree.ById[id]
			if node and type(lvl) == "number" then
				s.levels[id] = math.clamp(math.floor(lvl), 0, node.maxLevel)
			end
		end
	end
end

local function isAdmin(player: Player): boolean
	if RunService:IsStudio() or table.find(ADMIN_USER_IDS, player.UserId) then
		return true
	end
	return game.CreatorType == Enum.CreatorType.User and player.UserId == game.CreatorId
end

local function onPlayerAdded(player: Player)
	local leaderstats = Instance.new("Folder")
	leaderstats.Name = "leaderstats"
	local energyValue = Instance.new("NumberValue")
	energyValue.Name = "Energy"
	energyValue.Parent = leaderstats
	local rebirthValue = Instance.new("IntValue")
	rebirthValue.Name = "Rebirths"
	rebirthValue.Parent = leaderstats

	local s: Session = {
		levels = {},
		amounts = {},
		earned = {},
		resets = {},
		maxLayer = 1,
		totalEarned = 0,
		stats = Tree.ComputeStats({}),
		loaded = false,
		loadFailed = false,
		lastClick = 0,
		autoTimer = 0,
		energyValue = energyValue,
		rebirthValue = rebirthValue,
	}

	local ok, data = load(player)
	if not player.Parent then
		return -- left while loading
	end
	if ok then
		applySave(s, data)
	else
		s.loadFailed = true
		warn("[UpgradeTree] Could not load data for " .. player.Name .. "; progress this session will NOT be saved.")
	end
	s.loaded = true

	sessions[player] = s
	leaderstats.Parent = player
	player:SetAttribute("TreeAdmin", isAdmin(player)) -- only shows the panel; the server re-checks every request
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
	return s and stateFor(s)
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
	local currency = node.tree
	local ok, reason = Tree.CanPurchase(node, s.levels, s.amounts[currency] or 0)
	if not ok then
		return false, reason
	end
	local bought = 0
	repeat -- bounded by maxLevel: CanPurchase fails once the node is maxed
		s.amounts[currency] -= Tree.GetCost(node, s.levels[id] or 0)
		s.levels[id] = (s.levels[id] or 0) + 1
		bought += 1
	until buyMax ~= true or not Tree.CanPurchase(node, s.levels, s.amounts[currency])
	recompute(player, s)
	syncLeaderstats(s)
	pushState(player, s)
	return true, bought
end

-- Developer panel: ("give", layerId) adds a lot of that currency (it also counts
-- as earned this run, so resets unlock); ("reveal") shows every tree.
AdminRF.OnServerInvoke = function(player: Player, action: any, layerId: any)
	local s = sessions[player]
	if not s or not isAdmin(player) then
		return false, "Not allowed"
	end
	if action == "give" then
		local k = type(layerId) == "string" and Tree.LayerIndex[layerId]
		if not k then
			return false, "Unknown currency"
		end
		local amount = if k == 1 then Tree.DEV_GRANT_ENERGY else Tree.DEV_GRANT_OTHER
		s.amounts[layerId] = (s.amounts[layerId] or 0) + amount
		s.earned[layerId] = (s.earned[layerId] or 0) + amount
		s.maxLayer = math.max(s.maxLayer, k)
	elseif action == "reveal" then
		s.maxLayer = #Tree.Layers
	else
		return false, "Unknown action"
	end
	syncLeaderstats(s)
	pushState(player, s)
	return true
end

-- Rebirth / Ascend / ...: returns true, gain  or  false, reason.
ResetRF.OnServerInvoke = function(player: Player, layerId: any)
	local s = sessions[player]
	if not s then
		return false, "Still loading..."
	end
	local k = type(layerId) == "string" and Tree.LayerIndex[layerId]
	if not k or k < 2 then
		return false, "Invalid reset"
	end
	local ok, reason = Tree.CanReset(k, s)
	if not ok then
		return false, reason
	end
	local gain = Tree.ResetGain(k, s, s.stats)

	-- Wipe every lower layer: currency, this-run totals, reset counts, and its tree.
	for j = 1, k - 1 do
		local id = Tree.Layers[j].id
		s.amounts[id] = 0
		s.earned[id] = 0
		s.resets[id] = nil
	end
	for id in pairs(s.levels) do
		if Tree.LayerIndex[Tree.ById[id].tree] < k then
			s.levels[id] = nil
		end
	end

	local layer = Tree.Layers[k]
	s.amounts[layer.id] = (s.amounts[layer.id] or 0) + gain
	s.earned[layer.id] = (s.earned[layer.id] or 0) + gain
	s.resets[layer.id] = (s.resets[layer.id] or 0) + 1
	s.maxLayer = math.max(s.maxLayer, k)

	recompute(player, s)
	s.amounts[MAIN] = s.stats.StartEnergy -- head-start upgrades from higher trees
	syncLeaderstats(s)
	pushState(player, s)
	task.spawn(save, player, s)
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
	-- Crystal cooldown (also the autoclicker guard): clicks during it are ignored.
	local now = os.clock()
	if now - s.lastClick < s.stats.ClickCooldown - CLICK_GRACE then
		return
	end
	s.lastClick = now

	local amount = s.stats.ClickValue
	local crit = math.random() < s.stats.CritChance
	if crit then
		amount *= s.stats.CritMult
	end
	addEnergy(s, amount)
	GainFxRE:FireClient(player, amount, crit, nil)
end)

---------------------------------------------------------------------------
-- Passive income, the free automatic crystal click, and autosave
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
			s.autoTimer += 1
			if s.autoTimer >= Tree.AUTO_CLICK_SECONDS then
				s.autoTimer = 0
				local amount = s.stats.ClickValue -- a normal click, never a crit
				addEnergy(s, amount)
				GainFxRE:FireClient(player, amount, false, nil, true)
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
