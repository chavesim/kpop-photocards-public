--!strict
-- Local prototype: three favorites, owned cards only, no persistence or remotes.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local AssetManifest = require(Shared:WaitForChild("Config"):WaitForChild("AssetManifest"))
local UITheme = require(Shared:WaitForChild("Config"):WaitForChild("UITheme"))
local UIHelpers = require(script.Parent:WaitForChild("UIHelpers"))

local Bias = {}
local slots: { [number]: string } = {}
local PAGE_SIZE = 8
local page = 1
local editing: number? = nil
local state: any = nil
local shell: UIHelpers.ModalShell? = nil
local scroller: ScrollingFrame? = nil

type Owned = {id: string, def: any}
local function owned(): { [string]: any }
	local snapshot = if state then state.getSnapshot() else nil
	return if snapshot and type(snapshot.cards) == "table" then snapshot.cards else {}
end

local function selectedElsewhere(uid: string, slot: number): boolean
	for i = 1, 3 do
		if i ~= slot and slots[i] == uid then return true end
	end
	return false
end

local function makeButton(parent: Instance, text: string, width: number, x: number, onClick: () -> ()): TextButton
	return UIHelpers.createButton({
		parent = parent,
		text = text,
		size = UDim2.fromOffset(width, 44),
		position = UDim2.new(1, x, 0.5, 0),
		anchorPoint = Vector2.new(1, 0.5),
		textSize = 13,
		onClick = onClick,
	})
end

local function row(parent: Instance, order: number, height: number, title: string, reserved: number, def: any?): Frame
	local f = Instance.new("Frame")
	f.Name = "MinhaBiasRow"
	f.Size = UDim2.new(1, -6, 0, height)
	f.LayoutOrder = order
	f.BackgroundColor3 = UIHelpers.rgbToColor3(UITheme.COLORS.bgSurface)
	f.BorderSizePixel = 0
	f.Parent = parent
	UIHelpers.addCorner(f, 8)
	local left = 8
	if def and not AssetManifest.isPlaceholderAsset(def.imageAssetId) then
		local art = Instance.new("ImageLabel")
		art.Name = "Carta"
		art.BackgroundTransparency = 1
		art.Position = UDim2.fromOffset(8, 5)
		art.Size = UDim2.fromOffset(30, height - 10)
		art.ScaleType = Enum.ScaleType.Fit
		art.Image = def.imageAssetId
		art.Parent = f
		left = 45
	end
	local caption = UIHelpers.createLabel(f, title, UDim2.new(1, -reserved - left, 1, 0), 14, "heading")
	caption.Position = UDim2.fromOffset(left, 0)
	caption.TextWrapped = true
	return f
end

local function render(resetScroll: boolean)
	local list = scroller
	if not list then return end
	local previousScroll = list.CanvasPosition
	list:ClearAllChildren()
	local flow = Instance.new("UIListLayout")
	flow.SortOrder = Enum.SortOrder.LayoutOrder
	flow.Padding = UDim.new(0, 6)
	flow.Parent = list

	local cards = owned()
	row(list, 0, 36, "Suas 3 favoritas • apenas nesta sessão", 8, nil)
	if not editing then
		for i = 1, 3 do
			local uid = slots[i]
			local card = if uid then cards[uid] else nil
			local def = if card then AssetManifest.getCard(card.defId) else nil
			if not def then
				slots[i] = nil
			end
			local title = if def then string.format("%d · %s", i, def.memberName) else string.format("%d · Vazio", i)
			local line = row(list, i, 54, title, if def then 149 else 91, def)
			makeButton(line, if def then "Trocar" else "Escolher", 76, -5, function()
				editing, page = i, 1
				render(true)
			end)
			if def then
				makeButton(line, "Remover", 66, -86, function()
					slots[i] = nil
					editing = nil
					render(true)
				end)
			end
		end
	end

	local target = editing
	if target then
		local available: {Owned} = {}
		for uid, card in cards do
			if type(uid) == "string" and not selectedElsewhere(uid, target) and slots[target] ~= uid then
				local def = AssetManifest.getCard(card.defId)
				if def then
					table.insert(available, {id = uid, def = def})
				end
			end
		end
		table.sort(available, function(a, b)
			if a.def.memberName == b.def.memberName then return a.id < b.id end
			return a.def.memberName < b.def.memberName
		end)
		local pages = math.max(1, math.ceil(#available / PAGE_SIZE))
		page = math.clamp(page, 1, pages)
		local heading = row(list, 4, 46, string.format("Escolha para o espaço %d", target), 90, nil)
		makeButton(heading, "Cancelar", 80, -5, function()
			editing = nil
			render(true)
		end)
		if #available == 0 then
			row(list, 5, 48, "Sem outras cartas para escolher.", 8, nil)
		end
		for i = 1, PAGE_SIZE do
			local entry = available[(page - 1) * PAGE_SIZE + i]
			if not entry then break end
			local line = row(list, i + 4, 54, entry.def.memberName .. " · " .. entry.def.group, 91, entry.def)
			makeButton(line, "Adicionar", 80, -5, function()
				if editing ~= target or owned()[entry.id] == nil or selectedElsewhere(entry.id, target) then
					render(true)
					return
				end
				slots[target] = entry.id
				editing = nil
				render(true)
			end)
		end
		if pages > 1 then
			local footer = row(list, 20, 46, string.format("%d / %d", page, pages), 165, nil)
			if page > 1 then
				makeButton(footer, "Anterior", 72, -82, function()
					page -= 1
					render(false)
				end)
			end
			if page < pages then
				makeButton(footer, "Próxima", 72, -5, function()
					page += 1
					render(false)
				end)
			end
		end
	end
	list.CanvasPosition = if resetScroll then Vector2.zero else previousScroll
end

function Bias.init(stateController: any, returnToAlbum: () -> ())
	state = stateController
	local newShell = UIHelpers.createModalShell(
		Players.LocalPlayer:WaitForChild("PlayerGui"),
		"KpopMinhaBiasGui",
		"Minha Bias",
		UITheme.Z_INDEX.modal,
		function()
			Bias.hide()
			returnToAlbum()
		end
	)
	shell = newShell
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "MinhaBiasCards"
	scroll.Size = UDim2.fromScale(1, 1)
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.ScrollBarThickness = 4
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.Parent = newShell.content
	scroller = scroll
end

function Bias.open()
	if shell then
		editing = nil
		shell.gui.Enabled = true
		render(true)
	end
end

function Bias.hide()
	if shell then
		shell.gui.Enabled = false
	end
	editing = nil
end

function Bias.isOpen(): boolean
	return shell ~= nil and shell.gui.Enabled
end

-- Read-only copy of the (up to 3) favorite uids, in slot order, for the photobook cover.
function Bias.getSlots(): { string }
	local cards = owned()
	local out: { string } = {}
	for i = 1, 3 do
		local uid = slots[i]
		if uid and cards[uid] ~= nil then
			table.insert(out, uid)
		end
	end
	return out
end

function Bias.refresh()
	if Bias.isOpen() then
		render(false)
	end
end

function Bias.destroy()
	if shell then
		shell.gui:Destroy()
	end
	shell, scroller, state = nil, nil, nil
	table.clear(slots)
end

return Bias