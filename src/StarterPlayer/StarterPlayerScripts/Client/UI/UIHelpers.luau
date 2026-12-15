--!strict
-- Pure mobile-first UI builder helpers for Kpop Cards.
-- Enforces ScreenInsets.CoreUISafeInsets, Scale layouts, >=44px touch targets, and zero hover-only controls.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local PacksConfig = require(Shared:WaitForChild("Config"):WaitForChild("PacksConfig"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))

export type RgbColor = Types.RgbColor
export type GradientStop = Types.GradientStop
export type ButtonVisualState = "normal" | "active" | "disabled"

export type ButtonOptions = {
	parent: Instance?, name: string?, text: string, size: UDim2?, position: UDim2?,
	anchorPoint: Vector2?, bgColor: Color3?, textColor: Color3?, font: Enum.Font?,
	textSize: number?, radius: number?, minWidth: number?, minHeight: number?,
	layoutOrder: number?, zIndex: number?, selectable: boolean?, disabled: boolean?,
	borderColor: Color3?, borderTransparency: number?, onClick: (() -> ())?,
}

export type ModalShell = {
	gui: ScreenGui, backdrop: TextButton, panel: Frame, header: Frame,
	titleLabel: TextLabel, closeButton: TextButton, content: Frame,
}

local UIHelpers = {}

function UIHelpers.rgbToColor3(rgb: RgbColor): Color3
	return Color3.fromRGB(rgb.r, rgb.g, rgb.b)
end

function UIHelpers.getFont(key: "display" | "heading" | "body" | "mono"): Enum.Font
	local ok, font = pcall(function()
		return (Enum.Font :: any)[UITheme.FONTS[key]]
	end)
	return if ok and typeof(font) == "EnumItem" then (font :: Enum.Font) else Enum.Font.GothamBold
end

function UIHelpers.formatCash(amount: number): string
	if type(amount) ~= "number" or amount ~= amount or amount == math.huge or amount == -math.huge then
		return "$0"
	end
	local prefix = if amount < 0 then "-$" else "$"
	local absVal = math.abs(amount)
	if absVal < 1000 then
		return prefix .. tostring(math.floor(absVal + 0.5))
	end
	local suffixes = { "K", "M", "B", "T", "Qa", "Qi" }
	local tier = 0
	local scaled = absVal
	while scaled >= 1000 and tier < #suffixes do
		scaled /= 1000
		tier += 1
	end
	if scaled >= 100 then
		return string.format("%s%.0f%s", prefix, scaled, suffixes[tier])
	elseif scaled >= 10 then
		return string.format("%s%.1f%s", prefix, scaled, suffixes[tier])
	end
	return string.format("%s%.2f%s", prefix, scaled, suffixes[tier])
end

function UIHelpers.formatDuration(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	local hours = math.floor(s / 3600)
	local mins = math.floor((s % 3600) / 60)
	local secs = s % 60
	if hours > 0 then
		return string.format("%dh %dm", hours, mins)
	elseif mins > 0 then
		return string.format("%dm %ds", mins, secs)
	end
	return string.format("%ds", secs)
end

function UIHelpers.createScreenGui(parent: Instance, name: string, displayOrder: number): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.DisplayOrder = displayOrder
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	gui.IgnoreGuiInset = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	gui.SafeAreaCompatibility = Enum.SafeAreaCompatibility.FullscreenExtension
	gui.Parent = parent
	return gui
end

function UIHelpers.addCorner(parent: GuiObject, radius: number): UICorner
	local c = Instance.new("UICorner")
	c.CornerRadius = UDim.new(0, radius)
	c.Parent = parent
	return c
end

function UIHelpers.addStroke(parent: GuiObject, color: Color3, thickness: number?, transparency: number?): UIStroke
	local s = Instance.new("UIStroke")
	s.Color = color
	s.Thickness = thickness or 1.5
	s.Transparency = transparency or 0
	s.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	s.Parent = parent
	return s
end

function UIHelpers.addPadding(parent: GuiObject, top: number, right: number?, bottom: number?, left: number?): UIPadding
	local p = Instance.new("UIPadding")
	p.PaddingTop = UDim.new(0, top)
	p.PaddingRight = UDim.new(0, right or top)
	p.PaddingBottom = UDim.new(0, bottom or top)
	p.PaddingLeft = UDim.new(0, left or (right or top))
	p.Parent = parent
	return p
end

function UIHelpers.addAspectRatio(parent: GuiObject, ratio: number): UIAspectRatioConstraint
	local ar = Instance.new("UIAspectRatioConstraint")
	ar.AspectRatio = ratio
	ar.AspectType = Enum.AspectType.FitWithinMaxSize
	ar.DominantAxis = Enum.DominantAxis.Width
	ar.Parent = parent
	return ar
end

function UIHelpers.makeColorSequence(stops: { GradientStop }): ColorSequence
	local keypoints: { ColorSequenceKeypoint } = {}
	for _, st in stops do
		table.insert(keypoints, ColorSequenceKeypoint.new(math.clamp(st.time, 0, 1), UIHelpers.rgbToColor3(st.color)))
	end
	return if #keypoints < 2 then ColorSequence.new(Color3.new(1, 1, 1)) else ColorSequence.new(keypoints)
end

function UIHelpers.createLabel(
	parent: Instance?,
	text: string,
	size: UDim2,
	textSize: number?,
	fontKey: ("display" | "heading" | "body" | "mono")?,
	color: Color3?
): TextLabel
	local lbl = Instance.new("TextLabel")
	lbl.BackgroundTransparency = 1
	lbl.Size = size
	lbl.Text = text
	lbl.TextSize = textSize or UITheme.TEXT_SIZES.md
	lbl.Font = UIHelpers.getFont(fontKey or "body")
	lbl.TextColor3 = color or UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	lbl.TextXAlignment = Enum.TextXAlignment.Left
	lbl.TextTruncate = Enum.TextTruncate.AtEnd
	if parent then
		lbl.Parent = parent
	end
	return lbl
end

local PRESS_TWEEN_INFO = TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

function UIHelpers.setButtonState(btn: TextButton, state: ButtonVisualState, accentColor: Color3?): ()
	local surfaceBg = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	local elevatedBg = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
	local accent = accentColor or UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
	local subtleBorder = UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle)
	local stroke = btn:FindFirstChild("ButtonStateStroke") :: UIStroke?

	if state == "disabled" then
		btn:SetAttribute("UiDisabled", true)
		btn.AutoButtonColor = false
		btn.BackgroundColor3 = surfaceBg
		btn.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textMuted)
		if stroke then
			stroke.Color = subtleBorder
			stroke.Thickness = 1.2
			stroke.Transparency = 0.65
		end
	elseif state == "active" then
		btn:SetAttribute("UiDisabled", false)
		btn.AutoButtonColor = true
		btn.BackgroundColor3 = elevatedBg:Lerp(accent, 0.16)
		btn.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
		if stroke then
			stroke.Color = accent
			stroke.Thickness = 1.6
			stroke.Transparency = 0.08
		end
	else
		btn:SetAttribute("UiDisabled", false)
		btn.AutoButtonColor = true
		btn.BackgroundColor3 = surfaceBg
		btn.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
		if stroke then
			stroke.Color = subtleBorder
			stroke.Thickness = 1.2
			stroke.Transparency = 0.45
		end
	end
end

function UIHelpers.createButton(opts: ButtonOptions): TextButton
	local btn = Instance.new("TextButton")
	btn.Name = opts.name or "Button"
	btn.Text = opts.text
	btn.Size = opts.size or UDim2.fromOffset(120, UITheme.MIN_TOUCH_TARGET_PX)
	btn.Position = opts.position or UDim2.new()
	btn.AnchorPoint = opts.anchorPoint or Vector2.new(0, 0)
	btn.BackgroundColor3 = opts.bgColor or UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
	btn.TextColor3 = opts.textColor or UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	btn.Font = opts.font or UIHelpers.getFont("heading")
	btn.TextSize = opts.textSize or UITheme.TEXT_SIZES.sm
	btn.AutoButtonColor = opts.disabled ~= true
	btn.Selectable = if opts.selectable == nil then true else opts.selectable
	btn.BorderSizePixel = 0
	btn.LayoutOrder = opts.layoutOrder or 0
	if opts.disabled == true then
		btn:SetAttribute("UiDisabled", true)
	end
	if opts.zIndex then
		btn.ZIndex = opts.zIndex
	end
	local constraint = Instance.new("UISizeConstraint")
	constraint.MinSize = Vector2.new(
		math.max(UITheme.MIN_TOUCH_TARGET_PX, opts.minWidth or UITheme.MIN_TOUCH_TARGET_PX),
		math.max(UITheme.MIN_TOUCH_TARGET_PX, opts.minHeight or UITheme.MIN_TOUCH_TARGET_PX)
	)
	constraint.Parent = btn
	UIHelpers.addCorner(btn, opts.radius or UITheme.RADIUS.md)

	local strokeColor = opts.borderColor or UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle)
	local strokeTrans = if opts.borderTransparency ~= nil then opts.borderTransparency else 0.55
	local stateStroke = UIHelpers.addStroke(btn, strokeColor, 1.3, strokeTrans)
	stateStroke.Name = "ButtonStateStroke"

	local pressScale = Instance.new("UIScale")
	pressScale.Name = "PressScale"
	pressScale.Scale = 1
	pressScale.Parent = btn

	local focusColor = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
	local savedStrokeColor: Color3? = nil
	local savedStrokeThickness: number? = nil
	local savedStrokeTransparency: number? = nil

	btn.MouseButton1Down:Connect(function()
		if btn:GetAttribute("UiDisabled") == true then
			return
		end
		TweenService:Create(pressScale, PRESS_TWEEN_INFO, { Scale = 0.96 }):Play()
	end)
	local function releasePress(): ()
		if pressScale.Scale ~= 1 then
			TweenService:Create(pressScale, PRESS_TWEEN_INFO, { Scale = 1 }):Play()
		end
	end
	btn.MouseButton1Up:Connect(releasePress)
	btn.MouseLeave:Connect(releasePress)

	btn.SelectionGained:Connect(function()
		savedStrokeColor = stateStroke.Color
		savedStrokeThickness = stateStroke.Thickness
		savedStrokeTransparency = stateStroke.Transparency
		stateStroke.Color = focusColor
		stateStroke.Thickness = 2.2
		stateStroke.Transparency = 0
	end)
	btn.SelectionLost:Connect(function()
		if savedStrokeColor then
			stateStroke.Color = savedStrokeColor
		end
		if savedStrokeThickness then
			stateStroke.Thickness = savedStrokeThickness
		end
		if savedStrokeTransparency then
			stateStroke.Transparency = savedStrokeTransparency
		end
	end)

	if opts.onClick then
		local clickFn = opts.onClick
		btn.Activated:Connect(function()
			if btn:GetAttribute("UiDisabled") == true then
				return
			end
			clickFn()
		end)
	end
	if opts.parent then
		btn.Parent = opts.parent
	end
	return btn
end

function UIHelpers.createModalShell(
	parent: Instance,
	name: string,
	title: string,
	displayOrder: number,
	onClose: () -> ()
): ModalShell
	local gui = UIHelpers.createScreenGui(parent, name, displayOrder)
	gui.Enabled = false

	local backdrop = Instance.new("TextButton")
	backdrop.Name = "Backdrop"
	backdrop.Size = UDim2.fromScale(1, 1)
	backdrop.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgOverlay)
	backdrop.BackgroundTransparency = 0.22
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.Selectable = false
	backdrop.BorderSizePixel = 0
	backdrop.Parent = gui
	backdrop.Activated:Connect(onClose)

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.fromScale(0.5, 0.5)
	panel.Size = UDim2.fromScale(0.94, 0.94)
	panel.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary)
	panel.BorderSizePixel = 0
	panel.Active = true
	panel.Parent = gui
	UIHelpers.addCorner(panel, UITheme.RADIUS.lg)
	UIHelpers.addStroke(panel, UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle), 1.5, 0.2)
	local panelLimit = Instance.new("UISizeConstraint")
	panelLimit.MaxSize = Vector2.new(900, 700)
	panelLimit.Parent = panel

	local header = Instance.new("Frame")
	header.Name = "Header"
	header.Size = UDim2.new(1, 0, 0, 56)
	header.BackgroundTransparency = 1
	header.BorderSizePixel = 0
	header.Parent = panel
	local headerRule = Instance.new("Frame")
	headerRule.Name = "HeaderDivider"
	headerRule.AnchorPoint = Vector2.new(0, 1)
	headerRule.Position = UDim2.fromScale(0, 1)
	headerRule.Size = UDim2.new(1, 0, 0, 1)
	headerRule.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle)
	headerRule.BorderSizePixel = 0
	headerRule.Parent = header
	UIHelpers.addPadding(header, 6, 12, 0, 16)

	local titleLabel = UIHelpers.createLabel(header, title, UDim2.new(1, -56, 1, 0), UITheme.TEXT_SIZES.lg, "display")
	local closeButton = UIHelpers.createButton({
		parent = header,
		name = "CloseBtn",
		text = "×",
		size = UDim2.fromOffset(44, 44),
		position = UDim2.fromScale(1, 0.5),
		anchorPoint = Vector2.new(1, 0.5),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated),
		textSize = UITheme.TEXT_SIZES.md,
		radius = UITheme.RADIUS.pill,
		onClick = onClose,
	})

	local content = Instance.new("Frame")
	content.Name = "Content"
	content.BackgroundTransparency = 1
	content.Position = UDim2.fromOffset(0, 56)
	content.Size = UDim2.new(1, 0, 1, -56)
	content.Parent = panel
	UIHelpers.addPadding(content, 12, 14, 12, 14)

	return {
		gui = gui,
		backdrop = backdrop,
		panel = panel,
		header = header,
		titleLabel = titleLabel,
		closeButton = closeButton,
		content = content,
	}
end

-- Original package artwork for the six KpopCards editions. All geometry and lettering are native UI.
type PackCover = {
	title: string,
	edition: string,
	ink: Color3,
	paper: Color3,
	foil: Color3,
	glint: Color3,
}

local PACK_COVERS: { [string]: PackCover } = {
	Base = { title = "DEBUT", edition = "FIRST STAGE", ink = Color3.fromRGB(15, 24, 58), paper = Color3.fromRGB(23, 49, 123), foil = Color3.fromRGB(127, 203, 255), glint = Color3.fromRGB(223, 246, 254) },
	Tier1 = { title = "ENCORE", edition = "LIVE MIX", ink = Color3.fromRGB(31, 11, 45), paper = Color3.fromRGB(78, 27, 121), foil = Color3.fromRGB(216, 128, 251), glint = Color3.fromRGB(255, 201, 236) },
	Tier2 = { title = "WORLD TOUR", edition = "TOUR EDITION", ink = Color3.fromRGB(13, 32, 55), paper = Color3.fromRGB(22, 70, 101), foil = Color3.fromRGB(99, 222, 224), glint = Color3.fromRGB(255, 218, 128) },
	Tier3 = { title = "DAESANG VAULT", edition = "PRIZE EDITION", ink = Color3.fromRGB(37, 11, 27), paper = Color3.fromRGB(100, 22, 49), foil = Color3.fromRGB(242, 111, 152), glint = Color3.fromRGB(255, 211, 173) },
	VIP = { title = "VIP", edition = "BACKSTAGE", ink = Color3.fromRGB(8, 32, 25), paper = Color3.fromRGB(18, 66, 50), foil = Color3.fromRGB(101, 213, 171), glint = Color3.fromRGB(252, 218, 146) },
	RobuxStarlight = { title = "STARLIGHT", edition = "NIGHT EDITION", ink = Color3.fromRGB(10, 18, 43), paper = Color3.fromRGB(36, 40, 97), foil = Color3.fromRGB(117, 232, 223), glint = Color3.fromRGB(235, 221, 255) },
}

local function coverShape(
	parent: GuiObject, name: string, x: number, y: number, width: number, height: number,
	color: Color3, rotation: number?, transparency: number?
): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.AnchorPoint = Vector2.new(0.5, 0.5)
	frame.Position = UDim2.fromScale(x, y)
	frame.Size = UDim2.fromScale(width, height)
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = transparency or 0
	frame.Rotation = rotation or 0
	frame.BorderSizePixel = 0
	frame.ZIndex = parent.ZIndex + 1
	frame.Parent = parent
	return frame
end

local function coverLine(parent: GuiObject, x: number, y: number, width: number, color: Color3, rotation: number?)
	coverShape(parent, "InkRule", x, y, width, 0.018, color, rotation)
end

local function coverRing(parent: GuiObject, x: number, y: number, width: number, height: number, color: Color3, dx: number)
	local ring = coverShape(parent, "EngravedRing", x, y, width, height, color, 0, 1)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = ring
	UIHelpers.addStroke(ring, color, dx, 0.08)
end

local function coverLabel(
	parent: Frame, name: string, text: string, y: number, width: number, height: number,
	maxSize: number, color: Color3, style: "display" | "heading" | "mono"
): TextLabel
	local title = UIHelpers.createLabel(parent, text, UDim2.fromScale(width, height), maxSize, style, color)
	title.Name = name
	title.AnchorPoint = Vector2.new(0.5, 0.5)
	title.Position = UDim2.fromScale(0.5, y)
	title.TextXAlignment = Enum.TextXAlignment.Center
	title.TextScaled = true
	title.ZIndex = parent.ZIndex + 2
	local bounds = Instance.new("UITextSizeConstraint")
	bounds.MinTextSize = 6
	bounds.MaxTextSize = maxSize
	bounds.Parent = title
	return title
end

local function drawPackMotif(canvas: Frame, packId: string?, cover: PackCover, small: boolean): ()
	local ink, foil, glint = cover.ink, cover.foil, cover.glint
	local stroke = if small then 1 else 2
	if packId == "Base" then
		local sun = coverShape(canvas, "StageSpot", 0.5, 0.40, 0.49, 0.36, foil, 0, 0.30)
		UIHelpers.addCorner(sun, 999)
		for index, angle in { -23, 23, 0 } do
			local x = if index == 1 then 0.35 elseif index == 2 then 0.65 else 0.5
			local ticket = coverShape(canvas, "DebutPhotocard", x, if index == 3 then 0.45 else 0.49,
				0.25, 0.35, if index == 3 then glint else foil, angle)
			UIHelpers.addCorner(ticket, if small then 2 else 5)
			coverShape(ticket, "PhotoWindow", 0.5, 0.44, 0.76, 0.66, ink, 0, 0.13)
			coverLine(ticket, 0.5, 0.85, 0.51, ink)
		end
	elseif packId == "Tier1" then
		coverRing(canvas, 0.50, 0.46, 0.66, 0.53, foil, stroke)
		coverRing(canvas, 0.50, 0.46, 0.52, 0.41, glint, stroke)
		for index, height in { 0.10, 0.20, 0.13, 0.36, 0.23, 0.30, 0.11 } do
			coverShape(canvas, "Equalizer", 0.22 + index * 0.07, 0.46, 0.032, height,
				if index % 2 == 0 then glint else foil)
		end
	elseif packId == "Tier2" then
		coverRing(canvas, 0.5, 0.46, 0.60, 0.49, foil, stroke)
		coverRing(canvas, 0.5, 0.46, 0.29, 0.49, foil, stroke)
		coverRing(canvas, 0.5, 0.46, 0.60, 0.22, foil, stroke)
		coverLine(canvas, 0.5, 0.49, 0.70, glint, -32)
		coverShape(canvas, "TourOrigin", 0.23, 0.61, 0.095, 0.067, glint, 45)
		coverShape(canvas, "TourDestination", 0.76, 0.34, 0.095, 0.067, glint, 45)
	elseif packId == "Tier3" then
		local plate = coverShape(canvas, "VaultPlate", 0.50, 0.47, 0.51, 0.37, glint, 45)
		UIHelpers.addStroke(plate, foil, stroke, 0)
		coverShape(canvas, "VaultInset", 0.50, 0.47, 0.40, 0.29, ink, 45)
		coverRing(canvas, 0.50, 0.47, 0.28, 0.22, foil, stroke)
		coverShape(canvas, "Lock", 0.50, 0.51, 0.095, 0.13, glint)
		local pin = coverShape(canvas, "LockPin", 0.50, 0.46, 0.13, 0.10, glint)
		UIHelpers.addCorner(pin, 999)
	elseif packId == "VIP" then
		coverLine(canvas, 0.38, 0.32, 0.25, foil, 55)
		coverLine(canvas, 0.62, 0.32, 0.25, foil, -55)
		local pass = coverShape(canvas, "BackstageCredential", 0.50, 0.50, 0.48, 0.33, glint, -9)
		UIHelpers.addCorner(pass, if small then 3 else 7)
		coverShape(pass, "PassPunch", 0.5, 0.14, 0.24, 0.08, ink)
		coverShape(pass, "CredentialBand", 0.50, 0.49, 1, 0.19, ink)
		for index, height in { 0.16, 0.10, 0.16, 0.16, 0.11 } do
			coverShape(pass, "CredentialCode", 0.26 + index * 0.082, 0.78, 0.038, height, ink)
		end
	else
		coverRing(canvas, 0.50, 0.45, 0.66, 0.52, foil, stroke)
		coverShape(canvas, "StarCore", 0.5, 0.45, 0.28, 0.22, glint, 45)
		coverShape(canvas, "StarSpire", 0.5, 0.45, 0.075, 0.54, glint)
		coverShape(canvas, "StarCrossbar", 0.5, 0.45, 0.58, 0.046, foil)
		for _, point in { Vector2.new(0.26, 0.28), Vector2.new(0.75, 0.28), Vector2.new(0.73, 0.64), Vector2.new(0.28, 0.65) } do
			coverShape(canvas, "SatelliteStar", point.X, point.Y, 0.061, 0.046, foil, 45)
		end
	end
end

function UIHelpers.createPackCover(parent: GuiObject, packId: string?, small: boolean): Frame
	local cover = (if packId then PACK_COVERS[packId] else nil) or PACK_COVERS.RobuxStarlight
	local resolvedArtId = PacksConfig.resolveImageAssetId(packId, RunService:IsStudio())
	local customArtId = if resolvedArtId ~= "" then resolvedArtId else nil

	local canvas = Instance.new("Frame")
	canvas.Name = "PackCoverArt"
	canvas.BackgroundColor3 = Color3.new(1, 1, 1)
	canvas.BackgroundTransparency = 0
	canvas.BorderSizePixel = 0
	canvas.ZIndex = parent.ZIndex + 1
	canvas.Parent = parent

	UIHelpers.addCorner(canvas, if small then 6 else 10)
	UIHelpers.addStroke(canvas, cover.foil, 1, 0.15)

	local print = Instance.new("UIGradient")
	print.Rotation = 136
	print.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, cover.paper:Lerp(cover.foil, 0.26)),
		ColorSequenceKeypoint.new(0.36, cover.paper),
		ColorSequenceKeypoint.new(0.66, cover.ink),
		ColorSequenceKeypoint.new(1, cover.paper),
	})
	print.Parent = canvas

	coverShape(canvas, "CrimpTop", 0.5, 0.039, 0.94, 0.025, cover.glint, 0, 0.40)
	coverShape(canvas, "CrimpBottom", 0.5, 0.963, 0.94, 0.023, cover.foil, 0, 0.32)
	coverShape(canvas, "FoilLeft", 0.034, 0.50, 0.017, 0.82, cover.foil, 0, 0.42)
	coverShape(canvas, "FoilRight", 0.966, 0.50, 0.017, 0.82, cover.foil, 0, 0.50)

	drawPackMotif(canvas, packId, cover, small)
	coverLabel(canvas, "Label", "KPOP CARDS", 0.13, 0.83, 0.10, if small then 9 else 20, cover.glint, "heading")
	coverLine(canvas, 0.50, 0.734, 0.73, cover.foil)
	coverLabel(canvas, "EditionTitle", cover.title, 0.815, 0.88, 0.134, if small then 13 else 33, cover.glint, "display")
	if not small then
		coverLabel(canvas, "EditionSeries", cover.edition, 0.915, 0.88, 0.075, 14, cover.foil, "mono")
	end
	if customArtId then
		-- 2.03-preview: optional PNG art now sits above the native cover. When the texture is not
		-- available (Studio install without local pack textures) the native cover stays visible
		-- instead of an empty frame, matching production (imageAssetId = "").
		local art = Instance.new("ImageLabel")
		art.Name = "PackPngArt"
		art.Size = UDim2.fromScale(1, 1)
		art.BackgroundTransparency = 1
		art.ScaleType = Enum.ScaleType.Fit
		art.Image = customArtId
		art.ZIndex = canvas.ZIndex + 8
		art.Parent = canvas
	end
	return canvas
end


return UIHelpers
