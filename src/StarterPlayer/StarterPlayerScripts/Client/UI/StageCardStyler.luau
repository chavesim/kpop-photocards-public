--!strict
-- Collector-grade Stage Pass typography & proportion scaler for 3D Stage pedestals ("stage")
-- and 2D Showcase reveals ("showcase" in PackOpeningView & CardDetailDrawer).
-- Preserves the A001 layout: engraved HOLO seal in the top graphite border, unobstructed full photo,
-- and collector footer with Member Name + small typographic rarity seal ("RARA") side by side.

type StyleSpec = {
	borderThickness: number,
	cornerRadius: number,
	matCornerRadius: number,
	monogramSize: number,
	topBadgeHeight: number,
	topBadgeFontSize: number,
	topBadgePadX: number,
	topRuleWidth: number,
	topBladeHeight: number,
	footerPadY: number,
	footerPadX: number,
	footerGap: number,
	ruleHeight: number,
	groupHeight: number,
	groupFontSize: number,
	nameRowHeight: number,
	titleFontSize: number,
	raritySealHeight: number,
	rarityFontSize: number,
	rarityAccentWidth: number,
	rarityPadX: number,
	bottomRowHeight: number,
	rateFontSize: number,
	metaTagFontSize: number,
}

local STAGE_SPEC: StyleSpec = {
	borderThickness = 5.0,
	cornerRadius = 18,
	matCornerRadius = 12,
	monogramSize = 112,
	topBadgeHeight = 46,
	topBadgeFontSize = 26,
	topBadgePadX = 20,
	topRuleWidth = 56,
	topBladeHeight = 4,
	footerPadY = 14,
	footerPadX = 22,
	footerGap = 8,
	ruleHeight = 3,
	groupHeight = 32,
	groupFontSize = 24,
	nameRowHeight = 76,
	titleFontSize = 46,
	raritySealHeight = 46,
	rarityFontSize = 24,
	rarityAccentWidth = 6,
	rarityPadX = 14,
	bottomRowHeight = 42,
	rateFontSize = 28,
	metaTagFontSize = 20,
}

local SHOWCASE_SPEC: StyleSpec = {
	borderThickness = 2.6,
	cornerRadius = 12,
	matCornerRadius = 8,
	monogramSize = 56,
	topBadgeHeight = 22,
	topBadgeFontSize = 12,
	topBadgePadX = 10,
	topRuleWidth = 26,
	topBladeHeight = 2,
	footerPadY = 6,
	footerPadX = 10,
	footerGap = 3,
	ruleHeight = 1.5,
	groupHeight = 15,
	groupFontSize = 11,
	nameRowHeight = 30,
	titleFontSize = 20,
	raritySealHeight = 22,
	rarityFontSize = 11,
	rarityAccentWidth = 3,
	rarityPadX = 6,
	bottomRowHeight = 18,
	rateFontSize = 13,
	metaTagFontSize = 10,
}

local StageCardStyler = {}

local function applySpec(widget: any, spec: StyleSpec): ()
	local root: Frame = widget.root
	widget.borderStroke.Thickness = spec.borderThickness

	local rootCorner = root:FindFirstChildOfClass("UICorner")
	if rootCorner then
		rootCorner.CornerRadius = UDim.new(0, spec.cornerRadius)
	end

	if widget.portraitMat then
		local matCorner = widget.portraitMat:FindFirstChildOfClass("UICorner")
		if matCorner then
			matCorner.CornerRadius = UDim.new(0, spec.matCornerRadius)
		end
	end

	if widget.monogramLabel then
		widget.monogramLabel.Font = Enum.Font.FredokaOne
		widget.monogramLabel.TextSize = spec.monogramSize
	end

	if widget.mutationBadge then
		widget.mutationBadge.Size = UDim2.fromOffset(0, spec.topBadgeHeight)
		widget.mutationBadge.Font = Enum.Font.GothamBlack
		widget.mutationBadge.TextSize = spec.topBadgeFontSize
		local pad = widget.mutationBadge:FindFirstChildOfClass("UIPadding")
		if pad then
			pad.PaddingLeft = UDim.new(0, spec.topBadgePadX)
			pad.PaddingRight = UDim.new(0, spec.topBadgePadX)
		end
	end

	if widget.topLeftRule then
		widget.topLeftRule.Size = UDim2.fromOffset(spec.topRuleWidth, math.max(1, math.floor(spec.topBladeHeight * 0.5)))
	end
	if widget.topRightRule then
		widget.topRightRule.Size = UDim2.fromOffset(spec.topRuleWidth, math.max(1, math.floor(spec.topBladeHeight * 0.5)))
	end
	if widget.holoTopBlade then
		widget.holoTopBlade.Size = UDim2.new(0.89, 0, 0, spec.topBladeHeight)
	end

	if widget.footerRule then
		widget.footerRule.Size = UDim2.new(0.90, 0, 0, spec.ruleHeight)
	end

	local footerContent = if widget.footer then widget.footer:FindFirstChild("FooterContent") else nil
	if footerContent then
		local fPad = footerContent:FindFirstChildOfClass("UIPadding")
		if fPad then
			fPad.PaddingTop = UDim.new(0, spec.footerPadY)
			fPad.PaddingBottom = UDim.new(0, spec.footerPadY)
			fPad.PaddingLeft = UDim.new(0, spec.footerPadX)
			fPad.PaddingRight = UDim.new(0, spec.footerPadX)
		end
		local fList = footerContent:FindFirstChildOfClass("UIListLayout")
		if fList then
			fList.Padding = UDim.new(0, spec.footerGap)
		end
	end

	if widget.groupLabel then
		widget.groupLabel.Size = UDim2.new(1, 0, 0, spec.groupHeight)
		widget.groupLabel.TextSize = spec.groupFontSize
	end

	if widget.nameRow then
		widget.nameRow.Size = UDim2.new(1, 0, 0, spec.nameRowHeight)
	end
	if widget.titleLabel then
		widget.titleLabel.TextSize = spec.titleFontSize
	end

	if widget.raritySealFrame then
		widget.raritySealFrame.Size = UDim2.fromOffset(0, spec.raritySealHeight)
	end
	if widget.rarityAccentBar then
		widget.rarityAccentBar.Size = UDim2.new(0, spec.rarityAccentWidth, 1, 0)
	end
	if widget.rarityBadge then
		widget.rarityBadge.TextSize = spec.rarityFontSize
		local rPad = widget.rarityBadge:FindFirstChildOfClass("UIPadding")
		if rPad then
			rPad.PaddingLeft = UDim.new(0, spec.rarityPadX)
			rPad.PaddingRight = UDim.new(0, spec.rarityPadX)
		end
	end

	if widget.bottomMetaRow then
		widget.bottomMetaRow.Size = UDim2.new(1, 0, 0, spec.bottomRowHeight)
	end
	if widget.rateLabel then
		widget.rateLabel.TextSize = spec.rateFontSize
	end
	for _, badge in { widget.equippedBadge, widget.lockBadge, widget.retiredBadge } do
		if badge then
			badge.TextSize = spec.metaTagFontSize
		end
	end
end

function StageCardStyler.apply(widget: any): ()
	applySpec(widget, STAGE_SPEC)
end

function StageCardStyler.applyShowcase(widget: any): ()
	applySpec(widget, SHOWCASE_SPEC)
end

function StageCardStyler.updateRarityAccent(widget: any, rarityColor: Color3): ()
	if widget.footerRule and widget.footerRule:IsA("Frame") then
		widget.footerRule.BackgroundColor3 = rarityColor
	end
end

return StageCardStyler
