--!strict
-- Deterministic server economy service for Kpop Cards.
-- Pushes EconomySync ONLY on rate/balance change (0 bytes/s steady state), keeps profile.cash &
-- profile.currencies.cash in sync, and computes crash-replay-safe offline earnings.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local EconomyRules = require(Shared:WaitForChild("Rules"):WaitForChild("EconomyRules") :: ModuleScript)
local PackRewards = require(Shared:WaitForChild("Rules"):WaitForChild("PackRewards") :: ModuleScript)
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types") :: ModuleScript)

export type ProfileData = Types.ProfileData
export type EconomySyncState = Types.EconomySyncState
export type OfflineEarningsResult = Types.OfflineEarningsResult

export type EconomyServiceDeps = {
	profileService: any,
	entitlementService: any,
	netService: any,
	analytics: any,
	killSwitch: any?,
	leaderstats: any?,
}

local MAX_SINGLE_DELTA = 1e12

local _deps: EconomyServiceDeps? = nil
local _syncStates: { [Player]: EconomySyncState } = {}

local EconomyService = {}

local function serverNow(): number
	return DateTime.now().UnixTimestamp
end

local function syncCashFields(profile: ProfileData): ()
	local safeCash = math.floor(EconomyRules.sanitizeAmount(profile.cash))
	profile.cash = safeCash
	if not profile.currencies then
		profile.currencies = { cash = safeCash, tradeTokens = 0 }
	else
		profile.currencies.cash = safeCash
	end
end

local function computeRate(player: Player, profile: ProfileData, now: number): number
	local deps = _deps
	if not deps then
		return 0
	end
	return EconomyRules.plotCashPerSec(profile, deps.entitlementService.getModifiers(player, now), now)
end

local function pushSync(player: Player, sync: EconomySyncState): ()
	if _deps then
		_deps.netService.sendState(player, Remotes.ServerStateTypes.EconomySync, table.clone(sync))
		if _deps.leaderstats then
			local profile = _deps.profileService.getProfile(player)
			_deps.leaderstats.sync(player, profile, sync.moneyPerSec)
		end
	end
end

local function logAnomaly(player: Player, op: string, amount: any, reason: string): ()
	local deps = _deps
	if deps and deps.analytics and deps.analytics.logCustom then
		deps.analytics.logCustom(player, "EconomyAnomaly", { op = op, amount = tostring(amount), reason = reason })
	end
end

local function ensureSync(player: Player, profile: ProfileData, now: number): EconomySyncState
	local existing = _syncStates[player]
	if existing then
		return existing
	end
	syncCashFields(profile)
	local state: EconomySyncState = {
		storedBalance = profile.cash,
		moneyPerSec = computeRate(player, profile, now),
		lastSyncTimestamp = now,
		uncollectedCash = 0,
	}
	_syncStates[player] = state
	return state
end

local function mutateCash(player: Player, amount: number, isSpend: boolean, reason: string): boolean
	local deps = _deps
	if not deps then
		return false
	end
	local opName = if isSpend then "spendCash" else "addCash"
	if not EconomyRules.isFiniteNonNegative(amount) or amount <= 0 or amount > MAX_SINGLE_DELTA then
		logAnomaly(player, opName, amount, "invalid_or_extreme_amount")
		return false
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	local whole = math.floor(amount)
	if not profile or whole <= 0 then
		return false
	end
	syncCashFields(profile)
	if isSpend and not EconomyRules.canAfford(profile.cash, whole) then
		return false
	end

	local now = serverNow()
	local sync = ensureSync(player, profile, now)
	sync.uncollectedCash = EconomyRules.interpolateUncollected(sync, now)
	if isSpend then
		profile.cash -= whole
	else
		profile.cash += whole
		profile.totalCashEarned += whole
	end
	syncCashFields(profile)

	sync.storedBalance = profile.cash
	sync.lastSyncTimestamp = now
	pushSync(player, sync)
	local flow: "Source" | "Sink" = if isSpend then "Sink" else "Source"
	deps.analytics.logEconomy(player, flow, "Cash", whole, profile.cash, reason, nil)
	return true
end

function EconomyService.init(deps: EconomyServiceDeps): ()
	_deps = deps
end

function EconomyService.onPlayerLoaded(player: Player): OfflineEarningsResult?
	local deps = _deps
	local profile: ProfileData? = if deps then deps.profileService.getProfile(player) else nil
	if not deps or not profile then
		return nil
	end

	syncCashFields(profile)
	local now = serverNow()
	local rate = computeRate(player, profile, now)
	local offlineResult: OfflineEarningsResult? = nil

	local offlineDisabled = deps.killSwitch ~= nil
		and deps.killSwitch.isOfflineClaimsDisabled ~= nil
		and deps.killSwitch.isOfflineClaimsDisabled()
	local lastLogout = profile.lastLogoutTime or 0
	local lastClaim = profile.lastOfflineClaimTime or 0

	if not offlineDisabled and lastLogout > GameConfig.MIN_VALID_TIMESTAMP and lastLogout > lastClaim then
		local result = EconomyRules.computeOfflineEarnings(lastLogout, now, rate, GameConfig.OFFLINE_CAP_SECONDS)
		offlineResult = result
		-- Stamp both timestamps atomically before pushing state to prevent crash-replay exploits.
		profile.lastOfflineClaimTime = now
		profile.lastLogoutTime = now

		if result.valid and result.earnedCash > 0 then
			profile.cash += result.earnedCash
			profile.totalCashEarned += result.earnedCash
			syncCashFields(profile)
			deps.analytics.logEconomy(player, "Source", "Cash", result.earnedCash, profile.cash, "OfflineEarnings", nil)
			deps.netService.sendState(player, Remotes.ServerStateTypes.OfflineSummary, result)
		end
	else
		profile.lastLogoutTime = now
	end

	local sync: EconomySyncState = {
		storedBalance = profile.cash,
		moneyPerSec = rate,
		lastSyncTimestamp = now,
		uncollectedCash = 0,
	}
	_syncStates[player] = sync
	pushSync(player, sync)
	return offlineResult
end

function EconomyService.getSyncState(player: Player): EconomySyncState?
	local sync = _syncStates[player]
	return if sync then table.clone(sync) else nil
end

function EconomyService.recomputeRate(player: Player): ()
	local deps = _deps
	local profile: ProfileData? = if deps then deps.profileService.getProfile(player) else nil
	if not deps or not profile then
		return
	end
	local now = serverNow()
	local sync = ensureSync(player, profile, now)
	local settled = EconomyRules.interpolateUncollected(sync, now)
	local newRate = computeRate(player, profile, now)

	syncCashFields(profile)
	local changed = newRate ~= sync.moneyPerSec or profile.cash ~= sync.storedBalance
	sync.uncollectedCash = settled
	sync.moneyPerSec = newRate
	sync.storedBalance = profile.cash
	sync.lastSyncTimestamp = now
	if changed then
		pushSync(player, sync)
	end
end

function EconomyService.collectCash(player: Player, automatic: boolean?): (boolean, number)
	local deps = _deps
	local profile: ProfileData? = if deps then deps.profileService.getProfile(player) else nil
	if not deps or not profile then
		return false, 0
	end
	local now = serverNow()
	local sync = ensureSync(player, profile, now)
	local accrued = EconomyRules.interpolateUncollected(sync, now)
	local earned = math.floor(accrued)
	if earned <= 0 then
		return false, 0
	end

	profile.cash += earned
	profile.totalCashEarned += earned
	syncCashFields(profile)

	sync.storedBalance = profile.cash
	sync.uncollectedCash = math.max(0, accrued - earned)
	sync.lastSyncTimestamp = now
	pushSync(player, sync)
	if not automatic and PackRewards.recordCollection(profile, now) then
		deps.netService.sendState(player, Remotes.ServerStateTypes.PackProgressUpdated, {
			packProgress = PackRewards.getSnapshot(profile),
			totalPacksOpened = profile.totalPacksOpened,
		})
	end

	deps.analytics.logEconomy(player, "Source", "Cash", earned, profile.cash, "PlotCollect", nil)
	deps.netService.sendVfx(player, Remotes.VfxEventTypes.CashCollected, { amount = earned, balance = profile.cash })
	return true, earned
end

function EconomyService.spendCash(player: Player, amount: number, reason: string): boolean
	return mutateCash(player, amount, true, reason)
end

function EconomyService.addCash(player: Player, amount: number, reason: string): boolean
	return mutateCash(player, amount, false, reason)
end

function EconomyService.simulateOfflineHours(player: Player, hours: number): OfflineEarningsResult?
	local deps = _deps
	if not deps then
		return nil
	end
	if not EconomyRules.isFiniteNonNegative(hours) or hours <= 0 then
		logAnomaly(player, "simulateOfflineHours", hours, "invalid_hours")
		return nil
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return nil
	end
	local now = serverNow()
	local rate = computeRate(player, profile, now)
	local result = EconomyRules.computeOfflineEarnings(now - math.floor(hours * 3600), now, rate, GameConfig.OFFLINE_CAP_SECONDS)
	if result.valid and result.earnedCash > 0 then
		EconomyService.addCash(player, result.earnedCash, "SimOfflineEarnings")
	end
	deps.netService.sendState(player, Remotes.ServerStateTypes.OfflineSummary, result)
	return result
end

function EconomyService.cleanupPlayer(player: Player): ()
	_syncStates[player] = nil
end

return EconomyService
