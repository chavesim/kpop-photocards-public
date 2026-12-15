--!strict
-- Client state store for Kpop Cards.
-- Hydrates from GetSnapshot, applies ServerState deltas, and provides 0-byte/s cash interpolation.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local EventsConfig = require(Shared:WaitForChild("Config"):WaitForChild("EventsConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local EconomyRules = require(Shared:WaitForChild("Rules"):WaitForChild("EconomyRules"))
local ModifierPipeline = require(Shared:WaitForChild("Rules"):WaitForChild("ModifierPipeline"))
local SynergyRules = require(Shared:WaitForChild("Rules"):WaitForChild("SynergyRules"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))
local StateReducers = require(script.Parent:WaitForChild("StateReducers"))

export type ClientSnapshot = Types.ClientSnapshot
export type EconomySyncState = Types.EconomySyncState
export type OfflineEarningsResult = Types.OfflineEarningsResult

type Listener = (any) -> ()

local StateController = {}

local _net: any = nil
local _snapshot: ClientSnapshot? = nil
local _serverClockOffset = 0
local _listeners: { [string]: { Listener } } = {}
local _unsubs: { () -> () } = {}
local _brokenAssets: { [number]: string } = {}
local _lastOfflineSummary: OfflineEarningsResult? = nil
local _lastDirectorResponse: any = nil

local function nowUnix(): number
	return DateTime.now().UnixTimestamp
end

local function updateClockOffset(sync: EconomySyncState?): ()
	if sync and type(sync.lastSyncTimestamp) == "number" and sync.lastSyncTimestamp > 0 then
		_serverClockOffset = sync.lastSyncTimestamp - nowUnix()
	end
end

local function notify(key: string, payload: any): ()
	local list = _listeners[key]
	if list then
		for _, fn in table.clone(list) do
			task.spawn(fn, payload)
		end
	end
end

local function applyFullSnapshot(snap: ClientSnapshot): ()
	_snapshot = snap
	updateClockOffset(snap.economy)
	notify("snapshot", snap)
	notify("economy", snap.economy)
	notify("cards", snap.cards)
	notify("slots", snap.equippedSlots)
	notify("index", snap.indexUnlocked)
	notify("entitlements", snap.entitlements)
	notify("policy", snap.policy)
	notify("killSwitches", snap.killSwitches)
	notify("settings", snap.settings)
	notify("progression", snap.progression)
	notify("liveEvent", snap.liveEvent)
end

local function bindRemoteHandlers(): ()
	local S = Remotes.ServerStateTypes
	local function listen(stateType: string, fn: (any) -> ()): ()
		table.insert(_unsubs, _net.onState(stateType, fn))
	end

	listen(S.Snapshot, function(payload: any)
		if type(payload) == "table" and payload.economy then
			applyFullSnapshot(payload :: ClientSnapshot)
		end
	end)
	listen(S.EconomySync, function(payload: any)
		if not _snapshot then
			return
		end
		local econ = StateReducers.applyEconomySync(_snapshot, payload)
		if econ then
			updateClockOffset(econ)
			notify("economy", econ)
		end
	end)
	listen(S.CardAdded, function(payload: any)
		if not _snapshot then
			return
		end
		local card = StateReducers.applyCardAdded(_snapshot, payload)
		if card then
			notify("cards", _snapshot.cards)
			notify("index", _snapshot.indexUnlocked)
			notify("cardAdded", card)
		end
	end)
	listen(S.PackProgressUpdated, function(payload: any)
		if _snapshot and type(payload) == "table" and type(payload.packProgress) == "table" then
			_snapshot.packProgress = payload.packProgress
			if type(payload.totalPacksOpened) == "number" then
				_snapshot.totalPacksOpened = payload.totalPacksOpened
			end
			notify("packProgress", payload.packProgress)
		end
	end)
	listen(S.CardRemoved, function(payload: any)
		if _snapshot and StateReducers.applyCardRemoved(_snapshot, payload) > 0 then
			notify("cards", _snapshot.cards)
			notify("slots", _snapshot.equippedSlots)
		end
	end)
	listen(S.CardUpdated, function(payload: any)
		if _snapshot and StateReducers.applyCardUpdated(_snapshot, payload) then
			notify("cards", _snapshot.cards)
		end
	end)
	listen(S.SlotsUpdated, function(payload: any)
		if _snapshot and StateReducers.applySlotsUpdated(_snapshot, payload) then
			notify("slots", _snapshot.equippedSlots)
		end
	end)
	listen(S.EntitlementsUpdated, function(payload: any)
		if _snapshot and StateReducers.applyEntitlementsUpdated(_snapshot, payload) then
			notify("entitlements", _snapshot.entitlements)
		end
	end)
	listen(S.PolicyUpdated, function(payload: any)
		if _snapshot and type(payload) == "table" then
			_snapshot.policy = if type(payload.policy) == "table" then payload.policy else payload
			notify("policy", _snapshot.policy)
		end
	end)
	listen(S.KillSwitchUpdated, function(payload: any)
		if _snapshot and type(payload) == "table" then
			_snapshot.killSwitches = if type(payload.killSwitches) == "table" then payload.killSwitches else payload
			notify("killSwitches", _snapshot.killSwitches)
		end
	end)
	listen(S.OfflineSummary, function(payload: any)
		if type(payload) == "table" then
			_lastOfflineSummary = payload :: OfflineEarningsResult
			notify("offlineSummary", payload)
		end
	end)
	listen(S.Toast, function(payload: any)
		notify("toast", payload)
	end)
	listen(S.DirectorResponse, function(payload: any)
		_lastDirectorResponse = payload
		notify("directorResponse", payload)
	end)
	listen(S.ProgressionUpdated, function(payload: any)
		if _snapshot and StateReducers.applyProgressionUpdated(_snapshot, payload) then
			notify("progression", _snapshot.progression)
		end
	end)
	listen(S.LiveEventUpdated, function(payload: any)
		if _snapshot and StateReducers.applyLiveEventUpdated(_snapshot, payload) then
			notify("liveEvent", _snapshot.liveEvent)
		end
	end)
	listen(S.WheelResult, function(payload: any)
		if _snapshot and StateReducers.applyWheelResult(_snapshot, payload) then
			notify("wheelResult", payload)
		end
	end)
end

function StateController.init(netController: any): ()
	_net = netController
	bindRemoteHandlers()
end

function StateController.hydrate(): ClientSnapshot?
	if not _net then
		return nil
	end
	local snap = _net.requestSnapshot()
	if snap then
		applyFullSnapshot(snap)
	end
	return snap
end

function StateController.getSnapshot(): ClientSnapshot?
	return _snapshot
end

function StateController.getInterpolatedCash(): (number, number)
	local snap = _snapshot
	if not snap or not snap.economy then
		return 0, 0
	end
	return EconomyRules.interpolateCash(snap.economy, nowUnix() + _serverClockOffset)
end

function StateController.getEarnedPackLuckMultiplier(): number
	local snap = _snapshot
	local event = if snap and type(snap.liveEvent) == "table" then snap.liveEvent.activeEvent else nil
	local modifiers = if type(event) == "table" then EventsConfig.getEventModifiers(event) else {}
	return ModifierPipeline.evaluateMutationLuck(modifiers, nowUnix() + _serverClockOffset)
end

function StateController.getRemainingPackCollections(packId: string): number?
	local snap = _snapshot
	if not snap or not snap.packProgress then
		return nil
	end
	if packId == "Base" and next(snap.cards) == nil
		and nowUnix() + _serverClockOffset >= snap.packProgress.debutRescueAt then
		return 0
	end
	return snap.packProgress.remainingByPack[packId]
end

function StateController.getStageSynergy(): SynergyRules.SynergyReport
	local snap = _snapshot
	if not snap or type(snap.equippedSlots) ~= "table" or type(snap.cards) ~= "table" then
		return SynergyRules.evaluate(nil, nil)
	end
	local equippedCards: { Types.CardInstance } = {}
	local seen: { [string]: boolean } = {}
	for _, uid in snap.equippedSlots do
		if type(uid) == "string" and not seen[uid] then
			local card = snap.cards[uid]
			if card then
				seen[uid] = true
				table.insert(equippedCards, card)
			end
		end
	end
	return SynergyRules.evaluate(equippedCards, nil)
end

function StateController.getEquippedSlotForCard(cardUid: string): number?
	local snap = _snapshot
	if not snap then
		return nil
	end
	for slotStr, uid in snap.equippedSlots do
		if uid == cardUid then
			return tonumber(slotStr)
		end
	end
	return nil
end

function StateController.setLocalSetting(key: string, value: boolean): ()
	local snap = _snapshot
	if snap and snap.settings then
		(snap.settings :: any)[key] = value
		notify("settings", snap.settings)
	end
	if _net then
		_net.sendIntent(Remotes.IntentTypes.UpdateSetting, { key = key, value = value })
	end
end

function StateController.recordBrokenAsset(defId: number, assetId: string): boolean
	if _brokenAssets[defId] ~= nil then
		return false
	end
	_brokenAssets[defId] = assetId
	notify("brokenAssets", _brokenAssets)
	return true
end

function StateController.getBrokenAssets(): { [number]: string }
	return _brokenAssets
end

function StateController.getLastOfflineSummary(): OfflineEarningsResult?
	return _lastOfflineSummary
end

function StateController.getLastDirectorResponse(): any
	return _lastDirectorResponse
end

function StateController.subscribe(key: string, callback: Listener): () -> ()
	local list = _listeners[key]
	if not list then
		list = {}
		_listeners[key] = list
	end
	table.insert(list, callback)
	local active = true
	return function()
		if not active then
			return
		end
		active = false
		local current = _listeners[key]
		if current then
			local idx = table.find(current, callback)
			if idx then
				table.remove(current, idx)
			end
		end
	end
end

function StateController.destroy(): ()
	for _, unsub in _unsubs do
		unsub()
	end
	table.clear(_unsubs)
	table.clear(_listeners)
	_snapshot = nil
end

return StateController
