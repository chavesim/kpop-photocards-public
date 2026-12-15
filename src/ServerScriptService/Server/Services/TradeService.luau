--!strict
-- Authoritative opt-in bilateral card trading service (Release 2.01).
-- Security guarantees:
--   * Opt-in per player (profile.settings.tradeOptIn == true, default false).
--   * Fail-closed Roblox PolicyService gate using official IsPaidItemTradingAllowed field.
--   * Provably free & active cards only (earned_pack / free_pack / starter); excludes robux_pack,
--     admin_grant, exclusive, nonTransferable, and unknown origins.
--   * Any offer edit, clear, or inventory mutation invalidates BOTH confirmations and bumps revision.
--   * Full server re-validation at close (beginSettlement) before synchronous escrow lock,
--     anti-double-click/replay settledIds set, and 2PC journal + ProfileStore saveImmediate.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local ExclusiveCardRules = require(Shared:WaitForChild("Rules"):WaitForChild("ExclusiveCardRules"))
local TradeRules = require(Shared:WaitForChild("Rules"):WaitForChild("TradeRules"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))
local Services = script.Parent
local NetService = require(Services:WaitForChild("NetService"))
local ProfileService = require(Services:WaitForChild("ProfileService"))
local InventoryService = require(Services:WaitForChild("InventoryService"))
local OwnerExclusiveService = require(Services:WaitForChild("OwnerExclusiveService"))
local PolicyGateService = require(Services:WaitForChild("PolicyGateService"))
local KillSwitchService = require(Services:WaitForChild("KillSwitchService"))

type CardInstance = Types.CardInstance
type ProfileData = Types.ProfileData
type Trade = {
	id: string,
	sender: Player,
	recipient: Player,
	phase: "invite" | "offer" | "saving",
	revision: number,
	offers: { [Player]: CardInstance },
	confirmed: { [Player]: boolean },
	isExclusiveGift: boolean,
	exclusiveGiver: Player?,
}
type Decision = "commit" | "abort"

local TradeService = {}
local active: { [Player]: Trade } = {}
local ready: { [Player]: boolean } = {}
local lastInvite: { [Player]: number } = {}
local settledIds: { [string]: boolean } = {}
local localTest = RunService:IsStudio() and game.GameId == 0
local journal = if localTest then nil else DataStoreService:GetDataStore(
	(if RunService:IsStudio() then "STUDIO_" else "LIVE_") .. "KpopCards_Trades_V1"
)
local mockDecisions: { [string]: Decision } = {}
local localSaveFault = false

local function saveForTrade(player: Player, tradeId: string): boolean
	if localTest and localSaveFault then
		return false
	end
	return ProfileService.saveImmediate(player, tradeId)
end

local function isTradingEnabled(): (boolean, string?)
	if not GameConfig.TRADING_ENABLED then
		return false, "trading_disabled"
	end
	local ks = KillSwitchService.getState()
	if ks.MaintenanceMode or ks.DisableTrading then
		return false, "trading_paused"
	end
	return true, nil
end

local function isPlayerOptedIn(profile: ProfileData?): boolean
	return profile ~= nil and profile.settings ~= nil and profile.settings.tradeOptIn == true
end

local function checkPlayerTradeAllowed(player: Player, profile: ProfileData?): (boolean, string?)
	if player.Parent ~= Players or not ready[player] or not profile then
		return false, "player_not_ready"
	end
	if not isPlayerOptedIn(profile) then
		return false, "trade_opt_in_required"
	end
	local policyOk, policyReason = PolicyGateService.canTrade(player)
	if not policyOk then
		return false, policyReason or "policy_trading_disallowed"
	end
	return true, nil
end

-- The first recorded decision wins, even when an earlier call timed out after writing.
local function decide(id: string, preferred: Decision): Decision?
	if not journal then
		local decision = mockDecisions[id] or preferred
		mockDecisions[id] = decision
		return decision
	end
	local store = journal
	local ok, decision = pcall(function()
		return store:UpdateAsync(id, function(previous)
			return previous or preferred
		end)
	end)
	if ok and (decision == "commit" or decision == "abort") then
		return decision
	end
	return nil
end

local function toast(player: Player, message: string, kind: string?): ()
	NetService.sendState(player, Remotes.ServerStateTypes.Toast, { message = message, kind = kind or "info" })
end

local function finish(trade: Trade, message: string, success: boolean?): ()
	for _, player in { trade.sender, trade.recipient } do
		if active[player] == trade then
			active[player] = nil
			if ready[player] then
				NetService.sendState(player, Remotes.ServerStateTypes.TradeUpdated, {
					phase = "closed",
					id = trade.id,
					message = message,
				})
				toast(player, message, if success then "success" else "info")
			end
		end
	end
end

local function preview(card: CardInstance?): any
	if not card then
		return nil
	end
	if ExclusiveCardRules.isExclusiveCard(card) then
		return {
			defId = card.defId,
			mutationId = card.mutationId,
			exclusive = true,
			display = ExclusiveCardRules.getGenericDisplay(),
		}
	end
	return { defId = card.defId, mutationId = card.mutationId }
end

local function publish(trade: Trade): ()
	for _, player in { trade.sender, trade.recipient } do
		local other = if player == trade.sender then trade.recipient else trade.sender
		local offer = trade.offers[player]
		NetService.sendState(player, Remotes.ServerStateTypes.TradeUpdated, {
			id = trade.id,
			phase = trade.phase,
			incoming = player == trade.recipient,
			otherName = other.Name,
			revision = trade.revision,
			myUid = if offer then offer.uid else nil,
			myCard = preview(offer),
			otherCard = preview(trade.offers[other]),
			myConfirmed = trade.confirmed[player] == true,
			otherConfirmed = trade.confirmed[other] == true,
			canOfferExclusive = OwnerExclusiveService.canOfferExclusiveTo(player, other.UserId),
			exclusiveGift = trade.isExclusiveGift == true,
			isExclusiveRecipient = trade.isExclusiveGift == true and trade.exclusiveGiver ~= nil and player ~= trade.exclusiveGiver,
		})
	end
end

local function getOfferableCard(profile: ProfileData?, uid: string, player: Player?, other: Player?): CardInstance?
	if not profile or profile.reservedV2.pendingTrade then
		return nil
	end
	local card = profile.cards[uid]
	if not card then
		return nil
	end
	if ExclusiveCardRules.isExclusiveCard(card) then
		if player and other and OwnerExclusiveService.canOfferExclusiveTo(player, other.UserId) then
			return card
		end
		return nil
	end
	if not TradeRules.canOffer(card) then
		return nil
	end
	for _, equippedUid in profile.equippedSlots do
		if equippedUid == uid then
			return nil
		end
	end
	return card
end

local function copyForRecipient(card: CardInstance, profile: ProfileData): CardInstance
	local copy = table.clone(card)
	copy.lockState = "unlocked"
	repeat
		copy.uid = (HttpService:GenerateGUID(false):gsub("-", ""))
	until not profile.cards[copy.uid]
	return copy
end

local function settle(trade: Trade, senderProfile: ProfileData, recipientProfile: ProfileData): ()
	local sender, recipient = trade.sender, trade.recipient
	local senderSaved = false
	local senderDone = false
	task.spawn(function()
		senderSaved = saveForTrade(sender, trade.id)
		senderDone = true
	end)
	local recipientSaved = saveForTrade(recipient, trade.id)
	while not senderDone do
		task.wait()
	end
	local preferred: Decision = if senderSaved and recipientSaved then "commit" else "abort"
	local decision = decide(trade.id, preferred)
	local retryDelay = 2
	while not decision and (ready[sender] or ready[recipient]) do
		task.wait(retryDelay)
		decision = decide(trade.id, preferred)
		retryDelay = math.min(retryDelay * 2, 30)
	end
	if not decision then
		finish(trade, "A troca será verificada ao entrar novamente.")
		return
	end

	local committed = decision == "commit"
	for _, side in { { player = sender, profile = senderProfile }, { player = recipient, profile = recipientProfile } } do
		if ProfileService.getProfile(side.player) == side.profile then
			local pending = side.profile.reservedV2.pendingTrade
			if pending and pending.id == trade.id then
				local newIndex = TradeRules.affectsProgression(pending.incoming) and not side.profile.indexUnlocked[tostring(pending.incoming.defId)]
				TradeRules.resolve(side.profile, pending, committed)
				InventoryService.syncTrade(side.player, pending, committed, newIndex)
			end
		end
	end
	finish(trade, if committed then "Troca concluída! A nova carta está no seu inventário." else "Troca cancelada. Cada jogador ficou com sua carta.", committed)
end

local function settleExclusiveGift(trade: Trade, giver: Player, receiver: Player): ()
	local ok, res = OwnerExclusiveService.commitExclusiveGiftFromTrade(giver, receiver, trade.id)
	if ok then
		finish(trade, "Presente exclusivo concluído! A Angelical Exclusiva agora pertence a @" .. receiver.Name .. ".", true)
	else
		local reason = if type(res) == "table" and res.error then tostring(res.error) else "erro"
		finish(trade, "Não foi possível concluir o presente exclusivo (" .. reason .. "). A carta permaneceu com o dono.", false)
	end
end

local function beginSettlement(trade: Trade): ()
	-- Anti-reentrancy / anti-replay guard (synchronous before any yield)
	if trade.phase ~= "offer" or settledIds[trade.id] then
		return
	end
	local enabled, disabledReason = isTradingEnabled()
	if not enabled then
		finish(trade, "As trocas estão pausadas (" .. tostring(disabledReason) .. ").")
		return
	end

	local sender, recipient = trade.sender, trade.recipient
	if sender == recipient or sender.UserId == recipient.UserId then
		finish(trade, "Troca inválida.")
		return
	end

	local senderProfile: ProfileData? = ProfileService.getProfile(sender)
	local recipientProfile: ProfileData? = ProfileService.getProfile(recipient)
	local sOk = checkPlayerTradeAllowed(sender, senderProfile)
	local rOk = checkPlayerTradeAllowed(recipient, recipientProfile)
	if not sOk or not rOk then
		finish(trade, "Troca cancelada: opt-in ou política de trocas não autorizada.")
		return
	end

	-- Unilateral one-time gift exception for Owner Exclusive Angelical via in-game Trade
	if trade.isExclusiveGift then
		local giver = trade.exclusiveGiver
		if not giver or (giver ~= sender and giver ~= recipient) then
			finish(trade, "Presente exclusivo inválido.")
			return
		end
		local receiver = if giver == sender then recipient else sender
		local giverOffer = trade.offers[giver]
		if not giverOffer or not ExclusiveCardRules.isExclusiveCard(giverOffer) or trade.offers[receiver] ~= nil then
			finish(trade, "Presente exclusivo deve ser unilateral (sem item da destinatária).")
			return
		end
		if not OwnerExclusiveService.canOfferExclusiveTo(giver, receiver.UserId) then
			finish(trade, "Presente exclusivo indisponível ou não autorizado para esta conta.")
			return
		end
		settledIds[trade.id] = true
		trade.phase = "saving"
		publish(trade)
		task.spawn(settleExclusiveGift, trade, giver, receiver)
		return
	end

	local senderOffer = trade.offers[sender]
	local recipientOffer = trade.offers[recipient]
	if not senderOffer or not recipientOffer then
		finish(trade, "Ambas as ofertas precisam estar preenchidas.")
		return
	end

	-- Authoritative server re-validation of ownership, origin, lockState & eligibility at close
	local senderCard = getOfferableCard(senderProfile, senderOffer.uid, sender, recipient)
	local recipientCard = getOfferableCard(recipientProfile, recipientOffer.uid, recipient, sender)
	if not senderProfile or not recipientProfile or not senderCard or not recipientCard then
		finish(trade, "Uma das cartas deixou de ser elegível ou disponível. Abra uma nova troca.")
		return
	end
	if ExclusiveCardRules.isExclusiveCard(senderCard) or ExclusiveCardRules.isExclusiveCard(recipientCard) then
		finish(trade, "A carta exclusiva não pode ser trocada em troca comum.")
		return
	end
	if not localTest and ProfileService.getHealthStats().dataStoreState ~= "Access" then
		finish(trade, "As trocas estão indisponíveis enquanto a persistência não estiver confirmada.")
		return
	end

	settledIds[trade.id] = true
	trade.phase = "saving"

	local senderCopy = copyForRecipient(senderCard, recipientProfile)
	local recipientCopy = copyForRecipient(recipientCard, senderProfile)
	TradeRules.prepare(senderProfile, trade.id, senderCard, recipientCopy)
	TradeRules.prepare(recipientProfile, trade.id, recipientCard, senderCopy)
	NetService.sendState(sender, Remotes.ServerStateTypes.CardUpdated, { card = senderCard })
	NetService.sendState(recipient, Remotes.ServerStateTypes.CardUpdated, { card = recipientCard })
	publish(trade)
	task.spawn(settle, trade, senderProfile, recipientProfile)
end

local function invite(player: Player, userId: number): ()
	local enabled = isTradingEnabled()
	if not enabled then
		toast(player, "As trocas estão pausadas no momento.", "warning")
		return
	end
	if player.UserId == userId or active[player] then
		return
	end
	local senderOk, senderReason = checkPlayerTradeAllowed(player, ProfileService.getProfile(player))
	if not senderOk then
		if senderReason == "trade_opt_in_required" then
			toast(player, "Ative 'Aceitar trocas (Opt-in)' antes de convidar alguém.", "warning")
		else
			toast(player, "Trocas indisponíveis pela política da sua conta.", "warning")
		end
		return
	end

	local target = ProfileService.getPlayerByUserId(userId)
	if not target or not ready[target] or active[target] then
		toast(player, "Esse jogador está indisponível para trocar.")
		return
	end
	local targetOk, targetReason = checkPlayerTradeAllowed(target, ProfileService.getProfile(target))
	if not targetOk then
		if targetReason == "trade_opt_in_required" then
			toast(player, "Esse jogador não ativou trocas (opt-in).")
		else
			toast(player, "Esse jogador está indisponível para trocas pela política da conta.")
		end
		return
	end

	local now = os.clock()
	local last = lastInvite[player]
	if last and now - last < 12 then
		toast(player, "Aguarde um pouco antes de enviar outro convite.")
		return
	end
	lastInvite[player] = now

	local trade: Trade = {
		id = HttpService:GenerateGUID(false),
		sender = player,
		recipient = target,
		phase = "invite",
		revision = 0,
		offers = {},
		confirmed = {},
		isExclusiveGift = false,
		exclusiveGiver = nil,
	}
	active[player] = trade
	active[target] = trade
	publish(trade)
	toast(target, "@" .. player.Name .. " convidou você. Abra Trocas no menu para responder.")
	task.delay(30, function()
		if active[player] == trade and trade.phase == "invite" then
			finish(trade, "O convite de troca expirou.")
		end
	end)
end

-- Invalidate active offer & both confirmations whenever a player modifies/locks/equips/sells an offered card.
function TradeService.onCardMutated(player: Player, cardUid: string): ()
	local trade = active[player]
	if not trade or trade.phase ~= "offer" then
		return
	end
	local currentOffer = trade.offers[player]
	if currentOffer and currentOffer.uid == cardUid then
		trade.offers[player] = nil
		trade.revision += 1
		table.clear(trade.confirmed)
		publish(trade)
	end
end

-- Cancel open non-saving trade if player disables tradeOptIn mid-session.
function TradeService.onOptInChanged(player: Player, optedIn: boolean): ()
	if optedIn then
		return
	end
	local trade = active[player]
	if trade and trade.phase ~= "saving" then
		finish(trade, "Um jogador desativou o opt-in de trocas. A troca foi cancelada.")
	end
end

function TradeService.handle(player: Player, args: { [string]: any }): ()
	if not ready[player] then
		return
	end
	if args.action == "invite" then
		invite(player, args.userId)
		return
	end
	local trade = active[player]
	if not trade or args.id ~= trade.id or trade.phase == "saving" then
		return
	end
	if args.action == "cancel" then
		finish(trade, "Troca cancelada.")
	elseif args.action == "accept" and trade.phase == "invite" and player == trade.recipient then
		local sOk = checkPlayerTradeAllowed(trade.sender, ProfileService.getProfile(trade.sender))
		local rOk = checkPlayerTradeAllowed(trade.recipient, ProfileService.getProfile(trade.recipient))
		if not sOk or not rOk then
			finish(trade, "Convite cancelado: opt-in ou política não autorizada.")
			return
		end
		trade.phase = "offer"
		publish(trade)
		task.delay(120, function()
			if active[player] == trade and trade.phase == "offer" then
				finish(trade, "O tempo para concluir a troca acabou.")
			end
		end)
	elseif args.action == "offer" and trade.phase == "offer" then
		local pOk = checkPlayerTradeAllowed(player, ProfileService.getProfile(player))
		if not pOk then
			finish(trade, "Troca cancelada: opt-in ou política não autorizada.")
			return
		end
		local other = if player == trade.sender then trade.recipient else trade.sender
		if trade.isExclusiveGift and trade.exclusiveGiver ~= player then
			toast(player, "Presente exclusivo unilateral: aceite sem colocar carta em troca.")
			return
		end
		local card = getOfferableCard(ProfileService.getProfile(player), args.cardUid, player, other)
		if not card then
			toast(player, "Escolha uma carta gratuita elegível, desbloqueada e fora do palco.")
			return
		end
		if ExclusiveCardRules.isExclusiveCard(card) then
			if trade.offers[player] ~= card or not trade.isExclusiveGift then
				trade.offers[player] = card
				trade.offers[other] = nil -- Unilateral gift: clear recipient offer
				trade.isExclusiveGift = true
				trade.exclusiveGiver = player
				trade.revision += 1
				table.clear(trade.confirmed)
				publish(trade)
			end
		elseif trade.offers[player] ~= card then
			if trade.exclusiveGiver == player then
				trade.isExclusiveGift = false
				trade.exclusiveGiver = nil
			end
			trade.offers[player] = card
			trade.revision += 1
			table.clear(trade.confirmed)
			publish(trade)
		end
	elseif args.action == "clear_offer" and trade.phase == "offer" then
		if trade.offers[player] ~= nil then
			if trade.exclusiveGiver == player then
				trade.isExclusiveGift = false
				trade.exclusiveGiver = nil
			end
			trade.offers[player] = nil
			trade.revision += 1
			table.clear(trade.confirmed)
			publish(trade)
		end
	elseif args.action == "confirm" and trade.phase == "offer" and args.revision == trade.revision then
		if trade.confirmed[player] == true then
			return -- Anti-double-click no-op
		end
		if trade.isExclusiveGift then
			local giver = trade.exclusiveGiver
			local receiver = if giver == trade.sender then trade.recipient else trade.sender
			if not giver or not trade.offers[giver] or not ExclusiveCardRules.isExclusiveCard(trade.offers[giver]) or trade.offers[receiver] ~= nil then
				return
			end
		elseif not trade.offers[trade.sender] or not trade.offers[trade.recipient] then
			return
		end
		trade.confirmed[player] = true
		if trade.confirmed[trade.sender] and trade.confirmed[trade.recipient] then
			beginSettlement(trade)
		else
			publish(trade)
		end
	end
end

function TradeService.recover(player: Player, profile: ProfileData): boolean
	local pending = profile.reservedV2.pendingTrade
	if not pending then
		return true
	end
	if not localTest and ProfileService.getHealthStats().dataStoreState ~= "Access" then
		return false
	end
	local decision = decide(pending.id, "abort")
	if not decision or ProfileService.getProfile(player) ~= profile then
		return false
	end
	TradeRules.resolve(profile, pending, decision == "commit")
	return true
end

function TradeService.setReady(player: Player): ()
	ready[player] = true
end

function TradeService.cleanupPlayer(player: Player): ()
	ready[player] = nil
	lastInvite[player] = nil
	local trade = active[player]
	if trade and trade.phase ~= "saving" then
		finish(trade, "Um jogador saiu do servidor. A troca foi cancelada.")
	else
		active[player] = nil
	end
end

-- Local-only helpers (Studio GameId == 0) for isolated integration tests.
function TradeService._setLocalSaveFault(enabled: boolean): ()
	if not localTest then
		return
	end
	localSaveFault = enabled == true
end

function TradeService._resetLocalInviteCooldown(player: Player?): ()
	if not localTest then
		return
	end
	if player then
		lastInvite[player] = nil
	else
		table.clear(lastInvite)
	end
end

function TradeService._getLocalActiveTrade(player: Player): any
	if not localTest then
		return nil
	end
	local trade = active[player]
	if not trade then
		return nil
	end
	return {
		id = trade.id,
		phase = trade.phase,
		revision = trade.revision,
		isExclusiveGift = trade.isExclusiveGift == true,
		senderConfirmed = trade.confirmed[trade.sender] == true,
		recipientConfirmed = trade.confirmed[trade.recipient] == true,
		senderOfferUid = if trade.offers[trade.sender] then trade.offers[trade.sender].uid else nil,
		recipientOfferUid = if trade.offers[trade.recipient] then trade.offers[trade.recipient].uid else nil,
	}
end

return table.freeze(TradeService)
