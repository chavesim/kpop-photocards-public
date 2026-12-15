--!strict
-- Each manual payout can advance all pack tracks, at most once per 30 seconds.
local Types = require("./Types")
local PacksConfig = require("../Config/PacksConfig")

type ProfileData = Types.ProfileData
type PackDefinition = Types.PackDefinition
type PackProgress = { remainingByPack: { [string]: number }, debutRescueAt: number }
type ClaimKind = "starter" | "earned" | "recovery"

local PackRewards = {}
local COLLECTION_INTERVAL_SECONDS = 30
local DEBUT_RESCUE_SECONDS = 300

function PackRewards.recordCollection(profile: ProfileData, now: number): boolean
	local progress = profile.reservedV2
	if now - (progress.lastPackCollectionAt or 0) < COLLECTION_INTERVAL_SECONDS then
		return false
	end
	progress.lastPackCollectionAt = now
	progress.packCollections = (progress.packCollections or 0) + 1
	return true
end

function PackRewards.getRemaining(profile: ProfileData, pack: PackDefinition): number
	if pack.id == "Base" and profile.totalPacksOpened == 0 then
		return 0
	end
	local progress = profile.reservedV2
	local checkpoints = progress.packCollectionCheckpoints
	local checkpoint = if checkpoints then checkpoints[pack.id] or 0 else 0
	return math.max(0, pack.rewardCollections - ((progress.packCollections or 0) - checkpoint))
end

function PackRewards.getDebutRescueAt(profile: ProfileData): number
	return (profile.reservedV2.lastDebutRescueAt or 0) + DEBUT_RESCUE_SECONDS
end

function PackRewards.getClaimKind(profile: ProfileData, pack: PackDefinition, now: number): ClaimKind?
	if pack.id == "Base" and profile.totalPacksOpened == 0 then
		return "starter"
	end
	if PackRewards.getRemaining(profile, pack) == 0 then
		return "earned"
	end
	if pack.id == "Base" and next(profile.cards) == nil and now >= PackRewards.getDebutRescueAt(profile) then
		return "recovery"
	end
	return nil
end

function PackRewards.recordClaim(profile: ProfileData, pack: PackDefinition, kind: ClaimKind, now: number): ()
	local progress = profile.reservedV2
	if kind == "recovery" then
		progress.lastDebutRescueAt = now
	elseif kind == "earned" then
		local checkpoints = progress.packCollectionCheckpoints or {}
		checkpoints[pack.id] = (checkpoints[pack.id] or 0) + pack.rewardCollections
		progress.packCollectionCheckpoints = checkpoints
	end
end

function PackRewards.getSnapshot(profile: ProfileData): PackProgress
	local remainingByPack: { [string]: number } = {}
	for _, pack in PacksConfig.getAllOrdered() do
		remainingByPack[pack.id] = PackRewards.getRemaining(profile, pack)
	end
	return { remainingByPack = remainingByPack, debutRescueAt = PackRewards.getDebutRescueAt(profile) }
end

return table.freeze(PackRewards)
