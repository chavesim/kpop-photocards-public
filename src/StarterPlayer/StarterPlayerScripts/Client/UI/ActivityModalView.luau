--!strict
-- Separate Lucky Spin Wheel and 5-to-1 Photocard Craft Lab screens for Kpop Cards.
-- The wheel board animates the server-selected reward.
-- Craft Lab counts unlocked, unequipped eligible cards per rarity in real time for 1-click fusion.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ConfigFolder = Shared:WaitForChild("Config")
local AssetManifest = require(ConfigFolder:WaitForChild("AssetManifest"))
local EventsConfig = require(ConfigFolder:WaitForChild("EventsConfig"))
local RaritiesConfig = require(ConfigFolder:WaitForChild("RaritiesConfig"))
local UITheme = require(ConfigFolder:WaitForChild("UITheme"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

local WheelBoardView = require(script.Parent:WaitForChild("WheelBoardView"))

export type ActivityScreen = "wheel" | "craft"

type RarityId = Types.RarityId

type CraftTier = {
	source: RarityId,
	target: RarityId,
}

local GOLD = Color3.fromRGB(255, 210, 133)
local INK = Color3.fromRGB(37, 21, 36)
local WHEEL_CASH_COST = EventsConfig.WHEEL_CASH_COST
local CRAFT_COST_COUNT = EventsConfig.CRAFT_COST_COUNT

local CRAFT_TIERS: { CraftTier } = {
	{ source = "Common", target = "Rare" },
	{ source = "Rare", target = "Epic" },
	{ source = "Epic", target = "Legendary" },
	{ source = "Legendary", target = "Mythic" },
	{ source = "Mythic", target = "Secret" },
}

local ActivityModalView = {}

local _trove: any = nil
local _net: any = nil
local _state: any = nil
local _wheelShell: UIHelpers.ModalShell? = nil
local _craftShell: UIHelpers.ModalShell? = nil
local _craftScroll: ScrollingFrame? = nil

-- Wheel UI references
local _wheelBoard: WheelBoardView.View? = nil
local _freeSpinBtn: TextButton? = nil
local _cashSpinBtn: TextButton? = nil

-- Runtime animation / timing state
local _isSpinning = false
local _spinGen = 0
local _highlightedIndex = 0
local _landingIndex: number? = nil
local _landingLabel: string? = nil
local _timerAccum = 0

local function getIntentName(key: string): string
	local val = (Remotes.IntentTypes :: any)[key]
	return if type(val) == "string" then val else key
end

local function formatMmSs(seconds: number): string
	local s = math.max(0, math.floor(seconds))
	return string.format("%02d:%02d", math.floor(s / 60), s % 60)
end

local function updateWheelButtons(): ()
	local snap = if _state then _state.getSnapshot() else nil
	local now = DateTime.now().UnixTimestamp
	local nextFreeAt = if snap and type(snap.nextFreeSpinAt) == "number" then snap.nextFreeSpinAt else 0
	local balance = if _state then _state.getInterpolatedCash() else 0

	if _freeSpinBtn then
		local freeReady = snap ~= nil and now >= nextFreeAt and not _isSpinning
		UIHelpers.setButtonState(_freeSpinBtn, if freeReady then "active" else "disabled", GOLD)
		if freeReady then
			_freeSpinBtn.BackgroundColor3 = GOLD
			_freeSpinBtn.TextColor3 = INK
		end
		_freeSpinBtn.Text = if _isSpinning then "Girando…" elseif not snap then "Carregando…"
			elseif freeReady then "Girar grátis" else "Grátis em " .. formatMmSs(nextFreeAt - now)
	end
	if _cashSpinBtn then
		UIHelpers.setButtonState(_cashSpinBtn, if balance >= WHEEL_CASH_COST and not _isSpinning then "active" else "disabled", GOLD)
	end
end

local function finishWheel(wedgeIndex: number, rewardLabel: string): ()
	_landingIndex = nil
	_landingLabel = nil
	_highlightedIndex = wedgeIndex
	if _wheelBoard then
		_wheelBoard.highlight(wedgeIndex, true)
		_wheelBoard.showMessage("Você ganhou!", rewardLabel, true)
	end
	_isSpinning = false
	updateWheelButtons()
end

local function animateWheelLanding(targetIdx: number, rewardLabel: string): ()
	local board = _wheelBoard
	if not board or GuiService.ReducedMotionEnabled or not (_wheelShell and _wheelShell.gui.Enabled) then
		finishWheel(targetIdx, rewardLabel)
		return
	end
	_spinGen += 1
	local generation = _spinGen
	_landingIndex = targetIdx
	_landingLabel = rewardLabel
	_isSpinning = true
	updateWheelButtons()
	board.showMessage("Girando…", "O prêmio já vai aparecer")
	local count = #EventsConfig.WHEEL_WEDGES
	local firstIndex = math.max(_highlightedIndex, 1)
	local steps = count * 2 + (targetIdx - firstIndex) % count
	task.spawn(function()
		for step = 1, steps do
			if generation ~= _spinGen then
				return
			end
			_highlightedIndex = (firstIndex + step - 1) % count + 1
			board.highlight(_highlightedIndex, false)
			task.wait(.035 + (step / steps)^3 * .19)
		end
		if generation == _spinGen then
			finishWheel(targetIdx, rewardLabel)
		end
	end)
end

local function requestSpin(useCash: boolean): ()
	if _isSpinning or not _net or not _state then
		return
	end
	local snap = _state.getSnapshot()
	if not snap then
		return
	end
	if useCash then
		local balance = _state.getInterpolatedCash()
		if balance < WHEEL_CASH_COST then
			return
		end
	elseif DateTime.now().UnixTimestamp < (snap.nextFreeSpinAt or 0) then
		return
	end
	_isSpinning = true
	updateWheelButtons()
	_net.sendIntent(getIntentName("SpinWheel"), { useCash = useCash })
	local generation = _spinGen
	task.delay(3, function()
		if _isSpinning and _spinGen == generation then
			_isSpinning = false
			updateWheelButtons()
		end
	end)
end

local function countEligibleCraftCards(): { [RarityId]: number }
	local counts: { [RarityId]: number } = {
		Common = 0,
		Rare = 0,
		Epic = 0,
		Legendary = 0,
		Mythic = 0,
		Secret = 0,
	}
	local snap = if _state then _state.getSnapshot() else nil
	if not snap or type(snap.cards) ~= "table" then
		return counts
	end

	local equippedUids: { [string]: boolean } = {}
	if type(snap.equippedSlots) == "table" then
		for _, uid in snap.equippedSlots do
			if type(uid) == "string" and uid ~= "" then
				equippedUids[uid] = true
			end
		end
	end

	for uid, card in snap.cards do
		if type(card) == "table" then
			local cardUid = if type(card.uid) == "string" then card.uid else tostring(uid)
			local isUnlocked = card.lockState == "unlocked" or card.lockState == nil
			if isUnlocked and not equippedUids[cardUid] and not equippedUids[tostring(uid)] then
				local def = AssetManifest.getCard(card.defId)
				if def and counts[def.rarity] ~= nil then
					counts[def.rarity] += 1
				end
			end
		end
	end
	return counts
end

local function renderCraft(): ()
	local scroll = _craftScroll
	if not scroll then
		return
	end
	for _, ch in scroll:GetChildren() do
		if not ch:IsA("UIListLayout") then
			ch:Destroy()
		end
	end

	local infoBar = Instance.new("Frame")
	infoBar.Name = "CraftInfoBar"
	infoBar.Size = UDim2.new(1, -8, 0, 44)
	infoBar.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	infoBar.BorderSizePixel = 0
	infoBar.LayoutOrder = 0
	infoBar.Parent = scroll
	UIHelpers.addCorner(infoBar, UITheme.RADIUS.md)
	UIHelpers.addStroke(infoBar, UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan), 1.2, 0.35)
	UIHelpers.addPadding(infoBar, 6, 12, 6, 12)

	local infoLbl = UIHelpers.createLabel(
		infoBar,
		string.format("Fuse %d UNLOCKED & UNEQUIPPED cards into 1 card of the next rarity. Locked & stage cards stay safe!", CRAFT_COST_COUNT),
		UDim2.fromScale(1, 1),
		UITheme.TEXT_SIZES.xs,
		"body",
		UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
	)
	infoLbl.TextWrapped = true

	local eligible = countEligibleCraftCards()

	for idx, tier in CRAFT_TIERS do
		local srcDef = RaritiesConfig.get(tier.source)
		local dstDef = RaritiesConfig.get(tier.target)
		local srcColor = if srcDef then UIHelpers.rgbToColor3(srcDef.color) else Color3.new(1, 1, 1)
		local dstColor = if dstDef then UIHelpers.rgbToColor3(dstDef.color) else UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
		local ownedCount = eligible[tier.source] or 0
		local canFuse = ownedCount >= CRAFT_COST_COUNT

		local row = Instance.new("Frame")
		row.Name = "Craft_" .. tier.source
		row.Size = UDim2.new(1, -8, 0, 78)
		row.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
		row.BorderSizePixel = 0
		row.LayoutOrder = idx
		row.Parent = scroll
		UIHelpers.addCorner(row, UITheme.RADIUS.md)
		UIHelpers.addStroke(row, if canFuse then dstColor else UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle), if canFuse then 2 else 1.2, if canFuse then 0.1 else 0.35)
		UIHelpers.addPadding(row, 8, 12, 8, 12)

		local titleLine = UIHelpers.createLabel(
			row,
			string.format("%dx %s   ➔   1x %s", CRAFT_COST_COUNT, tier.source, tier.target),
			UDim2.new(1, -150, 0, 24),
			UITheme.TEXT_SIZES.md,
			"display",
			dstColor
		)
		titleLine.Name = "TierTitle"

		local countLbl = UIHelpers.createLabel(
			row,
			string.format("Eligible %s cards: %d / %d", tier.source, ownedCount, CRAFT_COST_COUNT),
			UDim2.new(1, -150, 0, 18),
			UITheme.TEXT_SIZES.xs,
			"mono",
			if canFuse then UIHelpers.rgbToColor3(UITheme.COLORS.success) else srcColor
		)
		countLbl.Position = UDim2.fromOffset(0, 26)

		-- Mini progress bar
		local barBg = Instance.new("Frame")
		barBg.Position = UDim2.fromOffset(0, 48)
		barBg.Size = UDim2.new(1, -154, 0, 8)
		barBg.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
		barBg.BorderSizePixel = 0
		barBg.Parent = row
		UIHelpers.addCorner(barBg, UITheme.RADIUS.pill)

		local barFill = Instance.new("Frame")
		barFill.Size = UDim2.fromScale(math.clamp(ownedCount / CRAFT_COST_COUNT, 0, 1), 1)
		barFill.BackgroundColor3 = if canFuse then UIHelpers.rgbToColor3(UITheme.COLORS.success) else dstColor
		barFill.BorderSizePixel = 0
		barFill.Parent = barBg
		UIHelpers.addCorner(barFill, UITheme.RADIUS.pill)

		local sourceRarity = tier.source
		UIHelpers.createButton({
			parent = row,
			name = "FuseBtn_" .. sourceRarity,
			text = string.format("Fuse %d -> 1", CRAFT_COST_COUNT),
			size = UDim2.fromOffset(136, 46),
			position = UDim2.fromScale(1, 0.5),
			anchorPoint = Vector2.new(1, 0.5),
			bgColor = if canFuse then dstColor else UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated),
			textColor = if canFuse then Color3.fromRGB(14, 16, 26) else UIHelpers.rgbToColor3(UITheme.COLORS.textMuted),
			textSize = UITheme.TEXT_SIZES.sm,
			onClick = function()
				if not canFuse or not _net then
					return
				end
				_net.sendIntent(getIntentName("CraftCards"), { sourceRarity = sourceRarity })
			end,
		})
	end
end

local function refresh(): ()
	if _wheelShell and _wheelShell.gui.Enabled then
		updateWheelButtons()
	elseif _craftShell and _craftShell.gui.Enabled then
		renderCraft()
	end
end

function ActivityModalView.init(netController: any, stateController: any): ()
	_net = netController
	_state = stateController
	_trove = Trove.new()
	_isSpinning = false
	_spinGen = 0
	_highlightedIndex = 0
	_timerAccum = 0

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local wheelShell = UIHelpers.createModalShell(playerGui, "KpopWheelGui", "Roleta", UITheme.Z_INDEX.modal, ActivityModalView.close)
	local craftShell = UIHelpers.createModalShell(playerGui, "KpopCraftGui", "Craft Lab", UITheme.Z_INDEX.modal, ActivityModalView.close)
	_wheelShell = wheelShell
	_craftShell = craftShell
	_trove:Add(wheelShell.gui)
	_trove:Add(craftShell.gui)

	local wheelView = wheelShell.content

	_wheelBoard = WheelBoardView.create(wheelView)
	wheelShell.panel.SelectionGroup = true

	local actionRow = Instance.new("Frame")
	actionRow.Name = "SpinActions"
	actionRow.AnchorPoint = Vector2.new(0, 1)
	actionRow.Position = UDim2.fromScale(0, 1)
	actionRow.Size = UDim2.new(1, 0, 0, 48)
	actionRow.BackgroundTransparency = 1
	actionRow.Parent = wheelView

	_freeSpinBtn = UIHelpers.createButton({
		parent = actionRow,
		name = "FreeSpinBtn",
		text = "Girar grátis",
		size = UDim2.new(.55, -5, 1, 0),
		bgColor = GOLD,
		textColor = INK,
		textSize = 16,
		onClick = function()
			requestSpin(false)
		end,
	})
	_cashSpinBtn = UIHelpers.createButton({
		parent = actionRow,
		name = "CashSpinBtn",
		text = "Girar por " .. UIHelpers.formatCash(WHEEL_CASH_COST),
		position = UDim2.new(.55, 5, 0, 0),
		size = UDim2.new(.45, -5, 1, 0),
		textSize = 15,
		onClick = function()
			requestSpin(true)
		end,
	})

	local craftScroll = Instance.new("ScrollingFrame")
	craftScroll.Name = "CraftScroll"
	craftScroll.Size = UDim2.fromScale(1, 1)
	craftScroll.CanvasSize = UDim2.fromOffset(0, 0)
	craftScroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	craftScroll.ScrollBarThickness = 6
	craftScroll.BackgroundTransparency = 1
	craftScroll.BorderSizePixel = 0
	craftScroll.Parent = craftShell.content
	local craftLayout = Instance.new("UIListLayout")
	craftLayout.Padding = UDim.new(0, 10)
	craftLayout.SortOrder = Enum.SortOrder.LayoutOrder
	craftLayout.Parent = craftScroll
	_craftScroll = craftScroll

	-- Subscriptions
	for _, key in { "snapshot", "cards", "slots", "economy" } do
		_trove:Add(_state.subscribe(key, refresh))
	end
	_trove:Add(_state.subscribe("wheelResult", function(payload: any)
		if type(payload) ~= "table" then
			return
		end
		local idx = if type(payload.wedgeIndex) == "number" then math.floor(payload.wedgeIndex) else 0
		local reward = EventsConfig.WHEEL_WEDGES[idx]
		if not reward then
			return
		end
		local label = if reward.cash then UIHelpers.formatCash(reward.cash) .. " em moedas" else reward.label
		if type(payload.vipDaysWon) == "number" then
			label ..= string.format(" + %d dias de VIP", payload.vipDaysWon)
		end
		animateWheelLanding(idx, label)
	end))

	_trove:Connect(RunService.RenderStepped, function(dt: number)
		if not _wheelShell or not _wheelShell.gui.Enabled then
			return
		end
		_timerAccum += dt
		if _timerAccum >= 0.25 then
			_timerAccum = 0
			updateWheelButtons()
		end
	end)
end

function ActivityModalView.open(screen: ActivityScreen): ()
	local shell = if screen == "wheel" then _wheelShell else _craftShell
	if shell then
		ActivityModalView.close()
		shell.gui.Enabled = true
		refresh()
		if screen == "wheel" and UserInputService.PreferredInput == Enum.PreferredInput.Gamepad then
			GuiService.SelectedObject = if _freeSpinBtn and _freeSpinBtn:GetAttribute("UiDisabled") == false then _freeSpinBtn else shell.closeButton
		end
	end
end

function ActivityModalView.close(): ()
	_spinGen += 1
	_isSpinning = false
	if _landingIndex and _landingLabel then
		finishWheel(_landingIndex, _landingLabel)
	end
	if _wheelShell then
		_wheelShell.gui.Enabled = false
	end
	if _craftShell then
		_craftShell.gui.Enabled = false
	end
end

function ActivityModalView.getOpenScreen(): ActivityScreen?
	if _wheelShell and _wheelShell.gui.Enabled then
		return "wheel"
	elseif _craftShell and _craftShell.gui.Enabled then
		return "craft"
	end
	return nil
end

function ActivityModalView.destroy(): ()
	ActivityModalView.close()
	_wheelShell = nil
	_craftShell = nil
	_craftScroll = nil
	_wheelBoard = nil
	_freeSpinBtn = nil
	_cashSpinBtn = nil
	if _trove then
		_trove:Clean()
		_trove = nil
	end
end

return ActivityModalView
