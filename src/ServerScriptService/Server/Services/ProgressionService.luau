--!strict
-- Server progression & retention service for Kpop Cards:
-- 7-day Daily Rewards, Progression Quests, Binder Milestones (total + per-group),
-- Promo Codes, Encore Rebirth (Prestige), and Pack Pity tracking.
-- Stores all persistent state inside profile.reservedV2 to stay 100% compatible with V1 schema.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest") :: ModuleScript)
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig") :: ModuleScript)
local PacksConfig = require(Shared:WaitForChild("Config"):WaitForChild("PacksConfig") :: ModuleScript)
local ProgressionConfig = require(Shared:WaitForChild("Config"):WaitForChild("ProgressionConfig") :: ModuleScript)
local RaritiesConfig = require(Shared:WaitForChild("Config"):WaitForChild("RaritiesConfig") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local EconomyRules = require(Shared:WaitForChild("Rules"):WaitForChild("EconomyRules") :: ModuleScript)
local ModifierPipeline = require(Shared:WaitForChild("Rules"):WaitForChild("ModifierPipeline") :: ModuleScript)
local ProgressionRules = require(Shared:WaitForChild("Rules"):WaitForChild("ProgressionRules") :: ModuleScript)
local RngRules = require(Shared:WaitForChild("Rules"):WaitForChild("RngRules") :: ModuleScript)
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types") :: ModuleScript)

export type CardInstance = Types.CardInstance
export type Modifier = Types.Modifier
export type ProfileData = Types.ProfileData
export type RarityId = Types.RarityId
export type RollResult = Types.RollResult
export type PityRarity = ProgressionRules.PityRarity

export type ProgressionServiceDeps = {
	profileService: any,
	economyService: any,
	inventoryService: any,
	entitlementService: any,
	netService: any,
	plotService: any?,
	packService: any?,
	analytics: any?,
	killSwitch: any?,
	leaderstats: any?,
}

export type QuestSnapshotEntry = {
	id: string,
	title: string,
	description: string,
	kind: string,
	progress: number,
	target: number,
	rewardText: string,
	claimed: boolean,
	canClaim: boolean,
}

export type MilestoneSnapshotEntry = {
	id: string,
	title: string,
	kind: string,
	group: string?,
	progress: number,
	target: number,
	rewardText: string,
	claimed: boolean,
	canClaim: boolean,
}

export type ProgressionSnapshot = {
	dailyStreak: number,
	nextDailyDay: number,
	canClaimDaily: boolean,
	nextDailyAt: number,
	rebirths: number,
	rebirthCost: number,
	pityCount: number,
	pityEpicIn: number,
	pityLegendaryIn: number,
	quests: { QuestSnapshotEntry },
	milestones: { MilestoneSnapshotEntry },
	claimedMilestones: { [string]: boolean },
	redeemedCodes: { [string]: boolean },
}

type ProgressionStore = {
	binderClaims: { [string]: boolean },
	dailyStreak: number,
	lastDailyClaimAt: number,
	questClaims: { [string]: boolean },
	redeemedCodes: { [string]: boolean },
	rebirths: number,
	pityCount: number,
}

local STATE_PROGRESSION_UPDATED = "ProgressionUpdated"

local _deps: ProgressionServiceDeps? = nil

local ProgressionService = {}

local function serverNow(): number
	return DateTime.now().UnixTimestamp
end

local function sanitizeNonNegInt(value: any): number
	if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge or value < 0 then
		return 0
	end
	return math.floor(value)
end

local function ensureBoolMap(raw: any): { [string]: boolean }
	if type(raw) == "table" then
		return raw :: { [string]: boolean }
	end
	return {}
end

local function ensureProgressionState(profile: ProfileData): ProgressionStore
	if type(profile.reservedV2) ~= "table" then
		(profile :: any).reservedV2 = {
			tradeHistoryVersion = 1,
			binderClaims = {},
		}
	end
	local rv2 = profile.reservedV2 :: any
	rv2.binderClaims = ensureBoolMap(rv2.binderClaims)
	rv2.questClaims = ensureBoolMap(rv2.questClaims)
	rv2.redeemedCodes = ensureBoolMap(rv2.redeemedCodes)
	rv2.dailyStreak = sanitizeNonNegInt(rv2.dailyStreak)
	rv2.lastDailyClaimAt = sanitizeNonNegInt(rv2.lastDailyClaimAt)
	rv2.rebirths = sanitizeNonNegInt(rv2.rebirths)
	rv2.pityCount = sanitizeNonNegInt(rv2.pityCount)
	return rv2 :: ProgressionStore
end

local function sendToast(player: Player, message: string, level: string?): ()
	local deps = _deps
	if deps and deps.netService then
		deps.netService.sendState(player, Remotes.ServerStateTypes.Toast, {
			message = message,
			level = level or "info",
		})
	end
end

local function getDisabledCardIds(): { [string]: boolean }?
	local deps = _deps
	if not deps or not deps.killSwitch or not deps.killSwitch.isCardDisabled then
		return nil
	end
	local disabled: { [string]: boolean } = {}
	local hasAny = false
	for _, cardDef in AssetManifest.getAll() do
		if deps.killSwitch.isCardDisabled(cardDef.defId) then
			disabled[tostring(cardDef.defId)] = true
			hasAny = true
		end
	end
	return if hasAny then disabled else nil
end

local function emitRarePullIfNeeded(player: Player, packId: string, roll: RollResult): ()
	local deps = _deps
	if not deps or not deps.netService then
		return
	end
	local rarityDef = RaritiesConfig.get(roll.rarityId)
	if rarityDef and rarityDef.announceGlobal then
		deps.netService.broadcastVfx(Remotes.VfxEventTypes.RarePullBanner, {
			playerName = player.DisplayName,
			userId = player.UserId,
			defId = roll.defId,
			rarityId = roll.rarityId,
			mutationId = roll.mutationId,
			packId = packId,
		})
	end
end

local function grantFreePack(player: Player, packId: string, reason: string): (boolean, CardInstance | string)
	local deps = _deps
	if not deps then
		return false, "service_not_initialized"
	end
	if not PacksConfig.isValid(packId) then
		return false, "invalid_pack"
	end

	-- Delegate to PackService.grantFreePack if the integrator exposes one.
	if deps.packService and type(deps.packService.grantFreePack) == "function" then
		local ok, result = deps.packService.grantFreePack(player, packId, reason)
		return ok == true, result
	end

	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return false, "profile_not_loaded"
	end

	local now = serverNow()
	local entitlements = if deps.entitlementService then deps.entitlementService.getEntitlements(player) else nil
	local modifiers = if deps.entitlementService then deps.entitlementService.getModifiers(player, now) else {}
	local earnedModifiers: { Types.Modifier } = {}
	for _, modifier in modifiers do
		if modifier.stat == "mutation_luck" and not string.match(modifier.id, "^pass_") then
			table.insert(earnedModifiers, modifier)
		end
	end
	local mutationLuck = ModifierPipeline.evaluateMutationLuck(earnedModifiers, now)
	local disabledIds = getDisabledCardIds()

	local roll = RngRules.rollPack(packId, mutationLuck, nil, disabledIds)
	if not roll then
		return false, "no_available_cards"
	end

	local isNew = profile.indexUnlocked[tostring(roll.defId)] ~= true
	local card, addErr = deps.inventoryService.addCard(player, roll.defId, roll.mutationId, "free_pack", true)
	if not card then
		return false, addErr or "add_card_failed"
	end

	profile.totalPacksOpened += 1

	if deps.analytics and deps.analytics.logCustom then
		deps.analytics.logCustom(player, "RngRollSummary", {
			packId = packId,
			defId = roll.defId,
			rarity = roll.rarityId,
			mutation = roll.mutationId,
			mutationLuck = mutationLuck,
			origin = reason,
		})
	end

	local canSkip = entitlements ~= nil and entitlements.AutoSkip == true
	local effectiveSkip = canSkip and profile.settings ~= nil and profile.settings.autoSkip == true

	deps.netService.sendVfx(player, Remotes.VfxEventTypes.PackOpened, {
		packId = packId,
		card = card,
		isNew = isNew,
		skipAnim = effectiveSkip,
	})
	emitRarePullIfNeeded(player, packId, roll)

	return true, card
end

local function grantReward(player: Player, cashReward: number?, packId: string?, reason: string): (boolean, string?)
	local deps = _deps
	if not deps then
		return false, "service_not_initialized"
	end

	if packId ~= nil and #packId > 0 then
		local packOk, packErr = grantFreePack(player, packId, reason)
		if not packOk then
			return false, tostring(packErr or "free_pack_failed")
		end
	end

	if cashReward ~= nil and cashReward > 0 then
		deps.economyService.addCash(player, cashReward, reason)
	end

	return true, nil
end

function ProgressionService.init(deps: ProgressionServiceDeps): ()
	_deps = deps
end

function ProgressionService.onPlayerLoaded(player: Player): ()
	local deps = _deps
	if not deps then
		return
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return
	end
	ensureProgressionState(profile)
	ProgressionService.pushProgression(player)
end

function ProgressionService.getProgressionSnapshot(player: Player): ProgressionSnapshot?
	local deps = _deps
	if not deps then
		return nil
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return nil
	end

	local rv2 = ensureProgressionState(profile)
	local now = serverNow()
	local canClaimDaily = ProgressionRules.canClaimDaily(rv2.lastDailyClaimAt, now)
	local nextDailyAt = ProgressionRules.getNextDailyAt(rv2.lastDailyClaimAt)
	local nextDailyDay = ProgressionRules.computeNextStreak(rv2.dailyStreak, rv2.lastDailyClaimAt, now)
	local pityEpicIn, pityLegendaryIn = ProgressionRules.getPacksUntilPity(rv2.pityCount)

	local quests: { QuestSnapshotEntry } = {}
	for _, qDef in ProgressionConfig.QUESTS do
		local progress, target, isComplete = ProgressionRules.computeQuestProgress(profile, qDef)
		local claimed = rv2.questClaims[qDef.id] == true
		table.insert(quests, {
			id = qDef.id,
			title = qDef.title,
			description = qDef.description,
			kind = qDef.kind,
			progress = progress,
			target = target,
			rewardText = qDef.rewardText,
			claimed = claimed,
			canClaim = isComplete and not claimed,
		})
	end

	local allCards = AssetManifest.getAll()
	local milestones: { MilestoneSnapshotEntry } = {}
	for _, mDef in ProgressionConfig.BINDER_MILESTONES do
		local progress, target, isComplete = ProgressionRules.computeBinderMilestoneProgress(profile, allCards, mDef)
		local claimed = rv2.binderClaims[mDef.id] == true
		table.insert(milestones, {
			id = mDef.id,
			title = mDef.title,
			kind = mDef.kind,
			group = mDef.group,
			progress = progress,
			target = target,
			rewardText = mDef.rewardText,
			claimed = claimed,
			canClaim = isComplete and not claimed,
		})
	end

	return {
		dailyStreak = rv2.dailyStreak,
		nextDailyDay = nextDailyDay,
		canClaimDaily = canClaimDaily,
		nextDailyAt = nextDailyAt,
		rebirths = rv2.rebirths,
		rebirthCost = ProgressionRules.getRebirthCost(rv2.rebirths),
		pityCount = rv2.pityCount,
		pityEpicIn = pityEpicIn,
		pityLegendaryIn = pityLegendaryIn,
		quests = quests,
		milestones = milestones,
		claimedMilestones = table.clone(rv2.binderClaims),
		redeemedCodes = table.clone(rv2.redeemedCodes),
	}
end

function ProgressionService.pushProgression(player: Player): ()
	local deps = _deps
	if not deps or not deps.netService then
		return
	end
	local snapshot = ProgressionService.getProgressionSnapshot(player)
	if snapshot then
		deps.netService.sendState(player, STATE_PROGRESSION_UPDATED, snapshot)
	end
end

function ProgressionService.claimDaily(player: Player): (boolean, any)
	local deps = _deps
	if not deps then
		return false, "service_not_initialized"
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return false, "profile_not_loaded"
	end

	local rv2 = ensureProgressionState(profile)
	local now = serverNow()
	if not ProgressionRules.canClaimDaily(rv2.lastDailyClaimAt, now) then
		sendToast(player, "Daily reward already claimed! Come back tomorrow.", "info")
		return false, "daily_on_cooldown"
	end

	local nextDay = ProgressionRules.computeNextStreak(rv2.dailyStreak, rv2.lastDailyClaimAt, now)
	local rewardDef = ProgressionConfig.getDailyReward(nextDay)
	if not rewardDef then
		return false, "invalid_daily_reward"
	end

	local prevStreak = rv2.dailyStreak
	local prevClaimAt = rv2.lastDailyClaimAt
	rv2.dailyStreak = nextDay
	rv2.lastDailyClaimAt = now

	local ok, err = grantReward(player, rewardDef.cashReward, rewardDef.packId, "DailyReward_Day" .. tostring(nextDay))
	if not ok then
		rv2.dailyStreak = prevStreak
		rv2.lastDailyClaimAt = prevClaimAt
		sendToast(player, "Could not grant daily reward right now. Try again shortly.", "warning")
		return false, err
	end

	if deps.analytics and deps.analytics.logCustom then
		deps.analytics.logCustom(player, "DailyClaimed", {
			day = nextDay,
			reward = rewardDef.label,
		})
	end

	sendToast(player, string.format("Day %d Daily Reward claimed: %s!", nextDay, rewardDef.label), "success")
	ProgressionService.pushProgression(player)
	return true, { day = nextDay, label = rewardDef.label }
end

function ProgressionService.claimQuest(player: Player, questId: string): (boolean, any)
	local deps = _deps
	if not deps then
		return false, "service_not_initialized"
	end
	local questDef = ProgressionConfig.getQuest(questId)
	if not questDef then
		return false, "invalid_quest"
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return false, "profile_not_loaded"
	end

	local rv2 = ensureProgressionState(profile)
	if rv2.questClaims[questDef.id] == true then
		sendToast(player, "Quest reward already claimed!", "info")
		return false, "already_claimed"
	end

	local _, _, isComplete = ProgressionRules.computeQuestProgress(profile, questDef)
	if not isComplete then
		sendToast(player, "Quest is not completed yet!", "warning")
		return false, "quest_incomplete"
	end

	rv2.questClaims[questDef.id] = true
	local ok, err = grantReward(player, questDef.cashReward, questDef.packId, "Quest_" .. questDef.id)
	if not ok then
		rv2.questClaims[questDef.id] = nil
		sendToast(player, "Could not grant quest reward right now. Try again shortly.", "warning")
		return false, err
	end

	if deps.analytics and deps.analytics.logCustom then
		deps.analytics.logCustom(player, "QuestClaimed", {
			questId = questDef.id,
			reward = questDef.rewardText,
		})
	end

	sendToast(player, string.format("Quest Complete: %s — %s!", questDef.title, questDef.rewardText), "success")
	ProgressionService.pushProgression(player)
	return true, { questId = questDef.id, rewardText = questDef.rewardText }
end

function ProgressionService.claimBinderMilestone(player: Player, milestoneId: string): (boolean, any)
	local deps = _deps
	if not deps then
		return false, "service_not_initialized"
	end
	local milestoneDef = ProgressionConfig.getBinderMilestone(milestoneId)
	if not milestoneDef then
		return false, "invalid_milestone"
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return false, "profile_not_loaded"
	end

	local rv2 = ensureProgressionState(profile)
	if rv2.binderClaims[milestoneDef.id] == true then
		sendToast(player, "Binder milestone already claimed!", "info")
		return false, "already_claimed"
	end

	local _, _, isComplete = ProgressionRules.computeBinderMilestoneProgress(profile, AssetManifest.getAll(), milestoneDef)
	if not isComplete then
		sendToast(player, "Binder milestone not unlocked yet!", "warning")
		return false, "milestone_incomplete"
	end

	rv2.binderClaims[milestoneDef.id] = true
	local ok, err = grantReward(player, milestoneDef.cashReward, milestoneDef.packId, "BinderMilestone_" .. milestoneDef.id)
	if not ok then
		rv2.binderClaims[milestoneDef.id] = nil
		sendToast(player, "Could not grant milestone reward right now. Try again shortly.", "warning")
		return false, err
	end

	if deps.analytics and deps.analytics.logCustom then
		deps.analytics.logCustom(player, "BinderMilestoneClaimed", {
			milestoneId = milestoneDef.id,
			reward = milestoneDef.rewardText,
		})
	end

	sendToast(player, string.format("Binder Milestone: %s — %s!", milestoneDef.title, milestoneDef.rewardText), "success")
	ProgressionService.pushProgression(player)
	return true, { milestoneId = milestoneDef.id, rewardText = milestoneDef.rewardText }
end

function ProgressionService.redeemCode(player: Player, rawCode: string): (boolean, any)
	local deps = _deps
	if not deps then
		return false, "service_not_initialized"
	end
	local normalized = ProgressionRules.normalizePromoCode(rawCode)
	if #normalized == 0 then
		sendToast(player, "Please enter a valid promo code.", "warning")
		return false, "invalid_code"
	end

	local codeDef = ProgressionConfig.getPromoCode(normalized)
	if not codeDef then
		sendToast(player, "Invalid or expired promo code.", "warning")
		return false, "invalid_code"
	end

	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return false, "profile_not_loaded"
	end

	local rv2 = ensureProgressionState(profile)
	if rv2.redeemedCodes[codeDef.code] == true then
		sendToast(player, "You have already redeemed code " .. codeDef.code .. "!", "info")
		return false, "already_redeemed"
	end

	rv2.redeemedCodes[codeDef.code] = true
	local ok, err = grantReward(player, codeDef.cashReward, codeDef.packId, "PromoCode_" .. codeDef.code)
	if not ok then
		rv2.redeemedCodes[codeDef.code] = nil
		sendToast(player, "Could not redeem code right now. Try again shortly.", "warning")
		return false, err
	end

	if deps.analytics and deps.analytics.logCustom then
		deps.analytics.logCustom(player, "PromoCodeRedeemed", {
			code = codeDef.code,
			reward = codeDef.rewardText,
		})
	end

	sendToast(player, string.format("Code %s redeemed! Received %s!", codeDef.code, codeDef.rewardText), "success")
	ProgressionService.pushProgression(player)
	return true, { code = codeDef.code, rewardText = codeDef.rewardText }
end

function ProgressionService.performRebirth(player: Player): (boolean, any)
	local deps = _deps
	if not deps then
		return false, "service_not_initialized"
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return false, "profile_not_loaded"
	end

	local rv2 = ensureProgressionState(profile)
	local cost = ProgressionRules.getRebirthCost(rv2.rebirths)
	if not EconomyRules.canAfford(profile.cash, cost) then
		sendToast(player, string.format("Need $%d Cash for Encore Rebirth!", cost), "warning")
		return false, "insufficient_cash"
	end

	-- Keep indexUnlocked and all locked / trade_escrow cards safe; clear unlocked cards & equippedSlots.
	local removedUids: { string } = {}
	for uid, card in profile.cards do
		if card.lockState == "unlocked" then
			table.insert(removedUids, uid)
		end
	end
	for _, uid in removedUids do
		profile.cards[uid] = nil
	end
	profile.equippedSlots = {}

	-- Reset Cash to STARTING_CASH and increment permanent Encore Rebirth count.
	local startCash = GameConfig.STARTING_CASH
	profile.cash = startCash
	if not profile.currencies then
		profile.currencies = { cash = startCash, tradeTokens = 0 }
	else
		profile.currencies.cash = startCash
	end
	rv2.rebirths += 1

	-- Sync inventory deltas, stage slots, economy rate, leaderstats, and progression snapshot.
	if #removedUids > 0 then
		deps.netService.sendState(player, Remotes.ServerStateTypes.CardRemoved, {
			uids = removedUids,
			reason = "rebirth",
		})
	end
	deps.netService.sendState(player, Remotes.ServerStateTypes.SlotsUpdated, {
		equippedSlots = {},
	})
	if deps.inventoryService and deps.inventoryService.onPlayerLoaded then
		deps.inventoryService.onPlayerLoaded(player)
	end
	if deps.plotService and deps.plotService.syncPlotSlots then
		deps.plotService.syncPlotSlots(player)
	end
	if deps.economyService and deps.economyService.recomputeRate then
		deps.economyService.recomputeRate(player)
	end
	if deps.leaderstats and deps.leaderstats.sync then
		local syncState = if deps.economyService and deps.economyService.getSyncState
			then deps.economyService.getSyncState(player)
			else nil
		deps.leaderstats.sync(player, profile, if syncState then syncState.moneyPerSec else 0)
	end

	if deps.analytics and deps.analytics.logCustom then
		deps.analytics.logCustom(player, "EncoreRebirth", {
			rebirths = rv2.rebirths,
			cost = cost,
			removedCards = #removedUids,
		})
	end

	local cashBonusPct = math.floor(rv2.rebirths * ProgressionConfig.REBIRTH_CONFIG.cashMultBonusPerRebirth * 100)
	local luckBonus = rv2.rebirths * ProgressionConfig.REBIRTH_CONFIG.luckBonusPerRebirth
	sendToast(
		player,
		string.format("★ ENCORE REBIRTH #%d! Permanent +%d%% Cash/s & +%.2fx Mutation Luck! ★", rv2.rebirths, cashBonusPct, luckBonus),
		"success"
	)
	ProgressionService.pushProgression(player)

	return true, {
		rebirths = rv2.rebirths,
		nextCost = ProgressionRules.getRebirthCost(rv2.rebirths),
		removedCards = #removedUids,
	}
end

function ProgressionService.incrementPityAndCheck(player: Player): PityRarity?
	local deps = _deps
	if not deps then
		return nil
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return nil
	end

	local rv2 = ensureProgressionState(profile)
	rv2.pityCount += 1
	local floor = ProgressionRules.checkPityFloor(rv2.pityCount)
	if floor == "Legendary" then
		rv2.pityCount = 0
	end
	ProgressionService.pushProgression(player)
	return floor
end

function ProgressionService.resetPity(player: Player): ()
	local deps = _deps
	if not deps then
		return
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return
	end
	local rv2 = ensureProgressionState(profile)
	if rv2.pityCount ~= 0 then
		rv2.pityCount = 0
		ProgressionService.pushProgression(player)
	end
end

function ProgressionService.onPackOpened(player: Player, rarityId: RarityId?): ()
	local deps = _deps
	if not deps then
		return
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return
	end
	local rv2 = ensureProgressionState(profile)
	if rarityId == "Legendary" or rarityId == "Mythic" or rarityId == "Secret" then
		rv2.pityCount = 0
	end
	ProgressionService.pushProgression(player)
end

function ProgressionService.getRebirthModifiers(player: Player): { Modifier }
	local deps = _deps
	if not deps then
		return {}
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return {}
	end
	local rv2 = ensureProgressionState(profile)
	return ProgressionRules.getRebirthModifiers(rv2.rebirths)
end

function ProgressionService.cleanupPlayer(_player: Player): ()
	-- All progression state is stored inside ProfileData.reservedV2; no transient per-player tables to clear.
end

return ProgressionService
