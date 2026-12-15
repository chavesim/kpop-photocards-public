--!strict
-- Client networking gateway for Kpop Cards.
-- Connects to ReplicatedStorage.KpopCardsRemotes and dispatches ServerState / VfxEvent signals.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))

export type ClientSnapshot = Types.ClientSnapshot
type Callback = (any) -> ()

local NetController = {}

local _initialized = false
local _trove: any = nil
local _clientIntent: RemoteEvent? = nil
local _serverState: RemoteEvent? = nil
local _vfxEvent: UnreliableRemoteEvent? = nil
local _getSnapshot: RemoteFunction? = nil

local _stateListeners: { [string]: { Callback } } = {}
local _vfxListeners: { [string]: { Callback } } = {}

local function dispatch(map: { [string]: { Callback } }, eventType: string, payload: any): ()
	local list = map[eventType]
	if list then
		for _, fn in table.clone(list) do
			task.spawn(fn, payload)
		end
	end
	local wildcard = map["*"]
	if wildcard then
		for _, fn in table.clone(wildcard) do
			task.spawn(fn, eventType, payload)
		end
	end
end

local function subscribe(map: { [string]: { Callback } }, eventType: string, callback: Callback): () -> ()
	local list = map[eventType]
	if not list then
		list = {}
		map[eventType] = list
	end
	table.insert(list, callback)

	local disconnected = false
	return function()
		if disconnected then
			return
		end
		disconnected = true
		local current = map[eventType]
		if not current then
			return
		end
		local idx = table.find(current, callback)
		if idx then
			table.remove(current, idx)
		end
	end
end

function NetController.init(): ()
	if _initialized then
		return
	end
	_initialized = true
	_trove = Trove.new()

	local folder = ReplicatedStorage:WaitForChild(Remotes.Names.Folder, 20)
	if not folder then
		warn("[NetController] Timed out waiting for KpopCardsRemotes folder")
		return
	end

	local clientIntent = folder:WaitForChild(Remotes.Names.ClientIntent, 10)
	local serverState = folder:WaitForChild(Remotes.Names.ServerState, 10)
	local vfxEvent = folder:WaitForChild(Remotes.Names.VfxEvent, 10)
	local getSnapshot = folder:WaitForChild(Remotes.Names.GetSnapshot, 10)

	if clientIntent and clientIntent:IsA("RemoteEvent") then
		_clientIntent = clientIntent
	end
	if serverState and serverState:IsA("RemoteEvent") then
		_serverState = serverState
		_trove:Connect(serverState.OnClientEvent, function(stateType: any, payload: any)
			if type(stateType) ~= "string" then
				return
			end
			dispatch(_stateListeners, stateType, payload)
		end)
	end
	if vfxEvent and vfxEvent:IsA("UnreliableRemoteEvent") then
		_vfxEvent = vfxEvent
		_trove:Connect(vfxEvent.OnClientEvent, function(vfxType: any, payload: any)
			if type(vfxType) ~= "string" then
				return
			end
			dispatch(_vfxListeners, vfxType, payload)
		end)
	end
	if getSnapshot and getSnapshot:IsA("RemoteFunction") then
		_getSnapshot = getSnapshot
	end
end

function NetController.requestSnapshot(): ClientSnapshot?
	local fn = _getSnapshot
	if not fn then
		return nil
	end
	local ok, result = pcall(function()
		return fn:InvokeServer()
	end)
	if not ok then
		warn("[NetController] GetSnapshot failed:", result)
		return nil
	end
	if type(result) == "table" then
		return result :: ClientSnapshot
	end
	return nil
end

function NetController.sendIntent(intentType: string, payload: { [string]: any }?): ()
	local remote = _clientIntent
	if not remote then
		warn("[NetController] ClientIntent remote unavailable for:", intentType)
		return
	end
	local body: { [string]: any } = payload or {}
	local valid, err = Remotes.validateClientIntent(intentType, body)
	if not valid then
		warn(string.format("[NetController] Blocked invalid intent '%s': %s", intentType, tostring(err)))
		return
	end
	remote:FireServer(intentType, body)
end

function NetController.onState(stateType: string, callback: Callback): () -> ()
	return subscribe(_stateListeners, stateType, callback)
end

function NetController.onVfx(vfxType: string, callback: Callback): () -> ()
	return subscribe(_vfxListeners, vfxType, callback)
end

function NetController.destroy(): ()
	if _trove then
		_trove:Clean()
		_trove = nil
	end
	table.clear(_stateListeners)
	table.clear(_vfxListeners)
	_initialized = false
end

return NetController
