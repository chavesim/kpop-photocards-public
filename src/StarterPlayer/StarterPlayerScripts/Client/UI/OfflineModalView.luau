--!strict
-- Welcome-back Offline Earnings modal for Kpop Cards.
-- Displays elapsed away time, capped duration (12h max), and offline cash earned on OfflineSummary.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

type OfflineEarningsResult = Types.OfflineEarningsResult

local OfflineModalView = {}

local _trove: any = nil
local _shell: UIHelpers.ModalShell? = nil
local _elapsedLabel: TextLabel? = nil
local _cappedLabel: TextLabel? = nil
local _earnedLabel: TextLabel? = nil

local function showSummary(summary: OfflineEarningsResult): ()
	if type(summary) ~= "table" or not summary.valid or (summary.earnedCash or 0) <= 0 then
		return
	end
	local shell = _shell
	if not shell then
		return
	end
	if _elapsedLabel then
		_elapsedLabel.Text = "Time Away: " .. UIHelpers.formatDuration(summary.elapsedSec or 0)
	end
	if _cappedLabel then
		local maxHrs = math.floor(GameConfig.OFFLINE_CAP_SECONDS / 3600)
		local wasCapped = (summary.elapsedSec or 0) > (summary.cappedSec or 0)
		local suffix = if wasCapped then string.format(" (Capped at %dh max)", maxHrs) else ""
		_cappedLabel.Text = "Counted Time: " .. UIHelpers.formatDuration(summary.cappedSec or 0) .. suffix
	end
	if _earnedLabel then
		_earnedLabel.Text = "+" .. UIHelpers.formatCash(summary.earnedCash or 0)
	end
	shell.gui.Enabled = true
end

function OfflineModalView.init(stateController: any): ()
	_trove = Trove.new()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local shell = UIHelpers.createModalShell(
		playerGui,
		"KpopOfflineModalGui",
		"Welcome Back!",
		UITheme.Z_INDEX.modal + 15,
		function()
			OfflineModalView.close()
		end
	)
	-- Compact modal footprint for welcome-back celebration
	local lim = shell.panel:FindFirstChildOfClass("UISizeConstraint")
	if lim then
		lim.MaxSize = Vector2.new(440, 320)
	end
	_shell = shell
	_trove:Add(shell.gui)

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	layout.VerticalAlignment = Enum.VerticalAlignment.Center
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = shell.content

	local sub = UIHelpers.createLabel(
		shell.content,
		"Your K-pop photocard stage kept earning while you were away!",
		UDim2.new(1, 0, 0, 36),
		UITheme.TEXT_SIZES.sm,
		"body",
		UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
	)
	sub.TextXAlignment = Enum.TextXAlignment.Center
	sub.TextWrapped = true
	sub.LayoutOrder = 1

	local earned = UIHelpers.createLabel(
		shell.content,
		"+$0",
		UDim2.new(1, 0, 0, 48),
		UITheme.TEXT_SIZES.hero,
		"display",
		UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
	)
	earned.TextXAlignment = Enum.TextXAlignment.Center
	earned.LayoutOrder = 2
	_earnedLabel = earned

	local elapsed = UIHelpers.createLabel(shell.content, "Time Away: 0s", UDim2.new(1, 0, 0, 22), UITheme.TEXT_SIZES.sm, "mono")
	elapsed.TextXAlignment = Enum.TextXAlignment.Center
	elapsed.LayoutOrder = 3
	_elapsedLabel = elapsed

	local capped = UIHelpers.createLabel(
		shell.content,
		"Counted Time: 0s",
		UDim2.new(1, 0, 0, 22),
		UITheme.TEXT_SIZES.xs,
		"mono",
		UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
	)
	capped.TextXAlignment = Enum.TextXAlignment.Center
	capped.LayoutOrder = 4
	_cappedLabel = capped

	UIHelpers.createButton({
		parent = shell.content,
		name = "ClaimDismissBtn",
		text = "Awesome!",
		size = UDim2.new(0.7, 0, 0, 48),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.accentPink),
		textSize = UITheme.TEXT_SIZES.md,
		layoutOrder = 5,
		onClick = function()
			OfflineModalView.close()
		end,
	})

	_trove:Add(stateController.subscribe("offlineSummary", showSummary))
	local existing = stateController.getLastOfflineSummary()
	if existing then
		showSummary(existing)
	end
end

function OfflineModalView.close(): ()
	if _shell then
		_shell.gui.Enabled = false
	end
end

function OfflineModalView.destroy(): ()
	if _trove then
		_trove:Clean()
		_trove = nil
	end
end

return OfflineModalView
