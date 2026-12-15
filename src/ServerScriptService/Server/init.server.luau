--!strict
-- Server boot orchestrator for Kpop Cards.
-- Boots all services in exact ARCHITECTURE.md order, wires ClientIntent handlers &
-- GetSnapshot hydration, and manages PlayerAdded, PlayerRemoving, and BindToClose.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local InventoryRules = require(Shared:WaitForChild("Rules"):WaitForChild("InventoryRules") :: ModuleScript)
local PackRewards = require(Shared:WaitForChild("Rules"):WaitForChild("PackRewards") :: ModuleScript)
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types") :: ModuleScript)

local Services = script:WaitForChild("Services") :: Folder
local PlotContractValidator = require(Services:WaitForChild("PlotContractValidator") :: ModuleScript) :: any
local AnalyticsTracker = require(Services:WaitForChild("AnalyticsTracker") :: ModuleScript) :: any
local KillSwitchService = require(Services:WaitForChild("KillSwitchService") :: ModuleScript) :: any
local NetService = require(Services:WaitForChild("NetService") :: ModuleScript) :: any
local ProfileService = require(Services:WaitForChild("ProfileService") :: ModuleScript) :: any
local PolicyGateService = require(Services:WaitForChild("PolicyGateService") :: ModuleScript) :: any
local EntitlementService = require(Services:WaitForChild("EntitlementService") :: ModuleScript) :: any
local PlotService = require(Services:WaitForChild("PlotService") :: ModuleScript) :: any
local EconomyService = require(Services:WaitForChild("EconomyService") :: ModuleScript) :: any
local InventoryService = require(Services:WaitForChild("InventoryService") :: ModuleScript) :: any
local TradeService = require(Services:WaitForChild("TradeService") :: ModuleScript)
local OwnerExclusiveService = require(Services:WaitForChild("OwnerExclusiveService") :: ModuleScript) :: any
local PackService = require(Services:WaitForChild("PackService") :: ModuleScript) :: any
local AutoPlayService = require(Services:WaitForChild("AutoPlayService") :: ModuleScript) :: any
local MonetizationService = require(Services:WaitForChild("MonetizationService") :: ModuleScript) :: any
local DirectorService = require(Services:WaitForChild("DirectorService") :: ModuleScript) :: any
local LeaderstatsService = require(Services:WaitForChild("LeaderstatsService") :: ModuleScript) :: any
local WorldBuilderService = require(Services:WaitForChild("WorldBuilderService") :: ModuleScript) :: any
local ProgressionService = require(Services:WaitForChild("ProgressionService") :: ModuleScript) :: any
local LiveEventsService = require(Services:WaitForChild("LiveEventsService") :: ModuleScript) :: any
local WheelCraftService = require(Services:WaitForChild("WheelCraftService") :: ModuleScript) :: any

type ClientSnapshot = Types.ClientSnapshot
type ProfileData = Types.ProfileData

local _readyPlayers: { [Player]: boolean } = {}
local _cleaningPlayers: { [Player]: boolean } = {}

-- 1) Validate PlotTemplate contract on boot (fail-loud + surface in Director Triage)
local plotValidationErrors: { string } = {}
local plotTemplate = ServerStorage:FindFirstChild("PlotTemplate")
if plotTemplate then
	local ok, errs = PlotContractValidator.validate(plotTemplate)
	if not ok then
		plotValidationErrors = errs
		warn("[Server] PlotTemplate validation FAILED:\n - " .. table.concat(errs, "\n - "))
	end
else
	table.insert(plotValidationErrors, "ServerStorage.PlotTemplate missing at boot")
	warn("[Server] ServerStorage.PlotTemplate missing at boot!")
end

-- 2-14) Strict boot order per ARCHITECTURE.md
WorldBuilderService.init()
AnalyticsTracker.init()
KillSwitchService.init({
	onUpdate = function(state: Types.KillSwitchState)
		NetService.broadcastState(Remotes.ServerStateTypes.KillSwitchUpdated, state)
	end,
})
NetService.init({ analytics = AnalyticsTracker })
ProfileService.init({ analytics = AnalyticsTracker })
PolicyGateService.init()
EntitlementService.init({
	onChanged = function(player: Player, entitlements: Types.Entitlements)
		if player.Parent ~= Players or not ProfileService.isLoaded(player) then
			return
		end
		local now = DateTime.now().UnixTimestamp
		local invCap = InventoryRules.getCapacity(EntitlementService.getModifiers(player, now), now)
		NetService.sendState(player, Remotes.ServerStateTypes.EntitlementsUpdated, { entitlements = entitlements, inventoryCap = invCap })
		EconomyService.recomputeRate(player)
	end,
})
PlotService.init({
	profileService = ProfileService,
	economyService = EconomyService,
	netService = NetService,
	validator = PlotContractValidator,
})
EconomyService.init({
	profileService = ProfileService,
	entitlementService = EntitlementService,
	killSwitch = KillSwitchService,
	netService = NetService,
	analytics = AnalyticsTracker,
	leaderstats = LeaderstatsService,
})
InventoryService.init({
	profileService = ProfileService,
	entitlementService = EntitlementService,
	economyService = EconomyService,
	netService = NetService,
	plotService = PlotService,
	leaderstats = LeaderstatsService,
	onCardMutated = TradeService.onCardMutated,
})
OwnerExclusiveService.init({
	profileService = ProfileService,
	netService = NetService,
	plotService = PlotService,
	economyService = EconomyService,
	analytics = AnalyticsTracker,
})
PackService.init({
	profileService = ProfileService,
	entitlementService = EntitlementService,
	inventoryService = InventoryService,
	killSwitch = KillSwitchService,
	netService = NetService,
	analytics = AnalyticsTracker,
	progressionService = ProgressionService,
	liveEventsService = LiveEventsService,
})
ProgressionService.init({
	profileService = ProfileService,
	economyService = EconomyService,
	inventoryService = InventoryService,
	entitlementService = EntitlementService,
	netService = NetService,
	plotService = PlotService,
	packService = PackService,
	analytics = AnalyticsTracker,
	killSwitch = KillSwitchService,
	leaderstats = LeaderstatsService,
})
LiveEventsService.init({
	netService = NetService,
	economyService = EconomyService,
	profileService = ProfileService,
})
WheelCraftService.init({
	profileService = ProfileService,
	entitlementService = EntitlementService,
	economyService = EconomyService,
	inventoryService = InventoryService,
	netService = NetService,
	killSwitch = KillSwitchService,
	analytics = AnalyticsTracker,
})
EntitlementService.registerModifierProvider(function(player: Player, _now: number?)
	return ProgressionService.getRebirthModifiers(player)
end)
EntitlementService.registerModifierProvider(function(_player: Player, now: number?)
	return LiveEventsService.getActiveModifiers(now)
end)
AutoPlayService.init({
	profileService = ProfileService,
	entitlementService = EntitlementService,
	economyService = EconomyService,
	inventoryService = InventoryService,
	netService = NetService,
	onTradeOptInChanged = TradeService.onOptInChanged,
})
MonetizationService.init({
	profileService = ProfileService,
	policyGate = PolicyGateService,
	entitlementService = EntitlementService,
	killSwitch = KillSwitchService,
	analytics = AnalyticsTracker,
	onGrantRobuxPack = PackService.grantRobuxPack,
})
DirectorService.init({
	profileService = ProfileService,
	entitlementService = EntitlementService,
	economyService = EconomyService,
	inventoryService = InventoryService,
	killSwitch = KillSwitchService,
	policyGate = PolicyGateService,
	analytics = AnalyticsTracker,
	netService = NetService,
	ownerExclusive = OwnerExclusiveService,
	plotValidationErrors = plotValidationErrors,
})

PlotService.setSlotActionHandler(function(player: Player, slotIndex: number)
	local profile: ProfileData? = ProfileService.getProfile(player)
	if not profile then
		return
	end
	if profile.equippedSlots[tostring(slotIndex)] then
		InventoryService.unequipSlot(player, slotIndex)
	else
		InventoryService.equipBest(player)
	end
end)

local function buildSnapshot(player: Player): ClientSnapshot?
	local profile: ProfileData? = ProfileService.getProfile(player)
	local sync = EconomyService.getSyncState(player)
	if not profile or not sync then
		return nil
	end
	local now = DateTime.now().UnixTimestamp
	return {
		userId = player.UserId,
		isOwner = GameConfig.isOwner(player.UserId, RunService:IsStudio(), game.CreatorId),
		plotIndex = PlotService.getPlotIndex(player),
		economy = sync,
		cards = profile.cards,
		equippedSlots = profile.equippedSlots,
		indexUnlocked = profile.indexUnlocked,
		inventoryCap = InventoryRules.getCapacity(EntitlementService.getModifiers(player, now), now),
		settings = profile.settings,
		entitlements = EntitlementService.getEntitlements(player),
		policy = PolicyGateService.getPolicy(player),
		killSwitches = KillSwitchService.getState(),
		totalPacksOpened = profile.totalPacksOpened,
		packProgress = PackRewards.getSnapshot(profile),
		progression = ProgressionService.getProgressionSnapshot(player),
		liveEvent = LiveEventsService.getState(),
		nextFreeSpinAt = WheelCraftService.getNextFreeSpinAt(player),
	}
end

local function toastIfFailed(player: Player, ok: boolean, reason: string?): ()
	if not ok and reason then
		NetService.sendState(player, Remotes.ServerStateTypes.Toast, { message = "Unavailable: " .. tostring(reason), level = "warning" })
	end
end

-- Register all ClientIntent handlers
local I = Remotes.IntentTypes
local intentHandlers: { [string]: (Player, { [string]: any }) -> () } = {
	[I.Trade] = TradeService.handle,
	[I.OpenPack] = function(p, d) PackService.openEarnedPack(p, d.packId, d.skipAnim) end,
	[I.EquipCard] = function(p, d) InventoryService.equipCard(p, d.cardUid, d.slotIndex) end,
	[I.UnequipSlot] = function(p, d) InventoryService.unequipSlot(p, d.slotIndex) end,
	[I.EquipBest] = function(p) InventoryService.equipBest(p) end,
	[I.SellCard] = function(p, d) InventoryService.sellCard(p, d.cardUid) end,
	[I.SellDuplicates] = function(p, d) InventoryService.sellDuplicates(p, d.maxRarity) end,
	[I.ToggleLock] = function(p, d) InventoryService.toggleLock(p, d.cardUid) end,
	[I.CollectCash] = function(p)
		EconomyService.collectCash(p)
		ProgressionService.pushProgression(p)
	end,
	[I.UpdateSetting] = function(p, d) AutoPlayService.updateSetting(p, d.key, d.value) end,
	[I.PromptRobuxPack] = function(p, d) toastIfFailed(p, MonetizationService.promptDevProduct(p, d.devProductKey)) end,
	[I.PromptGamePass] = function(p, d) toastIfFailed(p, MonetizationService.promptGamePass(p, d.passKey)) end,
	[I.ReportBrokenAsset] = function(p, d)
		if DirectorService.reportBrokenAsset then
			DirectorService.reportBrokenAsset(p, d.defId, d.assetId)
		else
			AnalyticsTracker.logCustom(p, "AssetBroken", { defId = d.defId, assetId = tostring(d.assetId or "") })
		end
	end,
	[I.DirectorCommand] = function(p, d) DirectorService.handleCommand(p, d.command, d.args) end,
	[I.ClaimDaily] = function(p) ProgressionService.claimDaily(p) end,
	[I.ClaimQuest] = function(p, d) ProgressionService.claimQuest(p, d.questId) end,
	[I.ClaimBinderMilestone] = function(p, d) ProgressionService.claimBinderMilestone(p, d.milestoneId) end,
	[I.RedeemCode] = function(p, d) ProgressionService.redeemCode(p, d.code) end,
	[I.PerformRebirth] = function(p) ProgressionService.performRebirth(p) end,
	[I.SpinWheel] = function(p, d)
		local ok = WheelCraftService.spinWheel(p, d.useCash)
		if ok then
			ProgressionService.pushProgression(p)
		end
	end,
	[I.CraftCards] = function(p, d)
		local ok = WheelCraftService.craftCards(p, d.sourceRarity)
		if ok then
			ProgressionService.pushProgression(p)
		end
	end,
}
for intentType, handler in intentHandlers do
	NetService.registerIntentHandler(intentType, handler)
end

NetService.setSnapshotProvider(function(player: Player): ClientSnapshot?
	local deadline = os.clock() + 10
	while not _readyPlayers[player] and player.Parent == Players and os.clock() < deadline do
		task.wait(0.1)
	end
	if player.Parent ~= Players or not _readyPlayers[player] then
		return nil
	end
	return buildSnapshot(player)
end)

local function onPlayerAdded(player: Player): ()
	local profile = ProfileService.loadPlayer(player)
	if not profile or player.Parent ~= Players then
		return
	end

	if not TradeService.recover(player, profile) then
		if player.Parent == Players then
			player:Kick("Não foi possível recuperar sua troca. Entre novamente em instantes.")
		end
		return
	end

	-- Reconcile sole transactional ownership of the owner-exclusive Angelical card (private projection).
	OwnerExclusiveService.reconcilePlayer(player, profile, false)

	-- Query PolicyService asynchronously while staying strictly fail-closed until it resolves.
	task.spawn(function()
		local policy = PolicyGateService.loadPlayer(player)
		if player.Parent == Players then
			NetService.sendState(player, Remotes.ServerStateTypes.PolicyUpdated, policy)
		end
	end)

	EntitlementService.loadPlayer(player, profile.reservedV2.grantedVipUntil)
	if player.Parent ~= Players then
		return
	end
	EntitlementService.refreshAllFriendCounts()

	LeaderstatsService.attach(player)
	PlotService.assignPlot(player)
	InventoryService.onPlayerLoaded(player)
	ProgressionService.onPlayerLoaded(player)
	EconomyService.onPlayerLoaded(player)
	PlotService.syncPlotSlots(player)
	PlotService.teleportToPlot(player)

	_readyPlayers[player] = true
	TradeService.setReady(player)
	AnalyticsTracker.logOnboardingStep(player, 1, "JoinedAndPlotReady")
	local snapshot = buildSnapshot(player)
	if snapshot then
		NetService.sendState(player, Remotes.ServerStateTypes.Snapshot, snapshot)
	end
end

local function onPlayerRemoving(player: Player): ()
	if _cleaningPlayers[player] then
		return
	end
	_cleaningPlayers[player] = true
	_readyPlayers[player] = nil
	TradeService.cleanupPlayer(player)
	AutoPlayService.cleanupPlayer(player)
	ProgressionService.cleanupPlayer(player)
	EconomyService.cleanupPlayer(player)
	InventoryService.cleanupPlayer(player)
	PlotService.releasePlot(player)
	LeaderstatsService.cleanupPlayer(player)
	PolicyGateService.cleanupPlayer(player)
	EntitlementService.cleanupPlayer(player)
	NetService.cleanupPlayer(player)
	AnalyticsTracker.cleanupPlayer(player)
	ProfileService.releasePlayer(player)
	EntitlementService.refreshAllFriendCounts()
	_cleaningPlayers[player] = nil
end

AutoPlayService.start()
LiveEventsService.start()
print("[KpopCards Server] Boot complete — remotes and services ready.")
Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)
for _, player in Players:GetPlayers() do
	task.spawn(onPlayerAdded, player)
end

game:BindToClose(function()
	AutoPlayService.stop()
	LiveEventsService.stop()
	KillSwitchService.shutdown()
	for _, player in Players:GetPlayers() do
		pcall(onPlayerRemoving, player)
	end
end)
