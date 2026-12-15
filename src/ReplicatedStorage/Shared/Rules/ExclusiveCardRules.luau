--!strict
-- Pure Luau rules for the Owner Exclusive Angelical card (Release 2.01).
-- Zero Roblox engine globals so Lune unit tests execute directly.
-- Privacy & safety guarantees:
--   * Generic placeholder artwork only (no personal photo, no real name/PII, no real recipient ID).
--   * Production gift allowlist is EMPTY and gift feature is DISABLED until owner confirms recipient account.
--   * Single transactional ownership model: holderUserId starts at owner (0) and may transfer
--     at most once (giftCount: 0 -> 1) atomically and idempotently, never duplicating or re-gifting.

local Types = require("./Types")

export type CardInstance = Types.CardInstance
export type CardDefinition = Types.CardDefinition

export type ExclusiveOwnershipRecord = {
	tokenId: string,
	holderUserId: number,
	originalOwnerUserId: number,
	giftCount: number,
	giftedToUserId: number?,
	giftTxId: string?,
	updatedAt: number,
}

export type GiftRequest = {
	actorUserId: number,
	recipientUserId: number,
	confirmed: boolean,
	confirmRecipientUserId: number,
	confirmPhrase: string,
	txId: string,
	now: number,
}

export type GiftPolicyConfig = {
	enabled: boolean,
	allowlist: { [number]: boolean },
}

local ExclusiveCardRules = {}

ExclusiveCardRules.TOKEN_ID = "EXCLUSIVE_ANGELICAL_01"
ExclusiveCardRules.DEF_ID = 9001 -- Outside public AssetManifest (1..295); never in packs/catalog/Photobook
ExclusiveCardRules.UID = "EXCL-ANGELICAL-01"
ExclusiveCardRules.OWNER_USER_ID = 0
ExclusiveCardRules.MUTATION_ID = "Celestial" :: Types.MutationId

-- Production default: disabled with EMPTY allowlist (no real recipient filled in public bundle).
ExclusiveCardRules.DEFAULT_GIFT_POLICY = table.freeze({
	enabled = false,
	allowlist = table.freeze({}) :: { [number]: boolean },
})

-- Generic temporary visual metadata only (zero personal photo, zero personal name/PII).
function ExclusiveCardRules.getGenericDisplay(): { [string]: any }
	return {
		defId = ExclusiveCardRules.DEF_ID,
		title = "Angelical Exclusiva #01",
		memberName = "Angelical Exclusiva",
		group = "EXCLUSIVA",
		era = "Única",
		concept = "Exclusiva",
		rarity = "Secret",
		imageAssetId = "", -- Generic fallback emblem only; never loads a personal photo
		status = "ACTIVE",
		fallback = {
			primaryColor = { r = 241, g = 234, b = 219 },
			secondaryColor = { r = 193, g = 155, b = 82 },
			monogram = "AE",
			motif = "halo",
		},
	}
end

function ExclusiveCardRules.makeExpectedConfirmPhrase(recipientUserId: number): string
	return "PRESENTEAR:" .. tostring(recipientUserId)
end

function ExclusiveCardRules.createInitialRecord(now: number): ExclusiveOwnershipRecord
	return {
		tokenId = ExclusiveCardRules.TOKEN_ID,
		holderUserId = ExclusiveCardRules.OWNER_USER_ID,
		originalOwnerUserId = ExclusiveCardRules.OWNER_USER_ID,
		giftCount = 0,
		giftedToUserId = nil,
		giftTxId = nil,
		updatedAt = math.floor(now),
	}
end

function ExclusiveCardRules.isExclusiveCard(card: CardInstance?): boolean
	if not card then
		return false
	end
	if card.origin == "exclusive" or card.defId == ExclusiveCardRules.DEF_ID or card.uid == ExclusiveCardRules.UID then
		return true
	end
	return type(card.meta) == "table" and (card.meta :: { [string]: any }).exclusive == true
end

function ExclusiveCardRules.buildPrivateCard(record: ExclusiveOwnershipRecord): CardInstance
	return {
		uid = ExclusiveCardRules.UID,
		defId = ExclusiveCardRules.DEF_ID,
		mutationId = ExclusiveCardRules.MUTATION_ID,
		obtainedAt = record.updatedAt,
		origin = "exclusive",
		lockState = "locked",
		meta = {
			exclusive = true,
			nonTransferable = true,
			noRanking = true,
			tokenId = record.tokenId,
			gifted = record.giftCount > 0,
			display = ExclusiveCardRules.getGenericDisplay(),
		},
	}
end

-- Pure transactional state transition executed inside DataStore:UpdateAsync.
-- Returns (nextRecord, ok, statusOrReason).
function ExclusiveCardRules.applyGiftTransition(
	current: ExclusiveOwnershipRecord?,
	req: GiftRequest,
	policy: GiftPolicyConfig
): (ExclusiveOwnershipRecord?, boolean, string)
	if not policy or policy.enabled ~= true then
		return nil, false, "exclusive_gift_disabled"
	end
	if type(req.actorUserId) ~= "number" or req.actorUserId ~= ExclusiveCardRules.OWNER_USER_ID then
		return nil, false, "unauthorized_not_owner"
	end
	if type(req.recipientUserId) ~= "number" or req.recipientUserId ~= math.floor(req.recipientUserId) or req.recipientUserId == 0 then
		return nil, false, "invalid_recipient"
	end
	if req.recipientUserId == req.actorUserId then
		return nil, false, "cannot_gift_self"
	end
	if not policy.allowlist or policy.allowlist[req.recipientUserId] ~= true then
		return nil, false, "recipient_not_allowlisted"
	end
	if req.confirmed ~= true or req.confirmRecipientUserId ~= req.recipientUserId then
		return nil, false, "confirmation_mismatch"
	end
	if req.confirmPhrase ~= ExclusiveCardRules.makeExpectedConfirmPhrase(req.recipientUserId) then
		return nil, false, "confirmation_phrase_invalid"
	end
	if type(req.txId) ~= "string" or #req.txId < 4 or #req.txId > 64 then
		return nil, false, "invalid_tx_id"
	end

	local record = current or ExclusiveCardRules.createInitialRecord(req.now)

	-- Idempotent replay of the exact same committed transfer
	if record.giftCount == 1 and record.giftTxId == req.txId and record.giftedToUserId == req.recipientUserId and record.holderUserId == req.recipientUserId then
		return record, true, "idempotent_already_gifted"
	end

	-- Strict one-time rule: never allow a second gift or re-gifting
	if record.giftCount >= 1 or record.giftedToUserId ~= nil then
		return nil, false, "already_gifted_once"
	end
	if record.holderUserId ~= ExclusiveCardRules.OWNER_USER_ID then
		return nil, false, "not_current_holder"
	end

	local nextRecord: ExclusiveOwnershipRecord = {
		tokenId = record.tokenId,
		holderUserId = req.recipientUserId,
		originalOwnerUserId = ExclusiveCardRules.OWNER_USER_ID,
		giftCount = 1,
		giftedToUserId = req.recipientUserId,
		giftTxId = req.txId,
		updatedAt = math.floor(req.now),
	}
	return nextRecord, true, "gifted"
end

return table.freeze(ExclusiveCardRules)
