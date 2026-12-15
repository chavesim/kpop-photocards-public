--!strict
-- Client boot orchestrator for Kpop Cards.
-- Waits for ReplicatedStorage.Shared, boots controllers with Trove, hydrates initial GetSnapshot,
-- mounts all mobile-first views, and wires single-modal navigation (unloading offscreen images).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))

local Controllers = script:WaitForChild("Controllers")
local UI = script:WaitForChild("UI")

local AudioVfxController = require(Controllers:WaitForChild("AudioVfxController"))
local DayNightController = require(Controllers:WaitForChild("DayNightController"))
local NetController = require(Controllers:WaitForChild("NetController"))
local PlotVisualController = require(Controllers:WaitForChild("PlotVisualController"))
local StateController = require(Controllers:WaitForChild("StateController"))
local WorldAmbienceController = require(Controllers:WaitForChild("WorldAmbienceController"))

local ActivityModalView = require(UI:WaitForChild("ActivityModalView"))
local BinderView = require(UI:WaitForChild("BinderView"))
local DirectorPanelView = require(UI:WaitForChild("DirectorPanelView"))
local HudView = require(UI:WaitForChild("HudView"))
local TradeView = require(UI:WaitForChild("TradeView"))
local InventoryView = require(UI:WaitForChild("InventoryView"))
local LiveEventBanner = require(UI:WaitForChild("LiveEventBanner"))
local OfflineModalView = require(UI:WaitForChild("OfflineModalView"))
local PackOpeningView = require(UI:WaitForChild("PackOpeningView"))
local ProgressionModalView = require(UI:WaitForChild("ProgressionModalView"))
local SettingsModalView = require(UI:WaitForChild("SettingsModalView"))
local ShopView = require(UI:WaitForChild("ShopView"))
local SynergyModalView = require(UI:WaitForChild("SynergyModalView"))

local bootTrove = Trove.new()

-- 1) Boot networking & state controllers
NetController.init()
bootTrove:Add(function()
	NetController.destroy()
end)

StateController.init(NetController)
bootTrove:Add(function()
	StateController.destroy()
end)

-- 2) Boot audio/VFX, Day/Night cycle & 3D plot visuals (70-stud LOD culling)
AudioVfxController.init(NetController, StateController)
bootTrove:Add(function()
	AudioVfxController.destroy()
end)

DayNightController.init(StateController)
bootTrove:Add(function()
	DayNightController.destroy()
end)

PlotVisualController.init(NetController, StateController)
bootTrove:Add(function()
	PlotVisualController.destroy()
end)

-- 3) Hydrate initial snapshot (bounded retry while server ProfileService finishes loading)
local snapshot = nil
for attempt = 1, 15 do
	snapshot = StateController.hydrate()
	if snapshot then
		break
	end
	task.wait(math.min(0.4 * attempt, 2.0))
end

if not snapshot then
	warn("[KpopCards Client] Initial GetSnapshot hydration timed out; awaiting Snapshot push")
end

-- 4) Single-modal navigation coordinator (closes peer modals, tracks active nav, clears virtualized images)
local _activeNavTarget: HudView.NavTarget? = nil

local function setActiveNav(target: HudView.NavTarget?): ()
	if _activeNavTarget ~= target then
		_activeNavTarget = target
		HudView.setActiveNav(target)
	end
end

local function detectOpenNavTarget(): HudView.NavTarget?
	local activity = ActivityModalView.getOpenScreen()
	if ShopView.isOpen() then
		return if _activeNavTarget == "passes" then "passes" else "shop"
	elseif TradeView.isOpen() then
		return "trade"
	elseif InventoryView.isOpen() then
		return "inventory"
	elseif BinderView.isOpen() then
		return "binder"
	elseif ProgressionModalView.isOpen() then
		return "quests"
	elseif activity then
		return activity
	elseif SettingsModalView.isOpen() then
		return "settings"
	elseif DirectorPanelView.isOpen() then
		return "director"
	elseif SynergyModalView.isOpen() then
		return "synergy"
	end
	return nil
end

local function closeAllPanels(): ()
	ShopView.close()
	InventoryView.close()
	TradeView.close()
	BinderView.close()
	ProgressionModalView.close()
	ActivityModalView.close()
	SettingsModalView.close()
	DirectorPanelView.close()
	SynergyModalView.close()
	setActiveNav(nil)
end

local function handleNavigate(target: HudView.NavTarget, focusFirstCard: boolean?): ()
	if target == "shop" then
		local reopen = (not ShopView.isOpen()) or _activeNavTarget ~= "shop"
		closeAllPanels()
		if reopen then
			ShopView.open("packs")
			setActiveNav("shop")
		end
	elseif target == "passes" then
		local reopen = (not ShopView.isOpen()) or _activeNavTarget ~= "passes"
		closeAllPanels()
		if reopen then
			ShopView.open("passes")
			setActiveNav("passes")
		end
	elseif target == "inventory" then
		local reopen = not InventoryView.isOpen()
		closeAllPanels()
		if reopen then
			InventoryView.open()
			setActiveNav("inventory")
		end
	elseif target == "trade" then
		local reopen = not TradeView.isOpen()
		closeAllPanels()
		if reopen then
			TradeView.open()
			setActiveNav("trade")
		end
	elseif target == "binder" then
		local reopen = focusFirstCard == true or not BinderView.isOpen()
		closeAllPanels()
		if reopen then
			BinderView.open(focusFirstCard)
			setActiveNav("binder")
		end
	elseif target == "quests" then
		local reopen = not ProgressionModalView.isOpen()
		closeAllPanels()
		if reopen then
			ProgressionModalView.open("quests")
			setActiveNav("quests")
		end
	elseif target == "wheel" or target == "craft" then
		local reopen = ActivityModalView.getOpenScreen() ~= target
		closeAllPanels()
		if reopen then
			ActivityModalView.open(target)
			setActiveNav(target)
		end
	elseif target == "settings" then
		local reopen = not SettingsModalView.isOpen()
		closeAllPanels()
		if reopen then
			SettingsModalView.open()
			setActiveNav("settings")
		end
	elseif target == "director" then
		local reopen = not DirectorPanelView.isOpen()
		closeAllPanels()
		if reopen then
			DirectorPanelView.open()
			setActiveNav("director")
		end
	elseif target == "synergy" then
		local reopen = not SynergyModalView.isOpen()
		closeAllPanels()
		if reopen then
			SynergyModalView.open()
			setActiveNav("synergy")
		end
	end
end

-- 5) Mount UI views
ShopView.init(NetController, StateController)
bootTrove:Add(function()
	ShopView.destroy()
end)

TradeView.init(NetController, StateController)
bootTrove:Add(TradeView.destroy)

InventoryView.init(NetController, StateController)
bootTrove:Add(function()
	InventoryView.destroy()
end)

BinderView.init(NetController, StateController)
bootTrove:Add(function()
	BinderView.destroy()
end)

ProgressionModalView.init(NetController, StateController)
bootTrove:Add(function()
	ProgressionModalView.destroy()
end)

ActivityModalView.init(NetController, StateController)
bootTrove:Add(function()
	ActivityModalView.destroy()
end)

LiveEventBanner.init(StateController)
bootTrove:Add(function()
	LiveEventBanner.destroy()
end)

SettingsModalView.init(StateController)
bootTrove:Add(function()
	SettingsModalView.destroy()
end)

SynergyModalView.init(StateController)
bootTrove:Add(function()
	SynergyModalView.destroy()
end)

local reopenShopAfterPack = false
local firstRevealedCardUid: string? = nil
PackOpeningView.init(NetController, StateController, AudioVfxController, {
	onFirstCardRevealed = function(defId: number, uid: string)
		BinderView.setFirstRevealedCard(defId, uid)
		firstRevealedCardUid = if uid ~= "" then uid else nil
	end,
	onViewInAlbum = function(defId: number, uid: string)
		-- 2.03-preview: "Ver no álbum" opens the album on the card that was just revealed.
		BinderView.focusCard(defId, uid)
	end,
	onVisibilityChanged = function(isOpen: boolean, action: PackOpeningView.RevealAction?)
		if isOpen then
			reopenShopAfterPack = ShopView.isOpen()
			if reopenShopAfterPack then
				ShopView.close()
				setActiveNav(nil)
			end
		elseif action == "album" then
			reopenShopAfterPack = false
			handleNavigate("binder", true)
		elseif action == "stage" and HudView.goToMyStage(firstRevealedCardUid) then
			reopenShopAfterPack = false
			closeAllPanels()
		elseif reopenShopAfterPack then
			reopenShopAfterPack = false
			ShopView.open("packs")
			setActiveNav("shop")
		end
	end,
})
bootTrove:Add(function()
	PackOpeningView.destroy()
end)

OfflineModalView.init(StateController)
bootTrove:Add(function()
	OfflineModalView.destroy()
end)

-- Owner-only Director Panel (init enforces isOwner gate and constructs nothing for non-owners)
DirectorPanelView.init(NetController, StateController)
bootTrove:Add(function()
	DirectorPanelView.destroy()
end)

-- If snapshot arrived late via push, allow owner Director Panel to mount once authorized
bootTrove:Add(StateController.subscribe("snapshot", function()
	DirectorPanelView.init(NetController, StateController)
end))

HudView.init({
	net = NetController,
	state = StateController,
	onNavigate = handleNavigate,
})
bootTrove:Add(function()
	HudView.destroy()
end)
bootTrove:Add(AudioVfxController.onCashCollected(function(amount: number)
	HudView.showCashPopup(amount)
end))

-- Desktop keyboard shortcuts (ignored when typing in a TextBox)
bootTrove:Connect(UserInputService.InputBegan, function(input: InputObject, gameProcessed: boolean)
	if gameProcessed or input.UserInputType ~= Enum.UserInputType.Keyboard then
		return
	end
	if input.KeyCode == Enum.KeyCode.B then
		handleNavigate("shop")
	elseif input.KeyCode == Enum.KeyCode.G then
		handleNavigate("inventory")
	elseif input.KeyCode == Enum.KeyCode.I then
		handleNavigate("binder")
	elseif input.KeyCode == Enum.KeyCode.Q then
		handleNavigate("quests")
	elseif input.KeyCode == Enum.KeyCode.F then
		handleNavigate("wheel")
	elseif input.KeyCode == Enum.KeyCode.Y then
		handleNavigate("synergy")
	elseif input.KeyCode == Enum.KeyCode.C then
		NetController.sendIntent(Remotes.IntentTypes.CollectCash, {})
	elseif input.KeyCode == Enum.KeyCode.Escape then
		closeAllPanels()
	end
end)

WorldAmbienceController.init({
	onOpenShop = function()
		handleNavigate("shop")
	end,
	onOpenBinder = function()
		handleNavigate("binder")
	end,
	onOpenWheel = function()
		closeAllPanels()
		ActivityModalView.open("wheel")
		setActiveNav("wheel")
	end,
	onOpenCraft = function()
		closeAllPanels()
		ActivityModalView.open("craft")
		setActiveNav("craft")
	end,
	onOpenQuests = function()
		closeAllPanels()
		ProgressionModalView.open("quests")
		setActiveNav("quests")
	end,
})
bootTrove:Add(function()
	WorldAmbienceController.destroy()
end)

-- Keep bottom nav active indicator synced when modals are closed via their X button or backdrop
local _navSyncAccum = 0
bootTrove:Connect(RunService.Heartbeat, function(dt: number)
	if _activeNavTarget == nil then
		return
	end
	_navSyncAccum += dt
	if _navSyncAccum < 0.2 then
		return
	end
	_navSyncAccum = 0
	setActiveNav(detectOpenNavTarget())
end)

-- Cleanup on LocalPlayer removal
local localPlayer = Players.LocalPlayer
if localPlayer then
	bootTrove:Connect(localPlayer.AncestryChanged, function(_, parent)
		if not parent then
			bootTrove:Clean()
		end
	end)
end
