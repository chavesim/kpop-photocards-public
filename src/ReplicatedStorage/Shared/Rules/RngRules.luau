--!strict
-- Pure Luau pack RNG engine + exact probability calculator for PolicyService UI disclosure.
-- Both rollPack() and computeExactOdds() consume the exact same weight logic so displayed odds
-- are 100% mathematically identical to server rolls.

local AssetManifest = require("../Config/AssetManifest")
local MutationsConfig = require("../Config/MutationsConfig")
local PacksConfig = require("../Config/PacksConfig")
local RaritiesConfig = require("../Config/RaritiesConfig")
local Types = require("./Types")

export type RarityId = Types.RarityId
export type MutationId = Types.MutationId
export type PackDefinition = Types.PackDefinition
export type RollResult = Types.RollResult
export type ExactOddsEntry = Types.ExactOddsEntry
export type PackExactOdds = Types.PackExactOdds
export type RngFn = () -> number

local ORDERED_RARITIES: { RarityId } = RaritiesConfig.ORDERED_IDS :: any
local ROLLABLE_MUTATIONS: { MutationId } = MutationsConfig.ROLLABLE_IDS :: any

local RngRules = {}

local function clampRng(rng: RngFn?): number
	local v = if rng then rng() else math.random()
	if type(v) ~= "number" or v ~= v or v < 0 then
		return 0
	end
	if v >= 1 then
		return 0.999999999999
	end
	return v
end

local function sanitizeLuck(mutationLuckMult: number?): number
	if type(mutationLuckMult) ~= "number" or mutationLuckMult ~= mutationLuckMult or mutationLuckMult == math.huge then
		return 1.0
	end
	return math.max(0, mutationLuckMult)
end

-- Probability of rolling any non-None mutation (capped at 95% to preserve scarcity).
function RngRules.getEffectiveMutationChance(pack: PackDefinition, mutationLuckMult: number?): number
	local luck = sanitizeLuck(mutationLuckMult)
	return math.clamp(pack.mutationBaseChance * luck, 0, 0.95)
end

-- Mutation tier weights gently tilt toward rarer tiers as luck rises above 1.0x.
-- When an active Mutation Event features a specific mutation, its weight is multiplied cleanly.
function RngRules.getEffectiveMutationWeights(
	mutationLuckMult: number?,
	featuredMutationId: MutationId?,
	featuredMutationBoost: number?
): { [MutationId]: number }
	local luck = sanitizeLuck(mutationLuckMult)
	local extraLuck = math.max(0, luck - 1.0)
	local boost = if type(featuredMutationBoost) == "number" and featuredMutationBoost > 1 and featuredMutationBoost < 100
		then featuredMutationBoost
		else 1.0
	local weights: { [MutationId]: number } = {}

	for _, mutId: MutationId in ROLLABLE_MUTATIONS do
		local def = MutationsConfig.BY_ID[mutId]
		local tierBonus = 1 + (extraLuck * (def.sortOrder - 1) * 0.25)
		local eventMult = if featuredMutationId ~= nil and mutId == featuredMutationId then boost else 1.0
		weights[mutId] = def.weight * tierBonus * eventMult
	end

	return weights
end

-- Filters out any rarity with weight <= 0 or zero active non-disabled cards in AssetManifest.
local function getEffectiveRarityWeights(
	pack: PackDefinition,
	disabledCardIds: { [string]: boolean }?
): ({ { id: RarityId, weight: number } }, number)
	local list: { { id: RarityId, weight: number } } = {}
	local totalWeight = 0

	for _, rarityId: RarityId in ORDERED_RARITIES do
		local rawWeight = pack.rarityWeights[rarityId] or 0
		if rawWeight > 0 then
			local candidates = AssetManifest.getActiveByRarity(rarityId, disabledCardIds)
			if #candidates > 0 then
				table.insert(list, { id = rarityId, weight = rawWeight })
				totalWeight += rawWeight
			end
		end
	end

	return list, totalWeight
end

-- Computes exact normalized probabilities for both rarities and mutations (including None).
function RngRules.computeExactOdds(
	packId: string,
	mutationLuckMult: number?,
	disabledCardIds: { [string]: boolean }?,
	featuredMutationId: MutationId?,
	featuredMutationBoost: number?
): PackExactOdds?
	local pack = PacksConfig.get(packId)
	if not pack then
		return nil
	end

	local rarityEntries: { ExactOddsEntry } = {}
	local activeWeights, totalRarityWeight = getEffectiveRarityWeights(pack, disabledCardIds)
	local weightByRarity: { [RarityId]: number } = {}
	for _, item in activeWeights do
		weightByRarity[item.id] = item.weight
	end

	for _, rarityId: RarityId in ORDERED_RARITIES do
		local w = weightByRarity[rarityId] or 0
		local prob = if totalRarityWeight > 0 then (w / totalRarityWeight) else 0
		table.insert(rarityEntries, {
			id = rarityId :: string,
			probability = prob,
			percentage = prob * 100,
		})
	end

	local mutChance = RngRules.getEffectiveMutationChance(pack, mutationLuckMult)
	local mutWeights = RngRules.getEffectiveMutationWeights(mutationLuckMult, featuredMutationId, featuredMutationBoost)
	local totalMutWeight = 0
	for _, mutId: MutationId in ROLLABLE_MUTATIONS do
		totalMutWeight += mutWeights[mutId] or 0
	end

	local mutationEntries: { ExactOddsEntry } = {
		{
			id = "None",
			probability = 1 - mutChance,
			percentage = (1 - mutChance) * 100,
		},
	}

	for _, mutId: MutationId in ROLLABLE_MUTATIONS do
		local w = mutWeights[mutId] or 0
		local prob = if totalMutWeight > 0 then (mutChance * (w / totalMutWeight)) else 0
		table.insert(mutationEntries, {
			id = mutId :: string,
			probability = prob,
			percentage = prob * 100,
		})
	end

	return {
		packId = packId,
		mutationChance = mutChance,
		rarities = rarityEntries,
		mutations = mutationEntries,
	}
end

-- Rolls a single card + mutation from packId using optional injectable RNG (for Lune unit & Monte Carlo tests).
function RngRules.rollPack(
	packId: string,
	mutationLuckMult: number?,
	rng: RngFn?,
	disabledCardIds: { [string]: boolean }?,
	featuredMutationId: MutationId?,
	featuredMutationBoost: number?
): RollResult?
	local pack = PacksConfig.get(packId)
	if not pack then
		return nil
	end

	local activeWeights, totalRarityWeight = getEffectiveRarityWeights(pack, disabledCardIds)
	if totalRarityWeight <= 0 or #activeWeights == 0 then
		return nil
	end

	-- 1) Roll rarity
	local rarityRoll = clampRng(rng) * totalRarityWeight
	local chosenRarity: RarityId = activeWeights[#activeWeights].id
	local acc = 0
	for _, item in activeWeights do
		acc += item.weight
		if rarityRoll < acc then
			chosenRarity = item.id
			break
		end
	end

	-- 2) Uniform pick among active cards of chosenRarity
	local pool = AssetManifest.getActiveByRarity(chosenRarity, disabledCardIds)
	if #pool == 0 then
		return nil
	end
	local cardIndex = math.floor(clampRng(rng) * #pool) + 1
	if cardIndex > #pool then
		cardIndex = #pool
	end
	local chosenCard = pool[cardIndex]

	-- 3) Roll mutation
	local chosenMutation: MutationId = "None"
	local mutChance = RngRules.getEffectiveMutationChance(pack, mutationLuckMult)
	if clampRng(rng) < mutChance then
		local mutWeights = RngRules.getEffectiveMutationWeights(mutationLuckMult, featuredMutationId, featuredMutationBoost)
		local totalMutWeight = 0
		for _, mutId: MutationId in ROLLABLE_MUTATIONS do
			totalMutWeight += mutWeights[mutId] or 0
		end
		if totalMutWeight > 0 then
			local mutRoll = clampRng(rng) * totalMutWeight
			local mutAcc = 0
			chosenMutation = ROLLABLE_MUTATIONS[#ROLLABLE_MUTATIONS]
			for _, mutId: MutationId in ROLLABLE_MUTATIONS do
				mutAcc += mutWeights[mutId] or 0
				if mutRoll < mutAcc then
					chosenMutation = mutId
					break
				end
			end
		end
	end

	return {
		defId = chosenCard.defId,
		rarityId = chosenRarity,
		mutationId = chosenMutation,
		packId = packId,
	}
end

return table.freeze(RngRules)
