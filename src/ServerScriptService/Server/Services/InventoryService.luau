--!strict
-- Server inventory & slot management for Kpop Cards.
-- Enforces inventory cap, zero duplicate UIDs across slots, lock protection, RETIRED tolerance,
-- O(1) Auto-Equip Best via LowestEquippedTracker, and compact delta packets.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest") :: ModuleScript)
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig") :: ModuleScript)
local RaritiesConfig = require(Shared:WaitForChild("Config"):WaitForChild("RaritiesConfig") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local EconomyRules = require(Shared:WaitForChild("Rules"):WaitForChild("EconomyRules") :: ModuleScript)
local ExclusiveCardRules = require(Shared:WaitForChild("Rules"):WaitForChild("ExclusiveCardRules") :: ModuleScript)
local InventoryRules = require(Shared:WaitForChild("Rules"):WaitForChild("InventoryRules") :: ModuleScript)
local TradeRules = require(Shared:WaitForChild("Rules"):WaitForChild("TradeRules") :: ModuleScript)
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types") :: ModuleScript)

export type CardInstance = Types.CardInstance
export type CardOrigin = Types.CardOrigin
export type LockState = Types.LockState
export type MutationId = Types.MutationId
export type RarityId = Types.RarityId
export type ProfileData = Types.ProfileData
export type LowestEquippedTracker = InventoryRules.LowestEquippedTracker
export type InventoryServiceDeps = {
	profileService: any,
	entitlementService: any,
	economyService: any,
	netService: any,
	plotService: any,
	leaderstats: any?,
	onCardMutated: ((Player, string) -> ())?,
}

local _deps: InventoryServiceDeps? = nil
local _trackers: { [Player]: LowestEquippedTracker } = {}
local _uidSequence = 0

local InventoryService = {}

local function getCtx(player: Player): (InventoryServiceDeps?, ProfileData?)
	local deps = _deps
	return deps, if deps then deps.profileService.getProfile(player) else nil
end

local function getTracker(player: Player, profile: ProfileData): LowestEquippedTracker
	local tracker = _trackers[player]
	if not tracker then
		tracker = InventoryRules.createLowestTracker(profile)
		_trackers[player] = tracker
	end
	return tracker
end

local function sanitizeEquippedSlots(profile: ProfileData): ()
	local seen: { [string]: boolean } = {}
	for key, uid in profile.equippedSlots do
		local idx = tonumber(key)
		local okIdx = idx ~= nil and idx >= 1 and idx <= GameConfig.SLOTS_PER_PLOT and idx == math.floor(idx)
		if not okIdx or not profile.cards[uid] or seen[uid] then
			profile.equippedSlots[key] = nil
		else
			seen[uid] = true
		end
	end
end

local function syncSlotsAndRate(deps: InventoryServiceDeps, player: Player, profile: ProfileData): ()
	InventoryRules.refreshLowestTracker(getTracker(player, profile), profile)
	deps.plotService.syncPlotSlots(player)
	deps.economyService.recomputeRate(player)
	deps.netService.sendState(player, Remotes.ServerStateTypes.SlotsUpdated, {
		equippedSlots = table.clone(profile.equippedSlots),
	})
end

local function nextUniqueUid(profile: ProfileData, now: number): string
	for _ = 1, 16 do
		_uidSequence = (_uidSequence + 1) % 3844
		local candidate = InventoryRules.generateUid(now, _uidSequence)
		if not profile.cards[candidate] then
			return candidate
		end
	end
	_uidSequence = (_uidSequence + 1) % 3844
	return InventoryRules.generateUid(now + 1, _uidSequence)
end

local function emitSlotPlaced(deps: InventoryServiceDeps, player: Player, slotIndex: number, card: CardInstance): ()
	deps.netService.sendVfx(player, Remotes.VfxEventTypes.SlotPlaced, {
		slotIndex = slotIndex,
		cardUid = card.uid,
		defId = card.defId,
		mutationId = card.mutationId,
	})
end

function InventoryService.init(deps: InventoryServiceDeps): ()
	_deps = deps
end

function InventoryService.onPlayerLoaded(player: Player): ()
	local _, profile = getCtx(player)
	if profile then
		sanitizeEquippedSlots(profile)
		_trackers[player] = InventoryRules.createLowestTracker(profile)
	end
end

local function notifyCardMutated(deps: InventoryServiceDeps, player: Player, cardUid: string): ()
	if deps.onCardMutated then
		deps.onCardMutated(player, cardUid)
	end
end

function InventoryService.addCard(
	player: Player,
	defId: number,
	mutationId: MutationId,
	origin: CardOrigin,
	bypassCap: boolean?
): (CardInstance?, string?)
	local deps, profile = getCtx(player)
	if not deps or not profile then
		return nil, "profile_not_loaded"
	end
	if defId == ExclusiveCardRules.DEF_ID or origin == "exclusive" then
		return nil, "exclusive_card_cannot_be_granted"
	end
	if not AssetManifest.getCard(defId) then
		return nil, "unknown_card_def"
	end
	local now = DateTime.now().UnixTimestamp
	local modifiers = deps.entitlementService.getModifiers(player, now)
	local ignoreCap = bypassCap == true or origin == "robux_pack" or origin == "admin_grant"
	if not ignoreCap and not InventoryRules.hasCapacity(profile, modifiers, 1, now) then
		return nil, "inventory_full"
	end

	local uid = nextUniqueUid(profile, now)
	local meta: { [string]: any }? = nil
	if origin == "admin_grant" then
		meta = {
			nonTransferable = true,
			noRanking = true,
			modGrant = true,
		}
	end
	local card: CardInstance = {
		uid = uid,
		defId = defId,
		mutationId = mutationId,
		obtainedAt = now,
		origin = origin,
		lockState = "unlocked",
		meta = meta,
	}
	profile.cards[uid] = card
	local affectsProg = TradeRules.affectsProgression(card)
	local defKey = tostring(defId)
	local newlyUnlocked = false
	if affectsProg then
		newlyUnlocked = not profile.indexUnlocked[defKey]
		profile.indexUnlocked[defKey] = true
	end
	deps.netService.sendState(player, Remotes.ServerStateTypes.CardAdded, { card = card, newlyUnlocked = newlyUnlocked, defId = defId })
	if affectsProg and deps.leaderstats then
		local syncState = deps.economyService.getSyncState(player)
		deps.leaderstats.sync(player, profile, if syncState then syncState.moneyPerSec else nil)
	end

	-- Auto-equip only progression cards (never moderator grants or exclusive cards).
	if affectsProg then
		local tracker = getTracker(player, profile)
		local ent = deps.entitlementService.getEntitlements(player)
		local hasAutoEquipPass = ent ~= nil and ent.AutoEquipBest == true and profile.settings ~= nil and profile.settings.autoEquipBest == true
		local isFirstStageCard = tracker.equippedCount == 0
		if hasAutoEquipPass or isFirstStageCard then
			local shouldEquip, targetSlot = InventoryRules.shouldAutoEquip(tracker, card)
			local key = if shouldEquip and targetSlot then InventoryRules.slotKey(targetSlot) else nil
			if key and targetSlot then
				profile.equippedSlots[key] = uid
				syncSlotsAndRate(deps, player, profile)
				emitSlotPlaced(deps, player, targetSlot, card)
				if isFirstStageCard and not hasAutoEquipPass then
					deps.netService.sendState(player, Remotes.ServerStateTypes.Toast, {
						message = "Sua carta já está no palco. Use Coletar ou pise na plataforma de coleta.",
						level = "success",
					})
				end
			end
		end
	end
	return card, nil
end

function InventoryService.equipCard(player: Player, cardUid: string, slotIndex: number): (boolean, string?)
	local deps, profile = getCtx(player)
	local targetKey = InventoryRules.slotKey(slotIndex)
	if not deps or not profile then return false, "profile_not_loaded" end
	if not targetKey then return false, "invalid_slot_index" end
	local card = profile.cards[cardUid]
	if not card or card.lockState == "trade_escrow" then
		return false, if card then "card_in_trade_escrow" else "card_not_found"
	end
	if ExclusiveCardRules.isExclusiveCard(card) then
		return false, "exclusive_private_only"
	end
	local prevSlot = InventoryRules.getEquippedSlotOf(profile, cardUid)
	if prevSlot == slotIndex then return true, nil end
	if prevSlot ~= nil then
		profile.equippedSlots[tostring(prevSlot)] = nil
	end
	profile.equippedSlots[targetKey] = cardUid
	notifyCardMutated(deps, player, cardUid)
	syncSlotsAndRate(deps, player, profile)
	emitSlotPlaced(deps, player, slotIndex, card)
	return true, nil
end

function InventoryService.unequipSlot(player: Player, slotIndex: number): (boolean, string?)
	local deps, profile = getCtx(player)
	local targetKey = InventoryRules.slotKey(slotIndex)
	if not deps or not profile then return false, "profile_not_loaded" end
	if not targetKey or not profile.equippedSlots[targetKey] then return false, "slot_empty" end
	profile.equippedSlots[targetKey] = nil
	syncSlotsAndRate(deps, player, profile)
	return true, nil
end

function InventoryService.equipBest(player: Player): (boolean, number)
	local deps, profile = getCtx(player)
	if not deps or not profile then return false, 0 end
	local plan = InventoryRules.computeBestEquipPlan(profile, GameConfig.SLOTS_PER_PLOT)
	local newSlots: { [string]: string } = {}
	for _, entry in plan do
		newSlots[tostring(entry.slotIndex)] = entry.cardUid
	end
	profile.equippedSlots = newSlots
	syncSlotsAndRate(deps, player, profile)
	deps.netService.sendState(player, Remotes.ServerStateTypes.Toast, {
		message = if #plan > 0
			then string.format("Equipped top %d photocard%s to your stage!", #plan, if #plan == 1 then "" else "s")
			else "No unlocked photocards to equip yet.",
		level = if #plan > 0 then "success" else "info",
	})
	return true, #plan
end

function InventoryService.sellCard(player: Player, cardUid: string): (boolean, number | string)
	local deps, profile = getCtx(player)
	if not deps or not profile then return false, "profile_not_loaded" end
	local card = profile.cards[cardUid]
	if not card then return false, "card_not_found" end
	if ExclusiveCardRules.isExclusiveCard(card) then return false, "exclusive_card_protected" end
	if card.lockState == "locked" or card.lockState == "trade_escrow" then return false, "card_locked" end
	if not TradeRules.canSell(card) then return false, "card_not_sellable" end
	local prevSlot = InventoryRules.getEquippedSlotOf(profile, cardUid)
	if prevSlot ~= nil then
		profile.equippedSlots[tostring(prevSlot)] = nil
	end
	local value = EconomyRules.cardSellValue(card)
	profile.cards[cardUid] = nil
	notifyCardMutated(deps, player, cardUid)
	deps.netService.sendState(player, Remotes.ServerStateTypes.CardRemoved, { uid = cardUid, uids = { cardUid }, cashEarned = value })
	if prevSlot ~= nil then
		syncSlotsAndRate(deps, player, profile)
	end
	deps.economyService.addCash(player, value, "SellCard")
	deps.netService.sendState(player, Remotes.ServerStateTypes.Toast, {
		message = string.format("Sold photocard for +$%d!", value),
		level = "success",
	})
	return true, value
end

function InventoryService.sellDuplicates(player: Player, maxRarity: RarityId?): (number, number)
	local deps, profile = getCtx(player)
	if not deps or not profile then return 0, 0 end
	local maxDef = if maxRarity then RaritiesConfig.get(maxRarity) else nil
	local maxOrder: number? = if maxDef then maxDef.sortOrder else nil
	local equippedSet: { [string]: boolean } = {}
	for _, uid in profile.equippedSlots do
		equippedSet[uid] = true
	end
	local bestByDef: { [number]: { uid: string, rate: number } } = {}
	for uid, card in profile.cards do
		if TradeRules.affectsProgression(card) and not ExclusiveCardRules.isExclusiveCard(card) then
			local rate = EconomyRules.cardCashPerSec(card)
			local best = bestByDef[card.defId]
			if not best or rate > best.rate or (rate == best.rate and equippedSet[uid] and not equippedSet[best.uid]) then
				bestByDef[card.defId] = { uid = uid, rate = rate }
			end
		end
	end

	local removedUids: { string } = {}
	local totalCash = 0
	for uid, card in profile.cards do
		local best = bestByDef[card.defId]
		if best and best.uid ~= uid and not equippedSet[uid] and TradeRules.canSell(card) then
			local def = if maxOrder ~= nil then AssetManifest.getCard(card.defId) else nil
			local rDef = if def then RaritiesConfig.get(def.rarity) else nil
			if maxOrder == nil or (rDef ~= nil and rDef.sortOrder <= maxOrder) then
				totalCash += EconomyRules.cardSellValue(card)
				table.insert(removedUids, uid)
			end
		end
	end
	if #removedUids == 0 then
		deps.netService.sendState(player, Remotes.ServerStateTypes.Toast, {
			message = "No unlocked duplicate photocards to sell.",
			level = "info",
		})
		return 0, 0
	end
	for _, uid in removedUids do
		profile.cards[uid] = nil
		notifyCardMutated(deps, player, uid)
	end
	deps.netService.sendState(player, Remotes.ServerStateTypes.CardRemoved, { uids = removedUids, soldCount = #removedUids, cashEarned = totalCash })
	if totalCash > 0 then
		deps.economyService.addCash(player, totalCash, "SellDuplicates")
	end
	deps.netService.sendState(player, Remotes.ServerStateTypes.Toast, {
		message = string.format("Sold %d duplicate%s for +$%d!", #removedUids, if #removedUids == 1 then "" else "s", totalCash),
		level = "success",
	})
	return #removedUids, totalCash
end

function InventoryService.toggleLock(player: Player, cardUid: string): (boolean, LockState | string)
	local deps, profile = getCtx(player)
	if not deps or not profile then return false, "profile_not_loaded" end
	local card = profile.cards[cardUid]
	if not card or card.lockState == "trade_escrow" then
		return false, if card then "card_in_trade_escrow" else "card_not_found"
	end
	if ExclusiveCardRules.isExclusiveCard(card) then
		return false, "exclusive_card_protected"
	end
	local nextState: LockState = if card.lockState == "locked" then "unlocked" else "locked"
	card.lockState = nextState
	notifyCardMutated(deps, player, cardUid)
	deps.netService.sendState(player, Remotes.ServerStateTypes.CardUpdated, { card = card })
	return true, nextState
end

function InventoryService.syncTrade(player: Player, pending: Types.PendingTrade, committed: boolean, newIndex: boolean): ()
	local deps, profile = getCtx(player)
	if not deps or not profile then
		return
	end
	if committed then
		deps.netService.sendState(player, Remotes.ServerStateTypes.CardRemoved, { uid = pending.outgoingUid })
		deps.netService.sendState(player, Remotes.ServerStateTypes.CardAdded, {
			card = pending.incoming,
			newlyUnlocked = newIndex,
			defId = pending.incoming.defId,
		})
		if newIndex and deps.leaderstats then
			local syncState = deps.economyService.getSyncState(player)
			deps.leaderstats.sync(player, profile, if syncState then syncState.moneyPerSec else nil)
		end
	else
		local card = profile.cards[pending.outgoingUid]
		if card then
			deps.netService.sendState(player, Remotes.ServerStateTypes.CardUpdated, { card = card })
		end
	end
end

function InventoryService.cleanupPlayer(player: Player): ()
	_trackers[player] = nil
end

return InventoryService
