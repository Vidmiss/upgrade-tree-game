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
local store = DataStoreService:GetDataStore(DATASTORE_NAME)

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
	if not s.loaded or s.loadFailed then
		return -- never overwrite good data with a session that failed to load
	end
	local data = {
		energy = s.energy,
		runEarned = s.runEarned,
		totalEarned = s.totalEarned,
		shards = s.shards,
		levels = s.levels,
	}
	local ok, err = pcall(function()
		store:SetAsync(keyFor(player), data)
	end)
	if not ok then
		warn("[UpgradeTree] Save failed for", player.Name, err)
	end
end

local function load(player: Player): (boolean, any)
	for attempt = 1, 3 do
		local ok, result = pcall(function()
			return store:GetAsync(keyFor(player))
		end)
		if ok then
			return true, result
		end
		warn(("[UpgradeTree] Load attempt %d failed for %s: %s"):format(attempt, player.Name, tostring(result)))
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

PurchaseRF.OnServerInvoke = function(player: Player, id: any)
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
	local cost = Tree.GetCost(node, s.levels[id] or 0)
	s.energy -= cost
	s.levels[id] = (s.levels[id] or 0) + 1
	recompute(player, s)
	syncLeaderstats(s)
	pushState(player, s)
	return true, nil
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
