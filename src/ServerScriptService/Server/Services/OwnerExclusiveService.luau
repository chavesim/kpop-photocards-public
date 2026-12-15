--!strict
-- Authoritative single-ownership transactional service for the Owner Exclusive Angelical card (Release 2.01).
-- * Card originates exclusively on configured owner (UserId 0) via private projection.
-- * Production gift allowlist is EMPTY and gift feature is DISABLED until owner confirms recipient account.
-- * Single transactional ownership record via DataStore:UpdateAsync (or local mock when GameId == 0).
-- * Fail-closed whenever persistence cannot be verified; atomic & idempotent one-time gift transfer.

local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local ExclusiveCardRules = require(Shared:WaitForChild("Rules"):WaitForChild("ExclusiveCardRules"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))

type CardInstance = Types.CardInstance
type ProfileData = Types.ProfileData
type ExclusiveOwnershipRecord = ExclusiveCardRules.ExclusiveOwnershipRecord
type GiftPolicyConfig = ExclusiveCardRules.GiftPolicyConfig

export type OwnerExclusiveDeps = {
	profileService: any,
	netService: any,
	plotService: any,
	economyService: any,
	analytics: any?,
}

local OwnerExclusiveService = {}

local _deps: OwnerExclusiveDeps? = nil
local _inFlight = false
local _localTest = RunService:IsStudio() and game.GameId == 0
local _store: DataStore? = if _localTest
	then nil
	else DataStoreService:GetDataStore((if RunService:IsStudio() then "STUDIO_" else "LIVE_") .. "KpopCards_ExclusiveOwnership_V1")

local _mockRecord: ExclusiveOwnershipRecord? = nil
local _lastKnownRecord: ExclusiveOwnershipRecord? = nil
local _mockPersistenceFault = false
local _policy: GiftPolicyConfig = {
	enabled = ExclusiveCardRules.DEFAULT_GIFT_POLICY.enabled,
	allowlist = {},
}

local function serverNow(): number
	return DateTime.now().UnixTimestamp
end

local function cloneRecord(rec: ExclusiveOwnershipRecord): ExclusiveOwnershipRecord
	return {
		tokenId = rec.tokenId,
		holderUserId = rec.holderUserId,
		originalOwnerUserId = rec.originalOwnerUserId,
		giftCount = rec.giftCount,
		giftedToUserId = rec.giftedToUserId,
		giftTxId = rec.giftTxId,
		updatedAt = rec.updatedAt,
	}
end

local function isPersistenceHealthy(): boolean
	if _mockPersistenceFault then
		return false
	end
	if _localTest then
		return true
	end
	local deps = _deps
	return deps ~= nil and deps.profileService.getHealthStats().dataStoreState == "Access"
end

local function readOwnershipRecord(): (ExclusiveOwnershipRecord?, string?)
	if not isPersistenceHealthy() then
		return nil, "persistence_unavailable"
	end
	if not _store then
		if not _mockRecord then
			_mockRecord = ExclusiveCardRules.createInitialRecord(serverNow())
		end
		_lastKnownRecord = cloneRecord(_mockRecord :: ExclusiveOwnershipRecord)
		return cloneRecord(_mockRecord :: ExclusiveOwnershipRecord), nil
	end
	local store = _store
	local ok, val = pcall(function()
		return store:GetAsync(ExclusiveCardRules.TOKEN_ID)
	end)
	if not ok then
		return nil, "ownership_read_failed"
	end
	if type(val) == "table" and type((val :: any).holderUserId) == "number" then
		_lastKnownRecord = cloneRecord(val :: ExclusiveOwnershipRecord)
		return cloneRecord(val :: ExclusiveOwnershipRecord), nil
	end
	local initial = ExclusiveCardRules.createInitialRecord(serverNow())
	_lastKnownRecord = cloneRecord(initial)
	return initial, nil
end

local function projectForPlayer(player: Player, profile: ProfileData, record: ExclusiveOwnershipRecord, notifyClient: boolean): ()
	local deps = _deps
	local shouldHold = player.UserId == record.holderUserId
	local existing = profile.cards[ExclusiveCardRules.UID]

	-- Remove any stale exclusive projections if this player is not the sole transactional holder
	local removedAny = false
	for uid, card in table.clone(profile.cards) do
		if ExclusiveCardRules.isExclusiveCard(card) and (not shouldHold or uid ~= ExclusiveCardRules.UID) then
			profile.cards[uid] = nil
			removedAny = true
			for slotKey, eqUid in table.clone(profile.equippedSlots) do
				if eqUid == uid then
					profile.equippedSlots[slotKey] = nil
				end
			end
			if notifyClient and deps then
				deps.netService.sendState(player, Remotes.ServerStateTypes.CardRemoved, { uid = uid })
			end
		end
	end

	-- Never leave exclusive card defId inside indexUnlocked
	profile.indexUnlocked[tostring(ExclusiveCardRules.DEF_ID)] = nil

	if shouldHold then
		local desired = ExclusiveCardRules.buildPrivateCard(record)
		local wasAbsent = existing == nil
		profile.cards[ExclusiveCardRules.UID] = desired
		if notifyClient and deps then
			if wasAbsent then
				deps.netService.sendState(player, Remotes.ServerStateTypes.CardAdded, {
					card = desired,
					newlyUnlocked = false,
					defId = desired.defId,
				})
			else
				deps.netService.sendState(player, Remotes.ServerStateTypes.CardUpdated, { card = desired })
			end
		end
	elseif removedAny and notifyClient and deps then
		deps.plotService.syncPlotSlots(player)
		deps.economyService.recomputeRate(player)
		deps.netService.sendState(player, Remotes.ServerStateTypes.SlotsUpdated, {
			equippedSlots = table.clone(profile.equippedSlots),
		})
	end
end

function OwnerExclusiveService.init(deps: OwnerExclusiveDeps): ()
	_deps = deps
end

-- Called during onPlayerAdded (and after gift commit) to project the sole holder's private copy.
function OwnerExclusiveService.reconcilePlayer(player: Player, profile: ProfileData, notifyClient: boolean?): boolean
	local record, err = readOwnershipRecord()
	if not record then
		-- Fail-closed on persistence failure: never mint/duplicate a fallback copy; strip unverified exclusive entries
		for uid, card in table.clone(profile.cards) do
			if ExclusiveCardRules.isExclusiveCard(card) then
				profile.cards[uid] = nil
			end
		end
		profile.indexUnlocked[tostring(ExclusiveCardRules.DEF_ID)] = nil
		warn("[OwnerExclusiveService] Failed to read ownership record (fail-closed): " .. tostring(err))
		return false
	end
	projectForPlayer(player, profile, record, notifyClient == true)
	return true
end

-- Checks whether `actor` may offer the sole Owner Exclusive Angelical card as a
-- unilateral one-time gift to `recipientUserId` inside the in-game Trade screen.
-- Non-yielding O(1) gate for UI/offer validation; commit still runs atomic UpdateAsync.
function OwnerExclusiveService.canOfferExclusiveTo(actor: Player?, recipientUserId: number): boolean
	local deps = _deps
	if not deps or not actor then
		return false
	end
	if not _policy.enabled or not _policy.allowlist[recipientUserId] then
		return false
	end
	if actor.UserId ~= ExclusiveCardRules.OWNER_USER_ID or recipientUserId == actor.UserId then
		return false
	end
	if not isPersistenceHealthy() then
		return false
	end
	local profile: ProfileData? = deps.profileService.getProfile(actor)
	if not profile or not profile.cards[ExclusiveCardRules.UID] then
		return false
	end
	local rec = _lastKnownRecord
	if rec and (rec.giftCount >= 1 or rec.holderUserId ~= ExclusiveCardRules.OWNER_USER_ID) then
		return false
	end
	return true
end

-- Executes the atomic, idempotent one-time ownership transfer from inside TradeService
-- ONLY after both owner (0) and allowlisted recipient confirmed the unilateral gift trade.
function OwnerExclusiveService.commitExclusiveGiftFromTrade(
	owner: Player,
	recipient: Player,
	tradeId: string
): (boolean, any)
	local deps = _deps
	if not deps then
		return false, { error = "service_not_initialized" }
	end
	if not owner or owner.UserId ~= ExclusiveCardRules.OWNER_USER_ID then
		if deps.analytics then
			deps.analytics.logCustom(owner, "ExploitStrike", { reason = "unauthorized_exclusive_gift" })
		end
		return false, { error = "unauthorized_not_owner" }
	end
	if not recipient or type(recipient.UserId) ~= "number" or recipient.UserId == owner.UserId then
		return false, { error = "invalid_recipient" }
	end
	if _inFlight then
		return false, { error = "gift_in_progress" }
	end
	if not isPersistenceHealthy() then
		return false, { error = "persistence_unavailable" }
	end

	local txId = if type(tradeId) == "string" and #tradeId >= 4 then tradeId else HttpService:GenerateGUID(false)
	local req: ExclusiveCardRules.GiftRequest = {
		actorUserId = owner.UserId,
		recipientUserId = recipient.UserId,
		confirmed = true,
		confirmRecipientUserId = recipient.UserId,
		confirmPhrase = ExclusiveCardRules.makeExpectedConfirmPhrase(recipient.UserId),
		txId = txId,
		now = serverNow(),
	}

	_inFlight = true
	local okRun, outOk, outData = pcall(function(): (boolean, any)
		local committedRecord: ExclusiveOwnershipRecord? = nil
		local transitionOk = false
		local transitionStatus = "ownership_commit_failed"

		if not _store then
			-- Local isolated mock transaction (GameId == 0 only)
			local nextRec, ok, status = ExclusiveCardRules.applyGiftTransition(_mockRecord, req, _policy)
			transitionOk = ok
			transitionStatus = status
			if ok and nextRec then
				_mockRecord = cloneRecord(nextRec)
				_lastKnownRecord = cloneRecord(nextRec)
				committedRecord = cloneRecord(nextRec)
			end
		else
			local store = _store
			local updateOk, resOrErr = pcall(function()
				return store:UpdateAsync(ExclusiveCardRules.TOKEN_ID, function(previous)
					local prevRec: ExclusiveOwnershipRecord? = if type(previous) == "table" and type((previous :: any).holderUserId) == "number"
						then previous :: ExclusiveOwnershipRecord
						else nil
					local nextRec, ok, status = ExclusiveCardRules.applyGiftTransition(prevRec, req, _policy)
					transitionOk = ok
					transitionStatus = status
					if ok and nextRec then
						return nextRec
					end
					return nil -- Abort DataStore write cleanly
				end)
			end)
			if not updateOk then
				transitionOk = false
				transitionStatus = "datastore_update_failed"
				warn("[OwnerExclusiveService] UpdateAsync failed: " .. tostring(resOrErr))
			elseif transitionOk and type(resOrErr) == "table" then
				_lastKnownRecord = cloneRecord(resOrErr :: ExclusiveOwnershipRecord)
				committedRecord = cloneRecord(resOrErr :: ExclusiveOwnershipRecord)
			end
		end

		if not transitionOk or not committedRecord then
			if deps.analytics then
				deps.analytics.logCustom(owner, "ExclusiveGiftRejected", {
					actorUserId = owner.UserId,
					recipientUserId = req.recipientUserId,
					reason = transitionStatus,
				})
			end
			return false, { error = transitionStatus }
		end

		-- Reconcile live projections on both father and recipient
		local ownerProfile: ProfileData? = deps.profileService.getProfile(owner)
		if ownerProfile then
			projectForPlayer(owner, ownerProfile, committedRecord, true)
			deps.profileService.saveImmediate(owner)
		end

		local recProfile: ProfileData? = deps.profileService.getProfile(recipient)
		if recProfile then
			projectForPlayer(recipient, recProfile, committedRecord, true)
			deps.profileService.saveImmediate(recipient)
		end

		if deps.analytics then
			deps.analytics.logCustom(owner, "ExclusiveGiftCommitted", {
				actorUserId = owner.UserId,
				recipientUserId = committedRecord.holderUserId,
				txId = committedRecord.giftTxId,
				status = transitionStatus,
				via = "in_game_trade",
			})
		end

		return true, {
			status = transitionStatus,
			holderUserId = committedRecord.holderUserId,
			giftCount = committedRecord.giftCount,
			txId = committedRecord.giftTxId,
		}
	end)
	_inFlight = false

	if not okRun then
		warn("[OwnerExclusiveService] commitExclusiveGiftFromTrade internal error: " .. tostring(outOk))
		return false, { error = "exclusive_gift_internal_error" }
	end
	return outOk, outData
end

-- Studio-only local test hooks (GameId == 0 ONLY; strict no-op in live/published servers).
function OwnerExclusiveService._setLocalTestPolicy(enabled: boolean, allowlist: { [number]: boolean }): ()
	if not _localTest then
		return
	end
	local copy: { [number]: boolean } = {}
	for k, v in allowlist do
		if type(k) == "number" and v == true then
			copy[k] = true
		end
	end
	_policy = { enabled = enabled == true, allowlist = copy }
end

function OwnerExclusiveService._setLocalPersistenceFault(fault: boolean): ()
	if not _localTest then
		return
	end
	_mockPersistenceFault = fault == true
end

function OwnerExclusiveService._getLocalOwnershipSnapshot(): ExclusiveOwnershipRecord?
	if not _localTest or not _mockRecord then
		return nil
	end
	return cloneRecord(_mockRecord)
end

return table.freeze(OwnerExclusiveService)
