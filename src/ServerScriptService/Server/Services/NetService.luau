--!strict
-- Single remote gateway for Kpop Cards.
-- Owns ReplicatedStorage.KpopCardsRemotes (ClientIntent, ServerState, VfxEvent, GetSnapshot),
-- strict payload validation, token-bucket rate limiting, action locks, and ExploitStrike logging.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local RateLimiter = require(Shared:WaitForChild("Net"):WaitForChild("RateLimiter") :: ModuleScript)
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types") :: ModuleScript)
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove") :: ModuleScript)

export type ClientSnapshot = Types.ClientSnapshot
export type IntentHandler = (Player, { [string]: any }) -> ()
export type SnapshotProvider = (Player) -> ClientSnapshot?

export type NetServiceDeps = {
	analytics: any?,
}

type BucketRule = {
	capacity: number,
	refillPerSec: number,
	needsLock: boolean,
}

local INTENT_RULES: { [string]: BucketRule } = {
	Trade = { capacity = 6, refillPerSec = 1.5, needsLock = false },
	OpenPack = { capacity = 8, refillPerSec = 2.5, needsLock = true },
	EquipCard = { capacity = 14, refillPerSec = 5, needsLock = false },
	UnequipSlot = { capacity = 14, refillPerSec = 5, needsLock = false },
	EquipBest = { capacity = 6, refillPerSec = 2, needsLock = true },
	SellCard = { capacity = 12, refillPerSec = 4, needsLock = true },
	SellDuplicates = { capacity = 6, refillPerSec = 1.5, needsLock = true },
	ToggleLock = { capacity = 14, refillPerSec = 5, needsLock = false },
	CollectCash = { capacity = 8, refillPerSec = 2, needsLock = true },
	UpdateSetting = { capacity = 12, refillPerSec = 4, needsLock = false },
	PromptRobuxPack = { capacity = 5, refillPerSec = 1, needsLock = false },
	PromptGamePass = { capacity = 5, refillPerSec = 1, needsLock = false },
	ReportBrokenAsset = { capacity = 40, refillPerSec = 6, needsLock = false },
	DirectorCommand = { capacity = 14, refillPerSec = 4, needsLock = false },
}

local DEFAULT_RULE: BucketRule = { capacity = 10, refillPerSec = 4, needsLock = false }

local _initialized = false
local _trove: any = nil
local _analytics: any = nil
local _limiter = RateLimiter.new({
	defaultCapacity = 12,
	defaultRefillPerSec = 4,
	maxStrikes = 15,
	defaultLockTtlSec = 5,
})

local _clientIntent: RemoteEvent? = nil
local _serverState: RemoteEvent? = nil
local _vfxEvent: UnreliableRemoteEvent? = nil
local _getSnapshot: RemoteFunction? = nil

local _handlers: { [string]: IntentHandler } = {}
local _snapshotProvider: SnapshotProvider? = nil

local NetService = {}

local function getOrCreateRemote(parent: Instance, className: string, name: string): Instance
	local existing = parent:FindFirstChild(name)
	if existing and existing.ClassName == className then
		return existing
	end
	if existing then
		existing:Destroy()
	end
	local inst = Instance.new(className)
	inst.Name = name
	inst.Parent = parent
	return inst
end

local function recordViolation(player: Player, intentType: any, reason: string): ()
	local now = os.clock()
	local strikes = _limiter:recordStrike(player.UserId, reason, now)
	if _analytics and _analytics.logCustom then
		_analytics.logCustom(player, "ExploitStrike", {
			intentType = tostring(intentType),
			reason = reason,
			strikes = strikes,
		})
	end
	if _limiter:shouldKick(player.UserId) then
		player:Kick("Unusual network activity detected. Please rejoin.")
	end
end

local function handleClientIntent(player: Player, intentType: any, payload: any): ()
	local ok, reason = Remotes.validateClientIntent(intentType, payload)
	if not ok then
		recordViolation(player, intentType, reason or "invalid_payload")
		return
	end

	local validIntent = intentType :: string
	local validPayload = payload :: { [string]: any }
	local rule = INTENT_RULES[validIntent] or DEFAULT_RULE
	local now = os.clock()

	local allowed = _limiter:consume(player.UserId, validIntent, now, 1, rule.capacity, rule.refillPerSec)
	if not allowed then
		recordViolation(player, validIntent, "rate_limit_exceeded")
		return
	end

	local handler = _handlers[validIntent]
	if not handler then
		return
	end

	if rule.needsLock then
		local acquired = _limiter:tryAcquireLock(player.UserId, validIntent, now, 5)
		if not acquired then
			return
		end
		local callOk, err = pcall(handler, player, validPayload)
		_limiter:releaseLock(player.UserId, validIntent)
		if not callOk then
			warn(string.format("[NetService] Intent '%s' error for %s: %s", validIntent, player.Name, tostring(err)))
		end
		return
	end

	local callOk, err = pcall(handler, player, validPayload)
	if not callOk then
		warn(string.format("[NetService] Intent '%s' error for %s: %s", validIntent, player.Name, tostring(err)))
	end
end

local function handleGetSnapshot(player: Player): ClientSnapshot?
	local now = os.clock()
	local allowed = _limiter:consume(player.UserId, "GetSnapshot", now, 1, 6, 1)
	if not allowed then
		recordViolation(player, "GetSnapshot", "snapshot_rate_limit")
		return nil
	end
	if not _snapshotProvider then
		return nil
	end
	local ok, snapshot = pcall(_snapshotProvider, player)
	if not ok then
		warn(string.format("[NetService] GetSnapshot error for %s: %s", player.Name, tostring(snapshot)))
		return nil
	end
	return snapshot
end

function NetService.init(deps: NetServiceDeps?): ()
	if deps and deps.analytics then
		_analytics = deps.analytics
	end
	if _initialized then
		return
	end
	_initialized = true
	_trove = Trove.new()

	local folder = ReplicatedStorage:FindFirstChild(Remotes.Names.Folder)
	if not folder or not folder:IsA("Folder") then
		if folder then
			folder:Destroy()
		end
		local newFolder = Instance.new("Folder")
		newFolder.Name = Remotes.Names.Folder
		newFolder.Parent = ReplicatedStorage
		folder = newFolder
	end

	local remoteFolder = folder :: Folder
	local clientIntent = getOrCreateRemote(remoteFolder, "RemoteEvent", Remotes.Names.ClientIntent) :: RemoteEvent
	local serverState = getOrCreateRemote(remoteFolder, "RemoteEvent", Remotes.Names.ServerState) :: RemoteEvent
	local vfxEvent =
		getOrCreateRemote(remoteFolder, "UnreliableRemoteEvent", Remotes.Names.VfxEvent) :: UnreliableRemoteEvent
	local getSnapshot = getOrCreateRemote(remoteFolder, "RemoteFunction", Remotes.Names.GetSnapshot) :: RemoteFunction

	_clientIntent = clientIntent
	_serverState = serverState
	_vfxEvent = vfxEvent
	_getSnapshot = getSnapshot

	_trove:Connect(clientIntent.OnServerEvent, handleClientIntent)
	getSnapshot.OnServerInvoke = handleGetSnapshot
end

function NetService.registerIntentHandler(intentType: string, handler: IntentHandler): ()
	_handlers[intentType] = handler
end

function NetService.setSnapshotProvider(provider: SnapshotProvider): ()
	_snapshotProvider = provider
end

function NetService.sendState(player: Player, stateType: string, payload: any): ()
	if _serverState and typeof(player) == "Instance" and player.Parent ~= nil then
		_serverState:FireClient(player, stateType, payload)
	end
end

function NetService.broadcastState(stateType: string, payload: any): ()
	if _serverState then
		_serverState:FireAllClients(stateType, payload)
	end
end

function NetService.sendVfx(player: Player, vfxType: string, payload: any): ()
	if _vfxEvent and typeof(player) == "Instance" and player.Parent ~= nil then
		_vfxEvent:FireClient(player, vfxType, payload)
	end
end

function NetService.broadcastVfx(vfxType: string, payload: any): ()
	if _vfxEvent then
		_vfxEvent:FireAllClients(vfxType, payload)
	end
end

function NetService.cleanupPlayer(player: Player): ()
	_limiter:cleanupPlayer(player.UserId)
end

return NetService
