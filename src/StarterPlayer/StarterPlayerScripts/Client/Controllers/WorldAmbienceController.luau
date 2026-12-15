--!strict
-- Lightweight client-side ambience for the K-Pop Night Festival Collectors Plaza.
-- Animates ONLY the central hero photocard monument (gentle vertical hover + subtle yaw sway)
-- and its subtle orbital ring, while keeping all 5 Plaza ProximityPrompt bindings intact.

local CollectionService = game:GetService("CollectionService")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))

export type AmbienceCallbacks = {
	onOpenShop: () -> (),
	onOpenBinder: () -> (),
	onOpenWheel: (() -> ())?,
	onOpenCraft: (() -> ())?,
	onOpenQuests: (() -> ())?,
}

type FloatKind = "monument" | "ring"

type FloatEntry = {
	instance: Instance,
	baseCF: CFrame,
	kind: FloatKind,
	phase: number,
	speed: number,
}

local WorldAmbienceController = {}

local _trove: any = nil
local _entries: { [Instance]: FloatEntry } = {}
local _promptConns: { [Instance]: RBXScriptConnection } = {}
local _elapsed = 0

local function getInitialCFrame(inst: Instance): CFrame?
	if inst:IsA("Model") then
		return inst:GetPivot()
	elseif inst:IsA("BasePart") then
		return inst.CFrame
	end
	return nil
end

local function applyCFrame(inst: Instance, cf: CFrame): ()
	if inst:IsA("Model") then
		inst:PivotTo(cf)
	elseif inst:IsA("BasePart") then
		inst.CFrame = cf
	end
end

local function registerFloat(inst: Instance, kind: FloatKind): ()
	if _entries[inst] then
		return
	end
	local baseCF = getInitialCFrame(inst)
	if not baseCF then
		return
	end
	local phaseAttr = inst:GetAttribute("PhaseOffset")
	local ringIdx = inst:GetAttribute("RingIndex")
	local phase = if type(phaseAttr) == "number" then phaseAttr elseif type(ringIdx) == "number" then ringIdx * 1.4 else 0
	local speed = if kind == "monument" then 0.42 else (if ringIdx == 2 then -0.18 else 0.22)
	_entries[inst] = {
		instance = inst,
		baseCF = baseCF,
		kind = kind,
		phase = phase,
		speed = speed,
	}
end

local function unregisterFloat(inst: Instance): ()
	_entries[inst] = nil
end

local function bindPrompt(inst: Instance, callback: () -> ()): ()
	if not inst:IsA("ProximityPrompt") or _promptConns[inst] then
		return
	end
	_promptConns[inst] = inst.Triggered:Connect(function()
		callback()
	end)
end

local function unbindPrompt(inst: Instance): ()
	local conn = _promptConns[inst]
	if conn then
		conn:Disconnect()
		_promptConns[inst] = nil
	end
end

function WorldAmbienceController.init(callbacks: AmbienceCallbacks): ()
	if _trove then
		return
	end
	_trove = Trove.new()
	_elapsed = 0

	local tagMap: { { tag: string, kind: FloatKind } } = {
		{ tag = "FloatingMonument", kind = "monument" },
		{ tag = "FloatingRing", kind = "ring" },
	}

	for _, item in tagMap do
		for _, inst in CollectionService:GetTagged(item.tag) do
			registerFloat(inst, item.kind)
		end
		_trove:Connect(CollectionService:GetInstanceAddedSignal(item.tag), function(inst: Instance)
			registerFloat(inst, item.kind)
		end)
		_trove:Connect(CollectionService:GetInstanceRemovedSignal(item.tag), unregisterFloat)
	end

	local promptBindings: { { tag: string, callback: (() -> ())? } } = {
		{ tag = "PlazaShopPrompt", callback = callbacks.onOpenShop },
		{ tag = "PlazaBinderPrompt", callback = callbacks.onOpenBinder },
		{ tag = "PlazaWheelPrompt", callback = callbacks.onOpenWheel },
		{ tag = "PlazaCraftPrompt", callback = callbacks.onOpenCraft },
		{ tag = "PlazaQuestsPrompt", callback = callbacks.onOpenQuests },
	}

	for _, binding in promptBindings do
		local cb = binding.callback
		if cb then
			for _, inst in CollectionService:GetTagged(binding.tag) do
				bindPrompt(inst, cb)
			end
			_trove:Connect(CollectionService:GetInstanceAddedSignal(binding.tag), function(inst: Instance)
				bindPrompt(inst, cb)
			end)
			_trove:Connect(CollectionService:GetInstanceRemovedSignal(binding.tag), unbindPrompt)
		end
	end

	_trove:Connect(RunService.Heartbeat, function(dt: number)
		if GuiService.ReducedMotionEnabled then
			-- 2.03-preview: Reduced Motion keeps floating monuments/beacons still.
			return
		end
		_elapsed += dt
		local t = _elapsed
		for _, entry in _entries do
			if entry.instance.Parent then
				if entry.kind == "monument" then
					-- Gentle slow vertical hover + subtle slow yaw sway keeping idol artwork facing spawn
					local bob = math.sin(t * 1.05 + entry.phase) * 0.42
					local yaw = math.sin(t * entry.speed + entry.phase) * math.rad(14)
					local targetCF = (entry.baseCF + Vector3.new(0, bob, 0)) * CFrame.Angles(0, yaw, 0)
					applyCFrame(entry.instance, targetCF)
				else
					-- Subtle slow orbital drift on hero stage ring
					local bob = math.sin(t * 1.05 + entry.phase) * 0.24
					local targetCF = (entry.baseCF + Vector3.new(0, bob, 0)) * CFrame.Angles(0, t * entry.speed, 0)
					applyCFrame(entry.instance, targetCF)
				end
			end
		end
	end)
end

function WorldAmbienceController.destroy(): ()
	if _trove then
		_trove:Clean()
		_trove = nil
	end
	table.clear(_entries)
	for inst, conn in _promptConns do
		conn:Disconnect()
		_promptConns[inst] = nil
	end
end

return WorldAmbienceController
