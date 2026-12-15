--!strict
-- Pure Luau Developer Product receipt idempotency ledger (100-entry circular ring buffer).
-- Zero Roblox engine service calls so Lune headless tests can verify replay/failure behavior directly.

local GameConfig: any
if game ~= nil then
	local replicatedStorage = (game :: any):FindFirstChild("ReplicatedStorage")
	local sharedFolder = replicatedStorage:WaitForChild("Shared")
	GameConfig = require(sharedFolder:WaitForChild("Config"):WaitForChild("GameConfig"))
else
	GameConfig = require("../../shared/Config/GameConfig")
end

export type ProfileData = { [string]: any }

export type ReceiptInfo = {
	PurchaseId: string,
	ProductId: number,
	PlayerId: number,
}

export type ReceiptDecision = "PurchaseGranted" | "NotProcessedYet"

local ReceiptLedger = {}

local function isValidPurchaseId(purchaseId: any): boolean
	return type(purchaseId) == "string" and #purchaseId > 0
end

function ReceiptLedger.hasReceipt(profile: ProfileData, purchaseId: string): boolean
	if type(profile) ~= "table" or not isValidPurchaseId(purchaseId) then
		return false
	end
	local ring = profile.receiptRing
	if type(ring) ~= "table" then
		return false
	end
	local maxSize: number = GameConfig.RECEIPT_RING_SIZE
	for i = 1, maxSize do
		if ring[i] == purchaseId then
			return true
		end
	end
	return false
end

function ReceiptLedger.recordReceipt(profile: ProfileData, purchaseId: string): boolean
	if type(profile) ~= "table" or not isValidPurchaseId(purchaseId) then
		return false
	end
	if ReceiptLedger.hasReceipt(profile, purchaseId) then
		return false
	end

	if type(profile.receiptRing) ~= "table" then
		profile.receiptRing = {}
	end
	local cursor = if type(profile.receiptCursor) == "number"
			and profile.receiptCursor == profile.receiptCursor
			and profile.receiptCursor >= 0
		then math.floor(profile.receiptCursor)
		else 0

	local ringSize: number = GameConfig.RECEIPT_RING_SIZE
	local slotIndex = (cursor % ringSize) + 1
	profile.receiptRing[slotIndex] = purchaseId
	profile.receiptCursor = cursor + 1
	return true
end

function ReceiptLedger.processReceiptCore(
	profile: ProfileData,
	receiptInfo: ReceiptInfo,
	grantFn: () -> boolean,
	flushFn: () -> boolean
): ReceiptDecision
	if type(profile) ~= "table" or type(receiptInfo) ~= "table" then
		return "NotProcessedYet"
	end

	local purchaseId = receiptInfo.PurchaseId
	if not isValidPurchaseId(purchaseId) then
		return "NotProcessedYet"
	end

	-- Idempotent replay protection: never double-grant an already recorded PurchaseId.
	if ReceiptLedger.hasReceipt(profile, purchaseId) then
		return "PurchaseGranted"
	end

	local grantOk, granted = pcall(grantFn)
	if not grantOk or granted ~= true then
		return "NotProcessedYet"
	end

	ReceiptLedger.recordReceipt(profile, purchaseId)

	local flushOk, flushed = pcall(flushFn)
	if not flushOk or flushed ~= true then
		return "NotProcessedYet"
	end

	return "PurchaseGranted"
end

return table.freeze(ReceiptLedger)
