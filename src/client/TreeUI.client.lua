-- TreeUI (LocalScript in StarterPlayer > StarterPlayerScripts)
-- Builds the HUD and the interactive upgrade tree entirely from code, so
-- there is nothing to set up in StarterGui.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local player = Players.LocalPlayer
local Tree = require(ReplicatedStorage:WaitForChild("UpgradeTree"))
local remotes = ReplicatedStorage:WaitForChild("TreeRemotes")
local PurchaseRF = remotes:WaitForChild("Purchase") :: RemoteFunction
local AscendRF = remotes:WaitForChild("Ascend") :: RemoteFunction
local GetStateRF = remotes:WaitForChild("GetState") :: RemoteFunction
local StateUpdateRE = remotes:WaitForChild("StateUpdate") :: RemoteEvent
local GainFxRE = remotes:WaitForChild("GainFx") :: RemoteEvent

local state = { levels = {}, shards = 0, runEarned = 0, energy = 0 }
local selectedId: string? = "spark"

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
	panel2 = Color3.fromRGB(28, 31, 48),
	locked = Color3.fromRGB(38, 40, 52),
	available = Color3.fromRGB(55, 65, 110),
	affordable = Color3.fromRGB(40, 150, 90),
	maxed = Color3.fromRGB(230, 175, 50),
	lineOff = Color3.fromRGB(55, 58, 75),
	lineReady = Color3.fromRGB(110, 130, 210),
	lineOn = Color3.fromRGB(255, 210, 90),
	good = Color3.fromRGB(110, 230, 140),
	bad = Color3.fromRGB(255, 110, 110),
	muted = Color3.fromRGB(160, 165, 190),
}

---------------------------------------------------------------------------
-- Screen + HUD
---------------------------------------------------------------------------
local gui = new("ScreenGui", {
	Name = "UpgradeTreeGui",
	ResetOnSpawn = false,
	ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	Parent = player:WaitForChild("PlayerGui"),
})

local hud = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0),
	Position = UDim2.new(0.5, 0, 0, 12),
	Size = UDim2.fromOffset(380, 74),
	BackgroundColor3 = COLORS.panel,
	BackgroundTransparency = 0.15,
	Parent = gui,
}, { corner(), stroke(Color3.fromRGB(80, 200, 255), 2) })

local energyLabel = label({
	Size = UDim2.new(1, 0, 0, 42),
	Position = UDim2.fromOffset(0, 4),
	Font = Enum.Font.GothamBlack,
	TextSize = 32,
	TextXAlignment = Enum.TextXAlignment.Center,
	Text = "⚡ 0",
	Parent = hud,
})
local rateLabel = label({
	Size = UDim2.new(1, 0, 0, 22),
	Position = UDim2.fromOffset(0, 46),
	TextSize = 14,
	TextColor3 = COLORS.muted,
	TextXAlignment = Enum.TextXAlignment.Center,
	Text = "",
	Parent = hud,
})

local openButton = new("TextButton", {
	AnchorPoint = Vector2.new(0.5, 1),
	Position = UDim2.new(0.5, 0, 1, -16),
	Size = UDim2.fromOffset(240, 54),
	BackgroundColor3 = COLORS.affordable,
	Font = Enum.Font.GothamBlack,
	TextSize = 20,
	TextColor3 = Color3.new(1, 1, 1),
	Text = "🌳 UPGRADE TREE  [T]",
	Parent = gui,
}, { corner(), stroke(Color3.new(1, 1, 1), 2) })

-- Little red dot on the open button when something is affordable
local notifyDot = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.new(1, -6, 0, 6),
	Size = UDim2.fromOffset(18, 18),
	BackgroundColor3 = COLORS.bad,
	Visible = false,
	Parent = openButton,
}, { corner(UDim.new(1, 0)) })

---------------------------------------------------------------------------
-- Tree panel
---------------------------------------------------------------------------
local DETAILS_WIDTH = 290
local SPACING = 125
local NODE_SIZE = 72
local PAD = 90

local panel = new("Frame", {
	AnchorPoint = Vector2.new(0.5, 0.5),
	Position = UDim2.fromScale(0.5, 0.52),
	Size = UDim2.fromScale(0.88, 0.78),
	BackgroundColor3 = COLORS.panel,
	Visible = false,
	Parent = gui,
}, {
	corner(UDim.new(0, 14)),
	stroke(Color3.fromRGB(90, 100, 160), 2),
	new("UISizeConstraint", { MaxSize = Vector2.new(1400, 900) }),
})

label({
	Size = UDim2.new(1, -60, 0, 44),
	Position = UDim2.fromOffset(18, 4),
	Font = Enum.Font.GothamBlack,
	TextSize = 24,
	Text = "🌳 UPGRADE TREE",
	Parent = panel,
})
label({
	Size = UDim2.new(1, -DETAILS_WIDTH - 260, 0, 44),
	Position = UDim2.fromOffset(240, 4),
	TextSize = 13,
	TextColor3 = COLORS.muted,
	Text = "Drag to pan • Click a node to inspect",
	Parent = panel,
})

local closeButton = new("TextButton", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -10, 0, 8),
	Size = UDim2.fromOffset(36, 36),
	BackgroundColor3 = Color3.fromRGB(170, 60, 70),
	Font = Enum.Font.GothamBlack,
	TextSize = 18,
	TextColor3 = Color3.new(1, 1, 1),
	Text = "X",
	Parent = panel,
}, { corner(UDim.new(0, 8)) })

-- Compute canvas bounds from node grid positions
local minCol, maxCol, minRow, maxRow = math.huge, -math.huge, math.huge, -math.huge
for _, node in ipairs(Tree.Nodes) do
	minCol = math.min(minCol, node.pos.X)
	maxCol = math.max(maxCol, node.pos.X)
	minRow = math.min(minRow, node.pos.Y)
	maxRow = math.max(maxRow, node.pos.Y)
end
local canvasW = (maxCol - minCol) * SPACING + PAD * 2
local canvasH = (maxRow - minRow) * SPACING + PAD * 2

local function nodePixel(node): Vector2
	return Vector2.new((node.pos.X - minCol) * SPACING + PAD, (node.pos.Y - minRow) * SPACING + PAD)
end

local treeView = new("ScrollingFrame", {
	Position = UDim2.fromOffset(12, 52),
	Size = UDim2.new(1, -DETAILS_WIDTH - 36, 1, -64),
	BackgroundColor3 = Color3.fromRGB(10, 11, 20),
	BorderSizePixel = 0,
	CanvasSize = UDim2.fromOffset(canvasW, canvasH),
	ScrollingDirection = Enum.ScrollingDirection.XY,
	ScrollBarThickness = 8,
	ScrollBarImageColor3 = Color3.fromRGB(90, 100, 160),
	Parent = panel,
}, { corner() })

-- If the canvas is smaller than the view, centre it with a wrapper
local canvas = new("Frame", {
	Size = UDim2.fromOffset(canvasW, canvasH),
	BackgroundTransparency = 1,
	Parent = treeView,
})

local function recenterCanvas()
	local view = treeView.AbsoluteSize
	local x = math.max(0, (view.X - canvasW) / 2)
	local y = math.max(0, (view.Y - canvasH) / 2)
	canvas.Position = UDim2.fromOffset(x, y)
end
treeView:GetPropertyChangedSignal("AbsoluteSize"):Connect(recenterCanvas)

-- Branch labels above the first row
local branchHeaders = {
	{ text = "POWER", col = -3, color = Tree.BranchColors.Power },
	{ text = "ECONOMY", col = 0.5, color = Tree.BranchColors.Economy },
	{ text = "EXPLORER", col = 3, color = Tree.BranchColors.Explorer },
}
for _, h in ipairs(branchHeaders) do
	label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset((h.col - minCol) * SPACING + PAD, (1 - minRow) * SPACING + PAD - 62),
		Size = UDim2.fromOffset(140, 18),
		Font = Enum.Font.GothamBlack,
		TextSize = 13,
		TextColor3 = h.color,
		TextTransparency = 0.3,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = h.text,
		ZIndex = 1,
		Parent = canvas,
	})
end

-- Connection lines ---------------------------------------------------------
type LineInfo = { frame: Frame, from: string, to: string }
local lines: { LineInfo } = {}

local function makeLine(p1: Vector2, p2: Vector2): Frame
	local delta = p2 - p1
	return new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset((p1.X + p2.X) / 2, (p1.Y + p2.Y) / 2),
		Size = UDim2.fromOffset(delta.Magnitude, 6),
		Rotation = math.deg(math.atan2(delta.Y, delta.X)),
		BackgroundColor3 = COLORS.lineOff,
		BorderSizePixel = 0,
		ZIndex = 1,
		Parent = canvas,
	}, { corner(UDim.new(1, 0)) })
end

for _, node in ipairs(Tree.Nodes) do
	for _, reqId in ipairs(node.requires) do
		local req = Tree.ById[reqId]
		table.insert(lines, { frame = makeLine(nodePixel(req), nodePixel(node)), from = reqId, to = node.id })
	end
end

-- Nodes --------------------------------------------------------------------
type NodeUI = { button: TextButton, stroke: UIStroke, badge: TextLabel, name: TextLabel }
local nodeUIs: { [string]: NodeUI } = {}

local refresh -- forward declaration

for _, node in ipairs(Tree.Nodes) do
	local p = nodePixel(node)
	local isCapstone = node.branch == "Capstone"
	local size = if isCapstone then NODE_SIZE + 20 else NODE_SIZE

	local nodeStroke = stroke(Tree.BranchColors[node.branch], 3)
	local button = new("TextButton", {
		Name = node.id,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(p.X, p.Y),
		Size = UDim2.fromOffset(size, size),
		BackgroundColor3 = COLORS.locked,
		AutoButtonColor = false,
		Font = Enum.Font.GothamBold,
		TextSize = if isCapstone then 40 else 32,
		Text = node.icon,
		TextColor3 = Color3.new(1, 1, 1),
		ZIndex = 3,
		Parent = canvas,
	}, { corner(UDim.new(1, 0)), nodeStroke })

	local badge = label({
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(1, -4, 1, -6),
		Size = UDim2.fromOffset(44, 20),
		BackgroundTransparency = 0,
		BackgroundColor3 = COLORS.panel,
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = "0/" .. node.maxLevel,
		ZIndex = 4,
		Parent = button,
	})
	corner(UDim.new(1, 0)).Parent = badge

	local nameLabel = label({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 1, 6),
		Size = UDim2.fromOffset(120, 16),
		Font = Enum.Font.GothamBold,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = false,
		Text = node.name,
		ZIndex = 3,
		Parent = button,
	})

	nodeUIs[node.id] = { button = button, stroke = nodeStroke, badge = badge, name = nameLabel }

	button.MouseEnter:Connect(function()
		TweenService:Create(button, TweenInfo.new(0.12), { Size = UDim2.fromOffset(size + 8, size + 8) }):Play()
	end)
	button.MouseLeave:Connect(function()
		TweenService:Create(button, TweenInfo.new(0.12), { Size = UDim2.fromOffset(size, size) }):Play()
	end)
	button.Activated:Connect(function()
		selectedId = node.id
		refresh()
	end)
end

-- Drag-to-pan with the mouse (touch already pans a ScrollingFrame natively)
do
	local dragging = false
	local lastPos: Vector3? = nil
	treeView.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.MouseButton2 then
			dragging = true
			lastPos = input.Position
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if dragging and lastPos and input.UserInputType == Enum.UserInputType.MouseMovement then
			local delta = input.Position - lastPos
			lastPos = input.Position
			treeView.CanvasPosition -= Vector2.new(delta.X, delta.Y)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.MouseButton2 then
			dragging = false
		end
	end)
end

---------------------------------------------------------------------------
-- Details sidebar
---------------------------------------------------------------------------
local details = new("Frame", {
	AnchorPoint = Vector2.new(1, 0),
	Position = UDim2.new(1, -12, 0, 52),
	Size = UDim2.new(0, DETAILS_WIDTH, 1, -64),
	BackgroundColor3 = COLORS.panel2,
	Parent = panel,
}, {
	corner(),
	new("UIPadding", {
		PaddingTop = UDim.new(0, 14),
		PaddingBottom = UDim.new(0, 14),
		PaddingLeft = UDim.new(0, 14),
		PaddingRight = UDim.new(0, 14),
	}),
	new("UIListLayout", {
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}),
})

local function detailLabel(order: number, props: { [string]: any })
	props.LayoutOrder = order
	props.Size = props.Size or UDim2.new(1, 0, 0, 0)
	props.AutomaticSize = Enum.AutomaticSize.Y
	props.Parent = details
	return label(props)
end

local dTitle = detailLabel(1, { Font = Enum.Font.GothamBlack, TextSize = 22, Text = "" })
local dBranch = detailLabel(2, { TextSize = 13, Text = "" })
local dDesc = detailLabel(3, { TextSize = 15, TextColor3 = Color3.fromRGB(220, 222, 235), Text = "" })
local dLevel = detailLabel(4, { Font = Enum.Font.GothamBold, TextSize = 15, Text = "" })
local dReq = detailLabel(5, { TextSize = 13, Text = "" })
local dCost = detailLabel(6, { Font = Enum.Font.GothamBold, TextSize = 18, Text = "" })

local buyButton = new("TextButton", {
	LayoutOrder = 7,
	Size = UDim2.new(1, 0, 0, 46),
	BackgroundColor3 = COLORS.affordable,
	Font = Enum.Font.GothamBlack,
	TextSize = 18,
	TextColor3 = Color3.new(1, 1, 1),
	Text = "BUY",
	Parent = details,
}, { corner() })

local dStatus = detailLabel(8, { TextSize = 13, TextColor3 = COLORS.bad, Text = "" })

new("Frame", {
	LayoutOrder = 9,
	Size = UDim2.new(1, 0, 0, 2),
	BackgroundColor3 = Color3.fromRGB(60, 65, 95),
	BorderSizePixel = 0,
	Parent = details,
})

local dStats = detailLabel(10, { TextSize = 13, TextColor3 = COLORS.muted, RichText = true, Text = "" })

local ascendButton = new("TextButton", {
	LayoutOrder = 11,
	Size = UDim2.new(1, 0, 0, 40),
	BackgroundColor3 = Color3.fromRGB(130, 70, 200),
	Font = Enum.Font.GothamBlack,
	TextSize = 15,
	TextColor3 = Color3.new(1, 1, 1),
	Text = "🌌 ASCEND",
	Parent = details,
}, { corner() })
local dAscend = detailLabel(12, { TextSize = 12, TextColor3 = COLORS.muted, Text = "" })

---------------------------------------------------------------------------
-- Refresh: recolour everything from the latest state
---------------------------------------------------------------------------
local function currentEnergy(): number
	return state.energy
end

refresh = function()
	local energy = currentEnergy()
	local levels = state.levels
	local stats = Tree.ComputeStats(levels, state.shards)

	-- HUD
	energyLabel.Text = "⚡ " .. Tree.Format(math.floor(energy))
	rateLabel.Text = ("%s / click   •   %s / sec   •   x%s income"):format(
		Tree.Format(stats.ClickValue),
		Tree.Format(stats.PassiveValue),
		string.format("%.2f", stats.TotalMult)
	)

	-- Nodes
	local anyAffordable = false
	for _, node in ipairs(Tree.Nodes) do
		local ui = nodeUIs[node.id]
		local level = levels[node.id] or 0
		local unlocked = #Tree.MissingRequirements(node, levels) == 0
		local maxed = level >= node.maxLevel
		local affordable = unlocked and not maxed and energy >= Tree.GetCost(node, level)
		anyAffordable = anyAffordable or affordable

		local bg
		if maxed then
			bg = COLORS.maxed
		elseif affordable then
			bg = COLORS.affordable
		elseif unlocked then
			bg = COLORS.available
		else
			bg = COLORS.locked
		end
		ui.button.BackgroundColor3 = bg
		ui.button.TextTransparency = if unlocked then 0 else 0.6
		ui.name.TextTransparency = if unlocked then 0 else 0.5
		ui.badge.Text = level .. "/" .. node.maxLevel
		ui.badge.TextColor3 = if maxed then COLORS.maxed elseif level > 0 then COLORS.good else COLORS.muted

		if node.id == selectedId then
			ui.stroke.Color = Color3.new(1, 1, 1)
			ui.stroke.Thickness = 4
		else
			ui.stroke.Color = Tree.BranchColors[node.branch]
			ui.stroke.Thickness = if unlocked then 3 else 1
		end
	end
	notifyDot.Visible = anyAffordable and not panel.Visible

	-- Lines
	for _, line in ipairs(lines) do
		local fromOwned = (levels[line.from] or 0) > 0
		local toOwned = (levels[line.to] or 0) > 0
		line.frame.BackgroundColor3 = if fromOwned and toOwned
			then COLORS.lineOn
			elseif fromOwned then COLORS.lineReady
			else COLORS.lineOff
	end

	-- Details
	local node = selectedId and Tree.ById[selectedId]
	if node then
		local level = levels[node.id] or 0
		local maxed = level >= node.maxLevel
		local missing = Tree.MissingRequirements(node, levels)
		local cost = Tree.GetCost(node, level)

		dTitle.Text = node.icon .. "  " .. node.name
		dBranch.Text = node.branch:upper() .. " BRANCH"
		dBranch.TextColor3 = Tree.BranchColors[node.branch]
		dDesc.Text = node.desc
		dLevel.Text = ("Level %d / %d"):format(level, node.maxLevel)

		if #missing > 0 then
			local names = {}
			for _, id in ipairs(missing) do
				table.insert(names, Tree.ById[id].name)
			end
			dReq.Text = "🔒 Requires: " .. table.concat(names, ", ")
			dReq.TextColor3 = COLORS.bad
			dReq.Visible = true
		else
			dReq.Visible = false
		end

		if maxed then
			dCost.Text = "★ MAXED"
			dCost.TextColor3 = COLORS.maxed
			buyButton.Text = "MAXED"
			buyButton.BackgroundColor3 = Color3.fromRGB(90, 80, 50)
		else
			local canAfford = energy >= cost
			dCost.Text = "Cost: ⚡ " .. Tree.Format(cost)
			dCost.TextColor3 = if canAfford then COLORS.good else COLORS.bad
			if #missing > 0 then
				buyButton.Text = "LOCKED"
				buyButton.BackgroundColor3 = COLORS.locked
			elseif canAfford then
				buyButton.Text = "BUY"
				buyButton.BackgroundColor3 = COLORS.affordable
			else
				buyButton.Text = "NEED ⚡ " .. Tree.Format(cost - energy)
				buyButton.BackgroundColor3 = COLORS.available
			end
		end
	end

	-- Stats + ascension
	dStats.Text = table.concat({
		"<b>YOUR STATS</b>",
		("Per click: <font color='#ffffff'>%s</font>"):format(Tree.Format(stats.ClickValue)),
		("Per second: <font color='#ffffff'>%s</font>"):format(Tree.Format(stats.PassiveValue)),
		("Crit: <font color='#ffffff'>%d%% for x%s</font>"):format(math.floor(stats.CritChance * 100 + 0.5), Tree.Format(stats.CritMult)),
		("Orbs: <font color='#ffffff'>%s/min, worth %s</font>"):format(Tree.Format(stats.OrbRate), Tree.Format(stats.OrbReward)),
		("Speed / Jump: <font color='#ffffff'>%d / %d</font>"):format(math.floor(stats.WalkSpeed), math.floor(stats.JumpPower)),
		("Shards: <font color='#ffffff'>%d (+%d%% income)</font>"):format(state.shards, math.floor(state.shards * Tree.SHARD_BONUS * 100 + 0.5)),
	}, "\n")

	local gain = Tree.ShardsForRun(state.runEarned)
	if gain > 0 then
		ascendButton.Text = ("🌌 ASCEND  (+%d Shards)"):format(gain)
		ascendButton.BackgroundColor3 = Color3.fromRGB(130, 70, 200)
		dAscend.Text = "Resets your Energy and tree, but Shards boost all income forever."
	else
		ascendButton.Text = "🌌 ASCEND (locked)"
		ascendButton.BackgroundColor3 = COLORS.locked
		dAscend.Text = ("Earn %s Energy in one run to Ascend. (%s so far)"):format(
			Tree.Format(Tree.ASCEND_MIN),
			Tree.Format(math.floor(state.runEarned))
		)
	end
end

---------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------
local function flashStatus(text: string, color: Color3)
	dStatus.Text = text
	dStatus.TextColor3 = color
	task.delay(2, function()
		if dStatus.Text == text then
			dStatus.Text = ""
		end
	end)
end

local purchasing = false
buyButton.Activated:Connect(function()
	if purchasing or not selectedId then
		return
	end
	purchasing = true
	local id = selectedId
	local ok, result, reason = pcall(PurchaseRF.InvokeServer, PurchaseRF, id)
	purchasing = false
	if ok and result then
		flashStatus("Purchased!", COLORS.good)
		local ui = nodeUIs[id]
		if ui then
			local s = ui.button.Size
			ui.button.Size = UDim2.fromOffset(s.X.Offset + 18, s.Y.Offset + 18)
			TweenService:Create(ui.button, TweenInfo.new(0.25, Enum.EasingStyle.Back), { Size = s }):Play()
		end
	else
		flashStatus(if ok then tostring(reason or "Can't buy that") else "Network error", COLORS.bad)
	end
end)

local confirmAscend = false
ascendButton.Activated:Connect(function()
	if Tree.ShardsForRun(state.runEarned) <= 0 then
		flashStatus("Not enough Energy earned this run to Ascend.", COLORS.bad)
		return
	end
	if not confirmAscend then
		confirmAscend = true
		ascendButton.Text = "Click again to confirm!"
		task.delay(3, function()
			confirmAscend = false
			refresh()
		end)
		return
	end
	confirmAscend = false
	local ok, result, info = pcall(AscendRF.InvokeServer, AscendRF)
	if ok and result then
		selectedId = "spark"
		flashStatus(("Ascended! +%d Shards"):format(info), COLORS.good)
	else
		flashStatus(if ok then tostring(info) else "Network error", COLORS.bad)
	end
end)

local function setPanelOpen(open: boolean)
	panel.Visible = open
	openButton.Visible = not open
	if open then
		recenterCanvas()
	end
	refresh()
end

openButton.Activated:Connect(function()
	setPanelOpen(true)
end)
closeButton.Activated:Connect(function()
	setPanelOpen(false)
end)
UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.KeyCode == Enum.KeyCode.T then
		setPanelOpen(not panel.Visible)
	end
end)

---------------------------------------------------------------------------
-- Floating "+energy" numbers
---------------------------------------------------------------------------
local function popText(text: string, color: Color3, worldPos: Vector3)
	local attachment = new("Attachment", { Position = worldPos, Parent = workspace.Terrain })
	local billboard = new("BillboardGui", {
		Size = UDim2.fromOffset(160, 50),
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

local crystal = workspace:WaitForChild("EnergyCrystal", 10) :: BasePart?
local crystalBaseSize = crystal and crystal.Size
local rng = Random.new()

GainFxRE.OnClientEvent:Connect(function(amount: number, crit: boolean, position: Vector3?)
	-- Optimistically bump the displayed energy so clicks feel instant
	state.energy += amount
	state.runEarned += amount
	refresh()

	if position then
		popText("+" .. Tree.Format(amount), Color3.fromRGB(255, 215, 80), position)
	elseif crystal then
		local offset = Vector3.new(rng:NextNumber(-3, 3), rng:NextNumber(2, 5), rng:NextNumber(-3, 3))
		local text = if crit then "CRIT! +" .. Tree.Format(amount) else "+" .. Tree.Format(amount)
		local color = if crit then Color3.fromRGB(255, 90, 90) else Color3.fromRGB(120, 220, 255)
		popText(text, color, crystal.Position + offset)

		-- little squash on the crystal (local only)
		crystal.Size = crystalBaseSize * 0.85
		TweenService:Create(crystal, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Size = crystalBaseSize }):Play()
	end
end)

-- Hide other players' orbs so everyone sees only their own
local orbFolder = workspace:WaitForChild("TreeOrbs")
local function onOrb(orb: Instance)
	if orb:IsA("BasePart") and orb:GetAttribute("Owner") ~= player.UserId then
		orb.LocalTransparencyModifier = 1
	end
end
orbFolder.ChildAdded:Connect(onOrb)
for _, orb in ipairs(orbFolder:GetChildren()) do
	onOrb(orb)
end

---------------------------------------------------------------------------
-- State sync
---------------------------------------------------------------------------
local function applyState(newState)
	if type(newState) ~= "table" then
		return
	end
	state.levels = newState.levels or {}
	state.shards = newState.shards or 0
	state.runEarned = newState.runEarned or 0
	state.energy = newState.energy or 0
	refresh()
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

recenterCanvas()
refresh()
