--!strict
-- Sole owner of MarketplaceService.ProcessReceipt and purchase prompts.
-- Enforces KillSwitch, PolicyGate, ReceiptLedger idempotency, and ProfileStore flush-before-grant.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MonetizationConfig = require(Shared:WaitForChild("Config"):WaitForChild("MonetizationConfig")) :: any
local Trove = require(Shared:WaitForChild("Vendor"):WaitForChild("Trove")) :: any

local ServerRoot = script.Parent.Parent
local ReceiptLedger = require(ServerRoot:WaitForChild("Domain"):WaitForChild("ReceiptLedger")) :: any

export type MonetizationDeps = {
	profileService: any,
	policyGate: any,
	entitlementService: any,
	killSwitch: any,
	analytics: any,
	onGrantRobuxPack: (Player, string, number) -> boolean,
}

type RobloxReceiptInfo = {
	PurchaseId: string,
	PlayerId: number,
	ProductId: number,
	PlaceIdWherePurchased: number?,
	CurrencySpent: number?,
	CurrencyType: Enum.CurrencyType?,
}

local MonetizationService = {}

local depsRef: MonetizationDeps? = nil
local serviceTrove: any = nil

local function logReceiptFailed(player: Player?, reason: string, receiptInfo: RobloxReceiptInfo): ()
	local deps = depsRef
	if deps and deps.analytics and type(deps.analytics.logCustom) == "function" then
		pcall(deps.analytics.logCustom, player, "ReceiptFailed", {
			reason = reason,
			purchaseId = tostring(receiptInfo.PurchaseId),
			productId = receiptInfo.ProductId,
			playerId = receiptInfo.PlayerId,
		})
	end
end

local function handleProcessReceipt(receiptInfo: RobloxReceiptInfo): Enum.ProductPurchaseDecision
	local deps = depsRef
	if not deps then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	if deps.killSwitch and deps.killSwitch.areDevProductsDisabled() then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local player: Player? = if deps.profileService and type(deps.profileService.getPlayerByUserId) == "function"
		then deps.profileService.getPlayerByUserId(receiptInfo.PlayerId)
		else Players:GetPlayerByUserId(receiptInfo.PlayerId)

	if not player or player.Parent ~= Players then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	if not deps.profileService.isLoaded(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local profile = deps.profileService.getProfile(player)
	if not profile then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local purchaseId = tostring(receiptInfo.PurchaseId or "")
	if #purchaseId == 0 then
		logReceiptFailed(player, "invalid_purchase_id", receiptInfo)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	-- Fast idempotent return for replayed receipts without re-granting.
	if ReceiptLedger.hasReceipt(profile, purchaseId) then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	local productDef = MonetizationConfig.getDevProductById(receiptInfo.ProductId)
	if not productDef then
		logReceiptFailed(player, "unknown_product", receiptInfo)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	if productDef.isPaidRandom and deps.policyGate and not deps.policyGate.canBuyPaidRandom(player) then
		logReceiptFailed(player, "policy_restricted", receiptInfo)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end

	local decision = ReceiptLedger.processReceiptCore(
		profile,
		{
			PurchaseId = purchaseId,
			ProductId = receiptInfo.ProductId,
			PlayerId = receiptInfo.PlayerId,
		},
		function(): boolean
			local granted = deps.onGrantRobuxPack(player, productDef.packId, productDef.packCount)
			if granted ~= true then
				logReceiptFailed(player, "grant_failed", receiptInfo)
				return false
			end
			return true
		end,
		function(): boolean
			local saved = deps.profileService.saveImmediate(player)
			if saved ~= true then
				logReceiptFailed(player, "save_failed", receiptInfo)
				return false
			end
			return true
		end
	)

	if decision == "PurchaseGranted" then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

function MonetizationService.init(deps: MonetizationDeps): ()
	depsRef = deps

	if serviceTrove then
		serviceTrove:Destroy()
	end
	serviceTrove = Trove.new()

	-- Single authoritative binding for Developer Product receipts.
	MarketplaceService.ProcessReceipt = handleProcessReceipt

	serviceTrove:Connect(
		MarketplaceService.PromptGamePassPurchaseFinished,
		function(player: Player, gamePassId: number, wasPurchased: boolean)
			if not wasPurchased or player.Parent ~= Players then
				return
			end
			local currentDeps = depsRef
			if not currentDeps or not currentDeps.entitlementService then
				return
			end
			local passDef = MonetizationConfig.getPassById(gamePassId)
			if passDef and type(currentDeps.entitlementService.markGamePassOwned) == "function" then
				currentDeps.entitlementService.markGamePassOwned(player, passDef.key)
			else
				currentDeps.entitlementService.loadPlayer(player)
			end
		end
	)
end

function MonetizationService.promptGamePass(player: Player, passKey: string): (boolean, string?)
	local deps = depsRef
	local passDef = MonetizationConfig.getPass(passKey)
	if not passDef or not passDef.enabledInV1_1 then
		return false, "unknown_game_pass"
	end
	if passDef.gamePassId <= 0 then
		return false, "game_pass_not_configured"
	end
	if deps and deps.entitlementService then
		local ent = deps.entitlementService.getEntitlements(player)
		if ent and (ent :: any)[passKey] == true then
			return false, "already_owned"
		end
	end

	local ok, err = pcall(function()
		MarketplaceService:PromptGamePassPurchase(player, passDef.gamePassId)
	end)
	if not ok then
		return false, tostring(err)
	end
	return true, nil
end

function MonetizationService.promptDevProduct(player: Player, devProductKey: string): (boolean, string?)
	local deps = depsRef
	if deps and deps.killSwitch and deps.killSwitch.areDevProductsDisabled() then
		return false, "dev_products_disabled"
	end

	local productDef = MonetizationConfig.getDevProduct(devProductKey)
	if not productDef then
		return false, "unknown_dev_product"
	end
	if productDef.isPaidRandom then
		return false, "paid_packs_retired"
	end
	if productDef.productId <= 0 then
		return false, "dev_product_not_configured"
	end
	if deps and deps.profileService and not deps.profileService.isLoaded(player) then
		return false, "profile_not_loaded"
	end

	local ok, err = pcall(function()
		MarketplaceService:PromptProductPurchase(player, productDef.productId)
	end)
	if not ok then
		return false, tostring(err)
	end
	return true, nil
end

return table.freeze(MonetizationService)
