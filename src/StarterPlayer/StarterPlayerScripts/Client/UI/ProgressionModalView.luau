--!strict
-- Quests, 7-Day Daily Streak, Promo Codes, and Encore Prestige (Rebirth) modal for Kpop Cards.
-- Mobile-first layout with >=44px touch targets, persistent TextBox input, and 2-tap Rebirth confirmation.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ConfigFolder = Shared:WaitForChild("Config")
local UITheme = require(ConfigFolder:WaitForChild("UITheme"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

export type ProgressionTab = "quests" | "daily" | "codes" | "rebirth"

type DailyRewardDisplay = {
	day: number,
	label: string,
}

local DEFAULT_DAILY_REWARDS: { DailyRewardDisplay } = {
	{ day = 1, label = "$300 Cash" },
	{ day = 2, label = "$750 Cash" },
	{ day = 3, label = "Encore Pack" },
	{ day = 4, label = "$2,500 Cash" },
	{ day = 5, label = "World Tour Pack" },
	{ day = 6, label = "$8,000 Cash" },
	{ day = 7, label = "Daesang Vault" },
}

local DEFAULT_REBIRTH_COST = 50000
local REBIRTH_CASH_PCT = 25
local REBIRTH_LUCK_ADD = 0.15

local ProgressionModalView = {}

local _trove: any = nil
local _net: any = nil
local _state: any = nil
local _shell: UIHelpers.ModalShell? = nil
local _activeTab: ProgressionTab = "quests"
local _tabButtons: { [ProgressionTab]: TextButton } = {}
local _tabViews: { [ProgressionTab]: Frame } = {}

-- Quests tab refs
local _questsScroll: ScrollingFrame? = nil

-- Daily tab refs
local _dailyHeaderLbl: TextLabel? = nil
local _dailyGridFrame: Frame? = nil
local _dailyClaimBtn: TextButton? = nil
local _dailyRewards: { DailyRewardDisplay } = DEFAULT_DAILY_REWARDS

-- Codes tab refs
local _codeInput: TextBox? = nil
local _redeemedListFrame: ScrollingFrame? = nil

-- Rebirth tab refs
local _rebirthCountLbl: TextLabel? = nil
local _rebirthBonusLbl: TextLabel? = nil
local _rebirthNextLbl: TextLabel? = nil
local _rebirthCostLbl: TextLabel? = nil
local _rebirthBarFill: Frame? = nil
local _rebirthBtn: TextButton? = nil
local _rebirthConfirmUntil = 0
local _timerAccum = 0

local function getIntentName(key: string): string
	local val = (Remotes.IntentTypes :: any)[key]
	return if type(val) == "string" then val else key
end

local function loadDailyRewardsConfig(): { DailyRewardDisplay }
	local mod = ConfigFolder:FindFirstChild("ProgressionConfig")
	if mod and mod:IsA("ModuleScript") then
		local ok, cfg: any = pcall(require, mod)
		if ok and type(cfg) == "table" and type(cfg.DAILY_REWARDS) == "table" and #cfg.DAILY_REWARDS >= 7 then
			local out: { DailyRewardDisplay } = {}
			for i = 1, 7 do
				local item = cfg.DAILY_REWARDS[i]
				local fallback = DEFAULT_DAILY_REWARDS[i]
				local lbl = fallback.label
				if type(item) == "table" then
					if type(item.rewardText) == "string" and #item.rewardText > 0 then
						lbl = item.rewardText
					elseif type(item.label) == "string" and #item.label > 0 then
						lbl = item.label
					elseif type(item.cash) == "number" and item.cash > 0 then
						lbl = UIHelpers.formatCash(item.cash) .. " Cash"
					elseif type(item.packId) == "string" then
						lbl = item.packId .. " Pack"
					end
				end
				table.insert(out, { day = i, label = lbl })
			end
			return out
		end
	end
	return DEFAULT_DAILY_REWARDS
end

local function getProgression(): { [string]: any }?
	local snap = if _state then _state.getSnapshot() else nil
	if snap and type((snap :: any).progression) == "table" then
		return (snap :: any).progression
	end
	return nil
end

local function formatCountdown(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	local h = math.floor(s / 3600)
	local m = math.floor((s % 3600) / 60)
	local sec = s % 60
	if h > 0 then
		return string.format("%02d:%02d:%02d", h, m, sec)
	end
	return string.format("%02d:%02d", m, sec)
end

local function clearChildrenExceptLayout(parent: Instance): ()
	for _, ch in parent:GetChildren() do
		if not ch:IsA("UILayout") and not ch:IsA("UIPadding") then
			ch:Destroy()
		end
	end
end

local function updateTabBadges(): ()
	local prog = getProgression()
	local claimableQuests = 0
	if prog and type(prog.quests) == "table" then
		for _, q in prog.quests do
			if type(q) == "table" and q.canClaim == true and q.claimed ~= true then
				claimableQuests += 1
			end
		end
	end
	local canDaily = prog ~= nil and prog.canClaimDaily == true

	local tabMeta: { { id: ProgressionTab, text: string, color: Color3, darkText: boolean } } = {
		{
			id = "quests",
			text = if claimableQuests > 0 then string.format("Quests (%d)", claimableQuests) else "Quests",
			color = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan),
			darkText = true,
		},
		{
			id = "daily",
			text = if canDaily then "Daily ★" else "Daily",
			color = UIHelpers.rgbToColor3(UITheme.COLORS.accentGold),
			darkText = true,
		},
		{
			id = "codes",
			text = "Codes",
			color = UIHelpers.rgbToColor3(UITheme.COLORS.accentPink),
			darkText = false,
		},
		{
			id = "rebirth",
			text = "Rebirth",
			color = UIHelpers.rgbToColor3(UITheme.COLORS.accentPurple),
			darkText = false,
		},
	}

	for _, meta in tabMeta do
		local btn = _tabButtons[meta.id]
		if btn then
			local active = _activeTab == meta.id
			btn.Text = meta.text
			btn.BackgroundColor3 = if active then meta.color else UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
			btn.TextColor3 = if active and meta.darkText
				then Color3.fromRGB(16, 18, 28)
				else UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
		end
		local view = _tabViews[meta.id]
		if view then
			view.Visible = _activeTab == meta.id
		end
	end
end

local function renderQuestsTab(): ()
	local scroll = _questsScroll
	if not scroll then
		return
	end
	clearChildrenExceptLayout(scroll)

	local prog = getProgression()
	local quests: { any } = if prog and type(prog.quests) == "table" then table.clone(prog.quests) else {}

	if #quests == 0 then
		local empty = UIHelpers.createLabel(
			scroll,
			"Loading progression quests...",
			UDim2.new(1, -8, 0, 48),
			UITheme.TEXT_SIZES.sm,
			"body",
			UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
		)
		empty.TextXAlignment = Enum.TextXAlignment.Center
		return
	end

	-- Sort: claimable first, then active, then already claimed
	table.sort(quests, function(a: any, b: any)
		local aClaim = a.canClaim == true and a.claimed ~= true
		local bClaim = b.canClaim == true and b.claimed ~= true
		if aClaim ~= bClaim then
			return aClaim
		end
		local aDone = a.claimed == true
		local bDone = b.claimed == true
		if aDone ~= bDone then
			return not aDone
		end
		return tostring(a.id or "") < tostring(b.id or "")
	end)

	for idx, q in quests do
		if type(q) == "table" then
			local qId = tostring(q.id or "")
			local title = if type(q.title) == "string" then q.title else qId
			local progress = if type(q.progress) == "number" then math.max(0, q.progress) else 0
			local target = if type(q.target) == "number" then math.max(1, q.target) else 1
			local rewardText = if type(q.rewardText) == "string" then q.rewardText else "Reward"
			local claimed = q.claimed == true
			local canClaim = q.canClaim == true and not claimed

			local row = Instance.new("Frame")
			row.Name = "Quest_" .. qId
			row.Size = UDim2.new(1, -8, 0, 80)
			row.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
			row.BorderSizePixel = 0
			row.LayoutOrder = idx
			row.Parent = scroll
			UIHelpers.addCorner(row, UITheme.RADIUS.md)
			UIHelpers.addStroke(
				row,
				UIHelpers.rgbToColor3(if canClaim then UITheme.COLORS.success else UITheme.COLORS.borderSubtle),
				if canClaim then 2 else 1.2,
				if canClaim then 0.05 else 0.35
			)
			UIHelpers.addPadding(row, 8, 12, 8, 12)

			UIHelpers.createLabel(
				row,
				title,
				UDim2.new(1, -126, 0, 22),
				UITheme.TEXT_SIZES.sm,
				"heading",
				UIHelpers.rgbToColor3(if claimed then UITheme.COLORS.textMuted else UITheme.COLORS.textPrimary)
			)

			local rewardLbl = UIHelpers.createLabel(
				row,
				"Reward: " .. rewardText,
				UDim2.new(1, -126, 0, 18),
				UITheme.TEXT_SIZES.xs,
				"mono",
				UIHelpers.rgbToColor3(if claimed then UITheme.COLORS.textMuted else UITheme.COLORS.accentGold)
			)
			rewardLbl.Position = UDim2.fromOffset(0, 23)

			local barBg = Instance.new("Frame")
			barBg.Position = UDim2.fromOffset(0, 46)
			barBg.Size = UDim2.new(1, -134, 0, 10)
			barBg.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
			barBg.BorderSizePixel = 0
			barBg.Parent = row
			UIHelpers.addCorner(barBg, UITheme.RADIUS.pill)

			local ratio = math.clamp(progress / target, 0, 1)
			local barFill = Instance.new("Frame")
			barFill.Size = UDim2.fromScale(if claimed then 1 else ratio, 1)
			barFill.BackgroundColor3 = UIHelpers.rgbToColor3(if canClaim or claimed then UITheme.COLORS.success else UITheme.COLORS.accentCyan)
			barFill.BorderSizePixel = 0
			barFill.Parent = barBg
			UIHelpers.addCorner(barFill, UITheme.RADIUS.pill)

			local btnText: string
			local btnBg: Color3
			local btnTxtColor: Color3
			if claimed then
				btnText = "Claimed ✓"
				btnBg = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
				btnTxtColor = UIHelpers.rgbToColor3(UITheme.COLORS.textMuted)
			elseif canClaim then
				btnText = "Claim"
				btnBg = UIHelpers.rgbToColor3(UITheme.COLORS.success)
				btnTxtColor = Color3.fromRGB(12, 20, 16)
			else
				btnText = string.format("%d / %d", math.min(math.floor(progress), math.floor(target)), math.floor(target))
				btnBg = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
				btnTxtColor = UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
			end

			UIHelpers.createButton({
				parent = row,
				name = "ClaimQuestBtn_" .. qId,
				text = btnText,
				size = UDim2.fromOffset(112, 46),
				position = UDim2.fromScale(1, 0.5),
				anchorPoint = Vector2.new(1, 0.5),
				bgColor = btnBg,
				textColor = btnTxtColor,
				textSize = UITheme.TEXT_SIZES.sm,
				onClick = function()
					if not canClaim or not _net then
						return
					end
					_net.sendIntent(getIntentName("ClaimQuest"), { questId = qId })
				end,
			})
		end
	end
end

local function updateDailyClaimButtonOnly(): ()
	local btn = _dailyClaimBtn
	if not btn then
		return
	end
	local prog = getProgression()
	local streak = if prog and type(prog.dailyStreak) == "number" then math.max(0, math.floor(prog.dailyStreak)) else 0
	local canClaim = prog ~= nil and prog.canClaimDaily == true
	local nextAt = if prog and type(prog.nextDailyAt) == "number" then prog.nextDailyAt else 0
	local nextDay = if prog and type(prog.nextDailyDay) == "number" and prog.nextDailyDay >= 1 and prog.nextDailyDay <= 7
		then math.floor(prog.nextDailyDay)
		else ((streak % 7) + 1)

	if canClaim then
		btn.Text = string.format("★ Claim Day %d Reward", nextDay)
		btn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.success)
		btn.TextColor3 = Color3.fromRGB(12, 20, 16)
	else
		local remaining = math.max(0, nextAt - DateTime.now().UnixTimestamp)
		btn.Text = if remaining > 0
			then "Next Daily Reward in " .. formatCountdown(remaining)
			else "Daily Reward Claimed"
		btn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
		btn.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
	end
end

local function renderDailyTab(): ()
	local gridFrame = _dailyGridFrame
	if not gridFrame then
		return
	end
	clearChildrenExceptLayout(gridFrame)

	local prog = getProgression()
	local streak = if prog and type(prog.dailyStreak) == "number" then math.max(0, math.floor(prog.dailyStreak)) else 0
	local canClaim = prog ~= nil and prog.canClaimDaily == true
	local nextDay = if prog and type(prog.nextDailyDay) == "number" and prog.nextDailyDay >= 1 and prog.nextDailyDay <= 7
		then math.floor(prog.nextDailyDay)
		else ((streak % 7) + 1)
	local activeDay = if canClaim then nextDay else (if streak > 0 then (((streak - 1) % 7) + 1) else 1)
	local completedInCycle = if canClaim then (nextDay - 1) else (if streak > 0 then (((streak - 1) % 7) + 1) else 0)

	if _dailyHeaderLbl then
		_dailyHeaderLbl.Text = string.format("7-Day Login Streak  •  Current Streak: %d Day%s", streak, if streak == 1 then "" else "s")
	end

	for i = 1, 7 do
		local entry = _dailyRewards[i] or DEFAULT_DAILY_REWARDS[i]
		local isTodayClaimable = canClaim and i == activeDay
		local isDone = i <= completedInCycle

		local cell = Instance.new("Frame")
		cell.Name = "Day_" .. tostring(i)
		cell.BackgroundColor3 = if isTodayClaimable
			then UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
			else UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
		cell.BorderSizePixel = 0
		cell.LayoutOrder = i
		cell.Parent = gridFrame
		UIHelpers.addCorner(cell, UITheme.RADIUS.md)
		UIHelpers.addPadding(cell, 8, 8, 8, 8)

		local strokeColor = if isTodayClaimable
			then UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
			elseif isDone then UIHelpers.rgbToColor3(UITheme.COLORS.success)
			else UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle)
		UIHelpers.addStroke(cell, strokeColor, if isTodayClaimable then 2.4 else 1.3, if isTodayClaimable then 0 else 0.3)

		local dayLbl = UIHelpers.createLabel(
			cell,
			string.format("DAY %d", i),
			UDim2.new(1, 0, 0, 18),
			UITheme.TEXT_SIZES.xs,
			"display",
			if isTodayClaimable then UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
				elseif isDone then UIHelpers.rgbToColor3(UITheme.COLORS.success)
				else UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
		)
		dayLbl.TextXAlignment = Enum.TextXAlignment.Center

		local rewardLbl = UIHelpers.createLabel(
			cell,
			entry.label,
			UDim2.new(1, 0, 0, 34),
			UITheme.TEXT_SIZES.xs,
			"heading",
			UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
		)
		rewardLbl.Position = UDim2.fromOffset(0, 20)
		rewardLbl.TextXAlignment = Enum.TextXAlignment.Center
		rewardLbl.TextWrapped = true

		local statusStr = if isTodayClaimable then "★ READY" elseif isDone then "✓ CLAIMED" else "LOCKED"
		local statusLbl = UIHelpers.createLabel(
			cell,
			statusStr,
			UDim2.new(1, 0, 0, 16),
			11,
			"mono",
			if isTodayClaimable then UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
				elseif isDone then UIHelpers.rgbToColor3(UITheme.COLORS.success)
				else UIHelpers.rgbToColor3(UITheme.COLORS.textMuted)
		)
		statusLbl.AnchorPoint = Vector2.new(0, 1)
		statusLbl.Position = UDim2.fromScale(0, 1)
		statusLbl.TextXAlignment = Enum.TextXAlignment.Center
	end

	updateDailyClaimButtonOnly()
end

local function renderCodesListOnly(): ()
	local listFrame = _redeemedListFrame
	if not listFrame then
		return
	end
	clearChildrenExceptLayout(listFrame)

	local prog = getProgression()
	local redeemedMap = if prog and type(prog.redeemedCodes) == "table" then prog.redeemedCodes else {}
	local codes: { string } = {}
	for code, used in redeemedMap do
		if used == true then
			table.insert(codes, tostring(code))
		end
	end
	table.sort(codes)

	if #codes == 0 then
		UIHelpers.createLabel(
			listFrame,
			"No codes redeemed yet. Try KPOP2026 above!",
			UDim2.new(1, -8, 0, 34),
			UITheme.TEXT_SIZES.xs,
			"body",
			UIHelpers.rgbToColor3(UITheme.COLORS.textMuted)
		)
		return
	end

	for idx, code in codes do
		local chip = Instance.new("Frame")
		chip.Name = "Redeemed_" .. code
		chip.Size = UDim2.new(1, -8, 0, 38)
		chip.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
		chip.BorderSizePixel = 0
		chip.LayoutOrder = idx
		chip.Parent = listFrame
		UIHelpers.addCorner(chip, UITheme.RADIUS.sm)
		UIHelpers.addStroke(chip, UIHelpers.rgbToColor3(UITheme.COLORS.success), 1.2, 0.35)
		UIHelpers.addPadding(chip, 6, 12, 6, 12)

		UIHelpers.createLabel(chip, code, UDim2.fromScale(0.7, 1), UITheme.TEXT_SIZES.sm, "mono", UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary))
		local tag = UIHelpers.createLabel(chip, "✓ REDEEMED", UDim2.fromScale(0.3, 1), UITheme.TEXT_SIZES.xs, "heading", UIHelpers.rgbToColor3(UITheme.COLORS.success))
		tag.Position = UDim2.fromScale(0.7, 0)
		tag.TextXAlignment = Enum.TextXAlignment.Right
	end
end

local function updateRebirthView(): ()
	local prog = getProgression()
	local rebirths = if prog and type(prog.rebirths) == "number" then math.max(0, math.floor(prog.rebirths)) else 0
	local cost = if prog and type(prog.rebirthCost) == "number" and prog.rebirthCost > 0 then prog.rebirthCost else DEFAULT_REBIRTH_COST
	local balance = if _state then _state.getInterpolatedCash() else 0
	local canAfford = balance >= cost

	if _rebirthCountLbl then
		_rebirthCountLbl.Text = string.format("★ ENCORE PRESTIGE  •  Rebirths: %d", rebirths)
	end
	if _rebirthBonusLbl then
		_rebirthBonusLbl.Text = string.format(
			"Active Permanent Bonuses: +%d%% Cash/s  •  +%.2fx Mutation Luck",
			rebirths * REBIRTH_CASH_PCT,
			rebirths * REBIRTH_LUCK_ADD
		)
	end
	if _rebirthNextLbl then
		_rebirthNextLbl.Text = string.format(
			"Next Encore (+%d%% Cash/s & +%.2fx Luck): +%d%% Cash/s  •  +%.2fx Luck total",
			REBIRTH_CASH_PCT,
			REBIRTH_LUCK_ADD,
			(rebirths + 1) * REBIRTH_CASH_PCT,
			(rebirths + 1) * REBIRTH_LUCK_ADD
		)
	end
	if _rebirthCostLbl then
		_rebirthCostLbl.Text = string.format("Cost: %s  (Your Cash: %s)", UIHelpers.formatCash(cost), UIHelpers.formatCash(balance))
		_rebirthCostLbl.TextColor3 = UIHelpers.rgbToColor3(if canAfford then UITheme.COLORS.success else UITheme.COLORS.accentGold)
	end
	if _rebirthBarFill then
		_rebirthBarFill.Size = UDim2.fromScale(math.clamp(balance / math.max(1, cost), 0, 1), 1)
		_rebirthBarFill.BackgroundColor3 = UIHelpers.rgbToColor3(if canAfford then UITheme.COLORS.success else UITheme.COLORS.accentPurple)
	end
	if _rebirthBtn then
		local now = os.clock()
		local isArmed = canAfford and now < _rebirthConfirmUntil
		if isArmed then
			_rebirthBtn.Text = "CONFIRM ENCORE REBIRTH (TAP AGAIN)"
			_rebirthBtn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.danger)
			_rebirthBtn.TextColor3 = Color3.new(1, 1, 1)
		elseif canAfford then
			_rebirthBtn.Text = string.format("★ Perform Encore Rebirth (%s)", UIHelpers.formatCash(cost))
			_rebirthBtn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.accentPurple)
			_rebirthBtn.TextColor3 = Color3.new(1, 1, 1)
		else
			_rebirthBtn.Text = string.format("Need %s for Encore Rebirth", UIHelpers.formatCash(cost))
			_rebirthBtn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
			_rebirthBtn.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textMuted)
		end
	end
end

local function refresh(): ()
	local shell = _shell
	if not shell or not shell.gui.Enabled then
		return
	end
	updateTabBadges()
	if _activeTab == "quests" then
		renderQuestsTab()
	elseif _activeTab == "daily" then
		renderDailyTab()
	elseif _activeTab == "codes" then
		renderCodesListOnly()
	elseif _activeTab == "rebirth" then
		updateRebirthView()
	end
end

local function submitCode(): ()
	if not _codeInput or not _net then
		return
	end
	local trimmed = string.match(_codeInput.Text, "^%s*(.-)%s*$") or ""
	if #trimmed == 0 then
		return
	end
	_net.sendIntent(getIntentName("RedeemCode"), { code = string.upper(trimmed) })
	_codeInput.Text = ""
end

function ProgressionModalView.init(netController: any, stateController: any): ()
	_net = netController
	_state = stateController
	_trove = Trove.new()
	_rebirthConfirmUntil = 0
	_timerAccum = 0
	table.clear(_tabButtons)
	table.clear(_tabViews)
	_dailyRewards = loadDailyRewardsConfig()

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local shell = UIHelpers.createModalShell(playerGui, "KpopProgressionGui", "Quests & Progression", UITheme.Z_INDEX.modal, function()
		ProgressionModalView.close()
	end)
	_shell = shell
	_trove:Add(shell.gui)

	-- 4-tab bar
	local tabBar = Instance.new("Frame")
	tabBar.Name = "TabBar"
	tabBar.Size = UDim2.new(1, 0, 0, 48)
	tabBar.BackgroundTransparency = 1
	tabBar.Parent = shell.content
	local tabLayout = Instance.new("UIListLayout")
	tabLayout.FillDirection = Enum.FillDirection.Horizontal
	tabLayout.Padding = UDim.new(0, 8)
	tabLayout.Parent = tabBar

	local tabsOrder: { { id: ProgressionTab, label: string } } = {
		{ id = "quests", label = "Quests" },
		{ id = "daily", label = "Daily" },
		{ id = "codes", label = "Codes" },
		{ id = "rebirth", label = "Rebirth" },
	}
	for idx, t in tabsOrder do
		local tabId = t.id
		local btn = UIHelpers.createButton({
			parent = tabBar,
			name = "Tab_" .. tabId,
			text = t.label,
			size = UDim2.new(0.24, -4, 0, 44),
			textSize = UITheme.TEXT_SIZES.xs,
			layoutOrder = idx,
			onClick = function()
				_activeTab = tabId
				_rebirthConfirmUntil = 0
				refresh()
			end,
		})
		_tabButtons[tabId] = btn
	end

	local function makeTabFrame(name: string, id: ProgressionTab): Frame
		local frame = Instance.new("Frame")
		frame.Name = name
		frame.Position = UDim2.fromOffset(0, 56)
		frame.Size = UDim2.new(1, 0, 1, -56)
		frame.BackgroundTransparency = 1
		frame.Visible = id == _activeTab
		frame.Parent = shell.content
		_tabViews[id] = frame
		return frame
	end

	-- 1) Quests Tab
	local questsView = makeTabFrame("QuestsView", "quests")
	local qScroll = Instance.new("ScrollingFrame")
	qScroll.Name = "QuestsScroll"
	qScroll.Size = UDim2.fromScale(1, 1)
	qScroll.CanvasSize = UDim2.fromOffset(0, 0)
	qScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	qScroll.ScrollBarThickness = 6
	qScroll.BackgroundTransparency = 1
	qScroll.BorderSizePixel = 0
	qScroll.Parent = questsView
	local qLayout = Instance.new("UIListLayout")
	qLayout.Padding = UDim.new(0, 8)
	qLayout.SortOrder = Enum.SortOrder.LayoutOrder
	qLayout.Parent = qScroll
	_questsScroll = qScroll

	-- 2) Daily Tab
	local dailyView = makeTabFrame("DailyView", "daily")
	_dailyHeaderLbl = UIHelpers.createLabel(
		dailyView,
		"7-Day Login Streak  •  Current Streak: 0 Days",
		UDim2.new(1, 0, 0, 26),
		UITheme.TEXT_SIZES.md,
		"display",
		UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
	)

	local dailyScroll = Instance.new("ScrollingFrame")
	dailyScroll.Name = "DailyGridScroll"
	dailyScroll.Position = UDim2.fromOffset(0, 32)
	dailyScroll.Size = UDim2.new(1, 0, 1, -94)
	dailyScroll.CanvasSize = UDim2.fromOffset(0, 0)
	dailyScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	dailyScroll.ScrollBarThickness = 4
	dailyScroll.BackgroundTransparency = 1
	dailyScroll.BorderSizePixel = 0
	dailyScroll.Parent = dailyView

	local dailyGridWrap = Instance.new("Frame")
	dailyGridWrap.Name = "DailyGrid"
	dailyGridWrap.Size = UDim2.new(1, -6, 0, 200)
	dailyGridWrap.AutomaticSize = Enum.AutomaticSize.Y
	dailyGridWrap.BackgroundTransparency = 1
	dailyGridWrap.Parent = dailyScroll
	local dGrid = Instance.new("UIGridLayout")
	dGrid.CellSize = UDim2.new(0.24, -6, 0, 92)
	dGrid.CellPadding = UDim2.fromOffset(8, 8)
	dGrid.SortOrder = Enum.SortOrder.LayoutOrder
	dGrid.Parent = dailyGridWrap
	_dailyGridFrame = dailyGridWrap

	_dailyClaimBtn = UIHelpers.createButton({
		parent = dailyView,
		name = "ClaimDailyBtn",
		text = "★ Claim Day 1 Reward",
		size = UDim2.new(1, 0, 0, 50),
		position = UDim2.fromScale(0, 1),
		anchorPoint = Vector2.new(0, 1),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.success),
		textColor = Color3.fromRGB(12, 20, 16),
		textSize = UITheme.TEXT_SIZES.md,
		onClick = function()
			local prog = getProgression()
			if prog and prog.canClaimDaily == true and _net then
				_net.sendIntent(getIntentName("ClaimDaily"), {})
			end
		end,
	})

	-- 3) Codes Tab
	local codesView = makeTabFrame("CodesView", "codes")
	local codeCard = Instance.new("Frame")
	codeCard.Name = "CodeInputCard"
	codeCard.Size = UDim2.new(1, 0, 0, 134)
	codeCard.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	codeCard.BorderSizePixel = 0
	codeCard.Parent = codesView
	UIHelpers.addCorner(codeCard, UITheme.RADIUS.md)
	UIHelpers.addStroke(codeCard, UIHelpers.rgbToColor3(UITheme.COLORS.accentPink), 1.5, 0.25)
	UIHelpers.addPadding(codeCard, 12, 14, 12, 14)

	UIHelpers.createLabel(
		codeCard,
		"Redeem Promo Code",
		UDim2.new(1, 0, 0, 24),
		UITheme.TEXT_SIZES.md,
		"display",
		UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
	)
	local hintLbl = UIHelpers.createLabel(
		codeCard,
		"Active starter code — Try: KPOP2026",
		UDim2.new(1, 0, 0, 20),
		UITheme.TEXT_SIZES.xs,
		"mono",
		UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
	)
	hintLbl.Position = UDim2.fromOffset(0, 26)

	local codeBox = Instance.new("TextBox")
	codeBox.Name = "CodeTextBox"
	codeBox.Position = UDim2.fromOffset(0, 54)
	codeBox.Size = UDim2.new(1, -134, 0, 48)
	codeBox.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
	codeBox.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	codeBox.PlaceholderColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textMuted)
	codeBox.PlaceholderText = "Enter code (e.g. KPOP2026)"
	codeBox.Text = ""
	codeBox.Font = UIHelpers.getFont("mono")
	codeBox.TextSize = UITheme.TEXT_SIZES.md
	codeBox.ClearTextOnFocus = false
	codeBox.BorderSizePixel = 0
	codeBox.Parent = codeCard
	UIHelpers.addCorner(codeBox, UITheme.RADIUS.md)
	UIHelpers.addStroke(codeBox, UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle), 1.2, 0.2)
	UIHelpers.addPadding(codeBox, 0, 10, 0, 12)
	_codeInput = codeBox
	_trove:Connect(codeBox.FocusLost, function(enterPressed: boolean)
		if enterPressed then
			submitCode()
		end
	end)

	UIHelpers.createButton({
		parent = codeCard,
		name = "RedeemCodeBtn",
		text = "Redeem",
		size = UDim2.fromOffset(124, 48),
		position = UDim2.new(1, 0, 0, 54),
		anchorPoint = Vector2.new(1, 0),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.accentPink),
		textColor = Color3.new(1, 1, 1),
		textSize = UITheme.TEXT_SIZES.md,
		onClick = submitCode,
	})

	local redeemedTitle = UIHelpers.createLabel(
		codesView,
		"Already Redeemed Codes",
		UDim2.new(1, 0, 0, 22),
		UITheme.TEXT_SIZES.sm,
		"heading",
		UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
	)
	redeemedTitle.Position = UDim2.fromOffset(0, 146)

	local redeemedScroll = Instance.new("ScrollingFrame")
	redeemedScroll.Name = "RedeemedList"
	redeemedScroll.Position = UDim2.fromOffset(0, 172)
	redeemedScroll.Size = UDim2.new(1, 0, 1, -172)
	redeemedScroll.CanvasSize = UDim2.fromOffset(0, 0)
	redeemedScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	redeemedScroll.ScrollBarThickness = 4
	redeemedScroll.BackgroundTransparency = 1
	redeemedScroll.BorderSizePixel = 0
	redeemedScroll.Parent = codesView
	local rLayout = Instance.new("UIListLayout")
	rLayout.Padding = UDim.new(0, 6)
	rLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rLayout.Parent = redeemedScroll
	_redeemedListFrame = redeemedScroll

	-- 4) Rebirth ("Encore Prestige") Tab
	local rebirthView = makeTabFrame("RebirthView", "rebirth")
	local rebirthScroll = Instance.new("ScrollingFrame")
	rebirthScroll.Name = "RebirthScroll"
	rebirthScroll.Size = UDim2.new(1, 0, 1, -60)
	rebirthScroll.CanvasSize = UDim2.fromOffset(0, 0)
	rebirthScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	rebirthScroll.ScrollBarThickness = 4
	rebirthScroll.BackgroundTransparency = 1
	rebirthScroll.BorderSizePixel = 0
	rebirthScroll.Parent = rebirthView
	local rbLayout = Instance.new("UIListLayout")
	rbLayout.Padding = UDim.new(0, 10)
	rbLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rbLayout.Parent = rebirthScroll

	local heroCard = Instance.new("Frame")
	heroCard.Name = "EncoreHeroCard"
	heroCard.Size = UDim2.new(1, -6, 0, 108)
	heroCard.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	heroCard.BorderSizePixel = 0
	heroCard.LayoutOrder = 1
	heroCard.Parent = rebirthScroll
	UIHelpers.addCorner(heroCard, UITheme.RADIUS.md)
	UIHelpers.addStroke(heroCard, UIHelpers.rgbToColor3(UITheme.COLORS.accentPurple), 2, 0.15)
	UIHelpers.addPadding(heroCard, 12, 14, 12, 14)

	_rebirthCountLbl = UIHelpers.createLabel(
		heroCard,
		"★ ENCORE PRESTIGE  •  Rebirths: 0",
		UDim2.new(1, 0, 0, 26),
		UITheme.TEXT_SIZES.lg,
		"display",
		UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
	)
	local bonusLbl = UIHelpers.createLabel(
		heroCard,
		"Active Permanent Bonuses: +0% Cash/s  •  +0.00x Mutation Luck",
		UDim2.new(1, 0, 0, 22),
		UITheme.TEXT_SIZES.sm,
		"heading",
		UIHelpers.rgbToColor3(UITheme.COLORS.success)
	)
	bonusLbl.Position = UDim2.fromOffset(0, 30)
	_rebirthBonusLbl = bonusLbl

	local nextLbl = UIHelpers.createLabel(
		heroCard,
		"Per Encore Rebirth: +25% permanent Cash/s & +0.15x permanent Mutation Luck",
		UDim2.new(1, 0, 0, 32),
		UITheme.TEXT_SIZES.xs,
		"body",
		UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
	)
	nextLbl.Position = UDim2.fromOffset(0, 54)
	nextLbl.TextWrapped = true
	_rebirthNextLbl = nextLbl

	local rulesCard = Instance.new("Frame")
	rulesCard.Name = "EncoreRulesCard"
	rulesCard.Size = UDim2.new(1, -6, 0, 92)
	rulesCard.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	rulesCard.BorderSizePixel = 0
	rulesCard.LayoutOrder = 2
	rulesCard.Parent = rebirthScroll
	UIHelpers.addCorner(rulesCard, UITheme.RADIUS.md)
	UIHelpers.addStroke(rulesCard, UIHelpers.rgbToColor3(UITheme.COLORS.warning), 1.4, 0.35)
	UIHelpers.addPadding(rulesCard, 10, 14, 10, 14)

	local keepLbl = UIHelpers.createLabel(
		rulesCard,
		"✓ KEEPS: Photocard Binder Index, all LOCKED cards, Game Passes & permanent Encore bonuses.",
		UDim2.new(1, 0, 0, 34),
		UITheme.TEXT_SIZES.xs,
		"heading",
		UIHelpers.rgbToColor3(UITheme.COLORS.success)
	)
	keepLbl.TextWrapped = true

	local resetLbl = UIHelpers.createLabel(
		rulesCard,
		"↺ RESETS: Cash balance, UNLOCKED cards, and equipped stage slots.",
		UDim2.new(1, 0, 0, 34),
		UITheme.TEXT_SIZES.xs,
		"body",
		UIHelpers.rgbToColor3(UITheme.COLORS.warning)
	)
	resetLbl.Position = UDim2.fromOffset(0, 38)
	resetLbl.TextWrapped = true

	local costCard = Instance.new("Frame")
	costCard.Name = "EncoreCostCard"
	costCard.Size = UDim2.new(1, -6, 0, 62)
	costCard.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	costCard.BorderSizePixel = 0
	costCard.LayoutOrder = 3
	costCard.Parent = rebirthScroll
	UIHelpers.addCorner(costCard, UITheme.RADIUS.md)
	UIHelpers.addPadding(costCard, 10, 14, 10, 14)

	_rebirthCostLbl = UIHelpers.createLabel(
		costCard,
		"Cost: $50K  (Your Cash: $0)",
		UDim2.new(1, 0, 0, 22),
		UITheme.TEXT_SIZES.sm,
		"mono",
		UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
	)

	local rbBarBg = Instance.new("Frame")
	rbBarBg.Position = UDim2.fromOffset(0, 28)
	rbBarBg.Size = UDim2.new(1, 0, 0, 12)
	rbBarBg.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
	rbBarBg.BorderSizePixel = 0
	rbBarBg.Parent = costCard
	UIHelpers.addCorner(rbBarBg, UITheme.RADIUS.pill)

	local rbBarFill = Instance.new("Frame")
	rbBarFill.Size = UDim2.fromScale(0, 1)
	rbBarFill.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.accentPurple)
	rbBarFill.BorderSizePixel = 0
	rbBarFill.Parent = rbBarBg
	UIHelpers.addCorner(rbBarFill, UITheme.RADIUS.pill)
	_rebirthBarFill = rbBarFill

	_rebirthBtn = UIHelpers.createButton({
		parent = rebirthView,
		name = "PerformRebirthBtn",
		text = "Perform Encore Rebirth",
		size = UDim2.new(1, 0, 0, 50),
		position = UDim2.fromScale(0, 1),
		anchorPoint = Vector2.new(0, 1),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.accentPurple),
		textColor = Color3.new(1, 1, 1),
		textSize = UITheme.TEXT_SIZES.md,
		onClick = function()
			if not _net then
				return
			end
			local prog = getProgression()
			local cost = if prog and type(prog.rebirthCost) == "number" and prog.rebirthCost > 0 then prog.rebirthCost else DEFAULT_REBIRTH_COST
			local balance = if _state then _state.getInterpolatedCash() else 0
			if balance < cost then
				return
			end
			local now = os.clock()
			if now < _rebirthConfirmUntil then
				_rebirthConfirmUntil = 0
				_net.sendIntent(getIntentName("PerformRebirth"), {})
				updateRebirthView()
			else
				_rebirthConfirmUntil = now + 4.5
				updateRebirthView()
			end
		end,
	})

	-- Subscriptions
	_trove:Add(_state.subscribe("snapshot", refresh))
	_trove:Add(_state.subscribe("progression", refresh))
	_trove:Add(_state.subscribe("economy", function()
		if _shell and _shell.gui.Enabled and _activeTab == "rebirth" then
			updateRebirthView()
		end
	end))

	_trove:Connect(RunService.RenderStepped, function(dt: number)
		if not _shell or not _shell.gui.Enabled then
			return
		end
		_timerAccum += dt
		if _timerAccum < 0.25 then
			return
		end
		_timerAccum = 0
		if _activeTab == "daily" then
			updateDailyClaimButtonOnly()
		elseif _activeTab == "rebirth" then
			updateRebirthView()
		end
	end)
end

function ProgressionModalView.open(tab: ProgressionTab?): ()
	if tab then
		_activeTab = tab
	end
	_rebirthConfirmUntil = 0
	if _shell then
		_shell.gui.Enabled = true
		refresh()
	end
end

function ProgressionModalView.close(): ()
	_rebirthConfirmUntil = 0
	if _shell then
		_shell.gui.Enabled = false
	end
end

function ProgressionModalView.isOpen(): boolean
	return _shell ~= nil and _shell.gui.Enabled
end

function ProgressionModalView.destroy(): ()
	_rebirthConfirmUntil = 0
	_shell = nil
	_questsScroll = nil
	_dailyHeaderLbl = nil
	_dailyGridFrame = nil
	_dailyClaimBtn = nil
	_codeInput = nil
	_redeemedListFrame = nil
	_rebirthCountLbl = nil
	_rebirthBonusLbl = nil
	_rebirthNextLbl = nil
	_rebirthCostLbl = nil
	_rebirthBarFill = nil
	_rebirthBtn = nil
	table.clear(_tabButtons)
	table.clear(_tabViews)
	if _trove then
		_trove:Clean()
		_trove = nil
	end
end

return ProgressionModalView
