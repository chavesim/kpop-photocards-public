--!strict
-- Global 10-minute Mutation Weather Live Events server service for Kpop Cards.
-- Rotates all Spin-a-Card mutation events (including Rare Chase Mutations) every 600s (10 min)
-- for 180s, pre-schedules the upcoming mutation so the bottom HUD timer always shows what's next,
-- and exposes active ModifierPipeline buffs & featured mutation RNG boost.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
local EventsConfig = require(Shared:WaitForChild("Config"):WaitForChild("EventsConfig") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types") :: ModuleScript)

export type Modifier = Types.Modifier
export type MutationId = Types.MutationId
export type LiveEventId = EventsConfig.LiveEventId
export type LiveEventDefinition = EventsConfig.LiveEventDefinition
export type ActiveLiveEvent = EventsConfig.ActiveLiveEvent
export type NextEventPreview = EventsConfig.NextEventPreview
export type LiveEventState = EventsConfig.LiveEventState

export type LiveEventsServiceDeps = {
	netService: any,
	economyService: any,
	profileService: any?,
}

local STATE_LIVE_EVENT_UPDATED: string = (Remotes.ServerStateTypes :: any).LiveEventUpdated or "LiveEventUpdated"

-- Weighted scheduler: standard mutation events appear steadily; rare chase mutations stay exciting
local EVENT_SCHEDULE_WEIGHTS: { [string]: number } = {
	GoldenHour = 18,
	HologramStorm = 18,
	NeonNight = 16,
	DiamondRain = 14,
	PrismSurge = 12,
	GalaxyRift = 7,
	EtherealMist = 6,
	BloodMoonEclipse = 4,
	CelestialAurora = 3,
	GlitchInvasion = 2,
}

local _deps: LiveEventsServiceDeps? = nil
local _activeEvent: ActiveLiveEvent? = nil
local _nextEventAt = 0
local _nextEventId: LiveEventId? = nil
local _lastEventId: string? = nil
local _running = false
local _loopThread: thread? = nil

local LiveEventsService = {}

local function serverNow(): number
	return DateTime.now().UnixTimestamp
end

local function cloneActiveEvent(ev: ActiveLiveEvent): ActiveLiveEvent
	return {
		id = ev.id,
		name = ev.name,
		shortLabel = ev.shortLabel,
		description = ev.description,
		cashMult = ev.cashMult,
		luckAdd = ev.luckAdd,
		featuredMutationId = ev.featuredMutationId,
		featuredMutationBoost = ev.featuredMutationBoost,
		isRare = ev.isRare,
		color = {
			r = ev.color.r,
			g = ev.color.g,
			b = ev.color.b,
		},
		startedAt = ev.startedAt,
		endsAt = ev.endsAt,
	}
end

local function buildNextPreview(eventId: LiveEventId?): NextEventPreview?
	local def = if eventId then EventsConfig.getEvent(eventId) else nil
	if not def then
		return nil
	end
	return {
		id = def.id,
		name = def.name,
		shortLabel = def.shortLabel,
		featuredMutationId = def.featuredMutationId,
		isRare = def.isRare,
		color = {
			r = def.color.r,
			g = def.color.g,
			b = def.color.b,
		},
	}
end

local function pickWeightedNextEventId(excludeId: string?): LiveEventId
	local ids = EventsConfig.LIVE_EVENT_IDS
	local candidates: { { id: LiveEventId, weight: number } } = {}
	local totalWeight = 0
	for _, id in ids do
		if id ~= excludeId or #ids <= 1 then
			local w = EVENT_SCHEDULE_WEIGHTS[id] or 10
			table.insert(candidates, { id = id, weight = w })
			totalWeight += w
		end
	end
	if totalWeight <= 0 or #candidates == 0 then
		return ids[1]
	end
	local roll = math.random() * totalWeight
	local acc = 0
	for _, entry in candidates do
		acc += entry.weight
		if roll < acc then
			return entry.id
		end
	end
	return candidates[#candidates].id
end

local function recomputeOnlineRates(): ()
	local deps = _deps
	if not deps or not deps.economyService then
		return
	end
	for _, player in Players:GetPlayers() do
		local ready = true
		if deps.profileService and deps.profileService.isLoaded then
			ready = deps.profileService.isLoaded(player) == true
		end
		if ready then
			pcall(deps.economyService.recomputeRate, player)
		end
	end
end

local function broadcastState(): ()
	local deps = _deps
	if not deps or not deps.netService then
		return
	end
	deps.netService.broadcastState(STATE_LIVE_EVENT_UPDATED, LiveEventsService.getState())
end

local function broadcastToast(message: string, level: string?): ()
	local deps = _deps
	if not deps or not deps.netService then
		return
	end
	deps.netService.broadcastState(Remotes.ServerStateTypes.Toast, {
		message = message,
		level = level or "info",
	})
end

local function endActiveEvent(now: number): ()
	local prev = _activeEvent
	if not prev then
		return
	end
	_activeEvent = nil
	if _nextEventAt <= now then
		_nextEventAt = now + math.max(60, EventsConfig.EVENT_INTERVAL_SEC - EventsConfig.EVENT_DURATION_SEC)
	end
	if not _nextEventId then
		_nextEventId = pickWeightedNextEventId(prev.id)
	end
	local nextDef = if _nextEventId then EventsConfig.getEvent(_nextEventId) else nil
	local nextName = if nextDef then nextDef.shortLabel else "Em breve"
	recomputeOnlineRates()
	broadcastState()
	broadcastToast(string.format("%s terminou! Próxima mutação: %s.", prev.name, nextName), "info")
end

local function tickScheduler(): ()
	local now = serverNow()
	local current = _activeEvent
	if current ~= nil then
		if now >= current.endsAt then
			endActiveEvent(now)
		end
		return
	end

	if _nextEventAt > 0 and now >= _nextEventAt then
		LiveEventsService.triggerEvent(_nextEventId)
	end
end

function LiveEventsService.init(deps: LiveEventsServiceDeps): ()
	_deps = deps
end

function LiveEventsService.getState(): LiveEventState
	local now = serverNow()
	local current = _activeEvent
	if current ~= nil and now >= current.endsAt then
		current = nil
	end
	if not _nextEventId then
		_nextEventId = pickWeightedNextEventId(if current then current.id else _lastEventId)
	end
	return {
		activeEvent = if current then cloneActiveEvent(current) else nil,
		nextEventAt = _nextEventAt,
		nextEvent = buildNextPreview(_nextEventId),
	}
end

function LiveEventsService.getActiveModifiers(now: number?): { Modifier }
	local current = _activeEvent
	if not current then
		return {}
	end
	local t = now or serverNow()
	if t >= current.endsAt then
		return {}
	end
	return EventsConfig.getEventModifiers(current)
end

-- Returns the currently featured mutation ID & weight boost multiplier (or nil, 1.0 when idle).
function LiveEventsService.getFeaturedMutation(now: number?): (MutationId?, number)
	local current = _activeEvent
	if not current then
		return nil, 1.0
	end
	local t = now or serverNow()
	if t >= current.endsAt then
		return nil, 1.0
	end
	if current.featuredMutationId and current.featuredMutationBoost > 1 then
		return current.featuredMutationId, current.featuredMutationBoost
	end
	return nil, 1.0
end

-- Activates a specific Live Event by id (for QA/Director) or uses the pre-scheduled next event.
function LiveEventsService.triggerEvent(eventId: string?): (boolean, ActiveLiveEvent | string)
	local def: LiveEventDefinition? = nil
	if eventId ~= nil and #eventId > 0 then
		def = EventsConfig.getEvent(eventId)
		if not def then
			return false, "invalid_event_id"
		end
	else
		local scheduled = _nextEventId or pickWeightedNextEventId(_lastEventId)
		def = EventsConfig.getEvent(scheduled)
	end

	local chosen = def :: LiveEventDefinition
	local now = serverNow()
	local endsAt = now + EventsConfig.EVENT_DURATION_SEC
	local active: ActiveLiveEvent = {
		id = chosen.id,
		name = chosen.name,
		shortLabel = chosen.shortLabel,
		description = chosen.description,
		cashMult = chosen.cashMult,
		luckAdd = chosen.luckAdd,
		featuredMutationId = chosen.featuredMutationId,
		featuredMutationBoost = chosen.featuredMutationBoost,
		isRare = chosen.isRare,
		color = {
			r = chosen.color.r,
			g = chosen.color.g,
			b = chosen.color.b,
		},
		startedAt = now,
		endsAt = endsAt,
	}

	_activeEvent = active
	_lastEventId = chosen.id
	-- Strict 10-minute cadence from event start to next event start
	_nextEventAt = math.max(endsAt + 15, now + EventsConfig.EVENT_INTERVAL_SEC)
	_nextEventId = pickWeightedNextEventId(chosen.id)

	recomputeOnlineRates()
	broadcastState()
	broadcastToast(
		string.format("%s — %s", chosen.name, chosen.description),
		if chosen.isRare then "warning" else "success"
	)

	return true, cloneActiveEvent(active)
end

function LiveEventsService.start(): ()
	if _running then
		return
	end
	_running = true

	if not _nextEventId then
		_nextEventId = pickWeightedNextEventId(nil)
	end
	if _activeEvent == nil and _nextEventAt <= 0 then
		_nextEventAt = serverNow() + EventsConfig.FIRST_EVENT_DELAY_SEC
	end
	broadcastState()

	_loopThread = task.spawn(function()
		while _running do
			task.wait(1)
			if not _running then
				break
			end
			local ok, err = pcall(tickScheduler)
			if not ok then
				warn("[LiveEventsService] Scheduler tick error: " .. tostring(err))
			end
		end
	end)
end

function LiveEventsService.stop(): ()
	_running = false
	if _loopThread then
		pcall(task.cancel, _loopThread)
		_loopThread = nil
	end
end

return LiveEventsService
