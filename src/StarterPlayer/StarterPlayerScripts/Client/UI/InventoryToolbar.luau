--!strict
-- Search, filter (Group, Rarity, Mutation), sort, and bulk actions toolbar for InventoryView.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest"))
local MutationsConfig = require(Shared:WaitForChild("Config"):WaitForChild("MutationsConfig"))
local RaritiesConfig = require(Shared:WaitForChild("Config"):WaitForChild("RaritiesConfig"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

type InventorySortKey = Types.InventorySortKey
type RarityId = Types.RarityId
type MutationId = Types.MutationId

export type ToolbarHandle = {
	getFilterAndSort: () -> (Types.InventoryFilter, InventorySortKey),
	updateSummary: (owned: number, cap: number, shown: number) -> (),
}

local function buildGroupOptions(): { string }
	local out: { string } = {}
	for _, grp in AssetManifest.getGroups() do
		table.insert(out, grp)
	end
	return out
end
local GROUPS: { string } = buildGroupOptions()
local SORT_KEYS: { InventorySortKey } = { "cashPerSec", "rarity", "obtainedAt", "name" }
local SORT_LABELS: { [InventorySortKey]: string } = {
	cashPerSec = "Renda",
	rarity = "Raridade",
	obtainedAt = "Recentes",
	name = "Nome",
}

local InventoryToolbar = {}

function InventoryToolbar.build(parent: Instance, net: any, trove: any, onChanged: () -> ()): ToolbarHandle
	local groupIdx = 0
	local rarityIdx = 0
	local mutIdx = 0
	local sortIdx = 1

	local topRow = Instance.new("Frame")
	topRow.Size = UDim2.new(1, 0, 0, 46)
	topRow.BackgroundTransparency = 1
	topRow.Parent = parent

	local capLabel = UIHelpers.createLabel(topRow, "0 / 100", UDim2.new(1, -210, 1, 0), UITheme.TEXT_SIZES.sm, "heading")

	UIHelpers.createButton({
		parent = topRow,
		text = "Equipar melhores",
		size = UDim2.fromOffset(100, 44),
		textSize = 11,
		position = UDim2.new(1, -103, 0.5, 0),
		anchorPoint = Vector2.new(1, 0.5),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.success),
		textColor = Color3.fromRGB(16, 18, 28),
		onClick = function()
			net.sendIntent(Remotes.IntentTypes.EquipBest, {})
		end,
	})
	UIHelpers.createButton({
		parent = topRow,
		text = "Vender duplicatas",
		size = UDim2.fromOffset(99, 44),
		textSize = 11,
		position = UDim2.fromScale(1, 0.5),
		anchorPoint = Vector2.new(1, 0.5),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated),
		textColor = UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary),
		onClick = function()
			net.sendIntent(Remotes.IntentTypes.SellDuplicates, {})
		end,
	})

	local filterRow = Instance.new("ScrollingFrame")
	filterRow.Name = "FiltrosHorizontais"
	filterRow.BorderSizePixel = 0
	filterRow.AutomaticCanvasSize = Enum.AutomaticSize.X
	filterRow.CanvasSize = UDim2.fromOffset(0, 0)
	filterRow.ScrollingDirection = Enum.ScrollingDirection.X
	filterRow.ScrollBarThickness = 2
	filterRow.Position = UDim2.fromOffset(0, 52)
	filterRow.Size = UDim2.new(1, 0, 0, 46)
	filterRow.BackgroundTransparency = 1
	filterRow.Parent = parent
	local fLayout = Instance.new("UIListLayout")
	fLayout.FillDirection = Enum.FillDirection.Horizontal
	fLayout.Padding = UDim.new(0, 6)
	fLayout.SortOrder = Enum.SortOrder.LayoutOrder
	fLayout.Parent = filterRow

	local search = Instance.new("TextBox")
	search.Size = UDim2.fromOffset(158, 44)
	search.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	search.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	search.PlaceholderColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textMuted)
	search.PlaceholderText = "Buscar fotocard"
	search.Text = ""
	search.Font = UIHelpers.getFont("body")
	search.TextSize = UITheme.TEXT_SIZES.sm
	search.ClearTextOnFocus = false
	search.BorderSizePixel = 0
	search.Parent = filterRow
	UIHelpers.addCorner(search, UITheme.RADIUS.md)
	UIHelpers.addPadding(search, 4, 8, 4, 8)
	trove:Connect(search:GetPropertyChangedSignal("Text"), onChanged)

	local groupBtn: TextButton
	local rarityBtn: TextButton
	local mutBtn: TextButton
	local sortBtn: TextButton

	groupBtn = UIHelpers.createButton({
		parent = filterRow,
		text = "Todos os grupos",
		size = UDim2.fromOffset(116, 44),
		layoutOrder = 1,
		textSize = UITheme.TEXT_SIZES.xs,
		onClick = function()
			groupIdx = (groupIdx + 1) % (#GROUPS + 1)
			groupBtn.Text = GROUPS[groupIdx] or "Todos os grupos"
			onChanged()
		end,
	})
	rarityBtn = UIHelpers.createButton({
		parent = filterRow,
		text = "Raridade: todas",
		size = UDim2.fromOffset(116, 44),
		layoutOrder = 2,
		textSize = UITheme.TEXT_SIZES.xs,
		onClick = function()
			rarityIdx = (rarityIdx + 1) % (#RaritiesConfig.ORDERED_IDS + 1)
			rarityBtn.Text = "Raridade: " .. (if rarityIdx > 0 then RaritiesConfig.ORDERED_IDS[rarityIdx] else "todas")
			onChanged()
		end,
	})
	mutBtn = UIHelpers.createButton({
		parent = filterRow,
		text = "Mutação: todas",
		size = UDim2.fromOffset(112, 44),
		layoutOrder = 3,
		textSize = UITheme.TEXT_SIZES.xs,
		onClick = function()
			mutIdx = (mutIdx + 1) % (#MutationsConfig.ORDERED_IDS + 1)
			mutBtn.Text = "Mutação: " .. (if mutIdx > 0 then MutationsConfig.ORDERED_IDS[mutIdx] else "todas")
			onChanged()
		end,
	})
	sortBtn = UIHelpers.createButton({
		parent = filterRow,
		text = "Ordem: Renda",
		size = UDim2.fromOffset(106, 44),
		layoutOrder = 4,
		textSize = UITheme.TEXT_SIZES.xs,
		onClick = function()
			sortIdx = (sortIdx % #SORT_KEYS) + 1
			sortBtn.Text = "Ordem: " .. SORT_LABELS[SORT_KEYS[sortIdx]]
			onChanged()
		end,
	})

	return {
		getFilterAndSort = function(): (Types.InventoryFilter, InventorySortKey)
			local filter: Types.InventoryFilter = {
				query = search.Text,
				group = GROUPS[groupIdx],
				rarity = if rarityIdx > 0 then (RaritiesConfig.ORDERED_IDS[rarityIdx] :: RarityId) else nil,
				mutation = if mutIdx > 0 then (MutationsConfig.ORDERED_IDS[mutIdx] :: MutationId) else nil,
			}
			return filter, SORT_KEYS[sortIdx]
		end,
		updateSummary = function(owned: number, cap: number, shown: number): ()
			capLabel.Text = if owned == shown then string.format("%d / %d", owned, cap) else string.format("%d de %d", shown, owned)
		end,
	}
end

return InventoryToolbar
