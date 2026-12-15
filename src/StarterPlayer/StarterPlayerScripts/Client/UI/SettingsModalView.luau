--!strict
-- Player Settings modal for Kpop Cards (AutoCollect, AutoEquipBest, AutoSkip, SFX Mute, + client-only Holo Shine).
-- Sends UpdateSetting intents through StateController for persisted settings; Holo Shine is client-only (no DataStore write).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local CardRenderer = require(script.Parent:WaitForChild("CardRenderer"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

type SettingEntry = {
	key: string,
	label: string,
	desc: string,
	passKey: string?,
	clientOnly: boolean?,
}

local SETTINGS: { SettingEntry } = {
	{ key = "tradeOptIn", label = "Aceitar trocas (Opt-in)", desc = "Permite enviar e receber convites de troca de cartas gratuitas.", passKey = nil },
	{ key = "holoShine", label = "Brilho Holo (Reflexo)", desc = "Liga ou desliga o reflexo prismático nas cartas Holo.", passKey = nil, clientOnly = true },
	{ key = "autoCollect", label = "Auto-Collect Cash", desc = "Automatically collects plot earnings.", passKey = "AutoCollect" },
	{ key = "autoEquipBest", label = "Auto-Equip Best", desc = "Equips stronger pulled cards automatically.", passKey = "AutoEquipBest" },
	{ key = "autoSkip", label = "Auto-Skip Pack Reveal", desc = "Skips pack reveal animation for rapid pulling.", passKey = "AutoSkip" },
	{ key = "sfxMuted", label = "Mute Sound Effects", desc = "Mutes UI and VFX client sound effects.", passKey = nil },
}

local SettingsModalView = {}

local _trove: any = nil
local _state: any = nil
local _shell: UIHelpers.ModalShell? = nil
local _toggleBtns: { [string]: TextButton } = {}

local function refresh(): ()
	local snap = if _state then _state.getSnapshot() else nil
	local settings = if snap then (snap.settings :: { [string]: any }) else nil
	local ent = if snap then (snap.entitlements :: { [string]: any }) else nil
	for _, entry in SETTINGS do
		local btn = _toggleBtns[entry.key]
		if btn then
			if entry.clientOnly and entry.key == "holoShine" then
				local on = CardRenderer.isHoloShineEnabled()
				btn.Text = if on then "ON" else "OFF"
				btn.BackgroundColor3 = if on
					then UIHelpers.rgbToColor3(UITheme.COLORS.success)
					else UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
				btn.TextColor3 = if on
					then Color3.fromRGB(16, 18, 28)
					else UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
			elseif snap then
				local unlocked = entry.passKey == nil or (ent ~= nil and ent[entry.passKey] == true)
				local on = settings ~= nil and settings[entry.key] == true
				if not unlocked then
					btn.Text = "PASS REQ"
					btn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
					btn.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textMuted)
				elseif on then
					btn.Text = "ON"
					btn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.success)
					btn.TextColor3 = Color3.fromRGB(16, 18, 28)
				else
					btn.Text = "OFF"
					btn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
					btn.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
				end
			end
		end
	end
end

function SettingsModalView.init(stateController: any): ()
	_state = stateController
	_trove = Trove.new()

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local shell = UIHelpers.createModalShell(playerGui, "KpopSettingsGui", "Settings", UITheme.Z_INDEX.modal, function()
		SettingsModalView.close()
	end)
	local lim = shell.panel:FindFirstChildOfClass("UISizeConstraint")
	if lim then
		lim.MaxSize = Vector2.new(520, 460)
	end
	_shell = shell
	_trove:Add(shell.gui)

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "SettingsScroll"
	scroll.Size = UDim2.fromScale(1, 1)
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.ScrollBarThickness = 4
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Parent = shell.content

	local list = Instance.new("UIListLayout")
	list.Padding = UDim.new(0, 8)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = scroll

	for i, entry in SETTINGS do
		local row = Instance.new("Frame")
		row.Size = UDim2.new(1, -4, 0, 62)
		row.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
		row.BorderSizePixel = 0
		row.LayoutOrder = i
		row.Parent = scroll
		UIHelpers.addCorner(row, UITheme.RADIUS.md)
		UIHelpers.addPadding(row, 8, 12, 8, 12)

		UIHelpers.createLabel(row, entry.label, UDim2.new(1, -110, 0, 22), UITheme.TEXT_SIZES.sm, "heading")
		local d = UIHelpers.createLabel(row, entry.desc, UDim2.new(1, -110, 0, 22), UITheme.TEXT_SIZES.xs, "body", UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
		d.Position = UDim2.fromOffset(0, 24)
		d.TextWrapped = true

		local btn = UIHelpers.createButton({
			parent = row,
			text = "OFF",
			size = UDim2.fromOffset(96, 44),
			position = UDim2.fromScale(1, 0.5),
			anchorPoint = Vector2.new(1, 0.5),
			onClick = function()
				if entry.clientOnly and entry.key == "holoShine" then
					CardRenderer.setHoloShineEnabled(not CardRenderer.isHoloShineEnabled())
					refresh()
					return
				end
				local snap = _state.getSnapshot()
				if not snap then
					return
				end
				local ent = snap.entitlements :: { [string]: any }
				if entry.passKey and (not ent or ent[entry.passKey] ~= true) then
					return
				end
				local current = (snap.settings :: any)[entry.key] == true
				_state.setLocalSetting(entry.key, not current)
			end,
		})
		_toggleBtns[entry.key] = btn
	end

	-- Verifiable release identifier (display-only; no persistence or gameplay impact)
	local releaseTag = ReplicatedStorage:GetAttribute("ReleaseVersion")
	local versionText = "K-Pop Photocards · Release " .. (if type(releaseTag) == "string" and #releaseTag > 0 then releaseTag else "2.03-preview")
	local versionLabel = UIHelpers.createLabel(
		scroll,
		versionText,
		UDim2.new(1, -4, 0, 22),
		UITheme.TEXT_SIZES.xs,
		"mono",
		UIHelpers.rgbToColor3(UITheme.COLORS.textMuted)
	)
	versionLabel.Name = "ReleaseVersionLabel"
	versionLabel.TextXAlignment = Enum.TextXAlignment.Center
	versionLabel.LayoutOrder = #SETTINGS + 1

	_trove:Add(CardRenderer.onHoloShineChanged(refresh))
	_trove:Add(_state.subscribe("settings", refresh))
	_trove:Add(_state.subscribe("entitlements", refresh))
	_trove:Add(_state.subscribe("snapshot", refresh))
end

function SettingsModalView.open(): ()
	if _shell then
		_shell.gui.Enabled = true
		refresh()
	end
end

function SettingsModalView.close(): ()
	if _shell then
		_shell.gui.Enabled = false
	end
end

function SettingsModalView.isOpen(): boolean
	return _shell ~= nil and _shell.gui.Enabled
end

function SettingsModalView.destroy(): ()
	if _trove then
		_trove:Clean()
		_trove = nil
	end
end

return SettingsModalView
