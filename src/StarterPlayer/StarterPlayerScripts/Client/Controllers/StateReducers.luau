--!strict
-- Pure delta reducers for StateController ServerState packets.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local InventoryRules = require(Shared:WaitForChild("Rules"):WaitForChild("InventoryRules"))
local ModifierPipeline = require(Shared:WaitForChild("Rules"):WaitForChild("ModifierPipeline"))
local TradeRules = require(Shared:WaitForChild("Rules"):WaitForChild("TradeRules"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))

type ClientSnapshot = Types.ClientSnapshot
type CardInstance = Types.CardInstance
type EconomySyncState = Types.EconomySyncState

local StateReducers = {}

function StateReducers.applyEconomySync(snap: ClientSnapshot, payload: any): EconomySyncState?
	if type(payload) ~= "table" then
		return nil
	end
	local econ = if payload.economy then payload.economy else payload
	snap.economy = econ :: EconomySyncState
	return snap.economy
end

function StateReducers.applyCardAdded(snap: ClientSnapshot, payload: any): CardInstance?
	if type(payload) ~= "table" then
		return nil
	end
	local card: CardInstance? = if payload.card then payload.card else payload
	if not card or type(card.uid) ~= "string" then
		return nil
	end
	snap.cards[card.uid] = card
	if type(card.defId) == "number" and TradeRules.affectsProgression(card) then
		snap.indexUnlocked[tostring(card.defId)] = true
	end
	if type(payload.totalPacksOpened) == "number" then
		snap.totalPacksOpened = payload.totalPacksOpened
	end
	return card
end

function StateReducers.applyCardRemoved(snap: ClientSnapshot, payload: any): number
	local removedUids: { string } = {}
	if type(payload) == "string" then
		table.insert(removedUids, payload)
	elseif type(payload) == "table" then
		if type(payload.uid) == "string" then
			table.insert(removedUids, payload.uid)
		elseif type(payload.cardUid) == "string" then
			table.insert(removedUids, payload.cardUid)
		elseif type(payload.uids) == "table" then
			for _, u in payload.uids do
				if type(u) == "string" then
					table.insert(removedUids, u)
				end
			end
		end
	end
	for _, uid in removedUids do
		snap.cards[uid] = nil
		for slotKey, eqUid in snap.equippedSlots do
			if eqUid == uid then
				snap.equippedSlots[slotKey] = nil
			end
		end
	end
	return #removedUids
end

function StateReducers.applyCardUpdated(snap: ClientSnapshot, payload: any): boolean
	if type(payload) ~= "table" then
		return false
	end
	if payload.card and type(payload.card.uid) == "string" then
		snap.cards[payload.card.uid] = payload.card
		return true
	elseif type(payload.uid) == "string" and type(payload.defId) == "number" then
		snap.cards[payload.uid] = payload :: CardInstance
		return true
	elseif type(payload.cardUid) == "string" and snap.cards[payload.cardUid] then
		local existing = snap.cards[payload.cardUid]
		local ls = payload.lockState
		if ls == "unlocked" or ls == "locked" or ls == "trade_escrow" then
			existing.lockState = ls
		end
		return true
	end
	return false
end

function StateReducers.applySlotsUpdated(snap: ClientSnapshot, payload: any): boolean
	if type(payload) ~= "table" then
		return false
	end
	snap.equippedSlots = if type(payload.equippedSlots) == "table" then payload.equippedSlots else payload
	return true
end

function StateReducers.applyEntitlementsUpdated(snap: ClientSnapshot, payload: any): boolean
	if type(payload) ~= "table" then
		return false
	end
	local ent = if type(payload.entitlements) == "table" then payload.entitlements else payload
	snap.entitlements = ent
	if type(payload.inventoryCap) == "number" then
		snap.inventoryCap = payload.inventoryCap
	else
		snap.inventoryCap = InventoryRules.getCapacity(ModifierPipeline.buildFromEntitlements(ent))
	end
	return true
end

function StateReducers.applyProgressionUpdated(snap: ClientSnapshot, payload: any): boolean
	if type(payload) ~= "table" then
		return false
	end
	snap.progression = if type(payload.progression) == "table" then payload.progression else payload
	return true
end

function StateReducers.applyLiveEventUpdated(snap: ClientSnapshot, payload: any): boolean
	if type(payload) ~= "table" then
		return false
	end
	snap.liveEvent = if type(payload.liveEvent) == "table" then payload.liveEvent else payload
	return true
end

function StateReducers.applyWheelResult(snap: ClientSnapshot, payload: any): boolean
	if type(payload) ~= "table" then
		return false
	end
	if type(payload.nextFreeSpinAt) == "number" then
		snap.nextFreeSpinAt = payload.nextFreeSpinAt
	end
	return true
end

return StateReducers
