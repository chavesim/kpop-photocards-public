--!strict
-- Director Panel Tab 2: Emergência / Kill-Switches (Owner-only).
-- Live toggles for FreezePackOpening, DisableDevProducts, DisableOfflineClaims, MaintenanceMode,
-- plus comma-separated DisableCardIds manager.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

export type DirectorTabHandle = {
	frame: ScrollingFrame,
	refresh: () -> (),
}

local SWITCHES: { { key: string, label: string, desc: string } } = {
	{ key = "FreezePackOpening", label = "Freeze Pack Opening", desc = "Immediately blocks all cash pack openings across servers." },
	{ key = "DisableDevProducts", label = "Disable Dev Products", desc = "Blocks Robux Developer Product pack prompts safely." },
	{ key = "DisableOfflineClaims", label = "Disable Offline Claims", desc = "Pauses offline earnings payout on player join." },
	{ key = "MaintenanceMode", label = "Maintenance Mode", desc = "Displays maintenance alert and halts non-essential economy flows." },
}

local DirectorEmergencyTab = {}

local function parseDisabledIds(raw: string): { [string]: boolean }
	local map: { [string]: boolean } = {}
	for token in string.gmatch(raw, "%d+") do
		local n = tonumber(token)
		if n and n >= 1 then
			map[tostring(math.floor(n))] = true
		end
	end
	return map
end

local function formatDisabledIds(map: { [string]: boolean }?): string
	if not map then
		return ""
	end
	local nums: { number } = {}
	for k, v in map do
		if v then
			local n = tonumber(k)
			if n then
				table.insert(nums, n)
			end
		end
	end
	table.sort(nums)
	local strs: { string } = {}
	for _, n in nums do
		table.insert(strs, tostring(n))
	end
	return table.concat(strs, ", ")
end

function DirectorEmergencyTab.build(
	parent: Instance,
	sendCommand: (string, { [string]: any }?) -> (),
	state: any
): DirectorTabHandle
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "EmergencyTab"
	scroll.Size = UDim2.fromScale(1, 1)
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollBarThickness = 6
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Visible = false
	scroll.Parent = parent

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scroll

	local toggleBtns: { [string]: TextButton } = {}
	for i, sw in SWITCHES do
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, -8, 0, 64)
		row.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
		row.BorderSizePixel = 0
		row.LayoutOrder = i
		row.Parent = scroll
		UIHelpers.addCorner(row, UITheme.RADIUS.md)
		UIHelpers.addPadding(row, 8, 12, 8, 12)

		UIHelpers.createLabel(row, sw.label, UDim2.new(1, -110, 0, 22), UITheme.TEXT_SIZES.sm, "display", UIHelpers.rgbToColor3(UITheme.COLORS.danger))
		local d = UIHelpers.createLabel(row, sw.desc, UDim2.new(1, -110, 0, 22), UITheme.TEXT_SIZES.xs, "body", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
		d.Position = UDim2.fromOffset(0, 24)

		local btn = UIHelpers.createButton({
			parent = row,
			text = "OFF",
			size = UDim2.fromOffset(96, 44),
			position = UDim2.fromScale(1, 0.5),
			anchorPoint = Vector2.new(1, 0.5),
			onClick = function()
				local snap = state.getSnapshot()
				local cur = snap ~= nil and snap.killSwitches ~= nil and (snap.killSwitches :: any)[sw.key] == true
				sendCommand("SetKillSwitch", { [sw.key] = not cur })
			end,
		})
		toggleBtns[sw.key] = btn
	end

	-- DisableCardIds manager
	local cardRow = Instance.new("Frame")
	cardRow.Size = UDim2.new(1, -8, 0, 104)
	cardRow.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	cardRow.BorderSizePixel = 0
	cardRow.LayoutOrder = 10
	cardRow.Parent = scroll
	UIHelpers.addCorner(cardRow, UITheme.RADIUS.md)
	UIHelpers.addPadding(cardRow, 8, 12, 8, 12)

	UIHelpers.createLabel(cardRow, "DisableCardIds (comma-separated defIds, e.g. 12, 29)", UDim2.new(1, 0, 0, 22), UITheme.TEXT_SIZES.sm, "display", UIHelpers.rgbToColor3(UITheme.COLORS.warning))

	local idsBox = Instance.new("TextBox")
	idsBox.Position = UDim2.fromOffset(0, 32)
	idsBox.Size = UDim2.new(1, -206, 0, 44)
	idsBox.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
	idsBox.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	idsBox.PlaceholderText = "None (e.g. 5, 29)"
	idsBox.Text = ""
	idsBox.Font = UIHelpers.getFont("mono")
	idsBox.TextSize = UITheme.TEXT_SIZES.sm
	idsBox.ClearTextOnFocus = false
	idsBox.BorderSizePixel = 0
	idsBox.Parent = cardRow
	UIHelpers.addCorner(idsBox, UITheme.RADIUS.sm)
	UIHelpers.addPadding(idsBox, 4, 8, 4, 8)

	UIHelpers.createButton({
		parent = cardRow,
		text = "Apply",
		size = UDim2.fromOffset(96, 44),
		position = UDim2.new(1, -102, 0, 32),
		anchorPoint = Vector2.new(1, 0),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.warning),
		textColor = Color3.fromRGB(16, 18, 28),
		onClick = function()
			sendCommand("SetKillSwitch", { DisableCardIds = parseDisabledIds(idsBox.Text) })
		end,
	})
	UIHelpers.createButton({
		parent = cardRow,
		text = "Clear",
		size = UDim2.fromOffset(96, 44),
		position = UDim2.new(1, 0, 0, 32),
		anchorPoint = Vector2.new(1, 0),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated),
		onClick = function()
			idsBox.Text = ""
			sendCommand("SetKillSwitch", { DisableCardIds = {} })
		end,
	})

	local function refresh(): ()
		local snap = state.getSnapshot()
		local ks = if snap then (snap.killSwitches :: any) else nil
		for _, sw in SWITCHES do
			local btn = toggleBtns[sw.key]
			local active = ks ~= nil and ks[sw.key] == true
			btn.Text = if active then "ACTIVE" else "OFF"
			btn.BackgroundColor3 = if active
				then UIHelpers.rgbToColor3(UITheme.COLORS.danger)
				else UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
		end
		if ks and not idsBox:IsFocused() then
			idsBox.Text = formatDisabledIds(ks.DisableCardIds)
		end
	end

	return { frame = scroll, refresh = refresh }
end

return DirectorEmergencyTab
