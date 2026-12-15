--!strict
-- Zero-cost native Roblox AnalyticsService wrapper with Studio/offline pcall safety
-- and compact in-memory ring buffer for the Director AI Triage Bundle.

local AnalyticsService: AnalyticsService? = nil
do
	local ok, svc = pcall(function()
		return game:GetService("AnalyticsService")
	end)
	if ok then
		AnalyticsService = svc :: AnalyticsService
	end
end

export type RecentEventRecord = {
	ts: number,
	category: string,
	event: string,
	userId: number?,
	fields: { [string]: any }?,
}

local MAX_RING_SIZE = 60

local _initialized = false
local _ring: { RecentEventRecord } = {}
local _ringCursor = 0
local _eventCounts: { [string]: number } = {}
local _playerPlatform: { [number]: string } = {}
local _onboardingSent: { [number]: { [number]: boolean } } = {}

local ERROR_EVENTS: { [string]: boolean } = {
	AssetBroken = true,
	ReceiptFailed = true,
	DataSaveFail = true,
	ExploitStrike = true,
	EconomyAnomaly = true,
}

local function sanitizeFields(fields: { [string]: any }?): { [string]: any }?
	if type(fields) ~= "table" then
		return nil
	end
	local out: { [string]: any } = {}
	local count = 0
	for k, v in fields do
		count += 1
		if count > 12 then
			break
		end
		local key = tostring(k)
		local vt = type(v)
		if vt == "string" then
			out[key] = if #v > 120 then string.sub(v, 1, 120) else v
		elseif vt == "number" then
			if v == v and v ~= math.huge and v ~= -math.huge then
				out[key] = v
			else
				out[key] = "non_finite"
			end
		elseif vt == "boolean" then
			out[key] = v
		else
			out[key] = tostring(v)
		end
	end
	return out
end

local function buildRobloxCustomFields(fields: { [string]: any }?): { [string]: any }?
	if not fields then
		return nil
	end
	local custom: { [string]: any } = {}
	local slot = 1
	for k, v in fields do
		if slot > 3 then
			break
		end
		local slotKey = string.format("CustomField0%d", slot)
		custom[slotKey] = string.format("%s=%s", tostring(k), tostring(v))
		slot += 1
	end
	return if slot > 1 then custom else nil
end

local function pushRing(category: string, eventName: string, userId: number?, fields: { [string]: any }?): ()
	_ringCursor = (_ringCursor % MAX_RING_SIZE) + 1
	_ring[_ringCursor] = {
		ts = DateTime.now().UnixTimestamp,
		category = category,
		event = eventName,
		userId = userId,
		fields = sanitizeFields(fields),
	}
	_eventCounts[eventName] = (_eventCounts[eventName] or 0) + 1
end

local AnalyticsTracker = {}

function AnalyticsTracker.init(): ()
	if _initialized then
		return
	end
	_initialized = true
end

function AnalyticsTracker.setPlayerPlatform(player: Player, platform: string): ()
	if not player then
		return
	end
	local normalized = if platform == "Mobile" or platform == "Tablet" or platform == "Desktop"
		then platform
		else "Unknown"
	_playerPlatform[player.UserId] = normalized
end

function AnalyticsTracker.getPlayerPlatform(player: Player): string
	return _playerPlatform[player.UserId] or "Unknown"
end

function AnalyticsTracker.logEconomy(
	player: Player,
	flowType: "Source" | "Sink",
	currency: string,
	amount: number,
	balance: number,
	transactionType: string,
	sku: string?
): ()
	if not player then
		return
	end
	if type(amount) ~= "number" or amount ~= amount or amount == math.huge or amount == -math.huge then
		AnalyticsTracker.logCustom(player, "EconomyAnomaly", {
			reason = "non_finite_amount",
			transactionType = transactionType,
		})
		return
	end

	local absAmount = math.abs(amount)
	local safeBalance = if type(balance) == "number" and balance == balance and balance ~= math.huge then balance else 0

	local svc = AnalyticsService
	if svc then
		pcall(function()
			local flowEnum = if flowType == "Sink"
				then Enum.AnalyticsEconomyFlowType.Sink
				else Enum.AnalyticsEconomyFlowType.Source
			svc:LogEconomyEvent(player, flowEnum, currency, absAmount, safeBalance, transactionType, sku)
		end)
	end
end

function AnalyticsTracker.logOnboardingStep(
	player: Player,
	stepNum: number,
	stepName: string,
	platformOverride: string?
): ()
	if not player or type(stepNum) ~= "number" then
		return
	end
	local uid = player.UserId
	local seen = _onboardingSent[uid]
	if not seen then
		seen = {}
		_onboardingSent[uid] = seen
	end
	if seen[stepNum] then
		return
	end
	seen[stepNum] = true

	local platform = platformOverride or _playerPlatform[uid] or "Desktop"
	if platformOverride then
		AnalyticsTracker.setPlayerPlatform(player, platformOverride)
	end

	pushRing("onboarding", string.format("Step%d_%s", stepNum, stepName), uid, {
		step = stepNum,
		platform = platform,
	})

	local svc = AnalyticsService
	if svc then
		pcall(function()
			local customFields = {
				[Enum.AnalyticsCustomFieldKeys.CustomField01.Name] = platform,
			}
			svc:LogOnboardingFunnelStepEvent(player, stepNum, stepName, customFields)
		end)
	end
end

function AnalyticsTracker.logCustom(player: Player?, eventName: string, fields: { [string]: any }?): ()
	local uid = if player then player.UserId else nil
	local cleanFields = sanitizeFields(fields)
	pushRing("custom", eventName, uid, cleanFields)

	if ERROR_EVENTS[eventName] then
		warn(string.format("[AnalyticsTracker][%s] uid=%s", eventName, tostring(uid or "server")))
	end

	local svc = AnalyticsService
	if svc and player then
		pcall(function()
			local value = if cleanFields and type(cleanFields.value) == "number" then cleanFields.value else 1
			local customFields = buildRobloxCustomFields(cleanFields)
			svc:LogCustomEvent(player, eventName, value, customFields)
		end)
	end
end

function AnalyticsTracker.getRecentEvents(limit: number?): { RecentEventRecord }
	local total = #_ring
	if total == 0 then
		return {}
	end
	local count = math.min(limit or total, total)
	local out: { RecentEventRecord } = {}
	for i = 0, count - 1 do
		local idx = ((_ringCursor - 1 - i) % total) + 1
		local rec = _ring[idx]
		if rec then
			table.insert(out, rec)
		end
	end
	return out
end

function AnalyticsTracker.getEventCounts(): { [string]: number }
	return table.clone(_eventCounts)
end

function AnalyticsTracker.cleanupPlayer(player: Player): ()
	if not player then
		return
	end
	_playerPlatform[player.UserId] = nil
	_onboardingSent[player.UserId] = nil
end

return AnalyticsTracker
