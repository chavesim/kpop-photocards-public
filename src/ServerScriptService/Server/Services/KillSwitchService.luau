--!strict
-- Live-ops emergency Kill-Switch service synced across all servers via MessagingService.
-- Manages all 5 production kill-switches with strict owner-only publish gating.

local MessagingService = game:GetService("MessagingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared.Config.GameConfig)
local Types = require(Shared.Rules.Types)

export type KillSwitchState = Types.KillSwitchState

export type KillSwitchDeps = {
	onUpdate: ((KillSwitchState) -> ())?,
}

local _initialized = false
local _onUpdate: ((KillSwitchState) -> ())? = nil
local _subscription: RBXScriptConnection? = nil

local _state: KillSwitchState = {
	FreezePackOpening = false,
	DisableDevProducts = false,
	DisableOfflineClaims = false,
	DisableTrading = false,
	DisableCardIds = {},
	MaintenanceMode = false,
	updatedAt = 0,
}

local function cloneDisabledMap(source: { [string]: boolean }): { [string]: boolean }
	local copy: { [string]: boolean } = {}
	for k, v in source do
		if v == true then
			copy[tostring(k)] = true
		end
	end
	return copy
end

local function cloneState(): KillSwitchState
	return {
		FreezePackOpening = _state.FreezePackOpening,
		DisableDevProducts = _state.DisableDevProducts,
		DisableOfflineClaims = _state.DisableOfflineClaims,
		DisableTrading = _state.DisableTrading == true,
		DisableCardIds = cloneDisabledMap(_state.DisableCardIds),
		MaintenanceMode = _state.MaintenanceMode,
		updatedAt = _state.updatedAt,
	}
end

-- Normalizes map ({ ["5"] = true }), array ({ 5, 12 }), or CSV string ("5,12") into { [string]: boolean }.
local function normalizeDisabledCardIds(raw: any): { [string]: boolean }?
	if type(raw) == "string" then
		local map: { [string]: boolean } = {}
		for token in string.gmatch(raw, "[^,%s]+") do
			local num = tonumber(token)
			if num and num >= 1 and num == math.floor(num) then
				map[tostring(num)] = true
			end
		end
		return map
	end
	if type(raw) ~= "table" then
		return nil
	end
	local map: { [string]: boolean } = {}
	for k, v in raw :: { [any]: any } do
		if type(k) == "number" and (type(v) == "number" or type(v) == "string") then
			local num = tonumber(v)
			if num and num >= 1 and num == math.floor(num) then
				map[tostring(num)] = true
			end
		elseif (type(k) == "string" or type(k) == "number") and v == true then
			local num = tonumber(k)
			if num and num >= 1 and num == math.floor(num) then
				map[tostring(num)] = true
			end
		end
	end
	return map
end

local function applyPatchInternal(patch: { [string]: any }, timestamp: number): boolean
	local changed = false
	if type(patch.FreezePackOpening) == "boolean" and _state.FreezePackOpening ~= patch.FreezePackOpening then
		_state.FreezePackOpening = patch.FreezePackOpening
		changed = true
	end
	if type(patch.DisableDevProducts) == "boolean" and _state.DisableDevProducts ~= patch.DisableDevProducts then
		_state.DisableDevProducts = patch.DisableDevProducts
		changed = true
	end
	if type(patch.DisableOfflineClaims) == "boolean" and _state.DisableOfflineClaims ~= patch.DisableOfflineClaims then
		_state.DisableOfflineClaims = patch.DisableOfflineClaims
		changed = true
	end
	if type(patch.DisableTrading) == "boolean" and _state.DisableTrading ~= patch.DisableTrading then
		_state.DisableTrading = patch.DisableTrading
		changed = true
	end
	if type(patch.MaintenanceMode) == "boolean" and _state.MaintenanceMode ~= patch.MaintenanceMode then
		_state.MaintenanceMode = patch.MaintenanceMode
		changed = true
	end
	if patch.DisableCardIds ~= nil then
		local normalized = normalizeDisabledCardIds(patch.DisableCardIds)
		if normalized then
			_state.DisableCardIds = normalized
			changed = true
		end
	end
	if timestamp > _state.updatedAt then
		_state.updatedAt = timestamp
	end
	return changed
end

local function notifyListeners(): ()
	if _onUpdate then
		local snapshot = cloneState()
		local ok, err = pcall(_onUpdate, snapshot)
		if not ok then
			warn("[KillSwitchService] onUpdate listener error:", err)
		end
	end
end

local KillSwitchService = {}

function KillSwitchService.init(deps: KillSwitchDeps?): ()
	if deps and deps.onUpdate then
		_onUpdate = deps.onUpdate
	end
	if _initialized then
		return
	end
	_initialized = true

	if RunService:IsStudio() and game.GameId == 0 then
		return
	end

	task.spawn(function()
		local ok, connOrErr = pcall(function()
			return MessagingService:SubscribeAsync(GameConfig.KILLSWITCH_TOPIC, function(message: { Data: any, Sent: number })
				local data = message and message.Data
				if type(data) ~= "table" then
					return
				end
				local incomingTs = if type(data.updatedAt) == "number" then data.updatedAt else (message.Sent or 0)
				if incomingTs < _state.updatedAt then
					return
				end
				local changed = applyPatchInternal(data :: { [string]: any }, incomingTs)
				if changed then
					notifyListeners()
				end
			end)
		end)

		if ok then
			_subscription = connOrErr :: RBXScriptConnection?
		else
			warn("[KillSwitchService] MessagingService subscribe unavailable (Studio/offline mode):", connOrErr)
		end
	end)
end

function KillSwitchService.getState(): KillSwitchState
	return cloneState()
end

function KillSwitchService.isPackOpeningFrozen(): boolean
	return _state.FreezePackOpening or _state.MaintenanceMode
end

function KillSwitchService.areDevProductsDisabled(): boolean
	return _state.DisableDevProducts or _state.MaintenanceMode
end

function KillSwitchService.isOfflineClaimsDisabled(): boolean
	return _state.DisableOfflineClaims or _state.MaintenanceMode
end

function KillSwitchService.isCardDisabled(defId: number): boolean
	if type(defId) ~= "number" then
		return false
	end
	return _state.DisableCardIds[tostring(defId)] == true
end

function KillSwitchService.isMaintenanceMode(): boolean
	return _state.MaintenanceMode
end

function KillSwitchService.publishUpdate(actor: Player, patch: { [string]: any }): (boolean, string?)
	if not actor or not GameConfig.isOwner(actor.UserId, RunService:IsStudio(), game.CreatorId) then
		return false, "unauthorized"
	end
	if type(patch) ~= "table" then
		return false, "invalid_patch"
	end

	local now = DateTime.now().UnixTimestamp
	applyPatchInternal(patch, now)
	notifyListeners()

	if RunService:IsStudio() and game.GameId == 0 then
		return true, "applied_locally_studio_unpublished"
	end

	local snapshot = cloneState()
	local pubOk, pubErr = pcall(function()
		MessagingService:PublishAsync(GameConfig.KILLSWITCH_TOPIC, snapshot)
	end)
	if not pubOk then
		warn("[KillSwitchService] PublishAsync fallback to local server only:", pubErr)
		return true, "applied_locally_messaging_unavailable"
	end

	return true, nil
end

function KillSwitchService.shutdown(): ()
	if _subscription then
		_subscription:Disconnect()
		_subscription = nil
	end
end

return KillSwitchService
