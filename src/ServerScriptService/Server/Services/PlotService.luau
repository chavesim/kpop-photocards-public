--!strict
-- Server 3D Plot manager for Kpop Cards.
-- Assigns up to 8 deterministic plots around the central K-pop plaza hub, validates PlotTemplate,
-- wires CollectPad & Slot ProximityPrompts via Trove, and syncs 20 pre-allocated slot attributes
-- with ZERO :Clone()/:Destroy() churn during gameplay.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest") :: ModuleScript)
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig") :: ModuleScript)
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes") :: ModuleScript)
local EconomyRules = require(Shared:WaitForChild("Rules"):WaitForChild("EconomyRules") :: ModuleScript)
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types") :: ModuleScript)
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove") :: ModuleScript)
local PlotDecorator = require(script.Parent:WaitForChild("PlotDecorator") :: ModuleScript)

export type ProfileData = Types.ProfileData
export type SlotActionHandler = (Player, number) -> ()
export type PlotServiceDeps = {
	profileService: any,
	economyService: any,
	netService: any,
	validator: any,
}

type PlayerPlotState = {
	plotIndex: number,
	model: Model,
	spawnPart: BasePart?,
	slotParts: { [number]: BasePart },
	slotPrompts: { [number]: ProximityPrompt },
	lastCollectAt: number,
	trove: any,
}

local PLOT_RING_RADIUS = 124
local PLOT_BASE_Y = 0.5

local _deps: PlotServiceDeps? = nil
local _plotsFolder: Folder? = nil
local _template: Model? = nil
local _occupied: { [number]: Player } = {}
local _playerPlots: { [Player]: PlayerPlotState } = {}
local _slotActionHandler: SlotActionHandler? = nil

local PlotService = {}

local function getPlotCFrame(plotIndex: number): CFrame
	local angle = ((plotIndex - 1) / GameConfig.MAX_PLAYERS) * (math.pi * 2)
	local pos = Vector3.new(math.cos(angle) * PLOT_RING_RADIUS, PLOT_BASE_Y, math.sin(angle) * PLOT_RING_RADIUS)
	-- Rotate pi around Y so +Z (Spawn & CollectPad) faces inward toward the central plaza (0, y, 0).
	return CFrame.lookAt(pos, Vector3.new(0, PLOT_BASE_Y, 0)) * CFrame.Angles(0, math.pi, 0)
end

local function teleportCharacterToSpawn(player: Player, character: Model, spawnPart: BasePart?): ()
	if not spawnPart or not spawnPart.Parent then
		return
	end
	pcall(function()
		player:RequestStreamAroundAsync(spawnPart.Position, 3)
	end)
	local root = character:WaitForChild("HumanoidRootPart", 5)
	if root and root:IsA("BasePart") then
		character:PivotTo(spawnPart.CFrame + Vector3.new(0, 3.5, 0))
	end
end

local function findFreePlotIndex(): number?
	for i = 1, GameConfig.MAX_PLAYERS do
		if _occupied[i] == nil then
			return i
		end
	end
	return nil
end

local function createPrompt(parent: BasePart, action: string, obj: string, dist: number): ProximityPrompt
	local prompt = Instance.new("ProximityPrompt")
	prompt.ActionText = action
	prompt.ObjectText = obj
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = dist
	prompt.RequiresLineOfSight = false
	prompt.Parent = parent
	return prompt
end

local function bindSlotPrompt(trove: any, owner: Player, slotPart: BasePart, slotIndex: number, slotName: string): ProximityPrompt
	local prompt = createPrompt(slotPart, "Equipar melhor", slotName, 10)
	prompt.UIOffset = Vector2.new(0, 54)
	trove:Connect(prompt.Triggered, function(triggeringPlayer: Player)
		if triggeringPlayer == owner then
			if _slotActionHandler then
				_slotActionHandler(owner, slotIndex)
			end
			return
		end
		if not _deps then
			return
		end
		local defId = slotPart:GetAttribute("CardDefId")
		local mutId = slotPart:GetAttribute("MutationId")
		local rate = slotPart:GetAttribute("CashPerSec")
		local def = if type(defId) == "number" and defId > 0 then AssetManifest.getCard(defId) else nil
		local msg = if def
			then string.format("%s (%s) — $%s/s", def.title, tostring(mutId or "None"), tostring(rate or 0))
			else string.format("%s's %s is empty.", owner.DisplayName, slotName)
		_deps.netService.sendState(triggeringPlayer, Remotes.ServerStateTypes.Toast, { message = msg, level = "info" })
	end)
	return prompt
end

function PlotService.init(deps: PlotServiceDeps): ()
	_deps = deps
	local existing = Workspace:FindFirstChild("Plots")
	if existing and existing:IsA("Folder") then
		_plotsFolder = existing
	else
		local folder = Instance.new("Folder")
		folder.Name = "Plots"
		folder.Parent = Workspace
		_plotsFolder = folder
	end

	local tmpl = ServerStorage:FindFirstChild("PlotTemplate")
	if tmpl and tmpl:IsA("Model") then
		_template = tmpl
		if deps.validator and deps.validator.validate then
			local ok, errs = deps.validator.validate(tmpl)
			if not ok then
				warn("[PlotService] PlotTemplate validation errors: " .. table.concat(errs, "; "))
			end
		end
	else
		warn("[PlotService] Missing ServerStorage.PlotTemplate Model!")
	end
end

function PlotService.setSlotActionHandler(handler: SlotActionHandler): ()
	_slotActionHandler = handler
end

function PlotService.assignPlot(player: Player): number?
	local existing = _playerPlots[player]
	if existing then
		return existing.plotIndex
	end
	local tmpl, folder = _template, _plotsFolder
	local plotIndex = findFreePlotIndex()
	if not tmpl or not folder or not plotIndex then
		warn(string.format("[PlotService] Cannot assign plot for %s", player.Name))
		return nil
	end

	local trove = Trove.new()
	local clone = trove:Clone(tmpl)
	clone.Name = string.format("Plot_%02d_%d", plotIndex, player.UserId)
	clone:SetAttribute("OwnerUserId", player.UserId)
	clone:SetAttribute("OwnerName", player.DisplayName)
	clone:SetAttribute("PlotIndex", plotIndex)
	clone:PivotTo(getPlotCFrame(plotIndex))
	clone.Parent = folder
	PlotDecorator.decorate(clone, player.DisplayName, plotIndex)

	local spawnPart = clone:FindFirstChild("Spawn") :: BasePart?
	local collectPad = clone:FindFirstChild("CollectPad") :: BasePart?
	local slotsFolder = clone:FindFirstChild("Slots")
	local slotParts: { [number]: BasePart } = {}
	local slotPrompts: { [number]: ProximityPrompt } = {}

	local state: PlayerPlotState = {
		plotIndex = plotIndex,
		model = clone,
		spawnPart = spawnPart,
		slotParts = slotParts,
		slotPrompts = slotPrompts,
		lastCollectAt = 0,
		trove = trove,
	}

	if collectPad and collectPad:IsA("BasePart") then
		collectPad:SetAttribute("OwnerUserId", player.UserId)
		local function tryCollect(triggeringPlayer: Player?): ()
			local now = os.clock()
			if triggeringPlayer ~= player or now - state.lastCollectAt < GameConfig.COLLECT_PAD_COOLDOWN_SEC then
				return
			end
			state.lastCollectAt = now
			if _deps then
				_deps.economyService.collectCash(player)
			end
		end

		local collectPrompt = createPrompt(collectPad, "Collect Cash", player.DisplayName .. "'s Stage", 12)
		trove:Connect(collectPrompt.Triggered, function(triggeringPlayer: Player)
			tryCollect(triggeringPlayer)
		end)
		trove:Connect(collectPad.Touched, function(hit: BasePart)
			local character = hit.Parent
			if character then
				local touchingPlayer = Players:GetPlayerFromCharacter(character)
				if touchingPlayer == player then
					tryCollect(touchingPlayer)
				end
			end
		end)
	end

	if slotsFolder then
		for slotIndex = 1, GameConfig.SLOTS_PER_PLOT do
			local slotName = string.format("Slot_%02d", slotIndex)
			local slotPart = slotsFolder:FindFirstChild(slotName)
			if slotPart and slotPart:IsA("BasePart") then
				slotParts[slotIndex] = slotPart
				slotPart:SetAttribute("OwnerUserId", player.UserId)
				slotPrompts[slotIndex] = bindSlotPrompt(trove, player, slotPart, slotIndex, slotName)
			end
		end
	end

	trove:Connect(player.CharacterAdded, function(character: Model)
		teleportCharacterToSpawn(player, character, spawnPart)
	end)

	_occupied[plotIndex] = player
	_playerPlots[player] = state
	return plotIndex
end

function PlotService.getPlotIndex(player: Player): number?
	local state = _playerPlots[player]
	return if state then state.plotIndex else nil
end

function PlotService.teleportToPlot(player: Player): ()
	local state = _playerPlots[player]
	if state and player.Character then
		teleportCharacterToSpawn(player, player.Character, state.spawnPart)
	end
end

-- Updates attributes on all 20 pre-allocated slot parts with ZERO :Clone()/:Destroy() churn.
function PlotService.syncPlotSlots(player: Player): ()
	local deps, state = _deps, _playerPlots[player]
	local profile: ProfileData? = if deps and state then deps.profileService.getProfile(player) else nil
	if not state or not profile then
		return
	end
	for slotIndex = 1, GameConfig.SLOTS_PER_PLOT do
		local slotPart = state.slotParts[slotIndex]
		if slotPart then
			local uid = profile.equippedSlots[tostring(slotIndex)]
			local card = if uid then profile.cards[uid] else nil
			local def = if card then AssetManifest.getCard(card.defId) else nil
			local rate = if card then EconomyRules.cardCashPerSec(card, def) else 0

			slotPart:SetAttribute("OwnerUserId", player.UserId)
			slotPart:SetAttribute("CardDefId", if card then card.defId else 0)
			slotPart:SetAttribute("MutationId", if card then card.mutationId else "None")
			slotPart:SetAttribute("CardUid", if card then card.uid else "")
			slotPart:SetAttribute("CashPerSec", rate)

			local prompt = state.slotPrompts[slotIndex]
			if prompt then
				prompt.ActionText = if card then "Retirar carta" else "Equipar melhor"
				prompt.ObjectText = if card then "" else string.format("Espaço %02d", slotIndex)
			end
		end
	end
end

function PlotService.releasePlot(player: Player): ()
	local state = _playerPlots[player]
	if not state then
		return
	end
	if _occupied[state.plotIndex] == player then
		_occupied[state.plotIndex] = nil
	end
	_playerPlots[player] = nil
	state.trove:Destroy()
end

return PlotService
