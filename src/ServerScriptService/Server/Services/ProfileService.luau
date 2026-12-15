--!strict
-- Player persistence service backed exclusively by ProfileStore (session locking, fail-closed load,
-- 90s autosave, immediate flush for ProcessReceipt/PlayerRemoving, Studio/Live isolation).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GameConfig = require(Shared:WaitForChild("Config"):WaitForChild("GameConfig")) :: any
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove")) :: any

local ServerRoot = script.Parent.Parent
local Migrations = require(ServerRoot:WaitForChild("Domain"):WaitForChild("Migrations")) :: any
local ProfileStore = require(ServerRoot:WaitForChild("Vendor"):WaitForChild("ProfileStore")) :: any

export type ProfileData = Migrations.ProfileData
export type ProfileHealthStats = {
	storeName: string,
	dataStoreState: string,
	isCriticalState: boolean,
	activeSessions: number,
	loadSuccess: number,
	loadFail: number,
	saveSuccess: number,
	saveFail: number,
	lastError: string?,
}

type ProfileServiceDeps = { analytics: any? }

local SAVE_TIMEOUT_SECONDS = 15

local ProfileService = {}
local initialized = false
local analyticsRef: any = nil
local storeName = ""
local profileStore: any = nil
local serviceTrove: any = nil

local activeProfiles: { [Player]: any } = {}
local playerTroves: { [Player]: any } = {}
local playersByUserId: { [number]: Player } = {}
local releasingPlayers: { [Player]: boolean } = {}
local health = { loadSuccess = 0, loadFail = 0, saveSuccess = 0, saveFail = 0, lastError = nil :: string? }

local function logDataSaveFail(player: Player?, phase: string, errMessage: string): ()
	health.lastError = errMessage
	if analyticsRef and type(analyticsRef.logCustom) == "function" then
		pcall(analyticsRef.logCustom, player, "DataSaveFail", {
			phase = phase,
			error = errMessage,
			storeName = storeName,
		})
	end
end

local function endSessionSafe(profile: any): ()
	pcall(function()
		profile:EndSession()
	end)
end

local function cleanupPlayerTracking(player: Player): ()
	activeProfiles[player] = nil
	playersByUserId[player.UserId] = nil
	local pTrove = playerTroves[player]
	if pTrove then
		playerTroves[player] = nil
		pTrove:Destroy()
	end
end

function ProfileService.init(deps: ProfileServiceDeps?): ()
	analyticsRef = if deps then deps.analytics else nil
	if initialized then
		return
	end
	initialized = true

	ProfileStore.SetConstant("AUTO_SAVE_PERIOD", GameConfig.AUTOSAVE_INTERVAL_SECONDS)
	storeName = (if RunService:IsStudio() then "STUDIO_" else "LIVE_") .. GameConfig.DATASTORE_NAME
	local rawStore = ProfileStore.New(storeName, Migrations.createDefaultProfile(0))
	if RunService:IsStudio() and game.GameId == 0 then
		profileStore = rawStore.Mock
		print("[ProfileService] Local unpublished Studio place (GameId=0): using ProfileStore.Mock for instant playtest.")
	else
		profileStore = rawStore
	end

	serviceTrove = Trove.new()
	serviceTrove:Add(ProfileStore.OnError:Connect(function(message: string, errStore: string, profileKey: string)
		if errStore ~= storeName then
			return
		end
		health.saveFail += 1
		local rawId = string.match(profileKey, "^Player_(%d+)$")
		local userId = if rawId then tonumber(rawId) else nil
		logDataSaveFail(if userId then playersByUserId[userId] else nil, "datastore_error", tostring(message))
	end))
end

function ProfileService.loadPlayer(player: Player): ProfileData?
	if not initialized then
		ProfileService.init(nil)
	end

	local existing = activeProfiles[player]
	if existing and existing:IsActive() then
		return existing.Data :: ProfileData
	end

	local ok, profileOrErr = pcall(function()
		return profileStore:StartSessionAsync("Player_" .. tostring(player.UserId), {
			Cancel = function()
				return player.Parent ~= Players
			end,
		})
	end)

	if not ok or profileOrErr == nil then
		health.loadFail += 1
		logDataSaveFail(player, "load", if not ok then tostring(profileOrErr) else "start_session_returned_nil")
		if player.Parent == Players then
			player:Kick("Unable to load your save data safely. Please rejoin in a moment.")
		end
		return nil
	end

	local profile = profileOrErr
	if player.Parent ~= Players then
		endSessionSafe(profile)
		return nil
	end

	profile:AddUserId(player.UserId)

	local now = DateTime.now().UnixTimestamp
	local migrated, migrateErr = Migrations.migrate(profile.Data, now)
	if migrateErr ~= nil or migrated == nil then
		health.loadFail += 1
		logDataSaveFail(player, "migrate", tostring(migrateErr or "migration_failed"))
		endSessionSafe(profile)
		if player.Parent == Players then
			player:Kick("Your save requires a newer server version. Please rejoin a newer server.")
		end
		return nil
	end

	if profile.SessionLoadCount <= 1 and migrated.lastLogoutTime == 0 then
		migrated.lastLogoutTime = now
		migrated.lastOfflineClaimTime = now
	end
	profile.Data = migrated

	local pTrove = Trove.new()
	playerTroves[player] = pTrove
	activeProfiles[player] = profile
	playersByUserId[player.UserId] = player

	pTrove:Add(profile.OnAfterSave:Connect(function()
		if profile:IsActive() then
			health.saveSuccess += 1
		end
	end))

	pTrove:Add(profile.OnSessionEnd:Connect(function()
		cleanupPlayerTracking(player)
		if not releasingPlayers[player] and player.Parent == Players then
			player:Kick("Your save session ended (loaded elsewhere or server shutdown). Please rejoin.")
		end
	end))

	health.loadSuccess += 1
	return migrated
end

function ProfileService.getProfile(player: Player): ProfileData?
	local profile = activeProfiles[player]
	return if profile and profile:IsActive() then profile.Data :: ProfileData else nil
end

function ProfileService.isLoaded(player: Player): boolean
	local profile = activeProfiles[player]
	return profile ~= nil and profile:IsActive() == true
end

function ProfileService.getPlayerByUserId(userId: number): Player?
	local cached = playersByUserId[userId]
	return if cached and cached.Parent == Players then cached else Players:GetPlayerByUserId(userId)
end

function ProfileService.saveImmediate(player: Player, expectedTradeId: string?): boolean
	local profile = activeProfiles[player]
	if not profile or not profile:IsActive() then
		health.saveFail += 1
		logDataSaveFail(player, "save_immediate", "profile_not_active")
		return false
	end

	local done, succeeded = false, false
	local failReason: string? = nil
	local waitTrove = Trove.new()

	waitTrove:Add(profile.OnAfterSave:Connect(function(saved: ProfileData)
		local pending = if saved.reservedV2 then saved.reservedV2.pendingTrade else nil
		if expectedTradeId and (not pending or pending.id ~= expectedTradeId) then
			return
		end
		if not done then
			done = true
			if profile:IsActive() then
				succeeded = true
			else
				failReason = "session_lost_during_save"
			end
		end
	end))
	waitTrove:Add(profile.OnSessionEnd:Connect(function()
		if not done then
			done = true
			failReason = "session_ended"
		end
	end))
	waitTrove:Add(ProfileStore.OnError:Connect(function(msg: string, errStore: string, errKey: string)
		if not done and errStore == storeName and errKey == profile.Key then
			done = true
			failReason = tostring(msg)
		end
	end))

	local ok, err = pcall(function()
		profile:Save()
	end)
	if not ok then
		waitTrove:Destroy()
		health.saveFail += 1
		logDataSaveFail(player, "save_immediate", tostring(err))
		return false
	end

	local deadline = os.clock() + SAVE_TIMEOUT_SECONDS
	while not done and os.clock() < deadline do
		task.wait(0.05)
	end
	waitTrove:Destroy()

	if not succeeded then
		if failReason == nil or failReason == "session_ended" or failReason == "session_lost_during_save" then
			health.saveFail += 1
			logDataSaveFail(player, "save_immediate", failReason or "save_timeout")
		end
		return false
	end
	return true
end

function ProfileService.releasePlayer(player: Player): ()
	local profile = activeProfiles[player]
	releasingPlayers[player] = true
	cleanupPlayerTracking(player)
	if profile and profile:IsActive() then
		profile.Data.lastLogoutTime = DateTime.now().UnixTimestamp
		endSessionSafe(profile)
	end
	releasingPlayers[player] = nil
end

function ProfileService.getHealthStats(): ProfileHealthStats
	local count = 0
	for _, profile in activeProfiles do
		if profile:IsActive() then
			count += 1
		end
	end
	return {
		storeName = storeName,
		dataStoreState = tostring(ProfileStore.DataStoreState),
		isCriticalState = ProfileStore.IsCriticalState == true,
		activeSessions = count,
		loadSuccess = health.loadSuccess,
		loadFail = health.loadFail,
		saveSuccess = health.saveSuccess,
		saveFail = health.saveFail,
		lastError = health.lastError,
	}
end

return table.freeze(ProfileService)
