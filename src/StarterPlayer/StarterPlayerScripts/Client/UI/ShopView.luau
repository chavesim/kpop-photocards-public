--!strict
-- Packs & Game Passes Shop modal for Kpop Cards.
-- Lists PacksConfig with exact odds via RngRules.computeExactOdds, PolicyGate compliance,
-- VIP & KillSwitch checks, plus all 10 V1.1 Game Passes in the Passes tab.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local PacksConfig = require(Shared:WaitForChild("Config"):WaitForChild("PacksConfig"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local ProgressionRules = require(Shared:WaitForChild("Rules"):WaitForChild("ProgressionRules"))
local RngRules = require(Shared:WaitForChild("Rules"):WaitForChild("RngRules"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local ShopOddsModal = require(script.Parent:WaitForChild("ShopOddsModal"))
local ShopPassesList = require(script.Parent:WaitForChild("ShopPassesList"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

export type ShopTab = "packs" | "passes"

local ShopView = {}

local _trove: any = nil
local _net: any = nil
local _state: any = nil
local _shell: UIHelpers.ModalShell? = nil
local _scroll: ScrollingFrame? = nil
local _packsTabBtn: TextButton? = nil
local _passesTabBtn: TextButton? = nil
local _activeTab: ShopTab = "packs"

local function clearList(scroll: ScrollingFrame): ()
	for _, ch in scroll:GetChildren() do
		if not ch:IsA("UIListLayout") then
			ch:Destroy()
		end
	end
end

local function formatCompactOdds(packId: string, luckMult: number, disabledIds: { [string]: boolean }?): string
	local odds = RngRules.computeExactOdds(packId, luckMult, disabledIds)
	if not odds then
		return ""
	end
	local parts: { string } = {}
	for _, entry in odds.rarities do
		if entry.percentage >= 0.01 then
			table.insert(parts, string.format("%s %.1f%%", string.sub(entry.id, 1, 3), entry.percentage))
		end
	end
	return table.concat(parts, " • ") .. string.format(" | Mut %.0f%%", odds.mutationChance * 100)
end

local function renderPacksTab(scroll: ScrollingFrame): ()
	local snap = _state.getSnapshot()
	if not snap then
		return
	end
	local luckMult = _state.getEarnedPackLuckMultiplier()
	local maintenance = snap.killSwitches ~= nil and snap.killSwitches.MaintenanceMode == true
	local frozen = maintenance or (snap.killSwitches ~= nil and snap.killSwitches.FreezePackOpening == true)
	local disabledIds = if snap.killSwitches then snap.killSwitches.DisableCardIds else nil
	local autoSkip = snap.settings ~= nil
		and snap.settings.autoSkip == true
		and snap.entitlements ~= nil
		and snap.entitlements.AutoSkip == true

	local progression = if type((snap :: any).progression) == "table" then (snap :: any).progression else nil
	local pityCount = if progression and type(progression.pityCount) == "number" then math.max(0, math.floor(progression.pityCount)) else 0
	local epicIn, legIn = ProgressionRules.getPacksUntilPity(pityCount)

	local liveEvent = if type((snap :: any).liveEvent) == "table" then (snap :: any).liveEvent else nil
	local activeEvent = if liveEvent and type(liveEvent.activeEvent) == "table" then liveEvent.activeEvent else nil
	local featuredMutId: any = nil
	local featuredMutBoost = 1.0
	if activeEvent then
		local endsAt = if type(activeEvent.endsAt) == "number" then activeEvent.endsAt else 0
		if endsAt == 0 or endsAt > DateTime.now().UnixTimestamp then
			if type(activeEvent.featuredMutationId) == "string" and type(activeEvent.featuredMutationBoost) == "number" and activeEvent.featuredMutationBoost > 1 then
				featuredMutId = activeEvent.featuredMutationId
				featuredMutBoost = activeEvent.featuredMutationBoost
			end
		end
	end

	-- Compact Pity & Live Event status bar at top of Packs tab
	local statusBar = Instance.new("Frame")
	statusBar.Name = "PityAndEventBar"
	statusBar.Size = UDim2.new(1, -8, 0, 0)
	statusBar.AutomaticSize = Enum.AutomaticSize.Y
	statusBar.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	statusBar.BorderSizePixel = 0
	statusBar.LayoutOrder = 0
	statusBar.Parent = scroll
	UIHelpers.addCorner(statusBar, UITheme.RADIUS.md)
	UIHelpers.addStroke(
		statusBar,
		UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan),
		1.5,
		0.25
	)
	UIHelpers.addPadding(statusBar, 6, 12, 6, 12)

	local pityText = string.format("Garantia em: %d para Épica+   •   %d para Lendária+", epicIn, legIn)
	if legIn == 1 then
		pityText = "Próximo pacote garante Lendária ou superior"
	elseif epicIn == 1 then
		pityText = string.format("Próximo pacote garante Épica+   •   Lendária+ em %d", legIn)
	end
	local pityLbl = UIHelpers.createLabel(
		statusBar,
		pityText,
		UDim2.new(1, 0, 0, 20),
		UITheme.TEXT_SIZES.xs,
		"mono",
		UIHelpers.rgbToColor3(if legIn == 1 or epicIn == 1 then UITheme.COLORS.accentGold else UITheme.COLORS.accentCyan)
	)
	pityLbl.Name = "PityLabel"

	local howToEarn = UIHelpers.createLabel(
		statusBar, "Colete renda no palco para liberar pacotes. Conta 1 coleta a cada 30s.",
		UDim2.new(1, 0, 0, 22), UITheme.TEXT_SIZES.xs, "body", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
	)
	howToEarn.Name = "PackProgressHint"
	howToEarn.Position = UDim2.fromOffset(0, 22)
	howToEarn.TextWrapped = true
	-- Grow to as many lines as the phone width needs instead of clipping the explanation.
	howToEarn.Size = UDim2.new(1, 0, 0, 0)
	howToEarn.AutomaticSize = Enum.AutomaticSize.Y

	local packs = PacksConfig.getAllOrdered()
	local columnCount = if scroll.AbsoluteWindowSize.X >= 700 then 2 else 1
	local viewport = workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize or Vector2.new(1280, 720)
	-- Short screens (landscape phones) must show the claim button without scrolling, even on the first
	-- render when the scroll frame has not been measured yet.
	local compact = (scroll.AbsoluteSize.Y > 0 and scroll.AbsoluteSize.Y < 260) or (viewport.Y > 0 and viewport.Y <= 470)
	local rowHeight = if compact then 136 else 164
	local isNewCollector = (tonumber(snap.totalPacksOpened) or 0) == 0
		and (type(snap.cards) ~= "table" or next(snap.cards) == nil)
	if isNewCollector then
		local debutRemaining = _state.getRemainingPackCollections("Base")
		if frozen then
			howToEarn.Text = "Abertura pausada."
		elseif debutRemaining == 0 then
			howToEarn.Text = "Abra o Debut grátis para colocar a primeira carta no álbum."
		end
		if compact then
			-- Local first-run layout only: the pack and claim action come before the general info.
			statusBar.LayoutOrder = 2
		end
	end
	local gap = 10
	local rowCount = math.ceil(#packs / columnCount)
	local catalog = Instance.new("Frame")
	catalog.Name = "PackCatalog"
	catalog.Size = UDim2.new(1, -8, 0, rowCount * rowHeight + math.max(0, rowCount - 1) * gap)
	catalog.BackgroundTransparency = 1
	catalog.LayoutOrder = 1
	catalog.Parent = scroll
	local grid = Instance.new("UIGridLayout")
	grid.FillDirectionMaxCells = columnCount
	grid.CellPadding = UDim2.fromOffset(gap, gap)
	grid.CellSize = UDim2.new(1 / columnCount, -gap * (columnCount - 1) / columnCount, 0, rowHeight)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = catalog

	for _, pack in packs do
		local card = Instance.new("Frame")
		card.Name = "Pack_" .. pack.id
		card.Size = UDim2.new(1, -8, 0, 164)
		card.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
		card.BorderSizePixel = 0
		card.LayoutOrder = pack.sortOrder
		card.Parent = catalog
		UIHelpers.addCorner(card, UITheme.RADIUS.md)
		local isDebut = isNewCollector and pack.id == "Base"
		UIHelpers.addStroke(card, UIHelpers.rgbToColor3(
			if isDebut then pack.accentColor else UITheme.COLORS.borderSubtle
		), if isDebut then 2 else 1, 0.18)
		UIHelpers.addPadding(card, 9, 14, 9, 14)

		local artWidth = if compact then 58 else 72
		local infoInset = artWidth + 14
		local foil = UIHelpers.createPackCover(card, pack.id, true)
		foil.Position = UDim2.fromOffset(0, 0)
		foil.Size = UDim2.fromOffset(artWidth, if compact then 76 else 96)

		local title = UIHelpers.createLabel(card, pack.displayName, UDim2.new(1, -infoInset, 0, 25), UITheme.TEXT_SIZES.md, "display")
		title.Position = UDim2.fromOffset(infoInset, 0)
		title.TextTruncate = Enum.TextTruncate.AtEnd

		local desc = UIHelpers.createLabel(card, (if isDebut then "Resgate sua primeira carta e comece a coleção." else pack.description), UDim2.new(1, -infoInset, 0, 37), UITheme.TEXT_SIZES.xs, "body", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
		desc.Position = UDim2.fromOffset(infoInset, 25)
		desc.TextWrapped = true

		local oddsLine = UIHelpers.createLabel(card, formatCompactOdds(pack.id, luckMult, disabledIds), UDim2.new(1, -infoInset, 0, 30), 11, "mono", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
		oddsLine.Position = UDim2.fromOffset(infoInset, 59)
		oddsLine.TextWrapped = true
		oddsLine.Visible = not compact

		UIHelpers.createButton({
			parent = card,
			name = "OddsBtn",
			text = "Ver chances",
			size = UDim2.fromOffset(94, 44),
			position = UDim2.fromScale(0, 1),
			anchorPoint = Vector2.new(0, 1),
			bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated),
			textSize = UITheme.TEXT_SIZES.xs,
			onClick = function()
				ShopOddsModal.open(pack.id, luckMult, disabledIds, featuredMutId, featuredMutBoost)
			end,
		})

		local remaining = _state.getRemainingPackCollections(pack.id)
		local canBuy = not frozen and remaining == 0
		local buyText = if frozen then "Pausado"
			elseif remaining == nil then "Carregando..."
			elseif remaining == 0 then "Resgatar grátis"
			elseif remaining == 1 then "Falta 1 coleta"
			else string.format("Faltam %d coletas", remaining)

		local buyButton = UIHelpers.createButton({
			parent = card,
			name = "BuyBtn",
			text = buyText,
			size = UDim2.fromOffset(145, 44),
			textSize = UITheme.TEXT_SIZES.sm,
			position = UDim2.fromScale(1, 1),
			anchorPoint = Vector2.new(1, 1),
			bgColor = if canBuy then UIHelpers.rgbToColor3(pack.accentColor) else UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated),
			textColor = if canBuy then Color3.fromRGB(16, 16, 26) else UIHelpers.rgbToColor3(UITheme.COLORS.textMuted),
			onClick = function()
				if not canBuy then
					return
				end
				_net.sendIntent(Remotes.IntentTypes.OpenPack, { packId = pack.id, skipAnim = autoSkip })
			end,
		})
		if not canBuy then
			UIHelpers.setButtonState(buyButton, "disabled")
		end
	end
end

local function refresh(): ()
	local shell = _shell
	local scroll = _scroll
	if not shell or not scroll or not shell.gui.Enabled then
		return
	end
	if _packsTabBtn and _passesTabBtn then
		_packsTabBtn.BackgroundColor3 = if _activeTab == "packs"
			then UIHelpers.rgbToColor3(UITheme.COLORS.accentPink)
			else UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
		_passesTabBtn.BackgroundColor3 = if _activeTab == "passes"
			then UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
			else UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
		_passesTabBtn.TextColor3 = if _activeTab == "passes"
			then Color3.fromRGB(16, 18, 28)
			else UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	end
	clearList(scroll)
	if _activeTab == "packs" then
		renderPacksTab(scroll)
	else
		ShopPassesList.render(scroll, _net, _state)
	end
end

function ShopView.init(netController: any, stateController: any): ()
	_net = netController
	_state = stateController
	_trove = Trove.new()

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local shell = UIHelpers.createModalShell(playerGui, "KpopShopGui", "Loja de pacotes", UITheme.Z_INDEX.modal, function()
		ShopView.close()
	end)
	_shell = shell
	_trove:Add(shell.gui)

	local tabBar = Instance.new("Frame")
	tabBar.Name = "TabBar"
	tabBar.Size = UDim2.new(1, 0, 0, 48)
	tabBar.BackgroundTransparency = 1
	tabBar.Parent = shell.content
	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.Padding = UDim.new(0, 10)
	tabLayout.Parent = tabBar

	_packsTabBtn = UIHelpers.createButton({
		parent = tabBar,
		name = "PacksTab",
		text = "Pacotes",
		size = UDim2.new(0.50, -5, 0, 44),
		onClick = function()
			_activeTab = "packs"
			refresh()
		end,
	})
	_passesTabBtn = UIHelpers.createButton({
		parent = tabBar,
		name = "PassesTab",
		text = "Passes",
		size = UDim2.new(0.50, -5, 0, 44),
		onClick = function()
			_activeTab = "passes"
			refresh()
		end,
	})

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "ShopList"
	scroll.Position = UDim2.fromOffset(0, 56)
	scroll.Size = UDim2.new(1, 0, 1, -56)
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Parent = shell.content
	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 10)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = scroll
	_scroll = scroll
	local previousSize = scroll.AbsoluteSize
	_trove:Connect(scroll:GetPropertyChangedSignal("AbsoluteSize"), function()
		local currentSize = scroll.AbsoluteSize
		if currentSize ~= previousSize then
			previousSize = currentSize
			refresh()
		end
	end)

	for _, key in { "snapshot", "packProgress", "cards", "entitlements", "killSwitches", "settings", "progression", "liveEvent" } do
		_trove:Add(_state.subscribe(key, refresh))
	end
end

function ShopView.open(tab: ShopTab?): ()
	if tab then
		_activeTab = tab
	end
	if _shell then
		_shell.gui.Enabled = true
		refresh()
	end
end

function ShopView.close(): ()
	ShopOddsModal.close()
	if _shell then
		_shell.gui.Enabled = false
	end
end

function ShopView.isOpen(): boolean
	return _shell ~= nil and _shell.gui.Enabled
end

function ShopView.destroy(): ()
	ShopOddsModal.destroy()
	if _trove then
		_trove:Clean()
		_trove = nil
	end
end

return ShopView
