--!strict
-- Pure Luau profile schema factory and forward/backward-safe migration runner.
-- Zero Roblox engine service calls so Lune headless tests can require it directly.

local GameConfig: any
if game ~= nil then
	local replicatedStorage = (game :: any):FindFirstChild("ReplicatedStorage")
	local sharedFolder = replicatedStorage:WaitForChild("Shared")
	GameConfig = require(sharedFolder:WaitForChild("Config"):WaitForChild("GameConfig"))
else
	GameConfig = require("../../shared/Config/GameConfig")
end

export type CardInstance = {
	uid: string,
	defId: number,
	mutationId: "None" | "Foil" | "Holo" | "Neon" | "Prism" | "Ethereal",
	obtainedAt: number,
	origin: "free_pack" | "earned_pack" | "robux_pack" | "admin_grant" | "starter" | "exclusive",
	lockState: "unlocked" | "locked" | "trade_escrow",
	meta: { [string]: any }?,
}

export type PlayerSettings = {
	autoCollect: boolean,
	autoEquipBest: boolean,
	autoSkip: boolean,
	sfxMuted: boolean,
	tradeOptIn: boolean,
}

export type PendingTrade = {
	id: string,
	outgoingUid: string,
	incoming: CardInstance,
}

export type ReservedV2Data = {
	pendingTrade: PendingTrade?,
	tradeHistoryVersion: number,
	binderClaims: { [string]: boolean },
	dailyStreak: number?,
	lastDailyClaimAt: number?,
	questClaims: { [string]: boolean }?,
	redeemedCodes: { [string]: boolean }?,
	rebirths: number?,
	pityCount: number?,
	lastFreeSpinAt: number?,
	grantedVipUntil: number?,
	packCollections: number?,
	lastPackCollectionAt: number?,
	packCollectionCheckpoints: { [string]: number }?,
	lastDebutRescueAt: number?,
}

export type CurrenciesData = {
	cash: number,
	tradeTokens: number,
}

export type ProfileData = {
	schemaVersion: number,
	minServerVersion: number,
	cash: number,
	currencies: CurrenciesData,
	totalCashEarned: number,
	totalPacksOpened: number,
	lastLogoutTime: number,
	lastOfflineClaimTime: number,
	cards: { [string]: CardInstance },
	equippedSlots: { [string]: string },
	indexUnlocked: { [string]: boolean },
	receiptRing: { string },
	receiptCursor: number,
	settings: PlayerSettings,
	reservedV2: ReservedV2Data,
}

local FORBIDDEN_DERIVED_FIELDS: { string } = {
	"cashPerSec",
	"moneyPerSec",
	"entitlements",
	"gamePasses",
	"passes",
	"modifiers",
}

local Migrations = {}

local function isFiniteNonNegative(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge and value >= 0
end

local function sanitizeNonNegNumber(value: any, fallback: number): number
	if isFiniteNonNegative(value) then
		return value :: number
	end
	return fallback
end

local function sanitizeTimestamp(value: any): number
	if isFiniteNonNegative(value) then
		return math.floor(value :: number)
	end
	return 0
end

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy: { [any]: any } = {}
	for k, v in value :: { [any]: any } do
		copy[k] = deepCopy(v)
	end
	return copy
end

function Migrations.createDefaultProfile(now: number): ProfileData
	local safeNow = sanitizeTimestamp(now)
	local startCash: number = GameConfig.STARTING_CASH
	return {
		schemaVersion = GameConfig.SCHEMA_VERSION,
		minServerVersion = 1,
		cash = startCash,
		currencies = {
			cash = startCash,
			tradeTokens = 0,
		},
		totalCashEarned = 0,
		totalPacksOpened = 0,
		lastLogoutTime = safeNow,
		lastOfflineClaimTime = safeNow,
		cards = {},
		equippedSlots = {},
		indexUnlocked = {},
		receiptRing = {},
		receiptCursor = 0,
		settings = {
			autoCollect = true,
			autoEquipBest = true,
			autoSkip = false,
			sfxMuted = false,
			tradeOptIn = false,
		},
		reservedV2 = {
			tradeHistoryVersion = 1,
			binderClaims = {},
			dailyStreak = 0,
			lastDailyClaimAt = 0,
			questClaims = {},
			redeemedCodes = {},
			rebirths = 0,
			pityCount = 0,
			lastFreeSpinAt = 0,
			grantedVipUntil = 0,
			packCollections = 0,
			lastPackCollectionAt = 0,
			packCollectionCheckpoints = {},
			lastDebutRescueAt = 0,
		},
	}
end

local function backfillSettings(raw: any): PlayerSettings
	local src: { [string]: any } = if type(raw) == "table" then raw :: { [string]: any } else {}
	return {
		autoCollect = if type(src.autoCollect) == "boolean" then src.autoCollect else true,
		autoEquipBest = if type(src.autoEquipBest) == "boolean" then src.autoEquipBest else true,
		autoSkip = if type(src.autoSkip) == "boolean" then src.autoSkip else false,
		sfxMuted = if type(src.sfxMuted) == "boolean" then src.sfxMuted else false,
		tradeOptIn = if type(src.tradeOptIn) == "boolean" then src.tradeOptIn else false,
	}
end

local function sanitizeBoolMap(rawMap: any): { [string]: boolean }
	local out: { [string]: boolean } = {}
	if type(rawMap) == "table" then
		for k, v in rawMap :: { [any]: any } do
			if type(k) == "string" and type(v) == "boolean" then
				out[k] = v
			end
		end
	end
	return out
end

local function backfillReservedV2(raw: any): ReservedV2Data
	local src: { [string]: any } = if type(raw) == "table" then raw :: { [string]: any } else {}
	local checkpoints: { [string]: number } = {}
	if type(src.packCollectionCheckpoints) == "table" then
		for id, value in src.packCollectionCheckpoints do
			if type(id) == "string" then
				checkpoints[id] = sanitizeTimestamp(value)
			end
		end
	end
	return {
		pendingTrade = if type(src.pendingTrade) == "table" then src.pendingTrade else nil,
		tradeHistoryVersion = math.max(1, math.floor(sanitizeNonNegNumber(src.tradeHistoryVersion, 1))),
		binderClaims = sanitizeBoolMap(src.binderClaims),
		dailyStreak = math.floor(sanitizeNonNegNumber(src.dailyStreak, 0)),
		lastDailyClaimAt = sanitizeTimestamp(src.lastDailyClaimAt),
		questClaims = sanitizeBoolMap(src.questClaims),
		redeemedCodes = sanitizeBoolMap(src.redeemedCodes),
		rebirths = math.floor(sanitizeNonNegNumber(src.rebirths, 0)),
		pityCount = math.floor(sanitizeNonNegNumber(src.pityCount, 0)),
		lastFreeSpinAt = sanitizeTimestamp(src.lastFreeSpinAt),
		grantedVipUntil = sanitizeTimestamp(src.grantedVipUntil),
		packCollections = sanitizeTimestamp(src.packCollections),
		lastPackCollectionAt = sanitizeTimestamp(src.lastPackCollectionAt),
		packCollectionCheckpoints = checkpoints,
		lastDebutRescueAt = sanitizeTimestamp(src.lastDebutRescueAt),
	}
end

local function backfillReceiptRing(rawRing: any, rawCursor: any): ({ string }, number)
	local ring: { string } = {}
	local maxSize: number = GameConfig.RECEIPT_RING_SIZE
	if type(rawRing) == "table" then
		for i = 1, maxSize do
			local entry = (rawRing :: { [any]: any })[i]
			if type(entry) == "string" and #entry > 0 then
				ring[i] = entry
			end
		end
	end
	local cursor = if isFiniteNonNegative(rawCursor) then math.floor(rawCursor :: number) else #ring
	return ring, cursor
end

function Migrations.migrate(data: any, now: number): (ProfileData?, string?, any?)
	if type(data) ~= "table" then
		return nil, "invalid_profile_data", nil
	end

	local raw = data :: { [string]: any }
	if type(raw.minServerVersion) == "number" and raw.minServerVersion > GameConfig.MIN_SERVER_VERSION then
		return nil, "incompatible_min_server_version", nil
	end

	local currentSchema = if type(raw.schemaVersion) == "number" and raw.schemaVersion >= 0
		then math.floor(raw.schemaVersion)
		else 0

	local preMigrationBackup: any = nil
	if currentSchema < GameConfig.SCHEMA_VERSION then
		preMigrationBackup = deepCopy(raw)
	end

	local safeNow = sanitizeTimestamp(now)

	-- Backfill cash and multi-currency ledger consistently
	local rawCurrencies = if type(raw.currencies) == "table" then raw.currencies :: { [string]: any } else nil
	local cashFallback = if rawCurrencies then sanitizeNonNegNumber(rawCurrencies.cash, 0) else 0
	local safeCash = sanitizeNonNegNumber(raw.cash, cashFallback)
	local tradeTokens = if rawCurrencies then sanitizeNonNegNumber(rawCurrencies.tradeTokens, 0) else 0

	raw.cash = safeCash
	raw.currencies = {
		cash = if rawCurrencies and isFiniteNonNegative(rawCurrencies.cash) then rawCurrencies.cash :: number else safeCash,
		tradeTokens = tradeTokens,
	}

	raw.totalCashEarned = sanitizeNonNegNumber(raw.totalCashEarned, 0)
	raw.totalPacksOpened = math.floor(sanitizeNonNegNumber(raw.totalPacksOpened, 0))
	raw.lastLogoutTime = if isFiniteNonNegative(raw.lastLogoutTime) then math.floor(raw.lastLogoutTime) else safeNow
	raw.lastOfflineClaimTime = if isFiniteNonNegative(raw.lastOfflineClaimTime)
		then math.floor(raw.lastOfflineClaimTime)
		else safeNow

	if type(raw.cards) ~= "table" then
		raw.cards = {}
	end
	if type(raw.equippedSlots) ~= "table" then
		raw.equippedSlots = {}
	end
	if type(raw.indexUnlocked) ~= "table" then
		raw.indexUnlocked = {}
	end

	local ring, cursor = backfillReceiptRing(raw.receiptRing, raw.receiptCursor)
	raw.receiptRing = ring
	raw.receiptCursor = cursor
	raw.settings = backfillSettings(raw.settings)
	raw.reservedV2 = backfillReservedV2(raw.reservedV2)

	-- Enforce Immutable Fact Ledger: strip any legacy derived stats
	for _, forbiddenKey in FORBIDDEN_DERIVED_FIELDS do
		raw[forbiddenKey] = nil
	end

	raw.schemaVersion = math.max(currentSchema, GameConfig.SCHEMA_VERSION)
	raw.minServerVersion = if raw.reservedV2.pendingTrade then GameConfig.MIN_SERVER_VERSION else 1

	return (raw :: any) :: ProfileData, nil, preMigrationBackup
end

return table.freeze(Migrations)
