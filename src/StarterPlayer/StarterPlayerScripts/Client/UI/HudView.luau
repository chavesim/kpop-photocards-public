--!strict
-- K-Pop Night Festival HUD for Kpop Cards.
-- Features a unified dark top economy pill, calm dark desktop/mobile adaptive bottom nav dock
-- with active section highlighting and mobile "Mais" popover, compact segmented location control
-- (Praça | Meu Palco) with live zone detection, safe-area compliance, and toast notifications.

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local VRService = game:GetService("VRService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))
local PacksConfig = require(Shared:WaitForChild("Config"):WaitForChild("PacksConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local HudToasts = require(script.Parent:WaitForChild("HudToasts"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

export type NavTarget = "shop" | "passes" | "inventory" | "binder" | "quests" | "wheel" | "craft" | "settings" | "director" | "synergy" | "trade"

export type HudDeps = {
	net: any,
	state: any,
	onNavigate: (NavTarget) -> (),
}

type NavItemDef = {
	id: NavTarget,
	icon: string,
	label: string,
	accent: Color3,
	mobilePrimary: boolean,
	ownerOnly: boolean,
}

type NavButtonRef = {
	id: NavTarget,
	button: TextButton,
	indicator: Frame,
	accent: Color3,
	ownerOnly: boolean,
	mobilePrimary: boolean,
}

local MOBILE_BREAKPOINT_PX = 760
local PLAZA_RADIUS_STUDS = 68

local HudView = {}

local _trove: any = nil
local _cameraConn: RBXScriptConnection? = nil
local _gui: ScreenGui? = nil
local _cashLabel: TextLabel? = nil
local _rateLabel: TextLabel? = nil
local _uncollectedLabel: TextLabel? = nil
local _collectBtn: TextButton? = nil
local _alertBanner: TextLabel? = nil
local _guideBtn: TextButton? = nil
local _toastContainer: Frame? = nil

-- Location segmented pill refs
local _locationPill: Frame? = nil
local _plazaSegBtn: TextButton? = nil
local _stageSegBtn: TextButton? = nil
local _synergyPillBtn: TextButton? = nil
local _lastSynergyPct = -1

-- Responsive navigation dock refs
local _economyPill: Frame? = nil
local _dock: Frame? = nil
local _dockLimit: UISizeConstraint? = nil
local _dockItems: { NavButtonRef } = {}
local _moreBtn: TextButton? = nil
local _moreIndicator: Frame? = nil
local _morePopover: ScrollingFrame? = nil
local _morePopoverItems: { NavButtonRef } = {}

local _activeNav: NavTarget? = nil
local _albumDot: Frame? = nil
local _shopBadge: TextLabel? = nil
local _shopBadgeCount = -1
local _compactLandscape = false
local _seenUnlocked: number? = nil
local _isOwner = false
local _isMobile = false
local _moreOpen = false
local _hasCollectedThisSession = false
local _onboardingDismissed = false
local _guideTitle: TextLabel? = nil
local _guideDetail: TextLabel? = nil
local _accum = 0
local _locationAccum = 0
local _stageVisit = 0
local _stopStageSpotlight: (() -> ())? = nil

local function cancelStageSpotlight(): ()
	_stageVisit += 1
	local stop = _stopStageSpotlight
	if stop then
		stop()
	end
end

local function warpCharacter(targetCF: CFrame): ()
	local plr = Players.LocalPlayer
	local char = if plr then plr.Character else nil
	if char then
		char:PivotTo(targetCF)
	end
end

local function findMyPlotSpawn(): (CFrame?, Instance?)
	local plr = Players.LocalPlayer
	if not plr then
		return nil
	end
	local plots = Workspace:FindFirstChild("Plots")
	if not plots then
		return nil
	end
	for _, plot in plots:GetChildren() do
		if plot:GetAttribute("OwnerUserId") == plr.UserId then
			local sp = plot:FindFirstChild("Spawn")
			if sp and sp:IsA("BasePart") then
				return sp.CFrame + Vector3.new(0, 3.5, 0), plot
			end
		end
	end
	return nil
end

local function findEquippedDisplay(plot: Instance, cardUid: string): (BasePart?, SurfaceGui?)
	local slots = plot:FindFirstChild("Slots")
	if slots then
		for _, slot in slots:GetChildren() do
			if slot:GetAttribute("CardUid") == cardUid then
				local display = slot:FindFirstChild("DisplayFrame")
				local face = if display then display:FindFirstChild("PhotocardSurfaceGui") else nil
				if display and display:IsA("BasePart") and face and face:IsA("SurfaceGui") then
					return display, face
				end
			end
		end
	end
	return nil, nil
end

local function frameFirstCard(display: BasePart, face: SurfaceGui, spawn: CFrame, humanoid: Humanoid): ()
	local outward = display.CFrame:VectorToWorldSpace(Vector3.FromNormalId(face.Face))
	-- Use the aisle beside the pedestal so the avatar stays out of the close-up.
	local right = Vector3.new(0, 1, 0):Cross(outward).Unit
	local side = if (spawn.Position - display.Position):Dot(right) < 0 then -1 else 1
	local footing = display.Position + outward * 5 + right * (4 * side)
	local from = Vector3.new(footing.X, spawn.Position.Y, footing.Z)
	local toward = Vector3.new(display.Position.X, from.Y, display.Position.Z)
	warpCharacter(CFrame.lookAt(from, toward))

	local outline = Instance.new("Highlight")
	outline.Name = "FirstCardSpotlight"
	outline.Adornee = display
	outline.DepthMode = Enum.HighlightDepthMode.Occluded
	outline.FillTransparency = 1
	outline.OutlineColor = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
	outline.OutlineTransparency = 0.08
	outline.Parent = display

	local camera = Workspace.CurrentCamera
	local previousType = if camera then camera.CameraType else nil
	local ownsCamera = camera ~= nil
		and previousType == Enum.CameraType.Custom
		and not GuiService.ReducedMotionEnabled
		and not VRService.VREnabled
	local toasts = _toastContainer
	local restoreToasts = ownsCamera and toasts ~= nil and toasts.Visible
	if ownsCamera and camera then
		if toasts then
			toasts.Visible = false
		end
		local viewport = camera.ViewportSize
		local aspect = math.max(0.1, viewport.X / math.max(1, viewport.Y))
		local halfVertical = math.tan(math.rad(camera.FieldOfView * 0.5))
		local cardDistance = math.min(8.4, math.max(display.Size.Y, display.Size.X / aspect) / (1.20 * halfVertical))
		local center = display.Position + outward * (display.Size.Z * 0.5)
		camera.CameraType = Enum.CameraType.Scriptable
		camera.CFrame = CFrame.lookAt(center + outward * cardDistance + Vector3.new(0, 0.25, 0), center - Vector3.new(0, 0.7, 0))
		camera.Focus = CFrame.new(center)
	end

	local connections = Trove.new()
	local function stop(): ()
		_stopStageSpotlight = nil
		connections:Clean()
		outline:Destroy()
		if restoreToasts and toasts and toasts.Parent then
			toasts.Visible = true
		end
		if ownsCamera and camera and previousType and camera.CameraType == Enum.CameraType.Scriptable then
			if Workspace.CurrentCamera == camera and display:IsDescendantOf(Workspace)
				and not GuiService.ReducedMotionEnabled then
				local followFocus = from + Vector3.new(0, 2, 0)
				camera.CFrame = CFrame.lookAt(from + outward * 8 + Vector3.new(0, 4, 0), followFocus)
				camera.Focus = CFrame.new(followFocus)
			end
			camera.CameraType = previousType
		end
	end
	_stopStageSpotlight = stop
	local expires = os.clock() + 2.4
	connections:Connect(RunService.Heartbeat, function()
		if os.clock() >= expires or not display:IsDescendantOf(Workspace)
			or not face.Enabled or humanoid.Health <= 0 or humanoid.MoveDirection.Magnitude > 0
			or GuiService.MenuIsOpen
			or (ownsCamera and (Workspace.CurrentCamera ~= camera or GuiService.ReducedMotionEnabled)) then
			stop()
		end
	end)
	connections:Connect(UserInputService.InputBegan, function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton2 or input.UserInputType == Enum.UserInputType.Touch then
			stop()
		end
	end)
end

function HudView.goToMyStage(firstCardUid: string?): boolean
	cancelStageSpotlight()
	local spawn, plot = findMyPlotSpawn()
	if not spawn then
		return false
	end
	local player = Players.LocalPlayer
	local character = player and player.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	if not firstCardUid or not plot or not humanoid then
		warpCharacter(spawn)
		return true
	end

	local display, face = findEquippedDisplay(plot, firstCardUid)
	if display and face and face.Enabled then
		frameFirstCard(display, face, spawn, humanoid)
	else
		warpCharacter(spawn)
		local visit = _stageVisit
		task.spawn(function()
			local deadline = os.clock() + 2
			repeat
				RunService.Heartbeat:Wait()
				if visit ~= _stageVisit or player.Character ~= character or humanoid.Health <= 0
					or humanoid.MoveDirection.Magnitude > 0 or GuiService.MenuIsOpen then
					return
				end
				local readyDisplay, readyFace = findEquippedDisplay(plot, firstCardUid)
				if readyDisplay and readyFace and readyFace.Enabled then
					frameFirstCard(readyDisplay, readyFace, spawn, humanoid)
					return
				end
			until os.clock() >= deadline
		end)
	end
	return true
end

local function countStarterCards(cards: any): number
	local count = 0
	if type(cards) == "table" then
		for _ in cards do
			count += 1
			if count == 3 then
				break
			end
		end
	end
	return count
end

local function getGuideAction(snap: any, hasCash: boolean): ("shop" | "stage" | "collect" | "quests")?
	local switches = snap.killSwitches
	if _onboardingDismissed or (switches and switches.MaintenanceMode) then
		return nil
	end

	local packsOpened = tonumber(snap.totalPacksOpened) or 0
	local cardCount = countStarterCards(snap.cards)
	if packsOpened == 0 and cardCount == 0 and not (switches and switches.FreezePackOpening) then
		return "shop"
	end
	if packsOpened > 1 or cardCount == 0 or cardCount >= 3 then
		return nil
	end

	if not _hasCollectedThisSession then
		if hasCash then
			return "collect"
		end
		if snap.economy and snap.economy.moneyPerSec > 0 then
			return "stage"
		end
		return nil
	end

	local quests = if snap.progression then snap.progression.quests else nil
	if type(quests) == "table" then
		for _, quest in quests do
			if quest.id == "open_packs_1" and quest.canClaim and not quest.claimed then
				return "quests"
			end
		end
	end
	return nil
end

local function applyNavButtonVisual(btn: TextButton, indicator: Frame, accent: Color3, isActive: boolean): ()
	UIHelpers.setButtonState(btn, if isActive then "active" else "normal", accent)
	btn.TextColor3 = if isActive
		then UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
		elseif btn.Name == "Nav_shop" then UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
		else UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
	if btn.Name == "Nav_shop" and not isActive then
		btn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface):Lerp(accent, 0.12)
	end
	indicator.Visible = isActive
	indicator.BackgroundColor3 = accent
end

local function isOverflowTarget(target: NavTarget?): boolean
	return target == "trade" or target == "wheel" or target == "craft" or target == "passes" or target == "settings" or target == "director"
end

local function refreshNavVisuals(): ()
	for _, entry in _dockItems do
		applyNavButtonVisual(entry.button, entry.indicator, entry.accent, _activeNav == entry.id)
	end
	for _, entry in _morePopoverItems do
		applyNavButtonVisual(entry.button, entry.indicator, entry.accent, _activeNav == entry.id)
	end
	if _moreBtn and _moreIndicator then
		local moreHighlighted = _moreOpen or (_isMobile and isOverflowTarget(_activeNav))
		applyNavButtonVisual(_moreBtn, _moreIndicator, UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan), moreHighlighted)
	end
	if _morePopover then
		_morePopover.Visible = _isMobile and _moreOpen
	end
end

local function applyResponsiveLayout(): ()
	local cam = Workspace.CurrentCamera
	local viewWidth = if cam then cam.ViewportSize.X else 1280
	local viewHeight = if cam then cam.ViewportSize.Y else 720
	_isMobile = (viewWidth > 0 and viewWidth < MOBILE_BREAKPOINT_PX)
		or (viewHeight > 0 and viewHeight <= 470)
	-- Short landscape phones: one top row + a narrow dock that stays clear of the thumbstick and jump zones.
	_compactLandscape = _isMobile and viewHeight > 0 and viewHeight <= 470 and viewWidth > viewHeight
	if not _isMobile then
		_moreOpen = false
	end

	-- Update NavDock items visibility & widths
	local visibleDockButtons: { TextButton } = {}
	for _, entry in _dockItems do
		local allowed = (not entry.ownerOnly) or _isOwner
		local showInDock = allowed and ((not _isMobile) or entry.mobilePrimary)
		entry.button.Visible = showInDock
		if showInDock then
			table.insert(visibleDockButtons, entry.button)
		end
	end

	if _moreBtn then
		_moreBtn.Visible = _isMobile
		if _isMobile then
			table.insert(visibleDockButtons, _moreBtn)
		end
	end

	local count = math.max(1, #visibleDockButtons)
	local slotScale = 1 / count
	local tileHeight = if _compactLandscape then 44 else 46
	for _, btn in visibleDockButtons do
		btn.Size = UDim2.new(slotScale, -4, 0, tileHeight)
	end

	if _dockLimit then
		_dockLimit.MaxSize = if _compactLandscape then Vector2.new(math.clamp(viewWidth - 380, 300, 520), 56)
			elseif _isMobile then Vector2.new(520, 62)
			else Vector2.new(780, 62)
	end
	if _dock then
		_dock.Position = if _compactLandscape then UDim2.new(0.5, 0, 1, -6) else UDim2.new(0.5, 0, 1, -14)
	end

	-- Update More popover items visibility & height
	local visiblePopoverCount = 0
	for _, entry in _morePopoverItems do
		local showInPopover = (not entry.ownerOnly) or _isOwner
		entry.button.Visible = showInPopover
		if showInPopover then
			visiblePopoverCount += 1
		end
	end
	if _morePopover then
		local popHeight = (visiblePopoverCount * 46) + (math.max(0, visiblePopoverCount - 1) * 6) + 16
		_morePopover.Size = UDim2.fromOffset(176, math.min(popHeight, math.max(54, viewHeight - 130)))
	end

	-- Keep the stage sightline open on wider screens.
	local economy = _economyPill
	local economyWidth = 0
	if economy then
		local hasSideRail = viewWidth >= 900 and not _isMobile
		if _compactLandscape then
			economyWidth = math.clamp(math.floor(viewWidth * 0.46), 300, 380)
			economy.AnchorPoint = Vector2.new(0, 0)
			economy.Position = UDim2.fromOffset(8, 4)
			economy.Size = UDim2.fromOffset(economyWidth, 52)
		else
			economy.AnchorPoint = if hasSideRail then Vector2.new(0, 1) else Vector2.new(0.5, 0)
			economy.Position = if hasSideRail then UDim2.new(0, 14, 1, -78) else UDim2.new(0.5, 0, 0, 8)
			economy.Size = if hasSideRail then UDim2.fromOffset(306, 56) else UDim2.new(0.91, 0, 0, 56)
		end
	end

	-- Adapt Location Control & Synergy Pill placement so neither crowds Economy Bar or mobile controls
	if _locationPill then
		if _compactLandscape then
			_locationPill.AnchorPoint = Vector2.new(1, 0)
			_locationPill.Position = UDim2.new(1, -8, 0, 4)
			_locationPill.Size = UDim2.fromOffset(162, 50)
		elseif _isMobile then
			_locationPill.AnchorPoint = Vector2.new(1, 0)
			_locationPill.Position = UDim2.new(1, -10, 0, 68)
			_locationPill.Size = UDim2.fromOffset(162, 50)
		else
			_locationPill.AnchorPoint = Vector2.new(1, 0)
			_locationPill.Position = UDim2.new(1, -12, 0, 10)
			_locationPill.Size = UDim2.fromOffset(180, 50)
		end
	end
	if _synergyPillBtn then
		_synergyPillBtn.Visible = true
		if _compactLandscape then
			-- Same top row, between economy and location; dropped only when the row cannot fit it.
			_synergyPillBtn.AnchorPoint = Vector2.new(1, 0)
			_synergyPillBtn.Position = UDim2.new(1, -(8 + 162 + 8), 0, 4)
			_synergyPillBtn.Size = UDim2.fromOffset(128, 48)
			_synergyPillBtn.Visible = economyWidth + 8 + 128 + 8 + 162 + 16 <= viewWidth
		elseif _isMobile then
			_synergyPillBtn.AnchorPoint = Vector2.new(0, 0)
			_synergyPillBtn.Position = UDim2.fromOffset(10, 68)
			_synergyPillBtn.Size = UDim2.fromOffset(132, 46)
		else
			_synergyPillBtn.AnchorPoint = Vector2.new(0, 0)
			_synergyPillBtn.Position = UDim2.fromOffset(12, 10)
			_synergyPillBtn.Size = UDim2.fromOffset(164, 50)
		end
	end

	if _guideBtn then
		_guideBtn.Position = if _compactLandscape then UDim2.new(0.5, 0, 1, -68) else UDim2.new(0.5, 0, 1, -124)
	end
	if _alertBanner then
		_alertBanner.Position = UDim2.new(0.5, 0, 0, if _compactLandscape then 60 else 70)
	end
	if _toastContainer then
		_toastContainer.Position = UDim2.new(0.5, 0, 0, if _compactLandscape then 60 else 74)
	end

	refreshNavVisuals()
end

-- Number of packs the shop would show as "Resgatar grátis" right now (read-only view of the snapshot).
local function countReadyPacks(state: any, snap: any): number
	local switches = snap.killSwitches
	if switches and (switches.MaintenanceMode or switches.FreezePackOpening) then
		return 0
	end
	local ready = 0
	for _, pack in PacksConfig.getAllOrdered() do
		if state.getRemainingPackCollections(pack.id) == 0 then
			ready += 1
		end
	end
	return ready
end

local function refreshShopBadge(state: any, snap: any): ()
	local badge = _shopBadge
	if not badge then
		return
	end
	local ready = countReadyPacks(state, snap)
	if ready == _shopBadgeCount then
		return
	end
	_shopBadgeCount = ready
	badge.Visible = ready > 0
	badge.Text = if ready > 9 then "9+" else tostring(ready)
	local shopTile: Instance? = badge.Parent
	if shopTile and shopTile:IsA("GuiButton") then
		shopTile:SetAttribute("PacksReady", ready)
	end
end

local function refreshLocationIndicator(): ()
	local plazaBtn = _plazaSegBtn
	local stageBtn = _stageSegBtn
	if not plazaBtn or not stageBtn then
		return
	end

	local plr = Players.LocalPlayer
	local char = if plr then plr.Character else nil
	local inPlaza = true
	if char then
		local pos = char:GetPivot().Position
		local flatDistPlaza = Vector3.new(pos.X, 0, pos.Z).Magnitude
		inPlaza = flatDistPlaza <= PLAZA_RADIUS_STUDS
	end

	local cyan = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan)
	local magenta = UIHelpers.rgbToColor3(UITheme.COLORS.accentPink)
	local surfaceBg = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	local mutedTxt = UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)

	if inPlaza then
		-- Currently in Plaza (calm current badge); Meu Palco gets destination priority
		plazaBtn.Text = "● Praça"
		UIHelpers.setButtonState(plazaBtn, "normal", cyan)
		plazaBtn.BackgroundColor3 = surfaceBg
		plazaBtn.TextColor3 = mutedTxt

		stageBtn.Text = "→ Palco"
		UIHelpers.setButtonState(stageBtn, "active", magenta)
	else
		-- Currently at Stage / outside Plaza (calm current badge); Praça gets destination priority
		stageBtn.Text = "● Palco"
		UIHelpers.setButtonState(stageBtn, "normal", magenta)
		stageBtn.BackgroundColor3 = surfaceBg
		stageBtn.TextColor3 = mutedTxt

		plazaBtn.Text = "→ Praça"
		UIHelpers.setButtonState(plazaBtn, "active", cyan)
	end
end

local function refreshSynergyBadge(state: any, allowToast: boolean): ()
	local btn = _synergyPillBtn
	if not btn or not state or not state.getStageSynergy then
		return
	end
	local report = state.getStageSynergy()
	local pct = report.totalBonusPct
	local isActive = pct > 0
	btn.Text = if isActive then string.format("★ Sinergia +%d%%", pct) else "★ Sinergia 0%"
	btn.TextColor3 = UIHelpers.rgbToColor3(if isActive then UITheme.COLORS.accentGold else UITheme.COLORS.textSecondary)
	local stroke = btn:FindFirstChild("ButtonStateStroke") :: UIStroke?
	if stroke then
		stroke.Color = UIHelpers.rgbToColor3(if isActive then UITheme.COLORS.accentPink else UITheme.COLORS.borderSubtle)
		stroke.Thickness = if isActive then 1.8 else 1.4
		stroke.Transparency = if isActive then 0.08 else 0.3
	end
	if allowToast and _lastSynergyPct >= 0 and pct > _lastSynergyPct then
		local topCombo = if #report.activeCombos > 0 then (" • " .. report.activeCombos[1].title) else ""
		HudView.showToast(string.format("★ Sinergia do Palco: +%d%%%s!", pct, topCombo), "success")
	end
	_lastSynergyPct = pct
end

local function refreshStaticState(state: any): ()
	local snap = state.getSnapshot()
	if not snap then
		return
	end
	_isOwner = snap.isOwner == true
	applyResponsiveLayout()

	if _alertBanner then
		local ks = snap.killSwitches
		if ks and ks.MaintenanceMode then
			_alertBanner.Text = "MODO MANUTENÇÃO ATIVO"
			_alertBanner.Visible = true
		elseif ks and ks.FreezePackOpening then
			_alertBanner.Text = "ABERTURA DE PACOTES PAUSADA"
			_alertBanner.Visible = true
		else
			_alertBanner.Visible = false
		end
	end
end

local function refreshCashTick(state: any): ()
	local snap = state.getSnapshot()
	if not snap then
		return
	end
	local balance, uncollected = state.getInterpolatedCash()
	local rate = if snap.economy then snap.economy.moneyPerSec else 0
	local hasCash = uncollected >= 1

	if _cashLabel then
		_cashLabel.Text = UIHelpers.formatCash(balance)
	end
	if _rateLabel then
		local friends = if snap.entitlements then snap.entitlements.friendCount else 0
		local suffix = if friends > 0 then string.format(" (+%dF)", friends) else ""
		_rateLabel.Text = string.format("+%s/s%s", UIHelpers.formatCash(rate), suffix)
	end
	if _uncollectedLabel then
		_uncollectedLabel.Text = UIHelpers.formatCash(uncollected)
		_uncollectedLabel.TextColor3 = UIHelpers.rgbToColor3(
			if hasCash then UITheme.COLORS.accentGold else UITheme.COLORS.textPrimary
		)
	end
	if _collectBtn then
		local stroke = _collectBtn:FindFirstChild("ButtonStateStroke") :: UIStroke?
		if hasCash then
			_collectBtn:SetAttribute("UiDisabled", false)
			_collectBtn.AutoButtonColor = true
			_collectBtn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
			_collectBtn.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary)
			if stroke then
				stroke.Color = UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
				stroke.Thickness = 1.6
				stroke.Transparency = 0.05
			end
		else
			_collectBtn:SetAttribute("UiDisabled", false)
			_collectBtn.AutoButtonColor = true
			_collectBtn.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
			_collectBtn.TextColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
			if stroke then
				stroke.Color = UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle)
				stroke.Thickness = 1.2
				stroke.Transparency = 0.45
			end
		end
	end

	refreshShopBadge(state, snap)

	local guide = _guideBtn
	local title = _guideTitle
	local detail = _guideDetail
	if guide and title and detail then
		local action = getGuideAction(snap, hasCash)
		guide.Visible = action ~= nil
		if action == "shop" then
			title.Text = "Seu primeiro photocard"
			detail.Text = "Ver Debut Pack na loja"
		elseif action == "stage" then
			title.Text = "Sua carta já está rendendo"
			detail.Text = "Visitar meu palco"
		elseif action == "collect" then
			title.Text = "Seu palco está rendendo"
			detail.Text = "Coletar " .. UIHelpers.formatCash(uncollected)
		elseif action == "quests" then
			title.Text = "Recompensa de estreia"
			detail.Text = "Ver missão concluída"
		end
		detail.TextColor3 = UIHelpers.rgbToColor3(
			if action == "shop" then UITheme.COLORS.accentCyan else UITheme.COLORS.accentGold
		)
	end
end

-- Session-only "new card" dot on the Album dock button. Silent baseline on first valid snapshot;
-- cleared whenever the Album is the active nav (any open route goes through setActiveNav("binder")).
local function refreshAlbumDot(state: any): ()
	local snap = state.getSnapshot()
	if not snap or type(snap.indexUnlocked) ~= "table" then
		return
	end
	local count = 0
	for _, unlocked in snap.indexUnlocked do
		if unlocked then
			count += 1
		end
	end
	if _seenUnlocked == nil or _activeNav == "binder" then
		_seenUnlocked = count
	end
	if _albumDot then
		_albumDot.Visible = count > (_seenUnlocked :: number)
	end
end

local _albumState: any = nil

function HudView.setActiveNav(activeTarget: NavTarget?): ()
	_activeNav = activeTarget
	if activeTarget ~= nil then
		cancelStageSpotlight()
		_moreOpen = false
	end
	refreshNavVisuals()
	if _albumState then
		refreshAlbumDot(_albumState)
	end
end

function HudView.showCashPopup(amount: number): ()
	_hasCollectedThisSession = true
	if not _gui or amount < 1 then
		return
	end
	local pop = UIHelpers.createLabel(
		_gui,
		"+" .. UIHelpers.formatCash(amount),
		UDim2.fromOffset(180, 34),
		24,
		"display",
		UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
	)
	pop.AnchorPoint = Vector2.new(0.5, 0.5)
	pop.Position = UDim2.new(0.5, math.random(-28, 28), 0, 76)
	pop.TextXAlignment = Enum.TextXAlignment.Center
	pop.ZIndex = 20
	UIHelpers.addStroke(pop, Color3.new(0, 0, 0), 2.2, 0.1)
	TweenService:Create(pop, TweenInfo.new(0.85, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = pop.Position - UDim2.fromOffset(0, 44),
		TextTransparency = 1,
	}):Play()
	task.delay(0.88, function()
		if pop.Parent then
			pop:Destroy()
		end
	end)
end

function HudView.showToast(message: string, kind: ("info" | "success" | "warning" | "error")?): ()
	HudToasts.push(_toastContainer, { message = message, kind = kind or "info" })
end

local function createNavTile(parent: Instance, item: NavItemDef, layoutOrder: number, onClick: () -> ()): (TextButton, Frame)
	local btn = UIHelpers.createButton({
		parent = parent,
		name = "Nav_" .. item.id,
		text = item.label,
		size = UDim2.new(0.14, -4, 0, 46),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface),
		textColor = UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary),
		textSize = UITheme.TEXT_SIZES.xs,
		radius = UITheme.RADIUS.md,
		minWidth = 44,
		minHeight = 44,
		layoutOrder = layoutOrder,
		borderColor = UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle),
		borderTransparency = 0.5,
		onClick = onClick,
	})
	btn.TextScaled = true
	local textLim = Instance.new("UITextSizeConstraint")
	textLim.MinTextSize = 10
	textLim.MaxTextSize = UITheme.TEXT_SIZES.sm
	textLim.Parent = btn
	UIHelpers.addPadding(btn, 4, 6, 4, 6)

	local topIndicator = Instance.new("Frame")
	topIndicator.Name = "ActiveIndicator"
	topIndicator.AnchorPoint = Vector2.new(0.5, 0)
	topIndicator.Position = UDim2.new(0.5, 0, 0, -2)
	topIndicator.Size = UDim2.new(0.56, 0, 0, 3)
	topIndicator.BackgroundColor3 = item.accent
	topIndicator.BorderSizePixel = 0
	topIndicator.Visible = false
	topIndicator.Parent = btn
	UIHelpers.addCorner(topIndicator, UITheme.RADIUS.pill)

	return btn, topIndicator
end

local function bindCameraViewport(): ()
	if _cameraConn then
		_cameraConn:Disconnect()
		_cameraConn = nil
	end
	local cam = Workspace.CurrentCamera
	if cam then
		_cameraConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(applyResponsiveLayout)
	end
end

function HudView.init(deps: HudDeps): ()
	_trove = Trove.new()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = UIHelpers.createScreenGui(playerGui, "KpopHudGui", UITheme.Z_INDEX.hud)
	_gui = gui
	_hasCollectedThisSession = false
	_onboardingDismissed = false
	_activeNav = nil
	_albumDot = nil
	_seenUnlocked = nil
	_albumState = deps.state
	_isOwner = false
	_moreOpen = false
	_accum = 0
	_locationAccum = 0
	table.clear(_dockItems)
	table.clear(_morePopoverItems)
	_trove:Add(gui)

	-- 1) Unified Top Economy Group (ONE sleek midnight-blue pill centered at top)
	local economyPill = Instance.new("Frame")
	economyPill.Name = "TopEconomyPill"
	economyPill.AnchorPoint = Vector2.new(0.5, 0)
	economyPill.Position = UDim2.new(0.5, 0, 0, 8)
	economyPill.Size = UDim2.new(0.92, 0, 0, 56)
	economyPill.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary)
	economyPill.BackgroundTransparency = 0.02
	economyPill.BorderSizePixel = 0
	economyPill.Parent = gui
	_economyPill = economyPill
	UIHelpers.addCorner(economyPill, UITheme.RADIUS.lg)
	UIHelpers.addStroke(economyPill, UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle), 1.4, 0.25)

	local ecoLim = Instance.new("UISizeConstraint")
	ecoLim.MaxSize = Vector2.new(416, 56)
	ecoLim.MinSize = Vector2.new(0, 52)
	ecoLim.Parent = economyPill

	-- Left: Total Balance + passive $/s
	local balanceBlock = Instance.new("Frame")
	balanceBlock.Name = "BalanceBlock"
	balanceBlock.BackgroundTransparency = 1
	balanceBlock.Position = UDim2.fromOffset(14, 5)
	balanceBlock.Size = UDim2.new(0.45, -18, 1, -10)
	balanceBlock.Parent = economyPill

	_cashLabel = UIHelpers.createLabel(
		balanceBlock,
		"$0",
		UDim2.fromScale(1, 0.58),
		UITheme.TEXT_SIZES.lg,
		"display",
		UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
	)
	local rateLbl = UIHelpers.createLabel(
		balanceBlock,
		"+$0/s",
		UDim2.fromScale(1, 0.42),
		UITheme.TEXT_SIZES.xs,
		"mono",
		UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
	)
	rateLbl.Position = UDim2.fromScale(0, 0.58)
	_rateLabel = rateLbl

	-- Clean vertical divider
	local divider = Instance.new("Frame")
	divider.Name = "InnerDivider"
	divider.AnchorPoint = Vector2.new(0.5, 0.5)
	divider.Position = UDim2.fromScale(0.45, 0.5)
	divider.Size = UDim2.fromOffset(1, 34)
	divider.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle)
	divider.BackgroundTransparency = 0.25
	divider.BorderSizePixel = 0
	divider.Parent = economyPill

	-- Middle: Stage uncollected value
	local stageBlock = Instance.new("Frame")
	stageBlock.Name = "StageUncollectedBlock"
	stageBlock.BackgroundTransparency = 1
	stageBlock.Position = UDim2.new(0.45, 10, 0, 6)
	stageBlock.Size = UDim2.new(0.55, -108, 1, -12)
	stageBlock.Parent = economyPill

	local stageCaption = UIHelpers.createLabel(
		stageBlock,
		"PALCO",
		UDim2.new(1, 0, 0, 14),
		10,
		"heading",
		UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary)
	)
	stageCaption.Name = "StageCaption"

	local uncollectedLbl = UIHelpers.createLabel(
		stageBlock,
		"$0",
		UDim2.new(1, 0, 0, 24),
		UITheme.TEXT_SIZES.sm,
		"mono",
		UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	)
	uncollectedLbl.Position = UDim2.fromOffset(0, 15)
	_uncollectedLabel = uncollectedLbl

	-- Right: Coletar CTA (soft gold when uncollected >= 1, calm dark graphite when $0)
	_collectBtn = UIHelpers.createButton({
		parent = economyPill,
		name = "CollectBtn",
		text = "Coletar",
		size = UDim2.fromOffset(86, 44),
		position = UDim2.new(1, -6, 0.5, 0),
		anchorPoint = Vector2.new(1, 0.5),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface),
		textColor = UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary),
		textSize = UITheme.TEXT_SIZES.sm,
		radius = UITheme.RADIUS.md,
		onClick = function()
			deps.net.sendIntent(Remotes.IntentTypes.CollectCash, {})
		end,
	})

	-- Kill-switch alert banner
	local alert = UIHelpers.createLabel(gui, "", UDim2.new(0.84, 0, 0, 28), UITheme.TEXT_SIZES.xs, "display", Color3.new(1, 1, 1))
	alert.Name = "KillSwitchAlert"
	alert.AnchorPoint = Vector2.new(0.5, 0)
	alert.Position = UDim2.new(0.5, 0, 0, 70)
	alert.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.danger)
	alert.BackgroundTransparency = 0.08
	alert.TextXAlignment = Enum.TextXAlignment.Center
	alert.Visible = false
	UIHelpers.addCorner(alert, UITheme.RADIUS.pill)
	_alertBanner = alert

	-- Non-intrusive Onboarding Guide Pill (dark #101426 glass + thin functional accent stroke)
	local guide = UIHelpers.createButton({
		parent = gui,
		name = "OnboardingGuidePill",
		text = "",
		size = UDim2.new(0.86, 0, 0, 60),
		-- Leave room for the mutation countdown above the navigation dock.
		position = UDim2.new(0.5, 0, 1, -124),
		anchorPoint = Vector2.new(0.5, 1),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary),
		textColor = UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary),
		textSize = UITheme.TEXT_SIZES.xs,
		radius = UITheme.RADIUS.md,
		borderColor = UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle),
		borderTransparency = 0.18,
		onClick = function()
			local snap = deps.state.getSnapshot()
			if not snap then
				return
			end
			local _, uncollected = deps.state.getInterpolatedCash()
			local action = getGuideAction(snap, uncollected >= 1)
			if action == "shop" then
				deps.onNavigate("shop")
			elseif action == "stage" then
				HudView.goToMyStage()
			elseif action == "collect" then
				deps.net.sendIntent(Remotes.IntentTypes.CollectCash, {})
			elseif action == "quests" then
				deps.onNavigate("quests")
			end
		end,
	})
	guide.BackgroundTransparency = 0.06
	local guideLim = guide:FindFirstChildOfClass("UISizeConstraint")
	if guideLim then
		guideLim.MaxSize = Vector2.new(320, 60)
	end
	UIHelpers.addPadding(guide, 5, 12, 5, 12)
	local title = UIHelpers.createLabel(guide, "", UDim2.new(1, -46, 0, 22), 15, "display")
	title.Name = "GuideTitle"
	_guideTitle = title
	local detail = UIHelpers.createLabel(guide, "", UDim2.new(1, -46, 0, 20), 13, "heading")
	detail.Name = "GuideAction"
	detail.Position = UDim2.fromOffset(0, 24)
	_guideDetail = detail
	UIHelpers.createButton({
		parent = guide, name = "DismissGuide", text = "×",
		size = UDim2.fromOffset(44, 44), position = UDim2.fromScale(1, 0.5),
		anchorPoint = Vector2.new(1, 0.5), textSize = 16,
		onClick = function()
			_onboardingDismissed = true
			guide.Visible = false
		end,
	})
	guide.Visible = false
	_guideBtn = guide

	-- 2) Unified Compact Location Control (Praça | Meu Palco)
	local locPill = Instance.new("Frame")
	locPill.Name = "LocationControlPill"
	locPill.AnchorPoint = Vector2.new(1, 0)
	locPill.Position = UDim2.new(1, -12, 0, 10)
	locPill.Size = UDim2.fromOffset(180, 50)
	locPill.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary)
	locPill.BackgroundTransparency = 0.06
	locPill.BorderSizePixel = 0
	locPill.Parent = gui
	UIHelpers.addCorner(locPill, UITheme.RADIUS.pill)
	UIHelpers.addStroke(locPill, UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle), 1.4, 0.25)
	UIHelpers.addPadding(locPill, 3, 4, 3, 4)
	_locationPill = locPill

	local locLayout = Instance.new("UIListLayout")
	locLayout.FillDirection = Enum.FillDirection.Horizontal
	locLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	locLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	locLayout.Padding = UDim.new(0, 4)
	locLayout.Parent = locPill

	_plazaSegBtn = UIHelpers.createButton({
		parent = locPill,
		name = "SegPlazaBtn",
		text = "● Praça",
		size = UDim2.new(0.5, -2, 0, 44),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface),
		textColor = UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary),
		textSize = UITheme.TEXT_SIZES.xs,
		radius = UITheme.RADIUS.pill,
		onClick = function()
			cancelStageSpotlight()
			warpCharacter(CFrame.lookAt(Vector3.new(0, 4, 26), Vector3.new(0, 4, 0)))
		end,
	})
	_stageSegBtn = UIHelpers.createButton({
		parent = locPill,
		name = "SegStageBtn",
		text = "→ Palco",
		size = UDim2.new(0.5, -2, 0, 44),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface),
		textColor = UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary),
		textSize = UITheme.TEXT_SIZES.xs,
		radius = UITheme.RADIUS.pill,
		onClick = function()
			HudView.goToMyStage()
		end,
	})

	-- 2b) Stage Synergy Pill (top-left on Desktop, below Economy Bar left on Mobile)
	local synBtn = UIHelpers.createButton({
		parent = gui,
		name = "StageSynergyPill",
		text = "★ Sinergia 0%",
		size = UDim2.fromOffset(164, 50),
		position = UDim2.fromOffset(12, 10),
		anchorPoint = Vector2.new(0, 0),
		bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary),
		textColor = UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary),
		textSize = UITheme.TEXT_SIZES.xs,
		radius = UITheme.RADIUS.pill,
		borderColor = UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle),
		borderTransparency = 0.25,
		onClick = function()
			deps.onNavigate("synergy")
		end,
	})
	synBtn.BackgroundTransparency = 0.06
	UIHelpers.addPadding(synBtn, 4, 12, 4, 12)
	_synergyPillBtn = synBtn
	_lastSynergyPct = -1

	_toastContainer = HudToasts.createStack(gui)

	-- 3) Simplified Calm-Dark Bottom Navigation Dock + Mobile "Mais" Popover
	local dock = Instance.new("Frame")
	dock.Name = "NavDock"
	dock.AnchorPoint = Vector2.new(0.5, 1)
	dock.Position = UDim2.new(0.5, 0, 1, -14)
	dock.Size = UDim2.new(0.96, 0, 0, 58)
	dock.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary)
	dock.BackgroundTransparency = 0.02
	dock.BorderSizePixel = 0
	dock.Parent = gui
	UIHelpers.addCorner(dock, UITheme.RADIUS.lg)
	UIHelpers.addStroke(dock, UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle), 1.4, 0.25)
	UIHelpers.addPadding(dock, 6, 6, 6, 6)
	_dock = dock

	local dockLim = Instance.new("UISizeConstraint")
	dockLim.MaxSize = Vector2.new(780, 62)
	dockLim.Parent = dock
	_dockLimit = dockLim

	local dockLayout = Instance.new("UIListLayout")
	dockLayout.FillDirection = Enum.FillDirection.Horizontal
	dockLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	dockLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	dockLayout.SortOrder = Enum.SortOrder.LayoutOrder
	dockLayout.Padding = UDim.new(0, 4)
	dockLayout.Parent = dock

	local navDefs: { NavItemDef } = {
		{ id = "shop", icon = "✦", label = "Loja", accent = UIHelpers.rgbToColor3(UITheme.COLORS.accentPink), mobilePrimary = true, ownerOnly = false },
		{ id = "inventory", icon = "▤", label = "Cartas", accent = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan), mobilePrimary = true, ownerOnly = false },
		{ id = "binder", icon = "◈", label = "Álbum", accent = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan), mobilePrimary = true, ownerOnly = false },
		{ id = "quests", icon = "★", label = "Missões", accent = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan), mobilePrimary = true, ownerOnly = false },
		{ id = "trade", icon = "⇄", label = "Trocas", accent = UIHelpers.rgbToColor3(UITheme.COLORS.accentPink), mobilePrimary = false, ownerOnly = false },
		{ id = "wheel", icon = "◎", label = "Roleta", accent = UIHelpers.rgbToColor3(UITheme.COLORS.accentGold), mobilePrimary = false, ownerOnly = false },
		{ id = "craft", icon = "✦", label = "Craft Lab", accent = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan), mobilePrimary = false, ownerOnly = false },
		{ id = "passes", icon = "♛", label = "Passes", accent = UIHelpers.rgbToColor3(UITheme.COLORS.accentGold), mobilePrimary = false, ownerOnly = false },
		{ id = "settings", icon = "⚙", label = "Config", accent = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan), mobilePrimary = false, ownerOnly = false },
		{ id = "director", icon = "⚡", label = "Diretor", accent = UIHelpers.rgbToColor3(UITheme.COLORS.danger), mobilePrimary = false, ownerOnly = true },
	}

	-- Mobile overflow popover (anchored directly above bottom-right of dock)
	local morePopover = Instance.new("ScrollingFrame")
	morePopover.CanvasSize = UDim2.fromOffset(0, 0)
	morePopover.AutomaticCanvasSize = Enum.AutomaticSize.Y
	morePopover.ScrollingDirection = Enum.ScrollingDirection.Y
	morePopover.ScrollBarThickness = 3
	morePopover.Name = "MoreNavPopover"
	morePopover.AnchorPoint = Vector2.new(1, 1)
	morePopover.Position = UDim2.new(0.98, 0, 1, -74)
	morePopover.Size = UDim2.fromOffset(176, 170)
	morePopover.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary)
	morePopover.BackgroundTransparency = 0.04
	morePopover.BorderSizePixel = 0
	morePopover.Visible = false
	morePopover.ZIndex = 12
	morePopover.Parent = gui
	UIHelpers.addCorner(morePopover, UITheme.RADIUS.lg)
	UIHelpers.addStroke(morePopover, UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle), 1.5, 0.2)
	UIHelpers.addPadding(morePopover, 8, 8, 8, 8)
	_morePopover = morePopover

	local popLayout = Instance.new("UIListLayout")
	popLayout.FillDirection = Enum.FillDirection.Vertical
	popLayout.SortOrder = Enum.SortOrder.LayoutOrder
	popLayout.Padding = UDim.new(0, 6)
	popLayout.Parent = morePopover

	for idx, def in navDefs do
		local targetId = def.id
		if targetId == "trade" and GameConfig.TRADING_ENABLED ~= true then
			-- Trading is globally OFF: no dead-end entry in the dock or in "Mais".
			continue
		end
		local btn, ind = createNavTile(dock, def, idx, function()
			_moreOpen = false
			deps.onNavigate(targetId)
		end)
		if targetId == "shop" then
			local badge = UIHelpers.createLabel(btn, "", UDim2.fromOffset(18, 18), 11, "display", UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary))
			badge.Name = "PacksReadyBadge"
			badge.AnchorPoint = Vector2.new(1, 0)
			badge.Position = UDim2.new(1, 4, 0, -4)
			badge.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
			badge.BackgroundTransparency = 0
			badge.TextXAlignment = Enum.TextXAlignment.Center
			badge.ZIndex = btn.ZIndex + 2
			badge.Visible = false
			UIHelpers.addCorner(badge, UITheme.RADIUS.pill)
			UIHelpers.addStroke(badge, UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary), 1.5, 0)
			_shopBadge = badge
			_shopBadgeCount = -1
		end
		if targetId == "binder" then
			local dot = Instance.new("Frame")
			dot.Name = "NewCardDot"
			dot.AnchorPoint = Vector2.new(1, 0)
			dot.Position = UDim2.new(1, 0, 0, 0)
			dot.Size = UDim2.fromOffset(8, 8)
			dot.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.accentGold)
			dot.BorderSizePixel = 0
			dot.Visible = false
			dot.ZIndex = btn.ZIndex + 2
			dot.Parent = btn
			UIHelpers.addCorner(dot, UITheme.RADIUS.pill)
			_albumDot = dot
		end
		table.insert(_dockItems, {
			id = targetId,
			button = btn,
			indicator = ind,
			accent = def.accent,
			ownerOnly = def.ownerOnly,
			mobilePrimary = def.mobilePrimary,
		})

		if not def.mobilePrimary then
			local popBtn, popInd = createNavTile(morePopover, def, idx, function()
				_moreOpen = false
				refreshNavVisuals()
				deps.onNavigate(targetId)
			end)
			popBtn.Size = UDim2.new(1, 0, 0, 46)
			popBtn.ZIndex = 13
			table.insert(_morePopoverItems, {
				id = targetId,
				button = popBtn,
				indicator = popInd,
				accent = def.accent,
				ownerOnly = def.ownerOnly,
				mobilePrimary = false,
			})
		end
	end

	-- Mobile "Mais" toggle button (5th slot on viewports < 760px)
	local moreDef: NavItemDef = {
		id = "settings",
		icon = "⋯",
		label = "Mais",
		accent = UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan),
		mobilePrimary = true,
		ownerOnly = false,
	}
	local moreBtn, moreInd = createNavTile(dock, moreDef, 90, function()
		_moreOpen = not _moreOpen
		refreshNavVisuals()
	end)
	moreBtn.Name = "Nav_more"
	moreBtn.Visible = false
	_moreBtn = moreBtn
	_moreIndicator = moreInd

	-- Viewport responsive listener
	bindCameraViewport()
	_trove:Connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), function()
		bindCameraViewport()
		applyResponsiveLayout()
	end)
	_trove:Add(function()
		if _cameraConn then
			_cameraConn:Disconnect()
			_cameraConn = nil
		end
	end)

	-- State subscriptions
	_trove:Add(deps.state.subscribe("snapshot", function()
		refreshStaticState(deps.state)
		refreshCashTick(deps.state)
		refreshSynergyBadge(deps.state, false)
		refreshAlbumDot(deps.state)
	end))
	_trove:Add(deps.state.subscribe("index", function()
		refreshAlbumDot(deps.state)
	end))
	_trove:Add(deps.state.subscribe("slots", function()
		refreshSynergyBadge(deps.state, true)
	end))
	_trove:Add(deps.state.subscribe("cards", function()
		refreshSynergyBadge(deps.state, false)
	end))
	_trove:Add(deps.state.subscribe("killSwitches", function()
		refreshStaticState(deps.state)
	end))
	_trove:Add(deps.state.subscribe("liveEvent", function()
		refreshCashTick(deps.state)
	end))
	_trove:Add(deps.state.subscribe("toast", function(payload: any)
		HudToasts.push(_toastContainer, payload)
	end))
	_trove:Connect(RunService.RenderStepped, function(dt: number)
		_accum += dt
		if _accum >= 0.1 then
			_accum = 0
			refreshCashTick(deps.state)
		end
		_locationAccum += dt
		if _locationAccum >= 0.25 then
			_locationAccum = 0
			refreshLocationIndicator()
		end
	end)

	applyResponsiveLayout()
	refreshStaticState(deps.state)
	refreshCashTick(deps.state)
	refreshSynergyBadge(deps.state, false)
	refreshLocationIndicator()
	refreshAlbumDot(deps.state)
end

function HudView.destroy(): ()
	cancelStageSpotlight()
	table.clear(_dockItems)
	table.clear(_morePopoverItems)
	_activeNav = nil
	_albumDot = nil
	_shopBadge = nil
	_shopBadgeCount = -1
	_seenUnlocked = nil
	_albumState = nil
	_moreOpen = false
	_economyPill = nil
	_guideTitle = nil
	_guideDetail = nil
	_dock = nil
	_dockLimit = nil
	_moreBtn = nil
	_moreIndicator = nil
	_morePopover = nil
	_locationPill = nil
	_plazaSegBtn = nil
	_stageSegBtn = nil
	_synergyPillBtn = nil
	_lastSynergyPct = -1
	if _trove then
		_trove:Clean()
		_trove = nil
	end
end

return HudView
