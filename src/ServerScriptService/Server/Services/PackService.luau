--!strict
-- Server pack rewards and legacy receipt fulfillment for Kpop Cards.
-- Enforces Kill-Switches, collection progress, inventory capacity, exact RNG via RngRules,
-- onboarding/RNG analytics, and lightweight VfxEvent broadcasts.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest") :: ModuleScript)
local MutationsConfig = require(Shared:WaitForChild("Config"):WaitForChild("MutationsConfig") :: ModuleScript)
local PacksConfig = require(Shared:WaitForChild("Config"):WaitForChild("PacksConfig") :: ModuleScript)
local RaritiesConfig = require(Shared:WaitForChild("Config"):WaitForChild("RaritiesConfig") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local PackRewards = require(Shared:WaitForChild("Rules"):WaitForChild("PackRewards") :: ModuleScript)
local InventoryRules = require(Shared:WaitForChild("Rules"):WaitForChild("InventoryRules") :: ModuleScript)
local ModifierPipeline = require(Shared:WaitForChild("Rules"):WaitForChild("ModifierPipeline") :: ModuleScript)
local RngRules = require(Shared:WaitForChild("Rules"):WaitForChild("RngRules") :: ModuleScript)
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types") :: ModuleScript)

export type CardInstance = Types.CardInstance
export type ProfileData = Types.ProfileData
export type RollResult = Types.RollResult

export type PackServiceDeps = {
	profileService: any,
	entitlementService: any,
	inventoryService: any,
	killSwitch: any,
	netService: any,
	analytics: any,
	progressionService: any?,
	liveEventsService: any?,
}

local _deps: PackServiceDeps? = nil

local PackService = {}

local function serverNow(): number
	return DateTime.now().UnixTimestamp
end

local function sendToast(player: Player, message: string, level: string?): ()
	local deps = _deps
	if deps then
		deps.netService.sendState(player, Remotes.ServerStateTypes.Toast, {
			message = message,
			level = level or "info",
		})
	end
end

local function getDisabledCardIds(): { [string]: boolean }?
	local deps = _deps
	if not deps or not deps.killSwitch then
		return nil
	end
	local disabled: { [string]: boolean } = {}
	local hasAny = false
	for _, cardDef in AssetManifest.getAll() do
		if deps.killSwitch.isCardDisabled(cardDef.defId) then
			disabled[tostring(cardDef.defId)] = true
			hasAny = true
		end
	end
	return if hasAny then disabled else nil
end

local function applyPityFloor(roll: RollResult, pityFloor: Types.RarityId, disabledIds: { [string]: boolean }?): (RollResult, boolean)
	local currentDef = RaritiesConfig.get(roll.rarityId)
	local floorDef = RaritiesConfig.get(pityFloor)
	if not floorDef then
		return roll, false
	end
	if currentDef and currentDef.sortOrder >= floorDef.sortOrder then
		return roll, false
	end
	local pool = AssetManifest.getActiveByRarity(pityFloor, disabledIds)
	if #pool == 0 then
		return roll, false
	end
	local chosen = pool[math.random(1, #pool)]
	return {
		defId = chosen.defId,
		rarityId = pityFloor,
		mutationId = roll.mutationId,
		packId = roll.packId,
	}, true
end

local function emitRarePullIfNeeded(player: Player, packId: string, roll: RollResult): ()
	local deps = _deps
	if not deps then
		return
	end
	local rarityDef = RaritiesConfig.get(roll.rarityId)
	local isRareMut = MutationsConfig.isRare(roll.mutationId)
	if (rarityDef and rarityDef.announceGlobal) or isRareMut then
		deps.netService.broadcastVfx(Remotes.VfxEventTypes.RarePullBanner, {
			playerName = player.DisplayName,
			userId = player.UserId,
			defId = roll.defId,
			rarityId = roll.rarityId,
			mutationId = roll.mutationId,
			packId = packId,
		})
	end
end

function PackService.init(deps: PackServiceDeps): ()
	_deps = deps
end

function PackService.openEarnedPack(player: Player, packId: string, skipAnim: boolean?): (boolean, CardInstance | string)
	local deps = _deps
	if not deps then
		return false, "service_not_initialized"
	end

	if deps.killSwitch.isMaintenanceMode() then
		sendToast(player, "Server is in maintenance mode. Pack opening is paused.", "warning")
		return false, "maintenance_mode"
	end
	if deps.killSwitch.isPackOpeningFrozen() then
		sendToast(player, "Pack opening is temporarily paused.", "warning")
		return false, "pack_opening_frozen"
	end

	local pack = PacksConfig.get(packId)
	if not pack then
		return false, "invalid_pack"
	end

	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return false, "profile_not_loaded"
	end

	local now = serverNow()
	local entitlements = deps.entitlementService.getEntitlements(player)
	local modifiers = deps.entitlementService.getModifiers(player, now)

	if not InventoryRules.hasCapacity(profile, modifiers, 1, now) then
		sendToast(player, "Inventory is full! Sell duplicates or upgrade capacity.", "warning")
		return false, "inventory_full"
	end

	local claimKind = PackRewards.getClaimKind(profile, pack, now)
	if not claimKind then
		local remaining = PackRewards.getRemaining(profile, pack)
		sendToast(player, string.format("Faltam %d coletas no palco para este pacote.", remaining), "warning")
		return false, "pack_not_earned"
	end

	local disabledIds = getDisabledCardIds()
	local eventModifiers = if deps.liveEventsService then deps.liveEventsService.getActiveModifiers(now) else {}
	local mutationLuck = ModifierPipeline.evaluateMutationLuck(eventModifiers, now)
	local featuredMut: Types.MutationId? = nil
	local featuredBoost = 1.0
	if deps.liveEventsService and deps.liveEventsService.getFeaturedMutation then
		featuredMut, featuredBoost = deps.liveEventsService.getFeaturedMutation(now)
	end
	local roll = RngRules.rollPack(packId, mutationLuck, nil, disabledIds, featuredMut, featuredBoost)
	if not roll then
		sendToast(player, "No active cards available in this pack right now.", "error")
		return false, "no_available_cards"
	end

	local finalRoll: RollResult = roll
	if deps.progressionService and deps.progressionService.incrementPityAndCheck then
		local pityFloor = deps.progressionService.incrementPityAndCheck(player)
		if pityFloor ~= nil then
			local upgradedRoll, didUpgrade = applyPityFloor(finalRoll, pityFloor, disabledIds)
			finalRoll = upgradedRoll
			if didUpgrade then
				sendToast(player, string.format("★ PITY TRIGGERED! Guaranteed %s pull! ★", pityFloor), "success")
			end
		end
	end

	local isNew = profile.indexUnlocked[tostring(finalRoll.defId)] ~= true
	local card, addErr = deps.inventoryService.addCard(player, finalRoll.defId, finalRoll.mutationId, "earned_pack", false)
	if not card then
		return false, addErr or "add_card_failed"
	end

	PackRewards.recordClaim(profile, pack, claimKind, now)
	profile.totalPacksOpened += 1
	deps.netService.sendState(player, Remotes.ServerStateTypes.PackProgressUpdated, {
		packProgress = PackRewards.getSnapshot(profile),
		totalPacksOpened = profile.totalPacksOpened,
	})
	if profile.totalPacksOpened == 1 then
		deps.analytics.logOnboardingStep(player, 2, "FirstPackOpened")
	end

	if deps.progressionService and deps.progressionService.onPackOpened then
		deps.progressionService.onPackOpened(player, finalRoll.rarityId)
	end

	deps.analytics.logCustom(player, "RngRollSummary", {
		packId = packId,
		defId = finalRoll.defId,
		rarity = finalRoll.rarityId,
		mutation = finalRoll.mutationId,
		mutationLuck = mutationLuck,
		origin = "earned_pack",
	})

	local canSkip = entitlements ~= nil and entitlements.AutoSkip == true
	local effectiveSkip = canSkip and (skipAnim == true or (profile.settings ~= nil and profile.settings.autoSkip))

	local firstPack = profile.totalPacksOpened == 1
	local reveal = {
		packId = packId,
		card = card,
		isNew = isNew,
		skipAnim = effectiveSkip,
		firstPack = firstPack,
	}
	if firstPack then
		deps.netService.sendState(player, Remotes.ServerStateTypes.FirstPackOpened, reveal)
	else
		deps.netService.sendVfx(player, Remotes.VfxEventTypes.PackOpened, reveal)
	end
	emitRarePullIfNeeded(player, packId, finalRoll)

	return true, card
end

-- Invoked exclusively by MonetizationService inside its receipt flow.
function PackService.grantRobuxPack(player: Player, packId: string, count: number): boolean
	local deps = _deps
	if not deps then
		return false
	end
	local pack = PacksConfig.get(packId)
	if not pack then
		return false
	end
	if type(count) ~= "number" or count < 1 or count > 20 or count ~= math.floor(count) then
		return false
	end

	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return false
	end

	local now = serverNow()
	local entitlements = deps.entitlementService.getEntitlements(player)
	local modifiers = deps.entitlementService.getModifiers(player, now)
	local mutationLuck = ModifierPipeline.evaluateMutationLuck(modifiers, now)
	local disabledIds = getDisabledCardIds()
	local featuredMut: Types.MutationId? = nil
	local featuredBoost = 1.0
	if deps.liveEventsService and deps.liveEventsService.getFeaturedMutation then
		featuredMut, featuredBoost = deps.liveEventsService.getFeaturedMutation(now)
	end

	-- Pre-roll all cards before mutating state so grants remain atomic.
	local rolls: { RollResult } = {}
	for _ = 1, count do
		local roll = RngRules.rollPack(packId, mutationLuck, nil, disabledIds, featuredMut, featuredBoost)
		if not roll then
			return false
		end
		table.insert(rolls, roll)
	end

	local grantedCards: { CardInstance } = {}
	local isNewByUid: { [string]: boolean } = {}
	for _, roll in rolls do
		local isNew = profile.indexUnlocked[tostring(roll.defId)] ~= true
		local card = deps.inventoryService.addCard(player, roll.defId, roll.mutationId, "robux_pack", true)
		if not card then
			return false
		end
		isNewByUid[card.uid] = isNew
		table.insert(grantedCards, card)
		deps.analytics.logCustom(player, "RngRollSummary", {
			packId = packId,
			defId = roll.defId,
			rarity = roll.rarityId,
			mutation = roll.mutationId,
			mutationLuck = mutationLuck,
			origin = "robux_pack",
		})
		emitRarePullIfNeeded(player, packId, roll)
	end

	profile.totalPacksOpened += #grantedCards
	if deps.progressionService and deps.progressionService.onPackOpened then
		local bestRarity: Types.RarityId? = nil
		local bestOrder = -1
		for _, roll in rolls do
			local rDef = RaritiesConfig.get(roll.rarityId)
			local ord = if rDef then rDef.sortOrder else 0
			if ord > bestOrder then
				bestOrder = ord
				bestRarity = roll.rarityId
			end
		end
		deps.progressionService.onPackOpened(player, bestRarity)
	end
	local canSkip = entitlements ~= nil and entitlements.AutoSkip == true
	local effectiveSkip = canSkip and profile.settings ~= nil and profile.settings.autoSkip

	deps.netService.sendVfx(player, Remotes.VfxEventTypes.PackOpened, {
		packId = packId,
		card = grantedCards[1],
		cards = grantedCards,
		isNew = isNewByUid[grantedCards[1].uid] == true,
		isNewByUid = isNewByUid,
		skipAnim = effectiveSkip,
	})
	return true
end

return PackService
