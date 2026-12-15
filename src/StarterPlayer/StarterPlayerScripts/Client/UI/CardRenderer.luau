--!strict
-- Reusable 2:3 vertical K-pop photocard renderer for 2D UI grids, pack reveal, detail drawer, and 3D SurfaceGuis.
-- Implements A001 Holo Stage Pass finish:
--   - Rarity typographic seal ("RARA", "COMUM", etc.) in the footer beside the member name.
--   - "HOLO" typographic seal in the outer graphite border above the photo, with a thin prismatic reflection blade.
--   - Full photo intact (ScaleType.Fit), face unobstructed, legible with Holo shine OFF at 360px portrait.
--   - Non-Holo cards remain clean with no graphite Holo override and no top mutation badge.
-- Trio candidate adds the Angelical finish (existing mutation id "Celestial"):
--   - Ivory paper stock, engraved gold double rule, gold "ANGELICAL" seal with a thin aureole in the top band.
--   - Zero tint wash over the photo (mutationOverlay stays hidden); rarity seal stays in the footer, separate.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest"))
local MutationsConfig = require(Shared:WaitForChild("Config"):WaitForChild("MutationsConfig"))
local RaritiesConfig = require(Shared:WaitForChild("Config"):WaitForChild("RaritiesConfig"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local EconomyRules = require(Shared:WaitForChild("Rules"):WaitForChild("EconomyRules"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))
local CardWidgetFactory = require(script.Parent:WaitForChild("CardWidgetFactory"))
local StageCardStyler = require(script.Parent:WaitForChild("StageCardStyler"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

export type CardInstance = Types.CardInstance
export type MutationId = Types.MutationId
export type CardWidget = CardWidgetFactory.CardWidget

export type RenderOptions = {
	defId: number?,
	mutationId: MutationId?,
	isEquipped: boolean?,
	isSilhouette: boolean?,
	cashPerSec: number?,
	hideImage: boolean?,
	display: { [string]: any }?,
}

local RARITY_SEAL_LABELS: { [string]: string } = {
	Common = "COMUM",
	Rare = "RARA",
	Epic = "ÉPICA",
	Legendary = "LENDÁRIA",
	Mythic = "MÍTICA",
	Secret = "SECRETA",
}

local HOLO_STOCK_BG = Color3.fromRGB(36, 40, 50)
local HOLO_FOOTER_BG = Color3.fromRGB(27, 30, 39)
local HOLO_BORDER_STATIC = Color3.fromRGB(138, 148, 166)
local HOLO_MAT_STROKE_STATIC = Color3.fromRGB(102, 112, 130)

local STD_STOCK_BG = Color3.fromRGB(18, 21, 34)
local STD_FOOTER_BG = Color3.fromRGB(15, 18, 30)

local HOLO_SHINE_ATTR = "HoloShineEnabled"

-- Angelical (Celestial) editorial finish: ivory paper + champagne gold, photographic, no photo wash.
local ANGEL_MUTATION_ID = "Celestial"
local ANGEL_PAPER_TOP = Color3.fromRGB(251, 247, 238)
local ANGEL_PAPER_BOTTOM = Color3.fromRGB(236, 227, 207)
local ANGEL_MAT_BG = Color3.fromRGB(241, 234, 219)
local ANGEL_GOLD = Color3.fromRGB(193, 155, 82)
local ANGEL_GOLD_SOFT = Color3.fromRGB(221, 191, 128)
local ANGEL_INK = Color3.fromRGB(33, 28, 23)
local ANGEL_SEAL_BG = Color3.fromRGB(252, 249, 241)
local ANGEL_SEAL_INK = Color3.fromRGB(116, 86, 34)
local ANGEL_GROUP_INK = Color3.fromRGB(216, 194, 148)

-- Factory defaults restored whenever a reused widget leaves the Angelical finish.
local DEFAULT_MAT_BG = Color3.fromRGB(12, 14, 22)
local DEFAULT_GROUP_INK = Color3.fromRGB(166, 186, 212)
local DEFAULT_TITLE_INK = Color3.fromRGB(250, 252, 255)

type AngelDecor = {
	root: Frame,
	paper: Frame,
	rule: Frame,
	halo: Frame,
}

local CardRenderer = {}

CardRenderer.createCardWidget = CardWidgetFactory.create
CardRenderer.preloadAndVerifyAsset = CardWidgetFactory.preloadAndVerifyAsset

local _trackedHoloWidgets: { [CardWidget]: boolean } = {}
local _shineListeners: { (boolean) -> () } = {}
local _holoPointer: Vector2? = nil
local _holoPointerAt = -100
local _holoTime = 0
local _holoLoopBound = false

local function getLocalPlayer(): Player?
	return Players.LocalPlayer
end

local _angelDecor: { [CardWidget]: AngelDecor } = setmetatable({}, { __mode = "k" }) :: any

-- Finish family used by the reveal, album and workshop: rarity and finish are always separate concepts.
function CardRenderer.getFinishId(mutationId: string?): "base" | "holo" | "angelical" | "variant"
	if mutationId == nil or mutationId == "None" then
		return "base"
	elseif mutationId == "Holo" then
		return "holo"
	elseif mutationId == ANGEL_MUTATION_ID then
		return "angelical"
	end
	return "variant"
end

function CardRenderer.getFinishLabel(mutationId: string?): string
	local finish = CardRenderer.getFinishId(mutationId)
	if finish == "base" then
		return "Base"
	elseif finish == "holo" then
		return "Holo prismático"
	elseif finish == "angelical" then
		return "Angelical"
	end
	local mut = if mutationId then MutationsConfig.get(mutationId :: any) else nil
	return if mut then mut.displayName else tostring(mutationId)
end

local function ensureAngelicalDecor(widget: CardWidget): AngelDecor
	local existing = _angelDecor[widget]
	if existing and existing.root.Parent == widget.root then
		return existing
	end
	local stage = widget.isStageMode
	local compact = widget.isCompactMode
	local rootCorner = widget.root:FindFirstChildOfClass("UICorner")
	local radius = if rootCorner then rootCorner.CornerRadius.Offset else 12

	-- Sits behind PortraitMat (Z3) and Footer (Z6): only the ivory margins and top band show it.
	local holder = Instance.new("Frame")
	holder.Name = "AngelicalFinish"
	holder.Size = UDim2.fromScale(1, 1)
	holder.BackgroundTransparency = 1
	holder.BorderSizePixel = 0
	holder.ZIndex = 1
	holder.Visible = false
	holder.Parent = widget.root

	local paper = Instance.new("Frame")
	paper.Name = "IvoryPaper"
	paper.Size = UDim2.fromScale(1, 1)
	paper.BackgroundColor3 = Color3.new(1, 1, 1)
	paper.BorderSizePixel = 0
	paper.ZIndex = 1
	paper.Parent = holder
	UIHelpers.addCorner(paper, radius)
	local paperGrad = Instance.new("UIGradient")
	paperGrad.Rotation = 90
	paperGrad.Color = ColorSequence.new(ANGEL_PAPER_TOP, ANGEL_PAPER_BOTTOM)
	paperGrad.Parent = paper

	local inset = if stage then 10 elseif compact then 3 else 5
	local rule = Instance.new("Frame")
	rule.Name = "EngravedGoldRule"
	rule.AnchorPoint = Vector2.new(0.5, 0.5)
	rule.Position = UDim2.fromScale(0.5, 0.5)
	rule.Size = UDim2.new(1, -inset * 2, 1, -inset * 2)
	rule.BackgroundTransparency = 1
	rule.BorderSizePixel = 0
	rule.ZIndex = 2
	rule.Parent = holder
	UIHelpers.addCorner(rule, math.max(2, radius - math.floor(inset * 0.5)))
	UIHelpers.addStroke(rule, ANGEL_GOLD_SOFT, if stage then 2.2 else 1, 0.18)

	-- Thin aureole: its lower arc tucks behind the ANGELICAL seal, the upper arc floats above it.
	local halo = Instance.new("Frame")
	halo.Name = "Aureole"
	halo.AnchorPoint = Vector2.new(0.5, 0.5)
	halo.Position = UDim2.fromScale(0.5, 0.02)
	halo.Size = UDim2.fromScale(0.26, if compact then 0.032 else 0.03)
	halo.BackgroundTransparency = 1
	halo.BorderSizePixel = 0
	halo.ZIndex = 6
	halo.Parent = holder
	local haloCorner = Instance.new("UICorner")
	haloCorner.CornerRadius = UDim.new(0.5, 0)
	haloCorner.Parent = halo
	UIHelpers.addStroke(halo, ANGEL_GOLD, if stage then 3 elseif compact then 1 else 1.5, 0.05)

	local decor: AngelDecor = { root = holder, paper = paper, rule = rule, halo = halo }
	_angelDecor[widget] = decor
	return decor
end

local function hideAngelicalDecor(widget: CardWidget): ()
	local decor = _angelDecor[widget]
	if decor then
		decor.root.Visible = false
	end
end

-- Restores the factory look on reused widgets (album pool, reveal, drawer, stage) after an Angelical card.
local function resetFinishDefaults(widget: CardWidget): ()
	hideAngelicalDecor(widget)
	widget.portraitMat.BackgroundColor3 = DEFAULT_MAT_BG
	widget.groupLabel.TextColor3 = DEFAULT_GROUP_INK
	widget.titleLabel.TextColor3 = DEFAULT_TITLE_INK
	widget.mutationBadge.Font = Enum.Font.GothamBlack
end

local function applyAngelicalFinish(widget: CardWidget): ()
	local decor = ensureAngelicalDecor(widget)
	decor.root.Visible = true
	widget.root.BackgroundColor3 = ANGEL_PAPER_BOTTOM
	widget.footer.BackgroundColor3 = ANGEL_INK
	widget.borderStroke.Color = ANGEL_GOLD
	widget.borderStroke.Transparency = 0
	widget.portraitMat.BackgroundColor3 = ANGEL_MAT_BG
	widget.portraitMatStroke.Color = ANGEL_GOLD_SOFT
	widget.portraitMatStroke.Thickness = if widget.isStageMode then 2.4 elseif widget.isCompactMode then 1.0 else 1.4
	widget.portraitMatStroke.Transparency = 0.08
	widget.holoFrameSheen.Visible = false
	widget.holoTopBlade.Visible = false
	widget.holoEdgeGradient.Enabled = false
	widget.mutationBadge.Text = "ANGELICAL"
	widget.mutationBadge.Font = if widget.isCompactMode then Enum.Font.GothamBlack else Enum.Font.GothamBold
	widget.mutationBadge.BackgroundColor3 = ANGEL_SEAL_BG
	widget.mutationBadge.TextColor3 = ANGEL_SEAL_INK
	widget.mutationSealStroke.Color = ANGEL_GOLD
	widget.mutationSealStroke.Transparency = 0.05
	widget.mutationBadge.Visible = true
	widget.topLeftRule.Visible = true
	widget.topRightRule.Visible = true
	widget.topLeftRule.BackgroundColor3 = ANGEL_GOLD
	widget.topRightRule.BackgroundColor3 = ANGEL_GOLD
	widget.groupLabel.TextColor3 = ANGEL_GROUP_INK
	widget.titleLabel.TextColor3 = ANGEL_PAPER_TOP
	-- Photo stays whole and untinted: the finish lives on paper, rules and seal only.
	widget.mutationOverlay.Visible = false
end

function CardRenderer.getRaritySealLabel(rarityId: string?): string
	if rarityId and RARITY_SEAL_LABELS[rarityId] then
		return RARITY_SEAL_LABELS[rarityId]
	end
	local rarity = if rarityId then RaritiesConfig.get(rarityId) else nil
	return if rarity then string.upper(rarity.displayName) else ""
end

function CardRenderer.isHoloShineEnabled(): boolean
	local lp = getLocalPlayer()
	if lp then
		local attr = lp:GetAttribute(HOLO_SHINE_ATTR)
		if type(attr) == "boolean" then
			return attr
		end
	end
	return not GuiService.ReducedMotionEnabled
end

local function applyHoloShineVisual(widget: CardWidget, shineOn: boolean): ()
	if widget.currentMutationId ~= "Holo" then
		widget.holoFrameSheen.Visible = false
		widget.holoTopBlade.Visible = false
		widget.holoEdgeGradient.Enabled = false
		return
	end

	widget.holoFrameSheen.Visible = shineOn
	widget.holoTopBlade.Visible = shineOn
	widget.holoEdgeGradient.Enabled = shineOn

	if shineOn then
		widget.borderStroke.Color = Color3.fromRGB(168, 182, 204)
		widget.portraitMatStroke.Color = Color3.new(1, 1, 1)
		widget.portraitMatStroke.Thickness = if widget.isStageMode then 3.2 elseif widget.isCompactMode then 1.2 else 1.6
		widget.portraitMatStroke.Transparency = 0.14
		widget.topLeftRule.BackgroundColor3 = Color3.fromRGB(178, 198, 224)
		widget.topRightRule.BackgroundColor3 = Color3.fromRGB(178, 198, 224)
	else
		widget.borderStroke.Color = HOLO_BORDER_STATIC
		widget.portraitMatStroke.Color = HOLO_MAT_STROKE_STATIC
		widget.portraitMatStroke.Thickness = if widget.isStageMode then 2.4 else 1.1
		widget.portraitMatStroke.Transparency = 0.25
		widget.topLeftRule.BackgroundColor3 = Color3.fromRGB(142, 152, 170)
		widget.topRightRule.BackgroundColor3 = Color3.fromRGB(142, 152, 170)
		widget.holoFrameGradient.Offset = Vector2.zero
		widget.holoTopBladeGradient.Offset = Vector2.zero
		widget.holoEdgeGradient.Offset = Vector2.zero
	end
end

local function refreshAllHoloWidgets(): ()
	local shineOn = CardRenderer.isHoloShineEnabled()
	for widget in _trackedHoloWidgets do
		if not widget.root.Parent then
			_trackedHoloWidgets[widget] = nil
		else
			applyHoloShineVisual(widget, shineOn)
		end
	end
end

local function notifyShineListeners(): ()
	local shineOn = CardRenderer.isHoloShineEnabled()
	refreshAllHoloWidgets()
	for _, cb in _shineListeners do
		pcall(cb, shineOn)
	end
end

function CardRenderer.setHoloShineEnabled(enabled: boolean): ()
	local lp = getLocalPlayer()
	if lp then
		lp:SetAttribute(HOLO_SHINE_ATTR, enabled == true)
	else
		notifyShineListeners()
	end
end

function CardRenderer.onHoloShineChanged(cb: (boolean) -> ()): () -> ()
	table.insert(_shineListeners, cb)
	return function()
		local idx = table.find(_shineListeners, cb)
		if idx then
			table.remove(_shineListeners, idx)
		end
	end
end

local function ensureHoloLoop(): ()
	if _holoLoopBound then
		return
	end
	_holoLoopBound = true

	local lp = getLocalPlayer()
	if lp then
		if lp:GetAttribute(HOLO_SHINE_ATTR) == nil then
			lp:SetAttribute(HOLO_SHINE_ATTR, not GuiService.ReducedMotionEnabled)
		end
		lp:GetAttributeChangedSignal(HOLO_SHINE_ATTR):Connect(notifyShineListeners)
	end

	GuiService:GetPropertyChangedSignal("ReducedMotionEnabled"):Connect(function()
		if GuiService.ReducedMotionEnabled then
			CardRenderer.setHoloShineEnabled(false)
		end
	end)

	UserInputService.InputChanged:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
			_holoPointer = Vector2.new(input.Position.X, input.Position.Y)
			_holoPointerAt = _holoTime
		end
	end)

	RunService.RenderStepped:Connect(function(dt: number)
		if not CardRenderer.isHoloShineEnabled() then
			return
		end
		_holoTime += dt
		local sweep = math.sin(_holoTime * 1.15) * 0.40
		local pointer = _holoPointer
		local pointerFresh = pointer ~= nil and (_holoTime - _holoPointerAt) < 2.2

		for widget in _trackedHoloWidgets do
			if not widget.root.Parent then
				_trackedHoloWidgets[widget] = nil
				continue
			end
			if not widget.root.Visible or widget.currentMutationId ~= "Holo" or not widget.holoFrameSheen.Visible then
				continue
			end
			local offset = sweep
			if pointerFresh and pointer then
				local pos = widget.root.AbsolutePosition
				local size = widget.root.AbsoluteSize
				if size.X > 1
					and pointer.X >= pos.X - size.X * 0.35 and pointer.X <= pos.X + size.X * 1.35
					and pointer.Y >= pos.Y - size.Y * 0.20 and pointer.Y <= pos.Y + size.Y * 1.20 then
					offset = math.clamp((pointer.X - pos.X) / size.X - 0.5, -0.52, 0.52)
				end
			end
			widget.holoFrameGradient.Offset = Vector2.new(offset, 0)
			widget.holoFrameGradient.Rotation = -28 + offset * 18
			widget.holoTopBladeGradient.Offset = Vector2.new(offset * 0.85, 0)
			widget.holoEdgeGradient.Offset = Vector2.new(offset * 0.75, 0)
			widget.holoEdgeGradient.Rotation = -25 + offset * 20
		end
	end)
end

function CardRenderer.unloadImage(widget: CardWidget): ()
	widget.artImage.Image = ""
	widget.artImage.Visible = false
	widget.fallbackFrame.Visible = true
	widget.isImageUnloaded = true
end

function CardRenderer.restoreImage(widget: CardWidget): ()
	local defId = widget.currentDefId
	local assetId = widget.currentAssetId
	if not defId or AssetManifest.isPlaceholderAsset(assetId) or CardWidgetFactory.isAssetBroken(assetId) then
		CardRenderer.unloadImage(widget)
		return
	end
	local seq = widget._renderSeq
	widget.isImageUnloaded = false
	-- rbxthumb:// decal URIs render natively on ImageLabel; hide colorful fallback behind Fit mat so letterbox stays matte dark
	if string.sub(assetId, 1, 11) == "rbxthumb://" then
		widget.artImage.Image = assetId
		widget.artImage.Visible = true
		widget.fallbackFrame.Visible = false
		return
	end
	CardWidgetFactory.preloadAndVerifyAsset(defId, assetId, function(ok: boolean)
		if widget._renderSeq ~= seq or widget.isImageUnloaded then
			return
		end
		if ok then
			widget.artImage.Image = assetId
			widget.artImage.Visible = true
			widget.fallbackFrame.Visible = false
		else
			widget.artImage.Image = ""
			widget.artImage.Visible = false
			widget.fallbackFrame.Visible = true
		end
	end, widget.onBrokenAsset)
end

function CardRenderer.clearWidget(widget: CardWidget): ()
	widget._renderSeq += 1
	widget.currentDefId = nil
	widget.currentAssetId = ""
	widget.currentMutationId = "None"
	_trackedHoloWidgets[widget] = nil
	widget.holoFrameSheen.Visible = false
	widget.holoTopBlade.Visible = false
	widget.holoEdgeGradient.Enabled = false
	resetFinishDefaults(widget)
	CardRenderer.unloadImage(widget)
	widget.root.Visible = false
end

local function configureZones(widget: CardWidget, hasTopMutation: boolean): ()
	if hasTopMutation then
		widget.topBorder.Visible = true
		widget.portraitMat.Position = UDim2.fromScale(0.052, if widget.isCompactMode then 0.110 else 0.104)
		widget.portraitMat.Size = UDim2.fromScale(0.896, if widget.isCompactMode then 0.585 else 0.598)
	else
		widget.topBorder.Visible = false
		widget.portraitMat.Position = UDim2.fromScale(0.050, if widget.isCompactMode then 0.046 else 0.042)
		widget.portraitMat.Size = UDim2.fromScale(0.900, if widget.isCompactMode then 0.650 else 0.660)
	end
end

function CardRenderer.renderCard(widget: CardWidget, card: CardInstance?, opts: RenderOptions?): ()
	ensureHoloLoop()
	widget._renderSeq += 1
	local defId = if card then card.defId elseif opts then opts.defId else nil
	local def: any = if defId then AssetManifest.getCard(defId) else nil
	if not def and card and card.meta and type(card.meta.display) == "table" then
		def = card.meta.display
	elseif not def and opts and type(opts.display) == "table" then
		def = opts.display
	end
	if not def then
		CardRenderer.clearWidget(widget)
		return
	end

	widget.root.Visible = true
	widget.currentDefId = def.defId
	widget.currentAssetId = def.imageAssetId

	local isSilhouette = opts ~= nil and opts.isSilhouette == true
	local rarity = RaritiesConfig.get(def.rarity)
	local mutId: MutationId = if card then card.mutationId elseif opts and opts.mutationId then opts.mutationId else "None"
	local mut = MutationsConfig.get(mutId)
	local rarityColor = if rarity then UIHelpers.rgbToColor3(rarity.color) else UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle)
	local raritySealText = CardRenderer.getRaritySealLabel(def.rarity)

	widget.currentMutationId = if isSilhouette then "None" else mutId
	resetFinishDefaults(widget)

	if isSilhouette then
		_trackedHoloWidgets[widget] = nil
		configureZones(widget, false)
		widget.root.BackgroundColor3 = STD_STOCK_BG
		widget.footer.BackgroundColor3 = STD_FOOTER_BG
		widget.borderStroke.Color = UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle)
		widget.portraitMatStroke.Color = UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle)
		widget.portraitMatStroke.Transparency = 0.55
		widget.holoFrameSheen.Visible = false
		widget.holoTopBlade.Visible = false
		widget.holoEdgeGradient.Enabled = false
		widget.fallbackGradient.Color = ColorSequence.new(Color3.fromRGB(28, 30, 44), Color3.fromRGB(16, 16, 26))
		widget.monogramLabel.Text = "?"
		widget.groupLabel.Text = if def.era ~= "" then string.format("%s  •  %s", string.upper(def.group), def.era) else string.upper(def.group)
		widget.titleLabel.Text = "???"
		widget.eraLabel.Text = def.era
		widget.rateLabel.Text = ""
		widget.rarityBadge.Text = raritySealText
		widget.rarityAccentBar.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle)
		widget.raritySealStroke.Color = UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle)
		widget.raritySealFrame.Visible = raritySealText ~= ""
		widget.mutationBadge.Visible = false
		widget.mutationOverlay.Visible = false
		widget.retiredBadge.Visible = false
		widget.lockBadge.Visible = false
		widget.equippedBadge.Visible = false
		StageCardStyler.updateRarityAccent(widget, UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle))
		CardRenderer.unloadImage(widget)
		return
	end

	widget.fallbackGradient.Color = ColorSequence.new(
		UIHelpers.rgbToColor3(def.fallback.primaryColor),
		UIHelpers.rgbToColor3(def.fallback.secondaryColor)
	)
	widget.monogramLabel.Text = def.fallback.monogram
	widget.groupLabel.Text = if def.era ~= "" then string.format("%s  •  %s", string.upper(def.group), def.era) else string.upper(def.group)
	if widget.isStageMode then
		widget.groupLabel.Text = string.upper(def.group)
	end
	widget.titleLabel.Text = def.memberName
	widget.eraLabel.Text = def.era

	local rate = if opts and opts.cashPerSec ~= nil
		then opts.cashPerSec
		elseif card then EconomyRules.cardCashPerSec(card, def)
		elseif rarity then rarity.baseCashPerSec * (if mut then mut.cashMultiplier else 1)
		else 0
	if (card and card.origin == "exclusive") or (opts and type(opts.display) == "table") then
		widget.rateLabel.Text = "EXCLUSIVA"
	elseif card and card.origin == "admin_grant" then
		widget.rateLabel.Text = "MOD · $0/s"
	else
		widget.rateLabel.Text = "+" .. UIHelpers.formatCash(rate) .. "/s"
	end

	-- Footer typographic rarity seal ("RARA", "COMUM", etc.) next to the member name
	widget.rarityBadge.Text = raritySealText
	widget.rarityBadge.TextColor3 = Color3.fromRGB(238, 245, 255)
	widget.rarityAccentBar.BackgroundColor3 = rarityColor
	widget.raritySealStroke.Color = rarityColor
	widget.raritySealStroke.Transparency = 0.28
	widget.raritySealFrame.BackgroundColor3 = Color3.fromRGB(16, 20, 31)
	widget.raritySealFrame.Visible = raritySealText ~= ""
	StageCardStyler.updateRarityAccent(widget, rarityColor)

	-- Top outer border mutation treatment (Holo graphite border + engraved HOLO seal vs non-Holo clean card)
	local isHolo = mut ~= nil and mut.id == "Holo"
	local isAngelical = mut ~= nil and mut.id == ANGEL_MUTATION_ID
	local hasOtherMut = mut ~= nil and mut.id ~= "None" and not isHolo and not isAngelical

	if isAngelical then
		-- Angelical editorial finish: seal above the photo (same zone as HOLO), ivory/gold frame, clean portrait.
		_trackedHoloWidgets[widget] = nil
		configureZones(widget, true)
		applyAngelicalFinish(widget)
	elseif isHolo then
		configureZones(widget, true)
		widget.root.BackgroundColor3 = HOLO_STOCK_BG
		widget.footer.BackgroundColor3 = HOLO_FOOTER_BG
		widget.mutationBadge.Text = "HOLO"
		widget.mutationBadge.BackgroundColor3 = Color3.fromRGB(22, 25, 33)
		widget.mutationBadge.TextColor3 = Color3.fromRGB(242, 246, 252)
		widget.mutationSealStroke.Color = Color3.fromRGB(186, 198, 214)
		widget.mutationSealStroke.Transparency = 0.22
		widget.mutationBadge.Visible = true
		widget.topLeftRule.Visible = true
		widget.topRightRule.Visible = true
		-- Zero tint wash over the photo for Holo: prismatic blade lives on the graphite frame & bezel.
		widget.mutationOverlay.Visible = false
		_trackedHoloWidgets[widget] = true
		applyHoloShineVisual(widget, CardRenderer.isHoloShineEnabled())
	elseif hasOtherMut and mut then
		_trackedHoloWidgets[widget] = nil
		configureZones(widget, true)
		widget.root.BackgroundColor3 = STD_STOCK_BG
		widget.footer.BackgroundColor3 = STD_FOOTER_BG
		local tint = UIHelpers.rgbToColor3(mut.tintColor)
		widget.borderStroke.Color = tint
		widget.portraitMatStroke.Color = tint
		widget.portraitMatStroke.Thickness = 1.1
		widget.portraitMatStroke.Transparency = 0.45
		widget.holoFrameSheen.Visible = false
		widget.holoTopBlade.Visible = false
		widget.holoEdgeGradient.Enabled = false
		widget.mutationBadge.Text = mut.badgeText
		widget.mutationBadge.BackgroundColor3 = Color3.fromRGB(20, 23, 35)
		widget.mutationBadge.TextColor3 = tint:Lerp(Color3.new(1, 1, 1), 0.45)
		widget.mutationSealStroke.Color = tint
		widget.mutationSealStroke.Transparency = 0.25
		widget.mutationBadge.Visible = true
		widget.topLeftRule.Visible = true
		widget.topRightRule.Visible = true
		widget.topLeftRule.BackgroundColor3 = tint
		widget.topRightRule.BackgroundColor3 = tint
		-- 2.03-preview: never wash the photo (face stays clean); the finish lives on the frame,
		-- the tinted top seal and the border. The overlay stays configured but hidden.
		widget.mutationOverlay.Visible = false
		widget.mutationOverlay.BackgroundTransparency = 0.84
		widget.mutationGradient.Color = UIHelpers.makeColorSequence(mut.gradientStops)
		widget.mutationGradient.Rotation = mut.gradientRotation
	else
		-- Non-Holo standard card: clean frame, no top mutation border, no Holo sheen, rarity seal in footer.
		_trackedHoloWidgets[widget] = nil
		configureZones(widget, false)
		widget.root.BackgroundColor3 = STD_STOCK_BG
		widget.footer.BackgroundColor3 = STD_FOOTER_BG
		widget.borderStroke.Color = rarityColor
		widget.portraitMatStroke.Color = rarityColor
		widget.portraitMatStroke.Thickness = 1.0
		widget.portraitMatStroke.Transparency = 0.55
		widget.holoFrameSheen.Visible = false
		widget.holoTopBlade.Visible = false
		widget.holoEdgeGradient.Enabled = false
		widget.mutationBadge.Visible = false
		widget.mutationOverlay.Visible = false
	end

	widget.retiredBadge.Visible = def.status == "RETIRED"
	widget.equippedBadge.Visible = opts ~= nil and opts.isEquipped == true
	if card and card.lockState == "locked" then
		widget.lockBadge.Text = "LOCK"
		widget.lockBadge.Visible = true
	elseif card and card.lockState == "trade_escrow" then
		widget.lockBadge.Text = "ESCROW"
		widget.lockBadge.Visible = true
	else
		widget.lockBadge.Visible = false
	end

	if opts and opts.hideImage then
		CardRenderer.unloadImage(widget)
	else
		CardRenderer.restoreImage(widget)
	end
end

return CardRenderer
