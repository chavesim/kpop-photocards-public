--!strict
-- DOM builder & ContentProvider asset verifier for CardRenderer 2:3 photocards.
-- Pilot A001 layout:
--   - Top outer border band (graphite for Holo) holds the engraved "HOLO" seal strictly above the photo.
--   - Center photographic mat holds the full portrait (ScaleType.Fit) with zero overlapping chips or face wash.
--   - Bottom collector footer holds Group/Era kicker, Member Name + typographic rarity seal ("RARA") side by side, and rate.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local StageCardStyler = require(script.Parent:WaitForChild("StageCardStyler"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

export type CardWidget = {
	root: Frame,
	topBorder: Frame,
	topLeftRule: Frame,
	topRightRule: Frame,
	holoFrameSheen: Frame,
	holoFrameGradient: UIGradient,
	holoTopBlade: Frame,
	holoTopBladeGradient: UIGradient,
	portraitMat: Frame,
	portraitMatStroke: UIStroke,
	holoEdgeGradient: UIGradient,
	artImage: ImageLabel,
	fallbackFrame: Frame,
	fallbackGradient: UIGradient,
	monogramLabel: TextLabel,
	footer: Frame,
	footerRule: Frame,
	nameRow: Frame,
	raritySealFrame: Frame,
	rarityAccentBar: Frame,
	raritySealStroke: UIStroke,
	bottomMetaRow: Frame,
	groupLabel: TextLabel,
	titleLabel: TextLabel,
	eraLabel: TextLabel,
	rateLabel: TextLabel,
	rarityBadge: TextLabel,
	mutationBadge: TextLabel,
	mutationSealStroke: UIStroke,
	mutationOverlay: Frame,
	mutationGradient: UIGradient,
	retiredBadge: TextLabel,
	lockBadge: TextLabel,
	equippedBadge: TextLabel,
	borderStroke: UIStroke,
	clickButton: TextButton?,
	isCompactMode: boolean,
	isStageMode: boolean,
	isShowcaseMode: boolean,
	currentDefId: number?,
	currentAssetId: string,
	currentMutationId: string,
	isImageUnloaded: boolean,
	onBrokenAsset: ((number, string) -> ())?,
	_renderSeq: number,
}

local _assetStatus: { [string]: "ok" | "broken" } = {}
local _reportedBrokenDefs: { [number]: boolean } = {}

local CardWidgetFactory = {}

local function makeFooterMetaTag(parent: Instance, name: string, bg: Color3, textColor: Color3, textSize: number, order: number): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.Name = name
	lbl.LayoutOrder = order
	lbl.Size = UDim2.new(0, 0, 1, 0)
	lbl.AutomaticSize = Enum.AutomaticSize.X
	lbl.BackgroundColor3 = bg
	lbl.BackgroundTransparency = 0.12
	lbl.TextColor3 = textColor
	lbl.Font = Enum.Font.GothamBlack
	lbl.TextSize = textSize
	lbl.BorderSizePixel = 0
	lbl.ZIndex = 7
	lbl.Visible = false
	lbl.Parent = parent
	UIHelpers.addCorner(lbl, 3)
	UIHelpers.addPadding(lbl, 1, 5, 1, 5)
	return lbl
end

function CardWidgetFactory.isAssetBroken(assetId: string): boolean
	return _assetStatus[assetId] == "broken"
end

function CardWidgetFactory.preloadAndVerifyAsset(
	defId: number,
	assetId: string,
	onDone: (boolean) -> (),
	onBrokenAsset: ((number, string) -> ())?
): ()
	if AssetManifest.isPlaceholderAsset(assetId) then
		onDone(false)
		return
	end
	local cached = _assetStatus[assetId]
	if cached == "ok" then
		onDone(true)
		return
	elseif cached == "broken" then
		onDone(false)
		return
	end
	task.spawn(function()
		local succeeded = false
		local ok = pcall(function()
			ContentProvider:PreloadAsync({ assetId }, function(_id: string, status: Enum.AssetFetchStatus)
				if status == Enum.AssetFetchStatus.Success then
					succeeded = true
				end
			end)
		end)
		if ok and succeeded then
			_assetStatus[assetId] = "ok"
			onDone(true)
		else
			_assetStatus[assetId] = "broken"
			if not _reportedBrokenDefs[defId] then
				_reportedBrokenDefs[defId] = true
				if onBrokenAsset then
					onBrokenAsset(defId, assetId)
				end
			end
			onDone(false)
		end
	end)
end

function CardWidgetFactory.create(
	parent: Instance?,
	opts: { interactive: boolean?, compact: boolean?, stage: boolean?, showcase: boolean?, onBrokenAsset: ((number, string) -> ())? }?
): CardWidget
	local compact = opts ~= nil and opts.compact == true
	local isStageMode = opts ~= nil and opts.stage == true
	local isShowcaseMode = opts ~= nil and opts.showcase == true

	local root = Instance.new("Frame")
	root.Name = "Photocard"
	root.Size = UDim2.fromScale(1, 1)
	root.BackgroundColor3 = Color3.fromRGB(18, 21, 34)
	root.BorderSizePixel = 0
	root.ClipsDescendants = true
	UIHelpers.addAspectRatio(root, UITheme.CARD_ASPECT_RATIO)
	UIHelpers.addCorner(root, if compact then 10 else 12)
	local borderStroke = UIHelpers.addStroke(root, UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle), if compact then 2.0 else 2.6, 0)

	-- Thin prismatic reflection blade restricted to the outer graphite border (masked behind opaque PortraitMat and Footer).
	local holoFrameSheen = Instance.new("Frame")
	holoFrameSheen.Name = "HoloFrameSheen"
	holoFrameSheen.Size = UDim2.fromScale(1, 1)
	holoFrameSheen.BackgroundColor3 = Color3.new(1, 1, 1)
	holoFrameSheen.BackgroundTransparency = 0
	holoFrameSheen.BorderSizePixel = 0
	holoFrameSheen.ZIndex = 2
	holoFrameSheen.Visible = false
	holoFrameSheen.Parent = root

	local holoFrameGradient = Instance.new("UIGradient")
	holoFrameGradient.Name = "HoloPrismaticBlade"
	holoFrameGradient.Rotation = -28
	holoFrameGradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.00, Color3.fromRGB(110, 170, 232)),
		ColorSequenceKeypoint.new(0.36, Color3.fromRGB(128, 234, 245)),
		ColorSequenceKeypoint.new(0.49, Color3.fromRGB(246, 248, 255)),
		ColorSequenceKeypoint.new(0.60, Color3.fromRGB(238, 168, 236)),
		ColorSequenceKeypoint.new(1.00, Color3.fromRGB(122, 134, 224)),
	})
	holoFrameGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.00, 1.00),
		NumberSequenceKeypoint.new(0.35, 1.00),
		NumberSequenceKeypoint.new(0.43, 0.78),
		NumberSequenceKeypoint.new(0.48, 0.24),
		NumberSequenceKeypoint.new(0.51, 0.14),
		NumberSequenceKeypoint.new(0.55, 0.34),
		NumberSequenceKeypoint.new(0.61, 0.84),
		NumberSequenceKeypoint.new(0.68, 1.00),
		NumberSequenceKeypoint.new(1.00, 1.00),
	})
	holoFrameGradient.Parent = holoFrameSheen

	-- Razor-thin prismatic light blade along the top graphite border divider (above the photo mat).
	local holoTopBlade = Instance.new("Frame")
	holoTopBlade.Name = "HoloTopBlade"
	holoTopBlade.AnchorPoint = Vector2.new(0.5, 0.5)
	holoTopBlade.Position = UDim2.fromScale(0.5, 0.099)
	holoTopBlade.Size = UDim2.new(0.89, 0, 0, if compact then 1.5 else 2)
	holoTopBlade.BackgroundColor3 = Color3.new(1, 1, 1)
	holoTopBlade.BorderSizePixel = 0
	holoTopBlade.ZIndex = 7
	holoTopBlade.Visible = false
	holoTopBlade.Parent = root

	local holoTopBladeGradient = Instance.new("UIGradient")
	holoTopBladeGradient.Name = "TopBladePrism"
	holoTopBladeGradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.00, Color3.fromRGB(112, 228, 245)),
		ColorSequenceKeypoint.new(0.38, Color3.fromRGB(246, 248, 255)),
		ColorSequenceKeypoint.new(0.66, Color3.fromRGB(242, 166, 228)),
		ColorSequenceKeypoint.new(1.00, Color3.fromRGB(132, 212, 255)),
	})
	holoTopBladeGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0.00, 0.92),
		NumberSequenceKeypoint.new(0.32, 0.42),
		NumberSequenceKeypoint.new(0.50, 0.04),
		NumberSequenceKeypoint.new(0.68, 0.42),
		NumberSequenceKeypoint.new(1.00, 0.92),
	})
	holoTopBladeGradient.Parent = holoTopBlade

	-- ZONE A: Top Outer Graphite Border Band (strictly above the photo mat, holds HOLO typographic seal).
	local topBorder = Instance.new("Frame")
	topBorder.Name = "TopBorder"
	topBorder.Position = UDim2.fromScale(0, 0)
	topBorder.Size = UDim2.fromScale(1, if compact then 0.105 else 0.098)
	topBorder.BackgroundTransparency = 1
	topBorder.BorderSizePixel = 0
	topBorder.ZIndex = 7
	topBorder.Visible = false
	topBorder.Parent = root

	local topLayout = Instance.new("UIListLayout")
	topLayout.FillDirection = Enum.FillDirection.Horizontal
	topLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	topLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	topLayout.Padding = UDim.new(0, if compact then 5 else 8)
	topLayout.SortOrder = Enum.SortOrder.LayoutOrder
	topLayout.Parent = topBorder

	local topLeftRule = Instance.new("Frame")
	topLeftRule.Name = "TopLeftRule"
	topLeftRule.LayoutOrder = 1
	topLeftRule.Size = UDim2.fromOffset(if compact then 14 else 24, 1)
	topLeftRule.BackgroundColor3 = Color3.fromRGB(150, 160, 178)
	topLeftRule.BackgroundTransparency = 0.25
	topLeftRule.BorderSizePixel = 0
	topLeftRule.ZIndex = 7
	topLeftRule.Parent = topBorder

	local mutationBadge = Instance.new("TextLabel")
	mutationBadge.Name = "MutationBadge"
	mutationBadge.LayoutOrder = 2
	mutationBadge.Size = UDim2.fromOffset(0, if compact then 16 else 22)
	mutationBadge.AutomaticSize = Enum.AutomaticSize.X
	mutationBadge.BackgroundColor3 = Color3.fromRGB(22, 25, 33)
	mutationBadge.BackgroundTransparency = 0.04
	mutationBadge.TextColor3 = Color3.fromRGB(242, 246, 252)
	mutationBadge.Font = Enum.Font.GothamBlack
	mutationBadge.TextSize = if compact then 10 else 12
	mutationBadge.Text = "HOLO"
	mutationBadge.BorderSizePixel = 0
	mutationBadge.ZIndex = 7
	mutationBadge.Visible = false
	mutationBadge.Parent = topBorder
	UIHelpers.addCorner(mutationBadge, 3)
	UIHelpers.addPadding(mutationBadge, 1, if compact then 6 else 10, 1, if compact then 6 else 10)
	local mutationSealStroke = UIHelpers.addStroke(mutationBadge, Color3.fromRGB(184, 196, 214), 1.0, 0.22)
	mutationSealStroke.Name = "MutationSealStroke"

	local topRightRule = Instance.new("Frame")
	topRightRule.Name = "TopRightRule"
	topRightRule.LayoutOrder = 3
	topRightRule.Size = UDim2.fromOffset(if compact then 14 else 24, 1)
	topRightRule.BackgroundColor3 = Color3.fromRGB(150, 160, 178)
	topRightRule.BackgroundTransparency = 0.25
	topRightRule.BorderSizePixel = 0
	topRightRule.ZIndex = 7
	topRightRule.Parent = topBorder

	-- ZONE B: Full Unobstructed Portrait Mat (ScaleType.Fit, zero badges over photo).
	local portraitMat = Instance.new("Frame")
	portraitMat.Name = "PortraitMat"
	portraitMat.Position = UDim2.fromScale(0.05, 0.045)
	portraitMat.Size = UDim2.fromScale(0.90, 0.65)
	portraitMat.BackgroundColor3 = Color3.fromRGB(12, 14, 22)
	portraitMat.BorderSizePixel = 0
	portraitMat.ClipsDescendants = true
	portraitMat.ZIndex = 3
	portraitMat.Parent = root
	UIHelpers.addCorner(portraitMat, if compact then 6 else 8)

	local portraitMatStroke = UIHelpers.addStroke(portraitMat, Color3.fromRGB(98, 108, 124), 1.1, 0.35)
	portraitMatStroke.Name = "PortraitMatStroke"

	local holoEdgeGradient = Instance.new("UIGradient")
	holoEdgeGradient.Name = "HoloEdgePrism"
	holoEdgeGradient.Rotation = -25
	holoEdgeGradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0.00, Color3.fromRGB(130, 152, 184)),
		ColorSequenceKeypoint.new(0.36, Color3.fromRGB(132, 232, 248)),
		ColorSequenceKeypoint.new(0.50, Color3.fromRGB(252, 252, 255)),
		ColorSequenceKeypoint.new(0.64, Color3.fromRGB(244, 166, 228)),
		ColorSequenceKeypoint.new(1.00, Color3.fromRGB(130, 152, 184)),
	})
	holoEdgeGradient.Enabled = false
	holoEdgeGradient.Parent = portraitMatStroke

	local fallbackFrame = Instance.new("Frame")
	fallbackFrame.Name = "Fallback"
	fallbackFrame.Size = UDim2.fromScale(1, 1)
	fallbackFrame.BackgroundColor3 = Color3.new(1, 1, 1)
	fallbackFrame.BorderSizePixel = 0
	fallbackFrame.ZIndex = 3
	fallbackFrame.Parent = portraitMat
	local fallbackGradient = Instance.new("UIGradient")
	fallbackGradient.Rotation = 135
	fallbackGradient.Parent = fallbackFrame

	local monogramLabel = UIHelpers.createLabel(fallbackFrame, "KP", UDim2.fromScale(0.9, 0.44), if compact then 28 else 42, "display", Color3.new(1, 1, 1))
	monogramLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	monogramLabel.Position = UDim2.fromScale(0.5, 0.48)
	monogramLabel.TextXAlignment = Enum.TextXAlignment.Center
	monogramLabel.TextTransparency = 0.12
	monogramLabel.ZIndex = 4

	local artImage = Instance.new("ImageLabel")
	artImage.Name = "Art"
	artImage.AnchorPoint = Vector2.new(0.5, 0.5)
	artImage.Position = UDim2.fromScale(0.5, 0.5)
	artImage.Size = UDim2.new(1, -2, 1, -2)
	artImage.BackgroundTransparency = 1
	artImage.ScaleType = Enum.ScaleType.Fit
	artImage.Image = ""
	artImage.Visible = false
	artImage.ZIndex = 4
	artImage.Parent = portraitMat

	-- Legacy mutation overlay (kept disabled for Holo and None so portrait stays clean and crisp).
	local mutationOverlay = Instance.new("Frame")
	mutationOverlay.Name = "MutationOverlay"
	mutationOverlay.Size = UDim2.fromScale(1, 1)
	mutationOverlay.BackgroundColor3 = Color3.new(1, 1, 1)
	mutationOverlay.BackgroundTransparency = 1
	mutationOverlay.BorderSizePixel = 0
	mutationOverlay.ZIndex = 5
	mutationOverlay.Visible = false
	mutationOverlay.Parent = portraitMat
	local mutationGradient = Instance.new("UIGradient")
	mutationGradient.Parent = mutationOverlay

	-- ZONE C: Collector Footer Nameplate (strictly below the portrait).
	local footer = Instance.new("Frame")
	footer.Name = "Footer"
	footer.AnchorPoint = Vector2.new(0, 1)
	footer.Position = UDim2.fromScale(0, 1)
	footer.Size = UDim2.fromScale(1, if compact then 0.285 else 0.282)
	footer.BackgroundColor3 = Color3.fromRGB(16, 19, 32)
	footer.BackgroundTransparency = 0
	footer.BorderSizePixel = 0
	footer.ZIndex = 6
	footer.Parent = root

	local footerRule = Instance.new("Frame")
	footerRule.Name = "StageRarityLine"
	footerRule.AnchorPoint = Vector2.new(0.5, 0)
	footerRule.Position = UDim2.fromScale(0.5, 0)
	footerRule.Size = UDim2.new(0.90, 0, 0, if compact then 1 else 1.5)
	footerRule.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle)
	footerRule.BackgroundTransparency = 0.25
	footerRule.BorderSizePixel = 0
	footerRule.ZIndex = 7
	footerRule.Parent = footer

	local footerContent = Instance.new("Frame")
	footerContent.Name = "FooterContent"
	footerContent.Size = UDim2.fromScale(1, 1)
	footerContent.BackgroundTransparency = 1
	footerContent.ZIndex = 7
	footerContent.Parent = footer
	UIHelpers.addPadding(footerContent, if compact then 4 else 6, if compact then 6 else 10, if compact then 4 else 6, if compact then 6 else 10)

	local footerList = Instance.new("UIListLayout")
	footerList.FillDirection = Enum.FillDirection.Vertical
	footerList.HorizontalAlignment = Enum.HorizontalAlignment.Left
	footerList.VerticalAlignment = Enum.VerticalAlignment.Center
	footerList.Padding = UDim.new(0, if compact then 2 else 3)
	footerList.SortOrder = Enum.SortOrder.LayoutOrder
	footerList.Parent = footerContent

	-- Row 1: Group • Era kicker
	local groupLabel = UIHelpers.createLabel(
		footerContent,
		"",
		UDim2.new(1, 0, 0, if compact then 12 else 15),
		if compact then 9 else 11,
		"heading",
		Color3.fromRGB(166, 186, 212)
	)
	groupLabel.Name = "GroupLabel"
	groupLabel.LayoutOrder = 1
	groupLabel.Font = Enum.Font.GothamBold
	groupLabel.TextXAlignment = Enum.TextXAlignment.Left
	groupLabel.TextTruncate = Enum.TextTruncate.AtEnd
	groupLabel.ZIndex = 7

	-- Row 2: Member Name (left, fills available space) + Small Typographic Rarity Seal "RARA" (right)
	local nameRow = Instance.new("Frame")
	nameRow.Name = "NameRow"
	nameRow.LayoutOrder = 2
	nameRow.Size = UDim2.new(1, 0, 0, if compact then 20 else 30)
	nameRow.BackgroundTransparency = 1
	nameRow.ZIndex = 7
	nameRow.Parent = footerContent

	local nameRowLayout = Instance.new("UIListLayout")
	nameRowLayout.FillDirection = Enum.FillDirection.Horizontal
	nameRowLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	nameRowLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	nameRowLayout.Padding = UDim.new(0, if compact then 4 else 6)
	nameRowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	nameRowLayout.Parent = nameRow

	local titleLabel = UIHelpers.createLabel(
		nameRow,
		"",
		UDim2.new(0, 0, 1, 0),
		if compact then 13 else 19,
		"display",
		Color3.fromRGB(250, 252, 255)
	)
	titleLabel.Name = "TitleLabel"
	titleLabel.LayoutOrder = 1
	titleLabel.Font = Enum.Font.GothamBlack
	titleLabel.TextXAlignment = Enum.TextXAlignment.Left
	titleLabel.TextYAlignment = Enum.TextYAlignment.Center
	titleLabel.TextTruncate = Enum.TextTruncate.AtEnd
	titleLabel.ZIndex = 7
	local titleFlex = Instance.new("UIFlexItem")
	titleFlex.FlexMode = Enum.UIFlexMode.Fill
	titleFlex.Parent = titleLabel

	-- Collector typographic rarity seal ("RARA") in the footer next to the member name
	local raritySealFrame = Instance.new("Frame")
	raritySealFrame.Name = "RaritySeal"
	raritySealFrame.LayoutOrder = 2
	raritySealFrame.Size = UDim2.fromOffset(0, if compact then 17 else 22)
	raritySealFrame.AutomaticSize = Enum.AutomaticSize.X
	raritySealFrame.BackgroundColor3 = Color3.fromRGB(16, 20, 31)
	raritySealFrame.BackgroundTransparency = 0.04
	raritySealFrame.BorderSizePixel = 0
	raritySealFrame.ClipsDescendants = true
	raritySealFrame.ZIndex = 7
	raritySealFrame.Parent = nameRow
	UIHelpers.addCorner(raritySealFrame, 3)

	local raritySealStroke = UIHelpers.addStroke(raritySealFrame, Color3.fromRGB(110, 152, 214), 1.1, 0.25)
	raritySealStroke.Name = "RaritySealStroke"

	local sealLayout = Instance.new("UIListLayout")
	sealLayout.FillDirection = Enum.FillDirection.Horizontal
	sealLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	sealLayout.Padding = UDim.new(0, 0)
	sealLayout.SortOrder = Enum.SortOrder.LayoutOrder
	sealLayout.Parent = raritySealFrame

	local rarityAccentBar = Instance.new("Frame")
	rarityAccentBar.Name = "RarityAccentBar"
	rarityAccentBar.LayoutOrder = 1
	rarityAccentBar.Size = UDim2.new(0, if compact then 2.5 else 3, 1, 0)
	rarityAccentBar.BackgroundColor3 = Color3.fromRGB(74, 168, 255)
	rarityAccentBar.BorderSizePixel = 0
	rarityAccentBar.ZIndex = 7
	rarityAccentBar.Parent = raritySealFrame

	local rarityBadge = Instance.new("TextLabel")
	rarityBadge.Name = "RarityBadge"
	rarityBadge.LayoutOrder = 2
	rarityBadge.Size = UDim2.new(0, 0, 1, 0)
	rarityBadge.AutomaticSize = Enum.AutomaticSize.X
	rarityBadge.BackgroundTransparency = 1
	rarityBadge.TextColor3 = Color3.fromRGB(238, 245, 255)
	rarityBadge.Font = Enum.Font.GothamBlack
	rarityBadge.TextSize = if compact then 9 else 11
	rarityBadge.Text = "RARA"
	rarityBadge.BorderSizePixel = 0
	rarityBadge.ZIndex = 7
	rarityBadge.Parent = raritySealFrame
	UIHelpers.addPadding(rarityBadge, 1, if compact then 5 else 6, 1, if compact then 4 else 6)

	-- Kept for API compatibility (hidden; era is shown in GroupLabel)
	local eraLabel = UIHelpers.createLabel(footerContent, "", UDim2.fromOffset(0, 0), 9, "body", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
	eraLabel.Name = "EraLabel"
	eraLabel.Visible = false
	eraLabel.ZIndex = 7

	-- Row 3: Rate (+$/s) on left + compact status tags (EQ / LOCK / RETIRED) on right, never covering photo
	local bottomMetaRow = Instance.new("Frame")
	bottomMetaRow.Name = "BottomMetaRow"
	bottomMetaRow.LayoutOrder = 3
	bottomMetaRow.Size = UDim2.new(1, 0, 0, if compact then 14 else 18)
	bottomMetaRow.BackgroundTransparency = 1
	bottomMetaRow.ZIndex = 7
	bottomMetaRow.Parent = footerContent

	local bottomLayout = Instance.new("UIListLayout")
	bottomLayout.FillDirection = Enum.FillDirection.Horizontal
	bottomLayout.HorizontalAlignment = Enum.HorizontalAlignment.Left
	bottomLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	bottomLayout.Padding = UDim.new(0, 4)
	bottomLayout.SortOrder = Enum.SortOrder.LayoutOrder
	bottomLayout.Parent = bottomMetaRow

	local rateLabel = UIHelpers.createLabel(
		bottomMetaRow,
		"",
		UDim2.new(0, 0, 1, 0),
		if compact then 10 else 12,
		"heading",
		Color3.fromRGB(246, 212, 118)
	)
	rateLabel.Name = "RateLabel"
	rateLabel.LayoutOrder = 1
	rateLabel.Font = Enum.Font.GothamBold
	rateLabel.TextXAlignment = Enum.TextXAlignment.Left
	rateLabel.ZIndex = 7
	local rateFlex = Instance.new("UIFlexItem")
	rateFlex.FlexMode = Enum.UIFlexMode.Fill
	rateFlex.Parent = rateLabel

	local metaTagTextSize = if compact then 8 else 10
	local equippedBadge = makeFooterMetaTag(bottomMetaRow, "EquippedBadge", UIHelpers.rgbToColor3(UITheme.COLORS.success), Color3.fromRGB(14, 20, 18), metaTagTextSize, 2)
	equippedBadge.Text = "EQ"
	local lockBadge = makeFooterMetaTag(bottomMetaRow, "LockBadge", UIHelpers.rgbToColor3(UITheme.COLORS.warning), Color3.fromRGB(16, 18, 28), metaTagTextSize, 3)
	lockBadge.Text = "LOCK"
	local retiredBadge = makeFooterMetaTag(bottomMetaRow, "RetiredBadge", UIHelpers.rgbToColor3(UITheme.COLORS.danger), Color3.fromRGB(16, 18, 28), metaTagTextSize, 4)
	retiredBadge.BackgroundTransparency = 0
	retiredBadge.Text = "RET"

	local clickButton: TextButton? = nil
	if opts and opts.interactive then
		local btn = Instance.new("TextButton")
		btn.Name = "HitArea"
		btn.Size = UDim2.fromScale(1, 1)
		btn.BackgroundTransparency = 1
		btn.Text = ""
		btn.ZIndex = 8
		btn.Parent = root
		clickButton = btn
	end
	if parent then
		root.Parent = parent
	end

	local widget: CardWidget = {
		root = root,
		topBorder = topBorder,
		topLeftRule = topLeftRule,
		topRightRule = topRightRule,
		holoFrameSheen = holoFrameSheen,
		holoFrameGradient = holoFrameGradient,
		holoTopBlade = holoTopBlade,
		holoTopBladeGradient = holoTopBladeGradient,
		portraitMat = portraitMat,
		portraitMatStroke = portraitMatStroke,
		holoEdgeGradient = holoEdgeGradient,
		artImage = artImage,
		fallbackFrame = fallbackFrame,
		fallbackGradient = fallbackGradient,
		monogramLabel = monogramLabel,
		footer = footer,
		footerRule = footerRule,
		nameRow = nameRow,
		raritySealFrame = raritySealFrame,
		rarityAccentBar = rarityAccentBar,
		raritySealStroke = raritySealStroke,
		bottomMetaRow = bottomMetaRow,
		groupLabel = groupLabel,
		titleLabel = titleLabel,
		eraLabel = eraLabel,
		rateLabel = rateLabel,
		rarityBadge = rarityBadge,
		mutationBadge = mutationBadge,
		mutationSealStroke = mutationSealStroke,
		mutationOverlay = mutationOverlay,
		mutationGradient = mutationGradient,
		retiredBadge = retiredBadge,
		lockBadge = lockBadge,
		equippedBadge = equippedBadge,
		borderStroke = borderStroke,
		clickButton = clickButton,
		isCompactMode = compact,
		isStageMode = isStageMode,
		isShowcaseMode = isShowcaseMode,
		currentDefId = nil,
		currentAssetId = "",
		currentMutationId = "None",
		isImageUnloaded = true,
		onBrokenAsset = if opts then opts.onBrokenAsset else nil,
		_renderSeq = 0,
	}
	if isStageMode then
		StageCardStyler.apply(widget)
	elseif isShowcaseMode then
		StageCardStyler.applyShowcase(widget)
	end
	return widget
end

return CardWidgetFactory
