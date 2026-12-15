--!strict
-- Lightweight server AutoPlay loop (AutoCollect every 2s) and player settings updater.
-- Uses a single low-CPU 2s loop across all players with zero per-frame allocations.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types") :: ModuleScript)

export type ProfileData = Types.ProfileData
export type Entitlements = Types.Entitlements

export type AutoPlayServiceDeps = {
	profileService: any,
	entitlementService: any,
	economyService: any,
	inventoryService: any,
	netService: any,
	onTradeOptInChanged: ((Player, boolean) -> ())?,
}

local TICK_INTERVAL_SEC = 2.0

local PASS_GATED_SETTINGS: { [string]: { passKey: string, passLabel: string } } = {
	autoCollect = { passKey = "AutoCollect", passLabel = "Auto-Collect" },
	autoEquipBest = { passKey = "AutoEquipBest", passLabel = "Auto-Equip Best" },
	autoSkip = { passKey = "AutoSkip", passLabel = "Auto-Skip" },
}

local _deps: AutoPlayServiceDeps? = nil
local _running = false
local _loopThread: thread? = nil

local AutoPlayService = {}

local function runAutoCollectTick(): ()
	local deps = _deps
	if not deps then
		return
	end
	for _, player in Players:GetPlayers() do
		if deps.profileService.isLoaded(player) then
			local profile: ProfileData? = deps.profileService.getProfile(player)
			local entitlements: Entitlements? = deps.entitlementService.getEntitlements(player)
			if
				profile
				and entitlements
				and entitlements.AutoCollect
				and profile.settings
				and profile.settings.autoCollect
			then
				local sync = deps.economyService.getSyncState(player)
				if sync and (sync.moneyPerSec > 0 or sync.uncollectedCash >= 1) then
					deps.economyService.collectCash(player, true)
				end
			end
		end
	end
end

function AutoPlayService.init(deps: AutoPlayServiceDeps): ()
	_deps = deps
end

function AutoPlayService.start(): ()
	if _running then
		return
	end
	_running = true
	_loopThread = task.spawn(function()
		while _running do
			task.wait(TICK_INTERVAL_SEC)
			if not _running then
				break
			end
			local ok, err = pcall(runAutoCollectTick)
			if not ok then
				warn("[AutoPlayService] AutoCollect tick error: " .. tostring(err))
			end
		end
	end)
end

function AutoPlayService.stop(): ()
	_running = false
	if _loopThread then
		pcall(task.cancel, _loopThread)
		_loopThread = nil
	end
end

function AutoPlayService.updateSetting(player: Player, key: string, value: boolean): (boolean, string?)
	local deps = _deps
	if not deps then
		return false, "service_not_initialized"
	end
	local profile: ProfileData? = deps.profileService.getProfile(player)
	if not profile then
		return false, "profile_not_loaded"
	end

	local gate = PASS_GATED_SETTINGS[key]
	if gate and value == true then
		local entitlements: any = deps.entitlementService.getEntitlements(player)
		if not entitlements or not entitlements[gate.passKey] then
			deps.netService.sendState(player, Remotes.ServerStateTypes.Toast, {
				message = string.format("Own the %s pass to enable this feature.", gate.passLabel),
				level = "warning",
			})
			return false, "pass_required"
		end
	end

	if not profile.settings then
		profile.settings = {
			autoCollect = false,
			autoEquipBest = false,
			autoSkip = false,
			sfxMuted = false,
			tradeOptIn = false,
		}
	end

	(profile.settings :: any)[key] = value

	if key == "autoEquipBest" and value == true then
		deps.inventoryService.equipBest(player)
	elseif key == "tradeOptIn" and deps.onTradeOptInChanged then
		deps.onTradeOptInChanged(player, value)
	end

	return true, nil
end

function AutoPlayService.cleanupPlayer(_player: Player): ()
	-- Stateless per-player; loop skips unloaded/disconnected players automatically.
end

return AutoPlayService
