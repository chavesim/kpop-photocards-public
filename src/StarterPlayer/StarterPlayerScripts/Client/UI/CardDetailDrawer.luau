--!strict
-- Card Detail drawer for InventoryView.
-- Displays a 2:3 photocard preview (A001 Holo / non-Holo layout) and >=44px mobile-first actions:
-- Equip to Slot / Unequip, Lock-Bias toggle, Holo Shine toggle (client-only when Holo), and Sell.
-- Adapts cleanly between narrow portrait (360px stacked scroll) and wide landscape (2-column split).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest"))
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))
local MutationsConfig = require(Shared:WaitForChild("Config"):WaitForChild("MutationsConfig"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local EconomyRules = require(Shared:WaitForChild("Rules"):WaitForChild("EconomyRules"))
local TradeRules = require(Shared:WaitForChild("Rules"):WaitForChild("TradeRules"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))
local CardRenderer = require(script.Parent:WaitForChild("CardRenderer"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

type CardInstance = Types.CardInstance

local CardDetailDrawer = {}

local _net: any = nil
local _state: any = nil
local _shell: UIHelpers.ModalShell? = nil
local _scrollRoot: ScrollingFrame? = nil
local _previewHolder: Frame? = nil
local _rightCol: Frame? = nil
local _previewWidget: CardRenderer.CardWidget? = nil
local _infoLabel: TextLabel? = nil
local _slotPickerLabel: TextLabel? = nil
local _holoFxBtn: TextButton? = nil
local _equipBtn: TextButton? = nil
local _lockBtn: TextButton? = nil
local _sellBtn: TextButton? = nil
local _selectedUid: string? = nil
local _targetSlot = 1
local _unsubs: { () -> () } = {}

local function onBrokenAsset(defId: number, assetId: string): ()
	if _state and _state.recordBrokenAsset(defId, assetId) and _net then
		_net.sendIntent(Remotes.IntentTypes.ReportBrokenAsset, { defId = defId, assetId = assetId })
	end
end

local function findPreferredSlot(snap: Types.ClientSnapshot): number
	for i = 1, GameConfig.SLOTS_PER_PLOT do
		if not snap.equippedSlots[tostring(i)] then
			return i
		end
	end
	return 1
end

local function refreshHoloFxButton(isHolo: boolean): ()
	local btn = _holoFxBtn
	if not btn then
		return
	end
	btn.Visible = isHolo
	if not isHolo then
		return
	end
	local shineOn = CardRenderer.isHoloShineEnabled()
	btn.Text = if shineOn then "Brilho Holo: ON" else "Brilho Holo: OFF"
	btn.BackgroundColor3 = if shineOn
		then Color3.fromRGB(58, 66, 84)
		else Color3.fromRGB(36, 40, 52)
	btn.TextColor3 = Color3.fromRGB(242, 246, 252)
end

local function updateResponsiveLayout(): ()
	local shell = _shell
	local scrollRoot = _scrollRoot
	local previewHolder = _previewHolder
	local rightCol = _rightCol
	local widget = _previewWidget
	if not shell or not scrollRoot or not previewHolder or not rightCol or not widget then
		return
	end
	local width = shell.content.AbsoluteSize.X
	if width <= 0 then
		return
	end
	local isNarrow = width < 480
	if isNarrow then
		scrollRoot.ScrollingEnabled = true
		scrollRoot.ScrollBarThickness = 4
		local cardW = math.clamp(math.floor(width - 44), 184, 240)
		local cardH = math.floor(cardW / UITheme.CARD_ASPECT_RATIO)
		previewHolder.Position = UDim2.fromOffset(0, 0)
		previewHolder.Size = UDim2.new(1, -6, 0, cardH + 8)
		widget.root.Size = UDim2.fromOffset(cardW, cardH)
		rightCol.Position = UDim2.fromOffset(2, cardH + 16)
		rightCol.Size = UDim2.new(1, -10, 0, 390)
	else
		scrollRoot.ScrollingEnabled = false
		scrollRoot.ScrollBarThickness = 0
		scrollRoot.CanvasPosition = Vector2.zero
		previewHolder.Position = UDim2.fromScale(0, 0)
		previewHolder.Size = UDim2.new(0.42, -8, 1, 0)
		widget.root.Size = UDim2.fromScale(1, 1)
		rightCol.Position = UDim2.fromScale(0.44, 0)
		rightCol.Size = UDim2.fromScale(0.56, 1)
	end
end

local function renderSelected(): ()
	local shell = _shell
	local widget = _previewWidget
	local info = _infoLabel
	if not shell or not widget or not info or not shell.gui.Enabled then
		return
	end
	local snap = if _state then _state.getSnapshot() else nil
	local uid = _selectedUid
	local card: CardInstance? = if snap and uid then snap.cards[uid] else nil
	if not snap or not card then
		CardDetailDrawer.close()
		return
	end

	local def: any = AssetManifest.getCard(card.defId)
	if not def and card.meta and type(card.meta.display) == "table" then
		def = card.meta.display
	end
	local mut = MutationsConfig.get(card.mutationId)
	local eqSlot = _state.getEquippedSlotForCard(card.uid)
	local rate = EconomyRules.cardCashPerSec(card, def)
	local sellVal = EconomyRules.cardSellValue(card, def)
	local isExclusive = card.origin == "exclusive"

	shell.titleLabel.Text = if def then def.title else ("Card #" .. tostring(card.defId))
	CardRenderer.renderCard(widget, card, { isEquipped = eqSlot ~= nil, cashPerSec = rate })
	refreshHoloFxButton(card.mutationId == "Holo")

	local rarityLabel = if def then CardRenderer.getRaritySealLabel(def.rarity) else "-"
	local mutName = if mut then mut.displayName else card.mutationId
	local statusStr = if def and def.status == "RETIRED" then "RETIRED (Still Earns)" else "ACTIVE"
	info.Text = table.concat({
		string.format("Grupo: %s  |  Era: %s", if def then def.group else "-", if def then def.era else "-"),
		string.format("Conceito: %s  |  Raridade: %s", if def then def.concept else "-", rarityLabel),
		string.format("Mutação: %s (%.2fx)", mutName, if mut then mut.cashMultiplier else 1),
		string.format("Renda: %s/s  |  Venda: %s", UIHelpers.formatCash(rate), UIHelpers.formatCash(sellVal)),
		string.format("Status: %s  |  Trava: %s", statusStr, card.lockState),
		if eqSlot then string.format("Equipada no Palco #%02d", eqSlot) else "Não equipada no palco",
	}, "\n")

	if _slotPickerLabel then
		_slotPickerLabel.Text = string.format("Slot: #%02d", _targetSlot)
	end
	if _equipBtn then
		if isExclusive then
			_equipBtn.Text = "Carta Privada (Não vai ao palco)"
			_equipBtn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
			_equipBtn.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textMuted)
		elseif eqSlot then
			_equipBtn.Text = string.format("Retirar do Slot #%02d", eqSlot)
			_equipBtn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.warning)
			_equipBtn.TextColor3 = Color3.fromRGB(16, 18, 28)
		else
			_equipBtn.Text = string.format("Equipar no Slot #%02d", _targetSlot)
			_equipBtn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.success)
			_equipBtn.TextColor3 = Color3.fromRGB(16, 18, 28)
		end
	end
	if _lockBtn then
		local locked = card.lockState == "locked"
		_lockBtn.Text = if isExclusive then "Exclusiva (Protegida)" elseif locked then "Destravar Bias" else "Travar Bias"
		_lockBtn.BackgroundColor3 = if locked
			then UIHelpers.rgbToColor3(UITheme.COLORS.accentPurple)
			else UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
	end
	if _sellBtn then
		local canSell = TradeRules.canSell(card)
		_sellBtn.Text = if canSell then ("Vender " .. UIHelpers.formatCash(sellVal)) else "Intransferível / Não vendável"
		_sellBtn.BackgroundColor3 = if canSell
			then UIHelpers.rgbToColor3(UITheme.COLORS.danger)
			else UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
	end
	updateResponsiveLayout()
end

function CardDetailDrawer.init(netController: any, stateController: any): ()
	_net = netController
	_state = stateController
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local shell = UIHelpers.createModalShell(
		playerGui,
		"KpopCardDetailGui",
		"Detalhes da Photocard",
		UITheme.Z_INDEX.modal + 12,
		function()
			CardDetailDrawer.close()
		end
	)
	_shell = shell

	local scrollRoot = Instance.new("ScrollingFrame")
	scrollRoot.Name = "DetailScroll"
	scrollRoot.Size = UDim2.fromScale(1, 1)
	scrollRoot.CanvasSize = UDim2.fromOffset(0, 0)
	scrollRoot.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scrollRoot.ScrollingDirection = Enum.ScrollingDirection.Y
	scrollRoot.ScrollBarThickness = 4
	scrollRoot.BackgroundTransparency = 1
	scrollRoot.BorderSizePixel = 0
	scrollRoot.Parent = shell.content
	_scrollRoot = scrollRoot

	-- Card preview container
	local previewHolder = Instance.new("Frame")
	previewHolder.Name = "PreviewHolder"
	previewHolder.Size = UDim2.new(0.42, -8, 1, 0)
	previewHolder.BackgroundTransparency = 1
	previewHolder.Parent = scrollRoot
	_previewHolder = previewHolder

	local widget = CardRenderer.createCardWidget(previewHolder, {
		interactive = false,
		compact = false,
		showcase = true,
		onBrokenAsset = onBrokenAsset,
	})
	widget.root.AnchorPoint = Vector2.new(0.5, 0.5)
	widget.root.Position = UDim2.fromScale(0.5, 0.5)
	_previewWidget = widget

	-- Details + touch-friendly controls
	local right = Instance.new("Frame")
	right.Name = "DetailControls"
	right.Position = UDim2.fromScale(0.44, 0)
	right.Size = UDim2.fromScale(0.56, 1)
	right.BackgroundTransparency = 1
	right.Parent = scrollRoot
	_rightCol = right

	local rightList = Instance.new("UIListLayout")
	rightList.Padding = UDim.new(0, 8)
	rightList.SortOrder = Enum.SortOrder.LayoutOrder
	rightList.Parent = right

	_holoFxBtn = UIHelpers.createButton({
		parent = right,
		name = "DetailHoloShineBtn",
		text = "Brilho Holo: ON",
		size = UDim2.new(1, 0, 0, 44),
		bgColor = Color3.fromRGB(58, 66, 84),
		textColor = Color3.fromRGB(242, 246, 252),
		borderColor = Color3.fromRGB(168, 182, 204),
		borderTransparency = 0.25,
		textSize = UITheme.TEXT_SIZES.sm,
		layoutOrder = 1,
		onClick = function()
			CardRenderer.setHoloShineEnabled(not CardRenderer.isHoloShineEnabled())
		end,
	})
	if _holoFxBtn then
		_holoFxBtn.Visible = false
	end

	local info = UIHelpers.createLabel(right, "", UDim2.new(1, 0, 0, 128), UITheme.TEXT_SIZES.sm, "body", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
	info.TextWrapped = true
	info.TextYAlignment = Enum.TextYAlignment.Top
	info.LayoutOrder = 2
	_infoLabel = info

	-- Slot selector row (- / Slot # / +)
	local slotRow = Instance.new("Frame")
	slotRow.Size = UDim2.new(1, 0, 0, 44)
	slotRow.BackgroundTransparency = 1
	slotRow.LayoutOrder = 3
	slotRow.Parent = right

	UIHelpers.createButton({
		parent = slotRow,
		text = "- Slot",
		size = UDim2.fromOffset(72, 44),
		onClick = function()
			_targetSlot = if _targetSlot <= 1 then GameConfig.SLOTS_PER_PLOT else (_targetSlot - 1)
			renderSelected()
		end,
	})
	local slotLbl = UIHelpers.createLabel(slotRow, "Slot: #01", UDim2.new(1, -152, 1, 0), UITheme.TEXT_SIZES.sm, "mono")
	slotLbl.Position = UDim2.fromOffset(76, 0)
	slotLbl.TextXAlignment = Enum.TextXAlignment.Center
	_slotPickerLabel = slotLbl
	UIHelpers.createButton({
		parent = slotRow,
		text = "+ Slot",
		size = UDim2.fromOffset(72, 44),
		position = UDim2.fromScale(1, 0),
		anchorPoint = Vector2.new(1, 0),
		onClick = function()
			_targetSlot = if _targetSlot >= GameConfig.SLOTS_PER_PLOT then 1 else (_targetSlot + 1)
			renderSelected()
		end,
	})

	_equipBtn = UIHelpers.createButton({
		parent = right,
		text = "Equipar",
		size = UDim2.new(1, 0, 0, 46),
		layoutOrder = 4,
		onClick = function()
			local uid = _selectedUid
			if not uid then return end
			local eqSlot = _state.getEquippedSlotForCard(uid)
			if eqSlot then
				_net.sendIntent(Remotes.IntentTypes.UnequipSlot, { slotIndex = eqSlot })
			else
				_net.sendIntent(Remotes.IntentTypes.EquipCard, { cardUid = uid, slotIndex = _targetSlot })
			end
		end,
	})

	_lockBtn = UIHelpers.createButton({
		parent = right,
		text = "Travar Bias",
		size = UDim2.new(1, 0, 0, 44),
		layoutOrder = 5,
		onClick = function()
			if _selectedUid then
				_net.sendIntent(Remotes.IntentTypes.ToggleLock, { cardUid = _selectedUid })
			end
		end,
	})

	_sellBtn = UIHelpers.createButton({
		parent = right,
		text = "Vender",
		size = UDim2.new(1, 0, 0, 44),
		layoutOrder = 6,
		onClick = function()
			local snap = _state.getSnapshot()
			local card = if snap and _selectedUid then snap.cards[_selectedUid] else nil
			if card and card.lockState == "unlocked" then
				_net.sendIntent(Remotes.IntentTypes.SellCard, { cardUid = card.uid })
				CardDetailDrawer.close()
			end
		end,
	})

	local sizeConn = shell.content:GetPropertyChangedSignal("AbsoluteSize"):Connect(updateResponsiveLayout)
	table.insert(_unsubs, function()
		sizeConn:Disconnect()
	end)
	table.insert(_unsubs, CardRenderer.onHoloShineChanged(function()
		local snap = if _state then _state.getSnapshot() else nil
		local card = if snap and _selectedUid then snap.cards[_selectedUid] else nil
		if card then
			refreshHoloFxButton(card.mutationId == "Holo")
		end
	end))
	table.insert(_unsubs, _state.subscribe("cards", renderSelected))
	table.insert(_unsubs, _state.subscribe("slots", renderSelected))
	updateResponsiveLayout()
end

function CardDetailDrawer.open(cardUid: string): ()
	local snap = if _state then _state.getSnapshot() else nil
	if not snap or not snap.cards[cardUid] then
		return
	end
	_selectedUid = cardUid
	_targetSlot = _state.getEquippedSlotForCard(cardUid) or findPreferredSlot(snap)
	if _shell then
		_shell.gui.Enabled = true
		if _scrollRoot then
			_scrollRoot.CanvasPosition = Vector2.zero
		end
		renderSelected()
	end
end

function CardDetailDrawer.close(): ()
	_selectedUid = nil
	if _previewWidget then
		CardRenderer.clearWidget(_previewWidget)
	end
	if _shell then
		_shell.gui.Enabled = false
	end
end

function CardDetailDrawer.destroy(): ()
	CardDetailDrawer.close()
	for _, unsub in _unsubs do
		unsub()
	end
	table.clear(_unsubs)
	if _shell then
		_shell.gui:Destroy()
		_shell = nil
	end
end

return CardDetailDrawer
