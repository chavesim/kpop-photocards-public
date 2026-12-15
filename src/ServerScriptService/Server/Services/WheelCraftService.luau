--!strict
-- Server Lucky Spin Wheel & 5-to-1 Photocard Fusion/Craft Lab service for Kpop Cards.
-- Persists lastFreeSpinAt inside profile.reservedV2 so V1 saves remain 100% compatible,
-- enforces atomic card sacrifice (sparing locked, equipped, and highest-earning mutated cards),
-- and triggers dramatic PackOpened VFX for wheel pack wins and crafted photocards.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest") :: ModuleScript)
local EventsConfig = require(Shared:WaitForChild("Config"):WaitForChild("EventsConfig") :: ModuleScript)
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig") :: ModuleScript)
local RaritiesConfig = require(Shared:WaitForChild("Config"):WaitForChild("RaritiesConfig") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local EconomyRules = require(Shared:WaitForChild("Rules"):WaitForChild("EconomyRules") :: ModuleScript)
local InventoryRules = require(Shared:WaitForChild("Rules"):WaitForChild("InventoryRules") :: ModuleScript)
local ModifierPipeline = require(Shared:WaitForChild("Rules"):WaitForChild("ModifierPipeline") :: ModuleScript)
local RngRules = require(Shared:WaitForChild("Rules"):WaitForChild("RngRules") :: ModuleScript)
local TradeRules = require(Shared:WaitForChild("Rules"):WaitForChild("TradeRules") :: ModuleScript)
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types") :: ModuleScript)

export type CardInstance = Types.CardInstance
export type ProfileData = Types.ProfileData
export type RarityId = Types.RarityId
export type MutationId = Types.MutationId

export type WheelCraftServiceDeps = {
	profileService: any,
	entitlementService: any,
	economyService: any,
	inventoryService: any,
	netService: any,
	killSwitch: any?,
	analytics: any?,
}

export type WheelSpinPayload = {
	wedgeIndex: number,
	rewardLabel: string,
	rewardKind: EventsConfig.WheelRewardKind,
	vipDaysWon: number?,
	nextFreeSpinAt: number,
	cashAmount: number?,
	packId: string?,
	card: CardInstance?,
}

local STATE_WHEEL_RESULT: string = (Remotes.ServerStateTypes :: any).WheelResult or "WheelResult"

local _deps: WheelCraftServiceDeps? = nil

local WheelCraftService = {}

local function serverNow(): number
	return DateTime.now().UnixTimestamp
end

local function sendToast(player: Player, message: string, level: string?): ()
	local deps = _deps
	if deps and deps.netService then
		deps.netService.sendState(player, Remotes.ServerStateTypes.Toast, {
			message = message,
			level = level or "info",
		})
	end
end

local function getDisabledCardIds(): { [string]: boolean }?
	local deps = _deps
	if not deps or not deps.killSwitch or not deps.killSwitch.isCardDisabled then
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

local function ensureReservedV2(profile: ProfileData): { [string]: any }
	if type(profile.reservedV2) ~= "table" then
		profile.reservedV2 = {
			tradeHistoryVersion = 1,
			binderClaims = {},
		}
	end
	return profile.reservedV2 :: any
end

local function emitRarePullBanner(
	player: Player,
	packId: string,
	defId: number,
	rarityId: RarityId,
	mutationId: MutationId
): ()
	local deps = _deps
	if not deps or not deps.netService then
		return
	end
	local rarityDef = RaritiesConfig.get(rarityId)
	if rarityDef and rarityDef.announceGlobal then
		deps.netService.broadcastVfx(Remotes.VfxEventTypes.RarePullBanner, {
			playerName = player.DisplayName,
			userId = player.UserId,
			defId = defId,
			rarityId = rarityId,
			mutationId = mutationId,
			packId = packId,
		})
	end
end

local function shouldAutoSkip(deps: WheelCraftServiceDeps, player: Player, profile: ProfileData): boolean
	local entitlements = deps.entitlementService.getEntitlements(player)
	return entitlements ~= nil
		and entitlements.AutoSkip == true
		and profile.settings ~= nil
		and profile.settings.autoSkip == true
end

function WheelCraftService.init(deps: WheelCraftServiceDeps): ()
	_deps = deps
end

function WheelCraftService.getNextFreeSpinAt(player: Player): number
	local deps = _deps
	if not deps then
		return 0
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile or type(profile.reservedV2) ~= "table" then
		return 0
	end
	local lastFree = (profile.reservedV2 :: any).lastFreeSpinAt
	if type(lastFree) ~= "number" or lastFree <= 0 then
		return 0
	end
	return lastFree + EventsConfig.WHEEL_FREE_COOLDOWN_SEC
end

local function grantVipBonus(
	deps: WheelCraftServiceDeps,
	player: Player,
	profile: ProfileData,
	usingFreeSpin: boolean,
	now: number
): number?
	if not EventsConfig.rollWheelVipBonus(usingFreeSpin) then
		return nil
	end
	local expiresAt = deps.entitlementService.grantTimedVip(player, profile, now)
	task.spawn(deps.profileService.saveImmediate, player)
	sendToast(player, string.format("Bônus da Roleta: +%d dias de VIP!", GameConfig.VIP_DURATION_DAYS), "success")
	if deps.analytics and deps.analytics.logCustom then
		deps.analytics.logCustom(player, "WheelVipBonusGranted", { expiresAt = expiresAt })
	end
	return GameConfig.VIP_DURATION_DAYS
end

function WheelCraftService.spinWheel(player: Player, useCash: boolean?): (boolean, any)
	local deps = _deps
	if not deps then
		return false, "service_not_initialized"
	end

	if deps.killSwitch and deps.killSwitch.isMaintenanceMode and deps.killSwitch.isMaintenanceMode() then
		sendToast(player, "Server is in maintenance mode. Lucky Wheel is paused.", "warning")
		return false, "maintenance_mode"
	end

	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return false, "profile_not_loaded"
	end

	local now = serverNow()
	local reserved = ensureReservedV2(profile)
	local prevLastFree = reserved.lastFreeSpinAt
	local nextFreeAt = WheelCraftService.getNextFreeSpinAt(player)
	local usingFreeSpin = now >= nextFreeAt

	if not usingFreeSpin then
		if useCash ~= true then
			local remaining = math.max(1, math.ceil(nextFreeAt - now))
			sendToast(
				player,
				string.format("Free spin ready in %ds! Or spin now for $%d.", remaining, EventsConfig.WHEEL_CASH_COST),
				"warning"
			)
			return false, "free_spin_on_cooldown"
		end
		if not EconomyRules.canAfford(profile.cash, EventsConfig.WHEEL_CASH_COST) then
			sendToast(player, string.format("Need $%d Cash to spin the Lucky Wheel!", EventsConfig.WHEEL_CASH_COST), "warning")
			return false, "insufficient_cash"
		end
	end

	local modifiers = deps.entitlementService.getModifiers(player, now)
	if not InventoryRules.hasCapacity(profile, modifiers, 1, now) then
		sendToast(player, "Inventory is full! Sell duplicates or upgrade capacity before spinning.", "warning")
		return false, "inventory_full"
	end

	local wedgeIndex, wedge = EventsConfig.rollWheelWedge()
	local packRoll: Types.RollResult? = nil
	local mutationLuck = ModifierPipeline.evaluateMutationLuck(modifiers, now)

	if wedge.kind == "pack" then
		local packId = wedge.pack :: string
		local disabledIds = getDisabledCardIds()
		packRoll = RngRules.rollPack(packId, mutationLuck, nil, disabledIds)
		if not packRoll then
			sendToast(player, "No active cards available for this wheel pack right now.", "error")
			return false, "no_available_cards"
		end
	end

	-- Commit cost atomically before granting reward.
	if usingFreeSpin then
		reserved.lastFreeSpinAt = now
	else
		if not deps.economyService.spendCash(player, EventsConfig.WHEEL_CASH_COST, "WheelSpin") then
			return false, "spend_failed"
		end
	end

	local newNextFreeAt = WheelCraftService.getNextFreeSpinAt(player)

	if wedge.kind == "cash" then
		local amount = wedge.cash or 0
		if amount > 0 then
			deps.economyService.addCash(player, amount, "WheelReward")
		end
		local resultPayload: WheelSpinPayload = {
			wedgeIndex = wedgeIndex,
			rewardLabel = wedge.label,
			rewardKind = "cash",
			vipDaysWon = grantVipBonus(deps, player, profile, usingFreeSpin, now),
			cashAmount = amount,
			nextFreeSpinAt = newNextFreeAt,
		}
		deps.netService.sendState(player, STATE_WHEEL_RESULT, resultPayload)
		sendToast(player, string.format("Lucky Wheel: Won %s!", wedge.label), "success")
		if deps.analytics and deps.analytics.logCustom then
			deps.analytics.logCustom(player, "WheelSpin", {
				wedgeIndex = wedgeIndex,
				rewardLabel = wedge.label,
				rewardKind = "cash",
				usedFreeSpin = usingFreeSpin,
			})
		end
		return true, resultPayload
	end

	-- Pack reward wedge
	local roll = packRoll :: Types.RollResult
	local packId = wedge.pack :: string
	local isNew = profile.indexUnlocked[tostring(roll.defId)] ~= true
	local card, addErr = deps.inventoryService.addCard(player, roll.defId, roll.mutationId, "free_pack", false)
	if not card then
		if usingFreeSpin then
			reserved.lastFreeSpinAt = prevLastFree
		else
			deps.economyService.addCash(player, EventsConfig.WHEEL_CASH_COST, "WheelSpinRefund")
		end
		return false, addErr or "add_card_failed"
	end

	profile.totalPacksOpened += 1

	local resultPayload: WheelSpinPayload = {
		wedgeIndex = wedgeIndex,
		rewardLabel = wedge.label,
		rewardKind = "pack",
		vipDaysWon = grantVipBonus(deps, player, profile, usingFreeSpin, now),
		packId = packId,
		card = card,
		nextFreeSpinAt = newNextFreeAt,
	}
	deps.netService.sendState(player, STATE_WHEEL_RESULT, resultPayload)
	deps.netService.sendVfx(player, Remotes.VfxEventTypes.PackOpened, {
		packId = packId,
		card = card,
		isNew = isNew,
		skipAnim = shouldAutoSkip(deps, player, profile),
	})
	emitRarePullBanner(player, packId, roll.defId, roll.rarityId, roll.mutationId)

	if deps.analytics and deps.analytics.logCustom then
		deps.analytics.logCustom(player, "WheelSpin", {
			wedgeIndex = wedgeIndex,
			rewardLabel = wedge.label,
			rewardKind = "pack",
			packId = packId,
			defId = roll.defId,
			rarity = roll.rarityId,
			mutation = roll.mutationId,
			usedFreeSpin = usingFreeSpin,
		})
	end

	return true, resultPayload
end

function WheelCraftService.craftCards(player: Player, sourceRarity: RarityId): (boolean, any)
	local deps = _deps
	if not deps then
		return false, "service_not_initialized"
	end

	if deps.killSwitch and deps.killSwitch.isMaintenanceMode and deps.killSwitch.isMaintenanceMode() then
		sendToast(player, "Server is in maintenance mode. Craft Lab is paused.", "warning")
		return false, "maintenance_mode"
	end

	local targetRarity = EventsConfig.getCraftTarget(sourceRarity)
	if not targetRarity then
		sendToast(player, "That rarity cannot be fused any higher!", "warning")
		return false, "invalid_craft_rarity"
	end

	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return false, "profile_not_loaded"
	end

	local equippedSet: { [string]: boolean } = {}
	for _, uid in profile.equippedSlots do
		equippedSet[uid] = true
	end

	type CraftCandidate = {
		uid: string,
		rate: number,
		obtainedAt: number,
	}
	local candidates: { CraftCandidate } = {}
	for uid, card in profile.cards do
		if TradeRules.canCraft(card) and not equippedSet[uid] then
			local def = AssetManifest.getCard(card.defId)
			if def and def.rarity == sourceRarity then
				table.insert(candidates, {
					uid = uid,
					rate = EconomyRules.cardCashPerSec(card, def),
					obtainedAt = card.obtainedAt,
				})
			end
		end
	end

	local requiredCount = EventsConfig.CRAFT_COST_COUNT
	if #candidates < requiredCount then
		sendToast(
			player,
			string.format("Need %d unlocked, unequipped %s cards to fuse (have %d).", requiredCount, sourceRarity, #candidates),
			"warning"
		)
		return false, "insufficient_craft_cards"
	end

	-- Pre-roll target active card BEFORE mutating inventory so failure never consumes cards.
	local disabledIds = getDisabledCardIds()
	local targetPool = AssetManifest.getActiveByRarity(targetRarity, disabledIds)
	if #targetPool == 0 then
		sendToast(player, string.format("No active %s cards available to craft right now.", targetRarity), "error")
		return false, "no_target_cards_available"
	end

	-- Prefer lowest cashPerSec first so mutated / strongest photocards are spared!
	table.sort(candidates, function(a, b)
		if a.rate ~= b.rate then
			return a.rate < b.rate
		end
		if a.obtainedAt ~= b.obtainedAt then
			return a.obtainedAt < b.obtainedAt
		end
		return a.uid < b.uid
	end)

	local consumedUids: { string } = {}
	local backupCards: { [string]: CardInstance } = {}
	for i = 1, requiredCount do
		local uid = candidates[i].uid
		table.insert(consumedUids, uid)
		backupCards[uid] = profile.cards[uid]
	end

	local now = serverNow()
	local modifiers = deps.entitlementService.getModifiers(player, now)
	local mutationLuck = ModifierPipeline.evaluateMutationLuck(modifiers, now)
	local chosenDef = targetPool[math.random(1, #targetPool)]
	local chosenMutation = EventsConfig.rollCraftMutation(mutationLuck)

	-- Atomically remove all 5 sacrificed cards and notify client.
	for _, uid in consumedUids do
		profile.cards[uid] = nil
	end
	deps.netService.sendState(player, Remotes.ServerStateTypes.CardRemoved, {
		uids = consumedUids,
		crafted = true,
	})

	local isNew = profile.indexUnlocked[tostring(chosenDef.defId)] ~= true
	-- Net inventory count decreases by 4 (5 removed, 1 added), so bypassCap avoids edge-case cap locks.
	local newCard, addErr = deps.inventoryService.addCard(player, chosenDef.defId, chosenMutation, "free_pack", true)
	if not newCard then
		-- Roll back sacrificed cards if grant failed unexpectedly.
		for uid, card in backupCards do
			profile.cards[uid] = card
			deps.netService.sendState(player, Remotes.ServerStateTypes.CardAdded, { card = card, newlyUnlocked = false, defId = card.defId })
		end
		return false, addErr or "craft_grant_failed"
	end

	deps.netService.sendVfx(player, Remotes.VfxEventTypes.PackOpened, {
		packId = "Craft",
		card = newCard,
		isNew = isNew,
		skipAnim = shouldAutoSkip(deps, player, profile),
	})
	emitRarePullBanner(player, "Craft", chosenDef.defId, targetRarity, chosenMutation)

	sendToast(player, string.format("Fusion Complete! Crafted %s %s!", targetRarity, chosenDef.title), "success")

	if deps.analytics and deps.analytics.logCustom then
		deps.analytics.logCustom(player, "CraftCards", {
			sourceRarity = sourceRarity,
			targetRarity = targetRarity,
			defId = chosenDef.defId,
			mutation = chosenMutation,
			mutationLuck = mutationLuck,
		})
	end

	return true, newCard
end

return WheelCraftService
