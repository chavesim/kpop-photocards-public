--!strict
-- Pure Luau inventory rules: capacity, compact Base62 UIDs, O(1) lowest-equipped tracker
-- for Auto-Equip Best, zero duplicate UID invariant, and search/filter/sort helpers.

local AssetManifest = require("../Config/AssetManifest")
local GameConfig = require("../Config/GameConfig")
local RaritiesConfig = require("../Config/RaritiesConfig")
local EconomyRules = require("./EconomyRules")
local ExclusiveCardRules = require("./ExclusiveCardRules")
local ModifierPipeline = require("./ModifierPipeline")
local TradeRules = require("./TradeRules")
local Types = require("./Types")

export type CardInstance = Types.CardInstance
export type ProfileData = Types.ProfileData
export type Modifier = Types.Modifier
export type InventoryFilter = Types.InventoryFilter
export type InventorySortKey = Types.InventorySortKey
export type RngFn = () -> number

export type LowestEquippedTracker = {
	emptySlot: number?,
	lowestSlot: number?,
	lowestRate: number,
	equippedCount: number,
}

local BASE62 = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz"
local InventoryRules = {}

local function encodeBase62(num: number, minLen: number): string
	local n = math.max(0, math.floor(num))
	local chars: { string } = {}
	repeat
		local rem = (n % 62) + 1
		table.insert(chars, 1, string.sub(BASE62, rem, rem))
		n = math.floor(n / 62)
	until n == 0
	while #chars < minLen do
		table.insert(chars, 1, "0")
	end
	return table.concat(chars)
end

-- Compact Base62 UID (~11 bytes): 6-char timestamp + 2-char seq + 3-char random entropy.
function InventoryRules.generateUid(timestampSec: number, sequence: number, rng: RngFn?): string
	local rChars: { string } = {}
	for i = 1, 3 do
		local roll = if rng then rng() else math.random()
		local idx = math.clamp(math.floor(roll * 62) + 1, 1, 62)
		rChars[i] = string.sub(BASE62, idx, idx)
	end
	return encodeBase62(timestampSec, 6) .. encodeBase62(sequence % 3844, 2) .. table.concat(rChars)
end

function InventoryRules.slotKey(slotIndex: number): string?
	if type(slotIndex) ~= "number" or slotIndex ~= math.floor(slotIndex) then
		return nil
	end
	if slotIndex < 1 or slotIndex > GameConfig.SLOTS_PER_PLOT then
		return nil
	end
	return tostring(slotIndex)
end

function InventoryRules.getCapacity(modifiers: { Modifier }?, now: number?): number
	local val = ModifierPipeline.evaluateStat(GameConfig.BASE_INVENTORY_CAP, "inventory_cap", modifiers, now)
	return math.max(GameConfig.BASE_INVENTORY_CAP, math.floor(val))
end

function InventoryRules.getCardCount(profile: ProfileData): number
	local count = 0
	for _ in profile.cards do
		count += 1
	end
	return count
end

function InventoryRules.hasCapacity(
	profile: ProfileData,
	modifiers: { Modifier }?,
	additionalCount: number?,
	now: number?
): boolean
	return (InventoryRules.getCardCount(profile) + (additionalCount or 1)) <= InventoryRules.getCapacity(modifiers, now)
end

function InventoryRules.getEquippedSlotOf(profile: ProfileData, cardUid: string): number?
	for key, uid in profile.equippedSlots do
		if uid == cardUid then
			return tonumber(key)
		end
	end
	return nil
end

-- Enforces zero duplicate UIDs across cards table and equippedSlots + referential integrity.
function InventoryRules.assertNoDuplicateUids(profile: ProfileData): (boolean, string?)
	for key, card in profile.cards do
		if card.uid ~= key then
			return false, string.format("card key '%s' mismatches card.uid '%s'", key, tostring(card.uid))
		end
	end
	local seen: { [string]: string } = {}
	for slotStr, uid in profile.equippedSlots do
		local idx = tonumber(slotStr)
		if not idx or idx < 1 or idx > GameConfig.SLOTS_PER_PLOT or idx ~= math.floor(idx) then
			return false, string.format("invalid slot key '%s'", slotStr)
		end
		if not profile.cards[uid] then
			return false, string.format("equipped slot %s references missing card '%s'", slotStr, uid)
		end
		if seen[uid] then
			return false, string.format("duplicate equipped card '%s' in slots %s and %s", uid, seen[uid], slotStr)
		end
		seen[uid] = slotStr
	end
	return true, nil
end

-- O(1) tracker (bounded by SLOTS_PER_PLOT = 20) for instant Auto-Equip Best decisions.
function InventoryRules.createLowestTracker(profile: ProfileData): LowestEquippedTracker
	local tracker: LowestEquippedTracker = { emptySlot = nil, lowestSlot = nil, lowestRate = math.huge, equippedCount = 0 }
	InventoryRules.refreshLowestTracker(tracker, profile)
	return tracker
end

function InventoryRules.refreshLowestTracker(tracker: LowestEquippedTracker, profile: ProfileData): ()
	local emptySlot: number? = nil
	local lowestSlot: number? = nil
	local lowestRate = math.huge
	local count = 0
	for slotIndex = 1, GameConfig.SLOTS_PER_PLOT do
		local uid = profile.equippedSlots[tostring(slotIndex)]
		local card = if uid then profile.cards[uid] else nil
		if card then
			count += 1
			local rate = EconomyRules.cardCashPerSec(card)
			if rate < lowestRate then
				lowestRate = rate
				lowestSlot = slotIndex
			end
		elseif emptySlot == nil then
			emptySlot = slotIndex
		end
	end
	tracker.emptySlot = emptySlot
	tracker.lowestSlot = lowestSlot
	tracker.lowestRate = if lowestSlot ~= nil then lowestRate else 0
	tracker.equippedCount = count
end

function InventoryRules.shouldAutoEquip(tracker: LowestEquippedTracker, candidate: CardInstance): (boolean, number?)
	if ExclusiveCardRules.isExclusiveCard(candidate) or not TradeRules.affectsProgression(candidate) then
		return false, nil
	end
	if tracker.emptySlot ~= nil then
		return true, tracker.emptySlot
	end
	if tracker.lowestSlot ~= nil and EconomyRules.cardCashPerSec(candidate) > tracker.lowestRate then
		return true, tracker.lowestSlot
	end
	return false, nil
end

-- Computes optimal full-plot equip plan (top SLOTS_PER_PLOT cards by cashPerSec).
function InventoryRules.computeBestEquipPlan(
	profile: ProfileData,
	maxSlots: number?
): { { slotIndex: number, cardUid: string } }
	local limit = math.min(maxSlots or GameConfig.SLOTS_PER_PLOT, GameConfig.SLOTS_PER_PLOT)
	local ranked: { { uid: string, rate: number, obtainedAt: number } } = {}
	for uid, card in profile.cards do
		if card.lockState ~= "trade_escrow" and not ExclusiveCardRules.isExclusiveCard(card) and TradeRules.affectsProgression(card) then
			table.insert(ranked, { uid = uid, rate = EconomyRules.cardCashPerSec(card), obtainedAt = card.obtainedAt })
		end
	end
	table.sort(ranked, function(a, b)
		if a.rate ~= b.rate then return a.rate > b.rate end
		if a.obtainedAt ~= b.obtainedAt then return a.obtainedAt < b.obtainedAt end
		return a.uid < b.uid
	end)
	local plan: { { slotIndex: number, cardUid: string } } = {}
	for i = 1, math.min(limit, #ranked) do
		table.insert(plan, { slotIndex = i, cardUid = ranked[i].uid })
	end
	return plan
end

local function resolveCardDef(card: CardInstance): any
	local def = AssetManifest.getCard(card.defId)
	if def then
		return def
	end
	if card.meta and type(card.meta.display) == "table" then
		return card.meta.display
	end
	return nil
end

local function matchesFilter(
	card: CardInstance,
	equippedSet: { [string]: boolean },
	filter: InventoryFilter,
	queryLower: string?
): boolean
	local def = resolveCardDef(card)
	if filter.lockedOnly and card.lockState ~= "locked" then return false end
	if filter.equippedOnly and not equippedSet[card.uid] then return false end
	if filter.mutation and card.mutationId ~= filter.mutation then return false end
	if filter.rarity and (not def or def.rarity ~= filter.rarity) then return false end
	if filter.group and (not def or def.group ~= filter.group) then return false end
	if queryLower then
		local hay = string.lower(table.concat({
			if def then def.title else "",
			if def then def.memberName else "",
			if def then def.group else "",
			if def then def.era else "",
			if def then def.concept else "",
			card.mutationId,
		}, " "))
		if not string.find(hay, queryLower, 1, true) then return false end
	end
	return true
end

-- Search, filter, and sort cards for virtualized client InventoryView.
function InventoryRules.filterAndSortCards(
	cardsMap: { [string]: CardInstance },
	equippedSlots: { [string]: string }?,
	filter: InventoryFilter?,
	sortKey: InventorySortKey?,
	ascending: boolean?
): { CardInstance }
	local equippedSet: { [string]: boolean } = {}
	if equippedSlots then
		for _, uid in equippedSlots do
			equippedSet[uid] = true
		end
	end
	local queryLower = if filter and filter.query and #filter.query > 0 then string.lower(filter.query) else nil
	local list: { CardInstance } = {}
	for _, card in cardsMap do
		if not filter or matchesFilter(card, equippedSet, filter, queryLower) then
			table.insert(list, card)
		end
	end
	local key: InventorySortKey = sortKey or "cashPerSec"
	local asc = ascending == true
	table.sort(list, function(a, b)
		if key == "cashPerSec" then
			local ra, rb = EconomyRules.cardCashPerSec(a), EconomyRules.cardCashPerSec(b)
			if ra ~= rb then return if asc then ra < rb else ra > rb end
		elseif key == "rarity" then
			local da, db = resolveCardDef(a), resolveCardDef(b)
			local sa = if da and RaritiesConfig.BY_ID[da.rarity] then RaritiesConfig.BY_ID[da.rarity].sortOrder else 0
			local sb = if db and RaritiesConfig.BY_ID[db.rarity] then RaritiesConfig.BY_ID[db.rarity].sortOrder else 0
			if sa ~= sb then return if asc then sa < sb else sa > sb end
		elseif key == "obtainedAt" then
			if a.obtainedAt ~= b.obtainedAt then return if asc then a.obtainedAt < b.obtainedAt else a.obtainedAt > b.obtainedAt end
		elseif key == "name" then
			local da, db = resolveCardDef(a), resolveCardDef(b)
			local na, nb = if da then da.title else "", if db then db.title else ""
			if na ~= nb then return if asc then na < nb else na > nb end
		end
		return a.uid < b.uid
	end)
	return list
end

return table.freeze(InventoryRules)
