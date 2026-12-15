--!strict
-- Generic stat modifier pipeline + SynergyEvaluator V1 no-op hook.
-- Pure Luau: zero Roblox engine service dependencies.
-- Modifiers are computed dynamically from entitlements/buffs and NEVER persisted in ProfileData.

local GameConfig = require("../Config/GameConfig")
local SynergyRules = require("./SynergyRules")
local Types = require("./Types")

export type Modifier = Types.Modifier
export type ModifierStat = Types.ModifierStat
export type Entitlements = Types.Entitlements
export type CardInstance = Types.CardInstance
export type CardDefinition = Types.CardDefinition

local SynergyEvaluator = {}

-- Evaluates K-Pop Stage Synergies (Group Lineup, Bias All-Kill, Festival Lineup, Lightstick Resonance).
-- Purely derived from equipped cards at runtime (zero save migration, hard-capped at 2.0x).
function SynergyEvaluator.evaluate(equippedCards: { CardInstance }?, cardDefs: { [number]: CardDefinition }?): number
	return SynergyRules.evaluateMultiplier(equippedCards, cardDefs)
end

function SynergyEvaluator.getReport(equippedCards: { CardInstance }?, cardDefs: { [number]: CardDefinition }?): SynergyRules.SynergyReport
	return SynergyRules.evaluate(equippedCards, cardDefs)
end

local ModifierPipeline = {
	SynergyEvaluator = SynergyEvaluator,
}

local function isFinite(n: number): boolean
	return type(n) == "number" and n == n and n ~= math.huge and n ~= -math.huge
end

function ModifierPipeline.isActive(mod: Modifier, now: number?): boolean
	if mod.expiresAt == nil then
		return true
	end
	if now == nil then
		return true
	end
	return mod.expiresAt > now
end

-- Evaluates baseValue through all active modifiers matching stat:
-- 1) override (if any, replaces base with highest active override)
-- 2) add (summed onto base)
-- 3) mul (multiplied sequentially)
function ModifierPipeline.evaluateStat(
	baseValue: number,
	stat: ModifierStat,
	modifiers: { Modifier }?,
	now: number?
): number
	local result = if isFinite(baseValue) then baseValue else 0
	if not modifiers or #modifiers == 0 then
		return result
	end

	local overrideVal: number? = nil
	local addSum = 0
	local mulProd = 1

	for _, mod in modifiers do
		if mod.stat == stat and ModifierPipeline.isActive(mod, now) and isFinite(mod.value) then
			if mod.op == "override" then
				if overrideVal == nil or mod.value > overrideVal then
					overrideVal = mod.value
				end
			elseif mod.op == "add" then
				addSum += mod.value
			elseif mod.op == "mul" then
				mulProd *= math.max(0, mod.value)
			end
		end
	end

	if overrideVal ~= nil then
		result = overrideVal
	end
	result = (result + addSum) * mulProd
	if not isFinite(result) or result < 0 then
		return 0
	end
	return result
end

function ModifierPipeline.evaluateCashMultiplier(
	modifiers: { Modifier }?,
	equippedCards: { CardInstance }?,
	cardDefs: { [number]: CardDefinition }?,
	now: number?
): number
	local baseMult = ModifierPipeline.evaluateStat(1.0, "cash_mult", modifiers, now)
	local synergyMult = SynergyEvaluator.evaluate(equippedCards, cardDefs)
	local total = baseMult * synergyMult
	if not isFinite(total) or total < 0 then
		return 1.0
	end
	return total
end

function ModifierPipeline.evaluateMutationLuck(modifiers: { Modifier }?, now: number?): number
	return math.max(0, ModifierPipeline.evaluateStat(1.0, "mutation_luck", modifiers, now))
end

-- Dynamically builds modifier list from player Entitlements (all 10 V1.1 Game Passes + Friend count).
function ModifierPipeline.buildFromEntitlements(entitlements: Entitlements?): { Modifier }
	local mods: { Modifier } = {}
	if not entitlements then
		return mods
	end

	if entitlements.VIP then
		table.insert(mods, {
			id = "pass_vip_cash",
			stat = "cash_mult",
			op = "add",
			value = 0.50,
		})
	end

	local friendCount = math.clamp(math.floor(entitlements.friendCount or 0), 0, GameConfig.MAX_FRIENDS_FOR_BOOST)
	if friendCount > 0 then
		local perFriend = if entitlements.FriendBoost
			then GameConfig.FRIEND_BOOST_PASS_PER_FRIEND
			else GameConfig.FRIEND_BOOST_BASE_PER_FRIEND
		table.insert(mods, {
			id = "server_friend_boost",
			stat = "cash_mult",
			op = "add",
			value = friendCount * perFriend,
		})
	end

	if entitlements.DoubleMoney then
		table.insert(mods, {
			id = "pass_double_money",
			stat = "cash_mult",
			op = "mul",
			value = 2.0,
		})
	end

	if entitlements.SuperMutationLuck then
		table.insert(mods, {
			id = "pass_super_mutation_luck",
			stat = "mutation_luck",
			op = "add",
			value = 0.50,
		})
	end

	if entitlements.UltraMutationLuck then
		table.insert(mods, {
			id = "pass_ultra_mutation_luck",
			stat = "mutation_luck",
			op = "add",
			value = 1.25,
		})
	end

	if entitlements.GodlyMutationLuck then
		table.insert(mods, {
			id = "pass_godly_mutation_luck",
			stat = "mutation_luck",
			op = "add",
			value = 2.50,
		})
	end

	if entitlements.InventoryPlus500 then
		table.insert(mods, {
			id = "pass_inventory_plus_500",
			stat = "inventory_cap",
			op = "add",
			value = GameConfig.INVENTORY_PLUS_500_BONUS,
		})
	end

	return mods
end

return table.freeze(ModifierPipeline)
