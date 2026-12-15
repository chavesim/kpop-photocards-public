--!strict
-- V1.1 Game Passes (all 10) and Developer Products for Robux packs.
-- Replace placeholder gamePassId/productId (0) with Creator Hub IDs before publish.
-- Entitlements are NEVER persisted in ProfileData; they are computed dynamically via ModifierPipeline.

export type GamePassKey =
	"AutoCollect"
	| "AutoEquipBest"
	| "AutoSkip"
	| "VIP"
	| "DoubleMoney"
	| "SuperMutationLuck"
	| "UltraMutationLuck"
	| "GodlyMutationLuck"
	| "InventoryPlus500"
	| "FriendBoost"

export type GamePassDefinition = {
	key: GamePassKey,
	gamePassId: number,
	displayName: string,
	description: string,
	robuxPrice: number,
	category: "qol" | "boost" | "capacity" | "vip",
	sortOrder: number,
	enabledInV1_1: boolean,
}

export type DevProductDefinition = {
	key: string,
	productId: number,
	displayName: string,
	description: string,
	robuxPrice: number,
	packId: string,
	packCount: number,
	isPaidRandom: boolean,
	sortOrder: number,
}

local GAME_PASSES: { [GamePassKey]: GamePassDefinition } = {
	AutoCollect = {
		key = "AutoCollect",
		gamePassId = 0,
		displayName = "Auto-Collect",
		description = "Automatically collects plot earnings every few seconds.",
		robuxPrice = 149,
		category = "qol",
		sortOrder = 1,
		enabledInV1_1 = true,
	},
	AutoEquipBest = {
		key = "AutoEquipBest",
		gamePassId = 0,
		displayName = "Auto-Equip Best",
		description = "Automatically equips newly pulled cards if they beat your weakest slot.",
		robuxPrice = 199,
		category = "qol",
		sortOrder = 2,
		enabledInV1_1 = true,
	},
	AutoSkip = {
		key = "AutoSkip",
		gamePassId = 0,
		displayName = "Auto-Skip",
		description = "Skips pack reveal animations for rapid pulling.",
		robuxPrice = 129,
		category = "qol",
		sortOrder = 3,
		enabledInV1_1 = true,
	},
	VIP = {
		key = "VIP",
		gamePassId = 0,
		displayName = "VIP Backstage",
		description = "+50% de moedas recebidas do palco.",
		robuxPrice = 399,
		category = "vip",
		sortOrder = 4,
		enabledInV1_1 = false,
	},
	DoubleMoney = {
		key = "DoubleMoney",
		gamePassId = 0,
		displayName = "2x Cash",
		description = "Doubles all card cash generation (2.0x multiplier).",
		robuxPrice = 449,
		category = "boost",
		sortOrder = 5,
		enabledInV1_1 = true,
	},
	SuperMutationLuck = {
		key = "SuperMutationLuck",
		gamePassId = 0,
		displayName = "Super Mutation Luck",
		description = "+50% mutation chance and rarer mutation weighting.",
		robuxPrice = 249,
		category = "boost",
		sortOrder = 6,
		enabledInV1_1 = true,
	},
	UltraMutationLuck = {
		key = "UltraMutationLuck",
		gamePassId = 0,
		displayName = "Ultra Mutation Luck",
		description = "+125% mutation chance and boosted Holo/Neon/Prism odds.",
		robuxPrice = 499,
		category = "boost",
		sortOrder = 7,
		enabledInV1_1 = true,
	},
	GodlyMutationLuck = {
		key = "GodlyMutationLuck",
		gamePassId = 0,
		displayName = "Godly Mutation Luck",
		description = "+250% mutation chance and top Ethereal mutation weighting.",
		robuxPrice = 899,
		category = "boost",
		sortOrder = 8,
		enabledInV1_1 = true,
	},
	InventoryPlus500 = {
		key = "InventoryPlus500",
		gamePassId = 0,
		displayName = "Inventory +500",
		description = "Expands your photocard inventory limit by +500 slots.",
		robuxPrice = 299,
		category = "capacity",
		sortOrder = 9,
		enabledInV1_1 = true,
	},
	FriendBoost = {
		key = "FriendBoost",
		gamePassId = 0,
		displayName = "Friend Boost+",
		description = "Doubles your per-friend server cash bonus (+20% per friend, up to +100%).",
		robuxPrice = 199,
		category = "boost",
		sortOrder = 10,
		enabledInV1_1 = true,
	},
}

local PASS_KEYS: { GamePassKey } = {
	"AutoCollect",
	"AutoEquipBest",
	"AutoSkip",
	"VIP",
	"DoubleMoney",
	"SuperMutationLuck",
	"UltraMutationLuck",
	"GodlyMutationLuck",
	"InventoryPlus500",
	"FriendBoost",
}

local DEV_PRODUCTS: { [string]: DevProductDefinition } = {
	RobuxPack_Starlight = {
		key = "RobuxPack_Starlight",
		productId = 0,
		displayName = "1x Starlight Pack",
		description = "Opens 1 Starlight Premium Pack immediately.",
		robuxPrice = 149,
		packId = "RobuxStarlight",
		packCount = 1,
		isPaidRandom = true,
		sortOrder = 1,
	},
	RobuxPack_TripleStarlight = {
		key = "RobuxPack_TripleStarlight",
		productId = 0,
		displayName = "3x Starlight Pack Bundle",
		description = "Opens 3 Starlight Premium Packs immediately.",
		robuxPrice = 399,
		packId = "RobuxStarlight",
		packCount = 3,
		isPaidRandom = true,
		sortOrder = 2,
	},
}

local MonetizationConfig = {
	GAME_PASSES = GAME_PASSES,
	PASS_KEYS = PASS_KEYS,
	DEV_PRODUCTS = DEV_PRODUCTS,
}

function MonetizationConfig.getPass(key: string): GamePassDefinition?
	return (GAME_PASSES :: any)[key]
end

function MonetizationConfig.getPassById(gamePassId: number): GamePassDefinition?
	if gamePassId <= 0 then
		return nil
	end
	for _, def in GAME_PASSES do
		if def.gamePassId == gamePassId then
			return def
		end
	end
	return nil
end

function MonetizationConfig.getDevProduct(key: string): DevProductDefinition?
	return DEV_PRODUCTS[key]
end

function MonetizationConfig.getDevProductById(productId: number): DevProductDefinition?
	if productId <= 0 then
		return nil
	end
	for _, def in DEV_PRODUCTS do
		if def.productId == productId then
			return def
		end
	end
	return nil
end

return table.freeze(MonetizationConfig)
