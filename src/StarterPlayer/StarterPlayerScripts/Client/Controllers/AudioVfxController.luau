--!strict
-- Lightweight 100% client-side VFX, SFX, and global Rare Pull Banner controller.
-- Listens to VfxEvent (UnreliableRemoteEvent) and respects settings.sfxMuted.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest"))
local MutationsConfig = require(Shared:WaitForChild("Config"):WaitForChild("MutationsConfig"))
local RaritiesConfig = require(Shared:WaitForChild("Config"):WaitForChild("RaritiesConfig"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove"))
local UIHelpers = require(script.Parent.Parent:WaitForChild("UI"):WaitForChild("UIHelpers"))

local AudioVfxController = {}

local _trove: any = nil
local _state: any = nil
local _bannerGui: ScreenGui? = nil
local _bannerFrame: Frame? = nil
local _bannerLabel: TextLabel? = nil
local _bannerStroke: UIStroke? = nil
local _bannerSeq = 0
local _packOpenedHandlers: { (any) -> () } = {}
local _cashCollectedHandlers: { (number) -> () } = {}

type PackCue = "arrive" | "charge" | "tear" | "reveal"
type PackVoice = "Arrive" | "Charge" | "Tear" | "RevealHappy" | "RevealJackpot" | "FallbackChime1" | "FallbackChime2" | "FallbackChime3"

-- Optional cloud rbxassetid://<ID> overrides when assets/sounds/*.wav are uploaded for live publish.
local CLOUD_PACK_ASSETS: { [string]: string } = {
	Arrive = "",
	Charge = "",
	Tear = "",
	RevealHappy = "",
	RevealJackpot = "",
}

local STUDIO_PACK_ASSETS: { [string]: string } = {
	Arrive = "rbxasset://sounds/kpop_packs/pack_arrive.wav",
	Charge = "rbxasset://sounds/kpop_packs/pack_charge.wav",
	Tear = "rbxasset://sounds/kpop_packs/pack_tear.wav",
	RevealHappy = "rbxasset://sounds/kpop_packs/pack_reveal_happy.wav",
	RevealJackpot = "rbxasset://sounds/kpop_packs/pack_reveal_jackpot.wav",
}

local _packVoices: { [PackVoice]: Sound } = {}
local _useCustomPackAudio = false
local _packSequence = 0

local function isMuted(): boolean
	local snap = if _state then _state.getSnapshot() else nil
	return snap ~= nil and snap.settings ~= nil and snap.settings.sfxMuted == true
end

local function setupPackAudio(): ()
	local group = Instance.new("SoundGroup")
	group.Name = "KpopPackSfx"
	group.Volume = 0.92
	group.Parent = SoundService
	_trove:Add(group)

	local isStudio = RunService:IsStudio()
	local hasAllCloud = true
	for _, key in { "Arrive", "Charge", "Tear", "RevealHappy", "RevealJackpot" } do
		if CLOUD_PACK_ASSETS[key] == "" then
			hasAllCloud = false
			break
		end
	end
	_useCustomPackAudio = hasAllCloud or isStudio

	local assets: { [PackVoice]: string } = {
		Arrive = if CLOUD_PACK_ASSETS.Arrive ~= "" then CLOUD_PACK_ASSETS.Arrive elseif isStudio then STUDIO_PACK_ASSETS.Arrive else "rbxasset://sounds/electronicpingshort.wav",
		Charge = if CLOUD_PACK_ASSETS.Charge ~= "" then CLOUD_PACK_ASSETS.Charge elseif isStudio then STUDIO_PACK_ASSETS.Charge else "rbxasset://sounds/electronicpingshort.wav",
		Tear = if CLOUD_PACK_ASSETS.Tear ~= "" then CLOUD_PACK_ASSETS.Tear elseif isStudio then STUDIO_PACK_ASSETS.Tear else "rbxasset://sounds/electronicpingshort.wav",
		RevealHappy = if CLOUD_PACK_ASSETS.RevealHappy ~= "" then CLOUD_PACK_ASSETS.RevealHappy elseif isStudio then STUDIO_PACK_ASSETS.RevealHappy else "rbxasset://sounds/electronicpingshort.wav",
		RevealJackpot = if CLOUD_PACK_ASSETS.RevealJackpot ~= "" then CLOUD_PACK_ASSETS.RevealJackpot elseif isStudio then STUDIO_PACK_ASSETS.RevealJackpot else "rbxasset://sounds/electronicpingshort.wav",
		FallbackChime1 = "rbxasset://sounds/electronicpingshort.wav",
		FallbackChime2 = "rbxasset://sounds/electronicpingshort.wav",
		FallbackChime3 = "rbxasset://sounds/electronicpingshort.wav",
	}

	local sounds: { Sound } = {}
	for name, asset in assets do
		local sound = Instance.new("Sound")
		sound.Name = name
		sound.SoundId = asset
		sound.SoundGroup = group
		sound.Parent = group
		_packVoices[name :: PackVoice] = sound
		table.insert(sounds, sound)
	end
	task.spawn(function()
		pcall(function()
			ContentProvider:PreloadAsync(sounds)
		end)
	end)
end

function AudioVfxController.stopPackAudio(): ()
	_packSequence += 1
	for _, sound in _packVoices do
		sound:Stop()
	end
end

function AudioVfxController.playPackCue(cue: PackCue, rank: number?, compact: boolean?): ()
	if isMuted() then
		return
	end
	local sequence = _packSequence
	local function play(name: PackVoice, delaySeconds: number, speed: number, volume: number): ()
		local function start(): ()
			local voice = _packVoices[name]
			if sequence ~= _packSequence or not voice or isMuted() then
				return
			end
			voice:Stop()
			voice.PlaybackSpeed = speed
			voice.Volume = volume
			voice:Play()
		end
		if delaySeconds == 0 then
			start()
		else
			task.delay(delaySeconds, start)
		end
	end

	if _useCustomPackAudio then
		if cue == "arrive" then
			play("Arrive", 0, 1.02, 0.78)
		elseif cue == "charge" then
			play("Charge", 0, 1.04, 0.76)
		elseif cue == "tear" then
			play("Tear", 0, 1.04, 0.88)
		else
			local rarity = rank or 1
			if rarity >= 3 then
				local speed = if rarity >= 5 then 1.06 else 1.0
				play("RevealJackpot", 0, speed, 0.92)
			else
				local speed = if compact then 1.08 else 1.02
				play("RevealHappy", 0, speed, 0.85)
			end
		end
		return
	end

	-- Cheerful bright major-triad sparkle fallback (for live servers before uploading custom WAVs)
	if cue == "arrive" then
		play("FallbackChime1", 0, 1.18, 0.42)
		play("FallbackChime2", 0.08, 1.50, 0.46)
	elseif cue == "charge" then
		play("FallbackChime1", 0, 1.12, 0.34)
		play("FallbackChime2", 0.11, 1.33, 0.38)
		play("FallbackChime3", 0.22, 1.58, 0.44)
	elseif cue == "tear" then
		play("FallbackChime1", 0, 1.68, 0.52)
		play("FallbackChime2", 0.05, 2.00, 0.54)
	else
		local rarity = rank or 1
		local step = if compact then 0.045 else 0.075
		play("FallbackChime1", 0, 1.26, 0.48)
		play("FallbackChime2", step, 1.50, 0.52)
		play("FallbackChime3", step * 2, if rarity >= 3 then 2.00 else 1.78, 0.56)
	end
end

-- General-purpose feedback for the rest of the game.
function AudioVfxController.playFeedbackSound(kind: "click" | "collect" | "reveal" | "rare" | "error"): ()
	if isMuted() then
		return
	end
	pcall(function()
		local sound = Instance.new("Sound")
		sound.Name = "KpopSfx_" .. kind
		sound.Volume = if kind == "rare" then 0.45 else 0.3
		sound.PlaybackSpeed = if kind == "rare"
			then 1.25
			elseif kind == "collect" then 1.15
			elseif kind == "error" then 0.75
			else 1.0
		-- Uses Roblox's built-in default UI click tone safely
		sound.SoundId = "rbxasset://sounds/electronicpingshort.wav"
		sound.Parent = SoundService
		sound:Play()
		task.delay(1.2, function()
			if sound.Parent then
				sound:Destroy()
			end
		end)
	end)
end

local function spawnSparkleBurst(position: Vector3, color: Color3, count: number): ()
	local part = Instance.new("Part")
	part.Name = "KpopVfxAnchor"
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Transparency = 1
	part.Size = Vector3.new(0.5, 0.5, 0.5)
	part.CFrame = CFrame.new(position)
	part.Parent = workspace

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.45),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Lifetime = NumberRange.new(0.45, 0.85)
	emitter.Speed = NumberRange.new(5, 11)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.LightEmission = 0.85
	emitter.Rate = 0
	emitter.Parent = part
	emitter:Emit(count)

	task.delay(1.2, function()
		if part.Parent then
			part:Destroy()
		end
	end)
end

local function getCharacterPosition(): Vector3?
	local plr = Players.LocalPlayer
	local char = if plr then plr.Character else nil
	local root = if char then char:FindFirstChild("HumanoidRootPart") else nil
	if root and root:IsA("BasePart") then
		return root.Position
	end
	return nil
end

local function ensureBannerGui(): ()
	if _bannerGui then
		return
	end
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local gui = UIHelpers.createScreenGui(playerGui, "KpopRareBannerGui", UITheme.Z_INDEX.toast + 5)

	local frame = Instance.new("Frame")
	frame.Name = "RarePullBanner"
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.Position = UDim2.new(0.5, 0, 0, -70)
	frame.Size = UDim2.new(0.88, 0, 0, 48)
	frame.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	frame.BackgroundTransparency = 0.08
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Parent = gui
	UIHelpers.addCorner(frame, UITheme.RADIUS.pill)
	local stroke = UIHelpers.addStroke(frame, UIHelpers.rgbToColor3(UITheme.COLORS.accentGold), 2, 0)
	UIHelpers.addPadding(frame, 4, 16, 4, 16)

	local lim = Instance.new("UISizeConstraint")
	lim.MaxSize = Vector2.new(640, 56)
	lim.Parent = frame

	local lbl = UIHelpers.createLabel(
		frame,
		"",
		UDim2.fromScale(1, 1),
		UITheme.TEXT_SIZES.sm,
		"display",
		UIHelpers.rgbToColor3(UITheme.COLORS.textPrimary)
	)
	lbl.TextXAlignment = Enum.TextXAlignment.Center
	lbl.TextWrapped = true

	_bannerGui = gui
	_bannerFrame = frame
	_bannerLabel = lbl
	_bannerStroke = stroke
	if _trove then
		_trove:Add(gui)
	end
end

local function showRarePullBanner(payload: any): ()
	if type(payload) ~= "table" then
		return
	end
	ensureBannerGui()
	local frame = _bannerFrame
	local lbl = _bannerLabel
	local stroke = _bannerStroke
	if not frame or not lbl or not stroke then
		return
	end

	local playerName = tostring(payload.playerName or "A Collector")
	local defId = tonumber(payload.defId)
	local cardDef = if defId then AssetManifest.getCard(defId) else nil
	local cardTitle = if cardDef then cardDef.title else tostring(payload.cardTitle or "Rare Photocard")
	local rarityId = if type(payload.rarityId) == "string"
		then payload.rarityId
		elseif cardDef then cardDef.rarity
		else "Mythic"
	local rarity = RaritiesConfig.get(rarityId)
	local mutId = if type(payload.mutationId) == "string" then payload.mutationId else "None"
	local mut = MutationsConfig.get(mutId)
	local mutPrefix = if mut and mut.id ~= "None" then (mut.badgeText .. " ") else ""

	lbl.Text = string.format("★ %s pulled %s%s (%s)!", playerName, mutPrefix, cardTitle, rarityId)
	stroke.Color = if rarity
		then UIHelpers.rgbToColor3(rarity.color)
		else UIHelpers.rgbToColor3(UITheme.COLORS.accentPink)

	_bannerSeq += 1
	local seq = _bannerSeq
	frame.Visible = true
	frame.Position = UDim2.new(0.5, 0, 0, -64)
	TweenService:Create(frame, TweenInfo.new(0.32, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.new(0.5, 0, 0, 12),
	}):Play()

	local player = Players.LocalPlayer
	if not player or tonumber(payload.userId) ~= player.UserId then
		AudioVfxController.playFeedbackSound("rare")
	end

	task.delay(4.2, function()
		if _bannerSeq ~= seq or not frame.Parent then
			return
		end
		local out = TweenService:Create(frame, TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Position = UDim2.new(0.5, 0, 0, -64),
		})
		out:Play()
		out.Completed:Once(function()
			if _bannerSeq == seq then
				frame.Visible = false
			end
		end)
	end)
end

function AudioVfxController.onPackOpened(callback: (any) -> ()): () -> ()
	table.insert(_packOpenedHandlers, callback)
	return function()
		local idx = table.find(_packOpenedHandlers, callback)
		if idx then
			table.remove(_packOpenedHandlers, idx)
		end
	end
end

function AudioVfxController.onCashCollected(callback: (number) -> ()): () -> ()
	table.insert(_cashCollectedHandlers, callback)
	return function()
		local idx = table.find(_cashCollectedHandlers, callback)
		if idx then
			table.remove(_cashCollectedHandlers, idx)
		end
	end
end

function AudioVfxController.init(netController: any, stateController: any): ()
	_trove = Trove.new()
	_state = stateController
	setupPackAudio()
	_trove:Add(_state.subscribe("settings", function()
		if isMuted() then
			AudioVfxController.stopPackAudio()
		end
	end))
	local V = Remotes.VfxEventTypes

	local function presentPack(payload: any): ()
		local pos = getCharacterPosition()
		if pos then
			spawnSparkleBurst(pos + Vector3.new(0, 2, 0), UIHelpers.rgbToColor3(UITheme.COLORS.accentPink), 16)
		end
		for _, fn in table.clone(_packOpenedHandlers) do
			task.spawn(fn, payload)
		end
	end
	_trove:Add(netController.onState(Remotes.ServerStateTypes.FirstPackOpened, presentPack))
	_trove:Add(netController.onVfx(V.PackOpened, presentPack))

	_trove:Add(netController.onVfx(V.CashCollected, function(payload: any)
		AudioVfxController.playFeedbackSound("collect")
		local pos = getCharacterPosition()
		if pos then
			spawnSparkleBurst(pos + Vector3.new(0, 1.5, 0), UIHelpers.rgbToColor3(UITheme.COLORS.accentGold), 14)
		end
		local amt = if type(payload) == "table" and type(payload.amount) == "number" then payload.amount else 0
		if amt > 0 then
			for _, fn in table.clone(_cashCollectedHandlers) do
				task.spawn(fn, amt)
			end
		end
	end))

	_trove:Add(netController.onVfx(V.SlotPlaced, function(payload: any)
		AudioVfxController.playFeedbackSound("click")
		local pos = if type(payload) == "table" and typeof(payload.position) == "Vector3"
			then payload.position
			else getCharacterPosition()
		if pos then
			spawnSparkleBurst(pos + Vector3.new(0, 2.5, 0), UIHelpers.rgbToColor3(UITheme.COLORS.accentCyan), 12)
		end
	end))

	_trove:Add(netController.onVfx(V.RarePullBanner, function(payload: any)
		showRarePullBanner(payload)
	end))
end

function AudioVfxController.destroy(): ()
	AudioVfxController.stopPackAudio()
	table.clear(_packVoices)
	if _trove then
		_trove:Clean()
		_trove = nil
	end
	table.clear(_packOpenedHandlers)
	table.clear(_cashCollectedHandlers)
end

return AudioVfxController
