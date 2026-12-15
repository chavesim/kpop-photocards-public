--!strict
-- Pure Luau economy rules: card cash/sec, plot cash/sec, deterministic interpolation,
-- server offline earnings with clock-skew & 12h cap protection, and finite/non-negative validators.

local AssetManifest = require("../Config/AssetManifest")
local GameConfig = require("../Config/GameConfig")
local MutationsConfig = require("../Config/MutationsConfig")
local RaritiesConfig = require("../Config/RaritiesConfig")
local ModifierPipeline = require("./ModifierPipeline")
local TradeRules = require("./TradeRules")
local Types = require("./Types")

export type CardInstance = Types.CardInstance
export type CardDefinition = Types.CardDefinition
export type ProfileData = Types.ProfileData
export type Modifier = Types.Modifier
export type EconomySyncState = Types.EconomySyncState
export type OfflineEarningsResult = Types.OfflineEarningsResult

local EconomyRules = {}

function EconomyRules.isFiniteNonNegative(value: any): boolean
	if type(value) ~= "number" then
		return false
	end
	if value ~= value or value == math.huge or value == -math.huge then
		return false
	end
	return value >= 0
end

function EconomyRules.sanitizeAmount(value: any): number
	if not EconomyRules.isFiniteNonNegative(value) then
		return 0
	end
	return value :: number
end

function EconomyRules.canAfford(balance: number, cost: number): boolean
	if not EconomyRules.isFiniteNonNegative(balance) or not EconomyRules.isFiniteNonNegative(cost) then
		return false
	end
	return balance >= cost
end

-- Computes a single card's base cash/sec (rarity base * mutation multiplier).
-- Retired cards owned by a player STILL earn cash so tombstones never break saves.
function EconomyRules.cardCashPerSec(card: CardInstance, cardDef: CardDefinition?): number
	if not TradeRules.affectsProgression(card) then
		return 0
	end
	local def = cardDef or AssetManifest.getCard(card.defId)
	if not def then
		return 0
	end
	local rarity = RaritiesConfig.get(def.rarity)
	if not rarity then
		return 0
	end
	local mutation = MutationsConfig.get(card.mutationId)
	local mutMult = if mutation then mutation.cashMultiplier else 1.0
	local rate = rarity.baseCashPerSec * mutMult
	return EconomyRules.sanitizeAmount(rate)
end

-- Computes total plot cash/sec across all uniquely equipped slots, applying ModifierPipeline & SynergyEvaluator.
function EconomyRules.plotCashPerSec(
	profile: ProfileData,
	modifiers: { Modifier }?,
	now: number?
): number
	local baseSum = 0
	local equippedCards: { CardInstance } = {}
	local seenUids: { [string]: boolean } = {}

	for slotKey, cardUid in profile.equippedSlots do
		local slotIdx = tonumber(slotKey)
		if slotIdx and slotIdx >= 1 and slotIdx <= GameConfig.SLOTS_PER_PLOT and slotIdx == math.floor(slotIdx) then
			if not seenUids[cardUid] then
				local card = profile.cards[cardUid]
				if card then
					seenUids[cardUid] = true
					table.insert(equippedCards, card)
					baseSum += EconomyRules.cardCashPerSec(card)
				end
			end
		end
	end

	local cashMult = ModifierPipeline.evaluateCashMultiplier(modifiers, equippedCards, nil, now)
	return EconomyRules.sanitizeAmount(baseSum * cashMult)
end

-- Deterministic uncollected cash interpolation (0 bytes/sec steady-state network traffic).
function EconomyRules.interpolateUncollected(sync: EconomySyncState, now: number): number
	local baseUncollected = EconomyRules.sanitizeAmount(sync.uncollectedCash)
	local rate = EconomyRules.sanitizeAmount(sync.moneyPerSec)
	if not EconomyRules.isFiniteNonNegative(now) or not EconomyRules.isFiniteNonNegative(sync.lastSyncTimestamp) then
		return baseUncollected
	end
	local dt = math.max(0, now - sync.lastSyncTimestamp)
	return EconomyRules.sanitizeAmount(baseUncollected + (rate * dt))
end

-- Deterministic total cash display interpolation (stored balance + accrued uncollected).
function EconomyRules.interpolateCash(sync: EconomySyncState, now: number): (number, number)
	local stored = EconomyRules.sanitizeAmount(sync.storedBalance)
	local uncollected = EconomyRules.interpolateUncollected(sync, now)
	return stored, uncollected
end

-- Server-only offline earnings calculation using DateTime.now().UnixTimestamp.
-- Rejects invalid/zero timestamps (<= MIN_VALID_TIMESTAMP), clamps negative clock skew to 0,
-- and enforces a hard cap (default 12h = 43200s).
function EconomyRules.computeOfflineEarnings(
	lastLogoutTime: number,
	now: number,
	cashPerSec: number,
	capSeconds: number?
): OfflineEarningsResult
	if not EconomyRules.isFiniteNonNegative(lastLogoutTime) or lastLogoutTime <= GameConfig.MIN_VALID_TIMESTAMP then
		return {
			elapsedSec = 0,
			cappedSec = 0,
			earnedCash = 0,
			valid = false,
			reason = "invalid_last_logout_timestamp",
		}
	end

	if not EconomyRules.isFiniteNonNegative(now) or now <= GameConfig.MIN_VALID_TIMESTAMP then
		return {
			elapsedSec = 0,
			cappedSec = 0,
			earnedCash = 0,
			valid = false,
			reason = "invalid_current_timestamp",
		}
	end

	local rawElapsed = now - lastLogoutTime
	if rawElapsed <= 0 then
		return {
			elapsedSec = 0,
			cappedSec = 0,
			earnedCash = 0,
			valid = true,
			reason = "clock_skew_or_zero_elapsed",
		}
	end

	local safeCap = if capSeconds ~= nil and EconomyRules.isFiniteNonNegative(capSeconds)
		then capSeconds
		else GameConfig.OFFLINE_CAP_SECONDS
	local cappedSec = math.min(rawElapsed, safeCap)
	local safeRate = EconomyRules.sanitizeAmount(cashPerSec)
	local earned = math.floor(cappedSec * safeRate)

	return {
		elapsedSec = math.floor(rawElapsed),
		cappedSec = math.floor(cappedSec),
		earnedCash = EconomyRules.sanitizeAmount(earned),
		valid = true,
		reason = nil,
	}
end

-- Duplicate sink value when selling a card.
function EconomyRules.cardSellValue(card: CardInstance, cardDef: CardDefinition?): number
	if not TradeRules.affectsProgression(card) then
		return 0
	end
	local rate = EconomyRules.cardCashPerSec(card, cardDef)
	return math.max(10, math.floor(rate * GameConfig.SELL_REFUND_SECONDS))
end

return table.freeze(EconomyRules)
