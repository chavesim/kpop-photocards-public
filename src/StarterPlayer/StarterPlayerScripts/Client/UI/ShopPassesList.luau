--!strict
-- Passes are grouped by what they do for a collector.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MonetizationConfig = require(Shared:WaitForChild("Config"):WaitForChild("MonetizationConfig"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

local SECTIONS = {
	{ key = "qol", label = "Conveniência" },
	{ key = "capacity", label = "Espaço para guardar cartas" },
	{ key = "vip", label = "Backstage" },
	{ key = "boost", label = "Bônus de renda e mutação" },
}

local COPY: { [string]: { string } } = {
	AutoCollect = { "Coleta automática", "Recolhe a renda do seu palco a cada poucos segundos." },
	AutoEquipBest = { "Equipar melhores automaticamente", "Equipa cartas novas que superam a carta mais fraca no palco." },
	AutoSkip = { "Abertura rápida", "Pula as animações ao abrir pacotes." },
	DoubleMoney = { "Renda em dobro", "Dobra o dinheiro gerado pelos photocards." },
	SuperMutationLuck = { "Sorte de mutação Super", "Aumenta a chance de mutação em 50% e favorece variantes mais raras." },
	UltraMutationLuck = { "Sorte de mutação Ultra", "Aumenta a chance de mutação em 125% e favorece Holo, Neon e Prism." },
	GodlyMutationLuck = { "Sorte de mutação Godly", "Aumenta a chance de mutação em 250% e favorece a variante Ethereal." },
	InventoryPlus500 = { "Inventário +500", "Guarde até 500 cartas a mais no seu inventário." },
	FriendBoost = { "Bônus de amigos+", "Dobra o bônus do servidor: 20% por amigo, até 100%." },
}

local ShopPassesList = {}

function ShopPassesList.render(scroll: ScrollingFrame, net: any, state: any): ()
	local snap = state.getSnapshot()
	if not snap then
		return
	end
	local ent = snap.entitlements :: { [string]: any }?
	local order = 0
	for _, section in SECTIONS do
		local header: TextLabel? = nil
		for _, passKey in MonetizationConfig.PASS_KEYS do
			local def = MonetizationConfig.getPass(passKey)
			if not def or not def.enabledInV1_1 or def.category ~= section.key then
				continue
			end
			if not header then
				order += 1
				local label = UIHelpers.createLabel(scroll, section.label, UDim2.new(1, -8, 0, 24), 15, "heading")
				label.LayoutOrder = order
				header = label
			end
			order += 1
			local owned = ent ~= nil and ent[passKey] == true
			local canBuy = not owned and def.gamePassId > 0
			local copy = COPY[passKey] or { def.displayName, def.description }
			local row = Instance.new("Frame")
			row.Name = "Pass_" .. passKey
			row.Size = UDim2.new(1, -8, 0, 118)
			row.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
			row.BorderSizePixel = 0
			row.LayoutOrder = order
			row.Parent = scroll
			UIHelpers.addCorner(row, UITheme.RADIUS.md)
			UIHelpers.addStroke(row, UIHelpers.rgbToColor3(UITheme.COLORS.borderSubtle), 1, 0.25)
			UIHelpers.addPadding(row, 8, 12, 8, 12)

			local title = UIHelpers.createLabel(row, copy[1], UDim2.new(1, 0, 0, 23), 15, "display")
			title.TextTruncate = Enum.TextTruncate.AtEnd
			local desc = UIHelpers.createLabel(row, copy[2], UDim2.new(1, 0, 0, 32), 12, "body",
				UIHelpers.rgbToColor3(UITheme.COLORS.textSecondary))
			desc.Position = UDim2.fromOffset(0, 22)
			desc.TextWrapped = true

			if canBuy then
				UIHelpers.createButton({
					parent = row, name = "BuyPassBtn", text = string.format("%d Robux", def.robuxPrice),
					size = UDim2.fromOffset(125, 44), position = UDim2.fromScale(1, 1),
					anchorPoint = Vector2.new(1, 1), bgColor = UIHelpers.rgbToColor3(UITheme.COLORS.accentGold),
					textColor = UIHelpers.rgbToColor3(UITheme.COLORS.bgPrimary),
					onClick = function()
						net.sendIntent(Remotes.IntentTypes.PromptGamePass, { passKey = passKey })
					end,
				})
			else
				local status = UIHelpers.createLabel(row, if owned then "Adquirido" else "Indisponível nesta versão",
					UDim2.new(1, 0, 0, 25), 12, "heading",
					UIHelpers.rgbToColor3(if owned then UITheme.COLORS.success else UITheme.COLORS.textMuted))
				status.AnchorPoint = Vector2.new(0, 1)
				status.Position = UDim2.fromScale(0, 1)
			end
		end
	end
end

return ShopPassesList

