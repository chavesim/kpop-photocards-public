--!strict
-- Synchronized Day & Night cycle controller for Kpop Cards.
-- 2.03-preview: day ~50%, champagne golden hour ~16%, electric-blue hour ~10%, concert night ~24%
-- of every 10-minute cycle, synced across all players via
-- Workspace:GetServerTimeNow() with subtle atmospheric tinting during Mutation Events.

local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))

type LightingKeyframe = {
	hour: number,
	brightness: number,
	ambient: Color3,
	outdoorAmbient: Color3,
	colorShiftTop: Color3,
	colorShiftBottom: Color3,
	atmoColor: Color3,
	atmoDecay: Color3,
	atmoDensity: number,
	atmoHaze: number,
	bloomIntensity: number,
	saturation: number,
}

-- Full cycle = 600s (10 min), see TIME_CURVE below.
local CYCLE_DURATION_SEC = 600
-- Offset so sessions begin in cheerful bright late-morning sunshine (~10:30).
local CYCLE_PHASE_OFFSET = 0.22

-- 2.03-preview "Backstage Live" curve: shorter midday, longer champagne golden hour and
-- electric-blue hour so the festival identity reads most of the time (day ~50%, golden ~16%,
-- blue hour ~10%, night ~24%). Same 600 s server-synced cycle.
local TIME_CURVE: { { frac: number, hour: number } } = {
	{ frac = 0.00, hour = 6.6 },  -- Blue dawn
	{ frac = 0.10, hour = 9.5 },  -- Morning
	{ frac = 0.30, hour = 13.0 }, -- Short midday
	{ frac = 0.50, hour = 16.6 }, -- Afternoon -> golden
	{ frac = 0.66, hour = 18.3 }, -- Long champagne golden hour
	{ frac = 0.76, hour = 19.6 }, -- Electric-blue hour
	{ frac = 0.92, hour = 26.5 }, -- Concert night -> 02:30
	{ frac = 1.00, hour = 30.6 }, -- Wrap smoothly back to 06:36
}

local KEYFRAMES: { LightingKeyframe } = {
	{
		hour = 0.0, -- Concert night: graphite + electric blue
		brightness = 1.95,
		ambient = Color3.fromRGB(66, 76, 106),
		outdoorAmbient = Color3.fromRGB(84, 100, 138),
		colorShiftTop = Color3.fromRGB(150, 182, 255),
		colorShiftBottom = Color3.fromRGB(30, 36, 60),
		atmoColor = Color3.fromRGB(56, 76, 126),
		atmoDecay = Color3.fromRGB(18, 22, 42),
		atmoDensity = 0.19,
		atmoHaze = 1.00,
		bloomIntensity = 0.32,
		saturation = 0.10,
	},
	{
		hour = 5.5, -- Blue dawn
		brightness = 2.20,
		ambient = Color3.fromRGB(98, 104, 126),
		outdoorAmbient = Color3.fromRGB(122, 130, 154),
		colorShiftTop = Color3.fromRGB(222, 206, 190),
		colorShiftBottom = Color3.fromRGB(62, 70, 96),
		atmoColor = Color3.fromRGB(150, 160, 190),
		atmoDecay = Color3.fromRGB(70, 78, 108),
		atmoDensity = 0.18,
		atmoHaze = 0.90,
		bloomIntensity = 0.22,
		saturation = 0.10,
	},
	{
		hour = 7.4, -- Champagne morning
		brightness = 2.60,
		ambient = Color3.fromRGB(124, 128, 140),
		outdoorAmbient = Color3.fromRGB(152, 156, 170),
		colorShiftTop = Color3.fromRGB(255, 236, 208),
		colorShiftBottom = Color3.fromRGB(110, 116, 134),
		atmoColor = Color3.fromRGB(206, 206, 214),
		atmoDecay = Color3.fromRGB(126, 134, 160),
		atmoDensity = 0.16,
		atmoHaze = 0.65,
		bloomIntensity = 0.16,
		saturation = 0.11,
	},
	{
		hour = 12.0, -- Clear festival day
		brightness = 2.90,
		ambient = Color3.fromRGB(128, 136, 152),
		outdoorAmbient = Color3.fromRGB(156, 168, 188),
		colorShiftTop = Color3.fromRGB(248, 248, 250),
		colorShiftBottom = Color3.fromRGB(120, 132, 152),
		atmoColor = Color3.fromRGB(190, 208, 232),
		atmoDecay = Color3.fromRGB(112, 136, 176),
		atmoDensity = 0.15,
		atmoHaze = 0.50,
		bloomIntensity = 0.14,
		saturation = 0.11,
	},
	{
		hour = 16.5, -- Golden afternoon
		brightness = 2.70,
		ambient = Color3.fromRGB(130, 128, 136),
		outdoorAmbient = Color3.fromRGB(164, 158, 162),
		colorShiftTop = Color3.fromRGB(255, 226, 186),
		colorShiftBottom = Color3.fromRGB(110, 110, 128),
		atmoColor = Color3.fromRGB(226, 206, 178),
		atmoDecay = Color3.fromRGB(128, 118, 128),
		atmoDensity = 0.17,
		atmoHaze = 0.70,
		bloomIntensity = 0.18,
		saturation = 0.13,
	},
	{
		hour = 18.4, -- Champagne golden hour
		brightness = 2.35,
		ambient = Color3.fromRGB(116, 108, 114),
		outdoorAmbient = Color3.fromRGB(152, 136, 132),
		colorShiftTop = Color3.fromRGB(255, 206, 154),
		colorShiftBottom = Color3.fromRGB(72, 74, 100),
		atmoColor = Color3.fromRGB(230, 186, 142),
		atmoDecay = Color3.fromRGB(90, 82, 110),
		atmoDensity = 0.19,
		atmoHaze = 0.95,
		bloomIntensity = 0.26,
		saturation = 0.13,
	},
	{
		hour = 20.2, -- Electric-blue hour
		brightness = 2.05,
		ambient = Color3.fromRGB(68, 78, 110),
		outdoorAmbient = Color3.fromRGB(86, 102, 142),
		colorShiftTop = Color3.fromRGB(158, 192, 255),
		colorShiftBottom = Color3.fromRGB(34, 42, 72),
		atmoColor = Color3.fromRGB(68, 98, 170),
		atmoDecay = Color3.fromRGB(22, 30, 62),
		atmoDensity = 0.19,
		atmoHaze = 1.00,
		bloomIntensity = 0.30,
		saturation = 0.11,
	},
	{
		hour = 24.0, -- Wrap to midnight
		brightness = 1.95,
		ambient = Color3.fromRGB(66, 76, 106),
		outdoorAmbient = Color3.fromRGB(84, 100, 138),
		colorShiftTop = Color3.fromRGB(150, 182, 255),
		colorShiftBottom = Color3.fromRGB(30, 36, 60),
		atmoColor = Color3.fromRGB(56, 76, 126),
		atmoDecay = Color3.fromRGB(18, 22, 42),
		atmoDensity = 0.19,
		atmoHaze = 1.00,
		bloomIntensity = 0.32,
		saturation = 0.10,
	},
}

local DayNightController = {}

local _trove: any = nil
local _state: any = nil
local _eventTint: Color3? = nil
local _eventTintStrength = 0
local _accum = 0

local function lerpNum(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function evalCycleHour(frac: number): number
	local f = frac % 1.0
	for i = 1, #TIME_CURVE - 1 do
		local a = TIME_CURVE[i]
		local b = TIME_CURVE[i + 1]
		if f >= a.frac and f <= b.frac then
			local t = (f - a.frac) / math.max(0.0001, b.frac - a.frac)
			return lerpNum(a.hour, b.hour, t) % 24
		end
	end
	return 11.0
end

local function refreshEventTint(): ()
	if not _state then
		_eventTint = nil
		return
	end
	local snap = _state.getSnapshot()
	local liveEvent = if snap and type(snap.liveEvent) == "table" then snap.liveEvent else nil
	local active = if liveEvent and type(liveEvent.activeEvent) == "table" then liveEvent.activeEvent else nil
	if active and type(active.color) == "table" then
		local endsAt = if type(active.endsAt) == "number" then active.endsAt else 0
		if endsAt == 0 or endsAt > DateTime.now().UnixTimestamp then
			local c = active.color
			if type(c.r) == "number" and type(c.g) == "number" and type(c.b) == "number" then
				_eventTint = Color3.fromRGB(
					math.clamp(math.floor(c.r), 0, 255),
					math.clamp(math.floor(c.g), 0, 255),
					math.clamp(math.floor(c.b), 0, 255)
				)
				return
			end
		end
	end
	_eventTint = nil
end

local function applyClockHour(hour: number, dt: number): ()
	local h = hour % 24
	local k0 = KEYFRAMES[1]
	local k1 = KEYFRAMES[#KEYFRAMES]
	for i = 1, #KEYFRAMES - 1 do
		if h >= KEYFRAMES[i].hour and h <= KEYFRAMES[i + 1].hour then
			k0 = KEYFRAMES[i]
			k1 = KEYFRAMES[i + 1]
			break
		end
	end

	local span = math.max(0.001, k1.hour - k0.hour)
	local alpha = math.clamp((h - k0.hour) / span, 0, 1)

	local targetStrength = if _eventTint ~= nil then 0.25 else 0
	_eventTintStrength = lerpNum(_eventTintStrength, targetStrength, math.clamp(dt * 1.5, 0, 1))

	local ambient = k0.ambient:Lerp(k1.ambient, alpha)
	local outdoor = k0.outdoorAmbient:Lerp(k1.outdoorAmbient, alpha)
	local atmoColor = k0.atmoColor:Lerp(k1.atmoColor, alpha)
	local atmoDecay = k0.atmoDecay:Lerp(k1.atmoDecay, alpha)
	local bloom = lerpNum(k0.bloomIntensity, k1.bloomIntensity, alpha)
	local sat = lerpNum(k0.saturation, k1.saturation, alpha)

	if _eventTint and _eventTintStrength > 0.005 then
		outdoor = outdoor:Lerp(_eventTint, _eventTintStrength * 0.45)
		atmoColor = atmoColor:Lerp(_eventTint, _eventTintStrength)
		bloom = math.min(0.40, bloom + _eventTintStrength * 0.12)
	end

	Lighting.ClockTime = h
	Lighting.Brightness = lerpNum(k0.brightness, k1.brightness, alpha)
	Lighting.Ambient = ambient
	Lighting.OutdoorAmbient = outdoor
	Lighting.ColorShift_Top = k0.colorShiftTop:Lerp(k1.colorShiftTop, alpha)
	Lighting.ColorShift_Bottom = k0.colorShiftBottom:Lerp(k1.colorShiftBottom, alpha)

	local atmo = Lighting:FindFirstChildOfClass("Atmosphere")
	if atmo then
		atmo.Color = atmoColor
		atmo.Decay = atmoDecay
		atmo.Density = lerpNum(k0.atmoDensity, k1.atmoDensity, alpha)
		atmo.Haze = lerpNum(k0.atmoHaze, k1.atmoHaze, alpha)
	end

	local bloomFx = Lighting:FindFirstChildOfClass("BloomEffect")
	if bloomFx then
		bloomFx.Intensity = bloom
	end

	local colorFx = Lighting:FindFirstChildOfClass("ColorCorrectionEffect")
	if colorFx then
		colorFx.Saturation = sat
	end
end

function DayNightController.init(stateController: any): ()
	if _trove then
		return
	end
	_trove = Trove.new()
	_state = stateController
	_eventTint = nil
	_eventTintStrength = 0
	_accum = 0

	_trove:Add(_state.subscribe("liveEvent", refreshEventTint))
	_trove:Add(_state.subscribe("snapshot", refreshEventTint))
	refreshEventTint()

	local function step(dt: number): ()
		local ok, serverTime = pcall(function()
			return Workspace:GetServerTimeNow()
		end)
		local t = if ok and type(serverTime) == "number" then serverTime else os.clock()
		local cycleFrac = ((t / CYCLE_DURATION_SEC) + CYCLE_PHASE_OFFSET) % 1.0
		applyClockHour(evalCycleHour(cycleFrac), dt)
	end

	step(1)
	_trove:Connect(RunService.RenderStepped, function(dt: number)
		_accum += dt
		if _accum < 0.08 then
			return
		end
		local stepDt = _accum
		_accum = 0
		step(stepDt)
	end)
end

function DayNightController.destroy(): ()
	_state = nil
	_eventTint = nil
	_eventTintStrength = 0
	if _trove then
		_trove:Clean()
		_trove = nil
	end
end

return DayNightController
