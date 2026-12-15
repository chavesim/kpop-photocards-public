--!strict
-- K-Pop Stage Synergy breakdown modal ("Sinergias do Palco").
-- Shows active Group Lineup, Bias All-Kill, Seoul Festival, and Lightstick Resonance combos,
-- progress toward the next unlockable combos, and a concise K-pop strategy guide.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local SynergyRules = require(Shared:WaitForChild("Rules"):WaitForChild("SynergyRules"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

local SynergyModalView = {}

local _trove: any = nil
local _state: any = nil
local _shell: UIHelpers.ModalShell? = nil
local _scroll: ScrollingFrame? = nil

local function categoryColor(cat: string): Color3
	if cat == "allkill" then
		return UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
	elseif cat == "festival" then
		return UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
	elseif cat == "resonance" then
		return Color3.fromRGB(150, 160, 255) -- periwinkle: readable as text and behind dark text (>= 7:1)
	end
	return Color3.fromRGB(120, 210, 255) -- ice blue: readable as text and behind dark text (>= 10:1)
end

local function clearList(scroll: ScrollingFrame): ()
	for _, ch in scroll:GetChildren() do
		if not ch:IsA("UIListLayout") then
			ch:Destroy()
		end
	end
end

local function addSectionHeader(parent: Instance, text: string, order: number, color: Color3): ()
	local lbl = UIHelpers.createLabel(parent, text, UDim2.new(1, -8, 0, 24), UITheme.TEXT_SIZES.sm, "display", color)
	lbl.LayoutOrder = order
end

local function render(): ()
	local shell = _shell
	local scroll = _scroll
	if not shell or not scroll or not shell.gui.Enabled or not _state then
		return
	end
	clearList(scroll)

	local report: SynergyRules.SynergyReport = _state.getStageSynergy()
	local order = 0
	local function nextOrder(): number
		order += 1
		return order
	end

	-- 1) Hero Multiplier Summary Card
	local hero = Instance.new("Frame")
	hero.Name = "SynergyHero"
	hero.Size = UDim2.new(1, -8, 0, 98)
	hero.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	hero.BorderSizePixel = 0
	hero.LayoutOrder = nextOrder()
	hero.Parent = scroll
	UIHelpers.addCorner(hero, UITheme.RADIUS.md)
	UIHelpers.addStroke(
		hero,
		UIHelpers.rgbToColor3(if report.totalBonusPct > 0 then UITheme.COLORS.accentGold else UITheme.COLORS.borderSubtle),
		2,
		0.2
	)
	UIHelpers.addPadding(hero, 12, 14, 12, 14)

	local multTitle = string.format(
		"★ Sinergia do Palco: +%d%%  (%.2fx Cash/s)",
		report.totalBonusPct,
		report.multiplier
	)
	UIHelpers.createLabel(
		hero,
		multTitle,
		UDim2.new(1, 0, 0, 28),
		UITheme.TEXT_SIZES.lg,
		"display",
		UIHelpers.rgbToColor3(if report.totalBonusPct > 0 then UITheme.COLORS.accentGold else UITheme.COLORS.textPrimary)
	)

	local subLine = string.format(
		"%d cards equipados  •  %d grupos  •  %d mutações%s",
		report.equippedCount,
		report.distinctGroups,
		report.mutatedCount,
		if report.isCapped then "  •  TETO MÁXIMO (+100%)" else ""
	)
	local subLbl = UIHelpers.createLabel(
		hero,
		subLine,
		UDim2.new(1, 0, 0, 20),
		UITheme.TEXT_SIZES.xs,
		"body",
		UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
	)
	subLbl.Position = UDim2.fromOffset(0, 30)

	local barTrack = Instance.new("Frame")
	barTrack.Size = UDim2.new(1, 0, 0, 12)
	barTrack.Position = UDim2.new(0, 0, 1, -14)
	barTrack.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary)
	barTrack.BorderSizePixel = 0
	barTrack.Parent = hero
	UIHelpers.addCorner(barTrack, UITheme.RADIUS.pill)

	local barFill = Instance.new("Frame")
	barFill.Size = UDim2.fromScale(math.clamp(report.totalBonusPct / SynergyRules.MAX_BONUS_PCT, 0, 1), 1)
	barFill.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.accentPink)
	barFill.BorderSizePixel = 0
	barFill.Parent = barTrack
	UIHelpers.addCorner(barFill, UITheme.RADIUS.pill)

	-- 2) Active Combos
	addSectionHeader(
		scroll,
		string.format("COMBOS ATIVOS (%d)", #report.activeCombos),
		nextOrder(),
		UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
	)

	if #report.activeCombos == 0 then
		local emptyCard = Instance.new("Frame")
		emptyCard.Size = UDim2.new(1, -8, 0, 56)
		emptyCard.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
		emptyCard.BorderSizePixel = 0
		emptyCard.LayoutOrder = nextOrder()
		emptyCard.Parent = scroll
		UIHelpers.addCorner(emptyCard, UITheme.RADIUS.md)
		UIHelpers.addPadding(emptyCard, 10, 12, 10, 12)
		local msg = UIHelpers.createLabel(
			emptyCard,
			"Equipe 2+ cards do mesmo grupo (ou 5 grupos diferentes) no seu palco para ativar bônus multiplicadores de Cash/s!",
			UDim2.fromScale(1, 1),
			UITheme.TEXT_SIZES.xs,
			"body",
			UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
		)
		msg.TextWrapped = true
	else
		for _, combo in report.activeCombos do
			local accent = categoryColor(combo.category)
			local row = Instance.new("Frame")
			row.Size = UDim2.new(1, -8, 0, 58)
			row.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
			row.BorderSizePixel = 0
			row.LayoutOrder = nextOrder()
			row.Parent = scroll
			UIHelpers.addCorner(row, UITheme.RADIUS.md)
			UIHelpers.addStroke(row, accent, 1.6, 0.25)
			UIHelpers.addPadding(row, 8, 12, 8, 12)

			UIHelpers.createLabel(row, combo.title, UDim2.new(1, -90, 0, 22), UITheme.TEXT_SIZES.md, "display", accent)
			local sub = UIHelpers.createLabel(row, combo.subtitle, UDim2.new(1, -90, 0, 18), UITheme.TEXT_SIZES.xs, "body", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
			sub.Position = UDim2.fromOffset(0, 22)

			local pill = UIHelpers.createLabel(row, string.format("+%d%%", combo.bonusPct), UDim2.fromOffset(76, 32), UITheme.TEXT_SIZES.md, "display", Color3.fromRGB(16, 18, 28))
			pill.AnchorPoint = Vector2.new(1, 0.5)
			pill.Position = UDim2.fromScale(1, 0.5)
			pill.BackgroundColor3 = accent
			pill.BackgroundTransparency = 0
			pill.TextXAlignment = Enum.TextXAlignment.Center
			UIHelpers.addCorner(pill, UITheme.RADIUS.sm)
		end
	end

	-- 3) Closest Next Goals
	if #report.nextGoals > 0 then
		addSectionHeader(scroll, "PRÓXIMOS COMBOS PARA DESBLOQUEAR", nextOrder(), UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan))
		for _, goal in report.nextGoals do
			local accent = categoryColor(goal.category)
			local row = Instance.new("Frame")
			row.Size = UDim2.new(1, -8, 0, 62)
			row.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
			row.BorderSizePixel = 0
			row.LayoutOrder = nextOrder()
			row.Parent = scroll
			UIHelpers.addCorner(row, UITheme.RADIUS.md)
			UIHelpers.addStroke(row, UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle), 1.2, 0.35)
			UIHelpers.addPadding(row, 8, 12, 8, 12)

			UIHelpers.createLabel(row, goal.title, UDim2.new(1, -135, 0, 22), UITheme.TEXT_SIZES.sm, "heading", UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary))
			local prog = UIHelpers.createLabel(
				row,
				string.format("%s  •  +%d%%", goal.progressText, goal.bonusPct),
				UDim2.fromOffset(130, 22),
				UITheme.TEXT_SIZES.xs,
				"mono",
				accent
			)
			prog.AnchorPoint = Vector2.new(1, 0)
			prog.Position = UDim2.fromScale(1, 0)
			prog.TextXAlignment = Enum.TextXAlignment.Right

			local track = Instance.new("Frame")
			track.Size = UDim2.new(1, 0, 0, 10)
			track.Position = UDim2.new(0, 0, 1, -12)
			track.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary)
			track.BorderSizePixel = 0
			track.Parent = row
			UIHelpers.addCorner(track, UITheme.RADIUS.pill)

			local fill = Instance.new("Frame")
			fill.Size = UDim2.fromScale(math.clamp(goal.current / math.max(1, goal.target), 0, 1), 1)
			fill.BackgroundColor3 = accent
			fill.BorderSizePixel = 0
			fill.Parent = track
			UIHelpers.addCorner(fill, UITheme.RADIUS.pill)
		end
	end

	-- 4) Concise Strategy Guide
	addSectionHeader(scroll, "COMO FUNCIONAM AS SINERGIAS", nextOrder(), UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
	local guide = Instance.new("Frame")
	guide.Size = UDim2.new(1, -8, 0, 108)
	guide.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary)
	guide.BorderSizePixel = 0
	guide.LayoutOrder = nextOrder()
	guide.Parent = scroll
	UIHelpers.addCorner(guide, UITheme.RADIUS.md)
	UIHelpers.addStroke(guide, UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle), 1.2, 0.4)
	UIHelpers.addPadding(guide, 10, 12, 10, 12)

	local guideText = table.concat({
		"• Lineup do Grupo: 2+ cards (+8%)  |  4+ cards (+20%)  |  6+ cards (+35%)",
		"• Bias All-Kill: 3+ membros diferentes do mesmo grupo (+15%)",
		"• Seoul Festival: 5+ grupos diferentes no palco (+15%)",
		"• Lightstick Resonance: 4+ cards com mutação no palco (+12%)  |  Teto: +100%",
	}, "\n")
	local gLbl = UIHelpers.createLabel(guide, guideText, UDim2.fromScale(1, 1), UITheme.TEXT_SIZES.xs, "body", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
	gLbl.TextWrapped = true
end

function SynergyModalView.init(stateController: any): ()
	_state = stateController
	_trove = Trove.new()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local shell = UIHelpers.createModalShell(playerGui, "KpopSynergyGui", "Sinergias do Palco", UITheme.Z_INDEX.modal, function()
		SynergyModalView.close()
	end)
	_shell = shell
	_trove:Add(shell.gui)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "SynergyList"
	scroll.Size = UDim2.fromScale(1, 1)
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Parent = shell.content
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll
	_scroll = scroll

	for _, key in { "snapshot", "slots", "cards" } do
		_trove:Add(_state.subscribe(key, render))
	end
end

function SynergyModalView.open(): ()
	if _shell then
		_shell.gui.Enabled = true
		render()
	end
end

function SynergyModalView.close(): ()
	if _shell then
		_shell.gui.Enabled = false
	end
end

function SynergyModalView.isOpen(): boolean
	return _shell ~= nil and _shell.gui.Enabled
end

function SynergyModalView.destroy(): ()
	if _trove then
		_trove:Clean()
		_trove = nil
	end
end

return SynergyModalView
