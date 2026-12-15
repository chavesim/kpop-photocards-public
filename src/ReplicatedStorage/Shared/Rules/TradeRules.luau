--!strict
-- Pure Luau card trading, transferability, progression & craft eligibility rules (Release 2.01).
-- Only provably free, active, unlocked cards can be traded; paid (robux_pack), moderator grants
-- (admin_grant), exclusive cards, and unknown origins are strictly excluded from general trading.

local AssetManifest = require("../Config/AssetManifest")
local GameConfig = require("../Config/GameConfig")
local ExclusiveCardRules = require("./ExclusiveCardRules")
local Types = require("./Types")

type CardInstance = Types.CardInstance
type PendingTrade = Types.PendingTrade
type ProfileData = Types.ProfileData

local FREE_TRADE_ORIGINS: { [string]: boolean } = {
	earned_pack = true,
	free_pack = true,
	starter = true,
}

local TradeRules = {}

function TradeRules.isFreeEligibleOrigin(origin: any): boolean
	return type(origin) == "string" and FREE_TRADE_ORIGINS[origin] == true
end

function TradeRules.isNonTransferable(card: CardInstance?): boolean
	if not card then
		return true
	end
	if ExclusiveCardRules.isExclusiveCard(card) then
		return true
	end
	if card.origin == "admin_grant" or card.origin == "robux_pack" or card.origin == "exclusive" then
		return true
	end
	if type(card.meta) == "table" then
		local meta = card.meta :: { [string]: any }
		if meta.nonTransferable == true or meta.modGrant == true or meta.exclusive == true then
			return true
		end
	end
	return not TradeRules.isFreeEligibleOrigin(card.origin)
end

-- Moderator grants and exclusive cards never affect rankings, cash/s, sell value, or index/quests.
function TradeRules.affectsProgression(card: CardInstance?): boolean
	if not card then
		return false
	end
	if ExclusiveCardRules.isExclusiveCard(card) then
		return false
	end
	if card.origin == "admin_grant" or card.origin == "exclusive" then
		return false
	end
	if type(card.meta) == "table" then
		local meta = card.meta :: { [string]: any }
		if meta.noRanking == true or meta.modGrant == true or meta.exclusive == true then
			return false
		end
	end
	return true
end

function TradeRules.canOffer(card: CardInstance?): boolean
	if not card or card.lockState ~= "unlocked" then
		return false
	end
	if TradeRules.isNonTransferable(card) then
		return false
	end
	local def = AssetManifest.getCard(card.defId)
	return def ~= nil and def.status == "ACTIVE"
end

-- Prevent laundering moderator grants or exclusive cards through Craft Lab fusion.
function TradeRules.canCraft(card: CardInstance?): boolean
	if not card or card.lockState ~= "unlocked" then
		return false
	end
	if not TradeRules.affectsProgression(card) then
		return false
	end
	local def = AssetManifest.getCard(card.defId)
	return def ~= nil
end

function TradeRules.canSell(card: CardInstance?): (boolean, string?)
	if not card then
		return false, "card_not_found"
	end
	if ExclusiveCardRules.isExclusiveCard(card) then
		return false, "exclusive_card_protected"
	end
	if card.lockState == "locked" or card.lockState == "trade_escrow" then
		return false, "card_locked"
	end
	if not TradeRules.affectsProgression(card) then
		return false, "mod_grant_not_sellable"
	end
	return true, nil
end

function TradeRules.prepare(profile: ProfileData, id: string, outgoing: CardInstance, incoming: CardInstance): ()
	local received = table.clone(incoming)
	received.lockState = "unlocked"
	outgoing.lockState = "trade_escrow"
	profile.reservedV2.pendingTrade = { id = id, outgoingUid = outgoing.uid, incoming = received }
	profile.minServerVersion = GameConfig.MIN_SERVER_VERSION
end

function TradeRules.resolve(profile: ProfileData, pending: PendingTrade, committed: boolean): ()
	if profile.reservedV2.pendingTrade ~= pending then
		return
	end

	local outgoing = profile.cards[pending.outgoingUid]
	if committed then
		profile.cards[pending.outgoingUid] = nil
		profile.cards[pending.incoming.uid] = pending.incoming
		if TradeRules.affectsProgression(pending.incoming) then
			profile.indexUnlocked[tostring(pending.incoming.defId)] = true
		end
	else
		if outgoing then
			outgoing.lockState = "unlocked"
		end
	end
	profile.reservedV2.pendingTrade = nil
	profile.minServerVersion = 1
end

return table.freeze(TradeRules)
