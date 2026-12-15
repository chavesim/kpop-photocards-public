--!strict
-- K-pop Photocard Collection Photobook / Album Index View.
-- Editorial K-pop photobook aesthetic scoped strictly to the Album:
--   - Expressive header with integrated collection progress & milestone CTA
--   - Deep plum-graphite surface with restrained rose-magenta & champagne-gold accents
--   - Visually separated Minha Bias action vs. localized "Todos" + group filter rail
--   - Photo-dominant collection pockets reusing CardRenderer (A001 Holo preserved above photo,
--     full photo via ScaleType.Fit, rarity seal beside member name, 2 columns in portrait)
--   - Original discreet photocard reverse for undiscovered cards & tap-to-inspect CardDetailDrawer
--   - Fixed 12-cell paginated pool (explicitly clearing .Image = "" on page switch/close)
-- Trio candidate "Photobook de Eras" (cosmetic only, derived from indexUnlocked; nothing persisted):
--   - Page 1 is the volume cover ("Capa") featuring up to 3 Minha Bias and the era index ("Sumário").
--   - Every other page is one era (group x chapter) with a printed insert header ("encarte").
--   - Completing an era frames its pages in gold ("moldura") and unlocks that chapter's cover theme
--     for this session; Angelical cards keep their ivory/gold finish inside the pockets.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest"))
local PhotobookErasConfig = require(Shared:WaitForChild("Config"):WaitForChild("PhotobookErasConfig"))
local ProgressionConfig = require(Shared:WaitForChild("Config"):WaitForChild("ProgressionConfig"))
local RaritiesConfig = require(Shared:WaitForChild("Config"):WaitForChild("RaritiesConfig"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local CardDetailDrawer = require(script.Parent:WaitForChild("CardDetailDrawer"))
local CardRenderer = require(script.Parent:WaitForChild("CardRenderer"))
local MinhaBias = require(script.Parent:WaitForChild("MinhaBiasView"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

type CardDefinition = Types.CardDefinition
type CardInstance = Types.CardInstance
type BinderMilestoneDefinition = ProgressionConfig.BinderMilestoneDefinition
type EraPage = PhotobookErasConfig.EraPage
type EraProgress = PhotobookErasConfig.EraProgress
type EraChapter = PhotobookErasConfig.EraChapter

local PAGE_SIZE = 12 -- Fixed small pool to keep mobile texture RAM minimal
local COMPACT_BREAKPOINT_PX = 560

-- 2.03-preview: photobook palette moved to graphite surfaces + electric-blue accent + champagne gold
-- (key names kept from 2.02: accentRose* = electric blue).
local PALETTE = {
	coverTop = Color3.fromRGB(30, 33, 42),
	coverBottom = Color3.fromRGB(17, 19, 25),
	coverBorder = Color3.fromRGB(74, 82, 100),
	headerDivider = Color3.fromRGB(48, 54, 68),

	surfaceQuiet = Color3.fromRGB(30, 34, 44),
	surfaceElevated = Color3.fromRGB(40, 45, 58),
	pocketStock = Color3.fromRGB(26, 29, 38),
	pocketFooter = Color3.fromRGB(20, 23, 30),
	pocketBorder = Color3.fromRGB(72, 80, 98),

	backTop = Color3.fromRGB(31, 35, 46),
	backBottom = Color3.fromRGB(19, 22, 29),
	backFooter = Color3.fromRGB(19, 22, 29),
	backLine = Color3.fromRGB(96, 108, 134),
	backText = Color3.fromRGB(146, 156, 178),

	inkPrimary = Color3.fromRGB(245, 246, 250),
	inkSecondary = Color3.fromRGB(186, 193, 208),
	inkMuted = Color3.fromRGB(140, 148, 166),

	accentRose = Color3.fromRGB(34, 98, 240), -- = UITheme accentPink fill: "1ª" badge text 4.8:1 (AA)
	accentRoseSoft = Color3.fromRGB(120, 180, 255),
	accentRoseSurface = Color3.fromRGB(24, 36, 64),
	accentRoseBorder = Color3.fromRGB(64, 128, 255),

	biasSurface = Color3.fromRGB(26, 38, 66),
	biasBorder = Color3.fromRGB(88, 150, 255),
	biasGlyph = Color3.fromRGB(150, 196, 255),

	goldCta = Color3.fromRGB(236, 204, 140),
	goldInk = Color3.fromRGB(20, 22, 28),
	progressTrack = Color3.fromRGB(40, 45, 58),

	-- Photobook de Eras: gold "moldura" for completed eras + insert ("encarte") surfaces
	gold = Color3.fromRGB(214, 182, 120),
	goldSoft = Color3.fromRGB(244, 218, 160),
	goldSurface = Color3.fromRGB(40, 36, 30),
}

type CoverTheme = {
	label: string,
	top: Color3,
	bottom: Color3,
	accent: Color3,
	stroke: Color3,
}

-- Session-only cosmetic cover themes; a chapter theme unlocks when any era of that chapter is complete.
local COVER_THEMES: { [string]: CoverTheme } = {
	default = {
		label = "Capa padrão",
		top = Color3.fromRGB(36, 42, 58),
		bottom = Color3.fromRGB(16, 18, 25),
		accent = Color3.fromRGB(236, 204, 140),
		stroke = Color3.fromRGB(86, 100, 130),
	},
	debut = {
		label = "Capa Debut",
		top = Color3.fromRGB(76, 40, 72),
		bottom = Color3.fromRGB(28, 16, 34),
		accent = Color3.fromRGB(255, 178, 212),
		stroke = Color3.fromRGB(236, 150, 192),
	},
	ouro = {
		label = "Capa Ouro",
		top = Color3.fromRGB(84, 64, 30),
		bottom = Color3.fromRGB(28, 21, 13),
		accent = Color3.fromRGB(246, 210, 134),
		stroke = Color3.fromRGB(214, 176, 98),
	},
	diamante = {
		label = "Capa Diamante",
		top = Color3.fromRGB(36, 56, 84),
		bottom = Color3.fromRGB(13, 19, 33),
		accent = Color3.fromRGB(186, 226, 255),
		stroke = Color3.fromRGB(150, 196, 236),
	},
	eclipse = {
		label = "Capa Eclipse",
		top = Color3.fromRGB(40, 24, 64),
		bottom = Color3.fromRGB(9, 7, 18),
		accent = Color3.fromRGB(210, 186, 255),
		stroke = Color3.fromRGB(172, 142, 238),
	},
}

type CardBackVisual = {
	root: Frame,
	codeLabel: TextLabel,
	editionLabel: TextLabel,
}

type PocketSlot = {
	frame: Frame,
	widget: CardRenderer.CardWidget,
	cardBack: CardBackVisual,
	firstTag: TextLabel,
	boundUid: string?,
	isUnlocked: boolean,
	isHolo: boolean,
	isAngelical: boolean,
	isFirst: boolean,
}

type InsertBand = {
	root: Frame,
	stroke: UIStroke,
	numeral: TextLabel,
	kicker: TextLabel,
	title: TextLabel,
	count: TextLabel,
	code: TextLabel,
	rule: Frame,
}

type CoverRow = {
	button: TextButton,
	numeral: TextLabel,
	title: TextLabel,
	sub: TextLabel,
	count: TextLabel,
	status: TextLabel,
	fill: Frame,
	stroke: UIStroke?,
}

-- Cover bias print: whole photo (ScaleType.Fit) on a finish-coloured mat; finish seal above the photo,
-- rarity seal under the member name (finish and rarity never share a label).
type CoverBiasCard = {
	slot: Frame,
	card: TextButton,
	stroke: UIStroke,
	prism: UIGradient,
	photo: ImageLabel,
	finishTag: TextLabel,
	name: TextLabel,
	rarity: TextLabel,
	placeholder: TextButton,
}

type CoverView = {
	root: ScrollingFrame,
	art: Frame,
	artGradient: UIGradient,
	artStroke: UIStroke,
	artRule: UIStroke,
	kicker: TextLabel,
	title: TextLabel,
	sub: TextLabel,
	themeSeal: TextLabel,
	themeSealStroke: UIStroke,
	biasRow: Frame,
	biasCards: { CoverBiasCard },
	themeBtn: TextButton,
	editBiasBtn: TextButton,
	rows: { CoverRow },
}

-- Cover print finishes (mirrors the approved card language at thumbnail scale).
local COVER_PRINT = {
	baseMat = Color3.fromRGB(24, 19, 34),
	photoMat = Color3.fromRGB(12, 10, 18),
	holoMat = Color3.fromRGB(36, 40, 50),
	angelMat = Color3.fromRGB(241, 234, 219),
	angelGold = Color3.fromRGB(193, 155, 82),
	angelInk = Color3.fromRGB(33, 28, 23),
	angelSealInk = Color3.fromRGB(116, 86, 34),
	angelPhotoMat = Color3.fromRGB(232, 224, 206),
}

local HOLO_PRISM = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 176, 218)),
	ColorSequenceKeypoint.new(0.35, Color3.fromRGB(168, 226, 255)),
	ColorSequenceKeypoint.new(0.7, Color3.fromRGB(212, 196, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 228, 172)),
})

local function buildGroupList(): { string }
	local out: { string } = { "ALL" }
	for _, grp in AssetManifest.getGroups() do
		table.insert(out, grp)
	end
	return out
end

local function formatGroupLabel(grp: string): string
	return if grp == "ALL" then "Todos" else grp
end

local function usesDirectionalFocus(): boolean
	local preferred = UserInputService.PreferredInput
	return preferred == Enum.PreferredInput.Gamepad
		or preferred == Enum.PreferredInput.MicroGamepad
end

local BinderView = {}

local _trove: any = nil
local _net: any = nil
local _state: any = nil
local _shell: UIHelpers.ModalShell? = nil
local _kickerLabel: TextLabel? = nil
local _headerSep: Frame? = nil
local _progressCountLabel: TextLabel? = nil
local _progressPctLabel: TextLabel? = nil
local _progressFill: Frame? = nil
local _milestoneBtn: TextButton? = nil
local _milestoneStroke: UIStroke? = nil
local _biasBtn: TextButton? = nil
local _toolbarDivider: Frame? = nil
local _actionStrip: Frame? = nil
local _groupBar: ScrollingFrame? = nil
local _filterRule: Frame? = nil
local _pageLabel: TextLabel? = nil
local _prevBtn: TextButton? = nil
local _nextBtn: TextButton? = nil
local _pager: Frame? = nil
local _gridFrame: ScrollingFrame? = nil
local _gridLayout: UIGridLayout? = nil
local _contentPadding: UIPadding? = nil

local _claimableMilestoneId: string? = nil
local _groupButtons: { [string]: TextButton } = {}
local _groupIndicators: { [string]: Frame } = {}
local _slots: { PocketSlot } = {}

local _firstRevealedDefId: number? = nil
local _firstRevealedUid: string? = nil
local _firstCardPending = false
-- 2.03-preview: "Ver no álbum" focus (any reveal): lands on the page of the revealed card and rings it.
local _focusDefId: number? = nil
local _focusUid: string? = nil
local _focusPending = false
local _focusActiveDefId: number? = nil
local _focusRings: { Frame } = {}
local _selectedGroup = "ALL"
local _page = 1
local _totalPages = 1
local _isCompactLayout = false

-- Photobook de Eras state (page 1 = cover; page N = _eraPages[N - 1])
local _eraPages: { EraPage } = {}
local _insertBand: InsertBand? = nil
local _eraFrame: Frame? = nil
local _cover: CoverView? = nil
local _coverChoice: string? = nil -- explicit session choice; nil = most advanced unlocked cover
local _coverThemeIds: { string } = { "default" }
local _coverBiasUids: { [number]: string } = {}
local _coverRowKeys: { [number]: string } = {}

local function getIntentName(key: string): string
	local val = (Remotes.IntentTypes :: any)[key]
	return if type(val) == "string" then val else key
end

local function isGroupComplete(allCards: { CardDefinition }, unlockedMap: { [string]: boolean }, groupName: string): boolean
	local groupTotal = 0
	local groupUnlocked = 0
	for _, card in allCards do
		if card.group == groupName then
			local isUnlocked = unlockedMap[tostring(card.defId)] == true
			if card.status == "ACTIVE" or isUnlocked then
				groupTotal += 1
				if isUnlocked then
					groupUnlocked += 1
				end
			end
		end
	end
	return groupTotal > 0 and groupUnlocked >= groupTotal
end

local function countGroupProgress(allCards: { CardDefinition }, unlockedMap: { [string]: boolean }, groupName: string): (number, number)
	local total = 0
	local unlocked = 0
	for _, card in allCards do
		if card.group == groupName then
			total += 1
			if unlockedMap[tostring(card.defId)] == true then
				unlocked += 1
			end
		end
	end
	return unlocked, total
end

local function findNextClaimableMilestone(
	allCards: { CardDefinition },
	unlockedMap: { [string]: boolean },
	totalUnlocked: number,
	claimedMap: { [string]: boolean }
): (BinderMilestoneDefinition?, number?)
	-- 1) Prioritize 100% completion of the currently selected group
	if _selectedGroup ~= "ALL" then
		local grpM = ProgressionConfig.getGroupMilestone(_selectedGroup)
		if grpM and claimedMap[grpM.id] ~= true and isGroupComplete(allCards, unlockedMap, _selectedGroup) then
			return grpM, nil
		end
	end

	-- 2) Check overall Binder milestones (10, 25, 50, 100, 200, 295)
	local nextTotalTarget: number? = nil
	for _, m in ProgressionConfig.BINDER_MILESTONES do
		if m.kind == "total" and claimedMap[m.id] ~= true then
			if totalUnlocked >= m.target then
				return m, nil
			elseif nextTotalTarget == nil or m.target < nextTotalTarget then
				nextTotalTarget = m.target
			end
		end
	end

	-- 3) Also surface any completed group milestone when viewing Todos
	for _, m in ProgressionConfig.BINDER_MILESTONES do
		if m.kind == "group" and m.group ~= nil and claimedMap[m.id] ~= true then
			if isGroupComplete(allCards, unlockedMap, m.group) then
				return m, nil
			end
		end
	end

	return nil, nextTotalTarget
end

local function onBrokenAsset(defId: number, assetId: string): ()
	if _state and _state.recordBrokenAsset(defId, assetId) and _net then
		_net.sendIntent(Remotes.IntentTypes.ReportBrokenAsset, { defId = defId, assetId = assetId })
	end
end

local function cardPriorityScore(card: CardInstance, equippedSet: { [string]: boolean }): number
	local score = 0
	if card.uid == _firstRevealedUid then
		score += 10000
	end
	if _focusUid ~= nil and card.uid == _focusUid then
		score += 20000 -- the album shows the exact copy that was just revealed
	end
	if card.mutationId == "Holo" then
		score += 500
	elseif card.mutationId ~= "None" then
		score += 300
	end
	if equippedSet[card.uid] then
		score += 100
	end
	if card.lockState == "locked" then
		score += 20
	end
	return score
end

local function buildOwnedLookup(snap: any): ({ [number]: CardInstance }, { [string]: boolean })
	local equippedSet: { [string]: boolean } = {}
	if snap and type(snap.equippedSlots) == "table" then
		for _, uid in snap.equippedSlots do
			if type(uid) == "string" then
				equippedSet[uid] = true
			end
		end
	end

	local bestByDef: { [number]: CardInstance } = {}
	local bestScore: { [number]: number } = {}
	if snap and type(snap.cards) == "table" then
		for _, card in snap.cards do
			if type(card) == "table" and type(card.defId) == "number" then
				local sc = cardPriorityScore(card, equippedSet)
				local prev = bestByDef[card.defId]
				local prevSc = bestScore[card.defId] or -1
				if prev == nil or sc > prevSc or (sc == prevSc and tostring(card.uid) < tostring(prev.uid)) then
					bestByDef[card.defId] = card
					bestScore[card.defId] = sc
				end
			end
		end
	end
	return bestByDef, equippedSet
end

local function createCardBack(portraitMat: Frame): CardBackVisual
	local back = Instance.new("Frame")
	back.Name = "AlbumCardBack"
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = Color3.new(1, 1, 1)
	back.BorderSizePixel = 0
	back.ZIndex = 5
	back.Visible = false
	back.Parent = portraitMat

	local grad = Instance.new("UIGradient")
	grad.Rotation = 140
	grad.Color = ColorSequence.new(PALETTE.backTop, PALETTE.backBottom)
	grad.Parent = back

	-- Fine inset foil hairline frame (like the printed reverse of a K-pop photocard)
	local innerFrame = Instance.new("Frame")
	innerFrame.Name = "BackHairline"
	innerFrame.AnchorPoint = Vector2.new(0.5, 0.5)
	innerFrame.Position = UDim2.fromScale(0.5, 0.5)
	innerFrame.Size = UDim2.new(1, -12, 1, -12)
	innerFrame.BackgroundTransparency = 1
	innerFrame.BorderSizePixel = 0
	innerFrame.ZIndex = 5
	innerFrame.Parent = back
	UIHelpers.addCorner(innerFrame, 4)
	UIHelpers.addStroke(innerFrame, PALETTE.backLine, 1, 0.66)

	-- Editorial micro-header inside the card reverse
	local editionLabel = Instance.new("TextLabel")
	editionLabel.Name = "BackEdition"
	editionLabel.AnchorPoint = Vector2.new(0.5, 0)
	editionLabel.Position = UDim2.new(0.5, 0, 0, 10)
	editionLabel.Size = UDim2.new(1, -18, 0, 12)
	editionLabel.BackgroundTransparency = 1
	editionLabel.Font = UIHelpers.getFont("mono")
	editionLabel.TextSize = 8
	editionLabel.TextColor3 = PALETTE.backText
	editionLabel.TextTransparency = 0.24
	editionLabel.TextXAlignment = Enum.TextXAlignment.Center
	editionLabel.Text = "PHOTOBOOK"
	editionLabel.ZIndex = 6
	editionLabel.Parent = back

	-- Center minimal geometric prism-star emblem (pure native UI, no missing glyphs)
	local emblem = Instance.new("Frame")
	emblem.Name = "BackEmblem"
	emblem.AnchorPoint = Vector2.new(0.5, 0.5)
	emblem.Position = UDim2.fromScale(0.5, 0.50)
	emblem.Size = UDim2.fromOffset(38, 38)
	emblem.BackgroundTransparency = 1
	emblem.ZIndex = 6
	emblem.Parent = back

	local outerDiamond = Instance.new("Frame")
	outerDiamond.Name = "OuterDiamond"
	outerDiamond.AnchorPoint = Vector2.new(0.5, 0.5)
	outerDiamond.Position = UDim2.fromScale(0.5, 0.5)
	outerDiamond.Size = UDim2.fromOffset(24, 24)
	outerDiamond.Rotation = 45
	outerDiamond.BackgroundTransparency = 1
	outerDiamond.BorderSizePixel = 0
	outerDiamond.ZIndex = 6
	outerDiamond.Parent = emblem
	UIHelpers.addStroke(outerDiamond, PALETTE.backLine, 1.1, 0.36)

	local hAxis = Instance.new("Frame")
	hAxis.Name = "StarAxisH"
	hAxis.AnchorPoint = Vector2.new(0.5, 0.5)
	hAxis.Position = UDim2.fromScale(0.5, 0.5)
	hAxis.Size = UDim2.fromOffset(36, 1)
	hAxis.BackgroundColor3 = PALETTE.backLine
	hAxis.BackgroundTransparency = 0.52
	hAxis.BorderSizePixel = 0
	hAxis.ZIndex = 6
	hAxis.Parent = emblem

	local vAxis = Instance.new("Frame")
	vAxis.Name = "StarAxisV"
	vAxis.AnchorPoint = Vector2.new(0.5, 0.5)
	vAxis.Position = UDim2.fromScale(0.5, 0.5)
	vAxis.Size = UDim2.fromOffset(1, 36)
	vAxis.BackgroundColor3 = PALETTE.backLine
	vAxis.BackgroundTransparency = 0.52
	vAxis.BorderSizePixel = 0
	vAxis.ZIndex = 6
	vAxis.Parent = emblem

	local coreDiamond = Instance.new("Frame")
	coreDiamond.Name = "CoreDiamond"
	coreDiamond.AnchorPoint = Vector2.new(0.5, 0.5)
	coreDiamond.Position = UDim2.fromScale(0.5, 0.5)
	coreDiamond.Size = UDim2.fromOffset(7, 7)
	coreDiamond.Rotation = 45
	coreDiamond.BackgroundColor3 = PALETTE.accentRoseSoft
	coreDiamond.BackgroundTransparency = 0.52
	coreDiamond.BorderSizePixel = 0
	coreDiamond.ZIndex = 6
	coreDiamond.Parent = emblem

	-- Subtle catalog number on the card back bottom
	local codeLabel = Instance.new("TextLabel")
	codeLabel.Name = "BackCatalogCode"
	codeLabel.AnchorPoint = Vector2.new(0.5, 1)
	codeLabel.Position = UDim2.new(0.5, 0, 1, -10)
	codeLabel.Size = UDim2.new(1, -18, 0, 12)
	codeLabel.BackgroundTransparency = 1
	codeLabel.Font = UIHelpers.getFont("mono")
	codeLabel.TextSize = 9
	codeLabel.TextColor3 = PALETTE.backText
	codeLabel.TextTransparency = 0.22
	codeLabel.TextXAlignment = Enum.TextXAlignment.Center
	codeLabel.Text = "#01"
	codeLabel.ZIndex = 6
	codeLabel.Parent = back

	return {
		root = back,
		codeLabel = codeLabel,
		editionLabel = editionLabel,
	}
end

local function clearPool(): ()
	for i = 1, #_slots do
		local s = _slots[i]
		s.boundUid = nil
		s.isUnlocked = false
		s.isHolo = false
		s.isAngelical = false
		s.isFirst = false
		s.cardBack.root.Visible = false
		s.firstTag.Visible = false
		if s.widget.clickButton then
			s.widget.clickButton.Active = false
			s.widget.clickButton.Selectable = false
		end
		CardRenderer.clearWidget(s.widget)
	end
end

local function applyAlbumCardStyle(
	slot: PocketSlot,
	def: CardDefinition,
	isUnlocked: boolean,
	isHolo: boolean,
	isAngelical: boolean,
	isFirst: boolean
): ()
	local widget = slot.widget
	local rarity = RaritiesConfig.get(def.rarity)
	local rarityColor = if rarity then UIHelpers.rgbToColor3(rarity.color) else PALETTE.pocketBorder

	-- First-revealed indicator stays strictly outside the photo (in bottomMetaRow + non-clashing edge)
	slot.firstTag.Visible = isFirst and isUnlocked

	if not isUnlocked then
		-- Undiscovered card: quiet matte plum reverse inside flush pocket (zero heavy double borders)
		slot.cardBack.root.Visible = true
		slot.cardBack.codeLabel.Text = if def.era ~= "" then def.era else string.format("#%02d", def.defId)
		widget.fallbackFrame.Visible = false
		widget.monogramLabel.Visible = false

		widget.root.BackgroundColor3 = PALETTE.backFooter
		widget.footer.BackgroundColor3 = PALETTE.backFooter
		widget.footer.Size = UDim2.fromScale(1, 0.275)
		widget.portraitMat.Position = UDim2.fromScale(0.036, 0.028)
		widget.portraitMat.Size = UDim2.fromScale(0.928, 0.692)
		widget.portraitMat.BackgroundColor3 = PALETTE.backBottom
		widget.portraitMatStroke.Transparency = 1 -- eliminate nested box around card back

		widget.borderStroke.Color = PALETTE.pocketBorder
		widget.borderStroke.Thickness = 1.0
		widget.borderStroke.Transparency = 0.56
		widget.footerRule.BackgroundColor3 = PALETTE.pocketBorder
		widget.footerRule.BackgroundTransparency = 0.72

		widget.groupLabel.TextColor3 = PALETTE.inkMuted
		widget.titleLabel.TextColor3 = PALETTE.backText
		widget.raritySealFrame.BackgroundColor3 = Color3.fromRGB(26, 21, 36)
		widget.rarityAccentBar.BackgroundColor3 = rarityColor:Lerp(PALETTE.pocketBorder, 0.35)
		widget.raritySealStroke.Color = PALETTE.pocketBorder
		widget.raritySealStroke.Transparency = 0.55
		widget.rarityBadge.TextColor3 = PALETTE.inkSecondary
		return
	end

	-- Unlocked card: hide card reverse, restore normal monogram visibility for fallback safety
	slot.cardBack.root.Visible = false
	widget.monogramLabel.Visible = true
	widget.footer.Size = UDim2.fromScale(1, 0.275)

	if isAngelical then
		-- Angelical keeps CardRenderer's ivory/gold editorial finish (seal above the photo, untinted full
		-- portrait, rarity seal beside the member name); the album only matches the Holo pocket geometry.
		widget.portraitMat.Position = UDim2.fromScale(0.044, 0.106)
		widget.portraitMat.Size = UDim2.fromScale(0.912, 0.610)
		widget.borderStroke.Thickness = 1.6
		widget.borderStroke.Transparency = 0
		return
	end

	widget.groupLabel.TextColor3 = PALETTE.inkSecondary
	widget.titleLabel.TextColor3 = PALETTE.inkPrimary

	if isHolo then
		-- Preserve Pilot A001 Holo faithfully: HOLO strictly above photo, graphite band, prismatic blade,
		-- full portrait intact, rarity seal beside member name.
		widget.portraitMat.Position = UDim2.fromScale(0.044, 0.106)
		widget.portraitMat.Size = UDim2.fromScale(0.912, 0.610)
		widget.borderStroke.Thickness = 1.6
		widget.borderStroke.Transparency = 0.08
	else
		-- Photo-dominant standard collection pocket: reduce nested frames, maximize portrait area
		widget.portraitMat.Position = UDim2.fromScale(0.034, 0.026)
		widget.portraitMat.Size = UDim2.fromScale(0.932, 0.694)
		widget.portraitMat.BackgroundColor3 = Color3.fromRGB(16, 13, 24)
		widget.portraitMatStroke.Color = PALETTE.pocketBorder
		widget.portraitMatStroke.Thickness = 1.0
		widget.portraitMatStroke.Transparency = 0.86 -- whisper-thin sleeve lip, no clunky inner box

		widget.root.BackgroundColor3 = PALETTE.pocketStock
		widget.footer.BackgroundColor3 = PALETTE.pocketFooter
		if isFirst then
			widget.borderStroke.Color = PALETTE.accentRose
			widget.borderStroke.Thickness = 1.6
			widget.borderStroke.Transparency = 0.10
		else
			widget.borderStroke.Color = rarityColor:Lerp(PALETTE.pocketBorder, 0.52)
			widget.borderStroke.Thickness = 1.2
			widget.borderStroke.Transparency = 0.24
		end
		widget.footerRule.BackgroundColor3 = rarityColor
		widget.footerRule.BackgroundTransparency = 0.52
	end
end

local function restingBorderTransparency(slot: PocketSlot): number
	if slot.isAngelical then
		return 0
	elseif slot.isHolo then
		return 0.08
	elseif slot.isFirst then
		return 0.10
	end
	return 0.24
end

local function reapplyHoloPocketPolish(): ()
	for _, slot in _slots do
		if slot.isUnlocked and slot.isHolo and slot.widget.root.Visible then
			slot.widget.borderStroke.Thickness = 1.6
			slot.widget.borderStroke.Transparency = 0.08
		end
	end
end

local function styleFilterChip(grp: string, active: boolean): ()
	local btn = _groupButtons[grp]
	local indicator = _groupIndicators[grp]
	if not btn then
		return
	end
	local stroke = btn:FindFirstChild("ButtonStateStroke") :: UIStroke?
	if active then
		btn.BackgroundColor3 = PALETTE.accentRoseSurface
		btn.BackgroundTransparency = 0.22
		btn.TextColor3 = PALETTE.inkPrimary
		if stroke then
			stroke.Color = PALETTE.accentRoseBorder
			stroke.Thickness = 1.0
			stroke.Transparency = 0.62
		end
	else
		-- Borderless editorial ghost tab: eliminates repetitive rectangular box clutter
		btn.BackgroundColor3 = PALETTE.surfaceQuiet
		btn.BackgroundTransparency = 1
		btn.TextColor3 = PALETTE.inkSecondary
		if stroke then
			stroke.Color = PALETTE.coverBorder
			stroke.Thickness = 1.0
			stroke.Transparency = 1
		end
	end
	if indicator then
		indicator.Visible = active
	end
end

local function stylePagerButton(btn: TextButton?, enabled: boolean): ()
	if not btn then
		return
	end
	local stroke = btn:FindFirstChild("ButtonStateStroke") :: UIStroke?
	btn:SetAttribute("UiDisabled", not enabled)
	btn.AutoButtonColor = enabled
	if enabled then
		btn.BackgroundColor3 = PALETTE.surfaceQuiet
		btn.BackgroundTransparency = 0.14
		btn.TextColor3 = PALETTE.inkPrimary
		if stroke then
			stroke.Color = PALETTE.coverBorder
			stroke.Thickness = 1.0
			stroke.Transparency = 0.48
		end
	else
		btn.BackgroundColor3 = PALETTE.coverBottom
		btn.BackgroundTransparency = 0.72
		btn.TextColor3 = PALETTE.inkMuted
		if stroke then
			stroke.Color = PALETTE.headerDivider
			stroke.Thickness = 1.0
			stroke.Transparency = 0.88
		end
	end
end

-- Page order comes from PhotobookErasConfig (group, chapter I..IV, first card pinned inside its era, concept, defId).
local function getFilteredCatalog(): { CardDefinition }
	local out: { CardDefinition } = {}
	for _, def in AssetManifest.getAll() do
		if _selectedGroup == "ALL" or def.group == _selectedGroup then
			table.insert(out, def)
		end
	end
	return out
end

local function buildPagesForFilter(): { EraPage }
	return PhotobookErasConfig.buildEraPages(getFilteredCatalog(), PAGE_SIZE, _firstRevealedDefId)
end

-- Album page index (cover = 1) of the era page holding defId, for the current filter.
local function findPageForDef(pages: { EraPage }, defId: number): number?
	for idx, page in pages do
		for _, def in page.defs do
			if def.defId == defId then
				return idx + 1
			end
		end
	end
	return nil
end

local function findFirstPageForEra(pages: { EraPage }, key: string): number?
	for idx, page in pages do
		if page.key == key then
			return idx + 1
		end
	end
	return nil
end

local function getCoverTheme(themeId: string?): CoverTheme
	return (if themeId then COVER_THEMES[themeId] else nil) or COVER_THEMES.default
end

-- Album-only typography by cell width (shared factory untouched). Validated by catalog sweep:
-- >=160 px: seal 11 / rate 11 / group 10; 140-159 px: seal stays 9 (names keep fitting), rate 11, group 10;
-- <140 px: factory baseline (9 / 10 / 9).
local ALBUM_TYPE_LARGE_W = 160
local ALBUM_TYPE_MID_W = 140

local function applyAlbumTypography(cardWidth: number): ()
	local seal, rate, group = 9, 10, 9
	if cardWidth >= ALBUM_TYPE_LARGE_W then
		seal, rate, group = 11, 11, 10
	elseif cardWidth >= ALBUM_TYPE_MID_W then
		rate, group = 11, 10
	end
	for _, slot in _slots do
		slot.widget.rarityBadge.TextSize = seal
		slot.widget.rateLabel.TextSize = rate
		slot.widget.groupLabel.TextSize = group
	end
end

local function layoutCover(cover: CoverView, compact: boolean, ultraNarrow: boolean): ()
	local slotW = if ultraNarrow then 72 elseif compact then 78 else 100
	local slotH = math.floor(slotW / UITheme.CARD_ASPECT_RATIO + 0.5)
	for _, entry in cover.biasCards do
		entry.slot.Size = UDim2.fromOffset(slotW, slotH)
		entry.name.TextSize = if compact then 10 else 12
		entry.rarity.TextSize = if compact then 7 else 8
	end
	cover.biasRow.Size = UDim2.new(1, 0, 0, slotH)
	local rowLayout = cover.biasRow:FindFirstChildOfClass("UIListLayout")
	if rowLayout then
		rowLayout.Padding = UDim.new(0, if compact then 8 else 14)
	end
	cover.art.Size = UDim2.new(1, -6, 0, 86 + slotH + 14)
	cover.title.TextSize = if ultraNarrow then 18 elseif compact then 20 else 26
	local actionW = if compact then 0.5 else 0.36
	cover.themeBtn.Size = UDim2.new(actionW, -4, 0, 44)
	cover.editBiasBtn.Size = UDim2.new(actionW, -4, 0, 44)
	cover.themeBtn.TextSize = if ultraNarrow then 11 else 12
	cover.editBiasBtn.TextSize = if ultraNarrow then 11 else 12
end

local function updateResponsiveLayout(): ()
	local shell = _shell
	local gridFrame = _gridFrame
	local grid = _gridLayout
	local groupBar = _groupBar
	local actionStrip = _actionStrip
	local biasBtn = _biasBtn
	local milestoneBtn = _milestoneBtn
	local toolbarDivider = _toolbarDivider
	local filterRule = _filterRule
	local pager = _pager
	if not shell or not gridFrame or not grid or not groupBar or not actionStrip or not biasBtn or not milestoneBtn or not pager then
		return
	end

	local panelWidth = shell.panel.AbsoluteSize.X
	if panelWidth <= 0 then
		return
	end
	local compact = panelWidth < COMPACT_BREAKPOINT_PX
	local ultraNarrow = panelWidth < 330
	_isCompactLayout = compact

	local headerH = if compact then 62 else 56
	shell.header.Size = UDim2.new(1, 0, 0, headerH)
	shell.content.Position = UDim2.fromOffset(0, headerH)
	shell.content.Size = UDim2.new(1, 0, 1, -headerH)

	if _contentPadding then
		local side = if ultraNarrow then 8 elseif compact then 10 else 16
		local topPad = if compact then 8 else 6
		local bottomPad = if compact then 8 else 8
		_contentPadding.PaddingLeft = UDim.new(0, side)
		_contentPadding.PaddingRight = UDim.new(0, side)
		_contentPadding.PaddingTop = UDim.new(0, topPad)
		_contentPadding.PaddingBottom = UDim.new(0, bottomPad)
	end

	shell.titleLabel.TextSize = if ultraNarrow then 19 elseif compact then 21 else 24
	if _kickerLabel then
		_kickerLabel.TextSize = if ultraNarrow then 8 else 9
	end

	if compact then
		-- Narrow portrait (320px / 360px):
		-- Header holds title + integrated progress; Row 1 holds Milestone + separated Minha Bias;
		-- Row 2 holds localized Todos + Group filter rail; Grid strictly 2 columns.
		shell.panel.Size = UDim2.fromScale(0.96, 0.95)
		if _headerSep then
			_headerSep.Visible = false
		end
		if _progressCountLabel then
			_progressCountLabel.Position = UDim2.new(1, -50, 0, 9)
			_progressCountLabel.Size = UDim2.fromOffset(102, 18)
			_progressCountLabel.AnchorPoint = Vector2.new(1, 0)
			_progressCountLabel.TextXAlignment = Enum.TextXAlignment.Right
			_progressCountLabel.TextSize = if ultraNarrow then 12 else 13
		end
		if _progressPctLabel then
			_progressPctLabel.Position = UDim2.new(1, -50, 0, 28)
			_progressPctLabel.Size = UDim2.fromOffset(112, 15)
			_progressPctLabel.AnchorPoint = Vector2.new(1, 0)
			_progressPctLabel.TextXAlignment = Enum.TextXAlignment.Right
		end

		actionStrip.Visible = true
		actionStrip.Position = UDim2.fromOffset(0, 0)
		actionStrip.Size = UDim2.new(1, 0, 0, 44)

		local biasW = if ultraNarrow then 112 else 122
		milestoneBtn.Parent = actionStrip
		milestoneBtn.AnchorPoint = Vector2.new(0, 0.5)
		milestoneBtn.Position = UDim2.fromScale(0, 0.5)
		milestoneBtn.Size = UDim2.new(1, -(biasW + 8), 0, 44)
		milestoneBtn.TextSize = if ultraNarrow then 11 else 12

		biasBtn.Parent = actionStrip
		biasBtn.AnchorPoint = Vector2.new(1, 0.5)
		biasBtn.Position = UDim2.fromScale(1, 0.5)
		biasBtn.Size = UDim2.fromOffset(biasW, 44)
		biasBtn.TextSize = if ultraNarrow then 11 else 12

		if toolbarDivider then
			toolbarDivider.Visible = false
		end

		groupBar.Position = UDim2.fromOffset(0, 50)
		groupBar.Size = UDim2.new(1, 0, 0, 44)
		if filterRule then
			filterRule.Position = UDim2.fromOffset(0, 95)
			filterRule.Visible = true
		end

		gridFrame.Position = UDim2.fromOffset(0, 102)
		gridFrame.Size = UDim2.new(1, 0, 1, -152)
		-- The insert band scrolls with the pockets (no fixed height lost); the cover takes the same area.
		if _insertBand then
			_insertBand.root.Size = UDim2.new(1, 0, 0, 38)
		end
		if _eraFrame then
			_eraFrame.Position = UDim2.fromOffset(-3, 99)
			_eraFrame.Size = UDim2.new(1, 6, 1, -146)
		end
		if _cover then
			_cover.root.Position = UDim2.fromOffset(0, 102)
			_cover.root.Size = UDim2.new(1, 0, 1, -152)
		end

		local pageBtnW = if ultraNarrow then 88 else 96
		if _prevBtn then
			_prevBtn.Size = UDim2.fromOffset(pageBtnW, 44)
		end
		if _nextBtn then
			_nextBtn.Size = UDim2.fromOffset(pageBtnW, 44)
		end
		if _pageLabel then
			_pageLabel.Position = UDim2.fromOffset(pageBtnW + 4, 0)
			_pageLabel.Size = UDim2.new(1, -(pageBtnW * 2 + 8), 1, 0)
		end
	else
		-- Desktop / Wide (>= 560px):
		-- Header integrates Title + Progress + Milestone + Close;
		-- Single slim toolbar row pairs Filter Rail (left) | Hairline | Minha Bias (pinned right).
		shell.panel.Size = UDim2.fromScale(0.94, 0.94)
		if _headerSep then
			_headerSep.Visible = true
		end
		if _progressCountLabel then
			_progressCountLabel.Position = UDim2.fromOffset(162, 8)
			_progressCountLabel.Size = UDim2.fromOffset(200, 18)
			_progressCountLabel.AnchorPoint = Vector2.new(0, 0)
			_progressCountLabel.TextXAlignment = Enum.TextXAlignment.Left
			_progressCountLabel.TextSize = 13
		end
		if _progressPctLabel then
			_progressPctLabel.Position = UDim2.fromOffset(162, 26)
			_progressPctLabel.Size = UDim2.fromOffset(220, 16)
			_progressPctLabel.AnchorPoint = Vector2.new(0, 0)
			_progressPctLabel.TextXAlignment = Enum.TextXAlignment.Left
		end

		actionStrip.Visible = false
		milestoneBtn.Parent = shell.header
		milestoneBtn.AnchorPoint = Vector2.new(1, 0.5)
		milestoneBtn.Position = UDim2.new(1, -54, 0.5, -2)
		milestoneBtn.Size = UDim2.fromOffset(162, 44)
		milestoneBtn.TextSize = 12

		local biasW = 132
		groupBar.Position = UDim2.fromOffset(0, 0)
		groupBar.Size = UDim2.new(1, -(biasW + 18), 0, 44)

		if toolbarDivider then
			toolbarDivider.Visible = true
			toolbarDivider.Position = UDim2.new(1, -(biasW + 9), 0, 10)
		end

		biasBtn.Parent = shell.content
		biasBtn.AnchorPoint = Vector2.new(1, 0)
		biasBtn.Position = UDim2.fromScale(1, 0)
		biasBtn.Size = UDim2.fromOffset(biasW, 44)
		biasBtn.TextSize = 12

		if filterRule then
			filterRule.Position = UDim2.fromOffset(0, 45)
			filterRule.Visible = true
		end

		gridFrame.Position = UDim2.fromOffset(0, 48)
		gridFrame.Size = UDim2.new(1, 0, 1, -94)
		if _insertBand then
			_insertBand.root.Size = UDim2.new(1, 0, 0, 40)
		end
		if _eraFrame then
			_eraFrame.Position = UDim2.fromOffset(-3, 46)
			_eraFrame.Size = UDim2.new(1, 6, 1, -89)
		end
		if _cover then
			_cover.root.Position = UDim2.fromOffset(0, 48)
			_cover.root.Size = UDim2.new(1, 0, 1, -94)
		end

		if _prevBtn then
			_prevBtn.Size = UDim2.fromOffset(108, 44)
		end
		if _nextBtn then
			_nextBtn.Size = UDim2.fromOffset(108, 44)
		end
		if _pageLabel then
			_pageLabel.Position = UDim2.fromOffset(114, 0)
			_pageLabel.Size = UDim2.new(1, -228, 1, 0)
		end
	end

	-- Card grid metrics: strictly 2 columns in narrow portrait; generous 4-5 columns on desktop
	-- (on compact-height Studio viewports ~445px, size row 1 to sit 100% unclipped without shrinking below 124px).
	local gridWidth = math.max(120, gridFrame.AbsoluteSize.X - 8)
	local gap = if ultraNarrow then 8 elseif compact then 10 else 12
	local columns: number
	local cardWidth: number
	if compact then
		columns = 2
		cardWidth = math.clamp(math.floor((gridWidth - gap) / 2), 124, 176)
	else
		columns = if gridWidth >= 820 then 5 elseif gridWidth >= 600 then 4 else 3
		local maxFit = math.floor((gridWidth - (columns - 1) * gap) / columns)
		-- Row 1 sits below the scrolling era insert band (40 px + 8 px list gap).
		local visibleH = gridFrame.AbsoluteSize.Y - 48
		local comfortW = if visibleH > 160 and visibleH < 258
			then math.clamp(math.floor((visibleH - 12) * UITheme.CARD_ASPECT_RATIO), 124, 168)
			else 172
		cardWidth = math.clamp(math.min(maxFit, comfortW), 124, 176)
	end
	grid.CellPadding = UDim2.fromOffset(gap, gap)
	grid.CellSize = UDim2.fromOffset(cardWidth, math.floor(cardWidth / UITheme.CARD_ASPECT_RATIO))
	applyAlbumTypography(cardWidth)

	if _cover then
		layoutCover(_cover, compact, ultraNarrow)
	end
end

local function focusFirstControl(): ()
	task.spawn(function()
		RunService.PreRender:Wait()
		local shell = _shell
		if not shell or not shell.gui.Enabled or not usesDirectionalFocus() then
			return
		end
		local activeFilter = _groupButtons[_selectedGroup]
		if activeFilter and activeFilter.Visible then
			GuiService.SelectedObject = activeFilter
		elseif shell.closeButton then
			GuiService.SelectedObject = shell.closeButton
		end
	end)
end

-- Releases cover textures (same hygiene as the pocket pool: explicit .Image = "").
local function clearCoverWidgets(): ()
	local cover = _cover
	table.clear(_coverBiasUids)
	if not cover then
		return
	end
	for _, entry in cover.biasCards do
		entry.photo.Image = ""
		entry.card.Visible = false
		entry.card.Selectable = false
		entry.placeholder.Visible = true
	end
end

local function openMinhaBias(): ()
	CardDetailDrawer.close()
	if _shell then
		_shell.gui.Enabled = false
	end
	clearPool()
	clearCoverWidgets()
	MinhaBias.open()
end

local function setCoverMode(onCover: boolean): ()
	if _cover then
		_cover.root.Visible = onCover
	end
	if _insertBand then
		_insertBand.root.Visible = not onCover
	end
	if _gridFrame then
		_gridFrame.Visible = not onCover
	end
	if _eraFrame and onCover then
		_eraFrame.Visible = false
	end
end

local function styleInsertBand(page: EraPage, prog: EraProgress?): ()
	local band = _insertBand
	if not band then
		return
	end
	local owned = if prog then prog.owned else 0
	local total = if prog then prog.total else 0
	local complete = prog ~= nil and prog.complete
	local code = PhotobookErasConfig.catalogCode(page.group, page.chapter)

	band.numeral.Text = page.chapter.numeral
	band.title.Text = page.chapter.title
	band.count.Text = string.format("%d/%d", owned, total)
	band.code.Text = if page.parts > 1 then string.format("%s · %d/%d", code, page.part, page.parts) else code
	if complete then
		band.kicker.Text = if _isCompactLayout then "ERA COMPLETA" else "ERA COMPLETA · MOLDURA DOURADA"
		band.kicker.TextColor3 = PALETTE.goldSoft
		band.numeral.TextColor3 = PALETTE.goldSoft
		band.count.TextColor3 = PALETTE.goldSoft
		band.root.BackgroundColor3 = PALETTE.goldSurface
		band.stroke.Color = PALETTE.gold
		band.stroke.Transparency = 0.12
		band.rule.BackgroundColor3 = PALETTE.gold
	else
		band.kicker.Text = "ENCARTE · " .. string.upper(page.group)
		band.kicker.TextColor3 = PALETTE.accentRoseSoft
		band.numeral.TextColor3 = PALETTE.inkPrimary
		band.count.TextColor3 = PALETTE.inkPrimary
		band.root.BackgroundColor3 = PALETTE.surfaceQuiet
		band.stroke.Color = PALETTE.coverBorder
		band.stroke.Transparency = 0.5
		band.rule.BackgroundColor3 = PALETTE.accentRose
	end
	if _eraFrame then
		_eraFrame.Visible = complete
	end
end

local function styleCoverBias(entry: CoverBiasCard, card: CardInstance?, def: CardDefinition?): ()
	if not card or not def then
		entry.photo.Image = ""
		entry.card.Visible = false
		entry.card.Selectable = false
		entry.placeholder.Visible = true
		return
	end
	entry.card.Visible = true
	entry.card.Selectable = true
	entry.placeholder.Visible = false
	entry.photo.Image = if AssetManifest.isPlaceholderAsset(def.imageAssetId) then "" else def.imageAssetId
	entry.name.Text = def.memberName
	entry.rarity.Text = CardRenderer.getRaritySealLabel(def.rarity)

	local rarity = RaritiesConfig.get(def.rarity)
	local rarityColor = if rarity then UIHelpers.rgbToColor3(rarity.color) else PALETTE.pocketBorder
	local finish = CardRenderer.getFinishId(card.mutationId)
	entry.prism.Enabled = finish == "holo"
	entry.finishTag.Visible = finish ~= "base"
	if finish == "angelical" then
		entry.card.BackgroundColor3 = COVER_PRINT.angelMat
		entry.photo.BackgroundColor3 = COVER_PRINT.angelPhotoMat
		entry.stroke.Color = COVER_PRINT.angelGold
		entry.stroke.Thickness = 1.4
		entry.name.TextColor3 = COVER_PRINT.angelInk
		entry.rarity.TextColor3 = COVER_PRINT.angelSealInk
		entry.finishTag.Text = "ANGELICAL"
		entry.finishTag.BackgroundColor3 = Color3.fromRGB(252, 249, 241)
		entry.finishTag.TextColor3 = COVER_PRINT.angelSealInk
	elseif finish == "holo" then
		entry.card.BackgroundColor3 = COVER_PRINT.holoMat
		entry.photo.BackgroundColor3 = COVER_PRINT.photoMat
		entry.stroke.Color = Color3.new(1, 1, 1) -- tinted by the thin prismatic gradient
		entry.stroke.Thickness = 1.4
		entry.name.TextColor3 = PALETTE.inkPrimary
		entry.rarity.TextColor3 = rarityColor:Lerp(Color3.new(1, 1, 1), 0.35)
		entry.finishTag.Text = "HOLO"
		entry.finishTag.BackgroundColor3 = Color3.fromRGB(22, 25, 33)
		entry.finishTag.TextColor3 = Color3.fromRGB(242, 246, 252)
	else
		entry.card.BackgroundColor3 = COVER_PRINT.baseMat
		entry.photo.BackgroundColor3 = COVER_PRINT.photoMat
		entry.stroke.Color = rarityColor:Lerp(PALETTE.pocketBorder, 0.4)
		entry.stroke.Thickness = 1.2
		entry.name.TextColor3 = PALETTE.inkPrimary
		entry.rarity.TextColor3 = rarityColor:Lerp(Color3.new(1, 1, 1), 0.35)
		entry.finishTag.Text = string.upper(CardRenderer.getFinishLabel(card.mutationId))
		entry.finishTag.BackgroundColor3 = Color3.fromRGB(20, 23, 35)
		entry.finishTag.TextColor3 = PALETTE.inkPrimary
	end
end

local function ensureCoverRow(cover: CoverView, index: number): CoverRow
	local existing = cover.rows[index]
	if existing then
		return existing
	end
	local button = UIHelpers.createButton({
		parent = cover.root,
		name = "EraIndexRow",
		text = "",
		size = UDim2.new(1, -6, 0, 50),
		bgColor = PALETTE.surfaceQuiet,
		textColor = PALETTE.inkPrimary,
		radius = 8,
		borderColor = PALETTE.coverBorder,
		borderTransparency = 0.6,
		layoutOrder = 20 + index,
		onClick = function()
			local key = _coverRowKeys[index]
			local target = if key then findFirstPageForEra(_eraPages, key) else nil
			if target then
				BinderView.setPage(target)
			end
		end,
	})
	button.BackgroundTransparency = 0.2

	local numeral = UIHelpers.createLabel(button, "I", UDim2.new(0, 30, 1, 0), 18, "display", PALETTE.inkPrimary)
	numeral.Name = "EraNumeral"
	numeral.Font = Enum.Font.Bodoni
	numeral.Position = UDim2.fromOffset(8, 0)
	numeral.TextXAlignment = Enum.TextXAlignment.Center

	local title = UIHelpers.createLabel(button, "", UDim2.new(1, -136, 0, 16), 13, "heading", PALETTE.inkPrimary)
	title.Name = "EraTitle"
	title.Position = UDim2.fromOffset(46, 8)

	local sub = UIHelpers.createLabel(button, "", UDim2.new(1, -136, 0, 12), 9, "mono", PALETTE.inkMuted)
	sub.Name = "EraGroupCode"
	sub.Position = UDim2.fromOffset(46, 26)

	local count = UIHelpers.createLabel(button, "0/0", UDim2.fromOffset(76, 16), 13, "display", PALETTE.inkPrimary)
	count.Name = "EraCount"
	count.AnchorPoint = Vector2.new(1, 0)
	count.Position = UDim2.new(1, -10, 0, 8)
	count.TextXAlignment = Enum.TextXAlignment.Right

	local status = UIHelpers.createLabel(button, "COMPLETA", UDim2.fromOffset(76, 12), 8, "mono", PALETTE.goldSoft)
	status.Name = "EraStatus"
	status.AnchorPoint = Vector2.new(1, 0)
	status.Position = UDim2.new(1, -10, 0, 27)
	status.TextXAlignment = Enum.TextXAlignment.Right

	local track = Instance.new("Frame")
	track.Name = "EraProgressTrack"
	track.AnchorPoint = Vector2.new(0, 1)
	track.Position = UDim2.new(0, 46, 1, -6)
	track.Size = UDim2.new(1, -56, 0, 2)
	track.BackgroundColor3 = PALETTE.progressTrack
	track.BorderSizePixel = 0
	track.Parent = button
	UIHelpers.addCorner(track, 1)

	local fill = Instance.new("Frame")
	fill.Name = "EraProgressFill"
	fill.Size = UDim2.fromScale(0, 1)
	fill.BackgroundColor3 = PALETTE.accentRose
	fill.BorderSizePixel = 0
	fill.Parent = track
	UIHelpers.addCorner(fill, 1)

	local row: CoverRow = {
		button = button,
		numeral = numeral,
		title = title,
		sub = sub,
		count = count,
		status = status,
		fill = fill,
		stroke = button:FindFirstChild("ButtonStateStroke") :: UIStroke?,
	}
	cover.rows[index] = row
	return row
end

local function renderCover(
	progressOrdered: { EraProgress },
	unlockedCovers: { EraChapter },
	cards: { [string]: any },
	equippedSet: { [string]: boolean }
): ()
	local cover = _cover
	if not cover then
		return
	end

	-- Session-only cosmetic theme: default + covers unlocked by completed eras (any group).
	table.clear(_coverThemeIds)
	table.insert(_coverThemeIds, "default")
	for _, chapter in unlockedCovers do
		table.insert(_coverThemeIds, chapter.id)
	end
	local choice = _coverChoice
	local themeId = if choice and table.find(_coverThemeIds, choice) then choice else _coverThemeIds[#_coverThemeIds]
	local theme = getCoverTheme(themeId)
	cover.artGradient.Color = ColorSequence.new(theme.top, theme.bottom)
	cover.artStroke.Color = theme.stroke
	cover.artRule.Color = theme.accent
	cover.kicker.TextColor3 = theme.accent
	cover.themeSeal.Text = string.upper(theme.label)
	cover.themeSeal.TextColor3 = theme.accent
	cover.themeSealStroke.Color = theme.stroke

	local unlockedCount = #_coverThemeIds - 1
	if unlockedCount > 0 then
		cover.themeBtn:SetAttribute("UiDisabled", false)
		cover.themeBtn.AutoButtonColor = true
		cover.themeBtn.Text = string.format("Trocar capa · %d/%d", table.find(_coverThemeIds, themeId) or 1, #_coverThemeIds)
		cover.themeBtn.TextColor3 = PALETTE.goldSoft
	else
		cover.themeBtn:SetAttribute("UiDisabled", true)
		cover.themeBtn.AutoButtonColor = false
		cover.themeBtn.Text = "Capas: complete uma era"
		cover.themeBtn.TextColor3 = PALETTE.inkMuted
	end

	-- Era index ("Sumário") for the current filter.
	local shown = 0
	local completed = 0
	for _, entry in progressOrdered do
		if _selectedGroup == "ALL" or entry.group == _selectedGroup then
			shown += 1
			if entry.complete then
				completed += 1
			end
			local row = ensureCoverRow(cover, shown)
			_coverRowKeys[shown] = entry.key
			row.button.Visible = true
			row.numeral.Text = entry.chapter.numeral
			row.title.Text = entry.chapter.title
			row.sub.Text = string.format("%s · %s", entry.group, PhotobookErasConfig.catalogCode(entry.group, entry.chapter))
			row.count.Text = string.format("%d/%d", entry.owned, entry.total)
			row.status.Visible = entry.complete
			row.fill.Size = UDim2.fromScale(if entry.total > 0 then math.clamp(entry.owned / entry.total, 0, 1) else 0, 1)
			row.fill.BackgroundColor3 = if entry.complete then PALETTE.gold else PALETTE.accentRose
			row.numeral.TextColor3 = if entry.complete then PALETTE.goldSoft else PALETTE.inkPrimary
			row.button.BackgroundColor3 = if entry.complete then PALETTE.goldSurface else PALETTE.surfaceQuiet
			if row.stroke then
				row.stroke.Color = if entry.complete then PALETTE.gold else PALETTE.coverBorder
				row.stroke.Transparency = if entry.complete then 0.25 else 0.6
			end
		end
	end
	for i = shown + 1, #cover.rows do
		cover.rows[i].button.Visible = false
		_coverRowKeys[i] = nil
	end

	cover.title.Text = if _selectedGroup == "ALL" then "TODOS OS GRUPOS" else _selectedGroup
	cover.sub.Text = string.format(
		"%d %s  ·  %d %s",
		shown,
		if shown == 1 then "era" else "eras",
		completed,
		if completed == 1 then "completa" else "completas"
	)

	-- Up to 3 Minha Bias on the cover (read-only view of the session favourites).
	local uids = MinhaBias.getSlots()
	for i, entry in cover.biasCards do
		local uid = uids[i]
		local card = if uid then cards[uid] else nil
		local def = if type(card) == "table" and type(card.defId) == "number" then AssetManifest.getCard(card.defId) else nil
		if uid and def then
			_coverBiasUids[i] = uid
			styleCoverBias(entry, card, def)
			entry.stroke.Transparency = if equippedSet[uid] then 0 else 0.1
		else
			_coverBiasUids[i] = nil
			styleCoverBias(entry, nil, nil)
		end
	end
	cover.editBiasBtn.Text = if #uids > 0 then "Editar bias" else "Escolher bias"
end

local function cycleCoverTheme(): ()
	if #_coverThemeIds <= 1 then
		return
	end
	local current = if _coverChoice then table.find(_coverThemeIds, _coverChoice) else nil
	local idx = current or #_coverThemeIds
	_coverChoice = _coverThemeIds[(idx % #_coverThemeIds) + 1]
end

local function refresh(): ()
	MinhaBias.refresh()
	local shell = _shell
	if not shell or not shell.gui.Enabled then
		return
	end
	local snap = if _state then _state.getSnapshot() else nil
	local unlockedMap: { [string]: boolean } = if snap and type(snap.indexUnlocked) == "table" then snap.indexUnlocked else {}
	local ownedByDef, equippedSet = buildOwnedLookup(snap)

	local allCards = AssetManifest.getAll()
	local totalUnlocked = 0
	for _, def in allCards do
		if unlockedMap[tostring(def.defId)] then
			totalUnlocked += 1
		end
	end
	local pct = if #allCards > 0 then (totalUnlocked / #allCards) * 100 else 0

	if _progressCountLabel then
		_progressCountLabel.Text = string.format("%d de %d", totalUnlocked, #allCards)
	end
	if _progressPctLabel then
		if _selectedGroup == "ALL" then
			_progressPctLabel.Text = if _isCompactLayout
				then string.format("%.0f%% completo", pct)
				else string.format("%.0f%% da coleção", pct)
		else
			local grpUnlocked, grpTotal = countGroupProgress(allCards, unlockedMap, _selectedGroup)
			_progressPctLabel.Text = if _isCompactLayout
				then string.format("%s · %d/%d", _selectedGroup, grpUnlocked, grpTotal)
				else string.format("%.0f%%  ·  %s %d/%d", pct, _selectedGroup, grpUnlocked, grpTotal)
		end
	end
	if _progressFill then
		_progressFill.Size = UDim2.fromScale(math.clamp(pct / 100, 0, 1), 1)
		_progressFill.Visible = totalUnlocked > 0
	end

	local prog = if snap and type((snap :: any).progression) == "table" then (snap :: any).progression else nil
	local claimedMap: { [string]: boolean } = if prog and type(prog.claimedMilestones) == "table" then prog.claimedMilestones else {}
	local claimable, nextTarget = findNextClaimableMilestone(allCards, unlockedMap, totalUnlocked, claimedMap)
	_claimableMilestoneId = if claimable then claimable.id else nil
	if _milestoneBtn then
		if claimable then
			_milestoneBtn:SetAttribute("UiDisabled", false)
			_milestoneBtn.AutoButtonColor = true
			_milestoneBtn.Text = if _isCompactLayout then "Resgatar prêmio" else "Resgatar recompensa"
			_milestoneBtn.BackgroundColor3 = PALETTE.goldCta
			_milestoneBtn.BackgroundTransparency = 0
			_milestoneBtn.TextColor3 = PALETTE.goldInk
			if _milestoneStroke then
				_milestoneStroke.Color = Color3.fromRGB(255, 240, 196)
				_milestoneStroke.Thickness = 1.4
				_milestoneStroke.Transparency = 0.12
			end
		else
			-- Quiet borderless tonal status pill (never competes visually with Minha Bias)
			_milestoneBtn:SetAttribute("UiDisabled", true)
			_milestoneBtn.AutoButtonColor = false
			_milestoneBtn.Text = if nextTarget then string.format("Meta: %d/%d", totalUnlocked, nextTarget) else "Metas concluídas"
			_milestoneBtn.BackgroundColor3 = PALETTE.surfaceQuiet
			_milestoneBtn.BackgroundTransparency = 0.35
			_milestoneBtn.TextColor3 = PALETTE.inkPrimary
			if _milestoneStroke then
				_milestoneStroke.Color = PALETTE.coverBorder
				_milestoneStroke.Thickness = 1.0
				_milestoneStroke.Transparency = 1
			end
		end
	end

	for grp in _groupButtons do
		styleFilterChip(grp, grp == _selectedGroup)
	end

	-- Photobook de Eras: page 1 = cover ("Capa"), page N = era insert page _eraPages[N - 1].
	_eraPages = PhotobookErasConfig.buildEraPages(getFilteredCatalog(), PAGE_SIZE, _firstRevealedDefId)
	_totalPages = 1 + #_eraPages
	_page = math.clamp(_page, 1, _totalPages)
	local eraPage: EraPage? = if _page > 1 then _eraPages[_page - 1] else nil

	-- Era completion uses the same "discovered" rule as the pockets (index, owned copy or first reveal).
	local discovered: { [string]: boolean } = table.clone(unlockedMap)
	for defId in ownedByDef do
		discovered[tostring(defId)] = true
	end
	if _firstRevealedDefId then
		discovered[tostring(_firstRevealedDefId)] = true
	end
	local progressByKey, progressOrdered = PhotobookErasConfig.computeProgress(allCards, discovered)

	if _pageLabel then
		if eraPage then
			_pageLabel.Text = if _isCompactLayout
				then string.format("%d / %d", _page, _totalPages)
				else string.format("Página %d / %d  ·  %s %s", _page, _totalPages, eraPage.chapter.numeral, eraPage.group)
		else
			_pageLabel.Text = if _isCompactLayout
				then "Capa"
				else string.format("Capa  ·  %d páginas de era", #_eraPages)
		end
	end
	if _prevBtn then
		_prevBtn.Text = if _page == 2 then "‹ Capa" else "‹ Anterior"
	end
	stylePagerButton(_prevBtn, _page > 1)
	stylePagerButton(_nextBtn, _page < _totalPages)

	if not eraPage then
		-- Cover: pockets are released (textures unloaded) while the volume cover is shown.
		setCoverMode(true)
		clearPool()
		local cards: { [string]: any } = if snap and type(snap.cards) == "table" then snap.cards else {}
		renderCover(progressOrdered, PhotobookErasConfig.getUnlockedCovers(progressOrdered), cards, equippedSet)
		return
	end

	setCoverMode(false)
	clearCoverWidgets()
	styleInsertBand(eraPage, progressByKey[eraPage.key])

	for i = 1, PAGE_SIZE do
		local def = eraPage.defs[i]
		local slot = _slots[i]
		if def then
			local isFirst = def.defId == _firstRevealedDefId
			local ownedCard: CardInstance? = ownedByDef[def.defId]
			local isUnlocked = unlockedMap[tostring(def.defId)] == true or ownedCard ~= nil or isFirst
			local mutId: Types.MutationId = if ownedCard then ownedCard.mutationId else "None"
			local isHolo = isUnlocked and mutId == "Holo"
			local isAngelical = isUnlocked and CardRenderer.getFinishId(mutId) == "angelical"
			local isEquipped = ownedCard ~= nil and equippedSet[ownedCard.uid] == true

			slot.boundUid = if isUnlocked and ownedCard then ownedCard.uid else nil
			slot.isUnlocked = isUnlocked
			slot.isHolo = isHolo
			slot.isAngelical = isAngelical
			slot.isFirst = isFirst

			CardRenderer.renderCard(slot.widget, ownedCard, {
				defId = def.defId,
				mutationId = mutId,
				isEquipped = isEquipped,
				isSilhouette = not isUnlocked,
			})
			applyAlbumCardStyle(slot, def, isUnlocked, isHolo, isAngelical, isFirst)
			local isFocus = _focusActiveDefId ~= nil and def.defId == _focusActiveDefId
			if _focusRings[i] then
				_focusRings[i].Visible = isFocus
			end
			slot.frame:SetAttribute("DefId", def.defId)
			slot.frame:SetAttribute("RevealFocus", isFocus)

			if slot.widget.clickButton then
				local canInspect = slot.boundUid ~= nil
				slot.widget.clickButton.Active = canInspect
				slot.widget.clickButton.Selectable = canInspect
			end
		else
			slot.boundUid = nil
			slot.isUnlocked = false
			slot.isHolo = false
			slot.isAngelical = false
			slot.isFirst = false
			slot.cardBack.root.Visible = false
			slot.firstTag.Visible = false
			if _focusRings[i] then
				_focusRings[i].Visible = false
			end
			slot.frame:SetAttribute("DefId", nil)
			slot.frame:SetAttribute("RevealFocus", false)
			if slot.widget.clickButton then
				slot.widget.clickButton.Active = false
				slot.widget.clickButton.Selectable = false
			end
			CardRenderer.clearWidget(slot.widget)
		end
	end
end

function BinderView.init(netController: any, stateController: any): ()
	_net = netController
	_state = stateController
	_trove = Trove.new()

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local shell = UIHelpers.createModalShell(playerGui, "KpopBinderGui", "ÁLBUM", UITheme.Z_INDEX.modal, function()
		BinderView.close()
	end)
	_shell = shell
	_trove:Add(shell.gui)

	-- Keep gamepad focus safely inside the photobook modal
	shell.panel.SelectionGroup = true
	shell.panel.SelectionBehaviorUp = Enum.SelectionBehavior.Stop
	shell.panel.SelectionBehaviorDown = Enum.SelectionBehavior.Stop
	shell.panel.SelectionBehaviorLeft = Enum.SelectionBehavior.Stop
	shell.panel.SelectionBehaviorRight = Enum.SelectionBehavior.Stop

	-- Scoped photobook cover surface styling (plum-graphite with subtle vertical depth)
	shell.backdrop.BackgroundColor3 = Color3.fromRGB(10, 8, 16)
	shell.backdrop.BackgroundTransparency = 0.18
	shell.panel.BackgroundColor3 = Color3.new(1, 1, 1)
	local coverGrad = Instance.new("UIGradient")
	coverGrad.Name = "PhotobookCoverGradient"
	coverGrad.Rotation = 90
	coverGrad.Color = ColorSequence.new(PALETTE.coverTop, PALETTE.coverBottom)
	coverGrad.Parent = shell.panel

	local panelLimit = shell.panel:FindFirstChildOfClass("UISizeConstraint")
	if panelLimit then
		panelLimit.MaxSize = Vector2.new(960, 720)
	end
	local panelStroke = shell.panel:FindFirstChildOfClass("UIStroke")
	if panelStroke then
		panelStroke.Color = PALETTE.coverBorder
		panelStroke.Thickness = 1.1
		panelStroke.Transparency = 0.42
	end
	local panelCorner = shell.panel:FindFirstChildOfClass("UICorner")
	if panelCorner then
		panelCorner.CornerRadius = UDim.new(0, 14)
	end

	-- Editorial Header: kicker + expressive title + integrated progress readout + progress hairline
	local headerRule = shell.header:FindFirstChild("HeaderDivider")
	if headerRule and headerRule:IsA("Frame") then
		headerRule.BackgroundColor3 = PALETTE.headerDivider
		headerRule.BackgroundTransparency = 0.35
	end

	local headerPad = shell.header:FindFirstChildOfClass("UIPadding")
	if headerPad then
		headerPad.PaddingTop = UDim.new(0, 0)
		headerPad.PaddingBottom = UDim.new(0, 0)
		headerPad.PaddingLeft = UDim.new(0, 14)
		headerPad.PaddingRight = UDim.new(0, 10)
	end

	local kicker = UIHelpers.createLabel(
		shell.header,
		"PHOTOBOOK · K-POP",
		UDim2.fromOffset(142, 14),
		9,
		"heading",
		PALETTE.accentRoseSoft
	)
	kicker.Name = "PhotobookKicker"
	kicker.Position = UDim2.fromOffset(0, 7)
	kicker.TextTransparency = 0.14
	_kickerLabel = kicker

	shell.titleLabel.Text = "ÁLBUM"
	shell.titleLabel.Position = UDim2.fromOffset(0, 19)
	shell.titleLabel.Size = UDim2.fromOffset(130, 30)
	shell.titleLabel.TextSize = 22
	shell.titleLabel.TextColor3 = PALETTE.inkPrimary
	shell.titleLabel.TextYAlignment = Enum.TextYAlignment.Center

	local headerSep = Instance.new("Frame")
	headerSep.Name = "HeaderTitleDivider"
	headerSep.Position = UDim2.fromOffset(148, 12)
	headerSep.Size = UDim2.fromOffset(1, 28)
	headerSep.BackgroundColor3 = PALETTE.coverBorder
	headerSep.BackgroundTransparency = 0.45
	headerSep.BorderSizePixel = 0
	headerSep.Visible = false
	headerSep.Parent = shell.header
	_headerSep = headerSep

	local progCount = UIHelpers.createLabel(
		shell.header,
		string.format("0 de %d", AssetManifest.getCount()),
		UDim2.fromOffset(110, 18),
		13,
		"display",
		PALETTE.inkPrimary
	)
	progCount.Name = "HeaderProgressCount"
	_progressCountLabel = progCount

	local progPct = UIHelpers.createLabel(
		shell.header,
		"0% da coleção",
		UDim2.fromOffset(140, 15),
		11,
		"body",
		PALETTE.accentRoseSoft
	)
	progPct.Name = "HeaderProgressPct"
	_progressPctLabel = progPct

	-- Refine close button to match editorial plum surface
	shell.closeButton.BackgroundColor3 = PALETTE.surfaceQuiet
	shell.closeButton.TextColor3 = PALETTE.inkPrimary
	shell.closeButton.Position = UDim2.new(1, 0, 0.5, -2)
	local closeStroke = shell.closeButton:FindFirstChild("ButtonStateStroke") :: UIStroke?
	if closeStroke then
		closeStroke.Color = PALETTE.coverBorder
		closeStroke.Thickness = 1.0
		closeStroke.Transparency = 0.52
	end

	-- Integrated hairline progress track running across the bottom of the header
	local progressTrack = Instance.new("Frame")
	progressTrack.Name = "HeaderProgressTrack"
	progressTrack.AnchorPoint = Vector2.new(0, 1)
	progressTrack.Position = UDim2.new(0, 0, 1, -2)
	progressTrack.Size = UDim2.new(1, 0, 0, 6)
	progressTrack.BackgroundColor3 = Color3.fromRGB(86, 72, 114) -- lighter than the header so the empty rail reads on phones
	progressTrack.BorderSizePixel = 0
	progressTrack.ZIndex = 4
	progressTrack.Parent = shell.header
	UIHelpers.addCorner(progressTrack, UITheme.RADIUS.pill)

	local progressFill = Instance.new("Frame")
	progressFill.Name = "HeaderProgressFill"
	progressFill.Size = UDim2.fromScale(0, 1)
	progressFill.BackgroundColor3 = Color3.new(1, 1, 1)
	progressFill.BorderSizePixel = 0
	progressFill.ZIndex = 5
	progressFill.Parent = progressTrack
	UIHelpers.addCorner(progressFill, UITheme.RADIUS.pill)
	local progMin = Instance.new("UISizeConstraint") -- 1/295 stays a visible mark
	progMin.MinSize = Vector2.new(6, 0)
	progMin.Parent = progressFill
	local progGrad = Instance.new("UIGradient")
	progGrad.Color = ColorSequence.new(PALETTE.accentRose, PALETTE.accentRoseSoft)
	progGrad.Parent = progressFill
	_progressFill = progressFill

	_contentPadding = shell.content:FindFirstChildOfClass("UIPadding")

	-- Initialize Minha Bias sub-screen (preserving its full behavior & return-to-album flow)
	MinhaBias.init(stateController, function()
		BinderView.open(false)
	end)

	-- Narrow portrait utility strip (holds Milestone + visually separated Minha Bias)
	local actionStrip = Instance.new("Frame")
	actionStrip.Name = "CollectionActionStrip"
	actionStrip.Size = UDim2.new(1, 0, 0, 44)
	actionStrip.BackgroundTransparency = 1
	actionStrip.BorderSizePixel = 0
	actionStrip.Parent = shell.content
	_actionStrip = actionStrip

	local milestoneBtn = UIHelpers.createButton({
		parent = actionStrip,
		name = "ClaimMilestoneBtn",
		text = "Meta: 0/10",
		size = UDim2.fromOffset(156, 44),
		bgColor = PALETTE.surfaceQuiet,
		textColor = PALETTE.inkSecondary,
		textSize = UITheme.TEXT_SIZES.xs,
		radius = 10,
		onClick = function()
			if _claimableMilestoneId and _net then
				_net.sendIntent(getIntentName("ClaimBinderMilestone"), { milestoneId = _claimableMilestoneId })
			end
		end,
	})
	_milestoneStroke = milestoneBtn:FindFirstChild("ButtonStateStroke") :: UIStroke?
	_milestoneBtn = milestoneBtn

	-- Visually distinct "Minha Bias" editorial action button (never mixed with group filter chips)
	local biasBtn = UIHelpers.createButton({
		parent = actionStrip,
		name = "MinhaBiasBtn",
		text = "Minha Bias",
		size = UDim2.fromOffset(122, 44),
		bgColor = PALETTE.biasSurface,
		textColor = PALETTE.inkPrimary,
		borderColor = PALETTE.biasBorder,
		borderTransparency = 0.28,
		textSize = UITheme.TEXT_SIZES.xs,
		radius = 10,
		onClick = openMinhaBias,
	})
	UIHelpers.addPadding(biasBtn, 0, 8, 0, 22)
	-- Crisp native diamond-star emblem inside Minha Bias button (font-safe across all platforms)
	local biasGem = Instance.new("Frame")
	biasGem.Name = "BiasEmblem"
	biasGem.AnchorPoint = Vector2.new(0, 0.5)
	biasGem.Position = UDim2.new(0, -10, 0.5, 0)
	biasGem.Size = UDim2.fromOffset(7, 7)
	biasGem.Rotation = 45
	biasGem.BackgroundColor3 = PALETTE.biasGlyph
	biasGem.BorderSizePixel = 0
	biasGem.Parent = biasBtn
	_biasBtn = biasBtn

	-- Vertical hairline separator used in Desktop/Wide mode between Filter Rail and Minha Bias
	local toolbarDivider = Instance.new("Frame")
	toolbarDivider.Name = "BiasFilterDivider"
	toolbarDivider.Size = UDim2.fromOffset(1, 24)
	toolbarDivider.BackgroundColor3 = PALETTE.coverBorder
	toolbarDivider.BackgroundTransparency = 0.35
	toolbarDivider.BorderSizePixel = 0
	toolbarDivider.Visible = false
	toolbarDivider.Parent = shell.content
	_toolbarDivider = toolbarDivider

	-- Localized Filter Rail ("Todos" + groups, clean editorial tabs without heavy dark bricks)
	local groupBar = Instance.new("ScrollingFrame")
	groupBar.Name = "GroupFilterRail"
	groupBar.Position = UDim2.fromOffset(0, 50)
	groupBar.Size = UDim2.new(1, 0, 0, 44)
	groupBar.CanvasSize = UDim2.fromOffset(0, 0)
	groupBar.AutomaticCanvasSize = Enum.AutomaticSize.X
	groupBar.ScrollingDirection = Enum.ScrollingDirection.X
	groupBar.ScrollBarThickness = 2
	groupBar.ScrollBarImageColor3 = PALETTE.coverBorder
	groupBar.ScrollBarImageTransparency = 0.35
	groupBar.BackgroundTransparency = 1
	groupBar.BorderSizePixel = 0
	groupBar.Parent = shell.content
	_groupBar = groupBar

	local gLayout = Instance.new("UIListLayout")
	gLayout.FillDirection = Enum.FillDirection.Horizontal
	gLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	gLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gLayout.Padding = UDim.new(0, 4)
	gLayout.Parent = groupBar

	for idx, grp in buildGroupList() do
		local displayText = formatGroupLabel(grp)
		local btn = UIHelpers.createButton({
			parent = groupBar,
			name = "Filter_" .. grp,
			text = displayText,
			size = UDim2.fromOffset(0, 44),
			bgColor = PALETTE.surfaceQuiet,
			textColor = PALETTE.inkSecondary,
			textSize = UITheme.TEXT_SIZES.xs,
			radius = 8,
			minWidth = 44,
			minHeight = 44,
			layoutOrder = idx,
			onClick = function()
				BinderView.selectGroup(grp)
			end,
		})
		btn.AutomaticSize = Enum.AutomaticSize.X
		UIHelpers.addPadding(btn, 0, 9, 0, 9)

		local activeBar = Instance.new("Frame")
		activeBar.Name = "ActiveUnderline"
		activeBar.AnchorPoint = Vector2.new(0.5, 1)
		activeBar.Position = UDim2.new(0.5, 0, 1, -2)
		activeBar.Size = UDim2.new(0.68, 0, 0, 2)
		activeBar.BackgroundColor3 = PALETTE.accentRose
		activeBar.BorderSizePixel = 0
		activeBar.Visible = false
		activeBar.Parent = btn
		UIHelpers.addCorner(activeBar, 2)

		_groupButtons[grp] = btn
		_groupIndicators[grp] = activeBar
	end

	-- Subtle hairline rule separating filters from the photobook page grid
	local filterRule = Instance.new("Frame")
	filterRule.Name = "FilterDivider"
	filterRule.Size = UDim2.new(1, 0, 0, 1)
	filterRule.BackgroundColor3 = PALETTE.headerDivider
	filterRule.BackgroundTransparency = 0.45
	filterRule.BorderSizePixel = 0
	filterRule.Parent = shell.content
	_filterRule = filterRule

	-- Gold "moldura" around the insert band + pockets of a completed era (created first: drawn behind them)
	local eraFrame = Instance.new("Frame")
	eraFrame.Name = "EraCompleteFrame"
	eraFrame.BackgroundTransparency = 1
	eraFrame.BorderSizePixel = 0
	eraFrame.Visible = false
	eraFrame.Parent = shell.content
	UIHelpers.addCorner(eraFrame, 11)
	local molduraStroke = UIHelpers.addStroke(eraFrame, Color3.new(1, 1, 1), 1.6, 0.05)
	molduraStroke.Name = "GoldMoldura"
	local molduraGrad = Instance.new("UIGradient")
	molduraGrad.Rotation = 35
	molduraGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, PALETTE.goldSoft),
		ColorSequenceKeypoint.new(0.5, PALETTE.gold),
		ColorSequenceKeypoint.new(1, PALETTE.goldSoft),
	})
	molduraGrad.Parent = molduraStroke
	local molduraInner = Instance.new("Frame")
	molduraInner.Name = "MolduraInnerRule"
	molduraInner.Position = UDim2.fromOffset(3, 3)
	molduraInner.Size = UDim2.new(1, -6, 1, -6)
	molduraInner.BackgroundTransparency = 1
	molduraInner.BorderSizePixel = 0
	molduraInner.Parent = eraFrame
	UIHelpers.addCorner(molduraInner, 9)
	UIHelpers.addStroke(molduraInner, PALETTE.gold, 1, 0.55)
	_eraFrame = eraFrame

	-- Era insert band ("encarte"): printed header of every era page; parented as the first row of the
	-- scrolling page below, so short (landscape) viewports keep the same pocket area as before.
	local band = Instance.new("Frame")
	band.Name = "EraInsertBand"
	band.LayoutOrder = 1
	band.Size = UDim2.new(1, 0, 0, 38)
	band.BackgroundColor3 = PALETTE.surfaceQuiet
	band.BackgroundTransparency = 0.12
	band.BorderSizePixel = 0
	band.Visible = false
	UIHelpers.addCorner(band, 8)
	local bandStroke = UIHelpers.addStroke(band, PALETTE.coverBorder, 1, 0.5)

	local bandNumeral = UIHelpers.createLabel(band, "I", UDim2.new(0, 34, 1, 0), 22, "display", PALETTE.inkPrimary)
	bandNumeral.Name = "EraNumeral"
	bandNumeral.Font = Enum.Font.Bodoni
	bandNumeral.Position = UDim2.fromOffset(4, 0)
	bandNumeral.TextXAlignment = Enum.TextXAlignment.Center

	local bandRule = Instance.new("Frame")
	bandRule.Name = "EraAccentRule"
	bandRule.AnchorPoint = Vector2.new(0, 0.5)
	bandRule.Position = UDim2.new(0, 42, 0.5, 0)
	bandRule.Size = UDim2.new(0, 1, 1, -14)
	bandRule.BackgroundColor3 = PALETTE.accentRose
	bandRule.BorderSizePixel = 0
	bandRule.Parent = band

	local bandKicker = UIHelpers.createLabel(band, "ENCARTE", UDim2.new(1, -150, 0, 12), 9, "mono", PALETTE.accentRoseSoft)
	bandKicker.Name = "EraKicker"
	bandKicker.Position = UDim2.fromOffset(50, 5)

	local bandTitle = UIHelpers.createLabel(band, "Debut", UDim2.new(1, -150, 0, 18), 14, "heading", PALETTE.inkPrimary)
	bandTitle.Name = "EraTitle"
	bandTitle.Position = UDim2.fromOffset(50, 17)

	local bandCount = UIHelpers.createLabel(band, "0/0", UDim2.fromOffset(92, 18), 15, "display", PALETTE.inkPrimary)
	bandCount.Name = "EraCount"
	bandCount.AnchorPoint = Vector2.new(1, 0)
	bandCount.Position = UDim2.new(1, -10, 0, 3)
	bandCount.TextXAlignment = Enum.TextXAlignment.Right

	local bandCode = UIHelpers.createLabel(band, "PB", UDim2.fromOffset(96, 12), 9, "mono", PALETTE.inkMuted)
	bandCode.Name = "EraCatalogCode"
	bandCode.AnchorPoint = Vector2.new(1, 1)
	bandCode.Position = UDim2.new(1, -10, 1, -5)
	bandCode.TextXAlignment = Enum.TextXAlignment.Right

	_insertBand = {
		root = band,
		stroke = bandStroke,
		numeral = bandNumeral,
		kicker = bandKicker,
		title = bandTitle,
		count = bandCount,
		code = bandCode,
		rule = bandRule,
	}

	-- Photobook cover (page 1): volume art + up to 3 Minha Bias + era index ("Sumário")
	local coverRoot = Instance.new("ScrollingFrame")
	coverRoot.Name = "PhotobookCover"
	coverRoot.BackgroundTransparency = 1
	coverRoot.BorderSizePixel = 0
	coverRoot.CanvasSize = UDim2.fromOffset(0, 0)
	coverRoot.AutomaticCanvasSize = Enum.AutomaticSize.Y
	coverRoot.ScrollingDirection = Enum.ScrollingDirection.Y
	coverRoot.ScrollBarThickness = 4
	coverRoot.ScrollBarImageColor3 = PALETTE.coverBorder
	coverRoot.ScrollBarImageTransparency = 0.25
	coverRoot.Position = UDim2.fromOffset(0, 102)
	coverRoot.Size = UDim2.new(1, 0, 1, -152)
	coverRoot.Visible = false
	coverRoot.Parent = shell.content
	UIHelpers.addPadding(coverRoot, 2, 2, 10, 2)
	local coverList = Instance.new("UIListLayout")
	coverList.SortOrder = Enum.SortOrder.LayoutOrder
	coverList.HorizontalAlignment = Enum.HorizontalAlignment.Center
	coverList.Padding = UDim.new(0, 8)
	coverList.Parent = coverRoot

	local defaultTheme = COVER_THEMES.default
	local art = Instance.new("Frame")
	art.Name = "CoverArt"
	art.LayoutOrder = 1
	art.Size = UDim2.new(1, -6, 0, 217)
	art.BackgroundColor3 = Color3.new(1, 1, 1)
	art.BorderSizePixel = 0
	art.ClipsDescendants = true
	art.Parent = coverRoot
	UIHelpers.addCorner(art, 12)
	local artGradient = Instance.new("UIGradient")
	artGradient.Rotation = 120
	artGradient.Color = ColorSequence.new(defaultTheme.top, defaultTheme.bottom)
	artGradient.Parent = art
	local artStroke = UIHelpers.addStroke(art, defaultTheme.stroke, 1.2, 0.2)

	local artRuleFrame = Instance.new("Frame")
	artRuleFrame.Name = "CoverInnerRule"
	artRuleFrame.Position = UDim2.fromOffset(6, 6)
	artRuleFrame.Size = UDim2.new(1, -12, 1, -12)
	artRuleFrame.BackgroundTransparency = 1
	artRuleFrame.BorderSizePixel = 0
	artRuleFrame.Parent = art
	UIHelpers.addCorner(artRuleFrame, 8)
	local artRule = UIHelpers.addStroke(artRuleFrame, defaultTheme.accent, 1, 0.62)

	local coverKicker = UIHelpers.createLabel(art, "PHOTOBOOK DE ERAS", UDim2.new(1, -124, 0, 12), 9, "mono", defaultTheme.accent)
	coverKicker.Name = "CoverKicker"
	coverKicker.Position = UDim2.fromOffset(16, 17)

	local coverTitle = UIHelpers.createLabel(art, "TODOS OS GRUPOS", UDim2.new(1, -32, 0, 28), 20, "display", PALETTE.inkPrimary)
	coverTitle.Name = "CoverTitle"
	coverTitle.Position = UDim2.fromOffset(16, 34)

	local coverSub = UIHelpers.createLabel(art, "", UDim2.new(1, -32, 0, 14), 11, "body", PALETTE.inkSecondary)
	coverSub.Name = "CoverSubtitle"
	coverSub.Position = UDim2.fromOffset(16, 63)

	local themeSeal = UIHelpers.createLabel(art, "CAPA PADRÃO", UDim2.fromOffset(0, 18), 8, "mono", defaultTheme.accent)
	themeSeal.Name = "CoverThemeSeal"
	themeSeal.AutomaticSize = Enum.AutomaticSize.X
	themeSeal.AnchorPoint = Vector2.new(1, 0)
	themeSeal.Position = UDim2.new(1, -14, 0, 14)
	themeSeal.TextXAlignment = Enum.TextXAlignment.Center
	themeSeal.TextTruncate = Enum.TextTruncate.None
	themeSeal.BackgroundColor3 = Color3.fromRGB(12, 9, 18)
	themeSeal.BackgroundTransparency = 0.35
	UIHelpers.addCorner(themeSeal, 4)
	UIHelpers.addPadding(themeSeal, 0, 6, 0, 6)
	local themeSealStroke = UIHelpers.addStroke(themeSeal, defaultTheme.stroke, 1, 0.35)

	local biasRow = Instance.new("Frame")
	biasRow.Name = "CoverBiasRow"
	biasRow.AnchorPoint = Vector2.new(0.5, 1)
	biasRow.Position = UDim2.new(0.5, 0, 1, -14)
	biasRow.Size = UDim2.new(1, 0, 0, 117)
	biasRow.BackgroundTransparency = 1
	biasRow.Parent = art
	local biasRowLayout = Instance.new("UIListLayout")
	biasRowLayout.FillDirection = Enum.FillDirection.Horizontal
	biasRowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	biasRowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	biasRowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	biasRowLayout.Padding = UDim.new(0, 8)
	biasRowLayout.Parent = biasRow

	local biasCards: { CoverBiasCard } = {}
	for i = 1, 3 do
		local slotFrame = Instance.new("Frame")
		slotFrame.Name = "BiasSlot_" .. i
		slotFrame.LayoutOrder = i
		slotFrame.Size = UDim2.fromOffset(78, 117)
		slotFrame.BackgroundTransparency = 1
		slotFrame.Parent = biasRow

		local printCard = Instance.new("TextButton")
		printCard.Name = "BiasPrint"
		printCard.Size = UDim2.fromScale(1, 1)
		printCard.Text = ""
		printCard.AutoButtonColor = false
		printCard.BackgroundColor3 = COVER_PRINT.baseMat
		printCard.BorderSizePixel = 0
		printCard.Visible = false
		printCard.Selectable = false
		printCard.Parent = slotFrame
		UIHelpers.addCorner(printCard, 6)
		local printStroke = UIHelpers.addStroke(printCard, PALETTE.pocketBorder, 1.2, 0.1)
		local prism = Instance.new("UIGradient")
		prism.Name = "HoloPrism"
		prism.Rotation = 35
		prism.Color = HOLO_PRISM
		prism.Enabled = false
		prism.Parent = printStroke

		local photo = Instance.new("ImageLabel")
		photo.Name = "BiasPhoto"
		photo.Position = UDim2.fromOffset(3, 10)
		photo.Size = UDim2.new(1, -6, 1, -36)
		photo.BackgroundColor3 = COVER_PRINT.photoMat
		photo.BorderSizePixel = 0
		photo.ScaleType = Enum.ScaleType.Fit
		photo.Image = ""
		photo.Parent = printCard
		UIHelpers.addCorner(photo, 3)

		local finishTag = Instance.new("TextLabel")
		finishTag.Name = "FinishSeal"
		finishTag.AnchorPoint = Vector2.new(0.5, 0)
		finishTag.Position = UDim2.fromScale(0.5, 0)
		finishTag.Size = UDim2.fromOffset(0, 10)
		finishTag.AutomaticSize = Enum.AutomaticSize.X
		finishTag.Font = Enum.Font.GothamBlack
		finishTag.TextSize = 7
		finishTag.Text = "HOLO"
		finishTag.BorderSizePixel = 0
		finishTag.ZIndex = 3
		finishTag.Visible = false
		finishTag.Parent = printCard
		UIHelpers.addCorner(finishTag, 3)
		UIHelpers.addPadding(finishTag, 0, 4, 0, 4)

		local nameLbl = UIHelpers.createLabel(printCard, "", UDim2.new(1, -8, 0, 12), 10, "heading", PALETTE.inkPrimary)
		nameLbl.Name = "BiasName"
		nameLbl.AnchorPoint = Vector2.new(0.5, 1)
		nameLbl.Position = UDim2.new(0.5, 0, 1, -12)
		nameLbl.TextXAlignment = Enum.TextXAlignment.Center

		local rarityLbl = UIHelpers.createLabel(printCard, "", UDim2.new(1, -8, 0, 9), 7, "mono", PALETTE.inkSecondary)
		rarityLbl.Name = "BiasRaritySeal"
		rarityLbl.AnchorPoint = Vector2.new(0.5, 1)
		rarityLbl.Position = UDim2.new(0.5, 0, 1, -3)
		rarityLbl.TextXAlignment = Enum.TextXAlignment.Center

		_trove:Connect(printCard.Activated, function()
			local uid = _coverBiasUids[i]
			if uid then
				CardDetailDrawer.open(uid)
			end
		end)

		local placeholder = UIHelpers.createButton({
			parent = slotFrame,
			name = "BiasPlaceholder_" .. i,
			text = string.format("+\nBias %d", i),
			size = UDim2.fromScale(1, 1),
			bgColor = Color3.fromRGB(12, 9, 18),
			textColor = PALETTE.inkSecondary,
			textSize = 11,
			radius = 6,
			borderColor = PALETTE.biasBorder,
			borderTransparency = 0.45,
			onClick = openMinhaBias,
		})
		placeholder.BackgroundTransparency = 0.4

		biasCards[i] = {
			slot = slotFrame,
			card = printCard,
			stroke = printStroke,
			prism = prism,
			photo = photo,
			finishTag = finishTag,
			name = nameLbl,
			rarity = rarityLbl,
			placeholder = placeholder,
		}
	end

	local coverActions = Instance.new("Frame")
	coverActions.Name = "CoverActions"
	coverActions.LayoutOrder = 2
	coverActions.Size = UDim2.new(1, -6, 0, 44)
	coverActions.BackgroundTransparency = 1
	coverActions.Parent = coverRoot
	local actionsLayout = Instance.new("UIListLayout")
	actionsLayout.FillDirection = Enum.FillDirection.Horizontal
	actionsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	actionsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	actionsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	actionsLayout.Padding = UDim.new(0, 8)
	actionsLayout.Parent = coverActions

	local themeBtn = UIHelpers.createButton({
		parent = coverActions,
		name = "CoverThemeBtn",
		text = "Capas: complete uma era",
		size = UDim2.new(0.5, -4, 0, 44),
		bgColor = PALETTE.surfaceQuiet,
		textColor = PALETTE.inkMuted,
		textSize = 12,
		radius = 10,
		borderColor = PALETTE.gold,
		borderTransparency = 0.55,
		layoutOrder = 1,
		onClick = function()
			cycleCoverTheme()
			refresh()
		end,
	})
	themeBtn.TextWrapped = true
	UIHelpers.addPadding(themeBtn, 0, 6, 0, 6)

	local editBiasBtn = UIHelpers.createButton({
		parent = coverActions,
		name = "CoverEditBiasBtn",
		text = "Escolher bias",
		size = UDim2.new(0.5, -4, 0, 44),
		bgColor = PALETTE.biasSurface,
		textColor = PALETTE.inkPrimary,
		textSize = 12,
		radius = 10,
		borderColor = PALETTE.biasBorder,
		borderTransparency = 0.28,
		layoutOrder = 2,
		onClick = openMinhaBias,
	})
	editBiasBtn.TextWrapped = true

	local indexLabel = UIHelpers.createLabel(coverRoot, "SUMÁRIO · ERAS", UDim2.new(1, -6, 0, 18), 10, "mono", PALETTE.accentRoseSoft)
	indexLabel.Name = "CoverIndexLabel"
	indexLabel.LayoutOrder = 10

	_cover = {
		root = coverRoot,
		art = art,
		artGradient = artGradient,
		artStroke = artStroke,
		artRule = artRule,
		kicker = coverKicker,
		title = coverTitle,
		sub = coverSub,
		themeSeal = themeSeal,
		themeSealStroke = themeSealStroke,
		biasRow = biasRow,
		biasCards = biasCards,
		themeBtn = themeBtn,
		editBiasBtn = editBiasBtn,
		rows = {},
	}

	-- Photobook page grid hosting the fixed 12-cell paginated pool
	local gridFrame = Instance.new("ScrollingFrame")
	gridFrame.Name = "AlbumGrid"
	gridFrame.BorderSizePixel = 0
	gridFrame.CanvasSize = UDim2.fromOffset(0, 0)
	gridFrame.AutomaticCanvasSize = Enum.AutomaticSize.Y
	gridFrame.ScrollingDirection = Enum.ScrollingDirection.Y
	gridFrame.ScrollBarThickness = 4
	gridFrame.ScrollBarImageColor3 = PALETTE.coverBorder
	gridFrame.ScrollBarImageTransparency = 0.25
	gridFrame.Position = UDim2.fromOffset(0, 102)
	gridFrame.Size = UDim2.new(1, 0, 1, -152)
	gridFrame.BackgroundTransparency = 1
	gridFrame.Parent = shell.content
	_gridFrame = gridFrame
	UIHelpers.addPadding(gridFrame, 4, 2, 8, 2)

	-- Page flow: era insert band (row 1) above the 12-pocket grid (row 2), both scrolling together.
	local pageFlow = Instance.new("UIListLayout")
	pageFlow.Name = "EraPageFlow"
	pageFlow.SortOrder = Enum.SortOrder.LayoutOrder
	pageFlow.HorizontalAlignment = Enum.HorizontalAlignment.Center
	pageFlow.Padding = UDim.new(0, 8)
	pageFlow.Parent = gridFrame
	band.Parent = gridFrame

	local pocketGrid = Instance.new("Frame")
	pocketGrid.Name = "PocketGrid"
	pocketGrid.LayoutOrder = 2
	pocketGrid.Size = UDim2.fromScale(1, 0)
	pocketGrid.AutomaticSize = Enum.AutomaticSize.Y
	pocketGrid.BackgroundTransparency = 1
	pocketGrid.BorderSizePixel = 0
	pocketGrid.Parent = gridFrame

	local grid = Instance.new("UIGridLayout")
	grid.CellSize = UDim2.fromOffset(146, 219)
	grid.CellPadding = UDim2.fromOffset(10, 10)
	grid.HorizontalAlignment = Enum.HorizontalAlignment.Center
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = pocketGrid
	_gridLayout = grid

	for i = 1, PAGE_SIZE do
		local slotFrame = Instance.new("Frame")
		slotFrame.Name = string.format("Pocket_%02d", i)
		slotFrame.BackgroundTransparency = 1
		slotFrame.LayoutOrder = i
		slotFrame.Parent = pocketGrid

		local widget = CardRenderer.createCardWidget(slotFrame, {
			interactive = true,
			compact = true,
			onBrokenAsset = onBrokenAsset,
		})
		widget.root.AnchorPoint = Vector2.new(0.5, 0.5)
		widget.root.Position = UDim2.fromScale(0.5, 0.5)
		widget.root.Visible = false

		local cardBack = createCardBack(widget.portraitMat)

		local firstTag = Instance.new("TextLabel")
		firstTag.Name = "FirstCardBadge"
		firstTag.LayoutOrder = 5
		firstTag.Size = UDim2.fromScale(0, 1)
		firstTag.AutomaticSize = Enum.AutomaticSize.X
		firstTag.BackgroundColor3 = PALETTE.accentRose
		firstTag.BackgroundTransparency = 0.10
		firstTag.TextColor3 = PALETTE.inkPrimary
		firstTag.Font = Enum.Font.GothamBlack
		firstTag.TextSize = 9
		firstTag.Text = "1ª"
		firstTag.BorderSizePixel = 0
		firstTag.ZIndex = 7
		firstTag.Visible = false
		firstTag.Parent = widget.bottomMetaRow
		UIHelpers.addCorner(firstTag, 3)
		UIHelpers.addPadding(firstTag, 1, 5, 1, 5)

		local focusRing = Instance.new("Frame")
		focusRing.Name = "RevealFocusRing"
		focusRing.AnchorPoint = Vector2.new(0.5, 0.5)
		focusRing.Position = UDim2.fromScale(0.5, 0.5)
		focusRing.Size = UDim2.new(1, 8, 1, 8)
		focusRing.BackgroundTransparency = 1
		focusRing.ZIndex = 9
		focusRing.Visible = false
		focusRing.Parent = slotFrame
		UIHelpers.addCorner(focusRing, 12)
		UIHelpers.addStroke(focusRing, PALETTE.goldCta, 3, 0)
		local focusTag = Instance.new("TextLabel")
		focusTag.Name = "RevealFocusTag"
		focusTag.AnchorPoint = Vector2.new(0.5, 0.5)
		focusTag.Position = UDim2.new(0.5, 0, 0, 0)
		focusTag.Size = UDim2.fromOffset(0, 18)
		focusTag.AutomaticSize = Enum.AutomaticSize.X
		focusTag.BackgroundColor3 = PALETTE.goldCta
		focusTag.TextColor3 = PALETTE.goldInk
		focusTag.Font = Enum.Font.GothamBlack
		focusTag.TextSize = 11
		focusTag.Text = "REVELADA AGORA"
		focusTag.BorderSizePixel = 0
		focusTag.ZIndex = 10
		focusTag.Parent = focusRing
		UIHelpers.addCorner(focusTag, 9)
		UIHelpers.addPadding(focusTag, 1, 7, 1, 7)
		_focusRings[i] = focusRing

		local slot: PocketSlot = {
			frame = slotFrame,
			widget = widget,
			cardBack = cardBack,
			firstTag = firstTag,
			boundUid = nil,
			isUnlocked = false,
			isHolo = false,
			isAngelical = false,
			isFirst = false,
		}
		_slots[i] = slot

		if widget.clickButton then
			widget.clickButton.Active = false
			widget.clickButton.Selectable = false
			_trove:Connect(widget.clickButton.Activated, function()
				if slot.boundUid then
					CardDetailDrawer.open(slot.boundUid)
				end
			end)
			_trove:Connect(widget.clickButton.MouseEnter, function()
				if slot.boundUid then
					widget.borderStroke.Transparency = 0
				end
			end)
			_trove:Connect(widget.clickButton.MouseLeave, function()
				if slot.boundUid then
					widget.borderStroke.Transparency = restingBorderTransparency(slot)
				end
			end)
		end
	end

	-- Editorial Pagination Footer
	local pager = Instance.new("Frame")
	pager.Name = "AlbumPager"
	pager.AnchorPoint = Vector2.new(0, 1)
	pager.Position = UDim2.fromScale(0, 1)
	pager.Size = UDim2.new(1, 0, 0, 44)
	pager.BackgroundTransparency = 1
	pager.Parent = shell.content
	_pager = pager

	_prevBtn = UIHelpers.createButton({
		parent = pager,
		name = "PrevPageBtn",
		text = "‹ Anterior",
		size = UDim2.fromOffset(96, 44),
		position = UDim2.new(0, 0, 0, 0),
		anchorPoint = Vector2.new(0, 0),
		bgColor = PALETTE.surfaceQuiet,
		textColor = PALETTE.inkPrimary,
		textSize = UITheme.TEXT_SIZES.xs,
		radius = 10,
		onClick = function()
			BinderView.setPage(_page - 1)
		end,
	})

	local pageLbl = UIHelpers.createLabel(pager, "1 / 1", UDim2.new(1, -200, 1, 0), UITheme.TEXT_SIZES.xs, "mono", PALETTE.inkSecondary)
	pageLbl.Name = "PageFolioLabel"
	pageLbl.Position = UDim2.fromOffset(100, 0)
	pageLbl.TextXAlignment = Enum.TextXAlignment.Center
	_pageLabel = pageLbl

	_nextBtn = UIHelpers.createButton({
		parent = pager,
		name = "NextPageBtn",
		text = "Próxima ›",
		size = UDim2.fromOffset(96, 44),
		position = UDim2.fromScale(1, 0),
		anchorPoint = Vector2.new(1, 0),
		bgColor = PALETTE.surfaceQuiet,
		textColor = PALETTE.inkPrimary,
		textSize = UITheme.TEXT_SIZES.xs,
		radius = 10,
		onClick = function()
			BinderView.setPage(_page + 1)
		end,
	})

	_trove:Connect(shell.panel:GetPropertyChangedSignal("AbsoluteSize"), function()
		updateResponsiveLayout()
		if shell.gui.Enabled then
			refresh()
		end
	end)
	_trove:Connect(gridFrame:GetPropertyChangedSignal("AbsoluteSize"), updateResponsiveLayout)
	_trove:Connect(UserInputService:GetPropertyChangedSignal("PreferredInput"), function()
		if shell.gui.Enabled and GuiService.SelectedObject == nil and usesDirectionalFocus() then
			focusFirstControl()
		end
	end)

	_trove:Add(CardRenderer.onHoloShineChanged(reapplyHoloPocketPolish))
	_trove:Add(_state.subscribe("index", refresh))
	_trove:Add(_state.subscribe("cards", refresh))
	_trove:Add(_state.subscribe("slots", refresh))
	_trove:Add(_state.subscribe("progression", refresh))
	_trove:Add(_state.subscribe("snapshot", refresh))

	updateResponsiveLayout()
end

function BinderView.selectGroup(groupName: string): ()
	if not _groupButtons[groupName] or _selectedGroup == groupName then
		return
	end
	_selectedGroup = groupName
	_page = 1
	if _gridFrame then
		_gridFrame.CanvasPosition = Vector2.zero
	end
	refresh()
end

function BinderView.setPage(targetPage: number): ()
	local clamped = math.clamp(math.floor(targetPage), 1, math.max(1, _totalPages))
	if clamped == _page then
		return
	end
	_page = clamped
	if _gridFrame then
		_gridFrame.CanvasPosition = Vector2.zero
	end
	refresh()
end

function BinderView.setFirstRevealedCard(defId: number, uid: string): ()
	_firstRevealedDefId = defId
	_firstRevealedUid = if uid ~= "" then uid else nil
	_firstCardPending = true
end

function BinderView.open(focusFirstCard: boolean?): ()
	MinhaBias.hide()
	local shell = _shell
	if not shell then
		return
	end
	local defId = _firstRevealedDefId
	local def = if defId then AssetManifest.getCard(defId) else nil
	if defId and def and (focusFirstCard or _firstCardPending) then
		if focusFirstCard and _selectedGroup ~= "ALL" and _selectedGroup ~= def.group then
			_selectedGroup = "ALL"
		end
		if _selectedGroup == "ALL" or _selectedGroup == def.group then
			-- Land on the era page holding the first revealed card (pinned first inside its era).
			_page = findPageForDef(buildPagesForFilter(), defId) or 1
			if _gridFrame then
				_gridFrame.CanvasPosition = Vector2.zero
			end
			_firstCardPending = false
		end
	end
	if _focusPending and _focusDefId then
		local focusDef = AssetManifest.getCard(_focusDefId)
		if focusDef then
			if _selectedGroup ~= "ALL" and _selectedGroup ~= focusDef.group then
				_selectedGroup = "ALL"
			end
			_page = findPageForDef(buildPagesForFilter(), _focusDefId) or _page
			if _gridFrame then
				_gridFrame.CanvasPosition = Vector2.zero
			end
			_focusActiveDefId = _focusDefId
		end
		_focusPending = false
	end
	shell.gui.Enabled = true
	updateResponsiveLayout()
	refresh()
	focusFirstControl()
	if _focusActiveDefId then
		-- Bring the ringed pocket into view (small phones show ~1-2 rows) once the grid has laid out.
		task.delay(0.05, function()
			local grid = _gridFrame
			if not grid or not shell.gui.Enabled then
				return
			end
			for _, slot in _slots do
				if slot.frame:GetAttribute("RevealFocus") == true then
					local rel = slot.frame.AbsolutePosition.Y - grid.AbsolutePosition.Y + grid.CanvasPosition.Y
					local centered = rel - math.max(0, (grid.AbsoluteSize.Y - slot.frame.AbsoluteSize.Y) * 0.5)
					grid.CanvasPosition = Vector2.new(0, math.max(0, centered))
					if usesDirectionalFocus() and slot.widget.clickButton and slot.widget.clickButton.Selectable then
						GuiService.SelectedObject = slot.widget.clickButton
					end
					return
				end
			end
		end)
	end
end

-- 2.03-preview: called by "Ver no álbum" on every reveal (not only the first pack).
function BinderView.focusCard(defId: number, uid: string?): ()
	_focusDefId = defId
	_focusUid = if uid and uid ~= "" then uid else nil
	_focusPending = true
end

function BinderView.close(): ()
	_focusActiveDefId = nil
	CardDetailDrawer.close()
	MinhaBias.hide()
	clearPool()
	clearCoverWidgets()
	if _shell then
		_shell.gui.Enabled = false
	end
	if usesDirectionalFocus() then
		GuiService.SelectedObject = nil
	end
end

function BinderView.isOpen(): boolean
	return MinhaBias.isOpen() or (_shell ~= nil and _shell.gui.Enabled)
end

function BinderView.destroy(): ()
	CardDetailDrawer.close()
	MinhaBias.destroy()
	clearPool()
	clearCoverWidgets()
	if _trove then
		_trove:Clean()
		_trove = nil
	end
	_cover = nil
	_insertBand = nil
	_eraFrame = nil
	table.clear(_eraPages)
	table.clear(_coverRowKeys)
end

return BinderView
