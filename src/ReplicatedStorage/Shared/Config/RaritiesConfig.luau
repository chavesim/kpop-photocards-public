--!strict
-- Card rarity definitions: Common, Rare, Epic, Legendary, Mythic, Secret.
-- Pure Luau: colors stored as RgbColor tables (0-255).

local Types = require("../Rules/Types")

export type RarityId = Types.RarityId
export type RarityDefinition = Types.RarityDefinition

local BY_ID: { [RarityId]: RarityDefinition } = {
	Common = {
		id = "Common",
		displayName = "Common",
		sortOrder = 1,
		baseCashPerSec = 2,
		color = { r = 176, g = 186, b = 201 },
		accentColor = { r = 122, g = 132, b = 148 },
		glowIntensity = 0.10,
		announceGlobal = false,
	},
	Rare = {
		id = "Rare",
		displayName = "Rare",
		sortOrder = 2,
		baseCashPerSec = 8,
		color = { r = 74, g = 168, b = 255 },
		accentColor = { r = 42, g = 118, b = 224 },
		glowIntensity = 0.25,
		announceGlobal = false,
	},
	Epic = {
		id = "Epic",
		displayName = "Epic",
		sortOrder = 3,
		baseCashPerSec = 28,
		color = { r = 186, g = 88, b = 255 },
		accentColor = { r = 132, g = 50, b = 214 },
		glowIntensity = 0.45,
		announceGlobal = false,
	},
	Legendary = {
		id = "Legendary",
		displayName = "Legendary",
		sortOrder = 4,
		baseCashPerSec = 110,
		color = { r = 255, g = 196, b = 54 },
		accentColor = { r = 235, g = 136, b = 20 },
		glowIntensity = 0.65,
		announceGlobal = false,
	},
	Mythic = {
		id = "Mythic",
		displayName = "Mythic",
		sortOrder = 5,
		baseCashPerSec = 450,
		color = { r = 255, g = 68, b = 148 },
		accentColor = { r = 214, g = 28, b = 104 },
		glowIntensity = 0.85,
		announceGlobal = true,
	},
	Secret = {
		id = "Secret",
		displayName = "Secret",
		sortOrder = 6,
		baseCashPerSec = 2200,
		color = { r = 72, g = 255, b = 232 },
		accentColor = { r = 255, g = 92, b = 216 },
		glowIntensity = 1.00,
		announceGlobal = true,
	},
}

local ORDERED_IDS: { RarityId } = {
	"Common",
	"Rare",
	"Epic",
	"Legendary",
	"Mythic",
	"Secret",
} :: { RarityId }

local ORDERED_DEFS: { RarityDefinition } = {}
for _, id: RarityId in ORDERED_IDS do
	table.insert(ORDERED_DEFS, BY_ID[id])
end

local RaritiesConfig = {
	BY_ID = BY_ID :: { [RarityId]: RarityDefinition },
	ORDERED_IDS = ORDERED_IDS :: { RarityId },
}

function RaritiesConfig.get(id: string): RarityDefinition?
	return (BY_ID :: any)[id]
end

function RaritiesConfig.isValid(id: string): boolean
	return (BY_ID :: any)[id] ~= nil
end

function RaritiesConfig.getAllOrdered(): { RarityDefinition }
	return ORDERED_DEFS
end

return table.freeze(RaritiesConfig)
