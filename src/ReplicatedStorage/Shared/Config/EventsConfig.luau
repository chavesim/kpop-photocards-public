--!strict
-- Pure Luau configuration and deterministic rules for 10-minute Mutation Weather Live Events
-- (Spin-a-Card inspired rotation with Rare Chase Mutations), Lucky Spin Wheel, and 5-to-1 Card Fusion.
-- Zero Roblox engine globals so tests run directly in headless Lune.

local MutationsConfig = require("./MutationsConfig")
local RngRules = require("../Rules/RngRules")
local Types = require("../Rules/Types")

export type RgbColor = Types.RgbColor
export type RarityId = Types.RarityId
export type MutationId = Types.MutationId
export type Modifier = Types.Modifier
export type RngFn = () -> number

export type LiveEventId =
	"GoldenHour"
	| "HologramStorm"
	| "NeonNight"
	| "DiamondRain"
	| "PrismSurge"
	| "GalaxyRift"
	| "EtherealMist"
	| "BloodMoonEclipse"
	| "CelestialAurora"
	| "GlitchInvasion"
	| "StarlightFever"
	| "EncoreRush"

export type LiveEventDefinition = {
	id: LiveEventId,
	name: string,
	shortLabel: string,
	description: string,
	cashMult: number,
	luckAdd: number,

	featuredMutationId: MutationId?,
	featuredMutationBoost: number,
	isRare: boolean,
	color: RgbColor,
}

export type ActiveLiveEvent = {
	id: LiveEventId,
	name: string,
	shortLabel: string,
	description: string,
	cashMult: number,
	luckAdd: number,

	featuredMutationId: MutationId?,
	featuredMutationBoost: number,
	isRare: boolean,
	color: RgbColor,
	startedAt: number,
	endsAt: number,
}

export type NextEventPreview = {
	id: LiveEventId,
	name: string,
	shortLabel: string,
	featuredMutationId: MutationId?,
	isRare: boolean,
	color: RgbColor,
}

export type LiveEventState = {
	activeEvent: ActiveLiveEvent?,
	nextEventAt: number,
	nextEvent: NextEventPreview?,
}

export type WheelRewardKind = "cash" | "pack"

export type WheelWedge = {
	index: number,
	label: string,
	kind: WheelRewardKind,
	cash: number?,
	pack: string?,
	weight: number,
}

export type WheelProbabilityEntry = {
	index: number,
	label: string,
	kind: WheelRewardKind,
	weight: number,
	probability: number,
	percentage: number,
}

local LIVE_EVENTS: { [string]: LiveEventDefinition } = {
	GoldenHour = {
		id = "GoldenHour",
		name = "☀ CHUVA DOURADA ☀",
		shortLabel = "Gold",
		description = "+60% Sorte • 8x Mutação GOLD • 1.5x Cash/s!",
		cashMult = 1.5,
		luckAdd = 0.6,

		featuredMutationId = "Gold",
		featuredMutationBoost = 8.0,
		isRare = false,
		color = { r = 255, g = 211, b = 92 },
	},
	HologramStorm = {
		id = "HologramStorm",
		name = "✦ TEMPESTADE HOLO ✦",
		shortLabel = "Holo",
		description = "+50% Sorte • 8x Mutação HOLO em todos os pacotes!",
		cashMult = 1.0,
		luckAdd = 0.5,

		featuredMutationId = "Holo",
		featuredMutationBoost = 8.0,
		isRare = false,
		color = { r = 72, g = 236, b = 255 },
	},
	NeonNight = {
		id = "NeonNight",
		name = "⚡ NOITE NEON ⚡",
		shortLabel = "Neon",
		description = "+75% Sorte • 9x Mutação NEON nas aberturas!",
		cashMult = 1.0,
		luckAdd = 0.75,

		featuredMutationId = "Neon",
		featuredMutationBoost = 9.0,
		isRare = false,
		color = { r = 255, g = 66, b = 192 },
	},
	DiamondRain = {
		id = "DiamondRain",
		name = "💎 CHUVA DE DIAMANTES 💎",
		shortLabel = "Diamond",
		description = "+80% Sorte • 10x Mutação DIAMOND!",
		cashMult = 1.0,
		luckAdd = 0.8,

		featuredMutationId = "Diamond",
		featuredMutationBoost = 10.0,
		isRare = false,
		color = { r = 136, g = 232, b = 255 },
	},
	PrismSurge = {
		id = "PrismSurge",
		name = "🌈 ARCO-ÍRIS PRISM 🌈",
		shortLabel = "Prism",
		description = "+85% Sorte • 10x PRISM",
		cashMult = 1.0,
		luckAdd = 0.85,

		featuredMutationId = "Prism",
		featuredMutationBoost = 10.0,
		isRare = false,
		color = { r = 255, g = 152, b = 224 },
	},
	GalaxyRift = {
		id = "GalaxyRift",
		name = "🌌 FENDA GALÁXIA 🌌",
		shortLabel = "Galaxy (Rara)",
		description = "+100% Sorte • 12x Mutação RARA GALAXY!",
		cashMult = 1.25,
		luckAdd = 1.0,

		featuredMutationId = "Galaxy",
		featuredMutationBoost = 12.0,
		isRare = true,
		color = { r = 172, g = 104, b = 255 },
	},
	EtherealMist = {
		id = "EtherealMist",
		name = "✨ NÉVOA ETHEREAL ✨",
		shortLabel = "Ethereal (Rara)",
		description = "+100% Sorte • 12x Mutação RARA ETHEREAL!",
		cashMult = 1.25,
		luckAdd = 1.0,

		featuredMutationId = "Ethereal",
		featuredMutationBoost = 12.0,
		isRare = true,
		color = { r = 204, g = 248, b = 255 },
	},
	BloodMoonEclipse = {
		id = "BloodMoonEclipse",
		name = "🌑 ECLIPSE BLOOD MOON 🌑",
		shortLabel = "Blood Moon (Ultra Rara)",
		description = "+110% Sorte • 14x BLOOD MOON • 1.5x Cash/s!",
		cashMult = 1.5,
		luckAdd = 1.1,

		featuredMutationId = "BloodMoon",
		featuredMutationBoost = 14.0,
		isRare = true,
		color = { r = 255, g = 62, b = 96 },
	},
	CelestialAurora = {
		id = "CelestialAurora",
		name = "🌟 AURORA CELESTIAL 🌟",
		shortLabel = "Celestial (Mítica)",
		description = "+120% Sorte • 15x CELESTIAL • 2x Cash/s!",
		cashMult = 2.0,
		luckAdd = 1.2,

		featuredMutationId = "Celestial",
		featuredMutationBoost = 15.0,
		isRare = true,
		color = { r = 255, g = 232, b = 136 },
	},
	GlitchInvasion = {
		id = "GlitchInvasion",
		name = "👾 INVASÃO GLITCH 👾",
		shortLabel = "Glitch (Secreta)",
		description = "+150% Sorte • 18x Mutação SECRETA GLITCH!",
		cashMult = 1.5,
		luckAdd = 1.5,

		featuredMutationId = "Glitch",
		featuredMutationBoost = 18.0,
		isRare = true,
		color = { r = 56, g = 255, b = 188 },
	},
	-- Legacy Concert Fever events kept registered for Director QA & backward compatibility
	StarlightFever = {
		id = "StarlightFever",
		name = "★ STARLIGHT FEVER ★",
		shortLabel = "Starlight 2x",
		description = "2x Cash/s em todos os palcos!",
		cashMult = 2.0,
		luckAdd = 0,

		featuredMutationId = nil,
		featuredMutationBoost = 1.0,
		isRare = false,
		color = { r = 255, g = 204, b = 72 },
	},
	EncoreRush = {
		id = "EncoreRush",
		name = "⚡ ENCORE RUSH ⚡",
		shortLabel = "+25% MOEDAS",
		description = "+25% de moedas do palco enquanto o evento estiver ativo.",
		cashMult = 1.25,
		luckAdd = 0,

		featuredMutationId = nil,
		featuredMutationBoost = 1.0,
		isRare = false,
		color = { r = 255, g = 74, b = 166 },
	},
}

-- Scheduled 10-minute Mutation Event rotation (all Spin-a-Card style mutations + rare chase events)
local LIVE_EVENT_IDS: { LiveEventId } = {
	"GoldenHour",
	"HologramStorm",
	"NeonNight",
	"DiamondRain",
	"PrismSurge",
	"GalaxyRift",
	"EtherealMist",
	"BloodMoonEclipse",
	"CelestialAurora",
	"GlitchInvasion",
} :: { LiveEventId }

local WHEEL_WEDGES: { WheelWedge } = {
	{ index = 1, label = "$250 Cash", kind = "cash", cash = 250, pack = nil, weight = 26 },
	{ index = 2, label = "Debut Pack", kind = "pack", cash = nil, pack = "Base", weight = 22 },
	{ index = 3, label = "$1,000 Cash", kind = "cash", cash = 1000, pack = nil, weight = 16 },
	{ index = 4, label = "Encore Pack", kind = "pack", cash = nil, pack = "Tier1", weight = 14 },
	{ index = 5, label = "$3,500 Cash", kind = "cash", cash = 3500, pack = nil, weight = 10 },
	{ index = 6, label = "World Tour Pack", kind = "pack", cash = nil, pack = "Tier2", weight = 7 },
	{ index = 7, label = "$12,000 Cash", kind = "cash", cash = 12000, pack = nil, weight = 3.5 },
	{ index = 8, label = "Daesang Vault Pack", kind = "pack", cash = nil, pack = "Tier3", weight = 1.5 },
}

local WHEEL_TOTAL_WEIGHT = 0
for _, wedge in WHEEL_WEDGES do
	WHEEL_TOTAL_WEIGHT += wedge.weight
end

local CRAFT_UPGRADES: { [string]: RarityId } = {
	Common = "Rare",
	Rare = "Epic",
	Epic = "Legendary",
	Legendary = "Mythic",
	Mythic = "Secret",
}

local CRAFT_ORDERED_SOURCES: { RarityId } = {
	"Common",
	"Rare",
	"Epic",
	"Legendary",
	"Mythic",
} :: { RarityId }

local ROLLABLE_MUTATIONS: { MutationId } = MutationsConfig.ROLLABLE_IDS :: any

local EventsConfig = {
	-- 10-minute Mutation Event schedule (600s cadence, 180s active window)
	EVENT_INTERVAL_SEC = 600,
	EVENT_DURATION_SEC = 180,
	FIRST_EVENT_DELAY_SEC = 45,
	LIVE_EVENTS = LIVE_EVENTS,
	LIVE_EVENT_IDS = LIVE_EVENT_IDS,

	-- Lucky Spin Wheel configuration
	WHEEL_WEDGES = WHEEL_WEDGES,
	WHEEL_TOTAL_WEIGHT = WHEEL_TOTAL_WEIGHT,
	WHEEL_FREE_COOLDOWN_SEC = 300,
	WHEEL_CASH_COST = 400,
	WHEEL_FREE_VIP_CHANCE = 0.01,

	-- 5-to-1 Photocard Fusion / Craft Lab configuration
	CRAFT_COST_COUNT = 5,
	CRAFT_UPGRADES = CRAFT_UPGRADES,
	CRAFT_ORDERED_SOURCES = CRAFT_ORDERED_SOURCES,
	CRAFT_MUTATION_BASE_CHANCE = 0.25,
}

local function clampRng(rngFn: RngFn?): number
	local v = if rngFn then rngFn() else math.random()
	if type(v) ~= "number" or v ~= v or v < 0 then
		return 0
	end
	if v >= 1 then
		return 0.999999999999
	end
	return v
end

local function isFinite(n: any): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

function EventsConfig.getEvent(eventId: string): LiveEventDefinition?
	return LIVE_EVENTS[eventId]
end

-- Deterministically rolls a weighted wheel wedge using optional rngFn (returning [0, 1)).
-- Returns (wedgeIndex, wedgeDefinition).
function EventsConfig.rollWheelWedge(rngFn: RngFn?): (number, WheelWedge)
	local roll = clampRng(rngFn) * WHEEL_TOTAL_WEIGHT
	local acc = 0
	for idx, wedge in WHEEL_WEDGES do
		acc += wedge.weight
		if roll < acc then
			return idx, wedge
		end
	end
	local lastIndex = #WHEEL_WEDGES
	return lastIndex, WHEEL_WEDGES[lastIndex]
end

function EventsConfig.rollWheelVipBonus(usingFreeSpin: boolean, rngFn: RngFn?): boolean
	return usingFreeSpin and clampRng(rngFn) < EventsConfig.WHEEL_FREE_VIP_CHANCE
end

-- Returns exact normalized probabilities for all 8 wheel wedges.
function EventsConfig.getWheelProbabilities(): { WheelProbabilityEntry }
	local out: { WheelProbabilityEntry } = {}
	for _, wedge in WHEEL_WEDGES do
		local prob = if WHEEL_TOTAL_WEIGHT > 0 then (wedge.weight / WHEEL_TOTAL_WEIGHT) else 0
		table.insert(out, {
			index = wedge.index,
			label = wedge.label,
			kind = wedge.kind,
			weight = wedge.weight,
			probability = prob,
			percentage = prob * 100,
		})
	end
	return out
end

-- Returns the upgraded target rarity for 5-to-1 fusion, or nil if sourceRarity cannot be upgraded.
function EventsConfig.getCraftTarget(sourceRarity: string): RarityId?
	return CRAFT_UPGRADES[sourceRarity]
end

-- Rolls a mutation for a newly crafted card using player's mutationLuckMult and RngRules tier weights.
function EventsConfig.rollCraftMutation(mutationLuckMult: number?, rngFn: RngFn?): MutationId
	local luck = if isFinite(mutationLuckMult) and (mutationLuckMult :: number) >= 0 then (mutationLuckMult :: number) else 1.0
	local mutChance = math.clamp(EventsConfig.CRAFT_MUTATION_BASE_CHANCE * luck, 0, 0.95)
	if clampRng(rngFn) >= mutChance then
		return "None"
	end

	local mutWeights = RngRules.getEffectiveMutationWeights(luck)
	local totalWeight = 0
	for _, mutId: MutationId in ROLLABLE_MUTATIONS do
		totalWeight += mutWeights[mutId] or 0
	end
	if totalWeight <= 0 then
		return "None"
	end

	local roll = clampRng(rngFn) * totalWeight
	local acc = 0
	for _, mutId: MutationId in ROLLABLE_MUTATIONS do
		acc += mutWeights[mutId] or 0
		if roll < acc then
			return mutId
		end
	end
	return ROLLABLE_MUTATIONS[#ROLLABLE_MUTATIONS]
end

-- Converts an active Live Event (or definition) into ModifierPipeline-compatible modifiers.
function EventsConfig.getEventModifiers(activeEvent: any?): { Modifier }
	local mods: { Modifier } = {}
	if type(activeEvent) ~= "table" then
		return mods
	end

	local expiresAt: number? = if isFinite(activeEvent.endsAt) then activeEvent.endsAt else nil

	if isFinite(activeEvent.cashMult) and activeEvent.cashMult > 0 and activeEvent.cashMult ~= 1.0 then
		table.insert(mods, {
			id = "live_event_cash_mult",
			stat = "cash_mult",
			op = "mul",
			value = activeEvent.cashMult,
			expiresAt = expiresAt,
		})
	end

	if isFinite(activeEvent.luckAdd) and activeEvent.luckAdd ~= 0 then
		table.insert(mods, {
			id = "live_event_mutation_luck",
			stat = "mutation_luck",
			op = "add",
			value = activeEvent.luckAdd,
			expiresAt = expiresAt,
		})
	end


	return mods
end

return table.freeze(EventsConfig)
