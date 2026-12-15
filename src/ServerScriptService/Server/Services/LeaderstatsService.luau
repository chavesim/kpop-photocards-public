--!strict
-- Native Roblox leaderboard (leaderstats) service for Kpop Cards.
-- Displays Cash, $/s income rate, and Binder progress (X/295) in the Roblox player list.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest") :: ModuleScript)
local Types = require(Shared:WaitForChild("Rules"):WaitForChild("Types") :: ModuleScript)

type ProfileData = Types.ProfileData

type PlayerStatsHandles = {
	folder: Folder,
	cash: IntValue,
	rate: StringValue,
	binder: StringValue,
}

local LeaderstatsService = {}

local _handles: { [Player]: PlayerStatsHandles } = {}

local function formatShort(amount: number): string
	if amount >= 1e9 then
		return string.format("$%.1fB", amount / 1e9)
	elseif amount >= 1e6 then
		return string.format("$%.1fM", amount / 1e6)
	elseif amount >= 1e3 then
		return string.format("$%.1fK", amount / 1e3)
	end
	return string.format("$%d", math.floor(amount))
end

local function countUnlocked(profile: ProfileData): number
	local n = 0
	if type(profile.indexUnlocked) == "table" then
		for _, unlocked in profile.indexUnlocked do
			if unlocked == true then
				n += 1
			end
		end
	end
	return n
end

function LeaderstatsService.attach(player: Player): ()
	if _handles[player] then
		return
	end
	local existing = player:FindFirstChild("leaderstats")
	if existing then
		existing:Destroy()
	end

	local folder = Instance.new("Folder")
	folder.Name = "leaderstats"
	folder.Parent = player

	local cashVal = Instance.new("IntValue")
	cashVal.Name = "Cash"
	cashVal.Value = 0
	cashVal.Parent = folder

	local rateVal = Instance.new("StringValue")
	rateVal.Name = "$/s"
	rateVal.Value = "$0/s"
	rateVal.Parent = folder

	local binderVal = Instance.new("StringValue")
	binderVal.Name = "Binder"
	binderVal.Value = string.format("0/%d", AssetManifest.getCount())
	binderVal.Parent = folder

	_handles[player] = {
		folder = folder,
		cash = cashVal,
		rate = rateVal,
		binder = binderVal,
	}
end

function LeaderstatsService.sync(player: Player, profile: ProfileData?, moneyPerSec: number?): ()
	local h = _handles[player]
	if not h or not profile then
		return
	end
	h.cash.Value = math.floor(math.max(0, profile.cash or 0))
	if moneyPerSec ~= nil then
		h.rate.Value = formatShort(moneyPerSec) .. "/s"
	end
	h.binder.Value = string.format("%d/%d", countUnlocked(profile), AssetManifest.getCount())
end

function LeaderstatsService.cleanupPlayer(player: Player): ()
	_handles[player] = nil
end

return LeaderstatsService
