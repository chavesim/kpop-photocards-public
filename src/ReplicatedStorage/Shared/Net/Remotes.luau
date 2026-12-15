--!strict
-- Single-gateway remote protocol names and strict client payload validation.
-- Pure Luau: zero Roblox engine globals so payload validators run directly in Lune tests.

local GameConfig = require("../Config/GameConfig")
local MonetizationConfig = require("../Config/MonetizationConfig")
local MutationsConfig = require("../Config/MutationsConfig")
local PacksConfig = require("../Config/PacksConfig")
local RaritiesConfig = require("../Config/RaritiesConfig")

local Remotes = {
	Names = table.freeze({
		Folder = "KpopCardsRemotes",
		ClientIntent = "ClientIntent", -- RemoteEvent (Client -> Server)
		ServerState = "ServerState", -- RemoteEvent (Server -> Client)
		VfxEvent = "VfxEvent", -- UnreliableRemoteEvent (Server -> Client)
		GetSnapshot = "GetSnapshot", -- RemoteFunction (Client -> Server initial hydration)
	}),

	IntentTypes = table.freeze({
		Trade = "Trade",
		OpenPack = "OpenPack",
		EquipCard = "EquipCard",
		UnequipSlot = "UnequipSlot",
		EquipBest = "EquipBest",
		SellCard = "SellCard",
		SellDuplicates = "SellDuplicates",
		ToggleLock = "ToggleLock",
		CollectCash = "CollectCash",
		UpdateSetting = "UpdateSetting",
		PromptRobuxPack = "PromptRobuxPack",
		PromptGamePass = "PromptGamePass",
		ReportBrokenAsset = "ReportBrokenAsset",
		DirectorCommand = "DirectorCommand",
		ClaimDaily = "ClaimDaily",
		ClaimQuest = "ClaimQuest",
		ClaimBinderMilestone = "ClaimBinderMilestone",
		RedeemCode = "RedeemCode",
		PerformRebirth = "PerformRebirth",
		SpinWheel = "SpinWheel",
		CraftCards = "CraftCards",
	}),

	ServerStateTypes = table.freeze({
		TradeUpdated = "TradeUpdated",
		Snapshot = "Snapshot",
		FirstPackOpened = "FirstPackOpened",
		PackProgressUpdated = "PackProgressUpdated",
		EconomySync = "EconomySync",
		CardAdded = "CardAdded",
		CardRemoved = "CardRemoved",
		CardUpdated = "CardUpdated",
		SlotsUpdated = "SlotsUpdated",
		EntitlementsUpdated = "EntitlementsUpdated",
		PolicyUpdated = "PolicyUpdated",
		KillSwitchUpdated = "KillSwitchUpdated",
		OfflineSummary = "OfflineSummary",
		Toast = "Toast",
		DirectorResponse = "DirectorResponse",
		ProgressionUpdated = "ProgressionUpdated",
		LiveEventUpdated = "LiveEventUpdated",
		WheelResult = "WheelResult",
	}),

	VfxEventTypes = table.freeze({
		PackOpened = "PackOpened",
		CashCollected = "CashCollected",
		SlotPlaced = "SlotPlaced",
		RarePullBanner = "RarePullBanner",
	}),
}

local VALID_SETTING_KEYS: { [string]: boolean } = {
	autoCollect = true,
	autoEquipBest = true,
	autoSkip = true,
	sfxMuted = true,
	tradeOptIn = true,
}

local VALID_DIRECTOR_COMMANDS: { [string]: boolean } = {
	GrantCard = true,
	ModeratorGrantCard = true,
	AddCash = true,
	SimOffline = true,
	SimFriends = true,
	TogglePass = true,
	SetKillSwitch = true,
	AuditAssets = true,
	LookupPlayer = true,
	CompensatePlayer = true,
	GrantVip = true,
	GetTriageBundle = true,
}

function Remotes.isSafeNumber(value: any, minVal: number?, maxVal: number?): boolean
	if type(value) ~= "number" then
		return false
	end
	if value ~= value or value == math.huge or value == -math.huge then
		return false
	end
	if minVal ~= nil and value < minVal then
		return false
	end
	if maxVal ~= nil and value > maxVal then
		return false
	end
	return true
end

function Remotes.isSafeInteger(value: any, minVal: number?, maxVal: number?): boolean
	if not Remotes.isSafeNumber(value, minVal, maxVal) then
		return false
	end
	return value == math.floor(value)
end

function Remotes.isSafeString(value: any, maxLen: number?): boolean
	if type(value) ~= "string" then
		return false
	end
	local limit = maxLen or 64
	return #value >= 1 and #value <= limit
end

-- Recursively rejects NaN / +/-Inf numbers inside shallow tables (anti-exploit hygiene).
local function hasInvalidNumbers(tbl: { [any]: any }, depth: number): boolean
	if depth > 4 then
		return true
	end
	local count = 0
	for k, v in tbl do
		count += 1
		if count > 40 then
			return true
		end
		if type(k) == "number" and not Remotes.isSafeNumber(k, 0, 1e9) then
			return true
		end
		if type(v) == "number" and not Remotes.isSafeNumber(v) then
			return true
		elseif type(v) == "table" then
			if hasInvalidNumbers(v, depth + 1) then
				return true
			end
		end
	end
	return false
end

-- Validates every ClientIntent payload before it reaches any gameplay service.
function Remotes.validateClientIntent(intentType: any, payload: any): (boolean, string?)
	if not Remotes.isSafeString(intentType, 32) then
		return false, "invalid_intent_type"
	end
	if type(payload) ~= "table" then
		return false, "payload_must_be_table"
	end
	if hasInvalidNumbers(payload, 0) then
		return false, "payload_contains_invalid_numbers_or_depth"
	end

	if intentType == "Trade" then
		local action = payload.action
		-- Studio test clients can have negative IDs.
		if action == "invite" then
			return Remotes.isSafeInteger(payload.userId, -100, 9007199254740991) and payload.userId ~= 0, "invalid_trade_target"
		end
		if not Remotes.isSafeString(payload.id, 36) then
			return false, "invalid_trade_id"
		end
		if action == "accept" or action == "cancel" or action == "clear_offer" then
			return true, nil
		elseif action == "offer" then
			return Remotes.isSafeString(payload.cardUid, 32), "invalid_card_uid"
		elseif action == "confirm" then
			return Remotes.isSafeInteger(payload.revision, 0, 10000), "invalid_trade_revision"
		end
		return false, "invalid_trade_action"
	elseif intentType == "OpenPack" then
		if not Remotes.isSafeString(payload.packId, 32) or not PacksConfig.isValid(payload.packId) then
			return false, "invalid_pack_id"
		end
		if payload.skipAnim ~= nil and type(payload.skipAnim) ~= "boolean" then
			return false, "invalid_skip_anim"
		end
		return true, nil
	elseif intentType == "EquipCard" then
		if not Remotes.isSafeString(payload.cardUid, 32) then
			return false, "invalid_card_uid"
		end
		if not Remotes.isSafeInteger(payload.slotIndex, 1, GameConfig.SLOTS_PER_PLOT) then
			return false, "invalid_slot_index"
		end
		return true, nil
	elseif intentType == "UnequipSlot" then
		if not Remotes.isSafeInteger(payload.slotIndex, 1, GameConfig.SLOTS_PER_PLOT) then
			return false, "invalid_slot_index"
		end
		return true, nil
	elseif intentType == "EquipBest" or intentType == "CollectCash" then
		return true, nil
	elseif intentType == "SellCard" or intentType == "ToggleLock" then
		if not Remotes.isSafeString(payload.cardUid, 32) then
			return false, "invalid_card_uid"
		end
		return true, nil
	elseif intentType == "SellDuplicates" then
		if payload.maxRarity ~= nil then
			if not Remotes.isSafeString(payload.maxRarity, 24) or not RaritiesConfig.isValid(payload.maxRarity) then
				return false, "invalid_max_rarity"
			end
		end
		return true, nil
	elseif intentType == "UpdateSetting" then
		if not Remotes.isSafeString(payload.key, 32) or not VALID_SETTING_KEYS[payload.key] then
			return false, "invalid_setting_key"
		end
		if type(payload.value) ~= "boolean" then
			return false, "invalid_setting_value"
		end
		return true, nil
	elseif intentType == "PromptRobuxPack" then
		if
			not Remotes.isSafeString(payload.devProductKey, 48)
			or not MonetizationConfig.getDevProduct(payload.devProductKey)
		then
			return false, "invalid_dev_product_key"
		end
		return true, nil
	elseif intentType == "PromptGamePass" then
		if not Remotes.isSafeString(payload.passKey, 32) or not MonetizationConfig.getPass(payload.passKey) then
			return false, "invalid_pass_key"
		end
		return true, nil
	elseif intentType == "ReportBrokenAsset" then
		if not Remotes.isSafeInteger(payload.defId, 1, 1000000) then
			return false, "invalid_def_id"
		end
		if payload.assetId ~= nil and not Remotes.isSafeString(payload.assetId, 128) then
			return false, "invalid_asset_id"
		end
		return true, nil
	elseif intentType == "DirectorCommand" then
		if not Remotes.isSafeString(payload.command, 32) or not VALID_DIRECTOR_COMMANDS[payload.command] then
			return false, "invalid_director_command"
		end
		if payload.args ~= nil and type(payload.args) ~= "table" then
			return false, "invalid_director_args"
		end
		if payload.command == "GrantVip" then
			local userId = if payload.args then payload.args.userId else nil
			if not Remotes.isSafeNumber(userId) or userId <= 0 or userId % 1 ~= 0 then
				return false, "invalid_user_id"
			end
		elseif payload.command == "ModeratorGrantCard" then
			local a = payload.args
			if type(a) ~= "table" then
				return false, "invalid_mod_grant_args"
			end
			-- Reject any custom asset / arbitrary ID / target override fields
			for k in a do
				if k ~= "defId" and k ~= "rarity" and k ~= "mutationId" then
					return false, "forbidden_mod_grant_field"
				end
			end
			if a.defId == nil and a.rarity == nil then
				return false, "missing_def_id_or_rarity"
			end
			if a.defId ~= nil and not Remotes.isSafeInteger(a.defId, 1, 10000) then
				return false, "invalid_def_id"
			end
			if a.rarity ~= nil and (not Remotes.isSafeString(a.rarity, 24) or not RaritiesConfig.isValid(a.rarity)) then
				return false, "invalid_rarity"
			end
			if a.mutationId ~= nil and (not Remotes.isSafeString(a.mutationId, 24) or not MutationsConfig.isValid(a.mutationId)) then
				return false, "invalid_mutation_id"
			end
		end
		return true, nil
	elseif intentType == "ClaimDaily" or intentType == "PerformRebirth" then
		return true, nil
	elseif intentType == "ClaimQuest" then
		if not Remotes.isSafeString(payload.questId, 48) then
			return false, "invalid_quest_id"
		end
		return true, nil
	elseif intentType == "ClaimBinderMilestone" then
		if not Remotes.isSafeString(payload.milestoneId, 48) then
			return false, "invalid_milestone_id"
		end
		return true, nil
	elseif intentType == "RedeemCode" then
		if not Remotes.isSafeString(payload.code, 32) then
			return false, "invalid_code"
		end
		return true, nil
	elseif intentType == "SpinWheel" then
		if payload.useCash ~= nil and type(payload.useCash) ~= "boolean" then
			return false, "invalid_use_cash"
		end
		return true, nil
	elseif intentType == "CraftCards" then
		if not Remotes.isSafeString(payload.sourceRarity, 24) or not RaritiesConfig.isValid(payload.sourceRarity) then
			return false, "invalid_source_rarity"
		end
		return true, nil
	end

	return false, "unknown_intent_type"
end

return table.freeze(Remotes)
