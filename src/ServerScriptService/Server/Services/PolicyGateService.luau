--!strict
-- Fail-closed Roblox PolicyService gate for Paid Random Items compliance.
-- Players remain restricted until PolicyService:GetPolicyInfoForPlayerAsync explicitly succeeds.

local Players = game:GetService("Players")
local PolicyService = game:GetService("PolicyService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types"))

export type PolicyState = Types.PolicyState

local PolicyGateService = {}

local policies: { [Player]: PolicyState } = {}

local function createFailClosedState(): PolicyState
	return {
		loaded = false,
		arePaidRandomItemsRestricted = true,
		isPaidItemTradingAllowed = false,
		isSubjectToChinaPolicies = false,
	}
end

local function clonePolicy(state: PolicyState): PolicyState
	return {
		loaded = state.loaded,
		arePaidRandomItemsRestricted = state.arePaidRandomItemsRestricted,
		isPaidItemTradingAllowed = state.isPaidItemTradingAllowed,
		isSubjectToChinaPolicies = state.isSubjectToChinaPolicies,
	}
end

function PolicyGateService.init(): ()
	table.clear(policies)
end

function PolicyGateService.loadPlayer(player: Player): PolicyState
	-- Seed fail-closed state immediately before yielding on PolicyService.
	local defaultState = createFailClosedState()
	policies[player] = defaultState

	local ok, infoOrErr = pcall(function()
		return PolicyService:GetPolicyInfoForPlayerAsync(player)
	end)

	if player.Parent ~= Players then
		policies[player] = nil
		return createFailClosedState()
	end

	if ok and type(infoOrErr) == "table" then
		local info = infoOrErr :: { [string]: any }
		local resolved: PolicyState = {
			loaded = true,
			arePaidRandomItemsRestricted = info.ArePaidRandomItemsRestricted ~= false,
			isPaidItemTradingAllowed = info.IsPaidItemTradingAllowed == true,
			isSubjectToChinaPolicies = info.IsSubjectToChinaPolicies == true,
		}
		policies[player] = resolved
		return clonePolicy(resolved)
	end

	warn(string.format("[PolicyGateService] Policy query failed for %d (staying fail-closed): %s", player.UserId, tostring(infoOrErr)))
	return clonePolicy(defaultState)
end

function PolicyGateService.getPolicy(player: Player): PolicyState
	local state = policies[player]
	if not state then
		return createFailClosedState()
	end
	return clonePolicy(state)
end

function PolicyGateService.canBuyPaidRandom(player: Player): boolean
	local state = policies[player]
	if not state then
		return false
	end
	return state.loaded == true and state.arePaidRandomItemsRestricted == false
end

-- Official Roblox PolicyService trading gate (fail-closed on IsPaidItemTradingAllowed).
function PolicyGateService.canTrade(player: Player): (boolean, string?)
	local state = policies[player]
	if not state or state.loaded ~= true then
		return false, "policy_not_loaded"
	end
	if state.isPaidItemTradingAllowed ~= true then
		return false, "policy_trading_disallowed"
	end
	return true, nil
end

function PolicyGateService.cleanupPlayer(player: Player): ()
	policies[player] = nil
end

-- Local-only helper (Studio GameId == 0) for isolated synthetic player tests.
function PolicyGateService._setLocalTestPolicy(player: Player, state: PolicyState?): ()
	if not (RunService:IsStudio() and game.GameId == 0) then
		return
	end
	if state == nil then
		policies[player] = nil
	else
		policies[player] = clonePolicy(state)
	end
end

return table.freeze(PolicyGateService)
