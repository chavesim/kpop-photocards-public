--!strict
-- Pure Luau token-bucket rate limiter, per-player action lock, and ExploitStrike counter.
-- Zero Roblox engine dependencies; injectable timestamps make it 100% deterministic in Lune tests.

export type RateLimiterConfig = {
	defaultCapacity: number?,
	defaultRefillPerSec: number?,
	maxStrikes: number?,
	defaultLockTtlSec: number?,
}

type Bucket = {
	tokens: number,
	lastRefill: number,
}

type StrikeRecord = {
	count: number,
	lastReason: string,
	lastAt: number,
}

export type RateLimiter = {
	consume: (
		self: RateLimiter,
		playerId: number,
		bucketKey: string,
		now: number,
		cost: number?,
		capacity: number?,
		refillPerSec: number?
	) -> (boolean, number),
	tryAcquireLock: (self: RateLimiter, playerId: number, actionKey: string, now: number, ttlSec: number?) -> boolean,
	releaseLock: (self: RateLimiter, playerId: number, actionKey: string) -> (),
	isLocked: (self: RateLimiter, playerId: number, actionKey: string, now: number) -> boolean,
	recordStrike: (self: RateLimiter, playerId: number, reason: string, now: number) -> number,
	getStrikes: (self: RateLimiter, playerId: number) -> number,
	shouldKick: (self: RateLimiter, playerId: number) -> boolean,
	cleanupPlayer: (self: RateLimiter, playerId: number) -> (),
}

type InternalLimiter = {
	_defaultCapacity: number,
	_defaultRefillPerSec: number,
	_maxStrikes: number,
	_defaultLockTtlSec: number,
	_buckets: { [number]: { [string]: Bucket } },
	_locks: { [number]: { [string]: number } },
	_strikes: { [number]: StrikeRecord },
	consume: (
		self: InternalLimiter,
		playerId: number,
		bucketKey: string,
		now: number,
		cost: number?,
		capacity: number?,
		refillPerSec: number?
	) -> (boolean, number),
	tryAcquireLock: (
		self: InternalLimiter,
		playerId: number,
		actionKey: string,
		now: number,
		ttlSec: number?
	) -> boolean,
	releaseLock: (self: InternalLimiter, playerId: number, actionKey: string) -> (),
	isLocked: (self: InternalLimiter, playerId: number, actionKey: string, now: number) -> boolean,
	recordStrike: (self: InternalLimiter, playerId: number, reason: string, now: number) -> number,
	getStrikes: (self: InternalLimiter, playerId: number) -> number,
	shouldKick: (self: InternalLimiter, playerId: number) -> boolean,
	cleanupPlayer: (self: InternalLimiter, playerId: number) -> (),
}

local RateLimiterModule = {}
local RateLimiterMT = {}
RateLimiterMT.__index = RateLimiterMT

function RateLimiterModule.new(config: RateLimiterConfig?): RateLimiter
	local cfg: RateLimiterConfig = config or {}
	local self: InternalLimiter = setmetatable({
		_defaultCapacity = cfg.defaultCapacity or 10,
		_defaultRefillPerSec = cfg.defaultRefillPerSec or 4,
		_maxStrikes = cfg.maxStrikes or 8,
		_defaultLockTtlSec = cfg.defaultLockTtlSec or 5,
		_buckets = {},
		_locks = {},
		_strikes = {},
	}, RateLimiterMT) :: any
	return self :: any
end

function RateLimiterMT.consume(
	self: InternalLimiter,
	playerId: number,
	bucketKey: string,
	now: number,
	cost: number?,
	capacity: number?,
	refillPerSec: number?
): (boolean, number)
	local cap = capacity or self._defaultCapacity
	local refill = refillPerSec or self._defaultRefillPerSec
	local spend = cost or 1

	local playerBuckets = self._buckets[playerId]
	if not playerBuckets then
		playerBuckets = {}
		self._buckets[playerId] = playerBuckets
	end

	local bucket = playerBuckets[bucketKey]
	if not bucket then
		bucket = {
			tokens = cap,
			lastRefill = now,
		}
		playerBuckets[bucketKey] = bucket
	else
		local dt = math.max(0, now - bucket.lastRefill)
		bucket.tokens = math.min(cap, bucket.tokens + (dt * refill))
		bucket.lastRefill = now
	end

	if bucket.tokens >= spend then
		bucket.tokens -= spend
		return true, bucket.tokens
	end

	return false, bucket.tokens
end

function RateLimiterMT.tryAcquireLock(
	self: InternalLimiter,
	playerId: number,
	actionKey: string,
	now: number,
	ttlSec: number?
): boolean
	local playerLocks = self._locks[playerId]
	if not playerLocks then
		playerLocks = {}
		self._locks[playerId] = playerLocks
	end

	local expiresAt = playerLocks[actionKey]
	if expiresAt ~= nil and expiresAt > now then
		return false
	end

	playerLocks[actionKey] = now + (ttlSec or self._defaultLockTtlSec)
	return true
end

function RateLimiterMT.releaseLock(self: InternalLimiter, playerId: number, actionKey: string): ()
	local playerLocks = self._locks[playerId]
	if playerLocks then
		playerLocks[actionKey] = nil
	end
end

function RateLimiterMT.isLocked(self: InternalLimiter, playerId: number, actionKey: string, now: number): boolean
	local playerLocks = self._locks[playerId]
	if not playerLocks then
		return false
	end
	local expiresAt = playerLocks[actionKey]
	if expiresAt == nil then
		return false
	end
	if expiresAt <= now then
		playerLocks[actionKey] = nil
		return false
	end
	return true
end

function RateLimiterMT.recordStrike(self: InternalLimiter, playerId: number, reason: string, now: number): number
	local rec = self._strikes[playerId]
	if not rec then
		rec = {
			count = 1,
			lastReason = reason,
			lastAt = now,
		}
		self._strikes[playerId] = rec
	else
		rec.count += 1
		rec.lastReason = reason
		rec.lastAt = now
	end
	return rec.count
end

function RateLimiterMT.getStrikes(self: InternalLimiter, playerId: number): number
	local rec = self._strikes[playerId]
	return if rec then rec.count else 0
end

function RateLimiterMT.shouldKick(self: InternalLimiter, playerId: number): boolean
	return self:getStrikes(playerId) >= self._maxStrikes
end

function RateLimiterMT.cleanupPlayer(self: InternalLimiter, playerId: number): ()
	self._buckets[playerId] = nil
	self._locks[playerId] = nil
	self._strikes[playerId] = nil
end

return table.freeze(RateLimiterModule)
