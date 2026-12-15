--!strict
-- Global 10-minute Mutation Event Banner + Always-Visible Bottom Next-Mutation Countdown Pill.
-- Top pill appears when a Mutation Event is active; bottom pill sits cleanly above NavDock
-- showing the live MM:SS countdown and exact name/rarity of the next upcoming mutation.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

local LiveEventBanner = {}

local _trove: any = nil
local _state: any = nil
local _pill: Frame? = nil
local _stroke: UIStroke? = nil
local _accentBar: Frame? = nil
local _nameLabel: TextLabel? = nil
local _descLabel: TextLabel? = nil
local _timerBadge: Frame? = nil
local _timerLabel: TextLabel? = nil

-- Bottom always-visible next-mutation countdown pill
local _bottomPill: Frame? = nil
local _bottomStroke: UIStroke? = nil
local _bottomDot: Frame? = nil
local _bottomLabel: TextLabel? = nil
local _bottomTimerBadge: Frame? = nil
local _bottomTimerLabel: TextLabel? = nil

local _activeEndsAt = 0
local _activeShortLabel = ""
local _activeColor = Color3.fromRGB(255, 76, 176)
local _hasActiveEvent = false
local _nextEventAt = 0
local _nextShortLabel = "Mutação"
local _nextIsRare = false
local _nextColor = Color3.fromRGB(57, 217, 245)
local _pulseClock = 0
local _timerAccum = 0

local function formatMmSs(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	local mins = math.floor(s / 60)
	local secs = s % 60
	return string.format("%02d:%02d", mins, secs)
end

local function parseEventColor(colorTbl: any, fallback: Color3): Color3
	if type(colorTbl) == "table" and type(colorTbl.r) == "number" and type(colorTbl.g) == "number" and type(colorTbl.b) == "number" then
		return Color3.fromRGB(
			math.clamp(math.floor(colorTbl.r), 0, 255),
			math.clamp(math.floor(colorTbl.g), 0, 255),
			math.clamp(math.floor(colorTbl.b), 0, 255)
		)
	end
	return fallback
end

local _compactLandscape = false

local function layoutBottomPill(): ()
	local bp = _bottomPill
	if not bp then
		return
	end
	local cam = Workspace.CurrentCamera
	local w = if cam then cam.ViewportSize.X else 1280
	local h = if cam then cam.ViewportSize.Y else 720
	-- Same breakpoints as HudView: phones are < 760px wide or <= 470px tall.
	local isMobile = w < 760 or h <= 470
	_compactLandscape = isMobile and h <= 470 and w > h
	local pill = _pill
	if pill then
		-- Portrait phones keep row 2 (Sinergia | Praça/Palco) uncovered; desktop keeps the original slot.
		pill.Position = UDim2.new(0.5, 0, 0, if isMobile then 124 else 70)
		if _compactLandscape then
			pill.Visible = false -- the countdown pill below already shows "ATIVA: ..." in this mode
		end
	end
	if _compactLandscape then
		-- Under the economy pill (top-left) instead of over the 3D view and the touch controls.
		bp.AnchorPoint = Vector2.new(0, 0)
		bp.Position = UDim2.new(0, 8, 0, 60)
		return
	end
	-- Between 900px and 1040px, EconomyPill sits bottom-left (14..320), so anchor bottom-right cleanly
	if w >= 900 and w < 1040 then
		bp.AnchorPoint = Vector2.new(1, 1)
		bp.Position = UDim2.new(1, -14, 1, -78)
	else
		bp.AnchorPoint = Vector2.new(0.5, 1)
		bp.Position = UDim2.new(0.5, 0, 1, -78)
	end
end

local function updateTimerText(): ()
	local now = DateTime.now().UnixTimestamp
	local pill = _pill
	if pill then
		if _hasActiveEvent then
			local remaining = _activeEndsAt - now
			if _activeEndsAt > 0 and remaining <= 0 then
				_hasActiveEvent = false
				pill.Visible = false
			else
				pill.Visible = not _compactLandscape
				if _timerLabel then
					_timerLabel.Text = formatMmSs(math.max(0, remaining))
				end
			end
		else
			pill.Visible = false
		end
	end

	-- Update bottom always-visible mutation countdown pill
	local bp = _bottomPill
	if not bp then
		return
	end
	local accent = if _hasActiveEvent then _activeColor else _nextColor
	if _bottomStroke then
		_bottomStroke.Color = accent
	end
	if _bottomDot then
		_bottomDot.BackgroundColor3 = accent
	end
	if _bottomTimerBadge then
		_bottomTimerBadge.BackgroundColor3 = accent
	end

	if _hasActiveEvent then
		local rem = math.max(0, _activeEndsAt - now)
		if _bottomLabel then
			_bottomLabel.Text = string.format("⚡ ATIVA: %s  •  Próx: %s", _activeShortLabel, _nextShortLabel)
			_bottomLabel.TextColor3 = accent
		end
		if _bottomTimerLabel then
			_bottomTimerLabel.Text = formatMmSs(rem)
		end
		bp.Visible = true
	elseif _nextEventAt > 0 then
		local waitSec = math.max(0, _nextEventAt - now)
		if _bottomLabel then
			local prefix = if _nextIsRare then "★ PRÓXIMA RARA: " else "PRÓXIMA MUTAÇÃO: "
			_bottomLabel.Text = prefix .. _nextShortLabel
			_bottomLabel.TextColor3 = if _nextIsRare then accent else UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
		end
		if _bottomTimerLabel then
			_bottomTimerLabel.Text = formatMmSs(waitSec)
		end
		bp.Visible = true
	else
		bp.Visible = false
	end
end

local function refresh(): ()
	if not _state then
		return
	end
	local snap = _state.getSnapshot()
	local liveEvent = if snap and type(snap.liveEvent) == "table" then snap.liveEvent else nil
	local active = if liveEvent and type(liveEvent.activeEvent) == "table" then liveEvent.activeEvent else nil
	local nextEv = if liveEvent and type(liveEvent.nextEvent) == "table" then liveEvent.nextEvent else nil
	local nextAt = if liveEvent and type(liveEvent.nextEventAt) == "number" then liveEvent.nextEventAt else 0

	_nextEventAt = nextAt
	if nextEv then
		_nextShortLabel = if type(nextEv.shortLabel) == "string" and nextEv.shortLabel ~= ""
			then nextEv.shortLabel
			elseif type(nextEv.name) == "string" then nextEv.name
			else "Mutação"
		_nextIsRare = nextEv.isRare == true
		_nextColor = parseEventColor(nextEv.color, UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan))
	else
		_nextShortLabel = "Evento de Mutação"
		_nextIsRare = false
		_nextColor = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
	end

	local now = DateTime.now().UnixTimestamp
	local endsAt = if active and type(active.endsAt) == "number" then active.endsAt else 0
	if active and (endsAt == 0 or endsAt > now) then
		_hasActiveEvent = true
		_activeEndsAt = endsAt
		_activeColor = parseEventColor(active.color, UIHelpers.rgbToColor3(UITheme.COLORS.accentPink))
		_activeShortLabel = if type(active.shortLabel) == "string" and active.shortLabel ~= ""
			then active.shortLabel
			elseif type(active.name) == "string" then active.name
			else "Evento"

		if _stroke then
			_stroke.Color = _activeColor
		end
		if _accentBar then
			_accentBar.BackgroundColor3 = _activeColor
		end
		if _nameLabel then
			_nameLabel.Text = if type(active.name) == "string" then active.name else "EVENTO DE MUTAÇÃO"
			_nameLabel.TextColor3 = _activeColor
		end
		if _descLabel then
			_descLabel.Text = if type(active.description) == "string" then active.description else ""
		end
		if _timerBadge then
			_timerBadge.BackgroundColor3 = _activeColor
		end
	else
		_hasActiveEvent = false
		_activeEndsAt = 0
	end

	updateTimerText()
end

function LiveEventBanner.init(stateController: any): ()
	_state = stateController
	_trove = Trove.new()
	_hasActiveEvent = false
	_activeEndsAt = 0
	_nextEventAt = 0
	_pulseClock = 0
	_timerAccum = 0

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = UIHelpers.createScreenGui(playerGui, "KpopLiveEventBannerGui", UITheme.Z_INDEX.hud + 2)
	_trove:Add(gui)

	-- 1) Top Active Mutation Event Banner (visible while event is running)
	local pill = Instance.new("Frame")
	pill.Name = "LiveEventPill"
	pill.AnchorPoint = Vector2.new(0.5, 0)
	pill.Position = UDim2.new(0.5, 0, 0, 70)
	pill.Size = UDim2.new(0.90, 0, 0, 42)
	pill.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary)
	pill.BackgroundTransparency = 0.06
	pill.BorderSizePixel = 0
	pill.Visible = false
	pill.Parent = gui
	UIHelpers.addCorner(pill, UITheme.RADIUS.pill)

	local sizeLimit = Instance.new("UISizeConstraint")
	sizeLimit.MaxSize = Vector2.new(480, 44)
	sizeLimit.MinSize = Vector2.new(260, 38)
	sizeLimit.Parent = pill

	_stroke = UIHelpers.addStroke(pill, UIHelpers.rgbToColor3(UITheme.COLORS.accentPink), 1.6, 0.12)
	_pill = pill

	local accentBar = Instance.new("Frame")
	accentBar.Name = "AccentDot"
	accentBar.AnchorPoint = Vector2.new(0, 0.5)
	accentBar.Position = UDim2.new(0, 12, 0.5, 0)
	accentBar.Size = UDim2.fromOffset(8, 22)
	accentBar.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.accentPink)
	accentBar.BorderSizePixel = 0
	accentBar.Parent = pill
	UIHelpers.addCorner(accentBar, UITheme.RADIUS.pill)
	_accentBar = accentBar

	local textWrap = Instance.new("Frame")
	textWrap.Name = "TextWrap"
	textWrap.BackgroundTransparency = 1
	textWrap.Position = UDim2.fromOffset(28, 3)
	textWrap.Size = UDim2.new(1, -108, 1, -6)
	textWrap.Parent = pill

	local nameLbl = UIHelpers.createLabel(
		textWrap,
		"EVENTO DE MUTAÇÃO",
		UDim2.new(1, 0, 0, 19),
		UITheme.TEXT_SIZES.sm,
		"display",
		UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
	)
	nameLbl.Name = "EventName"
	_nameLabel = nameLbl

	local descLbl = UIHelpers.createLabel(
		textWrap,
		"",
		UDim2.new(1, 0, 0, 15),
		UITheme.TEXT_SIZES.xs,
		"body",
		UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	)
	descLbl.Name = "EventDesc"
	descLbl.Position = UDim2.fromOffset(0, 19)
	_descLabel = descLbl

	local timerBadge = Instance.new("Frame")
	timerBadge.Name = "TimerBadge"
	timerBadge.AnchorPoint = Vector2.new(1, 0.5)
	timerBadge.Position = UDim2.new(1, -8, 0.5, 0)
	timerBadge.Size = UDim2.fromOffset(68, 28)
	timerBadge.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.accentPink)
	timerBadge.BorderSizePixel = 0
	timerBadge.Parent = pill
	UIHelpers.addCorner(timerBadge, UITheme.RADIUS.pill)
	_timerBadge = timerBadge

	local timerLbl = UIHelpers.createLabel(
		timerBadge,
		"00:00",
		UDim2.fromScale(1, 1),
		UITheme.TEXT_SIZES.sm,
		"mono",
		UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary)
	)
	timerLbl.Name = "TimerText"
	timerLbl.TextXAlignment = Enum.TextXAlignment.Center
	_timerLabel = timerLbl

	-- 2) Bottom Always-Visible Next-Mutation Timer Pill (right above NavDock)
	local bottomPill = Instance.new("Frame")
	bottomPill.Name = "NextMutationTimerPill"
	bottomPill.AnchorPoint = Vector2.new(0.5, 1)
	bottomPill.Position = UDim2.new(0.5, 0, 1, -78)
	bottomPill.Size = UDim2.new(0.86, 0, 0, 32)
	bottomPill.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary)
	bottomPill.BackgroundTransparency = 0.06
	bottomPill.BorderSizePixel = 0
	bottomPill.Visible = false
	bottomPill.Parent = gui
	UIHelpers.addCorner(bottomPill, UITheme.RADIUS.pill)

	local bLim = Instance.new("UISizeConstraint")
	bLim.MaxSize = Vector2.new(350, 34)
	bLim.MinSize = Vector2.new(230, 30)
	bLim.Parent = bottomPill

	_bottomStroke = UIHelpers.addStroke(bottomPill, UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan), 1.5, 0.18)
	_bottomPill = bottomPill

	local bDot = Instance.new("Frame")
	bDot.Name = "StatusDot"
	bDot.AnchorPoint = Vector2.new(0, 0.5)
	bDot.Position = UDim2.new(0, 10, 0.5, 0)
	bDot.Size = UDim2.fromOffset(8, 8)
	bDot.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
	bDot.BorderSizePixel = 0
	bDot.Parent = bottomPill
	UIHelpers.addCorner(bDot, UITheme.RADIUS.pill)
	_bottomDot = bDot

	local bLabel = UIHelpers.createLabel(
		bottomPill,
		"PRÓXIMA MUTAÇÃO: ...",
		UDim2.new(1, -92, 1, 0),
		12,
		"display",
		UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	)
	bLabel.Name = "NextMutationLabel"
	bLabel.Position = UDim2.fromOffset(24, 0)
	bLabel.TextTruncate = Enum.TextTruncate.AtEnd
	_bottomLabel = bLabel

	local bTimerBadge = Instance.new("Frame")
	bTimerBadge.Name = "BottomTimerBadge"
	bTimerBadge.AnchorPoint = Vector2.new(1, 0.5)
	bTimerBadge.Position = UDim2.new(1, -5, 0.5, 0)
	bTimerBadge.Size = UDim2.fromOffset(58, 22)
	bTimerBadge.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
	bTimerBadge.BorderSizePixel = 0
	bTimerBadge.Parent = bottomPill
	UIHelpers.addCorner(bTimerBadge, UITheme.RADIUS.pill)
	_bottomTimerBadge = bTimerBadge

	local bTimerLbl = UIHelpers.createLabel(
		bTimerBadge,
		"10:00",
		UDim2.fromScale(1, 1),
		12,
		"mono",
		UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary)
	)
	bTimerLbl.Name = "BottomTimerText"
	bTimerLbl.TextXAlignment = Enum.TextXAlignment.Center
	_bottomTimerLabel = bTimerLbl

	layoutBottomPill()
	local cam = Workspace.CurrentCamera
	if cam then
		_trove:Connect(cam:GetPropertyChangedSignal("ViewportSize"), layoutBottomPill)
	end

	_trove:Add(_state.subscribe("liveEvent", refresh))
	_trove:Add(_state.subscribe("snapshot", refresh))
	_trove:Connect(RunService.RenderStepped, function(dt: number)
		_pulseClock += dt
		if _hasActiveEvent and _stroke then
			_stroke.Transparency = 0.10 + (0.24 * (0.5 + 0.5 * math.sin(_pulseClock * 3.8)))
		end
		if _bottomStroke then
			local pulseSpeed = if _hasActiveEvent or _nextIsRare then 3.2 else 1.4
			_bottomStroke.Transparency = 0.14 + (0.22 * (0.5 + 0.5 * math.sin(_pulseClock * pulseSpeed)))
		end
		_timerAccum += dt
		if _timerAccum >= 0.25 then
			_timerAccum = 0
			updateTimerText()
		end
	end)

	refresh()
end

function LiveEventBanner.destroy(): ()
	_hasActiveEvent = false
	_activeEndsAt = 0
	_nextEventAt = 0
	_pill = nil
	_stroke = nil
	_accentBar = nil
	_nameLabel = nil
	_descLabel = nil
	_timerBadge = nil
	_timerLabel = nil
	_bottomPill = nil
	_bottomStroke = nil
	_bottomDot = nil
	_bottomLabel = nil
	_bottomTimerBadge = nil
	_bottomTimerLabel = nil
	_state = nil
	if _trove then
		_trove:Clean()
		_trove = nil
	end
end

return LiveEventBanner
