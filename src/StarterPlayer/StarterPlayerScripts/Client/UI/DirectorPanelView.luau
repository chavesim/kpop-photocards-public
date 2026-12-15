--!strict
-- Owner-only Director Panel for Kpop Cards (QA / Emergência / Saúde & Triagem).
-- Security gate: renders NOTHING unless snapshot.isOwner == true AND GameConfig.isOwner() passes.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local DirectorEmergencyTab = require(script.Parent:WaitForChild("DirectorEmergencyTab"))
local DirectorHealthTab = require(script.Parent:WaitForChild("DirectorHealthTab"))
local DirectorQaTab = require(script.Parent:WaitForChild("DirectorQaTab"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

type TabId = "qa" | "emergency" | "health"

local DirectorPanelView = {}

local _trove: any = nil
local _net: any = nil
local _state: any = nil
local _shell: UIHelpers.ModalShell? = nil
local _activeTab: TabId = "qa"
local _tabBtns: { [TabId]: TextButton } = {}
local _qaHandle: DirectorQaTab.DirectorTabHandle? = nil
local _emgHandle: DirectorEmergencyTab.DirectorTabHandle? = nil
local _healthHandle: DirectorHealthTab.HealthTabHandle? = nil

local function isAuthorizedOwner(stateController: any): boolean
	local snap = if stateController then stateController.getSnapshot() else nil
	if not snap or snap.isOwner ~= true then
		return false
	end
	local plr = Players.LocalPlayer
	if not plr then
		return false
	end
	return GameConfig.isOwner(plr.UserId, RunService:IsStudio(), game.CreatorId)
end

local function sendCommand(command: string, args: { [string]: any }?): ()
	if not isAuthorizedOwner(_state) then
		return
	end
	if _net then
		_net.sendIntent(Remotes.IntentTypes.DirectorCommand, {
			command = command,
			args = args or {},
		})
	end
end

local function refreshTabs(): ()
	if _qaHandle then
		_qaHandle.frame.Visible = _activeTab == "qa"
		_qaHandle.refresh()
	end
	if _emgHandle then
		_emgHandle.frame.Visible = _activeTab == "emergency"
		_emgHandle.refresh()
	end
	if _healthHandle then
		_healthHandle.frame.Visible = _activeTab == "health"
		_healthHandle.refresh()
	end
	for id, btn in _tabBtns do
		local active = id == _activeTab
		btn.BackgroundColor3 = if active
			then UIHelpers.rgbToColor3(UITheme.COLORS.accentPink)
			else UIHelpers.rgbToColor3(UITheme.COLORS.bgElevated)
	end
end

function DirectorPanelView.init(netController: any, stateController: any): ()
	_net = netController
	_state = stateController

	-- Hard client gate: never construct Director UI for non-owners (idempotent)
	if _shell or not isAuthorizedOwner(stateController) then
		return
	end

	_trove = Trove.new()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local shell = UIHelpers.createModalShell(
		playerGui,
		"KpopDirectorPanelGui",
		"Director Panel (OWNER)",
		UITheme.Z_INDEX.directorPanel,
		function()
			DirectorPanelView.close()
		end
	)
	_shell = shell
	_trove:Add(shell.gui)

	local tabBar = Instance.new("Frame")
	tabBar.Name = "DirectorTabs"
	tabBar.Size = UDim2.new(1, 0, 0, 48)
	tabBar.BackgroundTransparency = 1
	tabBar.Parent = shell.content

	local tLayout = Instance.new("UIListLayout")
	tLayout.FillDirection = Enum.FillDirection.Horizontal
	tLayout.Padding = UDim.new(0, 8)
	tLayout.Parent = tabBar

	local tabs: { { id: TabId, label: string } } = {
		{ id = "qa", label = "QA / Simulação" },
		{ id = "emergency", label = "Emergência" },
		{ id = "health", label = "Saúde / Triagem" },
	}
	for i, t in tabs do
		local btn = UIHelpers.createButton({
			parent = tabBar,
			text = t.label,
			size = UDim2.new(0.32, 0, 0, 44),
			textSize = UITheme.TEXT_SIZES.xs,
			layoutOrder = i,
			onClick = function()
				_activeTab = t.id
				refreshTabs()
			end,
		})
		_tabBtns[t.id] = btn
	end

	local body = Instance.new("Frame")
	body.Name = "TabBody"
	body.Position = UDim2.fromOffset(0, 56)
	body.Size = UDim2.new(1, 0, 1, -56)
	body.BackgroundTransparency = 1
	body.Parent = shell.content

	_qaHandle = DirectorQaTab.build(body, sendCommand, netController, stateController)
	_emgHandle = DirectorEmergencyTab.build(body, sendCommand, stateController)
	_healthHandle = DirectorHealthTab.build(body, sendCommand, stateController)

	for _, key in { "entitlements", "killSwitches", "brokenAssets", "snapshot" } do
		_trove:Add(stateController.subscribe(key, refreshTabs))
	end
	_trove:Add(stateController.subscribe("directorResponse", function(resp: any)
		if _healthHandle then
			_healthHandle.onDirectorResponse(resp)
		end
		refreshTabs()
	end))

	refreshTabs()
end

function DirectorPanelView.open(): ()
	if not isAuthorizedOwner(_state) then
		return
	end
	if not _shell then
		DirectorPanelView.init(_net, _state)
	end
	if _shell then
		_shell.gui.Enabled = true
		refreshTabs()
	end
end

function DirectorPanelView.close(): ()
	if _shell then
		_shell.gui.Enabled = false
	end
end

function DirectorPanelView.isOpen(): boolean
	return _shell ~= nil and _shell.gui.Enabled
end

function DirectorPanelView.destroy(): ()
	if _trove then
		_trove:Clean()
		_trove = nil
	end
	_shell = nil
	table.clear(_tabBtns)
end

return DirectorPanelView
