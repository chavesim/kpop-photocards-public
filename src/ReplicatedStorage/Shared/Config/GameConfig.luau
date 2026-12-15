--!strict
-- Core gameplay, persistence, network, and operational constants for Kpop Cards.
-- Pure Luau: zero Roblox engine service dependencies.

local GameConfig = {
	-- Server & Plot layout
	MAX_PLAYERS = 8,
	SLOTS_PER_PLOT = 20,
	CULL_DISTANCE_STUDS = 70,

	-- Inventory & Economy bounds
	BASE_INVENTORY_CAP = 100,
	INVENTORY_PLUS_500_BONUS = 500,
	STARTING_CASH = 250,
	VIP_DURATION_DAYS = 30,
	SELL_REFUND_SECONDS = 15,

	-- Offline earnings guardrails
	OFFLINE_CAP_SECONDS = 43200, -- 12 hours hard cap
	MIN_VALID_TIMESTAMP = 1700000000, -- Nov 2023 sanity floor against clock skew/0

	-- Persistence & Schema versioning
	AUTOSAVE_INTERVAL_SECONDS = 90,
	RECEIPT_RING_SIZE = 100,
	SCHEMA_VERSION = 1,
	MIN_SERVER_VERSION = 2,
	DATASTORE_NAME = "KpopCards_ProfileStore_V1",
	STUDIO_DATASTORE_PREFIX = "STUDIO_",

	-- SRE & Live-ops MessagingService topic
	KILLSWITCH_TOPIC = "KpopCards_KillSwitches_V1",

	-- Boost & QoL tuning
	FRIEND_BOOST_BASE_PER_FRIEND = 0.10, -- +10% per friend in server
	FRIEND_BOOST_PASS_PER_FRIEND = 0.20, -- +20% per friend with FriendBoost pass
	MAX_FRIENDS_FOR_BOOST = 5,
	COLLECT_PAD_COOLDOWN_SEC = 1.0,
	AUTO_COLLECT_INTERVAL_SEC = 5.0,

	-- Feature flags & Moderation guardrails (Release 2.01)
	TRADING_ENABLED = false,
	MODERATOR_USER_ID = 0,
	MOD_GRANT_MAX_PER_HOUR = 20,
	MOD_GRANT_COOLDOWN_SEC = 2,

	-- Owner / Director Panel access
	OWNER_ID = 0,
}

-- Strict moderator check: numeric UserId of configured owner ONLY (never Studio bypass or username).
function GameConfig.isModerator(userId: number): boolean
	return type(userId) == "number" and userId == GameConfig.MODERATOR_USER_ID
end

function GameConfig.isOwner(userId: number, isStudio: boolean, creatorId: number?): boolean
	if isStudio then
		return true
	end
	if type(userId) ~= "number" or userId <= 0 then
		return false
	end
	if GameConfig.OWNER_ID > 0 and userId == GameConfig.OWNER_ID then
		return true
	end
	if creatorId ~= nil and creatorId > 0 and userId == creatorId then
		return true
	end
	return false
end

function GameConfig.getDataStoreName(isStudio: boolean): string
	if isStudio then
		return GameConfig.STUDIO_DATASTORE_PREFIX .. GameConfig.DATASTORE_NAME
	end
	return GameConfig.DATASTORE_NAME
end

return table.freeze(GameConfig)
