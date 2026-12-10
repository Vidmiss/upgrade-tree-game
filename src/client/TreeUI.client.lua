-- TreeUI (LocalScript in StarterPlayer > StarterPlayerScripts)
-- HUD, plus the client side of the 3D upgrade tree: colours each panel for
-- this player's progress and turns clicks/taps/F into purchase requests.
-- The server builds the panels and validates every purchase.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local ContextActionService = game:GetService("ContextActionService")
local RunService = game:GetService("RunService")

local player = Players.LocalPlayer
local Tree = require(ReplicatedStorage:WaitForChild("UpgradeTree"))
local remotes = ReplicatedStorage:WaitForChild("TreeRemotes")
local PurchaseRF = remotes:WaitForChild("Purchase") :: RemoteFunction
local GetStateRF = remotes:WaitForChild("GetState") :: RemoteFunction
local StateUpdateRE = remotes:WaitForChild("StateUpdate") :: RemoteEvent
local GainFxRE = remotes:WaitForChild("GainFx") :: RemoteEvent

local state = { levels = {}, shards = 0, runEarned = 0, energy = 0 }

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

-- How a panel looks in each state. `neon` makes the rim glow.
local LOOK = {
	locked = { panel = Color3.fromRGB(34, 36, 48), rim = Color3.fromRGB(60, 62, 78), neon = false, text = Color3.fromRGB(120, 124, 145) },
	available = { panel = Color3.fromRGB(26, 34, 76), rim = Color3.fromRGB(70, 110, 255), neon = true, text = Color3.new(1, 1, 1) },
	affordable = { panel = Color3.fromRGB(18, 66, 42), rim = Color3.fromRGB(70, 240, 130), neon = true, text = Color3.new(1, 1, 1) },
	maxed = { panel = Color3.fromRGB(78, 58, 14), rim = Color3.fromRGB(255, 200, 60), neon = true, text = Color3.fromRGB(255, 232, 160) },
}
local BEAM_OFF = Color3.fromRGB(55, 58, 75)
local BEAM_READY = Color3.fromRGB(70, 110, 255)
local BEAM_ON = Color3.fromRGB(255, 200, 60)

---------------------------------------------------------------------------
-- HUD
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
type PanelUI = { part: BasePart, name: TextLabel, level: TextLabel, cost: TextLabel }
local panels: { [string]: PanelUI } = {}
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
		Face = Enum.NormalId.Top,
		SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = 50,
		LightInfluence = 0,
		Adornee = part,
		Parent = part,
	})
	new("Frame", { -- branch colour stripe
		Size = UDim2.new(1, 0, 0, 14),
		BackgroundColor3 = Tree.BranchColors[node.branch],
		BorderSizePixel = 0,
		Parent = sg,
	})
	local name = label({
		Position = UDim2.new(0, 20, 0, 26),
		Size = UDim2.new(1, -40, 0.42, 0),
		Font = Enum.Font.GothamBlack,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Center,
		Text = node.icon .. " " .. node.name,
		Parent = sg,
	})
	local level = label({
		Position = UDim2.new(0, 24, 0.62, 0),
		Size = UDim2.new(0.4, -24, 0.3, 0),
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		Text = "",
		Parent = sg,
	})
	local cost = label({
		Position = UDim2.new(0.4, 0, 0.62, 0),
		Size = UDim2.new(0.6, -24, 0.3, 0),
		Font = Enum.Font.GothamBold,
		TextScaled = true,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "",
		Parent = sg,
	})
	return { part = part, name = name, level = level, cost = cost }
end

local function register(inst: Instance)
	if not inst:IsA("BasePart") then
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

local function nodeState(node, levels, energy: number): string
	local level = levels[node.id] or 0
	if level >= node.maxLevel then
		return "maxed"
	elseif #Tree.MissingRequirements(node, levels) > 0 then
		return "locked"
	elseif energy >= Tree.GetCost(node, level) then
		return "affordable"
	end
	return "available"
end

local function refreshWorld()
	local levels, energy = state.levels, state.energy
	local now = os.clock()
	for id, ui in pairs(panels) do
		local node = Tree.ById[id]
		local level = levels[id] or 0
		local st = nodeState(node, levels, energy)
		local look = LOOK[st]
		local rim = ui.part:FindFirstChild("Rim") :: BasePart?

		ui.part.Color = look.panel
		if rim then
			rim.Color = if (flashUntil[id] or 0) > now then Color3.new(1, 1, 1) else look.rim
			rim.Material = if look.neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
		ui.name.TextColor3 = look.text
		ui.level.Text = level .. "/" .. node.maxLevel
		ui.level.TextColor3 = look.text
		if st == "maxed" then
			ui.cost.Text = "★ MAXED"
			ui.cost.TextColor3 = look.text
		elseif st == "locked" then
			ui.cost.Text = "🔒 LOCKED"
			ui.cost.TextColor3 = look.text
		else
			ui.cost.Text = "⚡ " .. Tree.Format(Tree.GetCost(node, level))
			ui.cost.TextColor3 = if st == "affordable" then COLORS.good else COLORS.bad
		end
	end
	for beam in pairs(beams) do
		local fromOwned = (levels[beam:GetAttribute("BeamFrom")] or 0) > 0
		local toOwned = (levels[beam:GetAttribute("BeamTo")] or 0) > 0
		beam.Color = if fromOwned and toOwned then BEAM_ON elseif fromOwned then BEAM_READY else BEAM_OFF
		beam.Material = if fromOwned then Enum.Material.Neon else Enum.Material.SmoothPlastic
	end
end

refresh = function()
	local stats = Tree.ComputeStats(state.levels, state.shards)
	energyLabel.Text = "⚡ " .. Tree.Format(math.floor(state.energy))
	rateLabel.Text = ("%s / click   •   %s / sec   •   x%s income"):format(
		Tree.Format(stats.ClickValue),
		Tree.Format(stats.PassiveValue),
		string.format("%.2f", stats.TotalMult)
	)
	refreshWorld()
end

---------------------------------------------------------------------------
-- Buying: click/tap a panel, hold to repeat, F (or the MAX button) buys max
---------------------------------------------------------------------------
local HOLD_DELAY = 0.35 -- seconds before a held click starts repeating
local REPEAT_INTERVAL = 0.08
local TAP_SLOP = 15 -- pixels a finger may move before a touch counts as a camera drag

local function panelHit(origin: Vector3, direction: Vector3): string?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = if player.Character then { player.Character } else {}
	-- Not filtered to panels only: the crystal or a wall in front must block the click.
	local hit = workspace:Raycast(origin, direction, params)
	return hit and hit.Instance:GetAttribute("NodeId")
end

local function panelAtScreen(pos: Vector2, isViewport: boolean): string?
	local camera = workspace.CurrentCamera
	local ray = if isViewport then camera:ViewportPointToRay(pos.X, pos.Y) else camera:ScreenPointToRay(pos.X, pos.Y)
	return panelHit(ray.Origin, ray.Direction * 500)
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

local function touchPos(input: InputObject): Vector2
	return Vector2.new(input.Position.X, input.Position.Y)
end

UserInputService.InputBegan:Connect(function(input, processed)
	if processed then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		local id = panelUnderMouse()
		if id then
			buy(id, false, false)
			startRepeat(panelUnderMouse)
		end
	elseif input.UserInputType == Enum.UserInputType.Touch and not activeTouch then
		local id = panelAtScreen(touchPos(input), false)
		if id then
			-- Don't buy yet: this might be the start of a camera drag.
			activeTouch = input
			touchStart = touchPos(input)
			touchStartTime = os.clock()
			touchMoved = false
			lastTouchedId = id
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
RunService.RenderStepped:Connect(function()
	local id = maxTarget()
	local part = id and panels[id] and panels[id].part
	if highlight.Adornee ~= part then
		highlight.Adornee = part
		highlight.Parent = part
	end
end)

---------------------------------------------------------------------------
-- Crystal / orb gain effects
---------------------------------------------------------------------------
local crystal = workspace:WaitForChild("EnergyCrystal", 10) :: BasePart?
local crystalBaseSize = crystal and crystal.Size
local rng = Random.new()

GainFxRE.OnClientEvent:Connect(function(amount: number, crit: boolean, position: Vector3?)
	-- Optimistically bump the displayed energy so clicks feel instant
	state.energy += amount
	state.runEarned += amount
	refresh()

	if position then
		popText("+" .. Tree.Format(amount), COLORS.gold, position)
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

refresh()
