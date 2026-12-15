--!strict
-- Decorates each cloned Player Plot with unified K-Pop Festival Stage architecture
-- without altering PlotTemplate contract tags, attributes, or DisplayFrame CFrames.

-- 2.03-preview "Backstage Live" stage palette (graphite / electric blue / champagne). Key names are
-- kept from 2.02; accentPink = electric blue, accentViolet = pearl, accentMint = teal,
-- accentCoral = warm champagne gold, accentGold = champagne.
local PALETTE = {
	signPlate = Color3.fromRGB(20, 23, 30), -- graphite sign plate for razor-sharp white text
	midnight = Color3.fromRGB(62, 66, 77), -- graphite stage deck
	graphite = Color3.fromRGB(40, 44, 54), -- pedestals & elevated panels
	graphiteLight = Color3.fromRGB(188, 166, 126), -- champagne brushed-metal trusses & collars
	obsidian = Color3.fromRGB(18, 20, 26), -- recessed card backings (makes art pop)
	textPrimary = Color3.fromRGB(255, 255, 255),
	textMuted = Color3.fromRGB(204, 208, 218),
	borderIdle = Color3.fromRGB(104, 112, 130),
	spotNeutral = Color3.fromRGB(255, 242, 224),
	accentPink = Color3.fromRGB(46, 118, 255), -- electric blue
	accentCyan = Color3.fromRGB(112, 182, 255), -- light electric blue
	accentViolet = Color3.fromRGB(226, 232, 244), -- pearl white
	accentMint = Color3.fromRGB(64, 206, 190), -- teal (variety only)
	accentCoral = Color3.fromRGB(255, 190, 110), -- warm champagne gold
	accentIce = Color3.fromRGB(150, 200, 255), -- ice blue
	accentGold = Color3.fromRGB(234, 202, 142), -- champagne
}

local STAGE_THEMES: { { primary: Color3, secondary: Color3 } } = {
	{ primary = PALETTE.accentPink, secondary = PALETTE.accentGold },
	{ primary = PALETTE.accentGold, secondary = PALETTE.accentPink },
	{ primary = PALETTE.accentIce, secondary = PALETTE.accentGold },
	{ primary = PALETTE.accentMint, secondary = PALETTE.accentGold },
	{ primary = PALETTE.accentPink, secondary = PALETTE.accentIce },
	{ primary = PALETTE.accentCoral, secondary = PALETTE.accentPink },
	{ primary = PALETTE.accentGold, secondary = PALETTE.accentMint },
	{ primary = PALETTE.accentCyan, secondary = PALETTE.accentViolet },
}

local PlotDecorator = {}

local function makeLocalPart(
	parent: Instance,
	origin: CFrame,
	name: string,
	localCF: CFrame,
	size: Vector3,
	color: Color3,
	material: Enum.Material?,
	canCollide: boolean?,
	transparency: number?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Locked = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Size = size
	p.CFrame = origin * localCF
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.CanCollide = if canCollide ~= nil then canCollide else false
	p.Transparency = transparency or 0
	p.CastShadow = false
	p.Parent = parent
	return p
end

local function createStageSignGui(
	part: BasePart,
	face: Enum.NormalId,
	kickerText: string,
	mainText: string,
	accent: Color3,
	mainColor: Color3,
	canvas: Vector2,
	kickerBounds: { min: number, max: number },
	mainBounds: { min: number, max: number }
): ()
	local gui = Instance.new("SurfaceGui")
	gui.Name = "StageSign_" .. face.Name
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = canvas
	gui.LightInfluence = 0.15
	gui.Brightness = 1.05
	gui.AlwaysOnTop = false
	gui.Adornee = part
	gui.Parent = part

	local bg = Instance.new("Frame")
	bg.Name = "SignPlate"
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = PALETTE.signPlate
	bg.BackgroundTransparency = 0.04
	bg.BorderSizePixel = 0
	bg.Parent = gui

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0.10, 0)
	pad.PaddingBottom = UDim.new(0.10, 0)
	pad.PaddingLeft = UDim.new(0.05, 0)
	pad.PaddingRight = UDim.new(0.05, 0)
	pad.Parent = bg

	local stroke = Instance.new("UIStroke")
	stroke.Color = accent
	stroke.Thickness = 3
	stroke.Transparency = 0.15
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = bg

	local accentBar = Instance.new("Frame")
	accentBar.Name = "AccentLine"
	accentBar.AnchorPoint = Vector2.new(0.5, 0)
	accentBar.Position = UDim2.fromScale(0.5, 0)
	accentBar.Size = UDim2.new(0.32, 0, 0, 4)
	accentBar.BackgroundColor3 = accent
	accentBar.BorderSizePixel = 0
	accentBar.Parent = bg

	local kickerLbl = Instance.new("TextLabel")
	kickerLbl.Name = "StageIdLabel"
	kickerLbl.Size = UDim2.fromScale(1, 0.34)
	kickerLbl.Position = UDim2.fromScale(0, 0.08)
	kickerLbl.BackgroundTransparency = 1
	kickerLbl.Text = kickerText
	kickerLbl.Font = Enum.Font.GothamBlack
	kickerLbl.TextScaled = true
	kickerLbl.TextTruncate = Enum.TextTruncate.AtEnd
	kickerLbl.TextColor3 = accent
	kickerLbl.Parent = bg

	local kickerConstraint = Instance.new("UITextSizeConstraint")
	kickerConstraint.MinTextSize = kickerBounds.min
	kickerConstraint.MaxTextSize = kickerBounds.max
	kickerConstraint.Parent = kickerLbl

	local mainLbl = Instance.new("TextLabel")
	mainLbl.Name = "OwnerLabel"
	mainLbl.Size = UDim2.fromScale(1, 0.54)
	mainLbl.Position = UDim2.fromScale(0, 0.44)
	mainLbl.BackgroundTransparency = 1
	mainLbl.Text = mainText
	mainLbl.Font = Enum.Font.GothamBold
	mainLbl.TextScaled = true
	mainLbl.TextTruncate = Enum.TextTruncate.AtEnd
	mainLbl.TextColor3 = mainColor
	mainLbl.Parent = bg

	local mainConstraint = Instance.new("UITextSizeConstraint")
	mainConstraint.MinTextSize = mainBounds.min
	mainConstraint.MaxTextSize = mainBounds.max
	mainConstraint.Parent = mainLbl
end

local function clearPreviousChildren(parent: Instance, names: { string }): ()
	for _, name in names do
		local child = parent:FindFirstChild(name)
		if child then
			child:Destroy()
		end
	end
end

local function decorateFloorAndCurbs(
	decor: Folder,
	origin: CFrame,
	floor: BasePart,
	theme: { primary: Color3, secondary: Color3 }
): ()
	-- Matte dark architectural stage deck (zero Marble bloom glare)
	floor.Color = PALETTE.midnight
	floor.Material = Enum.Material.Concrete

	-- Sleek brushed-metal perimeter curbs (replaces blazing 64-stud perimeter neon bars)
	makeLocalPart(decor, origin, "CurbLeft", CFrame.new(-33.72, 0.63, 0), Vector3.new(0.56, 0.26, 64), PALETTE.graphiteLight, Enum.Material.Metal)
	makeLocalPart(decor, origin, "CurbRight", CFrame.new(33.72, 0.63, 0), Vector3.new(0.56, 0.26, 64), PALETTE.graphiteLight, Enum.Material.Metal)
	makeLocalPart(decor, origin, "CurbFrontL", CFrame.new(-21.5, 0.63, 31.72), Vector3.new(24.4, 0.26, 0.56), PALETTE.graphiteLight, Enum.Material.Metal)
	makeLocalPart(decor, origin, "CurbFrontR", CFrame.new(21.5, 0.63, 31.72), Vector3.new(24.4, 0.26, 0.56), PALETTE.graphiteLight, Enum.Material.Metal)

	-- Subtle recessed corner & entrance threshold LED markers (punctual accents only)
	for _, side in { -1, 1 } do
		local c = if side < 0 then theme.primary else theme.secondary
		makeLocalPart(decor, origin, "CornerLedFrontZ_" .. tostring(side), CFrame.new(side * 33.72, 0.78, 29.0), Vector3.new(0.14, 0.06, 4.2), c, Enum.Material.Neon)
		makeLocalPart(decor, origin, "CornerLedFrontX_" .. tostring(side), CFrame.new(side * 31.0, 0.78, 31.72), Vector3.new(4.2, 0.06, 0.14), c, Enum.Material.Neon)
		makeLocalPart(decor, origin, "ThresholdLed_" .. tostring(side), CFrame.new(side * 10.6, 0.78, 31.72), Vector3.new(2.4, 0.06, 0.14), c, Enum.Material.Neon)
		makeLocalPart(decor, origin, "CornerLedRear_" .. tostring(side), CFrame.new(side * 33.72, 0.78, -28.0), Vector3.new(0.14, 0.06, 4.2), c, Enum.Material.Neon)
	end

	-- Cheerful theme-tinted pastel arrival carpet from Entrance Arch (+31.4) through Spawn (+27) to CollectPad (+19)
	local carpetColor = theme.primary:Lerp(Color3.fromRGB(248, 244, 255), 0.65)
	makeLocalPart(decor, origin, "StageWalkway", CFrame.new(0, 0.53, 24.1), Vector3.new(8.8, 0.06, 15.2), carpetColor, Enum.Material.SmoothPlastic)
	makeLocalPart(decor, origin, "WalkwayRailL", CFrame.new(-4.54, 0.55, 24.1), Vector3.new(0.28, 0.10, 15.2), PALETTE.graphiteLight, Enum.Material.Metal)
	makeLocalPart(decor, origin, "WalkwayRailR", CFrame.new(4.54, 0.55, 24.1), Vector3.new(0.28, 0.10, 15.2), PALETTE.graphiteLight, Enum.Material.Metal)
	for idx, gz in { 29.4, 24.2, 19.0 } do
		makeLocalPart(decor, origin, "WalkwayTickL_" .. tostring(idx), CFrame.new(-4.54, 0.61, gz), Vector3.new(0.12, 0.04, 1.3), theme.primary, Enum.Material.Neon)
		makeLocalPart(decor, origin, "WalkwayTickR_" .. tostring(idx), CFrame.new(4.54, 0.61, gz), Vector3.new(0.12, 0.04, 1.3), theme.secondary, Enum.Material.Neon)
	end
end

local function decorateBackdropAndTruss(
	decor: Folder,
	origin: CFrame,
	plotModel: Model,
	ownerName: string,
	plotIndex: number,
	theme: { primary: Color3, secondary: Color3 }
): ()
	local backdrop = plotModel:FindFirstChild("StageBackdrop")
	if backdrop and backdrop:IsA("BasePart") then
		backdrop.Color = PALETTE.midnight
		backdrop.Material = Enum.Material.SmoothPlastic
		clearPreviousChildren(backdrop, { "StageBanner_Back", "StageBanner_Front", "StageSign_Back", "StageSign_Front" })
	end

	local stageTrim = plotModel:FindFirstChild("StageTrim")
	if stageTrim and stageTrim:IsA("BasePart") then
		stageTrim.Color = PALETTE.graphiteLight
		stageTrim.Material = Enum.Material.Metal
	end

	-- Modular dark matte backdrop panels with vertical brushed-metal ribs & hairline LED accents
	for idx, px in { -28.2, -19.2, 19.2, 28.2 } do
		local outerPanel = makeLocalPart(decor, origin, "BackdropPanelOuter_" .. tostring(idx), CFrame.new(px, 5.3, -30.38), Vector3.new(8.2, 8.8, 0.24), PALETTE.graphite, Enum.Material.Slate)
		local foil = Instance.new("SurfaceGui")
		foil.Name = "GalleryFoilPanel"
		foil.Face = Enum.NormalId.Back
		foil.CanvasSize = Vector2.new(350, 380)
		foil.LightInfluence = 0.15
		foil.Brightness = 0.75
		foil.MaxDistance = 95
		foil.Parent = outerPanel

		local inset = Instance.new("Frame")
		inset.Position = UDim2.fromScale(0.08, 0.08)
		inset.Size = UDim2.fromScale(0.84, 0.84)
		inset.BackgroundColor3 = Color3.new(1, 1, 1)
		inset.BorderSizePixel = 0
		inset.Parent = foil
		local tint = if px < 0 then theme.primary else theme.secondary
		local wash = Instance.new("UIGradient")
		wash.Rotation = if px < 0 then 35 else 145
		wash.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, PALETTE.obsidian),
			ColorSequenceKeypoint.new(0.52, PALETTE.graphite:Lerp(tint, 0.32)),
			ColorSequenceKeypoint.new(1, PALETTE.obsidian),
		})
		wash.Parent = inset
	end
	for idx, px in { -9.6, 0, 9.6 } do
		makeLocalPart(decor, origin, "BackdropPanelLower_" .. tostring(idx), CFrame.new(px, 2.9, -30.38), Vector3.new(8.6, 4.0, 0.24), PALETTE.graphite, Enum.Material.Slate)
	end
	for idx, rx in { -32.9, -23.7, -14.7, 14.7, 23.7, 32.9 } do
		makeLocalPart(decor, origin, "BackdropRib_" .. tostring(idx), CFrame.new(rx, 5.5, -30.32), Vector3.new(0.48, 9.5, 0.42), PALETTE.graphiteLight, Enum.Material.Metal)
	end
	for idx, ax in { -32.4, -15.2, 15.2, 32.4 } do
		local c = if ax < 0 then theme.primary else theme.secondary
		makeLocalPart(decor, origin, "BackdropLed_" .. tostring(idx), CFrame.new(ax, 5.5, -30.18), Vector3.new(0.12, 7.6, 0.12), c, Enum.Material.Neon)
	end

	-- High-contrast StageBackdrop header sign (clean dark plate, readable from stage floor without bloom)
	local headerPlate = makeLocalPart(decor, origin, "BackdropHeaderSign", CFrame.new(0, 7.75, -30.28), Vector3.new(27.6, 3.6, 0.36), PALETTE.midnight, Enum.Material.SmoothPlastic)
	makeLocalPart(decor, origin, "BackdropHeaderRailTop", CFrame.new(0, 9.63, -30.26), Vector3.new(28.0, 0.18, 0.46), PALETTE.graphiteLight, Enum.Material.Metal)
	makeLocalPart(decor, origin, "BackdropHeaderRailBot", CFrame.new(0, 5.87, -30.26), Vector3.new(28.0, 0.18, 0.46), PALETTE.graphiteLight, Enum.Material.Metal)
	createStageSignGui(
		headerPlate,
		Enum.NormalId.Back,
		string.format("PALCO %02d  •  GALERIA DE PHOTOCARDS", plotIndex),
		ownerName,
		theme.primary,
		PALETTE.textPrimary,
		Vector2.new(1200, 220),
		{ min = 18, max = 30 },
		{ min = 28, max = 66 }
	)

	-- Overhead brushed-metal lighting truss with soft gallery spotlights (zero color washout on cards)
	for _, sx in { -32.5, 32.5 } do
		makeLocalPart(decor, origin, "TrussTower_" .. tostring(sx), CFrame.new(sx, 14.5, -31.25), Vector3.new(1.5, 8.2, 1.5), PALETTE.graphiteLight, Enum.Material.Metal, true)
	end
	for _, ix in { -14.7, 14.7 } do
		makeLocalPart(decor, origin, "TrussInnerPost_" .. tostring(ix), CFrame.new(ix, 14.5, -31.25), Vector3.new(0.9, 8.2, 0.9), PALETTE.graphiteLight, Enum.Material.Metal)
	end
	makeLocalPart(decor, origin, "TrussTopChord", CFrame.new(0, 18.45, -31.25), Vector3.new(67.0, 0.75, 1.4), PALETTE.graphiteLight, Enum.Material.Metal)
	makeLocalPart(decor, origin, "TrussBotChord", CFrame.new(0, 16.85, -31.25), Vector3.new(67.0, 0.65, 1.25), PALETTE.graphiteLight, Enum.Material.Metal)
	for idx, wx in { -24, -6, 6, 24 } do
		makeLocalPart(decor, origin, "TrussStrut_" .. tostring(idx), CFrame.new(wx, 17.65, -31.25), Vector3.new(0.42, 1.2, 0.85), PALETTE.graphiteLight, Enum.Material.Metal)
	end
	makeLocalPart(decor, origin, "TrussCenterAccent", CFrame.new(0, 18.92, -30.55), Vector3.new(14.0, 0.14, 0.16), theme.primary, Enum.Material.Neon)

	-- A stepped crown with an inset of the plot's accent color frames the gallery sign.
	local champagne = Color3.fromRGB(199, 164, 118)
	for _, side in { -1, 1 } do
		for level = 1, 3 do
			local x = side * (28 - level * 8)
			local y = 18.7 + level * 1.18
			local step = CFrame.new(x, y, -31.1)
			makeLocalPart(decor, origin, "GalleryCrownStep", step, Vector3.new(8.5, 3.2, 1.7), PALETTE.midnight, Enum.Material.Metal)
			makeLocalPart(decor, origin, "GalleryCrownRim", step * CFrame.new(0, 1.56, 0), Vector3.new(8.6, 0.24, 1.9), champagne, Enum.Material.Metal)
		end
	end
	makeLocalPart(decor, origin, "GalleryCrest", CFrame.new(0, 23.0, -30.8) * CFrame.Angles(0, 0, math.rad(45)),
		Vector3.new(3.0, 3.0, 1.4), champagne, Enum.Material.Metal)
	makeLocalPart(decor, origin, "GalleryCrestInset", CFrame.new(0, 23.0, -30.05) * CFrame.Angles(0, 0, math.rad(45)),
		Vector3.new(1.55, 1.55, 0.25), theme.primary, Enum.Material.Neon)

	for _, side in { -1, 1 } do
		local fixture = makeLocalPart(decor, origin, "GalleryEntranceFill_" .. tostring(side), CFrame.new(side * 7.3, 11.5, 20), Vector3.new(0.5, 0.25, 0.5), PALETTE.graphiteLight, Enum.Material.Metal)
		fixture.Transparency = 1
		local fill = Instance.new("PointLight")
		fill.Color = PALETTE.spotNeutral
		fill.Brightness = 1.1
		fill.Range = 42
		fill.Parent = fixture
	end

	local spotOffsets = { -22, -13, -4.5, 4.5, 13, 22 }
	for idx, lx in spotOffsets do
		makeLocalPart(decor, origin, "SpotHousing_" .. tostring(idx), CFrame.new(lx, 16.25, -29.85), Vector3.new(1.2, 0.65, 1.2), PALETTE.obsidian, Enum.Material.Metal)
		local lens = makeLocalPart(decor, origin, "SpotLens_" .. tostring(idx), CFrame.new(lx, 15.88, -29.85), Vector3.new(0.65, 0.14, 0.65), PALETTE.spotNeutral, Enum.Material.Neon)
		if idx == 1 or idx == 3 or idx == 4 or idx == 6 then
			local spot = Instance.new("SpotLight")
			spot.Color = PALETTE.spotNeutral
			spot.Brightness = 0.92
			spot.Range = 46
			spot.Angle = 78
			spot.Face = Enum.NormalId.Bottom
			spot.Shadows = false
			spot.Parent = lens
		else
			local fill = Instance.new("PointLight")
			fill.Color = PALETTE.spotNeutral
			fill.Brightness = 0.65
			fill.Range = 36
			fill.Shadows = false
			fill.Parent = lens
		end
	end
end

local function decorateEntranceArchAndFlanks(
	decor: Folder,
	origin: CFrame,
	ownerName: string,
	plotIndex: number,
	theme: { primary: Color3, secondary: Color3 }
): ()
	-- Unified Festival Entrance Arch (local Z = +31.4, clean 16.4-stud walk-through opening)
	for _, side in { -1, 1 } do
		local c = if side < 0 then theme.primary else theme.secondary
		makeLocalPart(decor, origin, "ArchPlinth_" .. tostring(side), CFrame.new(side * 8.75, 1.05, 31.4), Vector3.new(1.9, 1.1, 2.0), PALETTE.midnight, Enum.Material.Slate, true)
		makeLocalPart(decor, origin, "ArchPost_" .. tostring(side), CFrame.new(side * 8.75, 6.5, 31.4), Vector3.new(1.3, 10.6, 1.5), PALETTE.graphiteLight, Enum.Material.Metal, true)
		makeLocalPart(decor, origin, "ArchLedInlay_" .. tostring(side), CFrame.new(side * 8.06, 6.5, 31.4), Vector3.new(0.12, 7.2, 0.16), c, Enum.Material.Neon)
	end
	makeLocalPart(decor, origin, "ArchLintel", CFrame.new(0, 11.85, 31.4), Vector3.new(19.6, 0.65, 1.7), PALETTE.graphiteLight, Enum.Material.Metal)
	makeLocalPart(decor, origin, "ArchTopCap", CFrame.new(0, 14.55, 31.4), Vector3.new(19.6, 0.35, 1.4), PALETTE.graphiteLight, Enum.Material.Metal)
	makeLocalPart(decor, origin, "ArchCrestLed", CFrame.new(0, 14.78, 31.4), Vector3.new(6.4, 0.12, 0.18), theme.primary, Enum.Material.Neon)

	local archSign = makeLocalPart(decor, origin, "EntranceSign", CFrame.new(0, 13.2, 31.4), Vector3.new(18.4, 2.4, 0.95), PALETTE.midnight, Enum.Material.SmoothPlastic)
	local stageTag = string.format("PALCO %02d", plotIndex)
	createStageSignGui(
		archSign,
		Enum.NormalId.Back,
		stageTag,
		ownerName,
		theme.primary,
		PALETTE.textPrimary,
		Vector2.new(860, 180),
		{ min = 20, max = 38 },
		{ min = 24, max = 52 }
	)
	createStageSignGui(
		archSign,
		Enum.NormalId.Front,
		stageTag,
		"PRAÇA CENTRAL",
		theme.secondary,
		PALETTE.textMuted,
		Vector2.new(860, 180),
		{ min = 20, max = 36 },
		{ min = 20, max = 40 }
	)

	-- Flanking architectural audio-lighting columns & front corner bollards (well outside Slot columns +-22)
	for _, side in { -1, 1 } do
		local accent = if side < 0 then theme.primary else theme.secondary
		for idx, sz in { -18, 4 } do
			makeLocalPart(decor, origin, "SideColumn_" .. tostring(side) .. "_" .. tostring(idx), CFrame.new(side * 31.4, 3.1, sz), Vector3.new(1.8, 5.2, 2.0), PALETTE.obsidian, Enum.Material.SmoothPlastic, true)
			makeLocalPart(decor, origin, "SideColumnBase_" .. tostring(side) .. "_" .. tostring(idx), CFrame.new(side * 31.4, 0.62, sz), Vector3.new(2.0, 0.24, 2.2), PALETTE.graphiteLight, Enum.Material.Metal)
			makeLocalPart(decor, origin, "SideColumnCap_" .. tostring(side) .. "_" .. tostring(idx), CFrame.new(side * 31.4, 5.82, sz), Vector3.new(2.0, 0.24, 2.2), PALETTE.graphiteLight, Enum.Material.Metal)
			makeLocalPart(decor, origin, "SideColumnLed_" .. tostring(side) .. "_" .. tostring(idx), CFrame.new(side * 30.46, 3.1, sz), Vector3.new(0.12, 2.8, 0.14), accent, Enum.Material.Neon)
		end

		makeLocalPart(decor, origin, "CornerBollardPlinth_" .. tostring(side), CFrame.new(side * 31.0, 0.95, 27.5), Vector3.new(1.8, 0.9, 1.8), PALETTE.midnight, Enum.Material.Slate, true)
		makeLocalPart(decor, origin, "CornerBollardPost_" .. tostring(side), CFrame.new(side * 31.0, 3.8, 27.5), Vector3.new(0.55, 4.8, 0.55), PALETTE.graphiteLight, Enum.Material.Metal)
		makeLocalPart(decor, origin, "CornerBollardHood_" .. tostring(side), CFrame.new(side * 31.0, 6.35, 27.5), Vector3.new(1.15, 0.35, 1.15), PALETTE.obsidian, Enum.Material.Metal)
		makeLocalPart(decor, origin, "CornerBollardLed_" .. tostring(side), CFrame.new(side * 31.0, 6.08, 27.5), Vector3.new(0.85, 0.16, 0.85), accent, Enum.Material.Neon)
	end
end

local function decorateCollectPadAndSpawn(
	decor: Folder,
	plotModel: Model,
	theme: { primary: Color3, secondary: Color3 }
): ()
	-- Soft Gold (#FFD36C) CollectPad reward identity (neutral dark base + embedded gold rim + calm warm glow)
	local collectPad = plotModel:FindFirstChild("CollectPad")
	if collectPad and collectPad:IsA("BasePart") then
		collectPad.Color = PALETTE.midnight
		collectPad.Material = Enum.Material.SmoothPlastic
		collectPad.Transparency = 0

		clearPreviousChildren(collectPad, { "CollectBillboard", "CollectWarmLight", "CollectBurst", "CollectSparkles", "PointLight" })

		local padCF = collectPad.CFrame
		makeLocalPart(decor, padCF, "CollectFrameBase", CFrame.new(0, -0.08, 0), Vector3.new(11.2, 0.34, 6.2), PALETTE.graphite, Enum.Material.Metal)
		makeLocalPart(decor, padCF, "CollectGoldInlay", CFrame.new(0, 0.26, 0), Vector3.new(9.2, 0.03, 4.2), PALETTE.graphiteLight, Enum.Material.Metal)
		makeLocalPart(decor, padCF, "CollectGoldRimN", CFrame.new(0, 0.24, -2.55), Vector3.new(10.3, 0.08, 0.18), PALETTE.accentGold, Enum.Material.Neon)
		makeLocalPart(decor, padCF, "CollectGoldRimS", CFrame.new(0, 0.24, 2.55), Vector3.new(10.3, 0.08, 0.18), PALETTE.accentGold, Enum.Material.Neon)
		makeLocalPart(decor, padCF, "CollectGoldRimW", CFrame.new(-5.05, 0.24, 0), Vector3.new(0.18, 0.08, 5.28), PALETTE.accentGold, Enum.Material.Neon)
		makeLocalPart(decor, padCF, "CollectGoldRimE", CFrame.new(5.05, 0.24, 0), Vector3.new(0.18, 0.08, 5.28), PALETTE.accentGold, Enum.Material.Neon)

		local padLight = Instance.new("PointLight")
		padLight.Name = "CollectWarmLight"
		padLight.Color = PALETTE.accentGold
		padLight.Brightness = 0.65
		padLight.Range = 16
		padLight.Shadows = false
		padLight.Parent = collectPad

		-- Burst-only emitter (Rate = 0, Enabled = false) triggered exclusively by PlotVisualController on collect
		local burst = Instance.new("ParticleEmitter")
		burst.Name = "CollectBurst"
		burst.Enabled = false
		burst.Rate = 0
		burst.Texture = ""
		burst.Color = ColorSequence.new(PALETTE.accentGold, PALETTE.textPrimary)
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
		burst.Parent = collectPad

		local bbg = Instance.new("BillboardGui")
		bbg.Name = "CollectBillboard"
		bbg.Size = UDim2.fromScale(6.4, 1.55) -- 2.03: world-scaled (studs) so it never dominates small screens
		bbg.StudsOffset = Vector3.new(0, 3.8, 0)
		bbg.AlwaysOnTop = false
		bbg.MaxDistance = 70
		bbg.Adornee = collectPad
		bbg.Parent = collectPad

		local pill = Instance.new("TextLabel")
		pill.Name = "CollectLabel"
		pill.Size = UDim2.fromScale(1, 1)
		pill.BackgroundColor3 = PALETTE.signPlate
		pill.BackgroundTransparency = 0.08
		pill.Text = "Coletar"
		pill.Font = Enum.Font.GothamBold
		pill.TextScaled = true
		pill.TextTruncate = Enum.TextTruncate.AtEnd
		pill.TextColor3 = PALETTE.textMuted
		pill.BorderSizePixel = 0
		pill.Parent = bbg

		local pillPad = Instance.new("UIPadding")
		pillPad.PaddingTop = UDim.new(0, 6)
		pillPad.PaddingBottom = UDim.new(0, 6)
		pillPad.PaddingLeft = UDim.new(0, 12)
		pillPad.PaddingRight = UDim.new(0, 12)
		pillPad.Parent = pill

		local textLimit = Instance.new("UITextSizeConstraint")
		textLimit.MinTextSize = 9
		textLimit.MaxTextSize = 22
		textLimit.Parent = pill

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 10)
		corner.Parent = pill

		local pStroke = Instance.new("UIStroke")
		pStroke.Name = "CollectStroke"
		pStroke.Color = PALETTE.borderIdle
		pStroke.Thickness = 2
		pStroke.Transparency = 0.3
		pStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		pStroke.Parent = pill
	end

	-- Calm Spawn arrival pad (preserves Spawn CFrame, tags, and attributes)
	local spawnPart = plotModel:FindFirstChild("Spawn")
	if spawnPart and spawnPart:IsA("BasePart") then
		spawnPart.Color = PALETTE.graphite
		spawnPart.Material = Enum.Material.SmoothPlastic
		spawnPart.Transparency = 0.12

		local spawnCF = spawnPart.CFrame
		makeLocalPart(decor, spawnCF, "SpawnFrameBase", CFrame.new(0, -0.06, 0), Vector3.new(6.6, 0.24, 6.6), PALETTE.graphiteLight, Enum.Material.Metal)
		makeLocalPart(decor, spawnCF, "SpawnAccentFront", CFrame.new(0, 0.18, 3.16), Vector3.new(2.8, 0.05, 0.12), theme.primary, Enum.Material.Neon)
		makeLocalPart(decor, spawnCF, "SpawnAccentBack", CFrame.new(0, 0.18, -3.16), Vector3.new(2.8, 0.05, 0.12), theme.secondary, Enum.Material.Neon)
	end
end

local function decorateCardPedestals(
	decor: Folder,
	plotModel: Model,
	theme: { primary: Color3, secondary: Color3 }
): ()
	-- Museum-grade graphite/obsidian pedestals with brushed-metal collars & hairline front LED accent
	-- Preserves 100% of Slot & DisplayFrame CFrames, sizes, tags, and attributes.
	local slotsFolder = plotModel:FindFirstChild("Slots")
	if not slotsFolder then
		return
	end
	for _, slot in slotsFolder:GetChildren() do
		if slot:IsA("BasePart") then
			slot.Color = PALETTE.graphite
			slot.Material = Enum.Material.SmoothPlastic

			local displayFrame = slot:FindFirstChild("DisplayFrame")
			if displayFrame and displayFrame:IsA("BasePart") then
				displayFrame.Color = PALETTE.obsidian
				displayFrame.Material = Enum.Material.SmoothPlastic
			end

			local idxAttr = slot:GetAttribute("SlotIndex")
			local idxNum = if type(idxAttr) == "number" then idxAttr else 1
			local stripColor = if idxNum % 2 == 1 then theme.primary else theme.secondary
			local slotCF = slot.CFrame

			makeLocalPart(
				decor,
				slotCF,
				slot.Name .. "_BasePlinth",
				CFrame.new(0, -0.68, 0),
				Vector3.new(slot.Size.X + 0.36, 0.24, slot.Size.Z + 0.36),
				PALETTE.obsidian,
				Enum.Material.Slate
			)
			makeLocalPart(
				decor,
				slotCF,
				slot.Name .. "_MetalCollar",
				CFrame.new(0, 0.71, 0),
				Vector3.new(slot.Size.X + 0.22, 0.18, slot.Size.Z + 0.22),
				PALETTE.graphiteLight,
				Enum.Material.Metal
			)
			makeLocalPart(
				decor,
				slotCF,
				slot.Name .. "_FrontLed",
				CFrame.new(0, 0.56, slot.Size.Z * 0.5 + 0.03),
				Vector3.new(slot.Size.X - 0.55, 0.07, 0.06),
				stripColor,
				Enum.Material.Neon
			)
		end
	end
end

function PlotDecorator.decorate(plotModel: Model, ownerName: string, plotIndex: number): ()
	local floor = plotModel:FindFirstChild("Floor")
	if not floor or not floor:IsA("BasePart") then
		return
	end

	local existing = plotModel:FindFirstChild("StageDecor")
	if existing then
		existing:Destroy()
	end

	local decor = Instance.new("Folder")
	decor.Name = "StageDecor"
	decor.Parent = plotModel

	local theme = STAGE_THEMES[((plotIndex - 1) % #STAGE_THEMES) + 1]
	local origin = floor.CFrame -- Floor center at local (0, 0.5, 0); top surface at local Y = +0.5

	decorateFloorAndCurbs(decor, origin, floor, theme)
	decorateBackdropAndTruss(decor, origin, plotModel, ownerName, plotIndex, theme)
	decorateEntranceArchAndFlanks(decor, origin, ownerName, plotIndex, theme)
	decorateCollectPadAndSpawn(decor, plotModel, theme)
	decorateCardPedestals(decor, plotModel, theme)
end

return PlotDecorator
