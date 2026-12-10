-- TreeUI (LocalScript in StarterPlayer > StarterPlayerScripts)
-- HUD, plus the client side of the 3D upgrade trees: colours each panel for
-- this player's progress and turns clicks/taps/F into purchase and reset
-- requests. The server builds the panels and validates everything.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local RunService = game:GetService("RunService")
local MarketplaceService = game:GetService("MarketplaceService")

local player = Players.LocalPlayer
local Tree = require(ReplicatedStorage:WaitForChild("UpgradeTree"))
local Store = require(ReplicatedStorage:WaitForChild("Store"))
local remotes = ReplicatedStorage:WaitForChild("TreeRemotes")
local PurchaseRF = remotes:WaitForChild("Purchase") :: RemoteFunction
local ResetRF = remotes:WaitForChild("Reset") :: RemoteFunction
local GetStateRF = remotes:WaitForChild("GetState") :: RemoteFunction
local StateUpdateRE = remotes:WaitForChild("StateUpdate") :: RemoteEvent
local GainFxRE = remotes:WaitForChild("GainFx") :: RemoteEvent
local StoreNoticeRE = remotes:WaitForChild("StoreNotice") :: RemoteEvent

-- Mirrors the server's progress; amounts/earned/resets are keyed by layer id.
local state = { levels = {}, amounts = {}, earned = {}, resets = {}, maxLayer = 1, passes = {} }
local MAIN = Tree.Layers[1].id

-- Stats for these upgrade levels, with the game passes we own.
local function computeStats(levels)
	return Tree.ComputeStats(levels, Store.EffectsFor(state.passes))
end

---------------------------------------------------------------------------
-- Tiny UI helpers
---------------------------------------------------------------------------
local function new(className: string, props: { [string]: any }?, children: { Instance }?): any
	local inst = Instance.new(className)
	local parent = nil
	for k, v in pairs(props or {}) do
		if k == "Parent" then
			parent = v
		else
			(inst :: any)[k] = v
		end
	end
	for _, child in ipairs(children or {}) do
		child.Parent = inst
	end
	inst.Parent = parent
	return inst
end

local function corner(radius: UDim?)
	return new("UICorner", { CornerRadius = radius or UDim.new(0, 10) })
end

local function stroke(color: Color3, thickness: number)
	return new("UIStroke", {
		Color = color,
		Thickness = thickness,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

local function label(props: { [string]: any })
	local defaults = {
		BackgroundTransparency = 1,
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.GothamMedium,
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
	}
	for k, v in pairs(props) do
		defaults[k] = v
	end
	return new("TextLabel", defaults)
end

local COLORS = {
	panel = Color3.fromRGB(18, 20, 32),
	good = Color3.fromRGB(110, 230, 140),
	bad = Color3.fromRGB(255, 110, 110),
	muted = Color3.fromRGB(160, 165, 190),
	gold = Color3.fromRGB(255, 215, 80),
}

-- How a visible panel looks in each state. Locked panels aren't shown at all.
-- `glow` = brightness of a light under the panel that tints the ground around it; nil = no glow.
-- (The rim is stone, so the glow comes from a light rather than Neon.)
local MAIN_LOOK = {
	new = { panel = Color3.fromRGB(64, 74, 94), rim = Color3.fromRGB(112, 124, 150), text = Color3.fromRGB(215, 220, 232) }, -- never bought, can't afford: blue-grey
	owned = { panel = Color3.fromRGB(24, 36, 90), rim = Color3.fromRGB(52, 82, 175), text = Color3.new(1, 1, 1) }, -- owned, can't afford the next level: darker blue
	affordable = { panel = Color3.fromRGB(38, 70, 170), rim = Color3.fromRGB(95, 165, 255), text = Color3.new(1, 1, 1), glow = 2.5 }, -- blue, soft glow
	maxed = { panel = Color3.fromRGB(120, 90, 22), rim = Color3.fromRGB(255, 205, 70), text = Color3.fromRGB(255, 236, 170), glow = 1.5 }, -- yellow, gentle glow
}

-- The same four states for the other trees, built from each currency's colour:
-- greyed, dark, bright with a soft glow, and pale with a gentle glow when maxed.
local function lookFor(color: Color3)
	local black, white = Color3.new(0, 0, 0), Color3.new(1, 1, 1)
	local grey = Color3.fromRGB(100, 106, 120)
	return {
		new = { panel = color:Lerp(grey, 0.75):Lerp(black, 0.35), rim = color:Lerp(grey, 0.6), text = Color3.fromRGB(215, 220, 232) },
		owned = { panel = color:Lerp(black, 0.72), rim = color:Lerp(black, 0.35), text = white },
		affordable = { panel = color:Lerp(black, 0.45), rim = color, text = white, glow = 2.5 },
		maxed = { panel = color:Lerp(white, 0.25):Lerp(black, 0.4), rim = color:Lerp(white, 0.55), text = color:Lerp(white, 0.75), glow = 1.5 },
	}
end

local LOOKS = {} -- layer id -> look table; beams use the affordable (reachable) and maxed (owned) rim colours
for i, layer in ipairs(Tree.Layers) do
	LOOKS[layer.id] = if i == 1 then MAIN_LOOK else lookFor(layer.color)
end

---------------------------------------------------------------------------
-- HUD
---------------------------------------------------------------------------
local gui = new("ScreenGui", {
	Name = "UpgradeTreeGui",
	ResetOnSpawn = false,
	IgnoreGuiInset = true, -- lets the total sit in the top bar row, clear of the player list
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = player:WaitForChild("PlayerGui"),
})

-- Top-right: one box per currency you've reached, each in its layer's colour.
local currencyList = new("Frame", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -12, 0, 10),
	Size = UDim2.fromOffset(0, 0),
	AutomaticSize = Enum.AutomaticSize.XY,
	BackgroundTransparency = 1,
	Parent = gui,
}, {
	new("UIListLayout", {
		Padding = UDim.new(0, 6),
		HorizontalAlignment = Enum.HorizontalAlignment.Right,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}),
})
local currencyRows: { [string]: { box: Frame, text: TextLabel } } = {}
for i, layer in ipairs(Tree.Layers) do
	local box = new("Frame", {
		LayoutOrder = i,
		Size = UDim2.fromOffset(0, if i == 1 then 44 else 34),
		AutomaticSize = Enum.AutomaticSize.X, -- grows with the number
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.15,
		Visible = i == 1,
		Parent = currencyList,
	}, {
		corner(),
		stroke(layer.color, 2),
		new("UIPadding", { PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14) }),
	})
	local text = label({
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		Font = Enum.Font.GothamBlack,
		TextSize = if i == 1 then 24 else 18,
		TextWrapped = false,
		TextColor3 = if i == 1 then Color3.new(1, 1, 1) else layer.color,
		Text = "0 " .. layer.currency,
		Parent = box,
	})
	currencyRows[layer.id] = { box = box, text = text }
end

---------------------------------------------------------------------------
-- Floating world text ("+5", "Not enough Energy", ...)
---------------------------------------------------------------------------
local function popText(text: string, color: Color3, worldPos: Vector3, width: number?)
	local attachment = new("Attachment", { Position = worldPos, Parent = workspace.Terrain })
	local billboard = new("BillboardGui", {
		Size = UDim2.fromOffset(width or 160, 50),
		AlwaysOnTop = true,
		Adornee = attachment,
		Parent = attachment,
	})
	local txt = label({
		Size = UDim2.fromScale(1, 1),
		Font = Enum.Font.GothamBlack,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = color,
		TextStrokeTransparency = 0.2,
		Text = text,
		Parent = billboard,
	})
	local info = TweenInfo.new(0.9, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(billboard, info, { StudsOffset = Vector3.new(0, 4, 0) }):Play()
	TweenService:Create(txt, info, { TextTransparency = 1, TextStrokeTransparency = 1 }):Play()
	task.delay(1, function()
		attachment:Destroy()
	end)
end

---------------------------------------------------------------------------
-- 3D tree: find the server-built panels and give each a SurfaceGui
---------------------------------------------------------------------------
type PanelUI = { part: BasePart, gui: SurfaceGui, face: Frame, border: UIStroke, light: PointLight, name: TextLabel, level: TextLabel, cost: TextLabel }
local panels: { [string]: PanelUI } = {}
type ResetUI = { part: BasePart, gui: SurfaceGui, light: PointLight, title: TextLabel, info: TextLabel, hint: TextLabel }
local resetPanels: { [string]: ResetUI } = {} -- keyed by the layer the reset leads to
local floorLabels: { [BasePart]: string } = {} -- label part -> its tree's layer id

-- A tree (panels, beams, floor label) stays hidden until you first reach its currency.
local function reached(layerId: string): boolean
	return Tree.LayerIndex[layerId] <= state.maxLayer
end
local beams: { [BasePart]: boolean } = {}
local flashUntil: { [string]: number } = {}

local refresh -- forward declaration
local refreshQueued = false
local function queueRefresh()
	if not refreshQueued then
		refreshQueued = true
		task.defer(function()
			refreshQueued = false
			refresh()
		end)
	end
end

local function makePanelGui(part: BasePart, node): PanelUI
	-- Lives under the panel, so it goes away with it if the part is ever removed.
	local sg = new("SurfaceGui", {
		Name = "PanelGui",
		Face = Enum.NormalId.Front, -- the server lays panels flat with Front facing up
		SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = 50,
		LightInfluence = 0,
		Adornee = part,
		Parent = part,
	})
	-- Unlit face colour (the SurfaceGui ignores lighting), so panels stay bright at night
	local face = new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BorderSizePixel = 0,
		ZIndex = 0,
		Parent = sg,
	})
	-- Rounded inner border, coloured by state in refreshWorld
	local border = stroke(Color3.new(1, 1, 1), 6)
	new("Frame", {
		Position = UDim2.fromOffset(12, 12),
		Size = UDim2.new(1, -24, 1, -24),
		BackgroundTransparency = 1,
		Parent = sg,
	}, { corner(UDim.new(0, 18)), border })
	new("Frame", { -- branch colour pill
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 20),
		Size = UDim2.new(0.3, 0, 0, 10),
		BackgroundColor3 = Tree.BranchColors[node.branch],
		BorderSizePixel = 0,
		Parent = sg,
	}, { corner(UDim.new(1, 0)) })
	local name = label({
		Position = UDim2.new(0, 24, 0, 36),
		Size = UDim2.new(1, -48, 0.5, 0),
		Font = Enum.Font.GothamBlack,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = node.name,
		Parent = sg,
	})
	local level = label({
		Position = UDim2.new(0, 28, 0.58, 0),
		Size = UDim2.new(0.4, -28, 0.34, 0),
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		Text = "",
		Parent = sg,
	})
	local cost = label({
		Position = UDim2.new(0.4, 0, 0.58, 0),
		Size = UDim2.new(0.6, -28, 0.34, 0),
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "",
		Parent = sg,
	})
	local light = new("PointLight", { Range = 20, Brightness = 0, Shadows = false, Parent = part })
	return { part = part, gui = sg, face = face, border = border, light = light, name = name, level = level, cost = cost }
end

local function makeResetGui(part: BasePart, layer): ResetUI
	local sg = new("SurfaceGui", {
		Name = "ResetGui",
		Face = Enum.NormalId.Front,
		SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = 50,
		LightInfluence = 0,
		Adornee = part,
		Parent = part,
	})
	new("Frame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = layer.color:Lerp(Color3.new(0, 0, 0), 0.7),
		BorderSizePixel = 0,
		ZIndex = 0,
		Parent = sg,
	})
	new("Frame", {
		Position = UDim2.fromOffset(12, 12),
		Size = UDim2.new(1, -24, 1, -24),
		BackgroundTransparency = 1,
		Parent = sg,
	}, { corner(UDim.new(0, 18)), stroke(layer.color, 8) })
	local function line(y: number, h: number, font: Enum.Font, color: Color3)
		return label({
			Position = UDim2.new(0, 30, y, 0),
			Size = UDim2.new(1, -60, h, 0),
			Font = font,
			TextScaled = true,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = color,
			Text = "",
			Parent = sg,
		})
	end
	local ui = {
		part = part,
		gui = sg,
		light = new("PointLight", { Range = 20, Brightness = 3, Color = layer.color, Shadows = false, Parent = part }),
		title = line(0.1, 0.36, Enum.Font.GothamBlack, layer.color),
		info = line(0.48, 0.24, Enum.Font.GothamBold, Color3.new(1, 1, 1)),
		hint = line(0.74, 0.14, Enum.Font.GothamMedium, COLORS.muted),
	}
	ui.title.Text = layer.resetName:upper()
	return ui
end

local function register(inst: Instance)
	if not inst:IsA("BasePart") then
		return
	end
	local labelFor = inst:GetAttribute("FloorLabelFor")
	if labelFor and Tree.LayerById[labelFor] then
		floorLabels[inst] = labelFor
		inst.Destroying:Connect(function()
			floorLabels[inst] = nil
		end)
		queueRefresh()
		return
	end
	local resetId = inst:GetAttribute("ResetLayer")
	if resetId and Tree.LayerById[resetId] then
		resetPanels[resetId] = makeResetGui(inst, Tree.LayerById[resetId])
		inst.Destroying:Connect(function()
			if resetPanels[resetId] and resetPanels[resetId].part == inst then
				resetPanels[resetId] = nil
			end
		end)
		queueRefresh()
		return
	end
	local id = inst:GetAttribute("NodeId")
	if id and Tree.ById[id] then
		panels[id] = makePanelGui(inst, Tree.ById[id])
		inst.Destroying:Connect(function()
			if panels[id] and panels[id].part == inst then
				panels[id] = nil
			end
		end)
		queueRefresh()
	elseif inst:GetAttribute("BeamTo") then
		beams[inst] = true
		inst.Destroying:Connect(function()
			beams[inst] = nil
		end)
		queueRefresh()
	end
end

local treesFolder = workspace:WaitForChild("UpgradeTrees")
treesFolder.DescendantAdded:Connect(register)
for _, inst in ipairs(treesFolder:GetDescendants()) do
	register(inst)
end

-- Sections of the big hill over unreached trees (built by Valley.server.lua).
-- A section opens for good, for this player only, once they reach the
-- currency of the tree under it: it sinks into the ground with a rumble and
-- smoke, and the scenery trees under it appear.
local SINK_SECONDS = 4
-- shortcut: a built-in impact sound slowed into a rumble; swap in a real rumble sound from the Creator Store (rbxassetid://...).
local SINK_SOUND = "rbxasset://sounds/collide.wav"
local gates: { [Model]: boolean } = {} -- hill section -> currently open
local stateReceived = false -- set once the server has sent our progress
local gatesSynced = false -- after the first sync, sections that open animate

local function setGateOpen(hill: Model, open: boolean)
	gates[hill] = open
	for _, part in ipairs(hill:GetDescendants()) do
		if part:IsA("BasePart") then
			if part:GetAttribute("ShowWhenOpen") then
				-- Scenery under the hill: only its visibility changes; the hill around it blocks it anyway.
				part.LocalTransparencyModifier = if open then 0 else 1
			else
				part.LocalTransparencyModifier = if open then 1 else 0
				part.CanCollide = not open
				part.CanQuery = not open and part.Transparency < 1 -- the invisible wall never blocks clicks
			end
		end
	end
end

-- A short burst of smoke along the section's front and both sides, and a rumble for the whole sink.
local function sinkEffects(hill: Model)
	local front, back, half = hill:GetAttribute("FrontZ"), hill:GetAttribute("EndZ"), hill:GetAttribute("HalfWidth")
	if not (front and back and half) then
		return
	end
	local y = Tree.Layout.GroundY + 2
	local spots = {}
	for i = 0, 10 do
		table.insert(spots, Vector3.new(-half + 2 * half * i / 10, y, front))
	end
	for i = 0, 8 do
		local z = front + (back - front) * i / 8
		table.insert(spots, Vector3.new(-half, y, z))
		table.insert(spots, Vector3.new(half, y, z))
	end
	local holder = new("Folder", { Name = "SinkFx", Parent = workspace })
	for _, pos in ipairs(spots) do
		local anchor = new("Part", {
			Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false,
			Transparency = 1, Size = Vector3.one, Position = pos, Parent = holder,
		})
		new("Smoke", {
			Color = Color3.fromRGB(200, 190, 175),
			Opacity = 0.35,
			RiseVelocity = 10,
			Size = 40,
			Parent = anchor,
		})
	end
	local sound = new("Sound", {
		SoundId = SINK_SOUND,
		PlaybackSpeed = 0.25, -- deep rumble
		Volume = 1.5,
		Looped = true,
		Parent = game:GetService("SoundService"),
	})
	sound:Play()
	task.delay(SINK_SECONDS * 0.4, function() -- a short burst at the start of the sink
		for _, smoke in ipairs(holder:GetDescendants()) do
			if smoke:IsA("Smoke") then
				smoke.Enabled = false
			end
		end
		task.delay(1.5, function()
			holder:Destroy()
		end)
	end)
	task.delay(SINK_SECONDS, function()
		sound:Destroy()
	end)
end

-- Sinks a section into the ground, then hides it.
local function sinkGate(hill: Model)
	gates[hill] = true
	local parts, starts = {}, {}
	local top = Tree.Layout.GroundY
	for _, part in ipairs(hill:GetDescendants()) do
		if part:IsA("BasePart") then
			if part:GetAttribute("ShowWhenOpen") then
				part.LocalTransparencyModifier = 0 -- trees emerge as the hill drops around them
			else
				part.CanCollide = false
				part.CanQuery = false
				table.insert(parts, part)
				table.insert(starts, part.CFrame)
				top = math.max(top, part.Position.Y + part.Size.Y / 2)
			end
		end
	end
	local depth = top - Tree.Layout.GroundY + 2
	sinkEffects(hill)
	local t0 = os.clock()
	local conn
	conn = RunService.Heartbeat:Connect(function()
		local a = math.min((os.clock() - t0) / SINK_SECONDS, 1)
		local offset = CFrame.new(0, -depth * TweenService:GetValue(a, Enum.EasingStyle.Sine, Enum.EasingDirection.In), 0)
		local cframes = table.create(#parts)
		for i, cf in ipairs(starts) do
			cframes[i] = offset * cf
		end
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		if a >= 1 then
			conn:Disconnect()
			for _, part in ipairs(parts) do
				part.LocalTransparencyModifier = 1
			end
		end
	end)
end

local function refreshGates()
	local animate = gatesSynced -- not on join: sections already open just start open
	for hill, open in pairs(gates) do
		local layerId = hill:GetAttribute("GateLayer")
		local nowOpen = Tree.LayerById[layerId] ~= nil and reached(layerId)
		if nowOpen and not open and animate then
			sinkGate(hill)
		elseif nowOpen ~= open then
			setGateOpen(hill, nowOpen)
		end
	end
	if stateReceived then
		gatesSynced = true
	end
end
task.spawn(function()
	local folder = workspace:WaitForChild("ValleyGates") -- only exists if the Valley script is installed
	local function add(hill: Instance)
		local layerId = hill:GetAttribute("GateLayer")
		if hill:IsA("Model") and layerId then
			-- Closed hides the scenery under it; if our progress is already here, start in the right state.
			setGateOpen(hill, stateReceived and Tree.LayerById[layerId] ~= nil and reached(layerId))
			hill.Destroying:Connect(function()
				gates[hill] = nil
			end)
			queueRefresh()
		end
	end
	folder.ChildAdded:Connect(add)
	for _, hill in ipairs(folder:GetChildren()) do
		add(hill)
	end
end)

local function nodeState(node, levels, amount: number): string
	local level = levels[node.id] or 0
	if level >= node.maxLevel then
		return "maxed"
	elseif #Tree.MissingRequirements(node, levels) > 0 then
		return "locked"
	elseif amount >= Tree.GetCost(node, level) then
		return "affordable"
	end
	return if level > 0 then "owned" else "new"
end

local function refreshWorld()
	local levels = state.levels
	local now = os.clock()
	for id, ui in pairs(panels) do
		local node = Tree.ById[id]
		local level = levels[id] or 0
		local st = nodeState(node, levels, state.amounts[node.tree] or 0)
		local rim = ui.part:FindFirstChild("Rim") :: BasePart?

		-- Only show a panel once everything it requires is bought. These are local
		-- changes: other players see their own tree.
		local visible = st ~= "locked" and reached(node.tree)
		ui.part.Transparency = if visible then 0 else 1
		ui.part.CanCollide = visible
		ui.part.CanQuery = visible -- can't click or F-buy what you can't see
		ui.gui.Enabled = visible
		ui.light.Enabled = visible
		if rim and not visible then
			rim.Transparency = 1
		end
		if not visible then
			continue
		end

		local look = LOOKS[node.tree][st]
		ui.part.Color = look.panel
		ui.face.BackgroundColor3 = look.panel
		if rim then
			rim.Color = if (flashUntil[id] or 0) > now then Color3.new(1, 1, 1) else look.rim
			rim.Material = Enum.Material.Slate -- stone border
			rim.Transparency = 0
		end
		ui.border.Color = if (flashUntil[id] or 0) > now then Color3.new(1, 1, 1) else look.rim
		ui.light.Color = look.rim
		ui.light.Brightness = look.glow or 0
		ui.name.TextColor3 = look.text
		ui.level.Text = level .. "/" .. node.maxLevel
		ui.level.TextColor3 = look.text
		if st == "maxed" then
			ui.cost.Text = "MAXED"
			ui.cost.TextColor3 = look.text
		else
			ui.cost.Text = Tree.Format(Tree.GetCost(node, level))
			ui.cost.TextColor3 = if st == "affordable" then COLORS.good else COLORS.bad
		end
	end
	for beam in pairs(beams) do
		-- A beam shows once the panel it leads to is visible (so its source is bought).
		local to = Tree.ById[beam:GetAttribute("BeamTo")]
		local visible = #Tree.MissingRequirements(to, levels) == 0 and reached(to.tree)
		local toOwned = (levels[to.id] or 0) > 0
		beam.Transparency = if visible then 0 else 1
		local look = LOOKS[to.tree]
		beam.Color = if toOwned then look.maxed.rim else look.affordable.rim
		beam.Material = if toOwned then Enum.Material.Neon else Enum.Material.SmoothPlastic
	end

	refreshGates()

	for part, layerId in pairs(floorLabels) do
		local sg = part:FindFirstChildOfClass("SurfaceGui")
		if sg then
			sg.Enabled = reached(layerId)
		end
	end

	-- Reset panels appear once the tree before them has its capstone.
	local stats = computeStats(levels)
	for layerId, ui in pairs(resetPanels) do
		local k = Tree.LayerIndex[layerId]
		local layer, below = Tree.Layers[k], Tree.Layers[k - 1]
		local visible = (levels[below.capstone] or 0) > 0
		ui.part.Transparency = if visible then 0 else 1
		ui.part.CanCollide = visible
		ui.part.CanQuery = visible
		ui.gui.Enabled = visible
		ui.light.Enabled = visible
		if visible then
			local ok, reason = Tree.CanReset(k, state)
			if ok then
				ui.info.Text = ("+%s %s"):format(Tree.Format(Tree.ResetGain(k, state, stats)), layer.currency)
				ui.info.TextColor3 = COLORS.good
				ui.hint.Text = ("Click twice to %s. Resets everything before the %s."):format(layer.resetName, layer.name)
			else
				ui.info.Text = reason or ""
				ui.info.TextColor3 = COLORS.bad
				ui.hint.Text = ("Next %s: %s %s earned this run"):format(
					layer.resetName, Tree.Format(Tree.ResetRequirement(k, state)), below.currency)
			end
		end
	end
end

refresh = function()
	for i, layer in ipairs(Tree.Layers) do
		local row = currencyRows[layer.id]
		row.box.Visible = i <= state.maxLayer
		row.text.Text = Tree.Format(math.floor(state.amounts[layer.id] or 0)) .. " " .. layer.currency
	end
	refreshWorld()
end

---------------------------------------------------------------------------
-- Buying: click/tap a panel, hold to repeat, F (or the MAX button) buys max
---------------------------------------------------------------------------
local HOLD_DELAY = 0.35 -- seconds before a held click starts repeating
local REPEAT_INTERVAL = 0.08
local TAP_SLOP = 15 -- pixels a finger may move before a touch counts as a camera drag

local function partHit(origin: Vector3, direction: Vector3): BasePart?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if player.Character then { player.Character } else {}
	-- Not filtered to panels only: the crystal or a wall in front must block the click.
	local hit = workspace:Raycast(origin, direction, params)
	return hit and hit.Instance :: BasePart
end

local function panelHit(origin: Vector3, direction: Vector3): string?
	local part = partHit(origin, direction)
	return part and part:GetAttribute("NodeId")
end

local function screenRay(pos: Vector2, isViewport: boolean): Ray
	local camera = workspace.CurrentCamera
	return if isViewport then camera:ViewportPointToRay(pos.X, pos.Y) else camera:ScreenPointToRay(pos.X, pos.Y)
end

local function panelAtScreen(pos: Vector2, isViewport: boolean): string?
	local ray = screenRay(pos, isViewport)
	return panelHit(ray.Origin, ray.Direction * 500)
end

-- The reset (Rebirth, Ascend, ...) whose panel is at this screen point, if any.
local function resetAtScreen(pos: Vector2, isViewport: boolean): string?
	local ray = screenRay(pos, isViewport)
	local part = partHit(ray.Origin, ray.Direction * 500)
	return part and part:GetAttribute("ResetLayer")
end

local function panelUnderMouse(): string?
	return panelAtScreen(UserInputService:GetMouseLocation(), true)
end

local function panelUnderCharacter(): string?
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
	return root and panelHit(root.Position, Vector3.new(0, -8, 0))
end

local function buy(id: string, max: boolean, quiet: boolean): boolean
	local ok, success, info = pcall(PurchaseRF.InvokeServer, PurchaseRF, id, max)
	local ui = panels[id]
	local above = ui and ui.part.Position + Vector3.new(0, 3, 0)
	if ok and success then
		flashUntil[id] = os.clock() + 0.12
		queueRefresh()
		task.delay(0.13, queueRefresh)
		if max and above and info > 1 then
			popText("+" .. info .. " levels", COLORS.gold, above)
		end
		return true
	end
	if not quiet and above then
		popText(if ok then tostring(info or "Can't buy that") else "Network error", COLORS.bad, above, 320)
	end
	return false
end

-- Resets wipe progress, so they need a second click within a few seconds.
local CONFIRM_SECONDS = 3
local pendingReset: string? = nil
local pendingUntil = 0

local function resetClick(layerId: string)
	local layer = Tree.LayerById[layerId]
	local ui = resetPanels[layerId]
	local above = ui and ui.part.Position + Vector3.new(0, 4, 0)
	if not above then
		return
	end
	if pendingReset ~= layerId or os.clock() > pendingUntil then
		pendingReset = layerId
		pendingUntil = os.clock() + CONFIRM_SECONDS
		popText("Click again to " .. layer.resetName, layer.color, above, 320)
		return
	end
	pendingReset = nil
	local ok, success, info = pcall(ResetRF.InvokeServer, ResetRF, layerId)
	if ok and success then
		popText(("+%s %s"):format(Tree.Format(info), layer.currency), layer.color, above, 320)
	else
		popText(if ok then tostring(info or "Can't do that yet") else "Network error", COLORS.bad, above, 420)
	end
end

-- Hold-to-repeat: each press gets a token; releasing or dragging bumps it, which ends the loop.
local holdToken = 0
local function startRepeat(getId: () -> string?)
	holdToken += 1
	local token = holdToken
	task.spawn(function()
		task.wait(HOLD_DELAY)
		while holdToken == token do
			local id = getId()
			local bought = id ~= nil and buy(id, false, true)
			task.wait(if bought then REPEAT_INTERVAL else 0.3)
		end
	end)
end

local activeTouch: InputObject? = nil
local touchStart = Vector2.zero
local touchStartTime = 0
local touchMoved = false
local lastTouchedId: string? = nil
local lastTouchedTime = 0

local function touchPos(input: InputObject): Vector2
	return Vector2.new(input.Position.X, input.Position.Y)
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		local resetId = resetAtScreen(UserInputService:GetMouseLocation(), true)
		if resetId then
			resetClick(resetId)
			return
		end
		local id = panelUnderMouse()
		if id then
			buy(id, false, false)
			startRepeat(panelUnderMouse)
		end
	elseif input.UserInputType == Enum.UserInputType.Touch and not activeTouch then
		local resetId = resetAtScreen(touchPos(input), false)
		if resetId then
			resetClick(resetId) -- a stray touch only asks for confirmation
			return
		end
		local id = panelAtScreen(touchPos(input), false)
		if id then
			-- Don't buy yet: this might be the start of a camera drag.
			activeTouch = input
			touchStart = touchPos(input)
			touchStartTime = os.clock()
			touchMoved = false
			lastTouchedId = id
			lastTouchedTime = os.clock()
			startRepeat(function()
				return panelAtScreen(touchPos(input), false)
			end)
		end
	end
end)

UserInputService.InputChanged:Connect(function(input)
	if input == activeTouch and not touchMoved and (touchPos(input) - touchStart).Magnitude > TAP_SLOP then
		touchMoved = true
		holdToken += 1
	end
end)

UserInputService.InputEnded:Connect(function(input)
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		holdToken += 1
	elseif input == activeTouch then
		holdToken += 1
		activeTouch = nil
		if not touchMoved and os.clock() - touchStartTime < HOLD_DELAY and lastTouchedId then
			buy(lastTouchedId, false, false) -- a quick tap
		end
	end
end)

-- What F / MAX acts on: the panel you stand on, else the one under the mouse,
-- else (on touch) the one you last tapped.
local function maxTarget(): string?
	return panelUnderCharacter()
		or (if UserInputService.MouseEnabled then panelUnderMouse() else nil)
		or lastTouchedId
end

ContextActionService:BindAction("BuyMax", function(_, inputState)
	if inputState ~= Enum.UserInputState.Begin then
		return Enum.ContextActionResult.Pass
	end
	local id = maxTarget()
	if id then
		buy(id, true, false)
	end
	return Enum.ContextActionResult.Sink
end, true, Enum.KeyCode.F, Enum.KeyCode.ButtonY)
ContextActionService:SetTitle("BuyMax", "MAX")

-- Outline the panel that F / MAX would buy
local highlight = new("Highlight", {
	FillTransparency = 1,
	OutlineColor = Color3.new(1, 1, 1),
	DepthMode = Enum.HighlightDepthMode.Occluded,
})

---------------------------------------------------------------------------
-- Info card: what the hovered upgrade does, what it gives you now, and what
-- the next level changes. Mouse: follows the cursor. Touch: shows at the top
-- for the panel you stand on or tapped in the last few seconds.
---------------------------------------------------------------------------
local TOUCH_CARD_SECONDS = 5
local CARD_WIDTH = 330

-- Stats worth showing, in order. Only the rows an upgrade changes are listed.
local STAT_ROWS = {
	{ key = "ClickValue", label = "Energy per click" },
	{ key = "ClickCooldown", label = "Crystal cooldown", kind = "sec" },
	{ key = "PassiveValue", label = "Energy per second" },
	{ key = "TotalMult", label = "Income multiplier", kind = "mult" },
	{ key = "CritChance", label = "Crit chance", kind = "pct" },
	{ key = "CritMult", label = "Crit damage", kind = "mult" },
	{ key = "WalkSpeed", label = "Walk speed" },
	{ key = "JumpPower", label = "Jump power" },
	{ key = "StartEnergy", label = "Starting Energy after a reset" },
}
for k = 2, #Tree.Layers do
	local layer = Tree.Layers[k]
	table.insert(STAT_ROWS, { key = layer.gainStat, label = layer.currency .. " gain", kind = "mult" })
end

local function fmtStat(kind: string?, v: number, signed: boolean): string
	local sign = if signed and v >= 0 then "+" else ""
	if kind == "pct" then
		return sign .. math.floor(v * 100 + 0.5) .. "%"
	elseif kind == "sec" then
		return sign .. string.format("%.1fs", v)
	elseif kind == "mult" then
		return sign .. "x" .. string.format("%.2f", v)
	end
	return sign .. Tree.Format(v)
end

local function withLevel(levels, id: string, level: number)
	local copy = table.clone(levels)
	copy[id] = level
	return copy
end

local cardGui = new("ScreenGui", {
	Name = "UpgradeInfoCard",
	ResetOnSpawn = false,
	IgnoreGuiInset = true, -- so cursor coordinates line up
	DisplayOrder = 5,
	Parent = player.PlayerGui,
})
local card = new("Frame", {
	Size = UDim2.fromOffset(CARD_WIDTH, 0),
	AutomaticSize = Enum.AutomaticSize.Y,
	BackgroundColor3 = COLORS.panel,
	BackgroundTransparency = 0.08,
	Visible = false,
	Parent = cardGui,
}, {
	corner(),
	stroke(Color3.fromRGB(90, 100, 160), 1.5),
	new("UIPadding", {
		PaddingTop = UDim.new(0, 10),
		PaddingBottom = UDim.new(0, 10),
		PaddingLeft = UDim.new(0, 12),
		PaddingRight = UDim.new(0, 12),
	}),
	new("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }),
})
local function cardLabel(order: number, props: { [string]: any })
	props.LayoutOrder = order
	props.Size = UDim2.new(1, 0, 0, 0)
	props.AutomaticSize = Enum.AutomaticSize.Y
	props.RichText = true
	props.Parent = card
	return label(props)
end
local cardTitle = cardLabel(1, { Font = Enum.Font.GothamBlack, TextSize = 18 })
local cardBody = cardLabel(2, { TextSize = 13, TextColor3 = COLORS.muted })

local function hex(c: Color3): string
	return "#" .. c:ToHex()
end

local function updateCard(id: string)
	local node = Tree.ById[id]
	local levels = state.levels
	local level = levels[id] or 0
	local maxed = level >= node.maxLevel

	local without = computeStats(withLevel(levels, id, 0))
	local now = computeStats(levels)
	local after = if maxed then now else computeStats(withLevel(levels, id, level + 1))

	cardTitle.Text = ("%s  <font size='14' color='%s'>Level %d/%d</font>"):format(node.name, hex(COLORS.muted), level, node.maxLevel)

	local body = { if maxed then "<b>THIS UPGRADE GIVES YOU</b>" else "<b>THIS UPGRADE GIVES YOU</b>  (now → next level)" }
	for _, row in ipairs(STAT_ROWS) do
		local k = row.key
		local changes = if maxed then math.abs(now[k] - without[k]) > 1e-9 else math.abs(after[k] - now[k]) > 1e-9
		if changes then
			local giveNow = fmtStat(row.kind, now[k] - without[k], true)
			if maxed then
				table.insert(body, ("%s: <font color='#ffffff'>%s</font>"):format(row.label, giveNow))
			else
				table.insert(body, ("%s: <font color='#ffffff'>%s</font> → <font color='%s'>%s</font>"):format(
					row.label, giveNow, hex(COLORS.good), fmtStat(row.kind, after[k] - without[k], true)))
			end
		end
	end
	if node.desc then
		table.insert(body, ("<font color='%s'>%s</font>"):format(hex(COLORS.gold), node.desc)) -- what it reveals in the tree below
	end
	cardBody.Text = table.concat(body, "\n")
end

local function cardTarget(): string?
	if UserInputService.MouseEnabled then
		return panelUnderMouse()
	end
	if os.clock() - lastTouchedTime < TOUCH_CARD_SECONDS then
		return panelUnderCharacter() or lastTouchedId
	end
	return panelUnderCharacter()
end

-- Stepping onto a panel buys as many levels as you can afford (once per step).
local standingId: string? = nil

RunService.RenderStepped:Connect(function()
	local onPanel = panelUnderCharacter()
	if onPanel ~= standingId then
		standingId = onPanel
		if onPanel then
			task.spawn(buy, onPanel, true, true) -- quiet: walking over something you can't afford isn't an error
		end
	end

	-- Outline the panel that F / MAX would buy
	local id = maxTarget()
	local part = id and panels[id] and panels[id].part
	if highlight.Adornee ~= part then
		highlight.Adornee = part
		highlight.Parent = part
	end

	local cardId = cardTarget()
	card.Visible = cardId ~= nil and panels[cardId] ~= nil
	if not card.Visible then
		return
	end
	updateCard(cardId :: string) -- every frame, so costs/levels stay live while you buy
	local view = workspace.CurrentCamera.ViewportSize
	if UserInputService.MouseEnabled then
		local m = UserInputService:GetMouseLocation()
		local size = card.AbsoluteSize
		local x = if m.X + 20 + size.X > view.X then m.X - 20 - size.X else m.X + 20
		local y = math.clamp(m.Y + 20, 0, math.max(0, view.Y - size.Y))
		card.Position = UDim2.fromOffset(x, y)
	else
		card.Position = UDim2.fromOffset((view.X - CARD_WIDTH) / 2, 160)
	end
end)

---------------------------------------------------------------------------
-- Developer panel: only built for admins (Studio, the place owner). The server
-- checks every request again, so this is just the buttons.
---------------------------------------------------------------------------
local function buildDevPanel()
	local AdminRF = remotes:WaitForChild("Admin") :: RemoteFunction
	local toggle = new("TextButton", {
		Position = UDim2.fromOffset(12, 64), -- under Roblox's top-left buttons, clear of the mobile joystick
		Size = UDim2.fromOffset(64, 34),
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.15,
		Font = Enum.Font.GothamBlack,
		TextSize = 16,
		TextColor3 = Color3.new(1, 1, 1),
		Text = "DEV",
		Parent = gui,
	}, { corner(), stroke(COLORS.muted, 1.5) })
	local devPanel = new("Frame", {
		Position = UDim2.fromOffset(12, 104),
		Size = UDim2.fromOffset(240, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = COLORS.panel,
		BackgroundTransparency = 0.05,
		Visible = false,
		Parent = gui,
	}, {
		corner(),
		stroke(COLORS.muted, 1.5),
		new("UIPadding", {
			PaddingTop = UDim.new(0, 10),
			PaddingBottom = UDim.new(0, 10),
			PaddingLeft = UDim.new(0, 10),
			PaddingRight = UDim.new(0, 10),
		}),
		new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
	})
	local function button(order: number, text: string, color: Color3, ...)
		local args = table.pack(...)
		local b = new("TextButton", {
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, 32),
			BackgroundColor3 = color:Lerp(Color3.new(0, 0, 0), 0.65),
			Font = Enum.Font.GothamBold,
			TextSize = 14,
			TextColor3 = Color3.new(1, 1, 1),
			Text = text,
			Parent = devPanel,
		}, { corner(UDim.new(0, 8)), stroke(color, 1.5) })
		b.Activated:Connect(function()
			pcall(AdminRF.InvokeServer, AdminRF, table.unpack(args, 1, args.n))
		end)
	end
	for i, layer in ipairs(Tree.Layers) do
		local amount = if i == 1 then Tree.DEV_GRANT_ENERGY else Tree.DEV_GRANT_OTHER
		button(i, ("+%s %s"):format(Tree.Format(amount), layer.currency), layer.color, "give", layer.id)
	end
	button(#Tree.Layers + 1, "Reveal all trees", Color3.new(1, 1, 1), "reveal")
	-- Free store tests, so passes and packs can be tried before they exist on Roblox.
	for i, pass in ipairs(Store.Passes) do
		button(#Tree.Layers + 1 + i, "Toggle pass: " .. pass.name, COLORS.gold, "pass", pass.key)
	end
	for i, product in ipairs(Store.Products) do
		button(#Tree.Layers + 1 + #Store.Passes + i, "Free pack: " .. product.name, COLORS.good, "product", product.key)
	end
	toggle.Activated:Connect(function()
		devPanel.Visible = not devPanel.Visible
	end)
end

if player:GetAttribute("TreeAdmin") then
	buildDevPanel()
else
	-- The server sets the flag once our data has loaded, which may be after this runs.
	local conn
	conn = player:GetAttributeChangedSignal("TreeAdmin"):Connect(function()
		if player:GetAttribute("TreeAdmin") then
			conn:Disconnect()
			buildDevPanel()
		end
	end)
end

---------------------------------------------------------------------------
-- Crystal gain effects
---------------------------------------------------------------------------
local crystal = workspace:WaitForChild("EnergyCrystal", 10) :: BasePart?
local crystalBaseSize = crystal and crystal.Size
local crystalBaseColor = crystal and crystal.Color
local rng = Random.new()

GainFxRE.OnClientEvent:Connect(function(amount: number, crit: boolean, position: Vector3?, auto: boolean?)
	-- Optimistically bump the displayed energy so clicks feel instant
	state.amounts[MAIN] = (state.amounts[MAIN] or 0) + amount
	state.earned[MAIN] = (state.earned[MAIN] or 0) + amount
	refresh()

	if auto then
		-- The free automatic click: it only adds to the total above, no text or effects.
	elseif crystal then
		local offset = Vector3.new(rng:NextNumber(-3, 3), rng:NextNumber(2, 5), rng:NextNumber(-3, 3))
		local text = if crit then "CRIT! +" .. Tree.Format(amount) else "+" .. Tree.Format(amount)
		local color = if crit then Color3.fromRGB(255, 90, 90) else Color3.fromRGB(120, 220, 255)
		popText(text, color, crystal.Position + offset)

		-- little squash on the crystal (local only)
		crystal.Size = crystalBaseSize * 0.85
		TweenService:Create(crystal, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Size = crystalBaseSize }):Play()

		-- Dim, then brighten back over the cooldown: bright again = ready to click
		local cooldown = computeStats(state.levels).ClickCooldown
		crystal.Color = Color3.fromRGB(40, 50, 70)
		TweenService:Create(crystal, TweenInfo.new(cooldown, Enum.EasingStyle.Linear), { Color = crystalBaseColor }):Play()
	end
end)

---------------------------------------------------------------------------
-- Store: game passes and Energy packs for Robux (see Store.lua). Roblox shows
-- the purchase prompt; the server grants what was bought and tells us.
---------------------------------------------------------------------------
local storeButton = new("TextButton", {
	AnchorPoint = Vector2.new(0, 0.5),
	Position = UDim2.new(0, 12, 0.5, 0), -- left edge, clear of the joystick and the jump/MAX buttons
	Size = UDim2.fromOffset(104, 44),
	BackgroundColor3 = COLORS.panel,
	BackgroundTransparency = 0.15,
	Font = Enum.Font.GothamBlack,
	TextSize = 18,
	TextColor3 = COLORS.gold,
	Text = "STORE",
	Parent = gui,
}, { corner(), stroke(COLORS.gold, 2) })

local storeWindow = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.5),
	Size = UDim2.fromScale(0.9, 0.8),
	BackgroundColor3 = COLORS.panel,
	BackgroundTransparency = 0.05,
	Visible = false,
	ZIndex = 5,
	Parent = gui,
}, {
	corner(),
	stroke(COLORS.gold, 2),
	new("UISizeConstraint", { MaxSize = Vector2.new(480, 560) }),
})
label({
	Position = UDim2.fromOffset(18, 12),
	Size = UDim2.new(1, -80, 0, 32),
	Font = Enum.Font.GothamBlack,
	TextSize = 26,
	TextColor3 = COLORS.gold,
	Text = "STORE",
	ZIndex = 5,
	Parent = storeWindow,
})
local closeButton = new("TextButton", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -12, 0, 12),
	Size = UDim2.fromOffset(32, 32),
	BackgroundColor3 = Color3.fromRGB(60, 30, 40),
	Font = Enum.Font.GothamBlack,
	TextSize = 16,
	TextColor3 = Color3.new(1, 1, 1),
	Text = "X",
	ZIndex = 5,
	Parent = storeWindow,
}, { corner(UDim.new(0, 8)) })
local storeList = new("ScrollingFrame", {
	Position = UDim2.fromOffset(12, 54),
	Size = UDim2.new(1, -24, 1, -66),
	BackgroundTransparency = 1,
	BorderSizePixel = 0,
	CanvasSize = UDim2.new(),
	AutomaticCanvasSize = Enum.AutomaticSize.Y,
	ScrollBarThickness = 6,
	ScrollingDirection = Enum.ScrollingDirection.Y,
	ZIndex = 5,
	Parent = storeWindow,
}, {
	new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
	new("UIPadding", { PaddingRight = UDim.new(0, 10) }),
})

local function storeHeading(order: number, text: string)
	label({
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 26),
		Font = Enum.Font.GothamBlack,
		TextSize = 16,
		TextColor3 = COLORS.muted,
		Text = text,
		ZIndex = 5,
		Parent = storeList,
	})
end

-- One item: name and description on the left, a buy button on the right.
local function storeRow(order: number, name: string, accent: Color3)
	local row = new("Frame", {
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 70),
		BackgroundColor3 = accent:Lerp(Color3.new(0, 0, 0), 0.8),
		ZIndex = 5,
		Parent = storeList,
	}, { corner(UDim.new(0, 8)), stroke(accent:Lerp(Color3.new(0, 0, 0), 0.4), 1.5) })
	label({
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -136, 0, 22),
		Font = Enum.Font.GothamBold,
		TextSize = 17,
		TextColor3 = accent,
		Text = name,
		ZIndex = 5,
		Parent = row,
	})
	local desc = label({
		Position = UDim2.fromOffset(12, 30),
		Size = UDim2.new(1, -136, 0, 34),
		TextSize = 13,
		TextColor3 = Color3.fromRGB(215, 220, 232),
		TextYAlignment = Enum.TextYAlignment.Top,
		ZIndex = 5,
		Parent = row,
	})
	local buyButton = new("TextButton", {
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -12, 0.5, 0),
		Size = UDim2.fromOffset(104, 38),
		Font = Enum.Font.GothamBlack,
		TextSize = 16,
		TextColor3 = Color3.new(1, 1, 1),
		ZIndex = 5,
		Parent = row,
	}, { corner(UDim.new(0, 8)) })
	return desc, buyButton
end

local prices: { [string]: number } = {} -- Robux prices from Roblox, by Store key
local passRows: { [string]: { desc: TextLabel, button: TextButton } } = {}
local productRows: { [string]: { desc: TextLabel, button: TextButton } } = {}

local function setBuyButton(button: TextButton, text: string, color: Color3, active: boolean)
	button.Text = text
	button.BackgroundColor3 = color
	button.AutoButtonColor = active
	button.Active = active
end

local function refreshStore()
	if not storeWindow.Visible then
		return
	end
	for _, pass in ipairs(Store.Passes) do
		local ui = passRows[pass.key]
		ui.desc.Text = pass.desc
		if state.passes[pass.key] then
			setBuyButton(ui.button, "OWNED", Color3.fromRGB(40, 110, 60), false)
		elseif pass.id == 0 then
			setBuyButton(ui.button, "SOON", Color3.fromRGB(70, 72, 86), false)
		else
			setBuyButton(ui.button, if prices[pass.key] then "R$ " .. prices[pass.key] else "BUY", Color3.fromRGB(30, 140, 70), true)
		end
	end
	local stats = computeStats(state.levels)
	for _, product in ipairs(Store.Products) do
		local ui = productRows[product.key]
		ui.desc.Text = ("+%s Energy right now: %s of your income at full clicking speed."):format(
			Tree.Format(Store.EnergyPackAmount(product, stats)),
			if product.seconds >= 3600 then (product.seconds / 3600) .. " h" else (product.seconds / 60) .. " min")
		if product.id == 0 then
			setBuyButton(ui.button, "SOON", Color3.fromRGB(70, 72, 86), false)
		else
			setBuyButton(ui.button, if prices[product.key] then "R$ " .. prices[product.key] else "BUY", Color3.fromRGB(30, 140, 70), true)
		end
	end
end

storeHeading(1, "GAME PASSES  ·  yours forever")
for i, pass in ipairs(Store.Passes) do
	local desc, button = storeRow(1 + i, pass.name, COLORS.gold)
	passRows[pass.key] = { desc = desc, button = button }
	button.Activated:Connect(function()
		if pass.id ~= 0 and not state.passes[pass.key] then
			MarketplaceService:PromptGamePassPurchase(player, pass.id)
		end
	end)
end
storeHeading(100, "ENERGY PACKS  ·  buy any time")
for i, product in ipairs(Store.Products) do
	local desc, button = storeRow(100 + i, product.name, Tree.Layers[1].color)
	productRows[product.key] = { desc = desc, button = button }
	button.Activated:Connect(function()
		if product.id ~= 0 then
			MarketplaceService:PromptProductPurchase(player, product.id)
		end
	end)
end

-- Fetch the real prices once, the first time the store opens.
local pricesFetched = false
local function fetchPrices()
	pricesFetched = true
	local function fetch(key: string, id: number, infoType: Enum.InfoType)
		task.spawn(function()
			local ok, info = pcall(MarketplaceService.GetProductInfo, MarketplaceService, id, infoType)
			if ok and info and info.PriceInRobux then
				prices[key] = info.PriceInRobux
				refreshStore()
			end
		end)
	end
	for _, pass in ipairs(Store.Passes) do
		if pass.id ~= 0 then
			fetch(pass.key, pass.id, Enum.InfoType.GamePass)
		end
	end
	for _, product in ipairs(Store.Products) do
		if product.id ~= 0 then
			fetch(product.key, product.id, Enum.InfoType.Product)
		end
	end
end

local function setStoreOpen(open: boolean)
	storeWindow.Visible = open
	if open then
		if not pricesFetched then
			fetchPrices()
		end
		refreshStore()
	end
end
storeButton.Activated:Connect(function()
	setStoreOpen(not storeWindow.Visible)
end)
closeButton.Activated:Connect(function()
	setStoreOpen(false)
end)

-- Short message at the top of the screen after a purchase.
local toast = label({
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 64),
	Size = UDim2.fromOffset(0, 40),
	AutomaticSize = Enum.AutomaticSize.X,
	BackgroundColor3 = COLORS.panel,
	BackgroundTransparency = 0.1,
	Font = Enum.Font.GothamBold,
	TextSize = 18,
	TextWrapped = false,
	TextXAlignment = Enum.TextXAlignment.Center,
	TextColor3 = COLORS.gold,
	Visible = false,
	ZIndex = 6,
	Parent = gui,
})
corner().Parent = toast
new("UIPadding", { PaddingLeft = UDim.new(0, 16), PaddingRight = UDim.new(0, 16) }).Parent = toast
local toastToken = 0
StoreNoticeRE.OnClientEvent:Connect(function(text: string)
	toastToken += 1
	local token = toastToken
	toast.Text = text
	toast.Visible = true
	task.delay(4, function()
		if toastToken == token then
			toast.Visible = false
		end
	end)
end)

---------------------------------------------------------------------------
-- State sync
---------------------------------------------------------------------------
local function applyState(newState)
	if type(newState) ~= "table" then
		return
	end
	state.levels = newState.levels or {}
	state.amounts = newState.amounts or {}
	state.earned = newState.earned or {}
	state.resets = newState.resets or {}
	state.maxLayer = newState.maxLayer or 1
	state.passes = newState.passes or {}
	stateReceived = true
	refresh()
	refreshStore()
end

StateUpdateRE.OnClientEvent:Connect(applyState)

task.spawn(function()
	-- The server may still be loading our data; retry until it answers.
	for _ = 1, 20 do
		local ok, s = pcall(GetStateRF.InvokeServer, GetStateRF)
		if ok and s then
			applyState(s)
			return
		end
		task.wait(0.5)
	end
end)

refresh()
