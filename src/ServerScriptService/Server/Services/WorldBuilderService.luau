--!strict
-- Procedural 3D K-Pop Night Festival Collectors Plaza builder.
-- Art Direction: Muse circular focal stage + calm architectural circulation vs focal stage peaks.
-- Uses matte surfaces on walkable routes, brushed metal on trusses/structures, punctual acrylic
-- on card vitrines, calibrated twilight lighting/bloom, and real AssetManifest photocards.

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest") :: ModuleScript)
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig") :: ModuleScript)
local PacksConfig = require(Shared:WaitForChild("Config"):WaitForChild("PacksConfig") :: ModuleScript)
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types") :: ModuleScript)

type CardDefinition = Types.CardDefinition

local PLOT_RING_RADIUS = 124
local PLOT_FRONT_RADIUS = 92 -- 124 - (64 / 2)
local SPAWN_Z = 28

-- 2.03-preview "Backstage Live" color system: graphite structures, electric-blue LED accents and
-- champagne metal/warm light. Key names are kept from 2.02 so every builder keeps working:
-- accentMagenta = electric blue (Pacotes), accentCyan = light electric blue, accentGold = champagne (Álbum).
local PALETTE = {
	wayfinding = Color3.fromRGB(84, 156, 255), -- electric-blue wayfinding chevrons
	lawnGrass = Color3.fromRGB(56, 86, 72), -- deep cool festival lawn (neutral, never competes with stage)
	signPlate = Color3.fromRGB(20, 23, 30), -- graphite sign plate (high contrast for white/champagne text)
	midnight = Color3.fromRGB(62, 66, 77), -- graphite plaza tiles & decks
	graphite = Color3.fromRGB(40, 44, 54), -- booth bodies & elevated decks
	graphiteElevated = Color3.fromRGB(78, 84, 100), -- trim panels
	deepShadow = Color3.fromRGB(16, 18, 24), -- frames & recesses
	brushedMetal = Color3.fromRGB(188, 166, 126), -- champagne brushed metal trusses & frames
	satinSilver = Color3.fromRGB(206, 210, 220),
	textLight = Color3.fromRGB(255, 255, 255),
	textMuted = Color3.fromRGB(198, 204, 216),
	accentMagenta = Color3.fromRGB(46, 118, 255), -- electric blue (pack station / LED)
	accentCyan = Color3.fromRGB(112, 182, 255), -- light electric blue
	accentGold = Color3.fromRGB(234, 202, 142), -- champagne (album station / warm LED)
	warmNeutralLight = Color3.fromRGB(255, 234, 204),
	portraitLight = Color3.fromRGB(255, 244, 232),
	acrylicTint = Color3.fromRGB(188, 212, 255),
}

local WorldBuilderService = {}

local function makePart(props: {
	name: string,
	parent: Instance,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?,
	transparency: number?,
	canCollide: boolean?,
	shape: Enum.PartType?,
	castShadow: boolean?,
}): Part
	local part = Instance.new("Part")
	part.Name = props.name
	part.Anchored = true
	part.Locked = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Size = props.size
	part.CFrame = props.cframe
	part.Color = props.color
	part.Material = props.material or Enum.Material.SmoothPlastic
	part.Transparency = props.transparency or 0
	part.CanCollide = if props.canCollide ~= nil then props.canCollide else true
	part.CastShadow = if props.castShadow ~= nil then props.castShadow else true
	if props.shape then
		part.Shape = props.shape
	end
	part.Parent = props.parent
	return part
end

local function makeCylinder(props: {
	name: string,
	parent: Instance,
	radius: number,
	height: number,
	position: Vector3,
	color: Color3,
	material: Enum.Material?,
	transparency: number?,
	canCollide: boolean?,
	castShadow: boolean?,
}): Part
	-- Cylinder axis is X in Roblox; rotate 90 deg around Z so height runs along Y.
	return makePart({
		name = props.name,
		parent = props.parent,
		size = Vector3.new(props.height, props.radius * 2, props.radius * 2),
		cframe = CFrame.new(props.position) * CFrame.Angles(0, 0, math.rad(90)),
		color = props.color,
		material = props.material,
		transparency = props.transparency,
		canCollide = props.canCollide,
		castShadow = props.castShadow,
		shape = Enum.PartType.Cylinder,
	})
end

local function addSurfaceSign(
	part: BasePart,
	face: Enum.NormalId,
	title: string,
	subtitle: string?,
	accentColor: Color3,
	canvasSize: Vector2?,
	maxDistance: number?,
	iconText: string?
): SurfaceGui
	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignGui_" .. face.Name
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = canvasSize or Vector2.new(900, 220)
	gui.LightInfluence = 0.08
	gui.Brightness = 1.02
	gui.MaxDistance = maxDistance or 120
	gui.AlwaysOnTop = false
	gui.Adornee = part
	gui.Parent = part

	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = PALETTE.signPlate
	bg.BackgroundTransparency = 0.04
	bg.BorderSizePixel = 0
	bg.Parent = gui

	local stroke = Instance.new("UIStroke")
	stroke.Color = accentColor
	stroke.Thickness = 2
	stroke.Transparency = 0.48
	stroke.Parent = bg

	-- Top accent hairline inside sign
	local accentBar = Instance.new("Frame")
	accentBar.Size = UDim2.new(0.20, 0, 0, 5)
	accentBar.Position = UDim2.fromScale(0.40, 0.06)
	accentBar.BackgroundColor3 = accentColor
	accentBar.BorderSizePixel = 0
	accentBar.Parent = bg

	local displayTitle = if iconText then (iconText .. "  " .. title) else title

	local titleLbl = Instance.new("TextLabel")
	titleLbl.Size = if subtitle then UDim2.fromScale(0.92, 0.54) else UDim2.fromScale(0.92, 0.78)
	titleLbl.Position = if subtitle then UDim2.fromScale(0.04, 0.12) else UDim2.fromScale(0.04, 0.11)
	titleLbl.BackgroundTransparency = 1
	titleLbl.Text = displayTitle
	titleLbl.Font = Enum.Font.GothamBlack
	titleLbl.TextScaled = true
	titleLbl.TextColor3 = PALETTE.textLight
	titleLbl.Parent = bg

	local titleShadow = Instance.new("UIStroke")
	titleShadow.Color = PALETTE.deepShadow
	titleShadow.Thickness = 2
	titleShadow.Parent = titleLbl

	if subtitle then
		local subLbl = Instance.new("TextLabel")
		subLbl.Size = UDim2.fromScale(0.90, 0.24)
		subLbl.Position = UDim2.fromScale(0.05, 0.69)
		subLbl.BackgroundTransparency = 1
		subLbl.Text = subtitle
		subLbl.Font = Enum.Font.GothamBold
		subLbl.TextScaled = true
		subLbl.TextColor3 = accentColor
		subLbl.Parent = bg
	end

	return gui
end

local function addPhotocardFace(
	part: BasePart,
	face: Enum.NormalId,
	card: CardDefinition?,
	accentColor: Color3,
	maxDistance: number,
	canvasSize: Vector2?
): SurfaceGui
	local gui = Instance.new("SurfaceGui")
	gui.Name = "CardArtGui_" .. face.Name
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = canvasSize or Vector2.new(420, 630) -- Exact 2:3 vertical photocard ratio
	gui.LightInfluence = 0.08
	gui.Brightness = 1.05 -- Keeps idol artwork crystal-clear under stage lights
	gui.MaxDistance = maxDistance
	gui.AlwaysOnTop = false
	gui.Adornee = part
	gui.Parent = part

	local rootFrame = Instance.new("Frame")
	rootFrame.Size = UDim2.fromScale(1, 1)
	rootFrame.BackgroundColor3 = PALETTE.signPlate
	rootFrame.BorderSizePixel = 0
	rootFrame.Parent = gui

	local outerStroke = Instance.new("UIStroke")
	outerStroke.Color = accentColor
	outerStroke.Thickness = 6
	outerStroke.Transparency = 0.12
	outerStroke.Parent = rootFrame

	local pad = Instance.new("UIPadding")
	pad.PaddingTop = UDim.new(0.025, 0)
	pad.PaddingBottom = UDim.new(0.025, 0)
	pad.PaddingLeft = UDim.new(0.032, 0)
	pad.PaddingRight = UDim.new(0.032, 0)
	pad.Parent = rootFrame

	local artHolder = Instance.new("Frame")
	artHolder.Size = UDim2.fromScale(1, 0.78)
	artHolder.Position = UDim2.fromScale(0, 0)
	artHolder.BackgroundColor3 = if card
		then Color3.fromRGB(card.fallback.primaryColor.r, card.fallback.primaryColor.g, card.fallback.primaryColor.b)
		else PALETTE.graphite
	artHolder.BorderSizePixel = 0
	artHolder.ClipsDescendants = true
	artHolder.Parent = rootFrame

	local artCorner = Instance.new("UICorner")
	artCorner.CornerRadius = UDim.new(0.03, 0)
	artCorner.Parent = artHolder

	if card and not AssetManifest.isPlaceholderAsset(card.imageAssetId) then
		local img = Instance.new("ImageLabel")
		img.Size = UDim2.fromScale(1, 1)
		img.BackgroundTransparency = 1
		img.Image = card.imageAssetId
		img.ScaleType = Enum.ScaleType.Crop
		img.Parent = artHolder
	end

	-- Rarity badge in top-right corner
	local rarityBadge = Instance.new("TextLabel")
	rarityBadge.Size = UDim2.fromScale(0.36, 0.085)
	rarityBadge.Position = UDim2.fromScale(0.61, 0.03)
	rarityBadge.BackgroundColor3 = PALETTE.signPlate
	rarityBadge.BackgroundTransparency = 0.16
	rarityBadge.BorderSizePixel = 0
	rarityBadge.Text = if card then string.upper(card.rarity) else "RARE"
	rarityBadge.Font = Enum.Font.GothamBlack
	rarityBadge.TextScaled = true
	rarityBadge.TextColor3 = accentColor
	rarityBadge.Parent = artHolder

	local badgeCorner = Instance.new("UICorner")
	badgeCorner.CornerRadius = UDim.new(0.25, 0)
	badgeCorner.Parent = rarityBadge

	local badgeStroke = Instance.new("UIStroke")
	badgeStroke.Color = accentColor
	badgeStroke.Thickness = 2
	badgeStroke.Parent = rarityBadge

	-- Footer nameplate
	local footer = Instance.new("Frame")
	footer.Size = UDim2.fromScale(1, 0.19)
	footer.Position = UDim2.fromScale(0, 0.81)
	footer.BackgroundColor3 = PALETTE.signPlate
	footer.BorderSizePixel = 0
	footer.Parent = rootFrame

	local footerCorner = Instance.new("UICorner")
	footerCorner.CornerRadius = UDim.new(0.12, 0)
	footerCorner.Parent = footer

	local nameLbl = Instance.new("TextLabel")
	nameLbl.Size = UDim2.fromScale(0.92, 0.52)
	nameLbl.Position = UDim2.fromScale(0.04, 0.08)
	nameLbl.BackgroundTransparency = 1
	nameLbl.Text = if card then card.title else "KPOP PHOTOCARD"
	nameLbl.Font = Enum.Font.GothamBlack
	nameLbl.TextScaled = true
	nameLbl.TextTruncate = Enum.TextTruncate.AtEnd
	nameLbl.TextColor3 = PALETTE.textLight
	nameLbl.Parent = footer

	local groupLbl = Instance.new("TextLabel")
	groupLbl.Size = UDim2.fromScale(0.92, 0.32)
	groupLbl.Position = UDim2.fromScale(0.04, 0.62)
	groupLbl.BackgroundTransparency = 1
	groupLbl.Text = if card then string.upper(card.group) else "OFFICIAL"
	groupLbl.Font = Enum.Font.GothamBold
	groupLbl.TextScaled = true
	groupLbl.TextTruncate = Enum.TextTruncate.AtEnd
	groupLbl.TextColor3 = accentColor
	groupLbl.Parent = footer

	return gui
end

local function pickHeroCard(): CardDefinition?
	for _, rarity in { "Secret", "Mythic", "Legendary", "Epic" } do
		local list = AssetManifest.getActiveByRarity(rarity :: Types.RarityId)
		for _, card in list do
			if not AssetManifest.isPlaceholderAsset(card.imageAssetId) then
				return card
			end
		end
	end
	local allCards = AssetManifest.getAllActive()
	return allCards[1]
end

local function pickTopCardByGroup(groupName: string): CardDefinition?
	local rankMap: { [string]: number } = {
		Secret = 6,
		Mythic = 5,
		Legendary = 4,
		Epic = 3,
		Rare = 2,
		Common = 1,
	}
	local best: CardDefinition? = nil
	local bestRank = -1
	for _, card in AssetManifest.getAllActive() do
		if card.group == groupName and not AssetManifest.isPlaceholderAsset(card.imageAssetId) then
			local r = rankMap[card.rarity] or 0
			if r > bestRank then
				best = card
				bestRank = r
			end
		end
	end
	return best
end

local function pickDistinctGroupCards(preferredGroups: { string }, count: number): { CardDefinition }
	local picked: { CardDefinition } = {}
	local usedGroup: { [string]: boolean } = {}

	for _, groupName in preferredGroups do
		if #picked >= count then
			break
		end
		local card = pickTopCardByGroup(groupName)
		if card then
			table.insert(picked, card)
			usedGroup[groupName] = true
		end
	end

	if #picked < count then
		for _, groupName in AssetManifest.getGroups() do
			if #picked >= count then
				break
			end
			if not usedGroup[groupName] then
				local card = pickTopCardByGroup(groupName)
				if card then
					table.insert(picked, card)
					usedGroup[groupName] = true
				end
			end
		end
	end

	return picked
end

local function configureLighting(): ()
	Lighting.ClockTime = 17.6 -- 2.03: champagne golden-hour baseline (client DayNightController drives the cycle)
	Lighting.GeographicLatitude = 37.5 -- Seoul latitude
	Lighting.Brightness = 2.6
	Lighting.Ambient = Color3.fromRGB(122, 118, 126)
	Lighting.OutdoorAmbient = Color3.fromRGB(158, 148, 150)
	Lighting.ExposureCompensation = 0.12
	Lighting.ColorShift_Top = Color3.fromRGB(255, 220, 176)
	Lighting.ColorShift_Bottom = Color3.fromRGB(92, 96, 120)
	Lighting.GlobalShadows = true
	Lighting.EnvironmentDiffuseScale = 0.72
	Lighting.EnvironmentSpecularScale = 0.62

	for _, child in Lighting:GetChildren() do
		if
			child.Name == "KpopAtmosphere"
			or child.Name == "KpopBloom"
			or child.Name == "KpopColor"
			or child.Name == "KpopSunRays"
			or child.Name == "KpopSky"
		then
			child:Destroy()
		end
	end

	local sky = Instance.new("Sky")
	sky.Name = "KpopSky"
	sky.StarCount = 2400
	sky.CelestialBodiesShown = true
	sky.MoonAngularSize = 13
	sky.SunAngularSize = 18
	sky.Parent = Lighting

	local atmo = Instance.new("Atmosphere")
	atmo.Name = "KpopAtmosphere"
	atmo.Density = 0.14
	atmo.Offset = 0.22
	atmo.Color = Color3.fromRGB(228, 204, 176)
	atmo.Decay = Color3.fromRGB(104, 100, 124)
	atmo.Glare = 0.12
	atmo.Haze = 0.50
	atmo.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Name = "KpopBloom"
	bloom.Intensity = 0.16
	bloom.Size = 14
	bloom.Threshold = 1.45
	bloom.Parent = Lighting

	local colorCorr = Instance.new("ColorCorrectionEffect")
	colorCorr.Name = "KpopColor"
	colorCorr.Brightness = 0.04
	colorCorr.Contrast = 0.08
	colorCorr.Saturation = 0.12
	colorCorr.TintColor = Color3.fromRGB(255, 251, 246)
	colorCorr.Parent = Lighting
end

local function styleBaseAndSpawn(): ()
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		baseplate.Size = Vector3.new(720, 4, 720)
		baseplate.Position = Vector3.new(0, -2, 0)
		baseplate.Color = PALETTE.lawnGrass
		baseplate.Material = Enum.Material.Grass
	end

	local spawnLoc = Workspace:FindFirstChild("SpawnLocation")
	if spawnLoc and spawnLoc:IsA("SpawnLocation") then
		spawnLoc.Size = Vector3.new(8, 0.4, 8)
		spawnLoc.CFrame = CFrame.new(0, 0.55, SPAWN_Z) -- Default -Z LookVector faces straight toward (0, 0, 0)
		spawnLoc.Color = PALETTE.graphite
		spawnLoc.Material = Enum.Material.SmoothPlastic
		spawnLoc.Transparency = 1
		spawnLoc.CanCollide = false
	end
end

local function buildArchitecturalRing(
	parent: Instance,
	name: string,
	radius: number,
	y: number,
	segments: number,
	width: number,
	height: number,
	color: Color3,
	material: Enum.Material
): ()
	local segLen = (2 * math.pi * radius) / segments + 0.14
	for i = 1, segments do
		local a = ((i - 0.5) / segments) * (math.pi * 2)
		local pos = Vector3.new(math.cos(a) * radius, y, math.sin(a) * radius)
		local cf = CFrame.lookAt(pos, Vector3.new(0, y, 0))
		makePart({
			name = string.format("%s_%02d", name, i),
			parent = parent,
			size = Vector3.new(segLen, height, width),
			cframe = cf,
			color = color,
			material = material,
			canCollide = false,
			castShadow = false,
		})
	end
end

local function buildRecessedStepLeds(
	parent: Instance,
	name: string,
	radius: number,
	y: number,
	dashCount: number,
	dashLen: number,
	colorA: Color3,
	colorB: Color3,
	center: Vector3?
): ()
	local origin = center or Vector3.zero
	local lookTarget = Vector3.new(origin.X, y, origin.Z)
	for i = 1, dashCount do
		local a = ((i - 1) / dashCount) * (math.pi * 2)
		local pos = Vector3.new(origin.X + math.cos(a) * radius, y, origin.Z + math.sin(a) * radius)
		local cf = CFrame.lookAt(pos, lookTarget)
		makePart({
			name = string.format("%s_%02d", name, i),
			parent = parent,
			size = Vector3.new(dashLen, 0.10, 0.14),
			cframe = cf,
			color = if i % 2 == 0 then colorB else colorA,
			material = Enum.Material.Neon,
			canCollide = false,
			castShadow = false,
		})
	end
end

local function buildHeroPhotocardShowcase(parent: Instance): ()
	local heroCard = pickHeroCard()
	local centerPos = Vector3.new(0, 10.6, 0)

	local model = Instance.new("Model")
	model.Name = "HeroPhotocardShowcase"
	model.Parent = parent

	-- Core 2:3 vertical photocard slab (Back faces +Z toward Spawn, Front faces -Z)
	local core = makePart({
		name = "HeroCardCore",
		parent = model,
		size = Vector3.new(6.8, 10.2, 0.42),
		cframe = CFrame.new(centerPos),
		color = PALETTE.midnight,
		material = Enum.Material.SmoothPlastic,
		canCollide = false,
		castShadow = false,
	})
	model.PrimaryPart = core

	-- Both faces show the real high-rarity K-pop photocard with calibrated LightInfluence/Brightness
	addPhotocardFace(core, Enum.NormalId.Back, heroCard, PALETTE.accentGold, 240, Vector2.new(600, 900))
	addPhotocardFace(core, Enum.NormalId.Front, heroCard, PALETTE.accentGold, 240, Vector2.new(600, 900))

	-- Thin brushed-metal outer satin frame (wrapping edges without occluding SurfaceGuis)
	local frameThick = 0.34
	local frameDepth = 0.62
	local halfW = 3.4 + frameThick * 0.5
	local halfH = 5.1 + frameThick * 0.5

	makePart({
		name = "FrameTop",
		parent = model,
		size = Vector3.new(7.48, frameThick, frameDepth),
		cframe = CFrame.new(centerPos + Vector3.new(0, halfH, 0)),
		color = PALETTE.satinSilver,
		material = Enum.Material.Metal,
		canCollide = false,
		castShadow = false,
	})
	makePart({
		name = "FrameBottom",
		parent = model,
		size = Vector3.new(7.48, frameThick, frameDepth),
		cframe = CFrame.new(centerPos + Vector3.new(0, -halfH, 0)),
		color = PALETTE.brushedMetal,
		material = Enum.Material.Metal,
		canCollide = false,
		castShadow = false,
	})
	for _, side in { -1, 1 } do
		makePart({
			name = "FrameSide_" .. tostring(side),
			parent = model,
			size = Vector3.new(frameThick, 10.2, frameDepth),
			cframe = CFrame.new(centerPos + Vector3.new(side * halfW, 0, 0)),
			color = PALETTE.brushedMetal,
			material = Enum.Material.Metal,
			canCollide = false,
			castShadow = false,
		})
		-- Subtle Soft Gold collector flank trim
		makePart({
			name = "GoldFlankTrim_" .. tostring(side),
			parent = model,
			size = Vector3.new(0.14, 9.6, 0.14),
			cframe = CFrame.new(centerPos + Vector3.new(side * (halfW + 0.24), 0, 0)),
			color = PALETTE.accentGold,
			material = Enum.Material.Neon,
			canCollide = false,
			castShadow = false,
		})
	end

	-- Thin Soft Gold top & bottom hairline crown bars
	for _, vSide in { -1, 1 } do
		makePart({
			name = "GoldCapTrim_" .. tostring(vSide),
			parent = model,
			size = Vector3.new(5.2, 0.12, 0.18),
			cframe = CFrame.new(centerPos + Vector3.new(0, vSide * (halfH + 0.22), 0)),
			color = PALETTE.accentGold,
			material = Enum.Material.Neon,
			canCollide = false,
			castShadow = false,
		})
	end

	-- Subtle warm-gold hero rim light + calm collector sparkles
	local heroLight = Instance.new("PointLight")
	heroLight.Color = PALETTE.accentGold
	heroLight.Brightness = 0.8
	heroLight.Range = 18
	heroLight.Parent = core

	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "CollectorSparkles"
	emitter.Texture = ""
	emitter.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, PALETTE.accentGold),
		ColorSequenceKeypoint.new(0.5, PALETTE.textLight),
		ColorSequenceKeypoint.new(1, PALETTE.accentMagenta),
	})
	emitter.LightEmission = 0.75
	emitter.Rate = 3
	emitter.Speed = NumberRange.new(0.6, 1.8)
	emitter.Lifetime = NumberRange.new(1.4, 2.4)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.24),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Parent = core

	CollectionService:AddTag(model, "FloatingMonument")

	-- Single sleek circular brushed-metal collector halo ring with 4 subtle gold nodes
	local ringModel = Instance.new("Model")
	ringModel.Name = "HeroCollectorHalo"
	ringModel.Parent = parent

	local ringAnchor = makePart({
		name = "RingPivot",
		parent = ringModel,
		size = Vector3.new(0.5, 0.5, 0.5),
		cframe = CFrame.new(centerPos) * CFrame.Angles(math.rad(14), 0, math.rad(-10)),
		color = PALETTE.brushedMetal,
		transparency = 1,
		canCollide = false,
		castShadow = false,
	})
	ringModel.PrimaryPart = ringAnchor

	local ringRadius = 7.6
	local ringSegs = 20
	local segLen = (2 * math.pi * ringRadius) / ringSegs + 0.08
	local tiltCF = ringAnchor.CFrame
	for i = 1, ringSegs do
		local a = ((i - 0.5) / ringSegs) * (math.pi * 2)
		local localPos = Vector3.new(math.cos(a) * ringRadius, 0, math.sin(a) * ringRadius)
		local segLocalCF = CFrame.lookAt(localPos, Vector3.zero)
		local isAccentNode = (i % 5 == 0)
		makePart({
			name = string.format("HaloSeg_%02d", i),
			parent = ringModel,
			size = Vector3.new(segLen, if isAccentNode then 0.18 else 0.14, if isAccentNode then 0.24 else 0.18),
			cframe = tiltCF * segLocalCF,
			color = if isAccentNode then PALETTE.accentGold else PALETTE.brushedMetal,
			material = if isAccentNode then Enum.Material.Neon else Enum.Material.Metal,
			canCollide = false,
			castShadow = false,
		})
	end
	ringModel:SetAttribute("RingIndex", 1)
	CollectionService:AddTag(ringModel, "FloatingRing")
end

local function buildCentralPlaza(root: Folder): ()
	local plaza = Instance.new("Folder")
	plaza.Name = "CentralPlaza"
	plaza.Parent = root

	-- Calm matte Plaza floor discs (no continuous glaring neon rings around the whole plaza)
	makeCylinder({
		name = "PlazaOuterDisc",
		parent = plaza,
		radius = 50,
		height = 0.4,
		position = Vector3.new(0, 0.2, 0),
		color = PALETTE.midnight,
		material = Enum.Material.Concrete,
		castShadow = false,
	})
	makeCylinder({
		name = "PlazaInnerCourt",
		parent = plaza,
		radius = 34,
		height = 0.48,
		position = Vector3.new(0, 0.24, 0),
		color = PALETTE.graphite,
		material = Enum.Material.Slate,
		castShadow = false,
	})
	-- Subtle brushed-metal floor inlay trim (zero neon glare)
	buildArchitecturalRing(plaza, "PlazaOuterCurb", 49.7, 0.42, 40, 0.55, 0.12, PALETTE.brushedMetal, Enum.Material.Metal)
	buildArchitecturalRing(plaza, "PlazaInnerCurb", 34.0, 0.50, 32, 0.45, 0.10, PALETTE.brushedMetal, Enum.Material.Metal)

	-- Subtle architectural Spawn arrival pad at Z = +28 looking straight at (0,0,0)
	makeCylinder({
		name = "SpawnArrivalBase",
		parent = plaza,
		radius = 4.6,
		height = 0.12,
		position = Vector3.new(0, 0.50, SPAWN_Z),
		color = PALETTE.midnight,
		material = Enum.Material.SmoothPlastic,
		canCollide = false,
		castShadow = false,
	})
	makeCylinder({
		name = "SpawnArrivalRim",
		parent = plaza,
		radius = 4.85,
		height = 0.08,
		position = Vector3.new(0, 0.48, SPAWN_Z),
		color = PALETTE.brushedMetal,
		material = Enum.Material.Metal,
		canCollide = false,
		castShadow = false,
	})
	-- Two minimal cyan orientation chevron bars pointing forward toward the hero stage
	for _, zOff in { -3.2, -5.0 } do
		for _, side in { -1, 1 } do
			makePart({
				name = string.format("SpawnGuide_%d_%d", math.floor(math.abs(zOff)), side),
				parent = plaza,
				size = Vector3.new(1.5, 0.08, 0.18),
				cframe = CFrame.new(side * 0.55, 0.54, SPAWN_Z + zOff) * CFrame.Angles(0, side * math.rad(28), 0),
				color = PALETTE.accentCyan,
				material = Enum.Material.Neon,
				canCollide = false,
				castShadow = false,
			})
		end
	end

	-- =========================================================================
	-- TIER 1 (BASE): Wide dark circular steps & multi-tier focal stage platform
	-- =========================================================================
	makeCylinder({
		name = "StageStep1",
		parent = plaza,
		radius = 15.5,
		height = 0.7,
		position = Vector3.new(0, 0.75, 0),
		color = PALETTE.midnight,
		material = Enum.Material.Concrete,
	})
	buildArchitecturalRing(plaza, "StageStep1Nosing", 15.55, 1.07, 32, 0.24, 0.10, PALETTE.brushedMetal, Enum.Material.Metal)
	buildRecessedStepLeds(plaza, "StageStep1Led", 15.58, 0.96, 16, 2.2, PALETTE.accentMagenta, PALETTE.accentCyan)

	makeCylinder({
		name = "StageStep2",
		parent = plaza,
		radius = 12.2,
		height = 0.7,
		position = Vector3.new(0, 1.45, 0),
		color = PALETTE.graphite,
		material = Enum.Material.Slate,
	})
	buildArchitecturalRing(plaza, "StageStep2Nosing", 12.25, 1.77, 28, 0.24, 0.10, PALETTE.brushedMetal, Enum.Material.Metal)
	buildRecessedStepLeds(plaza, "StageStep2Led", 12.28, 1.66, 12, 2.0, PALETTE.accentCyan, PALETTE.accentMagenta)

	makeCylinder({
		name = "StageMainDeck",
		parent = plaza,
		radius = 9.0,
		height = 0.7,
		position = Vector3.new(0, 2.15, 0),
		color = PALETTE.graphite,
		material = Enum.Material.SmoothPlastic,
	})
	buildArchitecturalRing(plaza, "StageDeckNosing", 9.05, 2.47, 24, 0.26, 0.10, PALETTE.brushedMetal, Enum.Material.Metal)

	-- Elevated collector plinth centered on the stage deck
	makeCylinder({
		name = "CollectorPlinthBase",
		parent = plaza,
		radius = 4.5,
		height = 1.2,
		position = Vector3.new(0, 3.1, 0),
		color = PALETTE.midnight,
		material = Enum.Material.SmoothPlastic,
	})
	makeCylinder({
		name = "CollectorPlinthCollar",
		parent = plaza,
		radius = 4.62,
		height = 0.14,
		position = Vector3.new(0, 3.68, 0),
		color = PALETTE.accentGold,
		material = Enum.Material.Neon,
		canCollide = false,
		castShadow = false,
	})
	makeCylinder({
		name = "CollectorPlinthCap",
		parent = plaza,
		radius = 3.8,
		height = 0.22,
		position = Vector3.new(0, 3.82, 0),
		color = PALETTE.brushedMetal,
		material = Enum.Material.Metal,
	})

	-- 4 compact brushed-metal stage uplight fixtures angled toward the Hero Card
	for i = 1, 4 do
		local ang = math.rad((i - 1) * 90 + 45)
		local ux, uz = math.cos(ang) * 6.8, math.sin(ang) * 6.8
		local podCF = CFrame.lookAt(Vector3.new(ux, 2.75, uz), Vector3.new(0, 10.6, 0))
		makePart({
			name = "StageUplightPod_" .. tostring(i),
			parent = plaza,
			size = Vector3.new(0.85, 0.55, 1.1),
			cframe = podCF,
			color = PALETTE.brushedMetal,
			material = Enum.Material.Metal,
			canCollide = false,
		})
		local lens = makePart({
			name = "StageUplightLens_" .. tostring(i),
			parent = plaza,
			size = Vector3.new(0.55, 0.30, 0.14),
			cframe = podCF * CFrame.new(0, 0, -0.58),
			color = if i % 2 == 0 then PALETTE.accentCyan else PALETTE.accentMagenta,
			material = Enum.Material.Neon,
			canCollide = false,
			castShadow = false,
		})
		local upSpot = Instance.new("SpotLight")
		upSpot.Face = Enum.NormalId.Front
		upSpot.Angle = 55
		upSpot.Brightness = 2.0
		upSpot.Range = 28
		upSpot.Color = lens.Color
		upSpot.Parent = lens
	end

	-- =========================================================================
	-- TIER 2 (HERO COLLECTOR PIECE): Giant Collector Hero Photocard Showcase
	-- =========================================================================
	buildHeroPhotocardShowcase(plaza)

	-- =========================================================================
	-- TIER 3 (ARCHITECTURAL LIGHTING RIG & RHYTHM): Circular Truss & Rear Wall
	-- =========================================================================
	-- 4 brushed-metal festival truss towers at 45/135/225/315 deg (keeps Z=+28 sightline 100% open)
	local rigRadius = 18.5
	local rigHeight = 23.5
	for i = 1, 4 do
		local ang = math.rad((i - 1) * 90 + 45)
		local tx, tz = math.cos(ang) * rigRadius, math.sin(ang) * rigRadius
		local towerCF = CFrame.lookAt(Vector3.new(tx, 0, tz), Vector3.zero)

		-- Twin vertical brushed-metal chords
		for _, chordOff in { -0.85, 0.85 } do
			makePart({
				name = string.format("TrussTowerChord_%d_%d", i, if chordOff < 0 then 1 else 2),
				parent = plaza,
				size = Vector3.new(0.65, rigHeight, 0.65),
				cframe = towerCF * CFrame.new(chordOff, rigHeight * 0.5, 0),
				color = PALETTE.brushedMetal,
				material = Enum.Material.Metal,
			})
		end
		-- Structural horizontal cross-braces
		for b = 1, 5 do
			makePart({
				name = string.format("TrussTowerBrace_%d_%d", i, b),
				parent = plaza,
				size = Vector3.new(2.2, 0.36, 0.72),
				cframe = towerCF * CFrame.new(0, b * 4.2, 0),
				color = PALETTE.graphiteElevated,
				material = Enum.Material.Metal,
				canCollide = false,
			})
		end
		-- Matte tower plinth foot
		makePart({
			name = "TrussTowerFoot_" .. tostring(i),
			parent = plaza,
			size = Vector3.new(3.0, 1.0, 2.4),
			cframe = towerCF * CFrame.new(0, 0.9, 0),
			color = PALETTE.midnight,
			material = Enum.Material.Concrete,
		})
	end

	-- Overhead Circular Brushed-Metal Truss Rig with rhythmic dark panels + alternating LED modules
	local rigSegs = 16
	local rigSegLen = (2 * math.pi * rigRadius) / rigSegs + 0.15
	for i = 1, rigSegs do
		local a = ((i - 0.5) / rigSegs) * (math.pi * 2)
		local pos = Vector3.new(math.cos(a) * rigRadius, rigHeight, math.sin(a) * rigRadius)
		local segCF = CFrame.lookAt(pos, Vector3.new(0, rigHeight, 0))

		-- Upper & lower brushed-metal truss chords
		makePart({
			name = string.format("RigTopChord_%02d", i),
			parent = plaza,
			size = Vector3.new(rigSegLen, 0.55, 1.5),
			cframe = segCF * CFrame.new(0, 0.85, 0),
			color = PALETTE.brushedMetal,
			material = Enum.Material.Metal,
			canCollide = false,
			castShadow = false,
		})
		makePart({
			name = string.format("RigBottomChord_%02d", i),
			parent = plaza,
			size = Vector3.new(rigSegLen, 0.55, 1.5),
			cframe = segCF * CFrame.new(0, -0.85, 0),
			color = PALETTE.brushedMetal,
			material = Enum.Material.Metal,
			canCollide = false,
			castShadow = false,
		})

		-- Rhythmic alternation: dark negative-space architectural baffle vs compact LED module
		if i % 2 == 1 then
			makePart({
				name = string.format("RigDarkPanel_%02d", i),
				parent = plaza,
				size = Vector3.new(rigSegLen - 0.7, 1.35, 0.9),
				cframe = segCF,
				color = PALETTE.midnight,
				material = Enum.Material.SmoothPlastic,
				canCollide = false,
				castShadow = false,
			})
		else
			local isMagenta = (i % 4 == 0)
			local modColor = if isMagenta then PALETTE.accentMagenta else PALETTE.accentCyan
			makePart({
				name = string.format("RigModuleHousing_%02d", i),
				parent = plaza,
				size = Vector3.new(rigSegLen * 0.52, 1.2, 1.1),
				cframe = segCF,
				color = PALETTE.graphite,
				material = Enum.Material.Metal,
				canCollide = false,
				castShadow = false,
			})
			local ledModule = makePart({
				name = string.format("RigLedModule_%02d", i),
				parent = plaza,
				size = Vector3.new(rigSegLen * 0.42, 0.34, 1.24),
				cframe = segCF,
				color = modColor,
				material = Enum.Material.Neon,
				canCollide = false,
				castShadow = false,
			})
			-- Focus dramatic stage SpotLights on back & side segments (peaks behind/around stage)
			if math.sin(a) <= 0.25 then
				local spot = Instance.new("SpotLight")
				spot.Face = Enum.NormalId.Bottom
				spot.Angle = 68
				spot.Brightness = 2.6
				spot.Range = 46
				spot.Color = modColor
				spot.Parent = ledModule
			end
		end
	end

	-- Rear Stage Architectural Light-Wall (behind the stage at Z = -16.5, facing Spawn at +Z)
	-- Concentrates concert peaks behind the hero photocard with deliberate dark architectural gaps
	local rearAngles = { 244, 270, 296 }
	for bIdx, deg in rearAngles do
		local a = math.rad(deg)
		local rPos = Vector3.new(math.cos(a) * 16.5, 0, math.sin(a) * 16.5)
		local bayCF = CFrame.lookAt(rPos, Vector3.zero) * CFrame.Angles(0, math.pi, 0) -- +Z faces stage/spawn

		-- Recessed LED panels echo the angular foil pattern used on packs.
		local bay = makePart({
			name = "RearStageBay_" .. tostring(bIdx),
			parent = plaza,
			size = Vector3.new(6.8, 17.0, 0.9),
			cframe = bayCF * CFrame.new(0, 9.6, 0),
			color = PALETTE.midnight,
			material = Enum.Material.SmoothPlastic,
			canCollide = false,
		})
		-- Brushed-metal structural frame ribs
		for _, sx in { -3.55, 3.55 } do
			makePart({
				name = string.format("RearBayRib_%d_%d", bIdx, if sx < 0 then 1 else 2),
				parent = plaza,
				size = Vector3.new(0.45, 17.6, 1.2),
				cframe = bayCF * CFrame.new(sx, 9.6, 0),
				color = PALETTE.brushedMetal,
				material = Enum.Material.Metal,
				canCollide = false,
			})
		end
		local barColor = if bIdx == 2 then PALETTE.accentGold else PALETTE.accentMagenta
		local screen = Instance.new("SurfaceGui")
		screen.Name = "FoilScenography"
		screen.Face = Enum.NormalId.Back
		screen.CanvasSize = Vector2.new(280, 700)
		screen.LightInfluence = 0
		screen.Brightness = 0.82
		screen.MaxDistance = 170
		screen.Parent = bay

		local panel = Instance.new("Frame")
		panel.AnchorPoint = Vector2.new(0.5, 0.5)
		panel.Position = UDim2.fromScale(0.5, 0.5)
		panel.Size = UDim2.fromScale(0.92, 0.95)
		panel.BackgroundColor3 = Color3.new(1, 1, 1)
		panel.BorderSizePixel = 0
		panel.ClipsDescendants = true
		panel.Parent = screen
		local wash = Instance.new("UIGradient")
		wash.Rotation = 135
		wash.Color = ColorSequence.new(PALETTE.deepShadow, PALETTE.midnight:Lerp(barColor, 0.27))
		wash.Parent = panel
		for i = 1, 5 do
			local ribbon = Instance.new("Frame")
			ribbon.Name = "FoilRibbon_" .. tostring(i)
			ribbon.AnchorPoint = Vector2.new(0.5, 0.5)
			ribbon.Position = UDim2.fromScale(0.5, 0.14 + i * 0.12)
			ribbon.Size = UDim2.fromScale(1.1, if i % 2 == 0 then 0.028 else 0.008)
			ribbon.Rotation = if bIdx == 3 then -34 else 34
			ribbon.BackgroundColor3 = barColor
			ribbon.BackgroundTransparency = if bIdx == 2 then 0.72 else 0.48
			ribbon.BorderSizePixel = 0
			ribbon.Parent = panel
		end
		for _, bx in { -2.85, 2.85 } do
			makePart({
				name = string.format("RearLedBar_%d_%d", bIdx, math.floor(bx + 3)),
				parent = plaza,
				size = Vector3.new(0.10, 11.0, 0.18),
				cframe = bayCF * CFrame.new(bx, 9.8, 0.52),
				color = barColor,
				material = Enum.Material.Neon,
				canCollide = false,
				castShadow = false,
			})
		end
	end

	-- Rear stage focal glow light (peaks behind the Hero Photocard for dramatic rim depth)
	local rearPeakAnchor = makePart({
		name = "RearStagePeakLight",
		parent = plaza,
		size = Vector3.new(1, 1, 1),
		cframe = CFrame.new(0, 12.5, -13.5),
		color = PALETTE.accentMagenta,
		transparency = 1,
		canCollide = false,
		castShadow = false,
	})
	local rearPeak = Instance.new("PointLight")
	rearPeak.Color = PALETTE.accentMagenta
	rearPeak.Brightness = 1.75
	rearPeak.Range = 32
	rearPeak.Parent = rearPeakAnchor

	-- Crisp Overhead Stage Marquee mounted cleanly on the rear/upper truss facing Spawn (+Z)
	local marquee = makePart({
		name = "ArenaMarqueeBoard",
		parent = plaza,
		size = Vector3.new(26, 4.4, 0.9),
		cframe = CFrame.new(0, 21.4, -15.4),
		color = PALETTE.midnight,
		material = Enum.Material.SmoothPlastic,
		canCollide = false,
	})
	-- Back face points +Z (straight toward Spawn); Front face points -Z
	addSurfaceSign(
		marquee,
		Enum.NormalId.Back,
		"KPOP CARDS ARENA",
		"SUA COLEÇÃO • SEU PALCO",
		PALETTE.accentMagenta,
		Vector2.new(1200, 230),
		180,
		"★"
	)
	addSurfaceSign(
		marquee,
		Enum.NormalId.Front,
		"KPOP CARDS ARENA",
		"SUA COLEÇÃO • SEU PALCO",
		PALETTE.accentCyan,
		Vector2.new(1200, 230),
		180,
		"★"
	)

	-- Soft Neutral Front Fill Lights near the front approach & spawn so steps, avatars,
	-- and nearby booths read cleanly without silhouette washout
	for _, fx in { -10.5, 10.5 } do
		local fillFixture = makePart({
			name = "FrontFillFixture_" .. tostring(if fx < 0 then 1 else 2),
			parent = plaza,
			size = Vector3.new(1.2, 0.5, 1.2),
			cframe = CFrame.lookAt(Vector3.new(fx, 19.5, 17.5), Vector3.new(fx * 0.4, 1.0, 24.0)),
			color = PALETTE.brushedMetal,
			material = Enum.Material.Metal,
			canCollide = false,
			castShadow = false,
		})
		local fillSpot = Instance.new("SpotLight")
		fillSpot.Face = Enum.NormalId.Front
		fillSpot.Angle = 86
		fillSpot.Brightness = 2.1
		fillSpot.Range = 60
		fillSpot.Color = PALETTE.warmNeutralLight
		fillSpot.Parent = fillFixture
		local floorFill = Instance.new("PointLight")
		floorFill.Name = "PlazaFloorFill"
		floorFill.Brightness = 0.9
		floorFill.Range = 48
		floorFill.Color = PALETTE.warmNeutralLight
		floorFill.Parent = fillFixture
	end
end

local function buildRadialWalkways(root: Folder): ()
	local walkways = Instance.new("Folder")
	walkways.Name = "RadialWalkways"
	walkways.Parent = root

	-- Calm dark Ring Road connecting all 8 plots (matte Concrete + brushed-metal curbs, NO continuous neon rings!)
	buildArchitecturalRing(walkways, "RingRoadInnerCurb", 76, 0.20, 48, 0.45, 0.14, PALETTE.brushedMetal, Enum.Material.Metal)
	buildArchitecturalRing(walkways, "RingRoadOuterCurb", 86, 0.20, 48, 0.45, 0.14, PALETTE.brushedMetal, Enum.Material.Metal)
	local ringSegments = 32
	local segLen = (2 * math.pi * 81) / ringSegments + 1.2
	for i = 1, ringSegments do
		local a = ((i - 0.5) / ringSegments) * (math.pi * 2)
		local pos = Vector3.new(math.cos(a) * 81, 0.08, math.sin(a) * 81)
		makePart({
			name = string.format("RingRoadTile_%02d", i),
			parent = walkways,
			size = Vector3.new(segLen, 0.16, 10),
			cframe = CFrame.lookAt(pos, Vector3.new(0, 0.08, 0)),
			color = PALETTE.midnight,
			material = Enum.Material.Concrete,
			castShadow = false,
		})
	end

	-- 8 Calm Matte Radial Walkways from Plaza edge (r=49) to each Plot front edge (r=92)
	local walkStart = 49
	local walkLen = PLOT_FRONT_RADIUS - walkStart
	local midR = walkStart + walkLen * 0.5
	for i = 1, GameConfig.MAX_PLAYERS do
		local angle = ((i - 1) / GameConfig.MAX_PLAYERS) * (math.pi * 2)
		local dir = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local baseCF = CFrame.lookAt(dir * midR + Vector3.new(0, 0.16, 0), dir * PLOT_RING_RADIUS + Vector3.new(0, 0.16, 0))

		-- Matte dark slate walkway
		makePart({
			name = string.format("Walkway_%02d", i),
			parent = walkways,
			size = Vector3.new(12, 0.24, walkLen + 2),
			cframe = baseCF,
			color = PALETTE.midnight,
			material = Enum.Material.Slate,
			castShadow = false,
		})
		-- Calm graphite center path lane
		makePart({
			name = string.format("WalkwayLane_%02d", i),
			parent = walkways,
			size = Vector3.new(5.2, 0.26, walkLen + 1),
			cframe = baseCF,
			color = PALETTE.graphite,
			material = Enum.Material.SmoothPlastic,
			canCollide = false,
			castShadow = false,
		})
		-- Sleek brushed-metal edge curbs (NO full-length glaring neon rails!)
		for _, side in { -1, 1 } do
			makePart({
				name = string.format("WalkwayCurb_%02d_%d", i, side),
				parent = walkways,
				size = Vector3.new(0.42, 0.30, walkLen + 1.5),
				cframe = baseCF * CFrame.new(side * 6.1, 0.04, 0),
				color = PALETTE.brushedMetal,
				material = Enum.Material.Metal,
				canCollide = false,
				castShadow = false,
			})
		end

		-- Recessed Navigation Cyan threshold markers ONLY at Plaza exit (r=50.5) & Plot entry (r=89.5)
		for tIdx, radiusMark in { 50.5, 89.5 } do
			local markCF = CFrame.lookAt(
				dir * radiusMark + Vector3.new(0, 0.30, 0),
				dir * PLOT_RING_RADIUS + Vector3.new(0, 0.30, 0)
			)
			-- Recessed horizontal threshold bar
			makePart({
				name = string.format("ThresholdBar_%02d_%d", i, tIdx),
				parent = walkways,
				size = Vector3.new(6.8, 0.08, 0.22),
				cframe = markCF,
				color = PALETTE.accentCyan,
				material = Enum.Material.Neon,
				canCollide = false,
				castShadow = false,
			})
			-- Subtle floor chevron pointing toward the plot
			for _, side in { -1, 1 } do
				makePart({
					name = string.format("ThresholdChevron_%02d_%d_%d", i, tIdx, side),
					parent = walkways,
					size = Vector3.new(1.4, 0.08, 0.16),
					cframe = markCF * CFrame.new(side * 0.52, 0.01, -1.2) * CFrame.Angles(0, side * math.rad(28), 0),
					color = PALETTE.accentCyan,
					material = Enum.Material.Neon,
					canCollide = false,
					castShadow = false,
				})
			end
		end

		-- Sleek architectural bollard light pair halfway down each walkway (calm downward pools)
		for _, side in { -1, 1 } do
			local postCF = baseCF * CFrame.new(side * 7.4, 0, -2)
			makePart({
				name = string.format("WalkwayBollard_%02d_%d", i, side),
				parent = walkways,
				size = Vector3.new(0.65, 5.2, 0.65),
				cframe = postCF * CFrame.new(0, 2.6, 0),
				color = PALETTE.brushedMetal,
				material = Enum.Material.Metal,
			})
			local cap = makePart({
				name = string.format("WalkwayBollardCap_%02d_%d", i, side),
				parent = walkways,
				size = Vector3.new(0.76, 0.22, 0.76),
				cframe = postCF * CFrame.new(0, 5.25, 0),
				color = PALETTE.accentCyan,
				material = Enum.Material.Neon,
				canCollide = false,
				castShadow = false,
			})
			local light = Instance.new("PointLight")
			light.Color = PALETTE.warmNeutralLight
			light.Brightness = 0.85
			light.Range = 20
			light.Parent = cap
		end
	end
end

local function attachPlazaPrompt(parent: BasePart, tag: string, objectText: string, actionText: string): ()
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = tag
	prompt.ActionText = actionText
	prompt.ObjectText = objectText
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 12
	prompt.RequiresLineOfSight = false
	prompt.Parent = parent
	CollectionService:AddTag(prompt, tag)
end

local function addBoosterPackFace(part: BasePart, face: Enum.NormalId, packId: string): ()
	local pack = PacksConfig.get(packId)
	if not pack then
		return
	end
	local accent = Color3.fromRGB(pack.accentColor.r, pack.accentColor.g, pack.accentColor.b)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "BoosterPackFace_" .. packId
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(400, 600)
	gui.LightInfluence = 0
	gui.Brightness = 1.05
	gui.MaxDistance = 95
	gui.Adornee = part
	gui.Parent = part

	local resolvedArt = PacksConfig.resolveImageAssetId(packId, RunService:IsStudio())

	local root = Instance.new("Frame")
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = accent
	root.BorderSizePixel = 0
	root.Parent = gui

	local grad = Instance.new("UIGradient")
	grad.Rotation = 35
	grad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, accent:Lerp(Color3.new(0, 0, 0), 0.45)),
		ColorSequenceKeypoint.new(0.45, accent:Lerp(Color3.new(1, 1, 1), 0.25)),
		ColorSequenceKeypoint.new(1, accent:Lerp(Color3.new(0, 0, 0), 0.58)),
	})
	grad.Parent = root

	for _, yScale in { 0, 1 } do
		local crimp = Instance.new("Frame")
		crimp.Size = UDim2.new(1, 0, 0, 36)
		crimp.AnchorPoint = Vector2.new(0, yScale)
		crimp.Position = UDim2.fromScale(0, yScale)
		crimp.BackgroundColor3 = Color3.fromRGB(224, 230, 246)
		crimp.BackgroundTransparency = 0.2
		crimp.BorderSizePixel = 0
		crimp.Parent = root
	end

	local plate = Instance.new("Frame")
	plate.AnchorPoint = Vector2.new(0.5, 0.5)
	plate.Position = UDim2.fromScale(0.5, 0.5)
	plate.Size = UDim2.fromScale(0.84, 0.72)
	plate.BackgroundColor3 = PALETTE.signPlate
	plate.BackgroundTransparency = 0.14
	plate.BorderSizePixel = 0
	plate.Parent = root
	local pCorner = Instance.new("UICorner")
	pCorner.CornerRadius = UDim.new(0, 18)
	pCorner.Parent = plate
	local pStroke = Instance.new("UIStroke")
	pStroke.Color = accent
	pStroke.Thickness = 4
	pStroke.Parent = plate

	local brand = Instance.new("TextLabel")
	brand.Size = UDim2.new(1, -24, 0, 48)
	brand.Position = UDim2.fromOffset(12, 26)
	brand.BackgroundTransparency = 1
	brand.Text = "KPOP CARDS"
	brand.Font = Enum.Font.GothamBlack
	brand.TextSize = 34
	brand.TextColor3 = Color3.new(1, 1, 1)
	brand.Parent = plate

	local emblem = Instance.new("TextLabel")
	emblem.Size = UDim2.new(1, 0, 0, 120)
	emblem.Position = UDim2.fromOffset(0, 96)
	emblem.BackgroundTransparency = 1
	emblem.Text = "✦"
	emblem.Font = Enum.Font.GothamBlack
	emblem.TextSize = 96
	emblem.TextColor3 = accent:Lerp(Color3.new(1, 1, 1), 0.3)
	emblem.Parent = plate

	local title = Instance.new("TextLabel")
	title.Size = UDim2.new(1, -24, 0, 96)
	title.Position = UDim2.new(0, 12, 1, -150)
	title.BackgroundTransparency = 1
	title.Text = string.upper(pack.displayName)
	title.Font = Enum.Font.GothamBlack
	title.TextScaled = true
	title.TextWrapped = true
	title.TextColor3 = Color3.new(1, 1, 1)
	title.Parent = plate
	local tc = Instance.new("UITextSizeConstraint")
	tc.MinTextSize = 20
	tc.MaxTextSize = 36
	tc.Parent = title

	local tier = Instance.new("TextLabel")
	tier.Size = UDim2.new(0.75, 0, 0, 36)
	tier.AnchorPoint = Vector2.new(0.5, 1)
	tier.Position = UDim2.new(0.5, 0, 1, -20)
	tier.BackgroundColor3 = accent
	tier.BorderSizePixel = 0
	tier.Text = pack.tierTag or "PACK"
	tier.Font = Enum.Font.GothamBlack
	tier.TextSize = 20
	tier.TextColor3 = PALETTE.midnight
	tier.Parent = plate
	local tCorner = Instance.new("UICorner")
	tCorner.CornerRadius = UDim.new(0, 18)
	tCorner.Parent = tier

	if resolvedArt ~= "" then
		-- 2.03-preview: optional PNG art draws above the native face; if the texture is missing the
		-- native face stays visible (production uses imageAssetId = "" and only the native face).
		local img = Instance.new("ImageLabel")
		img.Name = "BoosterPngArt"
		img.Size = UDim2.fromScale(1, 1)
		img.BackgroundTransparency = 1
		img.ScaleType = Enum.ScaleType.Fit
		img.Image = resolvedArt
		img.ZIndex = 10
		img.Parent = gui
	end
end

-- Booth 1: Pack Shop — Boutique Card Showcase Pavilion with illuminated acrylic-glass vitrines
local function buildPackShopBooth(parent: Instance, cf: CFrame): ()
	local folder = Instance.new("Folder")
	folder.Name = "PackShopKiosk"
	folder.Parent = parent

	local accent = PALETTE.accentMagenta
	-- Matte dark concrete plinth + recessed front threshold strip
	makePart({ name = "Deck", parent = folder, size = Vector3.new(16, 0.7, 10), cframe = cf * CFrame.new(0, 0.35, 0), color = PALETTE.midnight, material = Enum.Material.Concrete })
	makePart({ name = "DeckCurb", parent = folder, size = Vector3.new(16.3, 0.14, 10.3), cframe = cf * CFrame.new(0, 0.72, 0), color = PALETTE.brushedMetal, material = Enum.Material.Metal, canCollide = false })
	makePart({ name = "ThresholdStrip", parent = folder, size = Vector3.new(10.5, 0.08, 0.18), cframe = cf * CFrame.new(0, 0.74, 4.6), color = accent, material = Enum.Material.Neon, canCollide = false, castShadow = false })

	-- Graphite display counter with brushed-metal kickplate & thin top accent
	local counter = makePart({ name = "Counter", parent = folder, size = Vector3.new(13.2, 3.0, 3.4), cframe = cf * CFrame.new(0, 2.2, -1.2), color = PALETTE.graphite, material = Enum.Material.SmoothPlastic })
	makePart({ name = "CounterKickplate", parent = folder, size = Vector3.new(13.3, 0.45, 3.5), cframe = cf * CFrame.new(0, 0.92, -1.2), color = PALETTE.brushedMetal, material = Enum.Material.Metal, canCollide = false })
	makePart({ name = "CounterEdgeLine", parent = folder, size = Vector3.new(13.2, 0.12, 0.16), cframe = cf * CFrame.new(0, 3.72, 0.52), color = accent, material = Enum.Material.Neon, canCollide = false, castShadow = false })

	-- Illuminated Acrylic-Glass Vitrine Showcase on top of the counter displaying 3 signature Booster Packs
	local showcasePackIds = { "Base", "Tier2", "Tier3" }
	for cIdx = 1, 3 do
		local xOff = (cIdx - 2) * 3.9
		-- Matte satin plinth & easel base
		makePart({
			name = "VitrineBase_" .. tostring(cIdx),
			parent = folder,
			size = Vector3.new(2.7, 0.25, 1.8),
			cframe = cf * CFrame.new(xOff, 3.85, -1.2),
			color = PALETTE.midnight,
			material = Enum.Material.SmoothPlastic,
			canCollide = false,
		})
		-- Brushed-metal thin satin frame backing + real 2:3 booster pack facing +Z (toward plaza)
		makePart({
			name = "CardStandFrame_" .. tostring(cIdx),
			parent = folder,
			size = Vector3.new(2.24, 3.24, 0.16),
			cframe = cf * CFrame.new(xOff, 5.7, -1.25) * CFrame.Angles(math.rad(-6), 0, 0),
			color = PALETTE.brushedMetal,
			material = Enum.Material.Metal,
			canCollide = false,
		})
		local cardPart = makePart({
			name = "ShowcasePack_" .. tostring(cIdx),
			parent = folder,
			size = Vector3.new(2.04, 3.06, 0.12),
			cframe = cf * CFrame.new(xOff, 5.7, -1.16) * CFrame.Angles(math.rad(-6), 0, 0),
			color = PALETTE.midnight,
			material = Enum.Material.SmoothPlastic,
			canCollide = false,
			castShadow = false,
		})
		addBoosterPackFace(cardPart, Enum.NormalId.Back, showcasePackIds[cIdx])

		-- Punctual acrylic-glass vitrine side walls & top hood (never placed across front of SurfaceGui to keep art razor-sharp)
		for _, vx in { -1.32, 1.32 } do
			makePart({
				name = string.format("VitrineAcrylicSide_%d_%d", cIdx, if vx < 0 then 1 else 2),
				parent = folder,
				size = Vector3.new(0.08, 3.8, 1.7),
				cframe = cf * CFrame.new(xOff + vx, 5.85, -1.2),
				color = PALETTE.acrylicTint,
				material = Enum.Material.Glass,
				transparency = 0.72,
				canCollide = false,
				castShadow = false,
			})
		end
		makePart({
			name = "VitrineAcrylicTop_" .. tostring(cIdx),
			parent = folder,
			size = Vector3.new(2.74, 0.12, 1.74),
			cframe = cf * CFrame.new(xOff, 7.78, -1.2),
			color = PALETTE.brushedMetal,
			material = Enum.Material.Metal,
			canCollide = false,
		})
	end

	-- Brushed-metal cantilevered pavilion columns & canopy
	for _, sx in { -7.2, 7.2 } do
		makePart({ name = "RearCol_" .. tostring(sx), parent = folder, size = Vector3.new(0.95, 10.2, 0.95), cframe = cf * CFrame.new(sx, 5.8, -3.8), color = PALETTE.brushedMetal, material = Enum.Material.Metal })
		makePart({ name = "FrontCol_" .. tostring(sx), parent = folder, size = Vector3.new(0.65, 9.8, 0.65), cframe = cf * CFrame.new(sx, 5.6, 3.6), color = PALETTE.brushedMetal, material = Enum.Material.Metal })
	end
	local canopy = makePart({ name = "Canopy", parent = folder, size = Vector3.new(16.6, 0.9, 10.0), cframe = cf * CFrame.new(0, 10.7, 0), color = PALETTE.graphite, material = Enum.Material.SmoothPlastic })
	makePart({ name = "CanopyAccent", parent = folder, size = Vector3.new(16.8, 0.16, 0.22), cframe = cf * CFrame.new(0, 11.2, 5.02), color = accent, material = Enum.Material.Neon, canCollide = false, castShadow = false })

	-- Crisp fascia sign facing Plaza (+Z) & outer ring (-Z)
	local sign = makePart({ name = "SignBoard", parent = folder, size = Vector3.new(13.8, 2.7, 0.55), cframe = cf * CFrame.new(0, 12.6, 4.4), color = PALETTE.midnight, material = Enum.Material.SmoothPlastic, canCollide = false })
	addSurfaceSign(sign, Enum.NormalId.Back, "LOJA DE PACOTES", "DO PRIMEIRO PHOTOCARD À GALERIA", accent, Vector2.new(900, 190), 120)
	addSurfaceSign(sign, Enum.NormalId.Front, "LOJA DE PACOTES", "DO PRIMEIRO PHOTOCARD À GALERIA", accent, Vector2.new(900, 190), 120)

	local debutPlate = makePart({
		name = "DebutDisplay", parent = folder, size = Vector3.new(9.5, 1.7, 0.10),
		cframe = cf * CFrame.new(0, 2.25, 0.59), color = PALETTE.deepShadow,
		material = Enum.Material.Metal, canCollide = false, castShadow = false,
	})
	addSurfaceSign(debutPlate, Enum.NormalId.Back, "DEBUT PACK", "COMECE SUA COLEÇÃO", PALETTE.accentGold, Vector2.new(720, 130), 55)

	-- Soft neutral cabinet illumination
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Bottom
	light.Angle = 78
	light.Brightness = 1.65
	light.Range = 24
	light.Color = PALETTE.warmNeutralLight
	light.Parent = canopy

	attachPlazaPrompt(counter, "PlazaShopPrompt", "LOJA DE CARDS", "Abrir Loja")
end

-- Booth 2: Binder Gallery — Museum-grade Card Wall Showcase with 5 real 2:3 photocards
local function buildBinderGalleryBooth(parent: Instance, cf: CFrame): ()
	local folder = Instance.new("Folder")
	folder.Name = "BinderGalleryKiosk"
	folder.Parent = parent

	local accent = PALETTE.accentGold
	makePart({ name = "Deck", parent = folder, size = Vector3.new(18, 0.7, 10), cframe = cf * CFrame.new(0, 0.35, 0), color = PALETTE.midnight, material = Enum.Material.Concrete })
	makePart({ name = "DeckCurb", parent = folder, size = Vector3.new(18.3, 0.14, 10.3), cframe = cf * CFrame.new(0, 0.72, 0), color = PALETTE.brushedMetal, material = Enum.Material.Metal, canCollide = false })
	makePart({ name = "ThresholdStrip", parent = folder, size = Vector3.new(12.0, 0.08, 0.18), cframe = cf * CFrame.new(0, 0.74, 4.6), color = accent, material = Enum.Material.Neon, canCollide = false, castShadow = false })

	-- Rear Gallery Exhibition Wall with 5 illuminated 2:3 photocards
	local wall = makePart({ name = "GalleryWall", parent = folder, size = Vector3.new(16.8, 9.6, 1.1), cframe = cf * CFrame.new(0, 5.5, -3.6), color = PALETTE.graphite, material = Enum.Material.SmoothPlastic })
	makePart({ name = "GalleryHeaderRail", parent = folder, size = Vector3.new(17.2, 0.55, 1.5), cframe = cf * CFrame.new(0, 10.5, -3.5), color = PALETTE.brushedMetal, material = Enum.Material.Metal })
	makePart({ name = "GalleryHeaderLed", parent = folder, size = Vector3.new(16.4, 0.14, 0.18), cframe = cf * CFrame.new(0, 10.22, -2.7), color = accent, material = Enum.Material.Neon, canCollide = false, castShadow = false })

	local galleryCards = pickDistinctGroupCards({ "TWICE", "BTS", "NewJeans", "Red Velvet", "Stray Kids" }, 5)
	for cIdx = 1, 5 do
		local xOff = (cIdx - 3) * 3.05
		-- Satin metallic gallery frame
		makePart({
			name = "GalleryFrame_" .. tostring(cIdx),
			parent = folder,
			size = Vector3.new(2.44, 3.54, 0.22),
			cframe = cf * CFrame.new(xOff, 6.2, -2.96),
			color = PALETTE.brushedMetal,
			material = Enum.Material.Metal,
			canCollide = false,
		})
		local cardPlate = makePart({
			name = "GalleryCard_" .. tostring(cIdx),
			parent = folder,
			size = Vector3.new(2.2, 3.3, 0.12),
			cframe = cf * CFrame.new(xOff, 6.2, -2.84),
			color = PALETTE.midnight,
			material = Enum.Material.SmoothPlastic,
			canCollide = false,
			castShadow = false,
		})
		addPhotocardFace(cardPlate, Enum.NormalId.Back, galleryCards[cIdx], accent, 95, Vector2.new(360, 540))
	end

	-- Sleek front graphite consultation desk with acrylic top trim
	local desk = makePart({ name = "GalleryDesk", parent = folder, size = Vector3.new(10.5, 2.8, 2.4), cframe = cf * CFrame.new(0, 2.1, 1.4), color = PALETTE.graphite, material = Enum.Material.SmoothPlastic })
	makePart({ name = "DeskAcrylicTop", parent = folder, size = Vector3.new(10.6, 0.14, 2.5), cframe = cf * CFrame.new(0, 3.57, 1.4), color = PALETTE.acrylicTint, material = Enum.Material.Glass, transparency = 0.55, canCollide = false })
	makePart({ name = "DeskAccentLine", parent = folder, size = Vector3.new(10.2, 0.10, 0.14), cframe = cf * CFrame.new(0, 3.45, 2.64), color = accent, material = Enum.Material.Neon, canCollide = false, castShadow = false })

	-- Crisp gallery fascia sign mounted cleanly above the wall
	local sign = makePart({ name = "SignBoard", parent = folder, size = Vector3.new(15.2, 2.7, 0.6), cframe = cf * CFrame.new(0, 12.2, -3.2), color = PALETTE.midnight, material = Enum.Material.SmoothPlastic, canCollide = false })
	addSurfaceSign(sign, Enum.NormalId.Back, "ÁLBUM • 295 CARDS", "9 GRUPOS • PROGRESSO DA COLEÇÃO", accent, Vector2.new(960, 190), 120, "▦")
	addSurfaceSign(sign, Enum.NormalId.Front, "ÁLBUM • 295 CARDS", "9 GRUPOS • PROGRESSO DA COLEÇÃO", accent, Vector2.new(960, 190), 120, "▦")

	-- Focused neutral gallery light washing the exhibition wall
	local galleryLight = Instance.new("SpotLight")
	galleryLight.Face = Enum.NormalId.Back
	galleryLight.Angle = 82
	galleryLight.Brightness = 1.5
	galleryLight.Range = 22
	galleryLight.Color = PALETTE.warmNeutralLight
	galleryLight.Parent = wall

	attachPlazaPrompt(desk, "PlazaBinderPrompt", "ÁLBUM • 295 CARDS", "Abrir Álbum")
end

-- Booth 3: Quests & Daily — Tall Sleek Vertical Cyan Totem Monolith (distinct vertical silhouette!)
local function buildQuestsTotem(parent: Instance, cf: CFrame): ()
	local folder = Instance.new("Folder")
	folder.Name = "QuestsBoardKiosk"
	folder.Parent = parent

	local accent = PALETTE.accentCyan
	-- Stepped dark plinth base
	makePart({ name = "TotemPlinth1", parent = folder, size = Vector3.new(9.2, 0.6, 6.2), cframe = cf * CFrame.new(0, 0.3, 0), color = PALETTE.midnight, material = Enum.Material.Concrete })
	makePart({ name = "TotemPlinth2", parent = folder, size = Vector3.new(7.4, 0.45, 4.6), cframe = cf * CFrame.new(0, 0.82, -0.4), color = PALETTE.graphite, material = Enum.Material.Slate })
	makePart({ name = "ThresholdStrip", parent = folder, size = Vector3.new(5.6, 0.08, 0.16), cframe = cf * CFrame.new(0, 0.64, 2.8), color = accent, material = Enum.Material.Neon, canCollide = false, castShadow = false })

	-- Tall vertical architectural monolith blade
	local monolith = makePart({ name = "TotemBody", parent = folder, size = Vector3.new(5.8, 13.4, 1.35), cframe = cf * CFrame.new(0, 7.75, -0.8), color = PALETTE.graphite, material = Enum.Material.SmoothPlastic })
	for _, sx in { -3.15, 3.15 } do
		makePart({ name = "TotemFin_" .. tostring(sx), parent = folder, size = Vector3.new(0.45, 13.8, 1.65), cframe = cf * CFrame.new(sx, 7.85, -0.8), color = PALETTE.brushedMetal, material = Enum.Material.Metal })
		makePart({ name = "TotemLedEdge_" .. tostring(sx), parent = folder, size = Vector3.new(0.14, 12.8, 0.18), cframe = cf * CFrame.new(sx, 7.85, 0.06), color = accent, material = Enum.Material.Neon, canCollide = false, castShadow = false })
	end
	makePart({ name = "TotemCap", parent = folder, size = Vector3.new(6.8, 0.55, 1.85), cframe = cf * CFrame.new(0, 14.8, -0.8), color = PALETTE.brushedMetal, material = Enum.Material.Metal })

	-- Clean vertical checklist & star graphic SurfaceGui on front (+Z) and back (-Z)
	for _, face in { Enum.NormalId.Back, Enum.NormalId.Front } do
		local gui = Instance.new("SurfaceGui")
		gui.Name = "QuestsTotemGui_" .. face.Name
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		gui.CanvasSize = Vector2.new(480, 960)
		gui.LightInfluence = 0.08
		gui.Brightness = 1.12
		gui.MaxDistance = 120
		gui.AlwaysOnTop = false
		gui.Adornee = monolith
		gui.Parent = monolith

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = PALETTE.midnight
		bg.BorderSizePixel = 0
		bg.Parent = gui

		local stroke = Instance.new("UIStroke")
		stroke.Color = accent
		stroke.Thickness = 5
		stroke.Transparency = 0.15
		stroke.Parent = bg

		-- Star / checklist emblem circle
		local iconBadge = Instance.new("TextLabel")
		iconBadge.Size = UDim2.fromScale(0.38, 0.18)
		iconBadge.Position = UDim2.fromScale(0.31, 0.05)
		iconBadge.BackgroundColor3 = PALETTE.graphite
		iconBadge.BorderSizePixel = 0
		iconBadge.Text = "✓ ★"
		iconBadge.Font = Enum.Font.GothamBlack
		iconBadge.TextScaled = true
		iconBadge.TextColor3 = accent
		iconBadge.Parent = bg

		local badgeCorner = Instance.new("UICorner")
		badgeCorner.CornerRadius = UDim.new(0.22, 0)
		badgeCorner.Parent = iconBadge

		local badgeStroke = Instance.new("UIStroke")
		badgeStroke.Color = accent
		badgeStroke.Thickness = 3
		badgeStroke.Parent = iconBadge

		local titleLbl = Instance.new("TextLabel")
		titleLbl.Size = UDim2.fromScale(0.88, 0.16)
		titleLbl.Position = UDim2.fromScale(0.06, 0.26)
		titleLbl.BackgroundTransparency = 1
		titleLbl.Text = "MISSÕES\nDIÁRIAS"
		titleLbl.Font = Enum.Font.GothamBlack
		titleLbl.TextScaled = true
		titleLbl.TextColor3 = PALETTE.textLight
		titleLbl.Parent = bg

		local divider = Instance.new("Frame")
		divider.Size = UDim2.fromScale(0.76, 0.006)
		divider.Position = UDim2.fromScale(0.12, 0.45)
		divider.BackgroundColor3 = accent
		divider.BorderSizePixel = 0
		divider.Parent = bg

		local checklist = Instance.new("TextLabel")
		checklist.Size = UDim2.fromScale(0.84, 0.42)
		checklist.Position = UDim2.fromScale(0.08, 0.50)
		checklist.BackgroundTransparency = 1
		checklist.TextWrapped = true
		checklist.TextXAlignment = Enum.TextXAlignment.Left
		checklist.TextYAlignment = Enum.TextYAlignment.Top
		checklist.Text = "✓  Sequência Diária\n\n✓  Metas de Coleção\n\n✓  Códigos & Prêmios\n\n★  Renascimento"
		checklist.Font = Enum.Font.GothamBold
		checklist.TextSize = 34
		checklist.TextColor3 = PALETTE.textMuted
		checklist.Parent = bg
	end

	-- Waist-height interaction console in front of the monolith
	local podium = makePart({ name = "QuestsConsole", parent = folder, size = Vector3.new(3.2, 3.0, 1.6), cframe = cf * CFrame.new(0, 2.1, 1.5), color = PALETTE.graphite, material = Enum.Material.SmoothPlastic })
	makePart({ name = "QuestsConsoleTop", parent = folder, size = Vector3.new(3.3, 0.14, 1.7), cframe = cf * CFrame.new(0, 3.65, 1.5), color = accent, material = Enum.Material.Neon, canCollide = false, castShadow = false })

	local light = Instance.new("PointLight")
	light.Color = accent
	light.Brightness = 1.25
	light.Range = 20
	light.Parent = monolith

	attachPlazaPrompt(podium, "PlazaQuestsPrompt", "MISSÕES DIÁRIAS", "Abrir Missões")
end

-- Booth 4: Lucky Wheel — Circular Prize Rotunda with 3D Spoked Prize Wheel (Soft Gold #FFD36C)
local function buildLuckyWheelBooth(parent: Instance, cf: CFrame): ()
	local folder = Instance.new("Folder")
	folder.Name = "LuckyWheelKiosk"
	folder.Parent = parent

	local accent = PALETTE.accentGold
	local basePos = cf.Position

	-- Circular dark matte prize rotunda
	makeCylinder({ name = "WheelRotundaBase", parent = folder, radius = 7.0, height = 0.7, position = basePos + Vector3.new(0, 0.35, 0), color = PALETTE.midnight, material = Enum.Material.Concrete })
	makeCylinder({ name = "WheelRotundaDeck", parent = folder, radius = 6.2, height = 0.25, position = basePos + Vector3.new(0, 0.82, 0), color = PALETTE.graphite, material = Enum.Material.Slate })
	buildRecessedStepLeds(folder, "WheelRimLed", 6.95, 0.68, 10, 1.8, accent, accent, basePos)

	-- Twin brushed-metal A-frame yoke supporting the vertical 3D Prize Wheel
	for _, sx in { -4.6, 4.6 } do
		makePart({ name = "WheelYokePost_" .. tostring(sx), parent = folder, size = Vector3.new(0.85, 8.8, 1.2), cframe = cf * CFrame.new(sx, 5.2, -1.2), color = PALETTE.brushedMetal, material = Enum.Material.Metal })
	end
	makePart({ name = "WheelArchHeader", parent = folder, size = Vector3.new(10.6, 0.85, 1.5), cframe = cf * CFrame.new(0, 10.0, -1.2), color = PALETTE.brushedMetal, material = Enum.Material.Metal })

	-- 3D Vertical Prize Wheel Disc (Cylinder axis along local Z!)
	local wheelCenterCF = cf * CFrame.new(0, 5.4, -1.2)
	makePart({
		name = "WheelOuterRim",
		parent = folder,
		size = Vector3.new(0.55, 7.6, 7.6),
		cframe = wheelCenterCF * CFrame.Angles(0, math.rad(90), 0),
		color = PALETTE.brushedMetal,
		material = Enum.Material.Metal,
		shape = Enum.PartType.Cylinder,
		canCollide = false,
	})
	makePart({
		name = "WheelFaceDisc",
		parent = folder,
		size = Vector3.new(0.65, 6.9, 6.9),
		cframe = wheelCenterCF * CFrame.Angles(0, math.rad(90), 0),
		color = PALETTE.midnight,
		material = Enum.Material.SmoothPlastic,
		shape = Enum.PartType.Cylinder,
		canCollide = false,
	})
	-- 8 radial gold/metal prize spokes across the wheel face
	for sIdx = 1, 4 do
		local rotZ = math.rad((sIdx - 1) * 45)
		makePart({
			name = "WheelSpoke_" .. tostring(sIdx),
			parent = folder,
			size = Vector3.new(0.14, 6.7, 0.72),
			cframe = wheelCenterCF * CFrame.Angles(0, 0, rotZ),
			color = if sIdx % 2 == 0 then accent else PALETTE.brushedMetal,
			material = if sIdx % 2 == 0 then Enum.Material.Neon else Enum.Material.Metal,
			canCollide = false,
			castShadow = false,
		})
	end
	-- Gold center hub & top prize pointer
	makePart({
		name = "WheelCenterHub",
		parent = folder,
		size = Vector3.new(0.88, 1.6, 1.6),
		cframe = wheelCenterCF * CFrame.Angles(0, math.rad(90), 0),
		color = accent,
		material = Enum.Material.Neon,
		shape = Enum.PartType.Cylinder,
		canCollide = false,
		castShadow = false,
	})
	makePart({
		name = "WheelPointer",
		parent = folder,
		size = Vector3.new(0.65, 1.15, 0.55),
		cframe = cf * CFrame.new(0, 9.25, -0.75) * CFrame.Angles(0, 0, math.rad(45)),
		color = accent,
		material = Enum.Material.Neon,
		canCollide = false,
		castShadow = false,
	})

	-- Front gold-trimmed prize podium holding the ProximityPrompt
	local podium = makePart({ name = "WheelPodium", parent = folder, size = Vector3.new(5.2, 2.8, 2.0), cframe = cf * CFrame.new(0, 2.3, 3.0), color = PALETTE.graphite, material = Enum.Material.SmoothPlastic })
	makePart({ name = "WheelPodiumTrim", parent = folder, size = Vector3.new(5.3, 0.14, 2.1), cframe = cf * CFrame.new(0, 3.76, 3.0), color = accent, material = Enum.Material.Neon, canCollide = false, castShadow = false })

	-- Crisp overhead sign
	local sign = makePart({ name = "SignBoard", parent = folder, size = Vector3.new(11.4, 2.6, 0.6), cframe = cf * CFrame.new(0, 11.8, -1.2), color = PALETTE.midnight, material = Enum.Material.SmoothPlastic, canCollide = false })
	addSurfaceSign(sign, Enum.NormalId.Back, "ROLETA", "GIRO GRÁTIS A CADA 5 MIN", accent, Vector2.new(860, 190), 120, "◎")
	addSurfaceSign(sign, Enum.NormalId.Front, "ROLETA", "GIRO GRÁTIS A CADA 5 MIN", accent, Vector2.new(860, 190), 120, "◎")

	local light = Instance.new("PointLight")
	light.Color = accent
	light.Brightness = 1.4
	light.Range = 22
	light.Parent = sign

	attachPlazaPrompt(podium, "PlazaWheelPrompt", "ROLETA", "Girar Roleta")
end

-- Booth 5: Craft Lab — Industrial-chic Forge Bench & Twin-Arch Gantry (Cyan + Magenta fusion core)
local function buildCraftLabBooth(parent: Instance, cf: CFrame): ()
	local folder = Instance.new("Folder")
	folder.Name = "CraftLabKiosk"
	folder.Parent = parent

	local accentPrimary = PALETTE.accentCyan
	local accentCore = PALETTE.accentMagenta

	-- Matte slate foundation with brushed-metal edge rails
	makePart({ name = "Deck", parent = folder, size = Vector3.new(15.5, 0.7, 9.8), cframe = cf * CFrame.new(0, 0.35, 0), color = PALETTE.midnight, material = Enum.Material.Slate })
	makePart({ name = "DeckCurb", parent = folder, size = Vector3.new(15.8, 0.14, 10.1), cframe = cf * CFrame.new(0, 0.72, 0), color = PALETTE.brushedMetal, material = Enum.Material.Metal, canCollide = false })
	makePart({ name = "ThresholdStrip", parent = folder, size = Vector3.new(9.5, 0.08, 0.18), cframe = cf * CFrame.new(0, 0.74, 4.5), color = accentPrimary, material = Enum.Material.Neon, canCollide = false, castShadow = false })

	-- Sculpted Forge Workbench visualizing 5 input cards -> 1 upgraded card
	local bench = makePart({ name = "ForgeBench", parent = folder, size = Vector3.new(11.6, 3.0, 4.2), cframe = cf * CFrame.new(0, 2.2, 0), color = PALETTE.graphite, material = Enum.Material.SmoothPlastic })
	makePart({ name = "ForgeMetalTop", parent = folder, size = Vector3.new(11.8, 0.22, 4.4), cframe = cf * CFrame.new(0, 3.78, 0), color = PALETTE.brushedMetal, material = Enum.Material.Metal })

	-- 5 recessed cyan input card pads on the front edge of the bench
	for slotIdx = 1, 5 do
		local sx = (slotIdx - 3) * 2.0
		makePart({
			name = "ForgeInputPad_" .. tostring(slotIdx),
			parent = folder,
			size = Vector3.new(1.25, 0.10, 1.65),
			cframe = cf * CFrame.new(sx, 3.92, 1.05),
			color = PALETTE.midnight,
			material = Enum.Material.SmoothPlastic,
			canCollide = false,
		})
		makePart({
			name = "ForgeConduit_" .. tostring(slotIdx),
			parent = folder,
			size = Vector3.new(0.12, 0.08, 1.4),
			cframe = cf * CFrame.new(sx * 0.55, 3.92, 0.0) * CFrame.Angles(0, math.atan2(-sx * 0.65, -1.6), 0),
			color = accentPrimary,
			material = Enum.Material.Neon,
			canCollide = false,
			castShadow = false,
		})
	end

	-- 1 elevated Magenta output fusion pedestal at center-back of bench
	makePart({ name = "FusionCoreBase", parent = folder, size = Vector3.new(2.6, 0.6, 2.0), cframe = cf * CFrame.new(0, 4.18, -1.0), color = PALETTE.midnight, material = Enum.Material.Metal, canCollide = false })
	local fusionCore = makePart({
		name = "FusionOutputCrystal",
		parent = folder,
		size = Vector3.new(1.5, 2.25, 0.32),
		cframe = cf * CFrame.new(0, 5.75, -1.0),
		color = accentCore,
		material = Enum.Material.Neon,
		transparency = 0.15,
		canCollide = false,
		castShadow = false,
	})

	-- Sleek angled twin-arch brushed-metal gantry bridge
	for _, side in { -1, 1 } do
		makePart({
			name = "ForgeGantryLeg_" .. tostring(side),
			parent = folder,
			size = Vector3.new(1.0, 10.6, 1.6),
			cframe = cf * CFrame.new(side * 6.5, 5.6, -0.5) * CFrame.Angles(0, 0, side * math.rad(8)),
			color = PALETTE.brushedMetal,
			material = Enum.Material.Metal,
		})
		makePart({
			name = "ForgeGantryLed_" .. tostring(side),
			parent = folder,
			size = Vector3.new(0.16, 8.6, 0.18),
			cframe = cf * CFrame.new(side * 5.95, 5.6, 0.34) * CFrame.Angles(0, 0, side * math.rad(8)),
			color = accentPrimary,
			material = Enum.Material.Neon,
			canCollide = false,
			castShadow = false,
		})
	end
	makePart({ name = "ForgeGantryBridge", parent = folder, size = Vector3.new(13.2, 1.0, 2.0), cframe = cf * CFrame.new(0, 10.6, -0.5), color = PALETTE.brushedMetal, material = Enum.Material.Metal })

	-- Crisp Forge Sign
	local sign = makePart({ name = "SignBoard", parent = folder, size = Vector3.new(12.2, 2.6, 0.55), cframe = cf * CFrame.new(0, 12.4, -0.5), color = PALETTE.midnight, material = Enum.Material.SmoothPlastic, canCollide = false })
	addSurfaceSign(sign, Enum.NormalId.Back, "FUSÃO 5→1", "COMBINE 5 CARDS • PRÓXIMA RARIDADE", accentPrimary, Vector2.new(900, 190), 120, "◈")
	addSurfaceSign(sign, Enum.NormalId.Front, "FUSÃO 5→1", "COMBINE 5 CARDS • PRÓXIMA RARIDADE", accentPrimary, Vector2.new(900, 190), 120, "◈")

	local light = Instance.new("PointLight")
	light.Color = accentCore
	light.Brightness = 1.4
	light.Range = 20
	light.Parent = fusionCore

	attachPlazaPrompt(bench, "PlazaCraftPrompt", "FUSÃO 5→1", "Abrir Fusão")
end

-- Landmark 6: VIP Photo Station — True Mini Photo Studio Backdrop + Soft Portrait SpotLight + Floor Mark
local function buildPhotoStudioStation(parent: Instance, cf: CFrame): ()
	local folder = Instance.new("Folder")
	folder.Name = "VIPPhotoStation"
	folder.Parent = parent

	local accent = PALETTE.accentMagenta
	-- Matte dark studio deck
	makePart({ name = "StudioDeck", parent = folder, size = Vector3.new(15, 0.55, 10.5), cframe = cf * CFrame.new(0, 0.275, 0), color = PALETTE.midnight, material = Enum.Material.Concrete })
	makePart({ name = "StudioDeckCurb", parent = folder, size = Vector3.new(15.3, 0.12, 10.8), cframe = cf * CFrame.new(0, 0.56, 0), color = PALETTE.brushedMetal, material = Enum.Material.Metal, canCollide = false })

	-- 3-Panel Studio Cyclorama Backdrop Wall at rear (-Z), facing inward toward Plaza (+Z)
	makePart({ name = "BackdropCenter", parent = folder, size = Vector3.new(9.6, 10.2, 0.8), cframe = cf * CFrame.new(0, 5.65, -3.9), color = PALETTE.graphite, material = Enum.Material.SmoothPlastic })
	for _, side in { -1, 1 } do
		makePart({
			name = "BackdropWing_" .. tostring(side),
			parent = folder,
			size = Vector3.new(3.8, 10.2, 0.8),
			cframe = cf * CFrame.new(side * 6.2, 5.65, -2.9) * CFrame.Angles(0, side * math.rad(-26), 0),
			color = PALETTE.midnight,
			material = Enum.Material.SmoothPlastic,
		})
		-- Vertical Magenta studio LED tubes flanking the backdrop
		makePart({
			name = "StudioLedTube_" .. tostring(side),
			parent = folder,
			size = Vector3.new(0.20, 9.2, 0.22),
			cframe = cf * CFrame.new(side * 4.5, 5.65, -3.4),
			color = accent,
			material = Enum.Material.Neon,
			canCollide = false,
			castShadow = false,
		})
		-- Studio Softbox Light Stands flanking front-left & front-right aimed at standing spot
		local standCF = cf * CFrame.new(side * 5.8, 0, 2.2)
		makePart({ name = "SoftboxTripod_" .. tostring(side), parent = folder, size = Vector3.new(0.35, 6.2, 0.35), cframe = standCF * CFrame.new(0, 3.6, 0), color = PALETTE.brushedMetal, material = Enum.Material.Metal })
		local boxCF = CFrame.lookAt((standCF * CFrame.new(0, 7.0, 0)).Position, (cf * CFrame.new(0, 4.2, 0.8)).Position)
		makePart({ name = "SoftboxHousing_" .. tostring(side), parent = folder, size = Vector3.new(2.2, 2.6, 0.7), cframe = boxCF, color = PALETTE.midnight, material = Enum.Material.SmoothPlastic, canCollide = false })
		makePart({ name = "SoftboxDiffuser_" .. tostring(side), parent = folder, size = Vector3.new(1.9, 2.3, 0.10), cframe = boxCF * CFrame.new(0, 0, -0.36), color = PALETTE.portraitLight, material = Enum.Material.Neon, transparency = 0.2, canCollide = false, castShadow = false })
	end

	-- Crisp Studio Backdrop Header Sign facing +Z (toward subject & camera)
	local header = makePart({ name = "StudioHeader", parent = folder, size = Vector3.new(12.2, 2.4, 0.55), cframe = cf * CFrame.new(0, 11.4, -3.7), color = PALETTE.midnight, material = Enum.Material.SmoothPlastic, canCollide = false })
	addSurfaceSign(header, Enum.NormalId.Back, "ESTÚDIO FOTO VIP", "EXIBA SEUS MELHORES PHOTOCARDS", accent, Vector2.new(900, 180), 120, "★")
	addSurfaceSign(header, Enum.NormalId.Front, "ESTÚDIO FOTO VIP", "EXIBA SEUS MELHORES PHOTOCARDS", accent, Vector2.new(900, 180), 120, "★")

	-- Overhead Portrait Key Rig with dedicated soft portrait SpotLight aimed right at the floor mark
	local overheadBar = makePart({ name = "PortraitRigBar", parent = folder, size = Vector3.new(10.0, 0.45, 0.45), cframe = cf * CFrame.new(0, 10.6, 1.0), color = PALETTE.brushedMetal, material = Enum.Material.Metal, canCollide = false })
	local lampCF = CFrame.lookAt((cf * CFrame.new(0, 10.2, 1.2)).Position, (cf * CFrame.new(0, 3.0, 0.4)).Position)
	local portraitLamp = makePart({ name = "PortraitSpotFixture", parent = folder, size = Vector3.new(1.4, 0.7, 1.2), cframe = lampCF, color = PALETTE.brushedMetal, material = Enum.Material.Metal, canCollide = false })
	local spot = Instance.new("SpotLight")
	spot.Face = Enum.NormalId.Front
	spot.Angle = 58
	spot.Brightness = 2.6
	spot.Range = 28
	spot.Color = PALETTE.portraitLight
	spot.Parent = portraitLamp
	overheadBar.CastShadow = false

	-- Clear glowing floor mark showing players exactly where to stand ("FIQUE AQUI ★")
	local markPos = (cf * CFrame.new(0, 0.58, 0.9)).Position
	makeCylinder({ name = "PhotoSpotRing", parent = folder, radius = 2.15, height = 0.08, position = markPos, color = accent, material = Enum.Material.Neon, canCollide = false, castShadow = false })
	local markPlate = makePart({
		name = "PhotoSpotMark",
		parent = folder,
		size = Vector3.new(3.6, 0.10, 3.6),
		cframe = cf * CFrame.new(0, 0.60, 0.9),
		color = PALETTE.midnight,
		material = Enum.Material.SmoothPlastic,
		canCollide = false,
		castShadow = false,
	})
	local floorGui = Instance.new("SurfaceGui")
	floorGui.Name = "StandHereGui"
	floorGui.Face = Enum.NormalId.Top
	floorGui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	floorGui.CanvasSize = Vector2.new(420, 420)
	floorGui.LightInfluence = 0.08
	floorGui.Brightness = 1.15
	floorGui.MaxDistance = 75
	floorGui.Adornee = markPlate
	floorGui.Parent = markPlate

	local floorBg = Instance.new("Frame")
	floorBg.Size = UDim2.fromScale(1, 1)
	floorBg.BackgroundColor3 = PALETTE.midnight
	floorBg.BorderSizePixel = 0
	floorBg.Parent = floorGui

	local floorCorner = Instance.new("UICorner")
	floorCorner.CornerRadius = UDim.new(0.5, 0)
	floorCorner.Parent = floorBg

	local floorStroke = Instance.new("UIStroke")
	floorStroke.Color = accent
	floorStroke.Thickness = 10
	floorStroke.Parent = floorBg

	local floorLbl = Instance.new("TextLabel")
	floorLbl.Size = UDim2.fromScale(0.84, 0.72)
	floorLbl.Position = UDim2.fromScale(0.08, 0.14)
	floorLbl.BackgroundTransparency = 1
	floorLbl.Text = "FIQUE\nAQUI ★"
	floorLbl.Font = Enum.Font.GothamBlack
	floorLbl.TextScaled = true
	floorLbl.TextColor3 = PALETTE.textLight
	floorLbl.Parent = floorBg
end

-- Landmark 7: Global Arena Board (clean Cyan navigation & guide monolith)
local function buildArenaGuideBoard(parent: Instance, cf: CFrame): ()
	local boardFolder = Instance.new("Folder")
	boardFolder.Name = "GlobalArenaBoard"
	boardFolder.Parent = parent

	local accent = PALETTE.accentCyan
	makePart({ name = "BoardDeck", parent = boardFolder, size = Vector3.new(18, 0.75, 5.2), cframe = cf * CFrame.new(0, 0.375, 0), color = PALETTE.midnight, material = Enum.Material.Concrete })
	for _, sx in { -8.2, 8.2 } do
		makePart({ name = "BoardPillar_" .. tostring(sx), parent = boardFolder, size = Vector3.new(1.0, 12.6, 1.0), cframe = cf * CFrame.new(sx, 6.65, 0), color = PALETTE.brushedMetal, material = Enum.Material.Metal })
	end
	makePart({ name = "BoardTopBeam", parent = boardFolder, size = Vector3.new(17.8, 0.6, 1.3), cframe = cf * CFrame.new(0, 13.1, 0), color = PALETTE.brushedMetal, material = Enum.Material.Metal })
	makePart({ name = "BoardTopLed", parent = boardFolder, size = Vector3.new(16.6, 0.14, 0.18), cframe = cf * CFrame.new(0, 12.75, 0.62), color = accent, material = Enum.Material.Neon, canCollide = false, castShadow = false })

	local boardScreen = makePart({
		name = "BoardScreen",
		parent = boardFolder,
		size = Vector3.new(15.6, 8.8, 0.8),
		cframe = cf * CFrame.new(0, 7.8, 0),
		color = PALETTE.midnight,
		material = Enum.Material.SmoothPlastic,
	})
	for _, face in { Enum.NormalId.Back, Enum.NormalId.Front } do
		local gui = Instance.new("SurfaceGui")
		gui.Name = "ArenaBoardGui_" .. face.Name
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
		gui.CanvasSize = Vector2.new(1120, 620)
		gui.LightInfluence = 0.08
		gui.Brightness = 1.12
		gui.MaxDistance = 120
		gui.AlwaysOnTop = false
		gui.Adornee = boardScreen
		gui.Parent = boardScreen

		local bg = Instance.new("Frame")
		bg.Size = UDim2.fromScale(1, 1)
		bg.BackgroundColor3 = PALETTE.midnight
		bg.BorderSizePixel = 0
		bg.Parent = gui

		local stroke = Instance.new("UIStroke")
		stroke.Color = accent
		stroke.Thickness = 5
		stroke.Transparency = 0.18
		stroke.Parent = bg

		local header = Instance.new("TextLabel")
		header.Size = UDim2.fromScale(0.92, 0.18)
		header.Position = UDim2.fromScale(0.04, 0.05)
		header.BackgroundTransparency = 1
		header.Text = "★ GUIA DO FESTIVAL K-POP CARDS ★"
		header.Font = Enum.Font.GothamBlack
		header.TextScaled = true
		header.TextColor3 = PALETTE.textLight
		header.Parent = bg

		local controls = Instance.new("TextLabel")
		controls.Size = UDim2.fromScale(0.92, 0.14)
		controls.Position = UDim2.fromScale(0.04, 0.27)
		controls.BackgroundColor3 = PALETTE.graphite
		controls.BorderSizePixel = 0
		controls.Text = "B = Loja  •  G = Cards  •  I = Álbum  •  Q = Missões  •  F = Roleta / Fusão"
		controls.Font = Enum.Font.GothamBold
		controls.TextScaled = true
		controls.TextColor3 = PALETTE.accentGold
		controls.Parent = bg

		local tips = Instance.new("TextLabel")
		tips.Size = UDim2.fromScale(0.92, 0.48)
		tips.Position = UDim2.fromScale(0.04, 0.46)
		tips.BackgroundTransparency = 1
		tips.TextWrapped = true
		tips.TextXAlignment = Enum.TextXAlignment.Left
		tips.TextYAlignment = Enum.TextYAlignment.Top
		tips.Text = "• FEBRE DE SHOW: Eventos ao vivo com até 2x moedas ou sorte extra!\n• PACOTES: Colete renda no palco e resgate pacotes na loja.\n• ROLETA: Giro grátis a cada 5 minutos na Praça!\n• FUSÃO 5→1: Combine 5 cards repetidos para evoluir de raridade!\n• MISSÕES & RENASCIMENTO: Bônus diário, códigos (KPOP2026) e prestígio!"
		tips.Font = Enum.Font.GothamMedium
		tips.TextSize = 29
		tips.TextColor3 = PALETTE.textMuted
		tips.Parent = bg
	end
end

-- Landmark 8: Calm Curated Starlight Lounge nook
local function buildStarlightLounge(parent: Instance, cf: CFrame): ()
	local folder = Instance.new("Folder")
	folder.Name = "StarlightLounge"
	folder.Parent = parent

	makePart({ name = "LoungeDeck", parent = folder, size = Vector3.new(14, 0.55, 8.5), cframe = cf * CFrame.new(0, 0.275, 0), color = PALETTE.midnight, material = Enum.Material.Slate })
	makePart({ name = "LoungeCurb", parent = folder, size = Vector3.new(14.3, 0.12, 8.8), cframe = cf * CFrame.new(0, 0.56, 0), color = PALETTE.brushedMetal, material = Enum.Material.Metal, canCollide = false })

	-- Minimalist brushed-metal pergola & dark matte benches
	for _, sx in { -6.0, 6.0 } do
		makePart({ name = "PergolaPost_" .. tostring(sx), parent = folder, size = Vector3.new(0.7, 9.2, 0.7), cframe = cf * CFrame.new(sx, 4.9, -3.2), color = PALETTE.brushedMetal, material = Enum.Material.Metal })
	end
	makePart({ name = "PergolaBeam", parent = folder, size = Vector3.new(13.2, 0.65, 1.1), cframe = cf * CFrame.new(0, 9.6, -3.2), color = PALETTE.brushedMetal, material = Enum.Material.Metal })

	for _, bx in { -3.6, 3.6 } do
		makePart({ name = "BenchSeat_" .. tostring(bx), parent = folder, size = Vector3.new(4.8, 1.3, 1.9), cframe = cf * CFrame.new(bx, 1.2, -0.6), color = PALETTE.graphite, material = Enum.Material.SmoothPlastic })
		makePart({ name = "BenchBack_" .. tostring(bx), parent = folder, size = Vector3.new(4.8, 1.6, 0.35), cframe = cf * CFrame.new(bx, 2.2, -1.45), color = PALETTE.brushedMetal, material = Enum.Material.Metal })
	end

	local sign = makePart({ name = "LoungeSign", parent = folder, size = Vector3.new(11.0, 2.2, 0.5), cframe = cf * CFrame.new(0, 11.1, -3.2), color = PALETTE.midnight, material = Enum.Material.SmoothPlastic, canCollide = false })
	addSurfaceSign(sign, Enum.NormalId.Back, "LOUNGE DA PRAÇA", "CONVIDE AMIGOS PARA +10% BÔNUS", PALETTE.accentCyan, Vector2.new(860, 180), 120, "✦")
	addSurfaceSign(sign, Enum.NormalId.Front, "LOUNGE DA PRAÇA", "CONVIDE AMIGOS PARA +10% BÔNUS", PALETTE.accentCyan, Vector2.new(860, 180), 120, "✦")
end

local function buildArrivalSign(parent: Instance): ()
	-- The player arrives looking north toward the central stage.
	local base = CFrame.new(-8.0, 0.55, SPAWN_Z - 1.3) * CFrame.Angles(0, math.rad(13), 0)
	makePart({
		name = "ArrivalDirectoryBase", parent = parent, size = Vector3.new(5.2, 0.3, 2.4),
		cframe = base * CFrame.new(0, 0.16, 0), color = PALETTE.graphiteElevated, material = Enum.Material.Concrete,
		canCollide = false, castShadow = false,
	})
	makePart({
		name = "ArrivalDirectoryPost", parent = parent, size = Vector3.new(0.55, 4.6, 0.65),
		cframe = base * CFrame.new(0, 2.42, -0.43), color = PALETTE.brushedMetal, material = Enum.Material.Metal,
		canCollide = false, castShadow = false,
	})
	local sign = makePart({
		name = "ArrivalDirectory", parent = parent, size = Vector3.new(6.1, 4.3, 0.54),
		cframe = base * CFrame.new(0, 5.05, 0), color = PALETTE.deepShadow, material = Enum.Material.Metal,
		canCollide = false, castShadow = false,
	})
	local front = Instance.new("SurfaceGui")
	front.Name = "PlazaDirectory"
	front.Face = Enum.NormalId.Back
	front.CanvasSize = Vector2.new(488, 344)
	front.LightInfluence = 0.05
	front.Brightness = 1.02
	front.MaxDistance = 62
	front.Parent = sign
	local fields = {
		{ text = "MAPA DA PRAÇA", color = PALETTE.textLight },
		{ text = "↑   PALCO CENTRAL", color = PALETTE.textLight },
		{ text = "←   ÁLBUM E ROLETA", color = PALETTE.accentGold },
		{ text = "→   LOJA DE PACOTES", color = PALETTE.accentCyan },
		{ text = "↙   FOTOS       MISSÕES   ↘", color = PALETTE.textMuted },
	}
	for index, field in fields do
		local row = Instance.new("TextLabel")
		row.Name = "DirectoryRow_" .. tostring(index)
		row.Position = UDim2.fromOffset(24, 13 + (index - 1) * 64)
		row.Size = UDim2.new(1, -48, 0, 58)
		row.BackgroundColor3 = if index == 1 then PALETTE.graphiteElevated else PALETTE.signPlate
		row.BorderSizePixel = 0
		row.Font = if index == 1 then Enum.Font.GothamBlack else Enum.Font.GothamBold
		row.Text = field.text
		row.TextSize = if index == 1 then 32 else 26
		row.TextColor3 = field.color
		row.Parent = front
	end
end

local function buildStationApproach(parent: Instance, degrees: number, label: string, accent: Color3): ()
	local angle = math.rad(degrees)
	local direction = Vector3.new(math.cos(angle), 0, math.sin(angle))
	local pathCF = CFrame.lookAt(direction * 42 + Vector3.new(0, 0.485, 0), direction * 55 + Vector3.new(0, 0.485, 0))
	makePart({
		name = label .. "_Promenade", parent = parent, size = Vector3.new(8.2, 0.05, 18),
		cframe = pathCF, color = PALETTE.graphiteElevated, material = Enum.Material.Slate,
		canCollide = false, castShadow = false,
	})
	for _, side in { -1, 1 } do
		for index = 1, 3 do
			makePart({
				name = label .. "_Inlay_" .. tostring(side) .. "_" .. tostring(index), parent = parent,
				size = Vector3.new(0.15, 0.045, 2.4), cframe = pathCF * CFrame.new(side * 3.65, 0.032, 7 - index * 5),
				color = accent:Lerp(PALETTE.brushedMetal, 0.42), material = Enum.Material.Metal,
				canCollide = false, castShadow = false,
			})
		end
	end
end

-- 2.03-preview: additive light shaft (Beam only, no dynamic light) used for stage searchlights and
-- station beacons. Cheap on phones and readable from the arrival pad and from every plot entrance.
local function addLightShaft(
	parent: Instance, name: string, from: Vector3, to: Vector3, color: Color3,
	width0: number, width1: number, baseTransparency: number
): ()
	local anchor = makePart({
		name = name, parent = parent, size = Vector3.new(0.4, 0.4, 0.4), cframe = CFrame.new(from),
		color = color, transparency = 1, canCollide = false, castShadow = false,
	})
	anchor.CanQuery = false
	anchor.CanTouch = false
	local a0 = Instance.new("Attachment")
	a0.Name = "ShaftStart"
	a0.Parent = anchor
	local a1 = Instance.new("Attachment")
	a1.Name = "ShaftEnd"
	a1.Position = to - from
	a1.Parent = anchor
	local beam = Instance.new("Beam")
	beam.Name = "LightShaft"
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Color = ColorSequence.new(color)
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.FaceCamera = true
	beam.Segments = 1
	beam.Width0 = width0
	beam.Width1 = width1
	beam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, baseTransparency),
		NumberSequenceKeypoint.new(0.65, math.min(1, baseTransparency + 0.28)),
		NumberSequenceKeypoint.new(1, 1),
	})
	beam.Parent = anchor
end

local function addAlbumPageGui(page: BasePart, filled: { boolean }): ()
	local gui = Instance.new("SurfaceGui")
	gui.Name = "AlbumPockets"
	gui.Face = Enum.NormalId.Back
	gui.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	gui.CanvasSize = Vector2.new(300, 420)
	gui.LightInfluence = 0
	gui.Brightness = 1.1
	gui.MaxDistance = 220
	gui.Parent = page
	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(242, 240, 236)
	bg.BorderSizePixel = 0
	bg.Parent = gui
	for index = 1, 6 do
		local col = (index - 1) % 2
		local row = math.floor((index - 1) / 2)
		local pocket = Instance.new("Frame")
		pocket.Name = "Pocket_" .. tostring(index)
		pocket.Position = UDim2.fromOffset(26 + col * 132, 22 + row * 132)
		pocket.Size = UDim2.fromOffset(116, 120)
		pocket.BackgroundColor3 = if filled[index] then PALETTE.accentMagenta else Color3.fromRGB(214, 218, 228)
		pocket.BorderSizePixel = 0
		pocket.Parent = bg
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 10)
		corner.Parent = pocket
		if filled[index] then
			local foil = Instance.new("UIGradient")
			foil.Rotation = 55
			foil.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, PALETTE.accentMagenta),
				ColorSequenceKeypoint.new(0.55, PALETTE.accentCyan),
				ColorSequenceKeypoint.new(1, PALETTE.accentGold),
			})
			foil.Parent = pocket
		end
	end
end

-- 2.03-preview station beacons: Pacotes = floating booster pack + electric-blue light pillar;
-- Álbum = floating open album + champagne light pillar. Both bob gently via the existing
-- FloatingMonument tag (WorldAmbienceController), which now respects Reduced Motion.
local function buildStationBeacon(parent: Instance, cf: CFrame, kind: string): ()
	local isPacks = kind == "packs"
	local accent = if isPacks then PALETTE.accentMagenta else PALETTE.accentGold
	local folder = Instance.new("Folder")
	folder.Name = if isPacks then "PacksBeacon" else "AlbumBeacon"
	folder.Parent = parent

	local pillarBase = (cf * CFrame.new(0, 14.4, -2.6)).Position
	addLightShaft(folder, "BeaconPillar", pillarBase, pillarBase + Vector3.new(0, 52, 0), accent, 3.4, 1.3, 0.5)

	local icon = Instance.new("Model")
	icon.Name = if isPacks then "PacksBeaconIcon" else "AlbumBeaconIcon"
	icon.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	local iconCF = cf * CFrame.new(0, 21.2, -1.6)
	if isPacks then
		makePart({
			name = "IconFrame", parent = icon, size = Vector3.new(5.0, 7.3, 0.28), cframe = iconCF,
			color = PALETTE.brushedMetal, material = Enum.Material.Metal, canCollide = false, castShadow = false,
		})
		local face = makePart({
			name = "IconPack", parent = icon, size = Vector3.new(4.6, 6.9, 0.36), cframe = iconCF,
			color = PALETTE.deepShadow, canCollide = false, castShadow = false,
		})
		addBoosterPackFace(face, Enum.NormalId.Back, "Base")
		addBoosterPackFace(face, Enum.NormalId.Front, "Base")
		icon.PrimaryPart = face
	else
		local spine = makePart({
			name = "AlbumSpine", parent = icon, size = Vector3.new(0.5, 6.4, 0.5), cframe = iconCF,
			color = PALETTE.brushedMetal, material = Enum.Material.Metal, canCollide = false, castShadow = false,
		})
		for _, side in { -1, 1 } do
			local hinge = iconCF * CFrame.Angles(0, math.rad(side * 18), 0)
			makePart({
				name = "AlbumCover_" .. (if side < 0 then "L" else "R"), parent = icon,
				size = Vector3.new(4.3, 6.2, 0.22), cframe = hinge * CFrame.new(side * 2.25, 0, -0.06),
				color = PALETTE.brushedMetal, material = Enum.Material.Metal, canCollide = false, castShadow = false,
			})
			local page = makePart({
				name = "AlbumPage_" .. (if side < 0 then "L" else "R"), parent = icon,
				size = Vector3.new(3.9, 5.8, 0.08), cframe = hinge * CFrame.new(side * 2.2, 0, 0.1),
				color = Color3.fromRGB(242, 240, 236), canCollide = false, castShadow = false,
			})
			addAlbumPageGui(page, if side < 0 then { true, true, true, false, true, false } else { true, false, true, true, false, false })
		end
		icon.PrimaryPart = spine
	end
	icon:SetAttribute("PhaseOffset", if isPacks then 0.6 else 2.4)
	icon.Parent = folder
	CollectionService:AddTag(icon, "FloatingMonument")
end

local function buildPlazaAttractions(root: Folder): ()
	local attractions = Instance.new("Folder")
	attractions.Name = "PlazaAttractions"
	attractions.Parent = root

	local function bayCF(deg: number, radius: number): CFrame
		local a = math.rad(deg)
		local pos = Vector3.new(math.cos(a) * radius, 0, math.sin(a) * radius)
		-- +Z points inward toward Plaza center (0,0,0)
		return CFrame.lookAt(pos, Vector3.zero) * CFrame.Angles(0, math.pi, 0)
	end

	local wayfinding = Instance.new("Folder")
	wayfinding.Name = "PlazaWayfinding"
	wayfinding.Parent = attractions
	buildArrivalSign(wayfinding)
	buildStationApproach(wayfinding, 22.5, "Loja", PALETTE.accentMagenta)
	buildStationApproach(wayfinding, 67.5, "Missoes", PALETTE.accentCyan)
	buildStationApproach(wayfinding, 112.5, "Fotos", PALETTE.accentMagenta)
	buildStationApproach(wayfinding, 157.5, "Roleta", PALETTE.accentGold)
	buildStationApproach(wayfinding, 202.5, "Album", PALETTE.accentGold)
	buildStationApproach(wayfinding, 337.5, "Fusao", PALETTE.accentGold)

	-- 5 Interactive Booths (all ProximityPrompt tags preserved!) + 3 Curated Landmarks
	buildPackShopBooth(attractions, bayCF(22.5, 57))
	buildQuestsTotem(attractions, bayCF(67.5, 56))
	buildPhotoStudioStation(attractions, bayCF(112.5, 56))
	buildLuckyWheelBooth(attractions, bayCF(157.5, 57))
	buildBinderGalleryBooth(attractions, bayCF(202.5, 57))
	buildArenaGuideBoard(attractions, bayCF(247.5, 56))
	buildStarlightLounge(attractions, bayCF(292.5, 56))
	buildCraftLabBooth(attractions, bayCF(337.5, 57))
	buildStationBeacon(attractions, bayCF(22.5, 57), "packs")
	buildStationBeacon(attractions, bayCF(202.5, 57), "album")

	-- 9 Real K-Pop Group Collector Gallery Steles (r = 68, offset from walkways)
	local groups = AssetManifest.getGroups()
	local groupCount = #groups
	for gIdx, groupName in groups do
		local a = ((gIdx - 1) / math.max(1, groupCount)) * (math.pi * 2) + math.rad(14)
		local degMod = (math.deg(a) % 45)
		if degMod < 10 then
			a += math.rad(12)
		elseif degMod > 35 then
			a -= math.rad(12)
		end

		local pos = Vector3.new(math.cos(a) * 68, 0, math.sin(a) * 68)
		local cf = CFrame.lookAt(pos, Vector3.zero) * CFrame.Angles(0, math.pi, 0)
		local featuredCard = pickTopCardByGroup(groupName)
		local accent = if gIdx % 3 == 0
			then PALETTE.accentGold
			elseif gIdx % 2 == 0 then PALETTE.accentCyan
			else PALETTE.accentMagenta

		makePart({ name = "SteleBase_" .. groupName, parent = attractions, size = Vector3.new(5.4, 0.9, 2.4), cframe = cf * CFrame.new(0, 0.45, 0), color = PALETTE.midnight, material = Enum.Material.Concrete })
		makePart({ name = "SteleFrame_" .. groupName, parent = attractions, size = Vector3.new(4.8, 7.6, 0.7), cframe = cf * CFrame.new(0, 4.7, 0), color = PALETTE.brushedMetal, material = Enum.Material.Metal })
		local cardSlab = makePart({ name = "SteleCard_" .. groupName, parent = attractions, size = Vector3.new(4.2, 6.3, 0.78), cframe = cf * CFrame.new(0, 4.9, 0), color = PALETTE.midnight, material = Enum.Material.SmoothPlastic, canCollide = false })
		addPhotocardFace(cardSlab, Enum.NormalId.Back, featuredCard, accent, 95, Vector2.new(380, 570))
		addPhotocardFace(cardSlab, Enum.NormalId.Front, featuredCard, accent, 95, Vector2.new(380, 570))
		makePart({ name = "SteleTopTrim_" .. groupName, parent = attractions, size = Vector3.new(4.8, 0.14, 0.8), cframe = cf * CFrame.new(0, 8.58, 0), color = accent, material = Enum.Material.Neon, canCollide = false, castShadow = false })
	end

end

local function buildArenaPerimeter(root: Folder): ()
	local perimeter = Instance.new("Folder")
	perimeter.Name = "ArenaTerrace"
	perimeter.Parent = root

	local wallRadius = 182
	local wallSegments = 24
	local segmentWidth = (2 * math.pi * wallRadius) / wallSegments + 1.8
	local stone = Color3.fromRGB(58, 62, 72)
	local pearl = Color3.fromRGB(112, 118, 132)
	local bronze = PALETTE.brushedMetal
	for i = 1, wallSegments do
		local angle = ((i - 0.5) / wallSegments) * (math.pi * 2)
		local position = Vector3.new(math.cos(angle) * wallRadius, 5, math.sin(angle) * wallRadius)
		local wall = CFrame.lookAt(position, Vector3.new(0, 5, 0))
		makePart({
			name = "RetainingWall", parent = perimeter, size = Vector3.new(segmentWidth, 10, 3),
			cframe = wall, color = stone, material = Enum.Material.Concrete,
		})
		makePart({
			name = "TerraceCornice", parent = perimeter, size = Vector3.new(segmentWidth, 0.68, 4.2),
			cframe = wall * CFrame.new(0, 4.75, 0), color = pearl, material = Enum.Material.Concrete,
			canCollide = false, castShadow = false,
		})
		makePart({
			name = "BronzeFrieze", parent = perimeter, size = Vector3.new(segmentWidth - 3, 0.26, 0.24),
			cframe = wall * CFrame.new(0, 3.8, -1.52), color = bronze, material = Enum.Material.Metal,
			canCollide = false, castShadow = false,
		})
		for _, x in { -segmentWidth * 0.46, segmentWidth * 0.46 } do
			makePart({
				name = "TerracePilaster", parent = perimeter, size = Vector3.new(1.5, 8.9, 1.1),
				cframe = wall * CFrame.new(x, -0.55, -1.6), color = pearl, material = Enum.Material.Concrete,
				canCollide = false, castShadow = false,
			})
		end
	end
end

-- Rectangular folded-paper shades and staggered ceiling rows inspired by Jinju lantern displays.
local LANTERN_PAPER = {
	{ Color3.fromRGB(118, 90, 52), Color3.fromRGB(226, 190, 128), Color3.fromRGB(255, 234, 194) },
	{ Color3.fromRGB(20, 46, 118), Color3.fromRGB(58, 122, 240), Color3.fromRGB(172, 208, 255) },
	{ Color3.fromRGB(88, 94, 108), Color3.fromRGB(214, 218, 228), Color3.fromRGB(250, 250, 252) },
	{ Color3.fromRGB(124, 84, 38), Color3.fromRGB(238, 184, 98), Color3.fromRGB(255, 228, 172) },
	{ Color3.fromRGB(30, 68, 120), Color3.fromRGB(98, 160, 232), Color3.fromRGB(202, 228, 255) },
	{ Color3.fromRGB(46, 50, 60), Color3.fromRGB(152, 142, 122), Color3.fromRGB(240, 222, 184) },
}
local LANTERN_FRAME = Color3.fromRGB(34, 38, 47)
local LANTERN_TRIM = Color3.fromRGB(188, 166, 126)

local function addPaperLantern(
	parent: Instance,
	canopy: CFrame,
	index: number,
	x: number,
	z: number,
	beamHeight: number,
	top: number,
	width: number,
	height: number,
	colours: { Color3 }
): ()
	local lantern = Instance.new("Model")
	lantern.Name = string.format("Lanterna_%02d", index)
	lantern.Parent = parent
	local position = canopy * CFrame.new(x, top, z)
	local drop = beamHeight - top
	makePart({
		name = "SuspensionCord", parent = lantern, size = Vector3.new(0.045, drop, 0.045),
		cframe = position * CFrame.new(0, drop * 0.5, 0), color = LANTERN_FRAME,
		canCollide = false, castShadow = false,
	})
	local panelHeight = height / 3
	for band, tint in colours do
		local panelWidth = width * (if band == 2 then 1 else 0.91)
		makePart({
			name = "ColoredPaper", parent = lantern, size = Vector3.new(panelWidth, panelHeight, panelWidth),
			cframe = position * CFrame.new(0, -(band - 0.5) * panelHeight, 0),
			color = tint, material = if band == 2 then Enum.Material.Neon else Enum.Material.Fabric,
			canCollide = false, castShadow = false,
		})
	end
	for seam = 0, 3 do
		local edgeWidth = width * (if seam == 1 or seam == 2 then 1.025 else 0.93)
		makePart({
			name = "PaperSeam", parent = lantern, size = Vector3.new(edgeWidth, if seam == 0 or seam == 3 then 0.1 else 0.055, edgeWidth),
			cframe = position * CFrame.new(0, -panelHeight * seam, 0), color = LANTERN_FRAME, material = Enum.Material.Wood,
			canCollide = false, castShadow = false,
		})
	end
	for _, side in { -1, 1 } do
		makePart({
			name = "ShadeRib", parent = lantern, size = Vector3.new(0.038, height, 0.038),
			cframe = position * CFrame.new(side * width * 0.46, -height * 0.5, -width * 0.489),
			color = LANTERN_FRAME, material = Enum.Material.Wood, canCollide = false, castShadow = false,
		})
	end
end

local function buildLanternCanopy(root: Instance, name: string, cf: CFrame, wide: boolean, paletteOffset: number): ()
	local pavilion = Instance.new("Model")
	pavilion.Name = name
	pavilion.Parent = root
	local beamHeight = if wide then 13.3 else 9.7
	local halfSpan = if wide then 8.7 else 3.9
	local shadeRows = if wide then { -2.4, 0, 2.4 } else { 0 }
	for _, side in { -1, 1 } do
		local x = side * halfSpan
		makePart({
			name = "AnchorFoot", parent = pavilion, size = Vector3.new(1.0, 0.56, 1.0),
			cframe = cf * CFrame.new(x, 0.28, 0), color = PALETTE.brushedMetal, material = Enum.Material.Slate,
			canCollide = false, castShadow = false,
		})
		makePart({
			name = "TimberPost", parent = pavilion, size = Vector3.new(0.43, beamHeight, 0.49),
			cframe = cf * CFrame.new(x, beamHeight * 0.5, 0), color = LANTERN_FRAME, material = Enum.Material.Wood,
			canCollide = false, castShadow = false,
		})
		makePart({
			name = "CopperPostCap", parent = pavilion, size = Vector3.new(0.58, 0.22, 0.61),
			cframe = cf * CFrame.new(x, beamHeight - 0.2, 0), color = LANTERN_TRIM, material = Enum.Material.Metal,
			canCollide = false, castShadow = false,
		})
	end
	local lanternIndex = 0
	for row, z in shadeRows do
		local beam = makePart({
			name = "LanternRail", parent = pavilion, size = Vector3.new(halfSpan * 2 + 1.4, 0.18, 0.33),
			cframe = cf * CFrame.new(0, beamHeight, z), color = LANTERN_FRAME, material = Enum.Material.Wood,
			canCollide = false, castShadow = false,
		})
		if z == 0 then
			local light = Instance.new("PointLight")
			light.Color = Color3.fromRGB(255, 216, 166)
			light.Range = if wide then 18 else 13
			light.Brightness = if wide then 0.9 else 0.45
			light.Shadows = false
			light.Parent = beam
		end
		local count = if wide then (if row == 2 then 5 else 4) else 3
		for column = 1, count do
			lanternIndex += 1
			local x = (column - (count + 1) * 0.5) * (if wide then 3.1 else 2.2)
			local top = beamHeight - 0.36 - ((column * 2 + row + paletteOffset) % 4) * 0.44
			local width = (if wide then 1.52 else 1.13) + ((column + row) % 3) * 0.16
			local height = (if wide then 3.25 else 2.45) + ((column + row * 2) % 3) * 0.36
			local colours = LANTERN_PAPER[(lanternIndex + paletteOffset + row - 1) % #LANTERN_PAPER + 1]
			addPaperLantern(pavilion, cf, lanternIndex, x, z, beamHeight, top, width, height, colours)
		end
	end
	if wide then
		for _, x in { -halfSpan, halfSpan } do
			makePart({
				name = "CanopyCrossbeam", parent = pavilion, size = Vector3.new(0.42, 0.38, 5.7),
				cframe = cf * CFrame.new(x, beamHeight - 0.12, 0), color = LANTERN_FRAME, material = Enum.Material.Wood,
				canCollide = false, castShadow = false,
			})
		end
	end
end

local function buildLanternGardens(root: Folder): ()
	local garden = Instance.new("Folder")
	garden.Name = "LuzesDaCoreia"
	garden.Parent = root
	for i = 1, 8 do
		local angle = math.rad((i - 1) * 45 + 33.5)
		local position = Vector3.new(math.cos(angle) * 43, 0, math.sin(angle) * 43)
		buildLanternCanopy(garden, "LanternasDaPraca_" .. i, CFrame.lookAt(position, Vector3.zero), false, i)
	end
	for i = 1, 4 do
		local angle = math.rad((i - 1) * 90 + 22.5)
		local position = Vector3.new(math.cos(angle) * 73, 0, math.sin(angle) * 73)
		buildLanternCanopy(garden, "GaleriaDeLanternas_" .. i, CFrame.lookAt(position, Vector3.zero), true, i * 2)
	end
end

-- 2.03-preview: concert searchlights from the four truss towers (Beams only, behind/above the
-- stage so the arrival sightline stays clear).
local function buildStageSearchlights(root: Folder): ()
	local folder = Instance.new("Folder")
	folder.Name = "StageSearchlights"
	folder.Parent = root
	local shafts = {
		{ from = Vector3.new(-13.1, 24.2, -13.1), to = Vector3.new(-46, 104, -78), color = PALETTE.accentMagenta },
		{ from = Vector3.new(-13.1, 24.2, -13.1), to = Vector3.new(-8, 112, -92), color = PALETTE.accentGold },
		{ from = Vector3.new(13.1, 24.2, -13.1), to = Vector3.new(46, 104, -78), color = PALETTE.accentMagenta },
		{ from = Vector3.new(13.1, 24.2, -13.1), to = Vector3.new(8, 112, -92), color = PALETTE.accentGold },
		{ from = Vector3.new(-13.1, 24.2, 13.1), to = Vector3.new(-64, 96, -26), color = PALETTE.accentCyan },
		{ from = Vector3.new(13.1, 24.2, 13.1), to = Vector3.new(64, 96, -26), color = PALETTE.accentCyan },
	}
	for index, shaft in shafts do
		addLightShaft(folder, "Searchlight_" .. tostring(index), shaft.from, shaft.to, shaft.color, 1.6, 9, 0.62)
	end
end

-- 2.03-preview: restyle the static FestivalHorizon skyline (424 parts, no lights) to the
-- graphite / electric-blue / champagne identity at server start. Colours only; geometry untouched.
local HORIZON_RESTYLE: { [string]: Color3 } = {
	["Metal 153,169,191"] = Color3.fromRGB(122, 128, 142),
	["Neon 255,194,119"] = Color3.fromRGB(255, 220, 172),
	["Neon 218,167,111"] = Color3.fromRGB(236, 202, 146),
	["Neon 132,201,226"] = Color3.fromRGB(84, 150, 255),
	["Neon 231,119,167"] = Color3.fromRGB(46, 118, 255),
	["Metal 218,167,111"] = Color3.fromRGB(196, 172, 128),
	["SmoothPlastic 153,169,191"] = Color3.fromRGB(104, 110, 124),
}

local function restyleFestivalHorizon(): ()
	local horizon = Workspace:FindFirstChild("FestivalHorizon")
	if not horizon then
		return
	end
	for _, item in horizon:GetDescendants() do
		if item:IsA("BasePart") then
			local c = item.Color
			local key = string.format("%s %d,%d,%d", item.Material.Name,
				math.floor(c.R * 255 + 0.5), math.floor(c.G * 255 + 0.5), math.floor(c.B * 255 + 0.5))
			local mapped = HORIZON_RESTYLE[key]
			if mapped then
				item.Color = mapped
			elseif item.Material ~= Enum.Material.Neon then
				-- violet/indigo masonry -> neutral cool graphite with the same value
				local _, sat, value = c:ToHSV()
				if sat > 0.12 then
					item.Color = Color3.fromHSV(0.62, 0.12, math.clamp(value * 0.82, 0.08, 0.6))
				end
			end
		end
	end
end

function WorldBuilderService.init(): ()
	configureLighting()
	styleBaseAndSpawn()

	local existing = Workspace:FindFirstChild("WorldScenery")
	if existing then
		existing:Destroy()
	end

	local root = Instance.new("Folder")
	root.Name = "WorldScenery"
	root.Parent = Workspace

	buildCentralPlaza(root)
	buildRadialWalkways(root)
	buildPlazaAttractions(root)
	buildLanternGardens(root)
	buildArenaPerimeter(root)
	buildStageSearchlights(root)
	restyleFestivalHorizon()
end

return WorldBuilderService
