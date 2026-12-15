--!strict
-- Owner-only QA, Live-Ops SRE, Player Lookup/Compensation, and AI Triage Bundle service.
-- Non-owners are immediately rejected and logged as ExploitStrike.

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Stats = game:GetService("Stats")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetManifest = require(Shared.Config.AssetManifest)
local GameConfig = require(Shared.Config.GameConfig)
local MonetizationConfig = require(Shared.Config.MonetizationConfig)
local MutationsConfig = require(Shared.Config.MutationsConfig)
local RaritiesConfig = require(Shared.Config.RaritiesConfig)
local Remotes = require(Shared.Net.Remotes)
local ExclusiveCardRules = require(Shared.Rules.ExclusiveCardRules)

export type DirectorDeps = {
	profileService: any,
	entitlementService: any,
	economyService: any,
	inventoryService: any,
	killSwitch: any,
	policyGate: any,
	analytics: any,
	netService: any,
	ownerExclusive: any?,
	plotValidationErrors: { string }?,
}

export type BrokenAssetEntry = {
	defId: number,
	assetId: string,
	reports: number,
	firstReportedAt: number,
	lastReportedAt: number,
	lastReporterUserId: number?,
}

local _deps: DirectorDeps? = nil
local _bootTime = os.clock()
local _smoothedFps = 60.0
local _heartbeatConn: RBXScriptConnection? = nil
local _brokenAssets: { [number]: BrokenAssetEntry } = {}
local _modGrantTimestamps: { [number]: { number } } = {}
local _modGrantLastAt: { [number]: number } = {}
local _modGrantAuditLog: { { [string]: any } } = {}
local MOD_GRANT_AUDIT_MAX = 100
local ALLOWED_MOD_GRANT_KEYS: { [string]: boolean } = {
	defId = true,
	rarity = true,
	mutationId = true,
}

local function checkAndRecordModGrantRate(userId: number, nowSec: number): (boolean, string?)
	local lastAt = _modGrantLastAt[userId]
	if lastAt and (nowSec - lastAt) < GameConfig.MOD_GRANT_COOLDOWN_SEC then
		return false, "mod_grant_cooldown"
	end
	local list = _modGrantTimestamps[userId]
	if not list then
		list = {}
		_modGrantTimestamps[userId] = list
	end
	local cutoff = nowSec - 3600
	local kept: { number } = {}
	for _, ts in list do
		if ts > cutoff then
			table.insert(kept, ts)
		end
	end
	_modGrantTimestamps[userId] = kept
	if #kept >= GameConfig.MOD_GRANT_MAX_PER_HOUR then
		return false, "mod_grant_hourly_limit"
	end
	return true, nil
end

local function recordModGrantAudit(userId: number, nowSec: number, card: any, rarity: string, mutationId: string): ()
	_modGrantLastAt[userId] = nowSec
	local list = _modGrantTimestamps[userId]
	if not list then
		list = {}
		_modGrantTimestamps[userId] = list
	end
	table.insert(list, nowSec)
	table.insert(_modGrantAuditLog, {
		actorUserId = userId,
		uid = card.uid,
		defId = card.defId,
		rarity = rarity,
		mutationId = mutationId,
		timestamp = nowSec,
	})
	while #_modGrantAuditLog > MOD_GRANT_AUDIT_MAX do
		table.remove(_modGrantAuditLog, 1)
	end
end

local function executeModeratorGrant(deps: DirectorDeps, player: Player, args: { [string]: any }): (boolean, any)
	-- Strict numeric UserId check (no Studio bypass, no username fallback, self-only).
	if not GameConfig.isModerator(player.UserId) then
		if deps.analytics then
			deps.analytics.logCustom(player, "ExploitStrike", {
				reason = "unauthorized_moderator_grant",
				userId = player.UserId,
			})
		end
		return false, { error = "unauthorized_moderator_only" }
	end

	-- Reject arbitrary/custom fields (no custom asset IDs, custom images, or other targets).
	for key in args do
		if not ALLOWED_MOD_GRANT_KEYS[key] then
			return false, { error = "disallowed_field:" .. tostring(key) }
		end
	end

	local mutId = if type(args.mutationId) == "string" and #args.mutationId > 0 then args.mutationId else "None"
	if not MutationsConfig.isValid(mutId) then
		return false, { error = "invalid_mutation_id" }
	end

	local chosenDef: any = nil
	if args.defId ~= nil then
		local defId = tonumber(args.defId)
		if not defId or defId ~= math.floor(defId) then
			return false, { error = "invalid_def_id" }
		end
		if defId == ExclusiveCardRules.DEF_ID then
			return false, { error = "exclusive_card_cannot_be_granted" }
		end
		chosenDef = AssetManifest.getCard(defId)
		if not chosenDef then
			return false, { error = "unknown_catalog_card" }
		end
		if args.rarity ~= nil and chosenDef.rarity ~= args.rarity then
			return false, { error = "rarity_mismatch" }
		end
	elseif type(args.rarity) == "string" then
		if not RaritiesConfig.BY_ID[args.rarity] then
			return false, { error = "invalid_rarity" }
		end
		local pool = AssetManifest.getActiveByRarity(args.rarity)
		if #pool == 0 then
			return false, { error = "no_active_cards_for_rarity" }
		end
		chosenDef = pool[math.random(1, #pool)]
	else
		return false, { error = "missing_def_id_or_rarity" }
	end

	local nowSec = os.clock()
	local rateOk, rateErr = checkAndRecordModGrantRate(player.UserId, nowSec)
	if not rateOk then
		return false, { error = rateErr }
	end

	local card, addErr = deps.inventoryService.addCard(player, chosenDef.defId, mutId, "admin_grant", true)
	if not card then
		return false, { error = addErr or "mod_grant_failed" }
	end

	recordModGrantAudit(player.UserId, nowSec, card, chosenDef.rarity, mutId)
	if deps.analytics then
		deps.analytics.logCustom(player, "ModeratorGrantCard", {
			actorUserId = player.UserId,
			uid = card.uid,
			defId = card.defId,
			rarity = chosenDef.rarity,
			mutationId = mutId,
			nonTransferable = true,
			noRanking = true,
		})
	end
	return true, {
		card = card,
		rarity = chosenDef.rarity,
		mutationId = mutId,
		nonTransferable = true,
		noRanking = true,
	}
end

local function countMap(tbl: { [any]: any }?): number
	if type(tbl) ~= "table" then
		return 0
	end
	local n = 0
	for _ in tbl do
		n += 1
	end
	return n
end

local function findTargetPlayer(deps: DirectorDeps, args: { [string]: any }): Player?
	if type(args.userId) == "number" and args.userId > 0 then
		local byProfile = if deps.profileService and deps.profileService.getPlayerByUserId
			then deps.profileService.getPlayerByUserId(args.userId)
			else nil
		return byProfile or Players:GetPlayerByUserId(args.userId)
	end
	if type(args.username) == "string" and #args.username > 0 then
		local needle = string.lower(args.username)
		for _, p in Players:GetPlayers() do
			if string.lower(p.Name) == needle or string.lower(p.DisplayName) == needle then
				return p
			end
		end
	end
	return nil
end

local function getBrokenAssetList(): { BrokenAssetEntry }
	local out: { BrokenAssetEntry } = {}
	for _, entry in _brokenAssets do
		table.insert(out, entry)
	end
	table.sort(out, function(a, b)
		return a.defId < b.defId
	end)
	return out
end

local function buildAuditAssetsPayload(): { [string]: any }
	local allCards = AssetManifest.getAll()
	local active, retired, placeholders = 0, 0, 0
	local cards: { any } = {}
	for _, c in allCards do
		retired += if c.status == "RETIRED" then 1 else 0
		active += if c.status == "RETIRED" then 0 else 1
		local isPh = AssetManifest.isPlaceholderAsset(c.imageAssetId)
		placeholders += if isPh then 1 else 0
		table.insert(cards, { defId = c.defId, title = c.title, imageAssetId = c.imageAssetId, status = c.status, isPlaceholder = isPh })
	end
	return { total = #allCards, active = active, retired = retired, placeholders = placeholders, brokenAssets = getBrokenAssetList(), cards = cards }
end

local function getTotalMemoryMb(): number
	return Stats:GetTotalMemoryUsageMb()
end

local function encodeJsonSafe(payload: any): string
	local ok, encoded = pcall(HttpService.JSONEncode, HttpService, payload)
	return if ok then encoded else '{"error":"json_encode_failed"}'
end

local function buildTriagePayload(deps: DirectorDeps): { [string]: any }
	local memOk, memMb = pcall(getTotalMemoryMb)
	local bundle = {
		generatedAt = DateTime.now().UnixTimestamp,
		placeId = game.PlaceId,
		jobId = game.JobId,
		isStudio = RunService:IsStudio(),
		uptimeSec = math.floor(os.clock() - _bootTime),
		server = {
			fps = math.floor(_smoothedFps * 10) / 10,
			memoryMb = if memOk then math.floor((memMb :: number) * 10) / 10 else -1,
			activePlayers = #Players:GetPlayers(),
		},
		dataStoreHealth = if deps.profileService and deps.profileService.getHealthStats then deps.profileService.getHealthStats() else nil,
		killSwitches = if deps.killSwitch then deps.killSwitch.getState() else nil,
		plotValidationErrors = deps.plotValidationErrors or {},
		brokenAssets = getBrokenAssetList(),
		analyticsCounts = if deps.analytics and deps.analytics.getEventCounts then deps.analytics.getEventCounts() else {},
		recentEvents = if deps.analytics and deps.analytics.getRecentEvents then deps.analytics.getRecentEvents(25) else {},
	}
	return { json = encodeJsonSafe(bundle), summary = bundle }
end

local function handleLookupOrCompensate(deps: DirectorDeps, actor: Player, command: string, args: { [string]: any }): (boolean, any)
	local target = findTargetPlayer(deps, args)
	if not target then return false, { error = "player_not_online" } end
	if command == "LookupPlayer" then
		local p = deps.profileService.getProfile(target)
		return true, {
			userId = target.UserId, username = target.Name, loaded = p ~= nil,
			cash = if p then p.cash else 0, totalCashEarned = if p then p.totalCashEarned else 0,
			totalPacksOpened = if p then p.totalPacksOpened else 0,
			cardCount = if p then countMap(p.cards) else 0, equippedCount = if p then countMap(p.equippedSlots) else 0,
			equippedSlots = if p then p.equippedSlots else {}, receiptRing = if p then p.receiptRing else {},
			receiptCursor = if p then p.receiptCursor else 0,
			entitlements = deps.entitlementService.getEntitlements(target),
			policy = if deps.policyGate then deps.policyGate.getPolicy(target) else nil,
		}
	end
	local reason = if type(args.reason) == "string" and #args.reason > 0 then string.sub(args.reason, 1, 100) else "director_compensation"
	local cashAmt = tonumber(if args.cash ~= nil then args.cash else args.cashAmount)
	local cashGranted = 0
	if cashAmt and cashAmt == cashAmt and cashAmt > 0 and cashAmt <= 1e12 then
		if deps.economyService.addCash(target, cashAmt, "admin_compensation") then
			cashGranted = cashAmt
		end
	end
	local cardGranted: any = nil
	local defId = tonumber(args.defId)
	if defId and defId ~= ExclusiveCardRules.DEF_ID and AssetManifest.getCard(defId) then
		local mutId = if type(args.mutationId) == "string" and MutationsConfig.isValid(args.mutationId) then args.mutationId else "None"
		cardGranted = deps.inventoryService.addCard(target, defId, mutId, "admin_grant")
	end
	if deps.analytics then
		deps.analytics.logCustom(target, "AdminCompensation", {
			actorUserId = actor.UserId,
			targetUserId = target.UserId,
			cash = cashGranted,
			defId = defId or 0,
			reason = reason,
		})
	end
	return true, { targetUserId = target.UserId, cashGranted = cashGranted, cardGranted = cardGranted, reason = reason }
end

local function executeCommand(deps: DirectorDeps, player: Player, command: string, args: { [string]: any }): (boolean, any)
	if command == "ModeratorGrantCard" then
		return executeModeratorGrant(deps, player, args)
	elseif command == "GrantCard" then
		local defId = tonumber(args.defId)
		if not defId or defId == ExclusiveCardRules.DEF_ID or not AssetManifest.getCard(defId) then return false, { error = "invalid_def_id" } end
		local mutId = if type(args.mutationId) == "string" and #args.mutationId > 0 then args.mutationId else "None"
		if not MutationsConfig.isValid(mutId) then return false, { error = "invalid_mutation_id" } end
		local card, err = deps.inventoryService.addCard(player, defId, mutId, "admin_grant")
		return card ~= nil, if card then { card = card } else { error = err or "grant_card_failed" }
	elseif command == "AddCash" then
		local amount = tonumber(args.amount)
		if not amount or amount ~= amount or amount <= 0 or amount > 1e12 then return false, { error = "invalid_cash_amount" } end
		return deps.economyService.addCash(player, amount, "director_grant"), { added = amount, sync = deps.economyService.getSyncState(player) }
	elseif command == "SimOffline" then
		local hours = tonumber(args.hours) or 8
		if hours ~= hours or hours <= 0 or hours > 720 then return false, { error = "invalid_hours" } end
		local res = deps.economyService.simulateOfflineHours(player, hours)
		return res ~= nil, { hours = hours, result = res }
	elseif command == "SimFriends" then
		local count = if args.count == nil then nil else math.clamp(math.floor(tonumber(args.count) or 0), 0, GameConfig.MAX_FRIENDS_FOR_BOOST)
		deps.entitlementService.setSimulatedFriends(player, count)
		deps.economyService.recomputeRate(player)
		return true, { simulatedFriends = count, entitlements = deps.entitlementService.getEntitlements(player) }
	elseif command == "TogglePass" then
		local passKey = args.passKey
		if type(passKey) ~= "string" or not MonetizationConfig.getPass(passKey) then return false, { error = "invalid_pass_key" } end
		local enabled: boolean? = if type(args.enabled) == "boolean" then args.enabled else nil
		deps.entitlementService.setLocalOverride(player, passKey, enabled)
		deps.economyService.recomputeRate(player)
		return true, { passKey = passKey, enabled = enabled, entitlements = deps.entitlementService.getEntitlements(player) }
	elseif command == "SetKillSwitch" then
		local patch = if type(args.patch) == "table" then args.patch else args
		local ok, err = deps.killSwitch.publishUpdate(player, patch)
		return ok, { state = deps.killSwitch.getState(), note = err }
	elseif command == "AuditAssets" then
		return true, buildAuditAssetsPayload()
	elseif command == "GrantVip" then
		local target = findTargetPlayer(deps, args)
		local profile = if target then deps.profileService.getProfile(target) else nil
		if not target or not profile then
			return false, { error = "player_not_online" }
		end
		local now = os.time()
		local currentExpiry = profile.reservedV2.grantedVipUntil or 0
		if currentExpiry > now then
			return false, { error = "vip_already_active", expiresAt = currentExpiry }
		end
		local expiresAt = deps.entitlementService.grantTimedVip(target, profile, now)
		deps.analytics.logCustom(target, "DirectorVipGranted", { actorUserId = player.UserId, expiresAt = expiresAt })
		return true, { username = target.Name, expiresAt = expiresAt }
	elseif command == "LookupPlayer" or command == "CompensatePlayer" then
		return handleLookupOrCompensate(deps, player, command, args)
	elseif command == "GetTriageBundle" then
		return true, buildTriagePayload(deps)
	end
	return false, { error = "unknown_command" }
end

local DirectorService = {}

function DirectorService.init(deps: DirectorDeps): ()
	_deps = deps
	_bootTime = os.clock()
	if not _heartbeatConn then
		_heartbeatConn = RunService.Heartbeat:Connect(function(dt: number)
			if dt > 0 then
				_smoothedFps = (_smoothedFps * 0.92) + (math.clamp(1 / dt, 1, 120) * 0.08)
			end
		end)
	end
end

function DirectorService.reportBrokenAsset(player: Player?, defId: number, assetId: string?): boolean
	if type(defId) ~= "number" or defId ~= math.floor(defId) or defId < 1 then return false end
	local now = DateTime.now().UnixTimestamp
	local card = AssetManifest.getCard(defId)
	local resolvedId = if type(assetId) == "string" and #assetId > 0 then assetId else (if card then card.imageAssetId else "")
	local existing = _brokenAssets[defId]
	if existing then
		existing.reports += 1
		existing.lastReportedAt = now
		existing.lastReporterUserId = if player then player.UserId else nil
		if resolvedId ~= "" and existing.assetId ~= resolvedId then
			existing.assetId = resolvedId
		else
			return false
		end
	else
		_brokenAssets[defId] = { defId = defId, assetId = resolvedId, reports = 1, firstReportedAt = now, lastReportedAt = now, lastReporterUserId = if player then player.UserId else nil }
	end
	if _deps and _deps.analytics then
		_deps.analytics.logCustom(player, "AssetBroken", { defId = defId, assetId = resolvedId })
	end
	return true
end

function DirectorService.getBrokenAssets(): { BrokenAssetEntry }
	return getBrokenAssetList()
end

function DirectorService.getModGrantAuditLog(): { { [string]: any } }
	return table.clone(_modGrantAuditLog)
end

-- Local-only helper (Studio GameId == 0) for isolated unit/integration tests.
function DirectorService._resetLocalModGrantLimits(): ()
	if not (RunService:IsStudio() and game.GameId == 0) then
		return
	end
	table.clear(_modGrantTimestamps)
	table.clear(_modGrantLastAt)
	table.clear(_modGrantAuditLog)
end

function DirectorService.handleCommand(player: Player, command: string, args: { [string]: any }?): (boolean, any)
	local deps = _deps
	if not player then
		return false, { error = "unauthorized" }
	end
	-- Strict numeric UserId gate (0 ONLY, no Studio bypass) for Moderator grant command.
	if command == "ModeratorGrantCard" then
		if not GameConfig.isModerator(player.UserId) then
			if deps and deps.analytics then
				deps.analytics.logCustom(player, "ExploitStrike", { reason = "unauthorized_moderator_command", command = tostring(command) })
			end
			return false, { error = "unauthorized_moderator_only" }
		end
	elseif not GameConfig.isOwner(player.UserId, RunService:IsStudio(), game.CreatorId) then
		if deps and deps.analytics then
			deps.analytics.logCustom(player, "ExploitStrike", { reason = "unauthorized_director_command", command = tostring(command) })
		end
		return false, { error = "unauthorized" }
	end
	if not deps then return false, { error = "director_not_initialized" } end
	local ok, result = executeCommand(deps, player, command, args or {})
	if deps.netService and deps.netService.sendState then
		deps.netService.sendState(player, Remotes.ServerStateTypes.DirectorResponse, { command = command, ok = ok, data = result })
	end
	return ok, result
end

return DirectorService
