--!strict
-- Exact pack probability disclosure modal backed directly by RngRules.computeExactOdds.
-- Ensures 100% mathematical parity between displayed UI odds and server RNG rolls (PolicyService compliant).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MutationsConfig = require(Shared:WaitForChild("Config"):WaitForChild("MutationsConfig"))
local PacksConfig = require(Shared:WaitForChild("Config"):WaitForChild("PacksConfig"))
local RaritiesConfig = require(Shared:WaitForChild("Config"):WaitForChild("RaritiesConfig"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local RngRules = require(Shared:WaitForChild("Rules"):WaitForChild("RngRules"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

local ShopOddsModal = {}

local _shell: UIHelpers.ModalShell? = nil
local _scroll: ScrollingFrame? = nil

local function ensureGui(): UIHelpers.ModalShell
	if _shell then
		return _shell
	end
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local shell = UIHelpers.createModalShell(
		playerGui,
		"KpopPackOddsGui",
		"Exact Pack Odds",
		UITheme.Z_INDEX.modal + 10,
		function()
			ShopOddsModal.close()
		end
	)
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "OddsList"
	scroll.Size = UDim2.fromScale(1, 1)
	scroll.CanvasSize = UDim2.new(0, 0, 0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Parent = shell.content

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	_shell = shell
	_scroll = scroll
	return shell
end

local function addSectionHeader(parent: Instance, text: string, order: number): ()
	local lbl = UIHelpers.createLabel(
		parent,
		text,
		UDim2.new(1, 0, 0, 26),
		UITheme.TEXT_SIZES.md,
		"display",
		UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
	)
	lbl.LayoutOrder = order
end

local function addOddsRow(parent: Instance, labelText: string, pct: number, accent: Color3, order: number): ()
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -8, 0, 36)
	row.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	row.BorderSizePixel = 0
	row.LayoutOrder = order
	row.Parent = parent
	UIHelpers.addCorner(row, UITheme.RADIUS.sm)
	UIHelpers.addStroke(row, accent, 1.5, 0.35)
	UIHelpers.addPadding(row, 4, 12, 4, 12)

	UIHelpers.createLabel(row, labelText, UDim2.fromScale(0.65, 1), UITheme.TEXT_SIZES.sm, "heading", accent)

	local pctLbl = UIHelpers.createLabel(
		row,
		string.format("%.2f%%", pct),
		UDim2.fromScale(0.35, 1),
		UITheme.TEXT_SIZES.sm,
		"mono",
		UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	)
	pctLbl.Position = UDim2.fromScale(0.65, 0)
	pctLbl.TextXAlignment = Enum.TextXAlignment.Right
end

function ShopOddsModal.open(
	packId: string,
	mutationLuckMult: number,
	disabledCardIds: { [string]: boolean }?,
	featuredMutationId: any?,
	featuredMutationBoost: number?
): ()
	local pack = PacksConfig.get(packId)
	local odds = RngRules.computeExactOdds(packId, mutationLuckMult, disabledCardIds, featuredMutationId, featuredMutationBoost)
	if not pack or not odds then
		return
	end

	local shell = ensureGui()
	local scroll = _scroll
	if not scroll then
		return
	end

	shell.titleLabel.Text = pack.displayName .. " — Exact Odds"
	for _, ch in scroll:GetChildren() do
		if not ch:IsA("UIListLayout") then
			ch:Destroy()
		end
	end

	local order = 1
	local info = UIHelpers.createLabel(
		scroll,
		string.format(
			"Computed live via RngRules (Mutation Luck: %.2fx | Any Mutation: %.1f%%%s)",
			mutationLuckMult,
			odds.mutationChance * 100,
			if featuredMutationId and featuredMutationBoost and featuredMutationBoost > 1
				then string.format(" | Event: %s %.0fx", tostring(featuredMutationId), featuredMutationBoost)
				else ""
		),
		UDim2.new(1, -8, 0, 34),
		UITheme.TEXT_SIZES.xs,
		"body",
		UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
	)
	info.TextWrapped = true
	info.LayoutOrder = order
	order += 1

	addSectionHeader(scroll, "RARITY PROBABILITIES", order)
	order += 1
	for _, entry in odds.rarities do
		local def = RaritiesConfig.get(entry.id)
		local col = if def then UIHelpers.rgbToColor3(def.color) else UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
		addOddsRow(scroll, if def then def.displayName else entry.id, entry.percentage, col, order)
		order += 1
	end

	addSectionHeader(scroll, "MUTATION PROBABILITIES", order)
	order += 1
	for _, entry in odds.mutations do
		local mut = MutationsConfig.get(entry.id)
		local col = if mut and mut.id ~= "None"
			then UIHelpers.rgbToColor3(mut.tintColor)
			else UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
		local label = if mut then string.format("%s (%.2fx)", mut.displayName, mut.cashMultiplier) else entry.id
		addOddsRow(scroll, label, entry.percentage, col, order)
		order += 1
	end

	shell.gui.Enabled = true
end

function ShopOddsModal.close(): ()
	if _shell then
		_shell.gui.Enabled = false
	end
end

function ShopOddsModal.destroy(): ()
	if _shell then
		_shell.gui:Destroy()
		_shell = nil
		_scroll = nil
	end
end

return ShopOddsModal
