--!strict
-- Pure Luau K-Pop Stage Synergy Rules ("Lineup & Comeback Combos").
-- Zero Roblox engine globals; executes identically on server, client, and headless Lune tests.
-- Evaluates equipped stage cards dynamically (never persisted in ProfileData).

local AssetManifest = require("../Config/AssetManifest")
local Types = require("./Types")

export type CardInstance = Types.CardInstance
export type CardDefinition = Types.CardDefinition

export type SynergyCombo = {
	id: string,
	title: string,
	subtitle: string,
	bonusPct: number,
	category: "group" | "allkill" | "festival" | "resonance",
	group: string?,
}

export type SynergyGoal = {
	id: string,
	title: string,
	progressText: string,
	current: number,
	target: number,
	bonusPct: number,
	category: "group" | "allkill" | "festival" | "resonance",
}

export type SynergyReport = {
	multiplier: number,
	totalBonusPct: number,
	uncappedBonusPct: number,
	isCapped: boolean,
	equippedCount: number,
	distinctGroups: number,
	mutatedCount: number,
	activeCombos: { SynergyCombo },
	nextGoals: { SynergyGoal },
}

local SynergyRules = {
	MAX_BONUS_PCT = 100, -- Hard anti-hyperinflation cap (+100% => 2.00x max)
	GROUP_TIERS = {
		{ count = 6, bonusPct = 35, title = "World Tour Headliner" },
		{ count = 4, bonusPct = 20, title = "Full Comeback" },
		{ count = 2, bonusPct = 8, title = "Unit Debut" },
	},
	ALL_KILL_MIN_MEMBERS = 3,
	ALL_KILL_BONUS_PCT = 15,
	FESTIVAL_MIN_GROUPS = 5,
	FESTIVAL_BONUS_PCT = 15,
	RESONANCE_MIN_MUTATED = 4,
	RESONANCE_BONUS_PCT = 12,
}

local function resolveDef(defId: number, cardDefs: { [number]: CardDefinition }?): CardDefinition?
	if cardDefs and cardDefs[defId] then
		return cardDefs[defId]
	end
	return AssetManifest.getCard(defId)
end

function SynergyRules.evaluate(
	equippedCards: { CardInstance }?,
	cardDefs: { [number]: CardDefinition }?
): SynergyReport
	local activeCombos: { SynergyCombo } = {}
	local nextGoals: { SynergyGoal } = {}

	if not equippedCards or #equippedCards == 0 then
		table.insert(nextGoals, {
			id = "goal_first_unit",
			title = "Unit Debut (Mesmo Grupo)",
			progressText = "0/2 cards",
			current = 0,
			target = 2,
			bonusPct = 8,
			category = "group",
		})
		table.insert(nextGoals, {
			id = "goal_festival",
			title = "Seoul Festival Lineup",
			progressText = "0/5 grupos",
			current = 0,
			target = 5,
			bonusPct = SynergyRules.FESTIVAL_BONUS_PCT,
			category = "festival",
		})
		table.insert(nextGoals, {
			id = "goal_resonance",
			title = "Lightstick Resonance",
			progressText = "0/4 mutações",
			current = 0,
			target = 4,
			bonusPct = SynergyRules.RESONANCE_BONUS_PCT,
			category = "resonance",
		})
		return {
			multiplier = 1.0,
			totalBonusPct = 0,
			uncappedBonusPct = 0,
			isCapped = false,
			equippedCount = 0,
			distinctGroups = 0,
			mutatedCount = 0,
			activeCombos = activeCombos,
			nextGoals = nextGoals,
		}
	end

	local groupCounts: { [string]: number } = {}
	local groupMembers: { [string]: { [string]: boolean } } = {}
	local mutatedCount = 0
	local equippedCount = 0

	for _, card in equippedCards do
		local def = resolveDef(card.defId, cardDefs)
		if def then
			equippedCount += 1
			local grp = def.group
			groupCounts[grp] = (groupCounts[grp] or 0) + 1
			local members = groupMembers[grp]
			if not members then
				members = {}
				groupMembers[grp] = members
			end
			if type(def.memberName) == "string" and def.memberName ~= "" then
				members[def.memberName] = true
			end
			if card.mutationId ~= "None" then
				mutatedCount += 1
			end
		end
	end

	local sortedGroups: { string } = {}
	for grp in groupCounts do
		table.insert(sortedGroups, grp)
	end
	table.sort(sortedGroups)

	local distinctGroups = #sortedGroups
	local uncappedPct = 0

	-- 1) Group Lineup Combos & Bias All-Kill (3+ distinct members of same group)
	for _, grp in sortedGroups do
		local count = groupCounts[grp]
		local matchedTier: { count: number, bonusPct: number, title: string }? = nil
		local nextTier: { count: number, bonusPct: number, title: string }? = nil

		for _, tier in SynergyRules.GROUP_TIERS do
			if count >= tier.count then
				matchedTier = tier
				break
			else
				nextTier = tier
			end
		end

		if matchedTier then
			uncappedPct += matchedTier.bonusPct
			table.insert(activeCombos, {
				id = "group_" .. grp,
				title = string.format("%s • %s", grp, matchedTier.title),
				subtitle = string.format("%d cards no palco", count),
				bonusPct = matchedTier.bonusPct,
				category = "group",
				group = grp,
			})
		end

		if nextTier then
			table.insert(nextGoals, {
				id = "goal_group_" .. grp,
				title = string.format("%s • %s", grp, nextTier.title),
				progressText = string.format("%d/%d cards", count, nextTier.count),
				current = count,
				target = nextTier.count,
				bonusPct = nextTier.bonusPct,
				category = "group",
			})
		end

		-- Count distinct idol members for Bias All-Kill
		local memberCount = 0
		local members = groupMembers[grp]
		if members then
			for _ in members do
				memberCount += 1
			end
		end
		if memberCount >= SynergyRules.ALL_KILL_MIN_MEMBERS then
			uncappedPct += SynergyRules.ALL_KILL_BONUS_PCT
			table.insert(activeCombos, {
				id = "allkill_" .. grp,
				title = string.format("%s • Bias All-Kill", grp),
				subtitle = string.format("%d membros distintos", memberCount),
				bonusPct = SynergyRules.ALL_KILL_BONUS_PCT,
				category = "allkill",
				group = grp,
			})
		elseif memberCount == SynergyRules.ALL_KILL_MIN_MEMBERS - 1 then
			table.insert(nextGoals, {
				id = "goal_allkill_" .. grp,
				title = string.format("%s • Bias All-Kill", grp),
				progressText = string.format("%d/%d membros", memberCount, SynergyRules.ALL_KILL_MIN_MEMBERS),
				current = memberCount,
				target = SynergyRules.ALL_KILL_MIN_MEMBERS,
				bonusPct = SynergyRules.ALL_KILL_BONUS_PCT,
				category = "allkill",
			})
		end
	end

	-- 2) Seoul Festival Lineup (5+ distinct groups)
	if distinctGroups >= SynergyRules.FESTIVAL_MIN_GROUPS then
		uncappedPct += SynergyRules.FESTIVAL_BONUS_PCT
		table.insert(activeCombos, {
			id = "festival_lineup",
			title = "Seoul Festival Lineup",
			subtitle = string.format("%d grupos diferentes no palco", distinctGroups),
			bonusPct = SynergyRules.FESTIVAL_BONUS_PCT,
			category = "festival",
			group = nil,
		})
	else
		table.insert(nextGoals, {
			id = "goal_festival",
			title = "Seoul Festival Lineup",
			progressText = string.format("%d/%d grupos", distinctGroups, SynergyRules.FESTIVAL_MIN_GROUPS),
			current = distinctGroups,
			target = SynergyRules.FESTIVAL_MIN_GROUPS,
			bonusPct = SynergyRules.FESTIVAL_BONUS_PCT,
			category = "festival",
		})
	end

	-- 3) Lightstick Resonance (4+ mutated cards)
	if mutatedCount >= SynergyRules.RESONANCE_MIN_MUTATED then
		uncappedPct += SynergyRules.RESONANCE_BONUS_PCT
		table.insert(activeCombos, {
			id = "lightstick_resonance",
			title = "Lightstick Resonance",
			subtitle = string.format("%d cards com mutação", mutatedCount),
			bonusPct = SynergyRules.RESONANCE_BONUS_PCT,
			category = "resonance",
			group = nil,
		})
	else
		table.insert(nextGoals, {
			id = "goal_resonance",
			title = "Lightstick Resonance",
			progressText = string.format("%d/%d mutações", mutatedCount, SynergyRules.RESONANCE_MIN_MUTATED),
			current = mutatedCount,
			target = SynergyRules.RESONANCE_MIN_MUTATED,
			bonusPct = SynergyRules.RESONANCE_BONUS_PCT,
			category = "resonance",
		})
	end

	-- Sort active combos highest bonus first; next goals closest to completion first
	table.sort(activeCombos, function(a, b)
		if a.bonusPct ~= b.bonusPct then
			return a.bonusPct > b.bonusPct
		end
		return a.title < b.title
	end)
	table.sort(nextGoals, function(a, b)
		local ra = a.current / math.max(1, a.target)
		local rb = b.current / math.max(1, b.target)
		if ra ~= rb then
			return ra > rb
		end
		return a.bonusPct > b.bonusPct
	end)

	-- Keep top 4 most actionable next goals
	while #nextGoals > 4 do
		table.remove(nextGoals)
	end

	local cappedPct = math.min(SynergyRules.MAX_BONUS_PCT, math.max(0, uncappedPct))
	local multiplier = 1.0 + (cappedPct / 100)

	return {
		multiplier = multiplier,
		totalBonusPct = cappedPct,
		uncappedBonusPct = uncappedPct,
		isCapped = uncappedPct > SynergyRules.MAX_BONUS_PCT,
		equippedCount = equippedCount,
		distinctGroups = distinctGroups,
		mutatedCount = mutatedCount,
		activeCombos = activeCombos,
		nextGoals = nextGoals,
	}
end

function SynergyRules.evaluateMultiplier(
	equippedCards: { CardInstance }?,
	cardDefs: { [number]: CardDefinition }?
): number
	return SynergyRules.evaluate(equippedCards, cardDefs).multiplier
end

return table.freeze(SynergyRules)
