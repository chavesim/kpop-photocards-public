--!strict
-- Strictly virtualized K-pop Photocard Inventory View.
-- Reuses a fixed pool of 28 CardWidget cells (within 28-32 cap) and clears .Image = ""
-- on every unused/offscreen cell and on close to stay far below Mobile RAM limits.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local InventoryRules = require(Shared:WaitForChild("Rules"):WaitForChild("InventoryRules"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local CardDetailDrawer = require(script.Parent:WaitForChild("CardDetailDrawer"))
local CardRenderer = require(script.Parent:WaitForChild("CardRenderer"))
local InventoryToolbar = require(script.Parent:WaitForChild("InventoryToolbar"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

type CardInstance = Types.CardInstance

local POOL_SIZE = 28 -- Strictly 28-32 reused cells (4 cols x 7 rows)
local GAP_PX = 10

local InventoryView = {}

local _trove: any = nil
local _net: any = nil
local _state: any = nil
local _shell: UIHelpers.ModalShell? = nil
local _scroll: ScrollingFrame? = nil
local _emptyLabel: TextLabel? = nil
local _toolbar: InventoryToolbar.ToolbarHandle? = nil
local _pool: { CardRenderer.CardWidget } = {}
local _poolBoundUids: { [number]: string? } = {}
local _filtered: { CardInstance } = {}
local _lastStartRow = -999

local function onBrokenAsset(defId: number, assetId: string): ()
	if _state and _state.recordBrokenAsset(defId, assetId) and _net then
		_net.sendIntent(Remotes.IntentTypes.ReportBrokenAsset, { defId = defId, assetId = assetId })
	end
end

local function clearPoolImages(): ()
	for i = 1, #_pool do
		_poolBoundUids[i] = nil
		CardRenderer.clearWidget(_pool[i])
	end
	_lastStartRow = -999
end

local function getCellMetrics(scroll: ScrollingFrame): (number, number, number, number, number)
	local width = math.max(60, scroll.AbsoluteWindowSize.X - 10)
	local columns = math.clamp(math.floor((width + GAP_PX) / 128), 2, 5)
	local cardWidth = math.min(160, math.floor((width - GAP_PX * (columns - 1)) / columns))
	local cardHeight = math.floor(cardWidth / UITheme.CARD_ASPECT_RATIO)
	local inset = math.max(0, math.floor((width - (columns * cardWidth + (columns - 1) * GAP_PX)) / 2))
	return columns, cardWidth, cardHeight, cardHeight + GAP_PX, inset
end

local function renderVisibleWindow(force: boolean): ()
	local shell = _shell
	local scroll = _scroll
	if not shell or not scroll or not shell.gui.Enabled then
		return
	end
	local columns, cellW, cellH, rowStride, inset = getCellMetrics(scroll)
	local totalRows = math.max(1, math.ceil(#_filtered / columns))
	scroll.CanvasSize = UDim2.fromOffset(0, totalRows * rowStride + GAP_PX)

	local startRow = math.max(0, math.floor(scroll.CanvasPosition.Y / math.max(1, rowStride)) - 1)
	if not force and startRow == _lastStartRow then
		return
	end
	_lastStartRow = startRow

	local startIndex = startRow * columns + 1
	local snap = _state.getSnapshot()
	local equippedSet: { [string]: boolean } = {}
	if snap and snap.equippedSlots then
		for _, uid in snap.equippedSlots do
			equippedSet[uid] = true
		end
	end

	for poolIdx = 1, #_pool do
		local dataIdx = startIndex + poolIdx - 1
		local card = _filtered[dataIdx]
		local widget = _pool[poolIdx]
		if card then
			local zeroIdx = dataIdx - 1
			local row = math.floor(zeroIdx / columns)
			local col = zeroIdx % columns
			widget.root.Size = UDim2.fromOffset(cellW, cellH)
			widget.root.Position = UDim2.fromOffset(inset + col * (cellW + GAP_PX), row * rowStride)
			_poolBoundUids[poolIdx] = card.uid
			CardRenderer.renderCard(widget, card, { isEquipped = equippedSet[card.uid] == true })
		else
			_poolBoundUids[poolIdx] = nil
			CardRenderer.clearWidget(widget)
		end
	end
end

local function rebuildFiltered(): ()
	local snap = if _state then _state.getSnapshot() else nil
	local toolbar = _toolbar
	if not snap or not toolbar then
		return
	end
	local filter, sortKey = toolbar.getFilterAndSort()
	_filtered = InventoryRules.filterAndSortCards(snap.cards, snap.equippedSlots, filter, sortKey, false)

	local totalOwned = 0
	for _ in snap.cards do
		totalOwned += 1
	end
	toolbar.updateSummary(totalOwned, snap.inventoryCap, #_filtered)
	if _emptyLabel then
		if #_filtered == 0 then
			_emptyLabel.Text = if totalOwned == 0
				then "Sua coleção começa aqui.\nAbra um Debut Pack na loja para receber sua primeira carta."
				else "Nenhuma carta encontrada.\nExperimente outro nome ou ajuste os filtros."
			_emptyLabel.Visible = true
		else
			_emptyLabel.Visible = false
		end
	end
	renderVisibleWindow(true)
end

function InventoryView.init(netController: any, stateController: any): ()
	_net = netController
	_state = stateController
	_trove = Trove.new()
	CardDetailDrawer.init(netController, stateController)

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local shell = UIHelpers.createModalShell(playerGui, "KpopInventoryGui", "Minhas cartas", UITheme.Z_INDEX.modal, function()
		InventoryView.close()
	end)
	_shell = shell
	_trove:Add(shell.gui)

	_toolbar = InventoryToolbar.build(shell.content, netController, _trove, rebuildFiltered)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "VirtualGrid"
	scroll.Position = UDim2.fromOffset(0, 106)
	scroll.Size = UDim2.new(1, 0, 1, -106)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 6
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.Parent = shell.content
	_scroll = scroll

	local emptyLbl = UIHelpers.createLabel(
		shell.content,
		"",
		UDim2.new(0.86, 0, 0, 80),
		UITheme.TEXT_SIZES.md,
		"heading",
		UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
	)
	emptyLbl.AnchorPoint = Vector2.new(0.5, 0.5)
	emptyLbl.Position = UDim2.new(0.5, 0, 0.5, 48)
	emptyLbl.TextXAlignment = Enum.TextXAlignment.Center
	emptyLbl.TextYAlignment = Enum.TextYAlignment.Center
	emptyLbl.TextWrapped = true
	emptyLbl.Visible = false
	_emptyLabel = emptyLbl

	for i = 1, POOL_SIZE do
		local widget = CardRenderer.createCardWidget(scroll, {
			interactive = true,
			compact = true,
			onBrokenAsset = onBrokenAsset,
		})
		widget.root.Visible = false
		if widget.clickButton then
			_trove:Connect(widget.clickButton.Activated, function()
				local uid = _poolBoundUids[i]
				if uid then
					CardDetailDrawer.open(uid)
				end
			end)
		end
		_pool[i] = widget
	end

	_trove:Connect(scroll:GetPropertyChangedSignal("CanvasPosition"), function()
		renderVisibleWindow(false)
	end)
	_trove:Connect(scroll:GetPropertyChangedSignal("AbsoluteSize"), function()
		renderVisibleWindow(true)
	end)
	for _, key in { "cards", "slots", "entitlements", "snapshot" } do
		_trove:Add(_state.subscribe(key, rebuildFiltered))
	end
end

function InventoryView.open(): ()
	if _shell then
		_shell.gui.Enabled = true
		rebuildFiltered()
	end
end

function InventoryView.close(): ()
	CardDetailDrawer.close()
	clearPoolImages()
	if _shell then
		_shell.gui.Enabled = false
	end
end

function InventoryView.isOpen(): boolean
	return _shell ~= nil and _shell.gui.Enabled
end

function InventoryView.destroy(): ()
	CardDetailDrawer.destroy()
	clearPoolImages()
	if _trove then
		_trove:Clean()
		_trove = nil
	end
end

return InventoryView
