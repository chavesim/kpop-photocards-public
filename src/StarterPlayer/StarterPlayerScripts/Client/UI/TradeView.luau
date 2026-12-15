--!strict
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetManifest = require(Shared.Config.AssetManifest)
local Remotes = require(Shared.Net.Remotes)
local ExclusiveCardRules = require(Shared.Rules.ExclusiveCardRules)
local TradeRules = require(Shared.Rules.TradeRules)
local Types = require(Shared.Rules.Types)
local Trove = require(Shared.Vendor.Trove)
local UITheme = require(Shared.Config.UITheme)
local CardRenderer = require(script.Parent.CardRenderer)
local UIHelpers = require(script.Parent.UIHelpers)

type Card = Types.CardInstance
type Preview = { defId: number, mutationId: Types.MutationId, exclusive: boolean?, display: { [string]: any }? }
type TradeState = {
	id: string,
	phase: string,
	incoming: boolean,
	otherName: string,
	revision: number,
	myUid: string?,
	myCard: Preview?,
	otherCard: Preview?,
	myConfirmed: boolean,
	otherConfirmed: boolean,
	canOfferExclusive: boolean?,
	exclusiveGift: boolean?,
	isExclusiveRecipient: boolean?,
}

local TradeView = {}
local shell: UIHelpers.ModalShell? = nil
local scroll: ScrollingFrame? = nil
local trove = Trove.new()
local current: TradeState? = nil
local lastResult: string? = nil
local state: any
local net: any
local previousSelection: GuiObject? = nil
local firstButton: TextButton? = nil
local rows: { GuiObject } = {}
local page = 1
local PAGE_SIZE = 12
local pink = UIHelpers.rgbToColor3(UITheme.COLORS.accentPink)
local elevated = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
local secondary = UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)

local function send(action: string, data: { [string]: any }?): ()
	local payload = data or {}
	payload.action = action
	payload.id = if current then current.id else nil
	net.sendIntent(Remotes.IntentTypes.Trade, payload)
end

local function addRow(row: GuiObject): ()
	row.LayoutOrder = #rows + 1
	table.insert(rows, row)
	row.Parent = scroll
end

local function label(value: string, heading: boolean?): ()
	local labelRow = UIHelpers.createLabel(nil, value, UDim2.new(1, -8, 0, 0), if heading then 20 else 15,
		if heading then "heading" else "body", if heading then nil else secondary)
	labelRow.TextTruncate = Enum.TextTruncate.None
	labelRow.TextWrapped = true
	labelRow.AutomaticSize = Enum.AutomaticSize.Y
	addRow(labelRow)
end

local function button(value: string, onClick: () -> (), active: boolean?, disabled: boolean?): ()
	local row = UIHelpers.createButton({
		text = value,
		size = UDim2.new(1, -8, 0, 44),
		bgColor = elevated,
		borderColor = if active then pink else nil,
		textSize = 16,
		disabled = disabled,
		onClick = onClick,
	})
	row.TextTruncate = Enum.TextTruncate.AtEnd
	addRow(row)
	if not firstButton and not disabled then
		firstButton = row
	end
end

local function renderOffers(trade: TradeState): ()
	local function offerCard(parent: Frame, name: string, offer: Preview?, confirmed: boolean, x: number): ()
		local column = Instance.new("Frame")
		column.Name = name
		column.BackgroundColor3 = elevated
		column.Position = UDim2.fromScale(x, 0)
		column.Size = UDim2.new(0.5, -10, 1, 0)
		column.Parent = parent
		UIHelpers.addCorner(column, 12)
		local title = UIHelpers.createLabel(column, name, UDim2.new(1, -16, 0, 24), 16, "heading")
		title.Position = UDim2.fromOffset(8, 4)
		title.TextTruncate = Enum.TextTruncate.AtEnd
		title.TextXAlignment = Enum.TextXAlignment.Center
		if offer then
			local card = CardRenderer.createCardWidget(column, { interactive = false })
			card.root.AnchorPoint = Vector2.new(0.5, 0)
			card.root.Position = UDim2.new(0.5, 0, 0, 32)
			card.root.Size = UDim2.fromOffset(100, 128)
			CardRenderer.renderCard(card, nil, {
				defId = offer.defId,
				mutationId = offer.mutationId,
				display = offer.display,
				cashPerSec = if offer.exclusive then 0 else nil,
			})
		end
		if offer then
			local def: any = AssetManifest.getCard(offer.defId) or offer.display
			if def then
				local nameLabel = UIHelpers.createLabel(column, def.title, UDim2.new(1, -12, 0, 38), 15, "heading")
				nameLabel.Position = UDim2.fromOffset(6, 162)
				nameLabel.TextXAlignment = Enum.TextXAlignment.Center
				nameLabel.TextWrapped = true
				local mutLabel = if offer.mutationId == "Celestial"
					then "Angelical"
					elseif offer.mutationId == "None" then ""
					else offer.mutationId
				local detailLabel = UIHelpers.createLabel(column,
					(if offer.exclusive then "Exclusiva" else def.rarity) .. (if mutLabel == "" then "" else " · " .. mutLabel),
					UDim2.new(1, -12, 0, 33), 13, "body", secondary)
				detailLabel.Position = UDim2.fromOffset(6, 199)
				detailLabel.TextXAlignment = Enum.TextXAlignment.Center
				detailLabel.TextWrapped = true
			end
		end
		local emptyText = if trade.exclusiveGift and offer == nil then "Presente (sem item)" else "Sem carta"
		local status = UIHelpers.createLabel(column, if confirmed then "Confirmada" elseif offer then "Em revisão" else emptyText,
			UDim2.new(1, -16, 0, 23), 14, "heading", if confirmed then pink else secondary)
		status.Position = UDim2.new(0, 8, 1, -27)
		status.TextXAlignment = Enum.TextXAlignment.Center
	end

	local offers = Instance.new("Frame")
	offers.Name = "Ofertas"
	offers.BackgroundTransparency = 1
	offers.Size = UDim2.new(1, -8, 0, if trade.myCard or trade.otherCard then 261 else 64)
	addRow(offers)
	offerCard(offers, "Você oferece", trade.myCard, trade.myConfirmed, 0)
	offerCard(offers, "Você recebe", trade.otherCard, trade.otherConfirmed, 0.5)
end

local function cardLabel(card: Card): string
	if ExclusiveCardRules.isExclusiveCard(card) then
		return "★ Presente Único  ·  Angelical Exclusiva #01  ·  Angelical"
	end
	local def = AssetManifest.getCard(card.defId)
	if not def then
		return "#" .. tostring(card.defId)
	end
	return string.format("%s  ·  %s  ·  %s%s", def.title, def.group, def.rarity,
		if card.mutationId ~= "None" then "  ·  " .. card.mutationId else "")
end

local render: () -> ()

local function renderCards(trade: TradeState): ()
	if trade.isExclusiveRecipient then
		label("Você está recebendo o presente único Angelical Exclusiva sem precisar oferecer carta. Revise e confirme acima.")
		return
	end
	local snapshot = state.getSnapshot()
	local cards: { Card } = {}
	if snapshot then
		local equipped = {}
		for _, uid in snapshot.equippedSlots do
			equipped[uid] = true
		end
		for uid, card in snapshot.cards do
			if ExclusiveCardRules.isExclusiveCard(card) then
				if trade.canOfferExclusive == true then
					table.insert(cards, card)
				end
			elseif not equipped[uid] and TradeRules.canOffer(card) then
				table.insert(cards, card)
			end
		end
	end
	table.sort(cards, function(a, b)
		local aEx = ExclusiveCardRules.isExclusiveCard(a)
		local bEx = ExclusiveCardRules.isExclusiveCard(b)
		if aEx ~= bEx then
			return aEx
		end
		if a.defId == b.defId then
			return a.uid < b.uid
		end
		return a.defId < b.defId
	end)
	if #cards == 0 then
		label("Resgate um pacote jogando ou retire do palco uma carta elegível e desbloqueada.")
		return
	end
	local lastPage = math.ceil(#cards / PAGE_SIZE)
	page = math.clamp(page, 1, lastPage)
	for i = (page - 1) * PAGE_SIZE + 1, math.min(page * PAGE_SIZE, #cards) do
		local card = cards[i]
		local selected = trade.myUid == card.uid
		button((if selected then "✓  " else "") .. cardLabel(card), function()
			send("offer", { cardUid = card.uid })
		end, selected)
	end
	if page > 1 then
		button("Página anterior", function()
			page -= 1
			render()
		end)
	end
	if page < lastPage then
		button(string.format("Próxima página · %d/%d", page, lastPage), function()
			page += 1
			render()
		end)
	end
end

render = function(): ()
	if not shell or not shell.gui.Enabled then
		return
	end
	local useGamepad = UserInputService.PreferredInput == Enum.PreferredInput.Gamepad
	local wasGamepadFocused = GuiService.SelectedObject ~= nil and GuiService.SelectedObject:IsDescendantOf(shell.gui)
	for _, row in rows do
		row:Destroy()
	end
	table.clear(rows)
	firstButton = nil
	local trade = current
	if not trade then
		if lastResult then
			label(lastResult, true)
		end
		local snap = state.getSnapshot()
		local tradeOptIn = snap ~= nil and snap.settings ~= nil and snap.settings.tradeOptIn == true
		local policy = if snap then snap.policy else nil
		local policyAllowed = policy ~= nil and policy.loaded == true and policy.isPaidItemTradingAllowed == true

		button(
			"Aceitar trocas (Opt-in): " .. (if tradeOptIn then "ATIVADO" else "DESATIVADO"),
			function()
				state.setLocalSetting("tradeOptIn", not tradeOptIn)
			end,
			tradeOptIn
		)
		if not policyAllowed then
			label("Trocas bloqueadas pela política da conta (IsPaidItemTradingAllowed).")
		elseif not tradeOptIn then
			label("Ative o opt-in acima para enviar e receber convites de troca.")
		end
		label("Somente cartas gratuitas elegíveis, desbloqueadas e fora do palco podem ser trocadas.")
		label("Jogadores neste servidor", true)
		local canInviteNow = policyAllowed and tradeOptIn
		local count = 0
		for _, player in Players:GetPlayers() do
			if player ~= Players.LocalPlayer then
				count += 1
				button("Convidar @" .. player.Name, function()
					send("invite", { userId = player.UserId })
				end, false, not canInviteNow)
			end
		end
		if count == 0 then
			label("As trocas ficam disponíveis quando outra pessoa entra no servidor.")
		end
	elseif trade.phase == "invite" then
		label(if trade.incoming then "Convite de @" .. trade.otherName else "Convite enviado para @" .. trade.otherName, true)
		if trade.incoming then
			button("Aceitar convite", function()
				send("accept")
			end, true)
		end
		button(if trade.incoming then "Recusar" else "Cancelar convite", function()
				send("cancel")
			end)
	else
		label("Troca com @" .. trade.otherName, true)
		if trade.exclusiveGift then
			label("Presente único (oferta unilateral): a destinatária autorizada aceita sem colocar carta em troca.", true)
		end
		renderOffers(trade)
		if trade.phase == "saving" then
			label("Salvando a troca…")
		else
			local readyToConfirm = if trade.exclusiveGift
				then ((trade.myCard ~= nil and trade.otherCard == nil) or (trade.myCard == nil and trade.otherCard ~= nil))
				else (trade.myCard ~= nil and trade.otherCard ~= nil)
			local canConfirm = readyToConfirm and not trade.myConfirmed
			button(if trade.myConfirmed then "Aguardando outra confirmação" elseif trade.exclusiveGift then "Confirmar presente único" else "Confirmar troca", function()
				send("confirm", { revision = trade.revision })
			end, canConfirm, not canConfirm)
			if trade.myCard ~= nil then
				button("Remover minha oferta", function()
					send("clear_offer")
				end)
			end
			button("Cancelar troca", function()
				send("cancel")
			end)
			if not trade.isExclusiveRecipient then
				label("Escolha sua carta", true)
			end
			renderCards(trade)
		end
	end
	if useGamepad or wasGamepadFocused then
		GuiService.SelectedObject = firstButton or shell.closeButton
	end
end

function TradeView.init(netController: any, stateController: any): ()
	net = netController
	state = stateController
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local modal = UIHelpers.createModalShell(playerGui, "KpopTradeGui", "Trocas", UITheme.Z_INDEX.modal, TradeView.close)
	modal.panel.SelectionGroup = true
	shell = modal
	trove:Add(modal.gui)
	local list = Instance.new("ScrollingFrame")
	list.Name = "TradeContent"
	list.Size = UDim2.fromScale(1, 1)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 4
	list.CanvasSize = UDim2.fromOffset(0, 0)
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.Parent = modal.content
	scroll = list
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	trove:Add(net.onState(Remotes.ServerStateTypes.TradeUpdated, function(payload)
		local newState = if payload.phase == "closed" then nil else payload
		if current and payload.phase == "closed" and current.id ~= payload.id then
			return
		end
		if not current or not newState or newState.phase ~= current.phase then
			page = 1
			list.CanvasPosition = Vector2.zero
		end
		lastResult = if payload.phase == "closed" then payload.message else nil
		current = newState
		render()
	end))
	for _, key in { "snapshot", "cards", "slots", "settings", "policy" } do
		trove:Add(state.subscribe(key, render))
	end
	trove:Connect(Players.PlayerAdded, render)
	trove:Connect(Players.PlayerRemoving, function()
		task.defer(render)
	end)
	trove:Connect(UserInputService.InputBegan, function(input, processed)
		if not processed and TradeView.isOpen() and input.KeyCode == Enum.KeyCode.ButtonB then
			TradeView.close()
		end
	end)
end

function TradeView.open(): ()
	if shell then
		previousSelection = GuiService.SelectedObject
		shell.gui.Enabled = true
		render()
	end
end

function TradeView.close(): ()
	if shell and shell.gui.Enabled then
		if GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(shell.gui) then
			GuiService.SelectedObject = if previousSelection and previousSelection.Parent then previousSelection else nil
		end
		shell.gui.Enabled = false
	end
end

function TradeView.isOpen(): boolean
	return shell ~= nil and shell.gui.Enabled
end

function TradeView.destroy(): ()
	TradeView.close()
	trove:Clean()
	shell = nil
	scroll = nil
	current = nil
	lastResult = nil
	table.clear(rows)
end

return TradeView
