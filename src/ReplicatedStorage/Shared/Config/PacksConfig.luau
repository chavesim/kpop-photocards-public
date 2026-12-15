--!strict
-- Pack catalog with collection targets, rarity weights, and mutation rates.
-- Server RNG and client odds modal both read directly from these exact weight tables.

local Types = require("../Rules/Types")

export type PackDefinition = Types.PackDefinition
export type RarityId = Types.RarityId

local BY_ID: { [string]: PackDefinition } = {
	Base = {
		id = "Base",
		displayName = "Debut Pack",
		description = "Starter K-pop photocard pack with balanced debut odds.",
		sortOrder = 1,
		rewardCollections = 1,
		rarityWeights = {
			Common = 6800,
			Rare = 2200,
			Epic = 750,
			Legendary = 200,
			Mythic = 45,
			Secret = 5,
		},
		mutationBaseChance = 0.14,
		accentColor = { r = 132, g = 186, b = 255 },
		-- Upload assets/packs/transparent/pack_base_debut.png to Roblox Asset Manager and paste rbxassetid://<ID>
		imageAssetId = "",
		studioLocalAssetId = "rbxasset://textures/kpop_packs/pack_base_debut.png",
		tierTag = "STARTER",
	},
	Tier1 = {
		id = "Tier1",
		displayName = "Encore Pack",
		description = "Stage-ready pack with higher Rare and Epic rates.",
		sortOrder = 2,
		rewardCollections = 3,
		rarityWeights = {
			Common = 4400,
			Rare = 3200,
			Epic = 1650,
			Legendary = 580,
			Mythic = 150,
			Secret = 20,
		},
		mutationBaseChance = 0.20,
		accentColor = { r = 186, g = 108, b = 255 },
		-- Upload assets/packs/transparent/pack_tier1_encore.png and paste rbxassetid://<ID>
		imageAssetId = "",
		studioLocalAssetId = "rbxasset://textures/kpop_packs/pack_tier1_encore.png",
		tierTag = "STAGE TIER",
	},
	Tier2 = {
		id = "Tier2",
		displayName = "World Tour Pack",
		description = "High-tier concert pull table focused on Epic and Legendary cards.",
		sortOrder = 3,
		rewardCollections = 6,
		rarityWeights = {
			Common = 1800,
			Rare = 3000,
			Epic = 3100,
			Legendary = 1550,
			Mythic = 480,
			Secret = 70,
		},
		mutationBaseChance = 0.28,
		accentColor = { r = 255, g = 178, b = 64 },
		-- Upload assets/packs/transparent/pack_tier2_world_tour.png and paste rbxassetid://<ID>
		imageAssetId = "",
		studioLocalAssetId = "rbxasset://textures/kpop_packs/pack_tier2_world_tour.png",
		tierTag = "HEADLINER",
	},
	Tier3 = {
		id = "Tier3",
		displayName = "Daesang Vault Pack",
		description = "Prestige vault pack with top Mythic and Secret pull rates.",
		sortOrder = 4,
		rewardCollections = 12,
		rarityWeights = {
			Common = 400,
			Rare = 1400,
			Epic = 3400,
			Legendary = 3100,
			Mythic = 1400,
			Secret = 300,
		},
		mutationBaseChance = 0.36,
		accentColor = { r = 255, g = 74, b = 152 },
		-- Upload assets/packs/transparent/pack_tier3_daesang_vault.png and paste rbxassetid://<ID>
		imageAssetId = "",
		studioLocalAssetId = "rbxasset://textures/kpop_packs/pack_tier3_daesang_vault.png",
		tierTag = "GRAND PRIZE",
	},
	VIP = {
		id = "VIP",
		displayName = "Backstage Pack",
		description = "Pacote de bastidores com mais chances de cartas especiais.",
		sortOrder = 5,
		rewardCollections = 9,
		rarityWeights = {
			Common = 0,
			Rare = 1500,
			Epic = 3500,
			Legendary = 3200,
			Mythic = 1450,
			Secret = 350,
		},
		mutationBaseChance = 0.42,
		accentColor = { r = 255, g = 215, b = 78 },
		-- Upload assets/packs/transparent/pack_vip_backstage.png and paste rbxassetid://<ID>
		imageAssetId = "",
		studioLocalAssetId = "rbxasset://textures/kpop_packs/pack_vip_backstage.png",
		tierTag = "BACKSTAGE",
	},
	RobuxStarlight = {
		id = "RobuxStarlight",
		displayName = "Starlight Pack",
		description = "Recompensa de palco com as maiores chances de mutação.",
		sortOrder = 6,
		rewardCollections = 16,
		rarityWeights = {
			Common = 0,
			Rare = 500,
			Epic = 2800,
			Legendary = 4000,
			Mythic = 2100,
			Secret = 600,
		},
		mutationBaseChance = 0.50,
		accentColor = { r = 74, g = 248, b = 232 },
		-- Upload assets/packs/transparent/pack_robux_starlight.png and paste rbxassetid://<ID>
		imageAssetId = "",
		studioLocalAssetId = "rbxasset://textures/kpop_packs/pack_robux_starlight.png",
		tierTag = "ULTRA HOLO",
	},
}

local ORDERED_IDS: { string } = {
	"Base",
	"Tier1",
	"Tier2",
	"Tier3",
	"VIP",
	"RobuxStarlight",
}

local ORDERED_DEFS: { PackDefinition } = {}
for _, id in ORDERED_IDS do
	table.insert(ORDERED_DEFS, BY_ID[id])
end

local PacksConfig = {
	BY_ID = BY_ID,
	ORDERED_IDS = ORDERED_IDS,
}

function PacksConfig.get(id: string): PackDefinition?
	return BY_ID[id]
end

function PacksConfig.isValid(id: string): boolean
	return BY_ID[id] ~= nil
end

function PacksConfig.getAllOrdered(): { PackDefinition }
	return ORDERED_DEFS
end

-- Returns cloud imageAssetId when published, or local Studio rbxasset:// pack PNG in Studio playtests.
function PacksConfig.resolveImageAssetId(id: string?, isStudio: boolean): string
	if not id then
		return ""
	end
	local pack = BY_ID[id]
	if not pack then
		return ""
	end
	if type(pack.imageAssetId) == "string" and pack.imageAssetId ~= "" then
		return pack.imageAssetId
	end
	if isStudio and type(pack.studioLocalAssetId) == "string" and pack.studioLocalAssetId ~= "" then
		return pack.studioLocalAssetId
	end
	return ""
end

return table.freeze(PacksConfig)
