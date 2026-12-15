--!strict
-- Pure Luau shared type definitions for Kpop Cards.
-- Zero Roblox engine globals so all Shared modules execute cleanly in both Roblox and Lune.

export type RgbColor = {
	r: number,
	g: number,
	b: number,
}

export type GradientStop = {
	time: number,
	color: RgbColor,
}

export type RarityId = "Common" | "Rare" | "Epic" | "Legendary" | "Mythic" | "Secret"

export type MutationId =
	"None"
	| "Foil"
	| "Holo"
	| "Gold"
	| "Neon"
	| "Diamond"
	| "Prism"
	| "Galaxy"
	| "Ethereal"
	| "BloodMoon"
	| "Celestial"
	| "Glitch"

export type CardOrigin = "free_pack" | "earned_pack" | "robux_pack" | "admin_grant" | "starter" | "exclusive"

export type LockState = "unlocked" | "locked" | "trade_escrow"

export type CardStatus = "ACTIVE" | "RETIRED"

export type CardInstance = {
	uid: string,
	defId: number,
	mutationId: MutationId,
	obtainedAt: number,
	origin: CardOrigin,
	lockState: LockState,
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
	grantedVipUntil: number?,
	packCollections: number?,
	lastPackCollectionAt: number?,
	packCollectionCheckpoints: { [string]: number }?,
	lastDebutRescueAt: number?,
	tradeHistoryVersion: number,
	binderClaims: { [string]: boolean },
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

export type ModifierOp = "add" | "mul" | "override"

export type ModifierStat = "cash_mult" | "mutation_luck" | "inventory_cap" | "offline_cap_sec"

export type Modifier = {
	id: string,
	stat: ModifierStat,
	op: ModifierOp,
	value: number,
	expiresAt: number?,
}

export type EconomySyncState = {
	storedBalance: number,
	moneyPerSec: number,
	lastSyncTimestamp: number,
	uncollectedCash: number,
}

export type Entitlements = {
	AutoCollect: boolean,
	AutoEquipBest: boolean,
	AutoSkip: boolean,
	VIP: boolean,
	DoubleMoney: boolean,
	SuperMutationLuck: boolean,
	UltraMutationLuck: boolean,
	GodlyMutationLuck: boolean,
	InventoryPlus500: boolean,
	FriendBoost: boolean,
	friendCount: number,
}

export type PolicyState = {
	loaded: boolean,
	arePaidRandomItemsRestricted: boolean,
	isPaidItemTradingAllowed: boolean,
	isSubjectToChinaPolicies: boolean,
}

export type KillSwitchState = {
	FreezePackOpening: boolean,
	DisableDevProducts: boolean,
	DisableOfflineClaims: boolean,
	DisableTrading: boolean?,
	DisableCardIds: { [string]: boolean },
	MaintenanceMode: boolean,
	updatedAt: number,
}

export type CardFallbackVisual = {
	primaryColor: RgbColor,
	secondaryColor: RgbColor,
	monogram: string,
	motif: string,
}

export type CardDefinition = {
	defId: number,
	title: string,
	memberName: string,
	group: string,
	era: string,
	concept: string,
	rarity: RarityId,
	imageAssetId: string,
	status: CardStatus,
	fallback: CardFallbackVisual,
}

export type CardOverride = {
	imageAssetId: string?,
	status: CardStatus?,
	title: string?,
	fallback: CardFallbackVisual?,
}

export type RarityDefinition = {
	id: RarityId,
	displayName: string,
	sortOrder: number,
	baseCashPerSec: number,
	color: RgbColor,
	accentColor: RgbColor,
	glowIntensity: number,
	announceGlobal: boolean,
}

export type MutationDefinition = {
	id: MutationId,
	displayName: string,
	sortOrder: number,
	weight: number,
	cashMultiplier: number,
	gradientStops: { GradientStop },
	gradientRotation: number,
	tintColor: RgbColor,
	particlePreset: string,
	badgeText: string,
	isRare: boolean?,
}

export type PackDefinition = {
	rewardCollections: number,
	id: string,
	displayName: string,
	description: string,
	sortOrder: number,
	rarityWeights: { [RarityId]: number },
	mutationBaseChance: number,
	accentColor: RgbColor,
	imageAssetId: string?,
	studioLocalAssetId: string?,
	tierTag: string?,
}

export type OfflineEarningsResult = {
	elapsedSec: number,
	cappedSec: number,
	earnedCash: number,
	valid: boolean,
	reason: string?,
}

export type RollResult = {
	defId: number,
	rarityId: RarityId,
	mutationId: MutationId,
	packId: string,
}

export type ExactOddsEntry = {
	id: string,
	probability: number,
	percentage: number,
}

export type PackExactOdds = {
	packId: string,
	mutationChance: number,
	rarities: { ExactOddsEntry },
	mutations: { ExactOddsEntry },
}

export type InventoryFilter = {
	query: string?,
	rarity: RarityId?,
	mutation: MutationId?,
	group: string?,
	lockedOnly: boolean?,
	equippedOnly: boolean?,
}

export type InventorySortKey = "cashPerSec" | "rarity" | "obtainedAt" | "name"

export type ClientSnapshot = {
	packProgress: { remainingByPack: { [string]: number }, debutRescueAt: number }?,
	userId: number,
	isOwner: boolean,
	plotIndex: number?,
	economy: EconomySyncState,
	cards: { [string]: CardInstance },
	equippedSlots: { [string]: string },
	indexUnlocked: { [string]: boolean },
	inventoryCap: number,
	settings: PlayerSettings,
	entitlements: Entitlements,
	policy: PolicyState,
	killSwitches: KillSwitchState,
	totalPacksOpened: number,
	progression: any?,
	liveEvent: any?,
	nextFreeSpinAt: number?,
}

return {}
