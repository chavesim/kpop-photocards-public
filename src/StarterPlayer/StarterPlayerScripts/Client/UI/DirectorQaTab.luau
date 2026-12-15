--!strict
-- Director Panel Tab 1: QA / Simulação (Owner-only).
-- Force Card + Mutation (GrantCard), AddCash, Sim +1h/+8h Offline, Sim Friend Boost,
-- local 10 Game Pass toggles, and "Render All Cards" PreloadAsync manifest auditor.

local ContentProvider = game:GetService("ContentProvider")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest"))
local MonetizationConfig = require(Shared:WaitForChild("Config"):WaitForChild("MonetizationConfig"))
local MutationsConfig = require(Shared:WaitForChild("Config"):WaitForChild("MutationsConfig"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

export type DirectorTabHandle = {
	frame: ScrollingFrame,
	refresh: () -> (),
}

local DirectorQaTab = {}

local function makeRow(parent: Instance, height: number, order: number): Frame
	local row = Instance.new("Frame")
	row.Size = UDim2.new(1, -8, 0, height)
	row.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	row.BorderSizePixel = 0
	row.LayoutOrder = order
	row.Parent = parent
	UIHelpers.addCorner(row, UITheme.RADIUS.md)
	UIHelpers.addPadding(row, 8, 10, 8, 10)
	return row
end

function DirectorQaTab.build(
	parent: Instance,
	sendCommand: (string, { [string]: any }?) -> (),
	net: any,
	state: any
): DirectorTabHandle
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "QaTab"
	scroll.Size = UDim2.fromScale(1, 1)
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Parent = parent

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	-- 1) Force Card + Mutation
	local totalCards = AssetManifest.getCount()
	local grantRow = makeRow(scroll, 102, 1)
	UIHelpers.createLabel(grantRow, string.format("Force Grant Card (defId 1-%d + Mutation)", totalCards), UDim2.new(1, 0, 0, 20), UITheme.TEXT_SIZES.sm, "display", UIHelpers.rgbToColor3(UITheme.COLORS.accentPink))

	local selectedDefId = 1
	local mutIdx = 1
	local mutations = MutationsConfig.ORDERED_IDS

	local defBox = Instance.new("TextBox")
	defBox.Position = UDim2.fromOffset(0, 28)
	defBox.Size = UDim2.fromOffset(80, 44)
	defBox.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
	defBox.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	defBox.Text = "1"
	defBox.PlaceholderText = string.format("1-%d", totalCards)
	defBox.Font = UIHelpers.getFont("mono")
	defBox.TextSize = UITheme.TEXT_SIZES.sm
	defBox.ClearTextOnFocus = false
	defBox.BorderSizePixel = 0
	defBox.Parent = grantRow
	UIHelpers.addCorner(defBox, UITheme.RADIUS.sm)

	local mutBtn: TextButton
	mutBtn = UIHelpers.createButton({
		parent = grantRow,
		text = "Mut: None",
		position = UDim2.fromOffset(88, 28),
		size = UDim2.fromOffset(124, 44),
		textSize = UITheme.TEXT_SIZES.xs,
		onClick = function()
			mutIdx = (mutIdx % #mutations) + 1
			mutBtn.Text = "Mut: " .. mutations[mutIdx]
		end,
	})

	UIHelpers.createButton({
		parent = grantRow,
		text = "Mod Grant",
		position = UDim2.fromOffset(220, 28),
		size = UDim2.fromOffset(120, 44),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.accentPink),
		onClick = function()
			local parsed = math.clamp(math.floor(tonumber(defBox.Text) or selectedDefId), 1, AssetManifest.getCount())
			selectedDefId = parsed
			sendCommand("ModeratorGrantCard", {
				defId = parsed,
				mutationId = mutations[mutIdx],
			})
		end,
	})

	-- 2) Economy & Offline Simulation
	local simRow = makeRow(scroll, 136, 2)
	UIHelpers.createLabel(simRow, "Cash, Offline & Friend Boost Simulators", UDim2.new(1, 0, 0, 20), UITheme.TEXT_SIZES.sm, "display", UIHelpers.rgbToColor3(UITheme.COLORS.accentGold))

	local simButtons = Instance.new("Frame")
	simButtons.Position = UDim2.fromOffset(0, 26)
	simButtons.Size = UDim2.new(1, 0, 1, -26)
	simButtons.BackgroundTransparency = 1
	simButtons.Parent = simRow
	local sGrid = Instance.new("UIGridLayout")
	sGrid.CellSize = UDim2.new(0.24, -4, 0, 44)
	sGrid.CellPadding = UDim2.fromOffset(6, 6)
	sGrid.SortOrder = Enum.SortOrder.LayoutOrder
	sGrid.Parent = simButtons

	local quickActions: { { label: string, cmd: string, args: { [string]: any }, color: Color3 } } = {
		{ label = "+$10K", cmd = "AddCash", args = { amount = 10000 }, color = UIHelpers.rgbToColor3(UITheme.COLORS.accentGold) },
		{ label = "+$250K", cmd = "AddCash", args = { amount = 250000 }, color = UIHelpers.rgbToColor3(UITheme.COLORS.accentGold) },
		{ label = "Sim +1h", cmd = "SimOffline", args = { hours = 1 }, color = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan) },
		{ label = "Sim +8h", cmd = "SimOffline", args = { hours = 8 }, color = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan) },
		{ label = "0 Friends", cmd = "SimFriends", args = { count = 0 }, color = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated) },
		{ label = "3 Friends", cmd = "SimFriends", args = { count = 3 }, color = UIHelpers.rgbToColor3(UITheme.COLORS.accentPurple) },
		{ label = "5 Friends", cmd = "SimFriends", args = { count = 5 }, color = UIHelpers.rgbToColor3(UITheme.COLORS.accentPurple) },
	}
	for i, qa in quickActions do
		UIHelpers.createButton({
			parent = simButtons,
			text = qa.label,
			size = UDim2.fromOffset(82, 44),
			bgColor = qa.color,
			textColor = if qa.cmd == "AddCash" or qa.cmd == "SimOffline"
				then Color3.fromRGB(16, 18, 28)
				else UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary),
			textSize = UITheme.TEXT_SIZES.xs,
			layoutOrder = i,
			onClick = function()
				sendCommand(qa.cmd, qa.args)
			end,
		})
	end

	-- 3) Render All Cards Asset Audit
	local auditRow = makeRow(scroll, 92, 3)
	UIHelpers.createLabel(auditRow, string.format("Visual Asset Audit (All %d Manifest Cards)", totalCards), UDim2.new(1, 0, 0, 20), UITheme.TEXT_SIZES.sm, "display", UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan))
	local auditStatus = UIHelpers.createLabel(auditRow, string.format("Idle — runs ContentProvider:PreloadAsync across all %d cards.", totalCards), UDim2.new(1, -172, 0, 44), UITheme.TEXT_SIZES.xs, "mono", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
	auditStatus.Position = UDim2.fromOffset(0, 28)
	auditStatus.TextWrapped = true

	UIHelpers.createButton({
		parent = auditRow,
		text = "Render All Cards",
		size = UDim2.fromOffset(160, 44),
		position = UDim2.new(1, 0, 0, 28),
		anchorPoint = Vector2.new(1, 0),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan),
		textColor = Color3.fromRGB(16, 18, 28),
		onClick = function()
			sendCommand("AuditAssets", {})
			auditStatus.Text = string.format("Auditing %d cards via PreloadAsync...", AssetManifest.getCount())
			task.spawn(function()
				local all = AssetManifest.getAll()
				local placeholders, okCount, brokenCount = 0, 0, 0
				local toPreload: { string } = {}
				local idToDefs: { [string]: { number } } = {}
				for _, card in all do
					if AssetManifest.isPlaceholderAsset(card.imageAssetId) then
						placeholders += 1
					else
						if not idToDefs[card.imageAssetId] then
							idToDefs[card.imageAssetId] = {}
							table.insert(toPreload, card.imageAssetId)
						end
						table.insert(idToDefs[card.imageAssetId], card.defId)
					end
				end
				if #toPreload > 0 then
					pcall(function()
						ContentProvider:PreloadAsync(toPreload, function(assetId: string, status: Enum.AssetFetchStatus)
							local defs: { number } = idToDefs[assetId] or ({} :: { number })
							if status == Enum.AssetFetchStatus.Success then
								okCount += #defs
							else
								brokenCount += #defs
								for _, defId in defs do
									if state.recordBrokenAsset(defId, assetId) then
										net.sendIntent(Remotes.IntentTypes.ReportBrokenAsset, { defId = defId, assetId = assetId })
									end
								end
							end
						end)
					end)
				end
				auditStatus.Text = string.format(
					"Done: %d OK | %d Broken | %d Placeholder (fallback active)",
					okCount,
					brokenCount,
					placeholders
				)
			end)
		end,
	})

	-- 4) Toggle All 10 V1.1 Game Passes Locally
	local passRow = makeRow(scroll, 240, 4)
	UIHelpers.createLabel(passRow, "Local Game Pass Overrides (10 V1.1 Passes)", UDim2.new(1, 0, 0, 22), UITheme.TEXT_SIZES.sm, "display", UIHelpers.rgbToColor3(UITheme.COLORS.success))

	local passGridFrame = Instance.new("Frame")
	passGridFrame.Position = UDim2.fromOffset(0, 28)
	passGridFrame.Size = UDim2.new(1, 0, 1, -28)
	passGridFrame.BackgroundTransparency = 1
	passGridFrame.Parent = passRow

	local pGrid = Instance.new("UIGridLayout")
	pGrid.CellSize = UDim2.new(0.49, -4, 0, 44)
	pGrid.CellPadding = UDim2.fromOffset(6, 6)
	pGrid.Parent = passGridFrame

	local passButtons: { [string]: TextButton } = {}
	for i, passKey in MonetizationConfig.PASS_KEYS do
		local def = MonetizationConfig.getPass(passKey)
		local btn = UIHelpers.createButton({
			parent = passGridFrame,
			text = if def then def.displayName else passKey,
			size = UDim2.fromOffset(140, 44),
			textSize = UITheme.TEXT_SIZES.xs,
			layoutOrder = i,
			onClick = function()
				local snap = state.getSnapshot()
				local current = snap ~= nil and snap.entitlements ~= nil and (snap.entitlements :: any)[passKey] == true
				sendCommand("TogglePass", { passKey = passKey, enabled = not current })
			end,
		})
		passButtons[passKey] = btn
	end

	local function refresh(): ()
		local snap = state.getSnapshot()
		local ent = if snap then (snap.entitlements :: any) else nil
		for passKey, btn in passButtons do
			local def = MonetizationConfig.getPass(passKey)
			local label = if def then def.displayName else passKey
			local on = ent ~= nil and ent[passKey] == true
			btn.Text = string.format("%s: %s", label, if on then "ON" else "OFF")
			btn.BackgroundColor3 = if on
				then UIHelpers.rgbToColor3(UITheme.COLORS.success)
				else UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
			btn.TextColor3 = if on
				then Color3.fromRGB(16, 18, 28)
				else UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
		end
	end

	return { frame = scroll, refresh = refresh }
end

return DirectorQaTab
