--!strict
-- Pure Luau progression & retention rules for Kpop Cards:
-- Encore Rebirth cost & modifiers, 7-day Daily Reward streak & cooldowns,
-- Quest progress, Binder milestone progress (total & per-group), Promo Code normalization, and Pity floor checks.
-- Zero Roblox engine service dependencies so Lune headless tests run directly.

local ProgressionConfig = require("../Config/ProgressionConfig")
local Types = require("./Types")

export type CardDefinition = Types.CardDefinition
export type Modifier = Types.Modifier
export type ProfileData = Types.ProfileData
export type QuestDefinition = ProgressionConfig.QuestDefinition
export type BinderMilestoneDefinition = ProgressionConfig.BinderMilestoneDefinition
export type PityRarity = "Legendary" | "Epic"

local MAX_REBIRTH_EXPONENT = 30

local ProgressionRules = {}

local function isFiniteNonNegative(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge and value >= 0
end

local function sanitizeCount(value: any): number
	if not isFiniteNonNegative(value) then
		return 0
	end
	return math.floor(value :: number)
end

-- Computes the Cash cost for the next Encore Rebirth given the player's current rebirth count.
function ProgressionRules.getRebirthCost(rebirths: number): number
	local cfg = ProgressionConfig.REBIRTH_CONFIG
	local n = math.min(sanitizeCount(rebirths), MAX_REBIRTH_EXPONENT)
	local rawCost = cfg.baseCashCost * (cfg.costMultiplierPerRebirth ^ n)
	if not isFiniteNonNegative(rawCost) then
		return math.floor(cfg.baseCashCost * (cfg.costMultiplierPerRebirth ^ MAX_REBIRTH_EXPONENT))
	end
	return math.floor(rawCost)
end

-- Builds dynamic Modifier entries matching ModifierPipeline.luau ("cash_mult" mul + "mutation_luck" add).
function ProgressionRules.getRebirthModifiers(rebirths: number): { Modifier }
	local n = sanitizeCount(rebirths)
	if n <= 0 then
		return {}
	end
	local cfg = ProgressionConfig.REBIRTH_CONFIG
	return {
		{
			id = "rebirth_cash_mult",
			stat = "cash_mult",
			op = "mul",
			value = 1 + (n * cfg.cashMultBonusPerRebirth),
		},
		{
			id = "rebirth_mutation_luck",
			stat = "mutation_luck",
			op = "add",
			value = n * cfg.luckBonusPerRebirth,
		},
	}
end

-- Returns true if the player can claim their next Daily Reward at Unix timestamp `now`.
function ProgressionRules.canClaimDaily(lastClaimAt: number?, now: number): boolean
	if not isFiniteNonNegative(now) or now <= 0 then
		return false
	end
	if lastClaimAt == nil or not isFiniteNonNegative(lastClaimAt) or (lastClaimAt :: number) <= 0 then
		return true
	end
	local lastTs = lastClaimAt :: number
	if now < lastTs then
		return false
	end
	return (now - lastTs) >= ProgressionConfig.DAILY_COOLDOWN_SECONDS
end

-- Returns the Unix timestamp when the next Daily Reward becomes claimable (0 if never claimed).
function ProgressionRules.getNextDailyAt(lastClaimAt: number?): number
	if lastClaimAt == nil or not isFiniteNonNegative(lastClaimAt) or (lastClaimAt :: number) <= 0 then
		return 0
	end
	return math.floor(lastClaimAt :: number) + ProgressionConfig.DAILY_COOLDOWN_SECONDS
end

-- Computes the 1..7 day index to grant for the next Daily Reward claim.
-- Resets to Day 1 if never claimed, if the 48h grace window elapsed, or after completing Day 7.
function ProgressionRules.computeNextStreak(currentStreak: number?, lastClaimAt: number?, now: number): number
	local maxDays = math.max(1, #ProgressionConfig.DAILY_REWARDS)
	local streak = sanitizeCount(currentStreak)
	if streak <= 0 or lastClaimAt == nil or not isFiniteNonNegative(lastClaimAt) or (lastClaimAt :: number) <= 0 then
		return 1
	end
	if not isFiniteNonNegative(now) then
		return 1
	end
	local elapsed = now - (lastClaimAt :: number)
	if elapsed < 0 or elapsed >= ProgressionConfig.DAILY_STREAK_GRACE_SECONDS then
		return 1
	end
	return (streak % maxDays) + 1
end

-- Computes clamped progress, target, and completion flag for a QuestDefinition.
function ProgressionRules.computeQuestProgress(profile: ProfileData, questDef: QuestDefinition): (number, number, boolean)
	local target = math.max(1, sanitizeCount(questDef.target))
	local rawProgress = 0

	if questDef.kind == "open_packs" then
		rawProgress = sanitizeCount(profile.totalPacksOpened)
	elseif questDef.kind == "earn_cash" then
		rawProgress = sanitizeCount(profile.totalCashEarned)
	elseif questDef.kind == "unlock_cards" then
		if type(profile.indexUnlocked) == "table" then
			for _, unlocked in profile.indexUnlocked do
				if unlocked == true then
					rawProgress += 1
				end
			end
		end
	end

	local clamped = math.min(rawProgress, target)
	return clamped, target, rawProgress >= target
end

-- Computes progress, target, and completion flag for an overall or group BinderMilestoneDefinition.
function ProgressionRules.computeBinderMilestoneProgress(
	profile: ProfileData,
	allCards: { CardDefinition },
	milestoneDef: BinderMilestoneDefinition
): (number, number, boolean)
	local unlockedMap: { [string]: boolean } = if type(profile.indexUnlocked) == "table" then profile.indexUnlocked else {}

	if milestoneDef.kind == "total" then
		local unlockedCount = 0
		for _, card in allCards do
			if unlockedMap[tostring(card.defId)] == true then
				unlockedCount += 1
			end
		end
		local target = math.max(1, sanitizeCount(milestoneDef.target))
		local clamped = math.min(unlockedCount, target)
		return clamped, target, unlockedCount >= target
	end

	-- Group completion milestone (RETIRED cards not owned do not soft-lock completion).
	local groupName = milestoneDef.group
	if type(groupName) ~= "string" or #groupName == 0 then
		return 0, 1, false
	end

	local groupTotal = 0
	local groupUnlocked = 0
	for _, card in allCards do
		if card.group == groupName then
			local isUnlocked = unlockedMap[tostring(card.defId)] == true
			if card.status == "ACTIVE" or isUnlocked then
				groupTotal += 1
				if isUnlocked then
					groupUnlocked += 1
				end
			end
		end
	end

	if groupTotal <= 0 then
		return 0, 1, false
	end
	return groupUnlocked, groupTotal, groupUnlocked >= groupTotal
end

-- Evaluates pack pity floor for the current pack pull count:
-- Every PITY_LEGENDARY_THRESHOLD (25) -> "Legendary", every PITY_EPIC_THRESHOLD (10) -> "Epic", else nil.
function ProgressionRules.checkPityFloor(pityCount: number): PityRarity?
	local count = sanitizeCount(pityCount)
	if count <= 0 then
		return nil
	end
	if count >= ProgressionConfig.PITY_LEGENDARY_THRESHOLD then
		return "Legendary"
	end
	if (count % ProgressionConfig.PITY_EPIC_THRESHOLD) == 0 then
		return "Epic"
	end
	return nil
end

-- Computes how many packs remain until the next guaranteed Epic+ and Legendary+ pity trigger.
function ProgressionRules.getPacksUntilPity(pityCount: number): (number, number)
	local count = sanitizeCount(pityCount)
	local legThresh = ProgressionConfig.PITY_LEGENDARY_THRESHOLD
	local epicThresh = ProgressionConfig.PITY_EPIC_THRESHOLD
	local toLeg = math.max(1, legThresh - count)
	local modEpic = count % epicThresh
	local toEpic = math.min(epicThresh - modEpic, toLeg)
	return toEpic, toLeg
end

-- Trims whitespace and uppercases a promo code input; returns "" if invalid.
function ProgressionRules.normalizePromoCode(rawCode: any): string
	if type(rawCode) ~= "string" then
		return ""
	end
	local trimmed = string.match(rawCode, "^%s*(.-)%s*$") or ""
	if #trimmed == 0 or #trimmed > 32 then
		return ""
	end
	return string.upper(trimmed)
end

return table.freeze(ProgressionRules)
