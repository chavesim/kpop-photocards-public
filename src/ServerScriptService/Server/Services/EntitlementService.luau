--!strict
-- Dynamic entitlement resolver for all 10 V1.1 Game Passes + live server friend boost.
-- Effective entitlements are derived here. Only the timed VIP expiration is stored in the profile.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig")) :: any
local MonetizationConfig = require(Shared:WaitForChild("Config"):WaitForChild("MonetizationConfig")) :: any
local ModifierPipeline = require(Shared:WaitForChild("Rules"):WaitForChild("ModifierPipeline")) :: any
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))

export type Entitlements = Types.Entitlements
export type Modifier = Types.Modifier

type ExtraModifierProvider = (Player, number?) -> { Modifier }

type EntitlementServiceDeps = {
	onChanged: ((Player, Entitlements) -> ())?,
}

local EntitlementService = {}

local onChangedCallback: ((Player, Entitlements) -> ())? = nil
local extraModifierProviders: { ExtraModifierProvider } = {}
local ownedPasses: { [Player]: { [string]: boolean } } = {}
local localOverrides: { [Player]: { [string]: boolean } } = {}
local liveFriendCounts: { [Player]: number } = {}
local simulatedFriends: { [Player]: number } = {}
local effectiveCache: { [Player]: Entitlements } = {}
local grantedVipUntil: { [Player]: number } = {}
local vipExpiryTasks: { [Player]: thread } = {}

local function createEmptyEntitlements(): Entitlements
	return {
		AutoCollect = false,
		AutoEquipBest = false,
		AutoSkip = false,
		VIP = false,
		DoubleMoney = false,
		SuperMutationLuck = false,
		UltraMutationLuck = false,
		GodlyMutationLuck = false,
		InventoryPlus500 = false,
		FriendBoost = false,
		friendCount = 0,
	}
end

local function cloneEntitlements(ent: Entitlements): Entitlements
	return {
		AutoCollect = ent.AutoCollect,
		AutoEquipBest = ent.AutoEquipBest,
		AutoSkip = ent.AutoSkip,
		VIP = ent.VIP,
		DoubleMoney = ent.DoubleMoney,
		SuperMutationLuck = ent.SuperMutationLuck,
		UltraMutationLuck = ent.UltraMutationLuck,
		GodlyMutationLuck = ent.GodlyMutationLuck,
		InventoryPlus500 = ent.InventoryPlus500,
		FriendBoost = ent.FriendBoost,
		friendCount = ent.friendCount,
	}
end

local function countServerFriends(player: Player): number
	if player.Parent ~= Players then
		return 0
	end
	local count = 0
	for _, other in Players:GetPlayers() do
		if other ~= player then
			local ok, isFriend = pcall(function()
				return player:IsFriendsWith(other.UserId)
			end)
			if ok and isFriend == true then
				count += 1
			end
		end
	end
	return math.clamp(count, 0, GameConfig.MAX_FRIENDS_FOR_BOOST)
end

local function computeEffectiveEntitlements(player: Player): Entitlements
	local ent = createEmptyEntitlements()
	local owned = ownedPasses[player]
	local overrides = localOverrides[player]

	for _, passKey in MonetizationConfig.PASS_KEYS do
		local val = if owned and owned[passKey] == true then true else false
		if overrides and overrides[passKey] ~= nil then
			val = overrides[passKey]
		end
		(ent :: any)[passKey] = val
	end
	ent.VIP = ent.VIP or (grantedVipUntil[player] or 0) > os.time()

	local simCount = simulatedFriends[player]
	if simCount ~= nil then
		ent.friendCount = math.clamp(math.floor(simCount), 0, GameConfig.MAX_FRIENDS_FOR_BOOST)
	else
		ent.friendCount = math.clamp(liveFriendCounts[player] or 0, 0, GameConfig.MAX_FRIENDS_FOR_BOOST)
	end

	return ent
end

local function notifyChanged(player: Player, ent: Entitlements): ()
	if onChangedCallback and player.Parent == Players then
		pcall(onChangedCallback, player, cloneEntitlements(ent))
	end
end

local function rebuildAndNotify(player: Player, shouldNotify: boolean): Entitlements
	local ent = computeEffectiveEntitlements(player)
	effectiveCache[player] = ent
	if shouldNotify then
		notifyChanged(player, ent)
	end
	return ent
end

function EntitlementService.setGrantedVipUntil(player: Player, expiresAt: number, shouldNotify: boolean): ()
	local pending = vipExpiryTasks[player]
	if pending then
		task.cancel(pending)
		vipExpiryTasks[player] = nil
	end
	local remaining = expiresAt - os.time()
	grantedVipUntil[player] = if remaining > 0 then expiresAt else nil
	if remaining > 0 then
		vipExpiryTasks[player] = task.delay(math.min(remaining, 24 * 60 * 60), function()
			vipExpiryTasks[player] = nil
			if player.Parent == Players then
				EntitlementService.setGrantedVipUntil(player, expiresAt, true)
			end
		end)
	end
	if shouldNotify then
		rebuildAndNotify(player, true)
	end
end

function EntitlementService.grantTimedVip(player: Player, profile: Types.ProfileData, now: number): number
	local startsAt = math.max(now, profile.reservedV2.grantedVipUntil or 0)
	local expiresAt = startsAt + GameConfig.VIP_DURATION_DAYS * 24 * 60 * 60
	profile.reservedV2.grantedVipUntil = expiresAt
	EntitlementService.setGrantedVipUntil(player, expiresAt, true)
	return expiresAt
end

function EntitlementService.init(deps: EntitlementServiceDeps?): ()
	onChangedCallback = if deps then deps.onChanged else nil
	table.clear(extraModifierProviders)
end

function EntitlementService.registerModifierProvider(provider: ExtraModifierProvider): ()
	if not table.find(extraModifierProviders, provider) then
		table.insert(extraModifierProviders, provider)
	end
end

function EntitlementService.loadPlayer(player: Player, vipUntil: number?): Entitlements
	EntitlementService.setGrantedVipUntil(player, vipUntil or 0, false)
	local owned: { [string]: boolean } = ownedPasses[player] or {}
	ownedPasses[player] = owned

	for _, passKey in MonetizationConfig.PASS_KEYS do
		local def = MonetizationConfig.getPass(passKey)
		if def and def.gamePassId > 0 then
			local ok, owns = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, def.gamePassId)
			end)
			if ok and owns == true then
				owned[passKey] = true
			elseif owned[passKey] == nil then
				owned[passKey] = false
			end
		elseif owned[passKey] == nil then
			owned[passKey] = false
		end
	end

	if player.Parent ~= Players then
		EntitlementService.cleanupPlayer(player)
		return createEmptyEntitlements()
	end

	liveFriendCounts[player] = countServerFriends(player)
	local ent = rebuildAndNotify(player, false)
	return cloneEntitlements(ent)
end

function EntitlementService.getEntitlements(player: Player): Entitlements
	local cached = effectiveCache[player]
	if not cached then
		return createEmptyEntitlements()
	end
	return cloneEntitlements(cached)
end

function EntitlementService.getModifiers(player: Player, now: number?): { Modifier }
	local ent = effectiveCache[player]
	local mods: { Modifier } = if ent then ModifierPipeline.buildFromEntitlements(ent) else {}
	for _, provider in extraModifierProviders do
		local ok, extra = pcall(provider, player, now)
		if ok and type(extra) == "table" then
			for _, mod in extra :: { Modifier } do
				table.insert(mods, mod)
			end
		end
	end
	return mods
end

function EntitlementService.markGamePassOwned(player: Player, passKey: string): ()
	if not MonetizationConfig.getPass(passKey) then
		return
	end
	local owned = ownedPasses[player]
	if not owned then
		owned = {}
		ownedPasses[player] = owned
	end
	if owned[passKey] == true then
		return
	end
	owned[passKey] = true
	rebuildAndNotify(player, true)
end

function EntitlementService.setLocalOverride(player: Player, passKey: string, enabled: boolean?): ()
	if not MonetizationConfig.getPass(passKey) then
		return
	end
	local overrides = localOverrides[player]
	if not overrides then
		if enabled == nil then
			return
		end
		overrides = {}
		localOverrides[player] = overrides
	end
	overrides[passKey] = enabled :: any
	rebuildAndNotify(player, true)
end

function EntitlementService.setSimulatedFriends(player: Player, count: number?): ()
	if count == nil then
		simulatedFriends[player] = nil
	else
		simulatedFriends[player] = math.clamp(math.floor(count), 0, GameConfig.MAX_FRIENDS_FOR_BOOST)
	end
	rebuildAndNotify(player, true)
end

function EntitlementService.refreshAllFriendCounts(): ()
	for _, player in Players:GetPlayers() do
		if ownedPasses[player] ~= nil then
			local prevCount = liveFriendCounts[player] or 0
			local newCount = countServerFriends(player)
			liveFriendCounts[player] = newCount
			if simulatedFriends[player] == nil and newCount ~= prevCount then
				rebuildAndNotify(player, true)
			end
		end
	end
end

function EntitlementService.cleanupPlayer(player: Player): ()
	EntitlementService.setGrantedVipUntil(player, 0, false)
	ownedPasses[player] = nil
	localOverrides[player] = nil
	liveFriendCounts[player] = nil
	simulatedFriends[player] = nil
	effectiveCache[player] = nil
end

return table.freeze(EntitlementService)
