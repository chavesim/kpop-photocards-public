--!strict
-- Director Panel Tab 3: Saúde / Triagem (Owner-only).
-- Displays broken assets, DataStore health, server FPS/RAM, Player Lookup (PurchaseIds & inventory),
-- audited CompensatePlayer, and 1-click "Copy AI Triage Bundle" selectable compact JSON box.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Stats = game:GetService("Stats")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

export type HealthTabHandle = {
	frame: ScrollingFrame,
	refresh: () -> (),
	onDirectorResponse: (any) -> (),
}

local DirectorHealthTab = {}

local function makeBox(parent: Instance, placeholder: string, pos: UDim2, size: UDim2): TextBox
	local box = Instance.new("TextBox")
	box.Position = pos
	box.Size = size
	box.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
	box.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	box.PlaceholderColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textMuted)
	box.PlaceholderText = placeholder
	box.Text = ""
	box.Font = UIHelpers.getFont("mono")
	box.TextSize = UITheme.TEXT_SIZES.xs
	box.ClearTextOnFocus = false
	box.BorderSizePixel = 0
	box.Parent = parent
	UIHelpers.addCorner(box, UITheme.RADIUS.sm)
	UIHelpers.addPadding(box, 4, 8, 4, 8)
	return box
end

function DirectorHealthTab.build(
	parent: Instance,
	sendCommand: (string, { [string]: any }?) -> (),
	state: any
): HealthTabHandle
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "HealthTab"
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

	-- 1) Health Summary Card
	local healthRow = Instance.new("Frame")
	healthRow.Size = UDim2.new(1, -8, 0, 96)
	healthRow.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	healthRow.BorderSizePixel = 0
	healthRow.LayoutOrder = 1
	healthRow.Parent = scroll
	UIHelpers.addCorner(healthRow, UITheme.RADIUS.md)
	UIHelpers.addPadding(healthRow, 8, 12, 8, 12)

	UIHelpers.createLabel(healthRow, "System Health & Broken Assets", UDim2.new(1, -180, 0, 22), UITheme.TEXT_SIZES.sm, "display", UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan))
	local healthSummary = UIHelpers.createLabel(healthRow, "Click 'Copy AI Triage Bundle' to fetch live server DataStore/FPS/RAM.", UDim2.new(1, -180, 0, 56), UITheme.TEXT_SIZES.xs, "mono", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
	healthSummary.Position = UDim2.fromOffset(0, 24)
	healthSummary.TextWrapped = true

	UIHelpers.createButton({
		parent = healthRow,
		text = "Copy AI Triage Bundle",
		size = UDim2.fromOffset(170, 46),
		position = UDim2.fromScale(1, 0.5),
		anchorPoint = Vector2.new(1, 0.5),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.accentPink),
		textSize = UITheme.TEXT_SIZES.xs,
		onClick = function()
			sendCommand("GetTriageBundle", {})
		end,
	})

	-- 2) Selectable AI Triage JSON Output Box
	local jsonBox = Instance.new("TextBox")
	jsonBox.Name = "TriageJsonBox"
	jsonBox.Size = UDim2.new(1, -8, 0, 118)
	jsonBox.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgOverlay)
	jsonBox.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.success)
	jsonBox.Font = UIHelpers.getFont("mono")
	jsonBox.TextSize = 11
	jsonBox.TextXAlignment = Enum.TextXAlignment.Left
	jsonBox.TextYAlignment = Enum.TextYAlignment.Top
	jsonBox.TextWrapped = true
	jsonBox.MultiLine = true
	jsonBox.TextEditable = false
	jsonBox.ClearTextOnFocus = false
	jsonBox.Text = '{"hint":"Press Copy AI Triage Bundle to generate compact JSON"}'
	jsonBox.BorderSizePixel = 0
	jsonBox.LayoutOrder = 2
	jsonBox.Parent = scroll
	UIHelpers.addCorner(jsonBox, UITheme.RADIUS.md)
	UIHelpers.addStroke(jsonBox, UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle), 1, 0.3)
	UIHelpers.addPadding(jsonBox, 6, 8, 6, 8)

	-- 3) Player Lookup & Audited Compensation
	local csRow = Instance.new("Frame")
	csRow.Size = UDim2.new(1, -8, 0, 224)
	csRow.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	csRow.BorderSizePixel = 0
	csRow.LayoutOrder = 3
	csRow.Parent = scroll
	UIHelpers.addCorner(csRow, UITheme.RADIUS.md)
	UIHelpers.addPadding(csRow, 8, 12, 8, 12)

	UIHelpers.createLabel(csRow, "Player Lookup (PurchaseIds & Inventory) + Compensate", UDim2.new(1, 0, 0, 22), UITheme.TEXT_SIZES.sm, "display", UIHelpers.rgbToColor3(UITheme.COLORS.accentGold))

	local userIdBox = makeBox(csRow, "UserId", UDim2.fromOffset(0, 26), UDim2.new(0.30, -4, 0, 44))
	UIHelpers.createButton({
		parent = csRow,
		text = "Lookup",
		position = UDim2.new(0.30, 2, 0, 26),
		size = UDim2.new(0.22, -4, 0, 44),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan),
		textColor = Color3.fromRGB(16, 18, 28),
		onClick = function()
			local uid = tonumber(userIdBox.Text)
			if uid then
				sendCommand("LookupPlayer", { userId = math.floor(uid) })
			end
		end,
	})

	local cashBox = makeBox(csRow, "Cash (5000)", UDim2.new(0.52, 4, 0, 26), UDim2.new(0.26, -6, 0, 44))
	local defBox = makeBox(csRow, "defId", UDim2.new(0.78, 4, 0, 26), UDim2.new(0.22, -4, 0, 44))
	local reasonBox = makeBox(csRow, "Audit reason (required)", UDim2.fromOffset(0, 76), UDim2.new(1, -138, 0, 44))

	UIHelpers.createButton({
		parent = csRow,
		text = "Compensate",
		position = UDim2.new(1, 0, 0, 76),
		anchorPoint = Vector2.new(1, 0),
		size = UDim2.fromOffset(130, 44),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.warning),
		textColor = Color3.fromRGB(16, 18, 28),
		onClick = function()
			local uid = tonumber(userIdBox.Text)
			if not uid then
				return
			end
			sendCommand("CompensatePlayer", {
				userId = math.floor(uid),
				cash = tonumber(cashBox.Text) or 0,
				defId = tonumber(defBox.Text),
				reason = if #reasonBox.Text > 0 then reasonBox.Text else "director_manual_comp",
			})
		end,
	})

	UIHelpers.createButton({
		parent = csRow,
		text = "Conceder VIP · 30 dias",
		position = UDim2.fromOffset(0, 126),
		size = UDim2.new(1, 0, 0, 44),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.accentPurple),
		onClick = function()
			local uid = tonumber(userIdBox.Text)
			if uid and uid > 0 and uid % 1 == 0 then
				sendCommand("GrantVip", { userId = uid })
			end
		end,
	})

	local lookupOutput = UIHelpers.createLabel(csRow, "Lookup result will appear here.", UDim2.new(1, 0, 0, 38), 11, "mono", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
	lookupOutput.Position = UDim2.fromOffset(0, 176)
	lookupOutput.TextWrapped = true

	local lastServerLine: string? = nil

	local function stringifyBrokenMap(map: { [number]: string }): { [string]: string }
		local out: { [string]: string } = {}
		for defId, assetId in map do
			out[tostring(defId)] = assetId
		end
		return out
	end

	local function refresh(): ()
		local broken = state.getBrokenAssets()
		local brokenCount = 0
		for _ in broken do
			brokenCount += 1
		end
		local okMem, memMb = pcall(function()
			return math.floor(Stats:GetTotalMemoryUsageMb())
		end)
		local clientLine = string.format("Client RAM: %s MB | Broken Assets: %d", if okMem then tostring(memMb) else "?", brokenCount)
		local serverLine = lastServerLine or "Press 'Copy AI Triage Bundle' for server FPS/RAM & DS health."
		healthSummary.Text = clientLine .. "\n" .. serverLine
	end

	local function onDirectorResponse(resp: any): ()
		if type(resp) ~= "table" then
			return
		end
		local cmd = tostring(resp.command or "")
		local data = if resp.data ~= nil then resp.data else resp

		if cmd == "GetTriageBundle" or resp.triageBundle ~= nil then
			local rawSummary = if type(resp.triageBundle) == "table"
				then resp.triageBundle
				elseif type(data) == "table" and type(data.summary) == "table" then data.summary
				elseif type(data) == "table" then data
				else { raw = data }
			local bundle: { [string]: any } = table.clone(rawSummary)
			local okMem, memMb = pcall(function()
				return math.floor(Stats:GetTotalMemoryUsageMb())
			end)
			bundle.clientRamMb = if okMem then memMb else nil
			bundle.clientBrokenAssets = stringifyBrokenMap(state.getBrokenAssets())
			local okJson, encoded = pcall(function()
				return HttpService:JSONEncode(bundle)
			end)
			if okJson then
				jsonBox.Text = encoded
				jsonBox:CaptureFocus()
				jsonBox.SelectionStart = 1
				jsonBox.CursorPosition = #encoded + 1
			end
			local srv = if type(bundle.server) == "table" then bundle.server else bundle
			local ds = if type(bundle.dataStoreHealth) == "table" then bundle.dataStoreHealth else nil
			local dsText = if ds
				then string.format("%s (L:%d/%d S:%d/%d)", tostring(ds.dataStoreState or "ok"), tonumber(ds.loadSuccess) or 0, tonumber(ds.loadFail) or 0, tonumber(ds.saveSuccess) or 0, tonumber(ds.saveFail) or 0)
				else tostring(bundle.dataStoreHealth or "ok")
			lastServerLine = string.format(
				"Server FPS: %s | RAM: %s MB | DS: %s",
				tostring(srv.fps or bundle.serverFps or "?"),
				tostring(srv.memoryMb or bundle.serverRamMb or "?"),
				dsText
			)
			refresh()
		elseif cmd == "GrantVip" then
			if type(data) ~= "table" then
				lookupOutput.Text = "Não foi possível conceder VIP."
			elseif data.error == "vip_already_active" then
				lookupOutput.Text = "Essa conta já tem uma concessão VIP ativa."
			elseif type(data.username) == "string" and type(data.expiresAt) == "number" then
				local date = os.date("!%d/%m/%Y", data.expiresAt)
				lookupOutput.Text = string.format("VIP concedido a %s até %s (UTC).", data.username, date)
			else
				lookupOutput.Text = "O jogador precisa estar neste servidor com o perfil carregado."
			end
		elseif cmd == "LookupPlayer" or cmd == "CompensatePlayer" then
			local okJson, encoded = pcall(function()
				return HttpService:JSONEncode(data)
			end)
			lookupOutput.Text = if okJson then string.sub(encoded, 1, 240) else tostring(data)
			if okJson then
				jsonBox.Text = encoded
			end
		end
	end

	return {
		frame = scroll,
		refresh = refresh,
		onDirectorResponse = onDirectorResponse,
	}
end

return DirectorHealthTab
