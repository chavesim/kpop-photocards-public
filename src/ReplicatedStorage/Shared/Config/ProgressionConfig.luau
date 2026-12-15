--!strict
-- Pure Luau progression & retention catalog for Kpop Cards:
-- 7-day Daily Rewards, Progression Quests, Binder Milestones (overall + all 9 K-pop groups),
-- Promo Codes, Encore Rebirth (Prestige) tuning, and Pack Pity thresholds.
-- Zero Roblox engine service dependencies so Lune headless tests run directly.

export type DailyRewardDefinition = {
	day: number,
	rewardType: "cash" | "pack",
	cashReward: number?,
	packId: string?,
	label: string,
}

export type QuestKind = "open_packs" | "earn_cash" | "unlock_cards"

export type QuestDefinition = {
	id: string,
	title: string,
	description: string,
	kind: QuestKind,
	target: number,
	rewardType: "cash" | "pack",
	cashReward: number?,
	packId: string?,
	rewardText: string,
	sortOrder: number,
}

export type BinderMilestoneKind = "total" | "group"

export type BinderMilestoneDefinition = {
	id: string,
	title: string,
	kind: BinderMilestoneKind,
	target: number,
	group: string?,
	rewardType: "cash" | "pack",
	cashReward: number?,
	packId: string?,
	rewardText: string,
	sortOrder: number,
}

export type PromoCodeDefinition = {
	code: string,
	rewardType: "cash" | "pack",
	cashReward: number?,
	packId: string?,
	rewardText: string,
}

export type RebirthConfig = {
	baseCashCost: number,
	costMultiplierPerRebirth: number,
	cashMultBonusPerRebirth: number,
	luckBonusPerRebirth: number,
}

local DAILY_COOLDOWN_SECONDS = 86400 -- 24 hours
local DAILY_STREAK_GRACE_SECONDS = 172800 -- 48 hours before streak resets to Day 1

local DAILY_REWARDS: { DailyRewardDefinition } = {
	{
		day = 1,
		rewardType = "cash",
		cashReward = 300,
		packId = nil,
		label = "$300 Cash",
	},
	{
		day = 2,
		rewardType = "cash",
		cashReward = 750,
		packId = nil,
		label = "$750 Cash",
	},
	{
		day = 3,
		rewardType = "pack",
		cashReward = nil,
		packId = "Tier1",
		label = "Free Encore Pack",
	},
	{
		day = 4,
		rewardType = "cash",
		cashReward = 2500,
		packId = nil,
		label = "$2,500 Cash",
	},
	{
		day = 5,
		rewardType = "pack",
		cashReward = nil,
		packId = "Tier2",
		label = "Free World Tour Pack",
	},
	{
		day = 6,
		rewardType = "cash",
		cashReward = 8000,
		packId = nil,
		label = "$8,000 Cash",
	},
	{
		day = 7,
		rewardType = "pack",
		cashReward = nil,
		packId = "Tier3",
		label = "Free Daesang Vault Pack",
	},
}

local QUESTS: { QuestDefinition } = {
	-- Pack opening progression
	{
		id = "open_packs_1",
		title = "First Debut Pull",
		description = "Open 1 photocard pack.",
		kind = "open_packs",
		target = 1,
		rewardType = "cash",
		cashReward = 250,
		packId = nil,
		rewardText = "$250 Cash",
		sortOrder = 1,
	},
	{
		id = "open_packs_5",
		title = "Rising Collector",
		description = "Open 5 photocard packs.",
		kind = "open_packs",
		target = 5,
		rewardType = "pack",
		cashReward = nil,
		packId = "Base",
		rewardText = "Free Debut Pack",
		sortOrder = 2,
	},
	{
		id = "open_packs_25",
		title = "Stage Regular",
		description = "Open 25 photocard packs.",
		kind = "open_packs",
		target = 25,
		rewardType = "pack",
		cashReward = nil,
		packId = "Tier1",
		rewardText = "Free Encore Pack",
		sortOrder = 3,
	},
	{
		id = "open_packs_100",
		title = "Superfan Opener",
		description = "Open 100 photocard packs.",
		kind = "open_packs",
		target = 100,
		rewardType = "pack",
		cashReward = nil,
		packId = "Tier2",
		rewardText = "Free World Tour Pack",
		sortOrder = 4,
	},
	-- Cash earning progression
	{
		id = "earn_cash_1000",
		title = "First $1K Stage",
		description = "Earn $1,000 total Cash.",
		kind = "earn_cash",
		target = 1000,
		rewardType = "cash",
		cashReward = 500,
		packId = nil,
		rewardText = "$500 Cash",
		sortOrder = 5,
	},
	{
		id = "earn_cash_25000",
		title = "Sold-Out Showcase",
		description = "Earn $25,000 total Cash.",
		kind = "earn_cash",
		target = 25000,
		rewardType = "pack",
		cashReward = nil,
		packId = "Tier1",
		rewardText = "Free Encore Pack",
		sortOrder = 6,
	},
	{
		id = "earn_cash_250000",
		title = "Arena Headliner",
		description = "Earn $250,000 total Cash.",
		kind = "earn_cash",
		target = 250000,
		rewardType = "pack",
		cashReward = nil,
		packId = "Tier3",
		rewardText = "Free Daesang Vault Pack",
		sortOrder = 7,
	},
	-- Binder unlock progression
	{
		id = "unlock_cards_5",
		title = "Starter Binder",
		description = "Unlock 5 unique photocards in your Binder.",
		kind = "unlock_cards",
		target = 5,
		rewardType = "cash",
		cashReward = 400,
		packId = nil,
		rewardText = "$400 Cash",
		sortOrder = 8,
	},
	{
		id = "unlock_cards_25",
		title = "Growing Photobook",
		description = "Unlock 25 unique photocards in your Binder.",
		kind = "unlock_cards",
		target = 25,
		rewardType = "cash",
		cashReward = 2500,
		packId = nil,
		rewardText = "$2,500 Cash",
		sortOrder = 9,
	},
	{
		id = "unlock_cards_75",
		title = "Dedicated Stan",
		description = "Unlock 75 unique photocards in your Binder.",
		kind = "unlock_cards",
		target = 75,
		rewardType = "pack",
		cashReward = nil,
		packId = "Tier2",
		rewardText = "Free World Tour Pack",
		sortOrder = 10,
	},
	{
		id = "unlock_cards_150",
		title = "Master Archivist",
		description = "Unlock 150 unique photocards in your Binder.",
		kind = "unlock_cards",
		target = 150,
		rewardType = "pack",
		cashReward = nil,
		packId = "Tier3",
		rewardText = "Free Daesang Vault Pack",
		sortOrder = 11,
	},
}

local BINDER_MILESTONES: { BinderMilestoneDefinition } = {
	-- Overall Binder Collection Milestones
	{
		id = "binder_10",
		title = "10 Cards Collected",
		kind = "total",
		target = 10,
		group = nil,
		rewardType = "cash",
		cashReward = 1000,
		packId = nil,
		rewardText = "$1,000 Cash",
		sortOrder = 1,
	},
	{
		id = "binder_25",
		title = "25 Cards Collected",
		kind = "total",
		target = 25,
		group = nil,
		rewardType = "pack",
		cashReward = nil,
		packId = "Tier1",
		rewardText = "Free Encore Pack",
		sortOrder = 2,
	},
	{
		id = "binder_50",
		title = "50 Cards Collected",
		kind = "total",
		target = 50,
		group = nil,
		rewardType = "cash",
		cashReward = 6000,
		packId = nil,
		rewardText = "$6,000 Cash",
		sortOrder = 3,
	},
	{
		id = "binder_100",
		title = "100 Cards Collected",
		kind = "total",
		target = 100,
		group = nil,
		rewardType = "pack",
		cashReward = nil,
		packId = "Tier2",
		rewardText = "Free World Tour Pack",
		sortOrder = 4,
	},
	{
		id = "binder_200",
		title = "200 Cards Collected",
		kind = "total",
		target = 200,
		group = nil,
		rewardType = "cash",
		cashReward = 30000,
		packId = nil,
		rewardText = "$30,000 Cash",
		sortOrder = 5,
	},
	{
		id = "binder_295",
		title = "Complete Master Binder (295/295)",
		kind = "total",
		target = 295,
		group = nil,
		rewardType = "pack",
		cashReward = 50000,
		packId = "Tier3",
		rewardText = "$50,000 + Daesang Vault Pack",
		sortOrder = 6,
	},
	-- Group Completion Bonuses (All 9 K-pop Groups)
	{
		id = "group_aespa",
		title = "aespa Complete Set",
		kind = "group",
		target = 0,
		group = "aespa",
		rewardType = "pack",
		cashReward = 5000,
		packId = "Tier2",
		rewardText = "$5,000 + World Tour Pack",
		sortOrder = 101,
	},
	{
		id = "group_blackpink",
		title = "BLACKPINK Complete Set",
		kind = "group",
		target = 0,
		group = "BLACKPINK",
		rewardType = "pack",
		cashReward = 2500,
		packId = "Tier1",
		rewardText = "$2,500 + Encore Pack",
		sortOrder = 102,
	},
	{
		id = "group_bts",
		title = "BTS Complete Set",
		kind = "group",
		target = 0,
		group = "BTS",
		rewardType = "pack",
		cashReward = 3500,
		packId = "Tier1",
		rewardText = "$3,500 + Encore Pack",
		sortOrder = 103,
	},
	{
		id = "group_itzy",
		title = "ITZY Complete Set",
		kind = "group",
		target = 0,
		group = "ITZY",
		rewardType = "pack",
		cashReward = 4000,
		packId = "Tier1",
		rewardText = "$4,000 + Encore Pack",
		sortOrder = 104,
	},
	{
		id = "group_ive",
		title = "IVE Complete Set",
		kind = "group",
		target = 0,
		group = "IVE",
		rewardType = "pack",
		cashReward = 5000,
		packId = "Tier2",
		rewardText = "$5,000 + World Tour Pack",
		sortOrder = 105,
	},
	{
		id = "group_newjeans",
		title = "NewJeans Complete Set",
		kind = "group",
		target = 0,
		group = "NewJeans",
		rewardType = "pack",
		cashReward = 3000,
		packId = "Tier1",
		rewardText = "$3,000 + Encore Pack",
		sortOrder = 106,
	},
	{
		id = "group_red_velvet",
		title = "Red Velvet Complete Set",
		kind = "group",
		target = 0,
		group = "Red Velvet",
		rewardType = "pack",
		cashReward = 5000,
		packId = "Tier2",
		rewardText = "$5,000 + World Tour Pack",
		sortOrder = 107,
	},
	{
		id = "group_stray_kids",
		title = "Stray Kids Complete Set",
		kind = "group",
		target = 0,
		group = "Stray Kids",
		rewardType = "pack",
		cashReward = 3500,
		packId = "Tier1",
		rewardText = "$3,500 + Encore Pack",
		sortOrder = 108,
	},
	{
		id = "group_twice",
		title = "TWICE Complete Set",
		kind = "group",
		target = 0,
		group = "TWICE",
		rewardType = "pack",
		cashReward = 10000,
		packId = "Tier3",
		rewardText = "$10,000 + Daesang Vault Pack",
		sortOrder = 109,
	},
}

local PROMO_CODES: { [string]: PromoCodeDefinition } = {
	KPOP2026 = {
		code = "KPOP2026",
		rewardType = "cash",
		cashReward = 500,
		packId = nil,
		rewardText = "$500 Cash",
	},
	DEBUT = {
		code = "DEBUT",
		rewardType = "pack",
		cashReward = nil,
		packId = "Base",
		rewardText = "Free Debut Pack",
	},
	PHOTOCARD = {
		code = "PHOTOCARD",
		rewardType = "cash",
		cashReward = 1000,
		packId = nil,
		rewardText = "$1,000 Cash",
	},
	ENCORE = {
		code = "ENCORE",
		rewardType = "pack",
		cashReward = nil,
		packId = "Tier1",
		rewardText = "Free Encore Pack",
	},
	LIGHTSTICK = {
		code = "LIGHTSTICK",
		rewardType = "cash",
		cashReward = 1500,
		packId = nil,
		rewardText = "$1,500 Cash",
	},
}

local REBIRTH_CONFIG: RebirthConfig = {
	baseCashCost = 50000,
	costMultiplierPerRebirth = 2.5,
	cashMultBonusPerRebirth = 0.25,
	luckBonusPerRebirth = 0.15,
}

local PITY_EPIC_THRESHOLD = 10
local PITY_LEGENDARY_THRESHOLD = 25

local QUEST_BY_ID: { [string]: QuestDefinition } = {}
for _, q in QUESTS do
	QUEST_BY_ID[q.id] = q
end

local MILESTONE_BY_ID: { [string]: BinderMilestoneDefinition } = {}
local MILESTONE_BY_NORMALIZED_KEY: { [string]: BinderMilestoneDefinition } = {}
local MILESTONE_BY_GROUP_LOWER: { [string]: BinderMilestoneDefinition } = {}

local function normalizeMilestoneKey(raw: string): string
	local lowered = string.lower(raw)
	local collapsed = string.gsub(lowered, "[%s%-]+", "_")
	return collapsed
end

for _, m in BINDER_MILESTONES do
	MILESTONE_BY_ID[m.id] = m
	MILESTONE_BY_NORMALIZED_KEY[normalizeMilestoneKey(m.id)] = m
	if m.group ~= nil then
		MILESTONE_BY_GROUP_LOWER[string.lower(m.group)] = m
		MILESTONE_BY_NORMALIZED_KEY[normalizeMilestoneKey("group_" .. m.group)] = m
	end
end

local ProgressionConfig = {
	DAILY_REWARDS = DAILY_REWARDS,
	DAILY_COOLDOWN_SECONDS = DAILY_COOLDOWN_SECONDS,
	DAILY_STREAK_GRACE_SECONDS = DAILY_STREAK_GRACE_SECONDS,
	QUESTS = QUESTS,
	BINDER_MILESTONES = BINDER_MILESTONES,
	PROMO_CODES = PROMO_CODES,
	REBIRTH_CONFIG = REBIRTH_CONFIG,
	PITY_EPIC_THRESHOLD = PITY_EPIC_THRESHOLD,
	PITY_LEGENDARY_THRESHOLD = PITY_LEGENDARY_THRESHOLD,
}

function ProgressionConfig.getDailyReward(dayIndex: number): DailyRewardDefinition?
	if type(dayIndex) ~= "number" or dayIndex ~= math.floor(dayIndex) then
		return nil
	end
	return DAILY_REWARDS[dayIndex]
end

function ProgressionConfig.getQuest(questId: string): QuestDefinition?
	if type(questId) ~= "string" then
		return nil
	end
	return QUEST_BY_ID[questId]
end

function ProgressionConfig.getBinderMilestone(milestoneId: string): BinderMilestoneDefinition?
	if type(milestoneId) ~= "string" or #milestoneId == 0 then
		return nil
	end
	local exact = MILESTONE_BY_ID[milestoneId]
	if exact then
		return exact
	end
	return MILESTONE_BY_NORMALIZED_KEY[normalizeMilestoneKey(milestoneId)]
end

function ProgressionConfig.getGroupMilestone(groupName: string): BinderMilestoneDefinition?
	if type(groupName) ~= "string" or #groupName == 0 then
		return nil
	end
	return MILESTONE_BY_GROUP_LOWER[string.lower(groupName)]
end

function ProgressionConfig.getPromoCode(rawCode: string): PromoCodeDefinition?
	if type(rawCode) ~= "string" then
		return nil
	end
	local trimmed = string.match(rawCode, "^%s*(.-)%s*$") or ""
	if #trimmed == 0 or #trimmed > 32 then
		return nil
	end
	return PROMO_CODES[string.upper(trimmed)]
end

return table.freeze(ProgressionConfig)
