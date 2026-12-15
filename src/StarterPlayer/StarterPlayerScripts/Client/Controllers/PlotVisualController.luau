--!strict
-- 3D Plot slot visual controller with strict 70-stud LOD image unloading (prevents Mobile Error 292).
-- Attaches one reusable 2:3 SurfaceGui + zero-texture mutation ParticleEmitter per tagged PlotSlot,
-- keeps the owner's CollectPad billboard live in Portuguese, and plays crisp one-shot collect bursts.

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))
local MutationsConfig = require(Shared:WaitForChild("Config"):WaitForChild("MutationsConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local CardRenderer = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("CardRenderer"))
local UIHelpers = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIHelpers"))

type MutationId = Types.MutationId

type SlotVisual = {
	slotPart: BasePart,
	displayPart: BasePart,
	surfaceGui: SurfaceGui,
	widget: CardRenderer.CardWidget,
	emptyLabel: TextLabel,
	emitter: ParticleEmitter,
	trove: any,
	isCulled: boolean,
	hasCard: boolean,
	mutationId: MutationId,
}

local COLORS = {
	midnight = Color3.fromRGB(32, 24, 72), -- rich royal-violet card holder backing
	padIdle = Color3.fromRGB(238, 236, 252), -- bright pearl-lavender CollectPad idle surface
	collectFlash = Color3.fromRGB(255, 224, 128), -- bright sunny gold pad flash on collect
	softGold = Color3.fromRGB(255, 211, 108), -- #FFD36C active CollectPad reward highlight
	mutedLight = Color3.fromRGB(220, 224, 232),
	borderIdle = Color3.fromRGB(110, 118, 136),
	textPrimary = Color3.fromRGB(255, 255, 255),
}

local BILLBOARD_BASE_SIZE = UDim2.fromScale(6.4, 1.55) -- 2.03: studs, scales with distance
local BILLBOARD_PULSE_SIZE = UDim2.fromScale(7.1, 1.72)
local BURST_DEBOUNCE_SEC = 0.35

local PARTICLE_PRESETS: { [string]: { rate: number, minSpd: number, maxSpd: number, minLife: number, maxLife: number, size: number } } = {
	sparkle = { rate = 5, minSpd = 0.8, maxSpd = 1.8, minLife = 0.6, maxLife = 1.1, size = 0.18 },
	rainbow = { rate = 8, minSpd = 1.0, maxSpd = 2.2, minLife = 0.7, maxLife = 1.3, size = 0.24 },
	gold_glint = { rate = 9, minSpd = 1.1, maxSpd = 2.4, minLife = 0.7, maxLife = 1.3, size = 0.26 },
	neon_pulse = { rate = 10, minSpd = 1.2, maxSpd = 2.8, minLife = 0.6, maxLife = 1.2, size = 0.28 },
	diamond_frost = { rate = 11, minSpd = 1.3, maxSpd = 2.9, minLife = 0.75, maxLife = 1.35, size = 0.30 },
	prism_shards = { rate = 13, minSpd = 1.6, maxSpd = 3.2, minLife = 0.8, maxLife = 1.4, size = 0.32 },
	galaxy_stars = { rate = 15, minSpd = 1.5, maxSpd = 3.4, minLife = 0.9, maxLife = 1.6, size = 0.36 },
	ethereal_aura = { rate = 16, minSpd = 1.8, maxSpd = 3.6, minLife = 0.9, maxLife = 1.6, size = 0.38 },
	blood_eclipse = { rate = 18, minSpd = 1.9, maxSpd = 3.9, minLife = 0.85, maxLife = 1.5, size = 0.40 },
	celestial_halo = { rate = 20, minSpd = 2.0, maxSpd = 4.2, minLife = 1.0, maxLife = 1.8, size = 0.42 },
	glitch_matrix = { rate = 22, minSpd = 2.4, maxSpd = 4.8, minLife = 0.55, maxLife = 1.1, size = 0.38 },
}

local PlotVisualController = {}

local _rootTrove: any = nil
local _net: any = nil
local _state: any = nil
local _slots: { [BasePart]: SlotVisual } = {}
local _slotWatchers: { [BasePart]: any } = {}
local _cullAccum = 0
local _lastUncollected = 0
local _lastBurstAt = 0

local function findOwnCollectPad(): BasePart?
	local plr = Players.LocalPlayer
	if not plr then
		return nil
	end
	local plots = workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	for _, plot in plots:GetChildren() do
		if plot:GetAttribute("OwnerUserId") == plr.UserId then
			local pad = plot:FindFirstChild("CollectPad")
			if pad and pad:IsA("BasePart") then
				return pad
			end
			break
		end
	end
	return nil
end

local function ensureCollectBurstEmitter(pad: BasePart): ParticleEmitter
	local existing = pad:FindFirstChild("CollectBurst")
	if existing and existing:IsA("ParticleEmitter") then
		return existing
	end
	local burst = Instance.new("ParticleEmitter")
	burst.Name = "CollectBurst"
	burst.Enabled = false
	burst.Rate = 0
	burst.Texture = ""
	burst.Color = ColorSequence.new(COLORS.softGold, COLORS.textPrimary)
	burst.LightEmission = 0.8
	burst.Speed = NumberRange.new(3.5, 7.5)
	burst.Lifetime = NumberRange.new(0.35, 0.68)
	burst.SpreadAngle = Vector2.new(55, 55)
	burst.Drag = 3
	burst.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.26),
		NumberSequenceKeypoint.new(0.55, 0.15),
		NumberSequenceKeypoint.new(1, 0),
	})
	burst.Parent = pad
	return burst
end

local function playCollectBurst(): ()
	local now = os.clock()
	if now - _lastBurstAt < BURST_DEBOUNCE_SEC then
		return
	end
	local pad = findOwnCollectPad()
	if not pad then
		return
	end
	_lastBurstAt = now

	-- Crisp one-shot gold sparkle burst (no continuous particle noise)
	local emitter = ensureCollectBurstEmitter(pad)
	emitter:Emit(18)

	-- Brief warm pad surface pulse
	pad.Color = COLORS.collectFlash
	TweenService:Create(
		pad,
		TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Color = COLORS.padIdle }
	):Play()

	-- Brief warm light swell back to calm idle glow
	local warmLight = pad:FindFirstChild("CollectWarmLight")
	if warmLight and warmLight:IsA("PointLight") then
		warmLight.Brightness = 2.4
		warmLight.Range = 23
		TweenService:Create(
			warmLight,
			TweenInfo.new(0.42, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Brightness = 0.65, Range = 16 }
		):Play()
	end

	-- Brief billboard pop & gold stroke flash
	local bbg = pad:FindFirstChild("CollectBillboard")
	if bbg and bbg:IsA("BillboardGui") then
		bbg.Size = BILLBOARD_PULSE_SIZE
		TweenService:Create(
			bbg,
			TweenInfo.new(0.36, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Size = BILLBOARD_BASE_SIZE }
		):Play()

		local pill = bbg:FindFirstChild("CollectLabel") or bbg:FindFirstChildOfClass("TextLabel")
		local stroke = if pill then (pill:FindFirstChild("CollectStroke") or pill:FindFirstChildOfClass("UIStroke")) else nil
		if stroke and stroke:IsA("UIStroke") then
			stroke.Color = COLORS.softGold
			stroke.Transparency = 0
			TweenService:Create(
				stroke,
				TweenInfo.new(0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
				{ Color = COLORS.borderIdle, Transparency = 0.3 }
			):Play()
		end
	end
end

local function updateOwnCollectBillboard(): ()
	if not _state then
		return
	end
	local _, uncollected = _state.getInterpolatedCash()
	local justCollected = (_lastUncollected >= 1) and (uncollected < 1)
	_lastUncollected = uncollected

	local pad = findOwnCollectPad()
	if not pad then
		return
	end

	local hasCash = uncollected >= 1
	local bbg = pad:FindFirstChild("CollectBillboard")
	local pill = if bbg then (bbg:FindFirstChild("CollectLabel") or bbg:FindFirstChildOfClass("TextLabel")) else nil
	if pill and pill:IsA("TextLabel") then
		if hasCash then
			pill.Text = "Coletar " .. UIHelpers.formatCash(uncollected)
			pill.TextColor3 = COLORS.softGold
		else
			pill.Text = "Coletar"
			pill.TextColor3 = COLORS.mutedLight
		end

		local stroke = pill:FindFirstChild("CollectStroke") or pill:FindFirstChildOfClass("UIStroke")
		if stroke and stroke:IsA("UIStroke") and (os.clock() - _lastBurstAt >= 0.4) then
			stroke.Color = if hasCash then COLORS.softGold else COLORS.borderIdle
			stroke.Transparency = if hasCash then 0.08 else 0.3
		end
	end

	local warmLight = pad:FindFirstChild("CollectWarmLight")
	if warmLight and warmLight:IsA("PointLight") and (os.clock() - _lastBurstAt >= 0.45) then
		warmLight.Brightness = if hasCash then 1.15 else 0.65
	end

	if justCollected then
		playCollectBurst()
	end
end

local function onBrokenAsset(defId: number, assetId: string): ()
	if _state and _state.recordBrokenAsset(defId, assetId) and _net then
		_net.sendIntent(Remotes.IntentTypes.ReportBrokenAsset, { defId = defId, assetId = assetId })
	end
end

local function configureMutationParticles(emitter: ParticleEmitter, mutId: MutationId): ()
	local mut = MutationsConfig.get(mutId)
	local preset = if mut then PARTICLE_PRESETS[mut.particlePreset] else nil
	if not mut or not preset or mut.id == "None" then
		emitter.Enabled = false
		return
	end
	emitter.Color = UIHelpers.makeColorSequence(mut.gradientStops)
	emitter.LightEmission = 0.85
	emitter.Texture = "" -- Zero extra textures; default Roblox soft particle
	emitter.Rate = preset.rate
	emitter.Speed = NumberRange.new(preset.minSpd, preset.maxSpd)
	emitter.Lifetime = NumberRange.new(preset.minLife, preset.maxLife)
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, preset.size),
		NumberSequenceKeypoint.new(1, 0),
	})
end

local function refreshSlotVisual(sv: SlotVisual): ()
	local rawDefId = sv.slotPart:GetAttribute("CardDefId")
	local defId = if type(rawDefId) == "number" and rawDefId > 0 then math.floor(rawDefId) else nil
	local rawMut = sv.slotPart:GetAttribute("MutationId")
	local mutId: MutationId = if type(rawMut) == "string" and MutationsConfig.isValid(rawMut)
		then (rawMut :: any) :: MutationId
		else "None"
	local rawRate = sv.slotPart:GetAttribute("CashPerSec")
	local cashRate = if type(rawRate) == "number" then rawRate else nil

	sv.mutationId = mutId
	if not defId then
		sv.hasCard = false
		CardRenderer.clearWidget(sv.widget)
		sv.emptyLabel.Visible = true
		sv.emitter.Enabled = false
		return
	end

	sv.hasCard = true
	sv.emptyLabel.Visible = false
	CardRenderer.renderCard(sv.widget, nil, {
		defId = defId,
		mutationId = mutId,
		cashPerSec = cashRate,
		hideImage = sv.isCulled,
	})
	configureMutationParticles(sv.emitter, mutId)
	sv.emitter.Enabled = (not sv.isCulled) and (mutId ~= "None")
end

local function attachDisplay(inst: BasePart, displayPart: BasePart): ()
	local trove = Trove.new()
	local gui = Instance.new("SurfaceGui")
	gui.Name = "PhotocardSurfaceGui"
	gui.Face = Enum.NormalId.Back -- Faces +Z toward Plot Spawn/CollectPad
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(540, 810) -- High-DPI exact 2:3 vertical photocard stage lightbox
	gui.LightInfluence = 0
	gui.Brightness = 1.08
	gui.MaxDistance = GameConfig.CULL_DISTANCE_STUDS + 10
	gui.ResetOnSpawn = false
	gui.Adornee = displayPart
	gui.Parent = displayPart
	trove:Add(gui)

	local container = Instance.new("Frame")
	container.Name = "CardHolder"
	container.Size = UDim2.fromScale(1, 1)
	container.BackgroundColor3 = COLORS.midnight
	container.BorderSizePixel = 0
	container.Parent = gui
	UIHelpers.addPadding(container, 10, 10, 10, 10)
	UIHelpers.addStroke(container, COLORS.borderIdle, 3, 0.25)

	local slotIndexAttr = inst:GetAttribute("SlotIndex")
	local emptyLabel = UIHelpers.createLabel(
		container,
		string.format("PALCO %02d\n\nSLOT VAZIO\n[E] Equipar", if type(slotIndexAttr) == "number" then slotIndexAttr else 0),
		UDim2.fromScale(1, 1),
		34,
		"display",
		COLORS.mutedLight
	)
	emptyLabel.Font = Enum.Font.FredokaOne
	emptyLabel.TextXAlignment = Enum.TextXAlignment.Center
	emptyLabel.TextYAlignment = Enum.TextYAlignment.Center
	emptyLabel.TextWrapped = true

	local widget = CardRenderer.createCardWidget(container, {
		interactive = false,
		compact = false,
		stage = true,
		onBrokenAsset = onBrokenAsset,
	})
	widget.root.AnchorPoint = Vector2.new(0.5, 0.5)
	widget.root.Position = UDim2.fromScale(0.5, 0.5)
	widget.root.Visible = false

	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "MutationVfx"
	emitter.Enabled = false
	emitter.SpreadAngle = Vector2.new(45, 45)
	emitter.Parent = displayPart
	trove:Add(emitter)

	local sv: SlotVisual = {
		slotPart = inst,
		displayPart = displayPart,
		surfaceGui = gui,
		widget = widget,
		emptyLabel = emptyLabel,
		emitter = emitter,
		trove = trove,
		isCulled = false,
		hasCard = false,
		mutationId = "None",
	}
	_slots[inst] = sv

	for _, attr in { "CardDefId", "MutationId", "CardUid", "CashPerSec" } do
		trove:Connect(inst:GetAttributeChangedSignal(attr), function()
			refreshSlotVisual(sv)
		end)
	end
	refreshSlotVisual(sv)
end

local function clearDisplay(inst: BasePart): ()
	local sv = _slots[inst]
	if not sv then
		return
	end
	CardRenderer.clearWidget(sv.widget)
	sv.trove:Clean()
	_slots[inst] = nil
end

local function attachSlot(inst: Instance): ()
	if not inst:IsA("BasePart") or _slotWatchers[inst] then
		return
	end

	-- With streaming, the tagged pedestal can replicate before its vertical display.
	-- Keep the render target on DisplayFrame even if it streams out and back in.
	local watcher = Trove.new()
	_slotWatchers[inst] = watcher
	local function onDisplayAdded(child: Instance): ()
		if child.Name == "DisplayFrame" and child:IsA("BasePart") and not _slots[inst] then
			attachDisplay(inst, child)
		end
	end
	watcher:Connect(inst.ChildAdded, onDisplayAdded)
	watcher:Connect(inst.ChildRemoved, function(child: Instance)
		local current = _slots[inst]
		if current and current.displayPart == child then
			clearDisplay(inst)
		end
	end)
	local display = inst:FindFirstChild("DisplayFrame")
	if display then
		onDisplayAdded(display)
	end
end

local function detachSlot(inst: Instance): ()
	if not inst:IsA("BasePart") then
		return
	end
	local watcher = _slotWatchers[inst]
	if watcher then
		watcher:Clean()
		_slotWatchers[inst] = nil
	end
	clearDisplay(inst)
end

local function getViewerOrigin(): Vector3?
	local char = Players.LocalPlayer and Players.LocalPlayer.Character
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		return root.Position
	end
	local cam = workspace.CurrentCamera
	return if cam then cam.CFrame.Position else nil
end

local function updateLodCulling(): ()
	local origin = getViewerOrigin()
	if not origin then
		return
	end
	local cullDist = GameConfig.CULL_DISTANCE_STUDS
	for _, sv in _slots do
		if sv.displayPart.Parent then
			local shouldCull = (sv.displayPart.Position - origin).Magnitude > cullDist
			if shouldCull ~= sv.isCulled then
				sv.isCulled = shouldCull
				if shouldCull then
					sv.surfaceGui.Enabled = false
					CardRenderer.unloadImage(sv.widget)
					sv.emitter.Enabled = false
				else
					sv.surfaceGui.Enabled = true
					if sv.hasCard then
						CardRenderer.restoreImage(sv.widget)
						sv.emitter.Enabled = sv.mutationId ~= "None"
					end
				end
			end
		end
	end
end

function PlotVisualController.init(netController: any, stateController: any): ()
	_net = netController
	_state = stateController
	_rootTrove = Trove.new()
	_lastUncollected = 0
	_lastBurstAt = 0

	for _, inst in CollectionService:GetTagged("PlotSlot") do
		attachSlot(inst)
	end
	_rootTrove:Connect(CollectionService:GetInstanceAddedSignal("PlotSlot"), attachSlot)
	_rootTrove:Connect(CollectionService:GetInstanceRemovedSignal("PlotSlot"), detachSlot)

	if _net and _net.onVfx then
		_rootTrove:Add(_net.onVfx(Remotes.VfxEventTypes.CashCollected, function()
			playCollectBurst()
			updateOwnCollectBillboard()
		end))
	end

	if _state and _state.subscribe then
		_rootTrove:Add(_state.subscribe("economy", function()
			updateOwnCollectBillboard()
		end))
	end

	_rootTrove:Connect(RunService.Heartbeat, function(dt: number)
		_cullAccum += dt
		if _cullAccum >= 0.25 then
			_cullAccum = 0
			updateLodCulling()
			updateOwnCollectBillboard()
		end
	end)
end

function PlotVisualController.destroy(): ()
	if _rootTrove then
		_rootTrove:Clean()
		_rootTrove = nil
	end
	_lastUncollected = 0
	_lastBurstAt = 0
	for inst in table.clone(_slotWatchers) do
		detachSlot(inst)
	end
end

return PlotVisualController
