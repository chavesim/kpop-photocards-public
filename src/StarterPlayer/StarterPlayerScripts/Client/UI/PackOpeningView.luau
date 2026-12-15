--!strict
-- Studio-grade K-pop Foil Booster Pack Opening view for Kpop Cards.
-- Choreography:
--   1. Metallic foil booster pack enters with pack branding, crimped top/bottom seals, and animated sheen.
--   2. Pack charges & shakes as the tear-line glows toward the pulled card's rarity color.
--   3. Top foil seal physically rips off & flies away with a razor light slash and diamond spark burst.
--   4. Luxury card back slides UP out of the open pack pouch while the torn pouch drops away.
--   5. Crisp 2-stage horizontal 3D flip reveals the ALREADY-PRELOADED photocard image (never blurred,
--      zero random teaser images) with NEW! badge and clean controls.
-- Trio candidate "Revelação de Palco":
--   - Velvet stage curtains part while the card leaves the pack; a soft finish-tinted spotlight replaces
--     the rotating rays; the flip ("giro") and the glow are short and low-amplitude.
--   - Accessible skip: visible 44px "Pular" button (gamepad-selectable, Space/Enter/B) plus tap anywhere;
--     skipping jumps straight to the final card. Reduced Motion shows the card with no curtain/flip/sparks.
--   - Photo stays whole (Fit, no moving wash over the face). Rarity seal and finish seal are separate chips
--     under the card: Base, Holo prismático (A001 preserved) and Angelical (ivory/gold editorial).
-- 2.03-preview "Backstage Live":
--   - Graphite LED stage panels with an electric-blue edge replace the plum velvet.
--   - "Subida de palco": the full photo is mounted at final size and the plain card back rises like a
--     stage shutter (no horizontal squeeze of the photo). Bloom and sparks render BEHIND the card.
--   - Rarity seal (squared plate + rarity pips) and finish seal (pill) carry "RARIDADE"/"ACABAMENTO"
--     kickers so they never read alike. "Ver no álbum" is offered on every reveal and focuses that card.

local ContentProvider = game:GetService("ContentProvider")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest"))
local MutationsConfig = require(Shared:WaitForChild("Config"):WaitForChild("MutationsConfig"))
local PacksConfig = require(Shared:WaitForChild("Config"):WaitForChild("PacksConfig"))
local RaritiesConfig = require(Shared:WaitForChild("Config"):WaitForChild("RaritiesConfig"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local EconomyRules = require(Shared:WaitForChild("Rules"):WaitForChild("EconomyRules"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local CardRenderer = require(script.Parent:WaitForChild("CardRenderer"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

type CardInstance = Types.CardInstance
type MutationId = Types.MutationId

export type RevealAction = "album" | "stage"

export type PackOpeningHooks = {
	onVisibilityChanged: ((isOpen: boolean, action: RevealAction?) -> ())?,
	onFirstCardRevealed: ((defId: number, uid: string) -> ())?,
	onViewInAlbum: ((defId: number, uid: string) -> ())?,
}

type RevealEntry = {
	card: CardInstance?,
	defId: number,
	mutationId: MutationId,
	isNew: boolean,
}

type BuiltCard = {
	root: Frame,
	back: Frame,
	front: Frame,
	widget: CardRenderer.CardWidget,
	glow: Frame,
	rarLbl: TextLabel,
	mutLbl: TextLabel?,
	newBadge: TextLabel?,
	caption: Frame,
	wings: Frame?,
	rarityColor: Color3,
	rarityRank: number,
}

local PACK_W = 246
local PACK_H = 362
local SEAL_H = 54
local CARD_W = 232
local CARD_H = 348 -- Exact 2:3 photocard aspect ratio
local CURTAIN_CLOSED_W = 0.505
local CURTAIN_OPEN_W = 0.06
local CAPTION_RESERVE = 58 -- room under a single card for the two-line rarity/finish seals

local PackOpeningView = {}

local _trove: any = nil
local _net: any = nil
local _state: any = nil
local _audio: any = nil
local _hooks: PackOpeningHooks? = nil
local _gui: ScreenGui? = nil
local _backdrop: Frame? = nil
local _stage: Frame? = nil
local _stageScale: UIScale? = nil
local _controlsBar: Frame? = nil
local _againBtn: TextButton? = nil
local _autoOpenBtn: TextButton? = nil
local _closeBtn: TextButton? = nil
local _albumBtn: TextButton? = nil
local _holoFxBtn: TextButton? = nil
local _hintLabel: TextLabel? = nil
local _tipLabel: TextLabel? = nil
local _skipBtn: TextButton? = nil
local _curtainLeft: Frame? = nil
local _curtainRight: Frame? = nil

local _activeRevealGlows: { Frame } = {}
local _activeSheens: { UIGradient } = {}
local _activeRevealHasHolo = false
local _activeCardCount = 1
local rescaleStage: () -> ()

type HoloLayer = { front: Frame, film: Frame, foil: UIGradient, edge: UIStroke, x: number }
local _holoLayers: { HoloLayer } = {}
local _holoInput: Vector2? = nil
local _holoInputAt = -100
local _animTime = 0

local _autoOpen = false
local _firstPackPrompt = false
local _skipRequested = false
local _canDismiss = false
local _openToken = 0
local _isOpen = false
local _lastEarnedPackId: string? = nil
local _recentShownUids: { [string]: number } = {}
local _focusDefId: number? = nil
local _focusUid = ""
local _controlsGrid: UIGridLayout? = nil
local _controlsLimit: UISizeConstraint? = nil

local function onBrokenAsset(defId: number, assetId: string): ()
	if _state and _state.recordBrokenAsset(defId, assetId) and _net then
		_net.sendIntent(Remotes.IntentTypes.ReportBrokenAsset, { defId = defId, assetId = assetId })
	end
end

local function isAutoSkipEnabled(): boolean
	local snap = if _state then _state.getSnapshot() else nil
	return snap ~= nil
		and snap.settings ~= nil
		and snap.settings.autoSkip == true
		and snap.entitlements ~= nil
		and snap.entitlements.AutoSkip == true
end

local function tweenProp(
	obj: Instance,
	duration: number,
	goal: { [string]: any },
	style: Enum.EasingStyle?,
	dir: Enum.EasingDirection?
): Tween
	local t = TweenService:Create(
		obj,
		TweenInfo.new(duration, style or Enum.EasingStyle.Quad, dir or Enum.EasingDirection.Out),
		goal
	)
	t:Play()
	return t
end

local function waitOrSkip(seconds: number, token: number): ()
	local finish = os.clock() + seconds
	while os.clock() < finish do
		if _skipRequested or token ~= _openToken then
			return
		end
		task.wait()
	end
end

-- Instant (duration <= 0) assigns final values directly: used for Reduced Motion and "Pular".
local function animate(
	obj: Instance,
	duration: number,
	goal: { [string]: any },
	style: Enum.EasingStyle?,
	dir: Enum.EasingDirection?
): ()
	if duration <= 0 then
		-- A zero-length tween cancels any tween still running on these properties, then values snap.
		TweenService:Create(obj, TweenInfo.new(0), goal):Play()
		for prop, value in goal do
			(obj :: any)[prop] = value
		end
		return
	end
	tweenProp(obj, duration, goal, style, dir)
end

local function usesDirectionalFocus(): boolean
	local preferred = UserInputService.PreferredInput
	return preferred == Enum.PreferredInput.Gamepad or preferred == Enum.PreferredInput.MicroGamepad
end

local function setCurtainsOpen(open: boolean, duration: number): ()
	local width = if open then CURTAIN_OPEN_W else CURTAIN_CLOSED_W
	for _, curtain in { _curtainLeft :: any, _curtainRight :: any } do
		if curtain then
			curtain.Visible = true
			animate(curtain, duration, { Size = UDim2.fromScale(width, 1) }, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
		end
	end
end

local function hideCurtains(): ()
	for _, curtain in { _curtainLeft :: any, _curtainRight :: any } do
		if curtain then
			curtain.Visible = false
			curtain.Size = UDim2.fromScale(CURTAIN_CLOSED_W, 1)
		end
	end
end

local function clearStage(): ()
	table.clear(_activeRevealGlows)
	table.clear(_activeSheens)
	table.clear(_holoLayers)
	_holoInput = nil
	_activeRevealHasHolo = false
	_activeCardCount = 1
	local stage = _stage
	if not stage then
		return
	end
	for _, child in stage:GetChildren() do
		if child:IsA("GuiObject") then
			for _, desc in child:GetDescendants() do
				if desc:IsA("ImageLabel") then
					desc.Image = ""
				end
			end
			child:Destroy()
		end
	end
end

local function canClaimPack(packId: string?): (boolean, number?)
	if not packId or not _state then
		return false, nil
	end
	local snap = _state.getSnapshot()
	if not snap or (snap.killSwitches and (snap.killSwitches.MaintenanceMode or snap.killSwitches.FreezePackOpening)) then
		return false, nil
	end
	local remaining = _state.getRemainingPackCollections(packId)
	local ownedCount = 0
	for _ in snap.cards do
		ownedCount += 1
	end
	return remaining == 0 and ownedCount < (snap.inventoryCap or 100), remaining
end

-- 2.03-preview: equal cells; four actions wrap into two thumb-friendly rows on narrow screens.
local function layoutControls(): ()
	local controls = _controlsBar
	if not controls then
		return
	end
	local visibleCount = 0
	for _, b in { _againBtn :: any, _autoOpenBtn :: any, _albumBtn :: any, _closeBtn :: any } do
		if b and b.Visible then
			visibleCount += 1
		end
	end
	local width = if _backdrop and _backdrop.AbsoluteSize.X > 0 then _backdrop.AbsoluteSize.X else 960
	local twoRows = visibleCount >= 4 and width < 560
	local perRow = if twoRows then 2 else math.max(1, visibleCount)
	local height = if twoRows then 98 else 54
	if _controlsGrid then
		_controlsGrid.CellSize = UDim2.new(1 / perRow, -6, 0, 46)
	end
	controls.Size = UDim2.new(0.94, 0, 0, height)
	if _controlsLimit then
		_controlsLimit.MaxSize = Vector2.new(if visibleCount >= 4 and not twoRows then 560 else 470, height)
	end
	if _holoFxBtn then
		_holoFxBtn.Position = UDim2.new(0.5, 0, 1, -(12 + height + 8))
	end
end

local function refreshControls(): ()
	if _albumBtn then
		_albumBtn.Visible = true -- every reveal can jump to its card in the album
	end
	if _autoOpenBtn then
		_autoOpenBtn.Visible = not _firstPackPrompt
		_autoOpenBtn.Text = if _autoOpen then "Auto: ON" else "Auto: OFF"
		_autoOpenBtn.BackgroundColor3 = if _autoOpen
			then UIHelpers.rgbToColor3(UITheme.COLORS.success)
			else UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
		_autoOpenBtn.TextColor3 = if _autoOpen
			then Color3.fromRGB(14, 20, 18)
			else UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	end
	if _againBtn then
		local ok, remaining = canClaimPack(_lastEarnedPackId)
		if _lastEarnedPackId then
			_againBtn.Visible = not _firstPackPrompt
			_againBtn.Text = if remaining and remaining > 0 then string.format("Coletas: %d", remaining) else "Abrir outro"
			_againBtn.BackgroundColor3 = if ok
				then UIHelpers.rgbToColor3(UITheme.COLORS.accentPink)
				else UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
			_againBtn.TextColor3 = if ok
				then Color3.new(1, 1, 1)
				else UIHelpers.rgbToColor3(UITheme.COLORS.textMuted)
		else
			_againBtn.Visible = false
		end
	end
	layoutControls()
end

local function syncRevealHoloShine(): ()
	local shineOn = CardRenderer.isHoloShineEnabled()
	if _holoFxBtn then
		local showBtn = _isOpen and _canDismiss and _activeRevealHasHolo
		_holoFxBtn.Visible = showBtn
		_holoFxBtn.Text = if shineOn then "Brilho Holo: ON" else "Brilho Holo: OFF"
		_holoFxBtn.BackgroundColor3 = if shineOn
			then Color3.fromRGB(58, 66, 84)
			else Color3.fromRGB(34, 38, 49)
		_holoFxBtn.TextColor3 = Color3.fromRGB(242, 246, 252)
	end
	if _activeRevealHasHolo then
		for _, glow in _activeRevealGlows do
			if glow.Parent then
				glow.Visible = shineOn
			end
		end
	end
end

local function closeView(action: RevealAction?): ()
	_openToken += 1
	if _audio then
		_audio.stopPackAudio()
	end
	_canDismiss = false
	_isOpen = false
	clearStage()
	hideCurtains()
	if _controlsBar then
		_controlsBar.Visible = false
	end
	if _holoFxBtn then
		_holoFxBtn.Visible = false
	end
	if _skipBtn then
		_skipBtn.Visible = false
	end
	if _tipLabel then
		_tipLabel.Visible = false
	end
	local selected = GuiService.SelectedObject
	if selected and _gui and selected:IsDescendantOf(_gui) then
		GuiService.SelectedObject = nil
	end
	if _gui then
		_gui.Enabled = false
	end
	if _hooks and _hooks.onVisibilityChanged then
		_hooks.onVisibilityChanged(false, action)
	end
end

-- "Pular": tap anywhere, the visible Pular button, Space/Enter or gamepad B all jump to the final card.
local function requestSkip(): ()
	if not _isOpen or _canDismiss then
		return
	end
	if not _skipRequested and _audio then
		_audio.stopPackAudio()
	end
	_skipRequested = true
	if _skipBtn then
		_skipBtn.Visible = false
	end
end

-- Crisp diamond light sparks (never blocky squares)
local function spawnDiamondSparks(parent: Instance, originPos: UDim2, count: number, spreadX: number, spreadY: number, primaryColor: Color3, zIndex: number?): ()
	for i = 1, count do
		local sz = math.random(6, 13)
		local spark = Instance.new("Frame")
		spark.AnchorPoint = Vector2.new(0.5, 0.5)
		spark.Position = originPos
		spark.Size = UDim2.fromOffset(sz, sz)
		spark.Rotation = 45
		spark.BorderSizePixel = 0
		spark.BackgroundColor3 = if i % 3 == 0 then Color3.new(1, 1, 1) else primaryColor
		spark.BackgroundTransparency = 0.05
		spark.ZIndex = zIndex or 30
		spark.Parent = parent

		local angle = math.random() * math.pi * 2
		local dx = math.cos(angle) * spreadX * (0.4 + math.random() * 0.75)
		local dy = math.sin(angle) * spreadY * (0.4 + math.random() * 0.75) - 24
		local life = 0.42 + math.random() * 0.36
		tweenProp(spark, life, {
			Position = originPos + UDim2.fromOffset(dx, dy),
			Size = UDim2.fromOffset(2, 2),
			Rotation = 45 + math.random(-180, 180),
			BackgroundTransparency = 1,
		})
		task.delay(life + 0.05, function()
			if spark.Parent then
				spark:Destroy()
			end
		end)
	end
end

-- Builds a realistic crimped foil booster pack (split into rip-off TopSeal + MainPouch)
local function buildFoilPack(
	stage: Frame,
	packId: string?,
	packAccent: Color3,
	rarityColor: Color3
): (Frame, Frame, Frame, Frame, Frame)
	local packRoot = Instance.new("Frame")
	packRoot.Name = "FoilPackRoot"
	packRoot.AnchorPoint = Vector2.new(0.5, 0.5)
	packRoot.Position = UDim2.new(0.5, 0, 0.52, 220)
	packRoot.Size = UDim2.fromOffset(PACK_W, PACK_H)
	packRoot.BackgroundTransparency = 1
	packRoot.ZIndex = 24
	packRoot.Parent = stage

	local packScale = Instance.new("UIScale")
	packScale.Name = "PackScale"
	packScale.Scale = 0.85
	packScale.Parent = packRoot

	-- Subtle foil ambient backlight behind pack
	local packAura = Instance.new("Frame")
	packAura.Name = "PackAura"
	packAura.AnchorPoint = Vector2.new(0.5, 0.5)
	packAura.Position = UDim2.fromScale(0.5, 0.5)
	packAura.Size = UDim2.new(1, 56, 1, 56)
	packAura.BackgroundColor3 = packAccent
	packAura.BackgroundTransparency = 0.78
	packAura.BorderSizePixel = 0
	packAura.ZIndex = 20
	packAura.Parent = packRoot
	UIHelpers.addCorner(packAura, 32)

	-- Helper for vertical metallic foil crimp ridges
	local function addCrimpRidges(parentFrame: Frame, yScale: number, heightPx: number, z: number): ()
		local strip = Instance.new("Frame")
		strip.Size = UDim2.new(1, 0, 0, heightPx)
		strip.Position = UDim2.fromScale(0, yScale)
		strip.AnchorPoint = Vector2.new(0, if yScale > 0.5 then 1 else 0)
		strip.BackgroundColor3 = packAccent:Lerp(Color3.new(0, 0, 0), 0.32)
		strip.BorderSizePixel = 0
		strip.ZIndex = z
		strip.Parent = parentFrame

		local count = 18
		for i = 0, count - 1 do
			local tooth = Instance.new("Frame")
			tooth.Size = UDim2.fromScale(1 / (count * 2), 1)
			tooth.Position = UDim2.fromScale(i / count, 0)
			tooth.BackgroundColor3 = Color3.new(1, 1, 1)
			tooth.BackgroundTransparency = 0.78
			tooth.BorderSizePixel = 0
			tooth.ZIndex = z + 1
			tooth.Parent = strip
		end
	end

	-- TOP TEAR SEAL (physically rips off & flies away!)
	local topSeal = Instance.new("Frame")
	topSeal.Name = "TopSeal"
	topSeal.AnchorPoint = Vector2.new(0.5, 0)
	topSeal.Position = UDim2.fromScale(0.5, 0)
	topSeal.Size = UDim2.new(1, 0, 0, SEAL_H)
	topSeal.BackgroundColor3 = packAccent
	topSeal.BorderSizePixel = 0
	topSeal.ClipsDescendants = true
	topSeal.ZIndex = 26
	topSeal.Parent = packRoot
	UIHelpers.addCorner(topSeal, 8)
	UIHelpers.addStroke(topSeal, Color3.fromRGB(245, 245, 255), 2, 0.35)

	local topGrad = Instance.new("UIGradient")
	topGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, packAccent:Lerp(Color3.new(1, 1, 1), 0.35)),
		ColorSequenceKeypoint.new(0.5, packAccent),
		ColorSequenceKeypoint.new(1, packAccent:Lerp(Color3.new(0, 0, 0), 0.30)),
	})
	topGrad.Rotation = 25
	topGrad.Parent = topSeal
	addCrimpRidges(topSeal, 0, 18, 27)

	local tearLbl = UIHelpers.createLabel(topSeal, "•  LACRE DO PACOTE  •", UDim2.new(1, -12, 0, 18), 11, "mono", Color3.new(1, 1, 1))
	tearLbl.Position = UDim2.new(0, 6, 1, -22)
	tearLbl.TextXAlignment = Enum.TextXAlignment.Center
	tearLbl.TextTransparency = 0.12
	tearLbl.ZIndex = 28

	-- MAIN FOIL POUCH BODY (remains & drops down once card slides out)
	local pouch = Instance.new("Frame")
	pouch.Name = "PackPouch"
	pouch.AnchorPoint = Vector2.new(0.5, 0)
	pouch.Position = UDim2.new(0.5, 0, 0, SEAL_H - 2)
	pouch.Size = UDim2.new(1, 0, 1, -(SEAL_H - 2))
	pouch.BackgroundColor3 = Color3.new(1, 1, 1)
	pouch.BorderSizePixel = 0
	pouch.ClipsDescendants = true
	pouch.ZIndex = 25
	pouch.Parent = packRoot
	UIHelpers.addCorner(pouch, 10)
	UIHelpers.addStroke(pouch, Color3.fromRGB(245, 245, 255), 2.2, 0.25)

	local bodyGrad = Instance.new("UIGradient")
	bodyGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, packAccent:Lerp(Color3.new(0, 0, 0), 0.45)),
		ColorSequenceKeypoint.new(0.35, packAccent:Lerp(Color3.new(1, 1, 1), 0.18)),
		ColorSequenceKeypoint.new(0.52, packAccent:Lerp(Color3.fromRGB(231, 223, 255), 0.62)),
		ColorSequenceKeypoint.new(0.68, packAccent),
		ColorSequenceKeypoint.new(1, packAccent:Lerp(Color3.new(0, 0, 0), 0.55)),
	})
	bodyGrad.Rotation = 42
	bodyGrad.Offset = Vector2.new(-0.4, 0)
	bodyGrad.Parent = pouch
	table.insert(_activeSheens, bodyGrad)

	local cover = UIHelpers.createPackCover(pouch, packId, false)
	cover.Position = UDim2.fromScale(0.045, 0.035)
	cover.Size = UDim2.fromScale(0.91, 0.88)

	addCrimpRidges(pouch, 1, 20, 27)

	-- When pack image artwork is available (cloud rbxassetid:// or Studio local rbxasset://),
	-- seamlessly split the transparent PNG booster across TopSeal and PackPouch so it rips open physically!
	local resolvedPackImage = PacksConfig.resolveImageAssetId(packId, RunService:IsStudio())
	local packImageId = if resolvedPackImage ~= "" then resolvedPackImage else nil
	if packImageId then
		topSeal.BackgroundTransparency = 1
		pouch.BackgroundTransparency = 1
		for _, ch in topSeal:GetChildren() do
			if ch:IsA("GuiObject") then
				ch.Visible = false
			elseif ch:IsA("UIStroke") then
				ch.Transparency = 1
			end
		end
		for _, ch in pouch:GetChildren() do
			if ch:IsA("GuiObject") then
				ch.Visible = false
			elseif ch:IsA("UIStroke") then
				ch.Transparency = 1
			end
		end

		local topArt = Instance.new("ImageLabel")
		topArt.Name = "PackArtTop"
		topArt.Size = UDim2.fromOffset(PACK_W, PACK_H)
		topArt.Position = UDim2.fromOffset(0, 0)
		topArt.BackgroundTransparency = 1
		topArt.ScaleType = Enum.ScaleType.Fit
		topArt.Image = packImageId
		topArt.ZIndex = 28
		topArt.Parent = topSeal

		local bodyArt = Instance.new("ImageLabel")
		bodyArt.Name = "PackArtBody"
		bodyArt.Size = UDim2.fromOffset(PACK_W, PACK_H)
		bodyArt.Position = UDim2.fromOffset(0, -(SEAL_H - 2))
		bodyArt.BackgroundTransparency = 1
		bodyArt.ScaleType = Enum.ScaleType.Fit
		bodyArt.Image = packImageId
		bodyArt.ZIndex = 28
		bodyArt.Parent = pouch
	end

	-- GLOWING TEAR SEAM LINE (charges up with rarity glow before ripping!)
	local seamGlow = Instance.new("Frame")
	seamGlow.Name = "SeamGlow"
	seamGlow.AnchorPoint = Vector2.new(0.5, 0.5)
	seamGlow.Position = UDim2.new(0.5, 0, 0, SEAL_H - 1)
	seamGlow.Size = UDim2.new(1.04, 0, 0, 4)
	seamGlow.BackgroundColor3 = rarityColor
	seamGlow.BackgroundTransparency = 1
	seamGlow.BorderSizePixel = 0
	seamGlow.ZIndex = 29
	seamGlow.Parent = packRoot
	UIHelpers.addCorner(seamGlow, 4)

	return packRoot, topSeal, pouch, seamGlow, packAura
end

-- Velvet stage curtain (persistent, lives on the full-screen backdrop behind the stage content).
local function buildCurtain(parent: Instance, side: number): Frame
	local curtain = Instance.new("Frame")
	curtain.Name = if side < 0 then "StageCurtainLeft" else "StageCurtainRight"
	curtain.AnchorPoint = Vector2.new(if side < 0 then 0 else 1, 0)
	curtain.Position = UDim2.fromScale(if side < 0 then 0 else 1, 0)
	curtain.Size = UDim2.fromScale(CURTAIN_CLOSED_W, 1)
	curtain.BackgroundColor3 = Color3.new(1, 1, 1)
	curtain.BorderSizePixel = 0
	curtain.ZIndex = 21
	curtain.Visible = false
	curtain.Parent = parent

	-- 2.03-preview: graphite LED stage panels (vertical slats compress as the panels slide open).
	local folds = Instance.new("UIGradient")
	folds.Name = "LedPanels"
	local keys: { ColorSequenceKeypoint } = {}
	local deep = Color3.fromRGB(13, 15, 21)
	local lit = Color3.fromRGB(30, 35, 48)
	for i = 0, 12 do
		table.insert(keys, ColorSequenceKeypoint.new(i / 12, if i % 2 == 0 then deep else lit))
	end
	folds.Color = ColorSequence.new(keys)
	folds.Parent = curtain

	local trim = Instance.new("Frame")
	trim.Name = "CurtainTrim"
	trim.AnchorPoint = Vector2.new(if side < 0 then 1 else 0, 0)
	trim.Position = UDim2.fromScale(if side < 0 then 1 else 0, 0)
	trim.Size = UDim2.new(0, 3, 1, 0)
	trim.BackgroundColor3 = Color3.fromRGB(46, 118, 255) -- electric-blue LED edge
	trim.BackgroundTransparency = 0.12
	trim.BorderSizePixel = 0
	trim.ZIndex = 21
	trim.Parent = curtain
	return curtain
end

local function finishTone(finish: string, rarityColor: Color3): Color3
	if finish == "holo" then
		return Color3.fromRGB(206, 220, 242)
	elseif finish == "angelical" then
		return Color3.fromRGB(255, 238, 204)
	end
	return Color3.fromRGB(255, 246, 236):Lerp(rarityColor, 0.18)
end

-- Soft spotlight beam + floor pool behind the card (static: no rotation, no strobe).
local function buildStageLight(stage: Frame, tone: Color3): (Frame, Frame)
	local beam = Instance.new("Frame")
	beam.Name = "StageSpotlight"
	beam.AnchorPoint = Vector2.new(0.5, 0)
	beam.Position = UDim2.new(0.5, 0, 0, -60)
	beam.Size = UDim2.fromOffset(340, 470)
	beam.BackgroundColor3 = tone
	beam.BackgroundTransparency = 1
	beam.BorderSizePixel = 0
	beam.ZIndex = 22
	beam.Parent = stage
	UIHelpers.addCorner(beam, 160)
	local beamGrad = Instance.new("UIGradient")
	beamGrad.Rotation = 90
	beamGrad.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.5),
		NumberSequenceKeypoint.new(0.68, 0.84),
		NumberSequenceKeypoint.new(1, 1),
	})
	beamGrad.Parent = beam

	local floor = Instance.new("Frame")
	floor.Name = "StageFloorLight"
	floor.AnchorPoint = Vector2.new(0.5, 0.5)
	floor.Position = UDim2.new(0.5, 0, 0.46, math.floor(CARD_H * 0.5) + 6)
	floor.Size = UDim2.fromOffset(280, 30)
	floor.BackgroundColor3 = tone
	floor.BackgroundTransparency = 1
	floor.BorderSizePixel = 0
	floor.ZIndex = 22
	floor.Parent = stage
	UIHelpers.addCorner(floor, 15)
	return beam, floor
end

-- Angelical reveal flourish: small ivory feathers peeking from BEHIND the card edges (never over the photo).
local function buildAngelicalWings(cardRoot: Frame): Frame
	local wings = Instance.new("Frame")
	wings.Name = "AngelicalWings"
	wings.Size = UDim2.fromScale(1, 1)
	wings.BackgroundTransparency = 1
	wings.ZIndex = 22
	wings.Visible = false
	wings.Parent = cardRoot
	for _, side in { -1, 1 } do
		for i = 1, 4 do
			local feather = Instance.new("Frame")
			feather.Name = "Feather"
			feather.AnchorPoint = Vector2.new(0.5, 0.5)
			feather.Position = UDim2.new(if side < 0 then 0 else 1, side * (2 + i * 2), 0.30 + i * 0.07, 0)
			feather.Size = UDim2.fromOffset(34 - i * 4, 9)
			feather.Rotation = side * (-30 + i * 13)
			feather.BackgroundColor3 = Color3.fromRGB(252, 248, 238)
			feather.BackgroundTransparency = 0.28 + i * 0.1
			feather.BorderSizePixel = 0
			feather.ZIndex = 22
			feather.Parent = wings
			UIHelpers.addCorner(feather, 5)
			UIHelpers.addStroke(feather, Color3.fromRGB(212, 180, 116), 1, 0.4)
		end
	end
	return wings
end

local function makeCaptionChip(
	parent: Instance, name: string, kicker: string, text: string,
	bg: Color3, ink: Color3, kickerInk: Color3, stroke: Color3, corner: number, order: number
): Frame
	local chip = Instance.new("Frame")
	chip.Name = name
	chip.LayoutOrder = order
	chip.Size = UDim2.fromOffset(0, 46)
	chip.AutomaticSize = Enum.AutomaticSize.X
	chip.BackgroundColor3 = bg
	chip.BackgroundTransparency = 0.04
	chip.BorderSizePixel = 0
	chip.ZIndex = 28
	chip.Parent = parent
	UIHelpers.addCorner(chip, corner)
	local chipStroke = UIHelpers.addStroke(chip, stroke, 1.4, 0.05)
	chipStroke.Name = "ChipStroke"
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Padding = UDim.new(0, 2)
	list.Parent = chip
	local stack = Instance.new("Frame")
	stack.Name = "ChipStack"
	stack.LayoutOrder = 2
	stack.Size = UDim2.fromScale(0, 1)
	stack.AutomaticSize = Enum.AutomaticSize.X
	stack.BackgroundTransparency = 1
	stack.ZIndex = 28
	stack.Parent = chip
	UIHelpers.addPadding(stack, 3, 10, 3, 10)
	local column = Instance.new("UIListLayout")
	column.FillDirection = Enum.FillDirection.Vertical
	column.VerticalAlignment = Enum.VerticalAlignment.Center
	column.SortOrder = Enum.SortOrder.LayoutOrder
	column.Parent = stack
	local kick = Instance.new("TextLabel")
	kick.Name = "ChipKicker"
	kick.LayoutOrder = 1
	kick.Size = UDim2.fromOffset(0, 13)
	kick.AutomaticSize = Enum.AutomaticSize.X
	kick.BackgroundTransparency = 1
	kick.Font = Enum.Font.GothamBold
	kick.TextSize = 11
	kick.TextColor3 = kickerInk
	kick.TextXAlignment = Enum.TextXAlignment.Left
	kick.Text = kicker
	kick.ZIndex = 28
	kick.Parent = stack
	local lbl = Instance.new("TextLabel")
	lbl.Name = "ChipText"
	lbl.LayoutOrder = 2
	lbl.Size = UDim2.fromOffset(0, 21)
	lbl.AutomaticSize = Enum.AutomaticSize.X
	lbl.BackgroundTransparency = 1
	lbl.Font = Enum.Font.GothamBlack
	lbl.TextSize = 17
	lbl.TextColor3 = ink
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.Text = text
	lbl.ZIndex = 28
	lbl.Parent = stack
	return chip
end

-- Rarity pips: one diamond per tier (6), filled up to the card's tier. Shape-only, readable without color.
local function addRarityPips(chip: Frame, rank: number, color: Color3): ()
	local pips = Instance.new("Frame")
	pips.Name = "RarityPips"
	pips.LayoutOrder = 3
	pips.Size = UDim2.fromOffset(6 * 9 + 8, 46)
	pips.BackgroundTransparency = 1
	pips.ZIndex = 28
	pips.Parent = chip
	for i = 1, 6 do
		local pip = Instance.new("Frame")
		pip.Name = "Pip_" .. tostring(i)
		pip.AnchorPoint = Vector2.new(0.5, 0.5)
		pip.Position = UDim2.new(0, 4 + (i - 1) * 9 + 4, 0.5, 0)
		pip.Size = UDim2.fromOffset(6, 6)
		pip.Rotation = 45
		pip.BorderSizePixel = 0
		pip.BackgroundColor3 = color
		pip.BackgroundTransparency = if i <= rank then 0 else 1
		pip.ZIndex = 28
		pip.Parent = pips
		if i > rank then
			UIHelpers.addStroke(pip, color, 1, 0.35)
		end
	end
end

-- Single source for the finish name: the existing "Celestial" id is Angelical for the player (single and multi-card).
local function finishDisplayName(mutationId: MutationId): string
	local mut = MutationsConfig.get(mutationId)
	if CardRenderer.getFinishId(mutationId) == "angelical" then
		return "Angelical"
	end
	return if mut then mut.displayName else ""
end

-- Existing mutation multiplier only (no new numbers): " ×2,25", integers without decimals (" ×22").
local function multiplierText(mutationId: MutationId): string
	local mut = MutationsConfig.get(mutationId)
	if not mut or mut.cashMultiplier == 1 then
		return ""
	end
	local m = mut.cashMultiplier
	local text = if m == math.floor(m) then string.format("%d", m) else (string.gsub(string.format("%.2f", m), "%.", ","))
	return " ×" .. text
end

-- Rarity seal and finish seal side by side but SEPARATE (rarity never implied by the finish, and vice versa).
local function buildStageCaption(cardRoot: Frame, rarityId: string?, rarityColor: Color3, mutationId: MutationId): Frame
	local caption = Instance.new("Frame")
	caption.Name = "StageCaption"
	caption.AnchorPoint = Vector2.new(0.5, 0)
	caption.Position = UDim2.new(0.5, 0, 1, 10)
	caption.Size = UDim2.fromOffset(CARD_W + 120, 46)
	caption.BackgroundTransparency = 1
	caption.Visible = false
	caption.ZIndex = 28
	caption.Parent = cardRoot
	local row = Instance.new("UIListLayout")
	row.FillDirection = Enum.FillDirection.Horizontal
	row.HorizontalAlignment = Enum.HorizontalAlignment.Center
	row.VerticalAlignment = Enum.VerticalAlignment.Center
	row.Padding = UDim.new(0, 8)
	row.SortOrder = Enum.SortOrder.LayoutOrder
	row.Parent = caption

	local rarityRank = 1
	local rarityDef = if rarityId then RaritiesConfig.get(rarityId) else nil
	if rarityDef then
		rarityRank = rarityDef.sortOrder
	end
	local rarityChip = makeCaptionChip(
		caption,
		"RaritySealChip",
		"RARIDADE",
		CardRenderer.getRaritySealLabel(rarityId),
		Color3.fromRGB(16, 19, 27),
		Color3.fromRGB(240, 245, 255),
		rarityColor:Lerp(Color3.new(1, 1, 1), 0.35),
		rarityColor,
		6,
		1
	)
	local accent = Instance.new("Frame")
	accent.Name = "RarityAccent"
	accent.LayoutOrder = 1
	accent.Size = UDim2.new(0, 5, 1, 0)
	accent.BackgroundColor3 = rarityColor
	accent.BorderSizePixel = 0
	accent.ZIndex = 28
	accent.Parent = rarityChip
	addRarityPips(rarityChip, rarityRank, rarityColor)

	-- Finish seal: pill shape (vs. the squared rarity plate) + its own kicker.
	local finish = CardRenderer.getFinishId(mutationId)
	local mut = MutationsConfig.get(mutationId)
	if finish == "holo" then
		local chip = makeCaptionChip(
			caption,
			"FinishSealChip",
			"ACABAMENTO",
			"HOLO" .. multiplierText(mutationId),
			Color3.fromRGB(24, 28, 38),
			Color3.fromRGB(244, 247, 252),
			Color3.fromRGB(176, 214, 255),
			Color3.new(1, 1, 1),
			23,
			2
		)
		local stroke = chip:FindFirstChild("ChipStroke")
		if stroke then
			local prism = Instance.new("UIGradient")
			prism.Name = "PrismaticEdge"
			prism.Rotation = -20
			prism.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.fromRGB(110, 180, 255)),
				ColorSequenceKeypoint.new(0.5, Color3.fromRGB(246, 248, 255)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(236, 204, 140)),
			})
			prism.Parent = stroke
		end
	elseif finish == "angelical" then
		makeCaptionChip(
			caption,
			"FinishSealChip",
			"ACABAMENTO",
			string.upper(finishDisplayName(mutationId)) .. multiplierText(mutationId),
			Color3.fromRGB(252, 249, 241),
			Color3.fromRGB(104, 76, 28),
			Color3.fromRGB(128, 98, 46),
			Color3.fromRGB(193, 155, 82),
			23,
			2
		)
	elseif finish == "base" then
		makeCaptionChip(
			caption,
			"FinishSealChip",
			"ACABAMENTO",
			"BASE",
			Color3.fromRGB(22, 25, 34),
			Color3.fromRGB(214, 220, 232),
			Color3.fromRGB(156, 164, 182),
			Color3.fromRGB(112, 120, 142),
			23,
			2
		)
	elseif mut then
		local tint = UIHelpers.rgbToColor3(mut.tintColor)
		makeCaptionChip(
			caption,
			"FinishSealChip",
			"ACABAMENTO",
			(if mut.badgeText ~= "" then mut.badgeText else string.upper(mut.displayName)) .. multiplierText(mutationId),
			Color3.fromRGB(20, 23, 35),
			tint:Lerp(Color3.new(1, 1, 1), 0.45),
			tint:Lerp(Color3.new(1, 1, 1), 0.25),
			tint,
			23,
			2
		)
	end
	return caption
end

-- Builds luxury matte-black & holographic K-pop photocard BACK + hidden PRELOADED FRONT
local function buildFlipCard(stage: Frame, entry: RevealEntry, rarityColor: Color3, rarityRank: number): BuiltCard
	local def = AssetManifest.getCard(entry.defId)
	local rarity = if def then RaritiesConfig.get(def.rarity) else nil
	local mut = MutationsConfig.get(entry.mutationId)
	local hasMut = mut ~= nil and mut.id ~= "None"

	local cardRoot = Instance.new("Frame")
	cardRoot.Name = "RevealCardRoot"
	cardRoot.AnchorPoint = Vector2.new(0.5, 0.5)
	cardRoot.Position = UDim2.new(0.5, 0, 0.52, 24)
	cardRoot.Size = UDim2.fromOffset(CARD_W, CARD_H)
	cardRoot.BackgroundTransparency = 1
	cardRoot.Visible = false
	cardRoot.ZIndex = 23
	cardRoot.Parent = stage

	local cardScale = Instance.new("UIScale")
	cardScale.Name = "CardScale"
	cardScale.Scale = 0.88
	cardScale.Parent = cardRoot

	-- Rarity glow halo behind card (stays hidden until flip reveal!)
	local glow = Instance.new("Frame")
	glow.Name = "CardGlow"
	glow.AnchorPoint = Vector2.new(0.5, 0.5)
	glow.Position = UDim2.fromScale(0.5, 0.5)
	glow.Size = UDim2.new(1, 46, 1, 46)
	glow.BackgroundColor3 = rarityColor
	glow.BackgroundTransparency = 1
	glow.BorderSizePixel = 0
	glow.ZIndex = 22
	glow.Parent = cardRoot
	UIHelpers.addCorner(glow, 26)

	-- CARD BACK (shown while sliding out of pack & during first half of flip — ZERO photo shown!)
	local cardBack = Instance.new("Frame")
	cardBack.Name = "CardBack"
	cardBack.AnchorPoint = Vector2.new(0.5, 0.5)
	cardBack.Position = UDim2.fromScale(0.5, 0.5)
	cardBack.Size = UDim2.fromScale(1, 1)
	cardBack.BackgroundColor3 = Color3.fromRGB(16, 18, 26)
	cardBack.BorderSizePixel = 0
	cardBack.ZIndex = 24
	cardBack.Parent = cardRoot
	UIHelpers.addCorner(cardBack, 16)
	UIHelpers.addStroke(cardBack, rarityColor, 3.5, 0.1)

	local backInner = Instance.new("Frame")
	backInner.Name = "BackInner"
	backInner.AnchorPoint = Vector2.new(0.5, 0.5)
	backInner.Position = UDim2.fromScale(0.5, 0.5)
	backInner.Size = UDim2.new(1, -18, 1, -18)
	backInner.BackgroundColor3 = Color3.fromRGB(24, 28, 40)
	backInner.BorderSizePixel = 0
	backInner.ZIndex = 25
	backInner.Parent = cardBack
	UIHelpers.addCorner(backInner, 12)
	UIHelpers.addStroke(backInner, rarityColor, 1.5, 0.35)

	local backGrad = Instance.new("UIGradient")
	backGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(26, 34, 54)),
		ColorSequenceKeypoint.new(0.5, Color3.fromRGB(14, 16, 24)),
		ColorSequenceKeypoint.new(1, rarityColor:Lerp(Color3.fromRGB(16, 18, 26), 0.65)),
	})
	backGrad.Rotation = 135
	backGrad.Parent = backInner

	local backStar = UIHelpers.createLabel(backInner, "★", UDim2.fromScale(1, 0.34), 68, "display", rarityColor)
	backStar.AnchorPoint = Vector2.new(0.5, 0.5)
	backStar.Position = UDim2.fromScale(0.5, 0.44)
	backStar.TextXAlignment = Enum.TextXAlignment.Center
	backStar.ZIndex = 26

	local backSub = UIHelpers.createLabel(backInner, "KPOP CARDS", UDim2.new(0.9, 0, 0, 26), 16, "display", Color3.new(1, 1, 1))
	backSub.AnchorPoint = Vector2.new(0.5, 0.5)
	backSub.Position = UDim2.fromScale(0.5, 0.66)
	backSub.TextXAlignment = Enum.TextXAlignment.Center
	backSub.ZIndex = 26

	-- CARD FRONT (mounted & preloaded immediately while hidden, revealed ONLY at flip midpoint!)
	local cardFront = Instance.new("Frame")
	cardFront.Name = "CardFront"
	cardFront.AnchorPoint = Vector2.new(0.5, 0.5)
	cardFront.Position = UDim2.fromScale(0.5, 0.5)
	cardFront.Size = UDim2.fromScale(0, 1)
	cardFront.BackgroundTransparency = 1
	cardFront.Visible = false
	cardFront.ZIndex = 25
	cardFront.Parent = cardRoot

	local widget = CardRenderer.createCardWidget(cardFront, {
		interactive = false,
		compact = false,
		showcase = true,
		onBrokenAsset = onBrokenAsset,
	})
	widget.root.AnchorPoint = Vector2.new(0.5, 0.5)
	widget.root.Position = UDim2.fromScale(0.5, 0.5)

	-- A001 layout is authored directly inside CardWidgetFactory + CardRenderer:
	-- Top outer graphite border with HOLO seal above photo, full Fit portrait, footer with Name + RARA seal.
	local cashRate = if entry.card and def
		then EconomyRules.cardCashPerSec(entry.card, def)
		elseif rarity then rarity.baseCashPerSec * (if mut then mut.cashMultiplier else 1)
		else 0
	-- Preload winning texture silently during foil pack entry/rip (~1.2s head start)
	-- so it is 100% crisp the instant the card flips over (zero blur, zero pop-in).
	CardRenderer.renderCard(widget, entry.card, {
		defId = entry.defId,
		mutationId = entry.mutationId,
		cashPerSec = cashRate,
	})
	if def and not AssetManifest.isPlaceholderAsset(def.imageAssetId) then
		local preloadId = def.imageAssetId
		task.spawn(function()
			pcall(function()
				ContentProvider:PreloadAsync({ preloadId })
			end)
		end)
	end
	-- Glow follows the finish discreetly; no moving color wash is ever animated over the photo.
	local finish = CardRenderer.getFinishId(entry.mutationId)
	if finish == "holo" then
		glow.BackgroundColor3 = Color3.fromRGB(142, 168, 198)
	elseif finish == "angelical" then
		glow.BackgroundColor3 = Color3.fromRGB(240, 214, 150)
	end
	table.insert(_activeRevealGlows, glow)
	local wings = if finish == "angelical" then buildAngelicalWings(cardRoot) else nil
	local caption = buildStageCaption(cardRoot, if def then def.rarity else nil, rarityColor, entry.mutationId)

	-- Rarity & Mutation banners below card (shown only after reveal)
	local rarText = if rarity then string.upper(rarity.displayName) else "COMMON"
	local rarLbl = UIHelpers.createLabel(cardRoot, rarText, UDim2.fromOffset(320, 42), 34, "display", rarityColor)
	rarLbl.Font = Enum.Font.FredokaOne
	rarLbl.AnchorPoint = Vector2.new(0.5, 0)
	rarLbl.Position = UDim2.new(0.5, 0, 1, 14)
	rarLbl.TextXAlignment = Enum.TextXAlignment.Center
	rarLbl.Visible = false
	rarLbl.ZIndex = 28
	local rarOutline = Instance.new("UIStroke")
	rarOutline.Color = Color3.fromRGB(8, 10, 22)
	rarOutline.Thickness = 3.5
	rarOutline.ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual
	rarOutline.Parent = rarLbl

	local mutLbl: TextLabel? = nil
	if hasMut and mut then
		local ml = UIHelpers.createLabel(
			cardRoot,
			"✦ " .. string.upper(finishDisplayName(entry.mutationId)) .. multiplierText(entry.mutationId) .. " ✦",
			UDim2.fromOffset(320, 28),
			20,
			"display",
			UIHelpers.rgbToColor3(mut.tintColor)
		)
		ml.AnchorPoint = Vector2.new(0.5, 0)
		ml.Position = UDim2.new(0.5, 0, 1, 46)
		ml.TextXAlignment = Enum.TextXAlignment.Center
		ml.Visible = false
		ml.ZIndex = 28
		UIHelpers.addStroke(ml, Color3.new(0, 0, 0), 2.5, 0)
		mutLbl = ml
	end

	local newBadge: TextLabel? = nil
	if entry.isNew then
		local badge = UIHelpers.createLabel(cardRoot, "NOVA", UDim2.fromOffset(64, 22), 14, "display", Color3.fromRGB(255, 232, 92))
		badge.AnchorPoint = Vector2.new(1, 1)
		badge.Position = UDim2.new(1, 0, 0, -4)
		badge.Rotation = 0
		badge.TextXAlignment = Enum.TextXAlignment.Center
		badge.Visible = false
		badge.ZIndex = 29
		badge.TextStrokeTransparency = 0.35
		newBadge = badge
	end

	return {
		root = cardRoot,
		back = cardBack,
		front = cardFront,
		widget = widget,
		glow = glow,
		rarLbl = rarLbl,
		mutLbl = mutLbl,
		newBadge = newBadge,
		caption = caption,
		wings = wings,
		rarityColor = rarityColor,
		rarityRank = rarityRank,
	}
end

local function extractEntries(payload: any): { RevealEntry }
	local entries: { RevealEntry } = {}
	local isNewByUid = if type(payload.isNewByUid) == "table" then payload.isNewByUid else nil

	if type(payload.cards) == "table" and #payload.cards > 0 then
		for _, c in payload.cards do
			if type(c) == "table" and type(c.defId) == "number" then
				local mutId: MutationId = if type(c.mutationId) == "string" and MutationsConfig.isValid(c.mutationId)
					then (c.mutationId :: any) :: MutationId
					else "None"
				local uid = if type(c.uid) == "string" then c.uid else ""
				local isNew = if isNewByUid and #uid > 0 then isNewByUid[uid] == true else payload.isNew == true
				table.insert(entries, { card = c, defId = c.defId, mutationId = mutId, isNew = isNew })
			end
		end
		return entries
	end

	local card: CardInstance? = if type(payload.card) == "table" then payload.card else nil
	local defId = if card then card.defId else tonumber(payload.defId)
	if not defId then
		return entries
	end
	local mutId: MutationId = if card
		then card.mutationId
		elseif type(payload.mutationId) == "string" and MutationsConfig.isValid(payload.mutationId)
		then (payload.mutationId :: any) :: MutationId
		else "None"
	table.insert(entries, { card = card, defId = defId, mutationId = mutId, isNew = payload.isNew == true })
	return entries
end

function PackOpeningView.playReveal(payload: any): ()
	if type(payload) ~= "table" then
		return
	end
	local entries = extractEntries(payload)
	if #entries == 0 then
		return
	end

	local firstCard = entries[1].card
	local uid = if firstCard and type(firstCard.uid) == "string"
		then firstCard.uid
		elseif type(payload.cardUid) == "string" then payload.cardUid
		else ""
	if #uid > 0 then
		local prev = _recentShownUids[uid]
		if prev and (os.clock() - prev) < 2.5 then
			return
		end
		_recentShownUids[uid] = os.clock()
	end

	local packId = if type(payload.packId) == "string" then payload.packId else nil
	local packDef = if packId then PacksConfig.get(packId) else nil
	if packDef then
		_lastEarnedPackId = packDef.id
	end

	local fast = payload.skipAnim == true or isAutoSkipEnabled()
	local gui = _gui
	local stage = _stage
	local controls = _controlsBar
	local hint = _hintLabel
	if not gui or not stage or not controls or not hint then
		return
	end

	_openToken += 1
	local token = _openToken
	_skipRequested = false
	_canDismiss = false
	_firstPackPrompt = payload.firstPack == true
	hint.Position = UDim2.new(0.5, 0, 0, 8)
	hint.Size = UDim2.new(0.9, 0, 0, 26)
	hint.TextWrapped = false
	hint.BackgroundTransparency = 1
	if _tipLabel then
		_tipLabel.Visible = false
	end
	_isOpen = true
	if _audio then
		_audio.stopPackAudio()
	end
	clearStage()
	controls.Visible = false
	if _holoFxBtn then
		_holoFxBtn.Visible = false
	end
	_activeCardCount = #entries
	for _, e in entries do
		if e.mutationId == "Holo" then
			_activeRevealHasHolo = true
			break
		end
	end
	rescaleStage()
	refreshControls()

	if _hooks and _hooks.onVisibilityChanged then
		_hooks.onVisibilityChanged(true)
	end
	gui.Enabled = true

	-- Pick headline card for pack glow/accent
	local leadEntry = entries[#entries]
	local leadDef = AssetManifest.getCard(leadEntry.defId)
	local leadRarity = if leadDef then RaritiesConfig.get(leadDef.rarity) else nil
	local leadColor = if leadRarity then UIHelpers.rgbToColor3(leadRarity.color) else UIHelpers.rgbToColor3(UITheme.COLORS.accentPink)
	local leadRank = if leadRarity then leadRarity.sortOrder else 1
	local packAccent = if packDef then UIHelpers.rgbToColor3(packDef.accentColor) else UIHelpers.rgbToColor3(UITheme.COLORS.accentPink)
	local packName = if packDef then packDef.displayName else "Photocard Pack"

	-- Pre-build & silently preload the winning card(s) BEFORE pack animation starts
	-- so the exact photocard texture finishes fetching behind the foil pack!
	local builtCards: { BuiltCard } = {}
	for _, entry in entries do
		local cDef = AssetManifest.getCard(entry.defId)
		local cRar = if cDef then RaritiesConfig.get(cDef.rarity) else nil
		local cCol = if cRar then UIHelpers.rgbToColor3(cRar.color) else leadColor
		local cRank = if cRar then cRar.sortOrder else 1
		table.insert(builtCards, buildFlipCard(stage, entry, cCol, cRank))
	end

	-- Stage set: velvet curtains (closed unless motion is reduced/fast) + finish-tinted spotlight.
	local reduced = GuiService.ReducedMotionEnabled
	local quick = fast or reduced
	local leadFinish = CardRenderer.getFinishId(leadEntry.mutationId)
	local beam, floorLight = buildStageLight(stage, finishTone(leadFinish, leadColor))
	setCurtainsOpen(quick, 0)

	-- Durations collapse to 0 under Reduced Motion or once "Pular" was requested.
	local function d(normal: number, fastValue: number): number
		if _skipRequested or reduced then
			return 0
		end
		return if fast then fastValue else normal
	end
	local function revealStageLight(duration: number): ()
		animate(beam, duration, { BackgroundTransparency = 0.62 })
		animate(floorLight, duration, { BackgroundTransparency = 0.8 })
	end

	local skipBtn = _skipBtn
	if skipBtn then
		skipBtn.Visible = not reduced
		if skipBtn.Visible and usesDirectionalFocus() then
			GuiService.SelectedObject = skipBtn
		end
	end

	local primary = builtCards[1]
	local cScale = primary.root:FindFirstChild("CardScale") :: UIScale?
	local finalCardPos = UDim2.fromScale(0.5, 0.46)

	if not reduced then
		-- BEAT 1: Foil Booster Pack enters cleanly from below, in front of the closed curtains
		local packRoot, topSeal, pouch, seamGlow, packAura = buildFoilPack(stage, packId, packAccent, leadColor)
		hint.Text = "Abrindo " .. packName .. "... (Toque para pular)"
		local pScale = packRoot:FindFirstChild("PackScale") :: UIScale?

		if not fast then
			packRoot.Rotation = -6
			tweenProp(packRoot, 0.34, { Position = UDim2.fromScale(0.5, 0.49), Rotation = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			if pScale then
				tweenProp(pScale, 0.34, { Scale = 1.0 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			end
			if _audio then
				_audio.playPackCue("arrive")
			end
			waitOrSkip(0.36, token)
			if token ~= _openToken then
				return
			end

			-- BEAT 2: short, low-amplitude tension + glowing tear seam
			if not _skipRequested then
				tweenProp(seamGlow, 0.36, { BackgroundTransparency = 0.1, Size = UDim2.new(1.08, 0, 0, 6) })
				tweenProp(packAura, 0.36, { BackgroundColor3 = leadColor, BackgroundTransparency = 0.6, Size = UDim2.new(1, 76, 1, 76) })
				if pScale then
					tweenProp(pScale, 0.36, { Scale = 1.04 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
				end
				if _audio then
					_audio.playPackCue("charge")
				end
				for _, deg in { -2, 2, -3, 3, -1, 1 } do
					if _skipRequested or token ~= _openToken then
						break
					end
					packRoot.Rotation = deg
					task.wait(0.06)
				end
				packRoot.Rotation = 0
				packRoot.Position = UDim2.fromScale(0.5, 0.49)
			end
		else
			packRoot.Position = UDim2.fromScale(0.5, 0.49)
			if pScale then
				pScale.Scale = 1
			end
		end
		if token ~= _openToken then
			return
		end

		local slash: Frame? = nil
		if not _skipRequested then
			-- BEAT 3: Foil Top Seal rips off with a thin light slash and a few sparks
			local tear = Instance.new("Frame")
			tear.Name = "TearSlash"
			tear.AnchorPoint = Vector2.new(0.5, 0.5)
			tear.Position = UDim2.new(0.5, 0, 0.49, -(PACK_H * 0.5) + SEAL_H)
			tear.Size = UDim2.fromOffset(40, 6)
			tear.BackgroundColor3 = Color3.new(1, 1, 1)
			tear.BorderSizePixel = 0
			tear.ZIndex = 31
			tear.Parent = stage
			UIHelpers.addCorner(tear, 4)
			slash = tear

			tweenProp(topSeal, if fast then 0.14 else 0.30, {
				Position = UDim2.new(0.5, 250, 0, -110),
				Rotation = 26,
				BackgroundTransparency = 1,
			}, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			for _, desc in topSeal:GetDescendants() do
				if desc:IsA("TextLabel") then
					tweenProp(desc, 0.16, { TextTransparency = 1 })
				elseif desc:IsA("Frame") then
					tweenProp(desc, 0.16, { BackgroundTransparency = 1 })
				end
			end
			seamGlow.Visible = false
			tweenProp(tear, 0.24, { Size = UDim2.fromOffset(380, 2), BackgroundTransparency = 1, BackgroundColor3 = leadColor })
			-- 2.03-preview: tear sparks fly behind the card root (27) so none crosses the photo once it is up.
			spawnDiamondSparks(stage, tear.Position, if fast then 4 else 6, 170, 90, leadColor, 26)
			if _audio and not fast then
				_audio.playPackCue("tear")
			end

			-- BEAT 4: Card back slides UP while the pouch drops away and the curtains part
			primary.root.Visible = true
			primary.root.Position = UDim2.new(0.5, 0, 0.49, 24)
			primary.root.ZIndex = 27
			primary.back.Visible = true
			primary.front.Visible = false
			local pullDuration = d(0.32, 0.14)
			animate(primary.root, pullDuration, { Position = finalCardPos }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			if cScale then
				animate(cScale, pullDuration, { Scale = 1.0 }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
			end
			setCurtainsOpen(true, d(0.5, 0.18))
			revealStageLight(d(0.5, 0.18))

			local pouchFade = pullDuration * 0.8
			animate(pouch, pullDuration, { Position = UDim2.new(0.5, 0, 0, SEAL_H + 220), BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			animate(packAura, pullDuration, { BackgroundTransparency = 1 })
			for _, desc in pouch:GetDescendants() do
				if desc:IsA("Frame") then
					animate(desc, pouchFade, { BackgroundTransparency = 1 })
				elseif desc:IsA("ImageLabel") then
					animate(desc, pouchFade, { ImageTransparency = 1 })
				elseif desc:IsA("TextLabel") then
					animate(desc, pouchFade, { TextTransparency = 1 })
				elseif desc:IsA("UIStroke") then
					animate(desc, pouchFade, { Transparency = 1 })
				end
			end
			waitOrSkip(pullDuration, token)
			if token ~= _openToken then
				return
			end
		end
		if packRoot.Parent then
			packRoot:Destroy()
		end
		if slash and slash.Parent then
			slash:Destroy()
		end
	end

	-- Settle the stage set instantly for Reduced Motion, the fast path and "Pular".
	if quick or _skipRequested then
		setCurtainsOpen(true, 0)
		revealStageLight(0)
		animate(primary.root, 0, { Position = finalCardPos })
		if cScale then
			animate(cScale, 0, { Scale = 1.0 })
		end
	end
	primary.root.Visible = true
	primary.root.ZIndex = 27

	-- BEAT 5 (2.03-preview): "subida de palco". The full photo is mounted at its final size under the
	-- plain card back, which rises like a stage shutter: the photo is never squeezed, scaled or washed,
	-- and the bloom renders BEHIND the card (it frames the edges, never the face).
	local flipIn = d(0.34, 0.14)
	primary.front.Size = UDim2.fromScale(1, 1)
	primary.front.Visible = true
	primary.root.Rotation = 0
	if flipIn > 0 then
		local backInner = primary.back:FindFirstChild("BackInner") :: Frame?
		primary.back.Visible = true
		primary.back.ZIndex = 26
		primary.back.ClipsDescendants = true
		primary.back.AnchorPoint = Vector2.new(0.5, 0)
		primary.back.Position = UDim2.fromScale(0.5, 0)
		primary.back.Size = UDim2.fromScale(1, 1)
		if backInner then
			backInner.AnchorPoint = Vector2.new(0.5, 0)
			backInner.Position = UDim2.new(0.5, 0, 0, 9)
			backInner.Size = UDim2.fromOffset(CARD_W - 18, CARD_H - 18)
		end
		if not (reduced or _skipRequested) then
			local flash = Instance.new("Frame")
			flash.Name = "RevealFlash"
			flash.AnchorPoint = Vector2.new(0.5, 0.5)
			flash.Position = finalCardPos
			flash.Size = UDim2.fromOffset(CARD_W, CARD_H)
			flash.BackgroundColor3 = leadColor:Lerp(Color3.new(1, 1, 1), 0.6)
			flash.BackgroundTransparency = if leadRank >= 3 then 0.55 else 0.7
			flash.BorderSizePixel = 0
			flash.ZIndex = 26 -- below the card root (27): a halo around the card, never over the photo
			flash.Parent = stage
			UIHelpers.addCorner(flash, 30)
			tweenProp(flash, 0.42, { Size = UDim2.fromOffset(CARD_W + 120, CARD_H + 120), BackgroundTransparency = 1 })
			task.delay(0.45, function()
				if flash.Parent then
					flash:Destroy()
				end
			end)
		end
		animate(primary.back, flipIn, { Size = UDim2.fromScale(1, 0) }, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut)
		if cScale then
			cScale.Scale = 0.985
			animate(cScale, flipIn + 0.08, { Scale = 1.0 }, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		end
	else
		primary.back.Visible = false
		animate(primary.root, 0, { Rotation = 0 })
		if cScale then
			animate(cScale, 0, { Scale = 1.0 })
		end
	end

	-- Discreet glow: low opacity, slow breathing only when motion is allowed
	local glowBase = if leadRank >= 3 then 0.66 else 0.78
	primary.glow.BackgroundTransparency = glowBase
	if _activeRevealHasHolo and not CardRenderer.isHoloShineEnabled() then
		primary.glow.Visible = false
	end
	if not reduced then
		TweenService:Create(primary.glow, TweenInfo.new(2.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
			Size = UDim2.new(1, 58, 1, 58),
			BackgroundTransparency = math.min(0.9, glowBase + 0.1),
		}):Play()
	end
	if primary.wings then
		primary.wings.Visible = true
	end

	if not (reduced or fast or _skipRequested) and leadRank >= 4 then
		spawnDiamondSparks(stage, finalCardPos, 10, 230, 250, leadColor, 26) -- behind the card
	end
	if _audio then
		local celebrationRank = if leadEntry.mutationId ~= "None" then math.max(leadRank, 3) else leadRank
		_audio.playPackCue("reveal", celebrationRank, fast or _skipRequested)
	end

	-- Reveal rarity, mutation, and NEW! badges (single card swaps them for the separated seal chips below)
	primary.rarLbl.Visible = true
	if primary.mutLbl then
		primary.mutLbl.Visible = true
	end
	if primary.newBadge then
		primary.newBadge.Visible = true
	end

	-- If multi-card Robux pack, fan out remaining cards neatly alongside the primary card
	if #builtCards > 1 then
		local gap = CARD_W + 26
		for i, c in builtCards do
			local offsetX = (i - (#builtCards + 1) / 2) * gap
			c.root.Visible = true
			c.back.Visible = false
			c.front.Visible = true
			c.front.Size = UDim2.fromScale(1, 1)
			c.rarLbl.Visible = true
			if c.mutLbl then
				c.mutLbl.Visible = true
			end
			if c.newBadge then
				c.newBadge.Visible = true
			end
			if c.wings then
				c.wings.Visible = true
			end
			animate(c.root, d(0.28, 0.14), { Position = UDim2.new(0.5, offsetX, 0.46, 0) })
		end
	end

	waitOrSkip(flipIn, token)
	if token ~= _openToken then
		return
	end
	primary.back.Visible = false
	animate(primary.front, 0, { Size = UDim2.fromScale(1, 1) })
	animate(primary.root, 0, { Rotation = 0 })
	if cScale then
		animate(cScale, 0, { Scale = 1.0 })
	end
	if skipBtn then
		skipBtn.Visible = false
	end

	-- Show polished action controls & allow dismiss
	_canDismiss = true
	_focusDefId = leadEntry.defId
	_focusUid = if leadEntry.card and type(leadEntry.card.uid) == "string" then leadEntry.card.uid else ""
	if _firstPackPrompt and _hooks and _hooks.onFirstCardRevealed then
		_hooks.onFirstCardRevealed(entries[1].defId, uid)
	end
	local verdictUid = if leadEntry.card then leadEntry.card.uid else nil
	local knownNew = if type(payload.isNewByUid) == "table" and type(verdictUid) == "string"
		then payload.isNewByUid[verdictUid] else if #entries == 1 then payload.isNew else nil
	local status = if leadEntry.isNew then " · Nova" elseif knownNew == false then " · Duplicada" else ""
	local member = if leadDef then leadDef.memberName else "Photocard"
	hint.Size = UDim2.new(0.92, 0, 0, 32)
	hint.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	hint.TextWrapped = false
	hint.TextTruncate = Enum.TextTruncate.AtEnd
	hint.BackgroundColor3 = Color3.fromRGB(12, 17, 34)
	hint.BackgroundTransparency = 0.12
	hint.Text = member .. status
	if #entries == 1 then
		primary.rarLbl.Visible = false
		if primary.mutLbl then
			primary.mutLbl.Visible = false
		end
		if primary.newBadge then
			primary.newBadge.Visible = false
		end
		primary.caption.Visible = true
	end
	local continueButton = _closeBtn
	if continueButton then
		continueButton.Text = if _firstPackPrompt then "Ver meu palco" else "Continuar"
		continueButton.Size = if _firstPackPrompt then UDim2.new(0.50, -4, 0, 46) else UDim2.new(0.30, -4, 0, 46)
		continueButton.BackgroundColor3 = UIHelpers.rgbToColor3(
			if _firstPackPrompt then UITheme.COLORS.accentCyan else UITheme.COLORS.bgSurface
		)
		continueButton.TextColor3 = UIHelpers.rgbToColor3(
			if _firstPackPrompt then UITheme.COLORS.bgPrimary else UITheme.COLORS.textPrimary
		)
	end
	refreshControls()
	-- First-card tip: static one-liner (no state, no input, no tween); only the first pack and a single card.
	if _tipLabel and _firstPackPrompt and #entries == 1 then
		_tipLabel.Text = if leadFinish == "base"
			then "Raridade define quanto a carta rende por segundo."
			else "Raridade e acabamento definem quanto ela rende."
		_tipLabel.Visible = true
	end
	controls.Visible = true
	syncRevealHoloShine()
	if usesDirectionalFocus() and _closeBtn and _closeBtn.Visible then
		GuiService.SelectedObject = _closeBtn
	end

	-- Auto Open seamlessly triggers the next pack after a crisp viewing beat
	if _autoOpen and not _firstPackPrompt and _lastEarnedPackId then
		local ok = canClaimPack(_lastEarnedPackId)
		if ok then
			_skipRequested = false
			waitOrSkip(if fast then 0.45 else 1.25, token)
			if token == _openToken and _autoOpen and _net and _lastEarnedPackId then
				_net.sendIntent(Remotes.IntentTypes.OpenPack, {
					packId = _lastEarnedPackId,
					skipAnim = isAutoSkipEnabled(),
				})
				return
			end
		else
			_autoOpen = false
			refreshControls()
		end
	end
end

rescaleStage = function(): ()
	local cam = workspace.CurrentCamera
	local viewport = if _backdrop and _backdrop.AbsoluteSize.X > 0 and _backdrop.AbsoluteSize.Y > 0
		then _backdrop.AbsoluteSize
		elseif cam then cam.ViewportSize
		else Vector2.new(960, 720)
	local isNarrowPortrait = viewport.X < viewport.Y and viewport.X <= 540 and _activeCardCount <= 1
	local s: number
	if isNarrowPortrait then
		local topReserve = if _firstPackPrompt then 66 else 42 -- room for the first-card tip under the hint
		-- Single-card reveals keep room under the card for the separated rarity/finish seal chips.
		local buttonCount = if _firstPackPrompt then 2 elseif _lastEarnedPackId then 4 else 3
		local controlsH = if buttonCount >= 4 then 98 else 54
		local bottomReserve = (30 + controlsH) + (if _activeRevealHasHolo then 50 else 0) + CAPTION_RESERVE
		local availH = math.max(220, viewport.Y - topReserve - bottomReserve)
		local targetCardW = math.clamp(viewport.X - 64, 180, 272)
		s = math.clamp(math.min(targetCardW / CARD_W, (availH - 22) / CARD_H), 0.45, 1.25)
		if _stage then
			local stageOffsetY = math.floor(0.04 * 620 * s)
			local centerY = math.floor(topReserve + availH * 0.5 + stageOffsetY)
			_stage.Position = UDim2.new(0.5, 0, 0, centerY)
		end
	else
		s = math.clamp(math.min(viewport.Y / 720, viewport.X / 590), 0.30, 1.25)
		if _stage then
			_stage.Position = UDim2.fromScale(0.5, 0.48)
		end
	end
	if _stageScale then
		_stageScale.Scale = s
	end
	layoutControls()
end

function PackOpeningView.init(netController: any, stateController: any, audioVfxController: any, hooks: PackOpeningHooks?): ()
	_net = netController
	_state = stateController
	_audio = audioVfxController
	_hooks = hooks
	_trove = Trove.new()

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = UIHelpers.createScreenGui(playerGui, "KpopPackOpeningGui", UITheme.Z_INDEX.packOpening)
	gui.Enabled = false
	_gui = gui
	_trove:Add(gui)

	local backdrop = Instance.new("Frame")
	backdrop.Name = "DarkBackdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = Color3.new(1, 1, 1)
	backdrop.BackgroundTransparency = 0.04
	backdrop.BorderSizePixel = 0
	backdrop.Active = true
	backdrop.ZIndex = 20
	backdrop.Parent = gui
	_backdrop = backdrop

	local backdropGradient = Instance.new("UIGradient")
	backdropGradient.Name = "StageWash"
	backdropGradient.Rotation = 90
	backdropGradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(8, 10, 14)),
		ColorSequenceKeypoint.new(0.48, Color3.fromRGB(24, 30, 46)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(8, 10, 14)),
	})
	backdropGradient.Parent = backdrop

	local clickLayer = Instance.new("TextButton")
	clickLayer.Name = "TapLayer"
	clickLayer.Size = UDim2.fromScale(1, 1)
	clickLayer.BackgroundTransparency = 1
	clickLayer.Text = ""
	clickLayer.AutoButtonColor = false
	clickLayer.ZIndex = 20
	clickLayer.Parent = backdrop
	clickLayer.Activated:Connect(function()
		if _canDismiss then
			if _firstPackPrompt then
				return
			end
			_autoOpen = false
			closeView()
		else
			requestSkip()
		end
	end)

	-- Velvet curtains sit between the backdrop and the stage content (pack and card render in front).
	_curtainLeft = buildCurtain(backdrop, -1)
	_curtainRight = buildCurtain(backdrop, 1)

	local stage = Instance.new("Frame")
	stage.Name = "PackStage"
	stage.AnchorPoint = Vector2.new(0.5, 0.5)
	stage.Position = UDim2.fromScale(0.5, 0.48)
	stage.Size = UDim2.fromOffset(960, 620)
	stage.BackgroundTransparency = 1
	stage.ZIndex = 22
	stage.Parent = backdrop
	_stage = stage

	local stScale = Instance.new("UIScale")
	stScale.Scale = 1
	stScale.Parent = stage
	_stageScale = stScale

	local hint = UIHelpers.createLabel(backdrop, "", UDim2.new(0.9, 0, 0, 26), UITheme.TEXT_SIZES.sm, "heading", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
	hint.AnchorPoint = Vector2.new(0.5, 0)
	hint.Position = UDim2.new(0.5, 0, 0, 22)
	hint.TextXAlignment = Enum.TextXAlignment.Center
	hint.ZIndex = 35
	_hintLabel = hint

	local tip = UIHelpers.createLabel(backdrop, "", UDim2.new(0.96, 0, 0, 22), 13, "heading", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
	tip.Name = "FirstCardTip"
	tip.AnchorPoint = Vector2.new(0.5, 0)
	tip.Position = UDim2.new(0.5, 0, 0, 42)
	tip.TextXAlignment = Enum.TextXAlignment.Center
	tip.TextWrapped = false
	tip.Visible = false
	tip.ZIndex = 35
	_tipLabel = tip

	-- Clean bottom action dock (Open Again | Auto: OFF/ON | Continue)
	local controls = Instance.new("Frame")
	controls.Name = "ActionControls"
	controls.AnchorPoint = Vector2.new(0.5, 1)
	controls.Position = UDim2.new(0.5, 0, 1, -12)
	controls.Size = UDim2.new(0.94, 0, 0, 54)
	controls.BackgroundTransparency = 1
	controls.Visible = false
	controls.ZIndex = 35
	controls.Parent = backdrop
	local controlsLimit = Instance.new("UISizeConstraint")
	controlsLimit.MaxSize = Vector2.new(470, 54)
	controlsLimit.Parent = controls
	_controlsBar = controls
	_controlsLimit = controlsLimit

	local cLayout = Instance.new("UIGridLayout")
	cLayout.FillDirection = Enum.FillDirection.Horizontal
	cLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	cLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	cLayout.CellPadding = UDim2.fromOffset(6, 6)
	cLayout.CellSize = UDim2.new(0.5, -6, 0, 46)
	cLayout.SortOrder = Enum.SortOrder.LayoutOrder
	cLayout.Parent = controls
	_controlsGrid = cLayout

	local againBtn = UIHelpers.createButton({
		parent = controls,
		name = "OpenAgainBtn",
		text = "Abrir outro",
		size = UDim2.new(0.40, -4, 0, 46),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.accentPink),
		textSize = UITheme.TEXT_SIZES.sm,
		onClick = function()
			if _lastEarnedPackId and _net then
				local ok = canClaimPack(_lastEarnedPackId)
				if ok then
					_net.sendIntent(Remotes.IntentTypes.OpenPack, {
						packId = _lastEarnedPackId,
						skipAnim = isAutoSkipEnabled(),
					})
				end
			end
		end,
	})
	againBtn.LayoutOrder = 1
	againBtn.ZIndex = 36
	_againBtn = againBtn

	local autoBtn = UIHelpers.createButton({
		parent = controls,
		name = "AutoOpenBtn",
		text = "Auto: OFF",
		size = UDim2.new(0.30, -4, 0, 46),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated),
		textSize = UITheme.TEXT_SIZES.sm,
		onClick = function()
			_autoOpen = not _autoOpen
			refreshControls()
			if _autoOpen and _canDismiss and _lastEarnedPackId and _net then
				local ok = canClaimPack(_lastEarnedPackId)
				if ok then
					_net.sendIntent(Remotes.IntentTypes.OpenPack, {
						packId = _lastEarnedPackId,
						skipAnim = isAutoSkipEnabled(),
					})
				else
					_autoOpen = false
					refreshControls()
				end
			end
		end,
	})
	autoBtn.LayoutOrder = 2
	autoBtn.ZIndex = 36
	_autoOpenBtn = autoBtn

	local albumBtn = UIHelpers.createButton({
		parent = controls,
		name = "ViewInAlbumBtn",
		text = "Ver no álbum",
		size = UDim2.new(0.50, -4, 0, 46),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated),
		textSize = UITheme.TEXT_SIZES.sm,
		onClick = function()
			_autoOpen = false
			if _hooks and _hooks.onViewInAlbum and _focusDefId then
				_hooks.onViewInAlbum(_focusDefId, _focusUid)
			end
			closeView("album")
		end,
	})
	albumBtn.LayoutOrder = 3
	albumBtn.ZIndex = 36
	albumBtn.Visible = false
	_albumBtn = albumBtn

	local closeBtn = UIHelpers.createButton({
		parent = controls,
		name = "ContinueBtn",
		text = "Continuar",
		size = UDim2.new(0.30, -4, 0, 46),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface),
		textSize = UITheme.TEXT_SIZES.sm,
		onClick = function()
			_autoOpen = false
			closeView(if _firstPackPrompt then "stage" else nil)
		end,
	})
	closeBtn.LayoutOrder = 4
	closeBtn.ZIndex = 36
	_closeBtn = closeBtn

	local holoFxBtn = UIHelpers.createButton({
		parent = backdrop,
		name = "HoloShineToggleBtn",
		text = "Brilho Holo: ON",
		size = UDim2.fromOffset(186, 44),
		position = UDim2.new(0.5, 0, 1, -72),
		anchorPoint = Vector2.new(0.5, 1),
		bgColor = Color3.fromRGB(58, 66, 84),
		textColor = Color3.fromRGB(242, 246, 252),
		borderColor = Color3.fromRGB(168, 182, 204),
		borderTransparency = 0.25,
		textSize = UITheme.TEXT_SIZES.sm,
		zIndex = 36,
		onClick = function()
			CardRenderer.setHoloShineEnabled(not CardRenderer.isHoloShineEnabled())
		end,
	})
	holoFxBtn.Visible = false
	_holoFxBtn = holoFxBtn

	-- Accessible skip: always-visible 44px target while the reveal animates (thumb zone, high contrast).
	local skipBtn = UIHelpers.createButton({
		parent = backdrop,
		name = "SkipRevealBtn",
		text = "Pular  ›",
		size = UDim2.fromOffset(132, 44),
		position = UDim2.new(0.5, 0, 1, -18),
		anchorPoint = Vector2.new(0.5, 1),
		bgColor = Color3.fromRGB(18, 21, 30),
		textColor = Color3.fromRGB(244, 246, 252),
		borderColor = Color3.fromRGB(120, 168, 240),
		borderTransparency = 0.3,
		textSize = UITheme.TEXT_SIZES.sm,
		zIndex = 37,
		onClick = requestSkip,
	})
	skipBtn.Visible = false
	_skipBtn = skipBtn

	_trove:Connect(UserInputService.InputBegan, function(input: InputObject, gameProcessed: boolean)
		if gameProcessed or not _isOpen or _canDismiss then
			return
		end
		local key = input.KeyCode
		if key == Enum.KeyCode.Space or key == Enum.KeyCode.Return or key == Enum.KeyCode.ButtonB then
			requestSkip()
		end
	end)

	rescaleStage()
	_trove:Connect(backdrop:GetPropertyChangedSignal("AbsoluteSize"), rescaleStage)
	local cam = workspace.CurrentCamera
	if cam then
		_trove:Connect(cam:GetPropertyChangedSignal("ViewportSize"), rescaleStage)
	end
	_trove:Add(CardRenderer.onHoloShineChanged(syncRevealHoloShine))

	_trove:Connect(UserInputService.InputChanged, function(input: InputObject)
		if _isOpen and #_holoLayers > 0 and (input.UserInputType == Enum.UserInputType.MouseMovement
			or input.UserInputType == Enum.UserInputType.Touch) then
			_holoInput = Vector2.new(input.Position.X, input.Position.Y)
			_holoInputAt = _animTime
		end
	end)

	_trove:Connect(RunService.RenderStepped, function(dt: number)
		if not _isOpen then
			return
		end
		_animTime += dt
		for _, grad in _activeSheens do
			if grad.Parent then
				grad.Offset = Vector2.new(math.sin(_animTime * 2.2) * 0.45, 0)
			end
		end
		for _, layer in _holoLayers do
			if not layer.front.Visible or not layer.film.Parent then
				continue
			end
			local target = math.sin(_animTime * 1.12) * 0.31
			local pointer = _holoInput
			local pos = layer.film.AbsolutePosition
			local size = layer.film.AbsoluteSize
			if pointer and _animTime - _holoInputAt < 2.0 and size.X > 1
				and pointer.Y >= pos.Y - size.Y * 0.22 and pointer.Y <= pos.Y + size.Y * 1.22
				and pointer.X >= pos.X - size.X * 0.40 and pointer.X <= pos.X + size.X * 1.40 then
				target = math.clamp((pointer.X - pos.X) / size.X - 0.5, -0.60, 0.60)
			end
			layer.x += (target - layer.x) * math.min(dt * 8, 1)
			layer.foil.Offset = Vector2.new(layer.x, 0)
			layer.foil.Rotation = -25 + layer.x * 24
			layer.edge.Transparency = 0.45 - math.abs(layer.x) * 0.21
		end
	end)

	_trove:Add(stateController.subscribe("packProgress", refreshControls))
	_trove:Add(stateController.subscribe("settings", refreshControls))

	if audioVfxController then
		_trove:Add(audioVfxController.onPackOpened(function(payload: any)
			PackOpeningView.playReveal(payload)
		end))
	end
end

function PackOpeningView.destroy(): ()
	_autoOpen = false
	closeView()
	if _trove then
		_trove:Clean()
		_trove = nil
	end
end

return PackOpeningView