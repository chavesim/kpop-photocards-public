--!strict
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config")
local GameConfig = require(Config:WaitForChild("GameConfig"))
local Events = require(Config:WaitForChild("EventsConfig"))
local UIHelpers = require(script.Parent.UIHelpers)

local WheelBoardView = {}
local GOLD = Color3.fromRGB(255, 211, 139)
local WHITE = Color3.fromRGB(255, 248, 246)
local MUTED = Color3.fromRGB(197, 185, 215)
local MIDNIGHT = Color3.fromRGB(18, 14, 36)
local PRIZE_COLORS = {
	Color3.fromRGB(255, 209, 133), Color3.fromRGB(154, 202, 255),
	Color3.fromRGB(255, 197, 146), Color3.fromRGB(201, 161, 255),
	Color3.fromRGB(255, 218, 138), Color3.fromRGB(144, 230, 240),
	Color3.fromRGB(255, 167, 203), Color3.fromRGB(255, 205, 124),
}
export type View = {
	highlight: (number, boolean) -> (),
	showMessage: (string, string, boolean?) -> (),
}

local function frame(parent: Instance, name: string, color: Color3): Frame
	local panel = Instance.new("Frame")
	panel.Name = name
	panel.BorderSizePixel = 0
	panel.BackgroundColor3 = color
	panel.Parent = parent
	return panel
end

local function gradient(parent: GuiObject, top: Color3, bottom: Color3, rotation: number?): UIGradient
	local fill = Instance.new("UIGradient")
	fill.Color = ColorSequence.new(top, bottom)
	fill.Rotation = rotation or 90
	fill.Parent = parent
	return fill
end

local function text(parent: Instance, value: string, font: "display" | "heading" | "body" | "mono",
	maxSize: number, color: Color3): TextLabel
	local label = UIHelpers.createLabel(parent, value, UDim2.fromScale(1, 1), maxSize, font, color)
	label.TextScaled = true
	label.TextWrapped = true
	label.TextTruncate = Enum.TextTruncate.None
	label.TextXAlignment = Enum.TextXAlignment.Center
	local range = Instance.new("UITextSizeConstraint")
	range.MinTextSize = 10
	range.MaxTextSize = maxSize
	range.Parent = label
	return label
end

local function centered(object: GuiObject, x: number, y: number, w: number, h: number): ()
	object.AnchorPoint = Vector2.new(.5, .5)
	object.Position = UDim2.fromScale(x, y)
	object.Size = UDim2.fromScale(w, h)
end

function WheelBoardView.create(parent: Frame): View
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "WheelScroll"
	scroll.Size = UDim2.new(1, 0, 1, -60)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.CanvasSize = UDim2.fromOffset(0, 0)
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.ScrollBarThickness = 3
	scroll.ScrollBarImageColor3 = GOLD
	scroll.Parent = parent

	local board = frame(scroll, "WheelBoard", MIDNIGHT)
	board.BackgroundTransparency = 1
	local hero = frame(board, "WheelStage", Color3.new(1, 1, 1))
	UIHelpers.addCorner(hero, 16)
	local heroStroke = UIHelpers.addStroke(hero, GOLD, 1.4, .42)
	gradient(hero, Color3.fromRGB(62, 28, 77), MIDNIGHT, 132)

	local dial = frame(hero, "Marquee", MIDNIGHT)
	dial.BackgroundTransparency = 1
	UIHelpers.addAspectRatio(dial, 1)
	for _, radius in { .96, .82, .65 } do
		local ring = frame(dial, "Ring", MIDNIGHT)
		centered(ring, .5, .5, radius, radius)
		ring.BackgroundTransparency = 1
		UIHelpers.addCorner(ring, 1000)
		UIHelpers.addStroke(ring, GOLD, if radius > .9 then 1.6 else 1, if radius > .9 then .34 else .75)
	end
	local bulbs: { Frame } = {}
	for index = 1, 8 do
		local angle = math.rad((index - 1) * 45 - 90)
		local bulb = frame(dial, "PrizeLight", GOLD)
		centered(bulb, .5 + math.cos(angle)*.445, .5 + math.sin(angle)*.445, .038, .038)
		bulb.Rotation = 45
		bulb.BackgroundTransparency = .62
		bulbs[index] = bulb
	end
	local emblem = frame(dial, "MarqueeEmblem", Color3.fromRGB(187, 117, 94))
	centered(emblem, .5, .5, .35, .35)
	emblem.Rotation = 45
	UIHelpers.addCorner(emblem, 6)
	UIHelpers.addStroke(emblem, GOLD, 2, .08)
	local insignia = frame(emblem, "Inset", Color3.fromRGB(97, 40, 82))
	centered(insignia, .5, .5, .64, .64)
	UIHelpers.addCorner(insignia, 3)
	UIHelpers.addStroke(insignia, GOLD, 1.2, .16)
	local jewel = frame(insignia, "Jewel", WHITE)
	centered(jewel, .5, .5, .32, .32)
	UIHelpers.addCorner(jewel, 2)

	local title = text(hero, "Roleta do Festival", "display", 31, WHITE)
	local subtitle = text(hero, "Prêmios em moedas e pacotes", "body", 16, MUTED)
	local bonus = frame(board, "VipBonus", Color3.fromRGB(73, 45, 56))
	UIHelpers.addCorner(bonus, 10)
	UIHelpers.addStroke(bonus, GOLD, 1.2, .38)
	local bonusCopy = text(bonus, string.format(
		"Bônus VIP de %d dias  ·  %g%% de chance no giro grátis",
		GameConfig.VIP_DURATION_DAYS,
		Events.WHEEL_FREE_VIP_CHANCE * 100
	), "heading", 14, GOLD)
	centered(bonusCopy, .5, .5, .95, .72)
	local rewards = frame(board, "Rewards", MIDNIGHT)
	rewards.BackgroundTransparency = 1
	local grid = Instance.new("UIGridLayout")
	grid.CellPadding = UDim2.fromOffset(7, 7)
	grid.SortOrder = Enum.SortOrder.LayoutOrder
	grid.Parent = rewards

	local strokes: { UIStroke } = {}
	local fills: { UIGradient } = {}
	for index, wedge in Events.WHEEL_WEDGES do
		local accent = PRIZE_COLORS[index] or GOLD
		local tile = frame(rewards, "Reward" .. index, Color3.new(1, 1, 1))
		tile.LayoutOrder = index
		UIHelpers.addCorner(tile, 11)
		strokes[index] = UIHelpers.addStroke(tile, accent, 1.3, .59)
		fills[index] = gradient(tile, MIDNIGHT:Lerp(accent, .19), MIDNIGHT)
		local icon = frame(tile, "RewardArt", MIDNIGHT)
		icon.BackgroundTransparency = 1
		centered(icon, .5, .35, .65, .48)
		if wedge.pack then
			local pack = UIHelpers.createPackCover(icon, wedge.pack, true)
			centered(pack, .5, .5, 1, 1)
			UIHelpers.addAspectRatio(pack, .73)
		else
			local coin = frame(icon, "Coin", Color3.fromRGB(112, 66, 43))
			centered(coin, .5, .5, .86, .86)
			UIHelpers.addAspectRatio(coin, 1)
			UIHelpers.addCorner(coin, 1000)
			UIHelpers.addStroke(coin, accent, 1.6, .13)
			text(coin, "$", "display", 25, accent)
		end
		local name = if wedge.cash then UIHelpers.formatCash(wedge.cash) else wedge.label:gsub(" Pack$", "")
		centered(text(tile, name, "heading", 17, WHITE), .5, .70, .93, .20)
		local chance = string.format("%g%%", wedge.weight / Events.WHEEL_TOTAL_WEIGHT * 100):gsub("%.", ",")
		centered(text(tile, chance, "mono", 13, accent), .5, .89, .88, .14)
	end

	local function layout(): ()
		local size = scroll.AbsoluteSize
		local compact = size.X < 620
		local height = math.max(size.Y, if compact then 412 else 272)
		bonus.Size = UDim2.new(1, 0, 0, 34)
		bonus.Position = UDim2.new(0, 0, 1, -36)
		board.Size = UDim2.new(1, if height > size.Y then -7 else 0, 0, height)
		scroll.CanvasSize = UDim2.fromOffset(0, height)
		if compact then
			hero.Size = UDim2.new(1, 0, 0, 148)
			centered(dial, .22, .5, .35, .84)
			centered(title, .68, .40, .58, .34)
			centered(subtitle, .68, .71, .57, .28)
			bonus.Position = UDim2.fromOffset(0, 156)
			rewards.Position = UDim2.fromOffset(0, 199)
			rewards.Size = UDim2.new(1, 0, 1, -201)
		else
			hero.Size = UDim2.new(.42, -5, 1, -44)
			centered(dial, .5, .38, .80, .67)
			centered(title, .5, .77, .89, .18)
			centered(subtitle, .5, .91, .89, .13)
			rewards.Position = UDim2.new(.42, 3, 0, 0)
			rewards.Size = UDim2.new(.58, -3, 1, -44)
		end
		grid.CellSize = UDim2.new(.25, -6, .5, -4)
	end
	scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
	layout()

	local function highlight(index: number, landed: boolean): ()
		for i, stroke in strokes do
			local accent = PRIZE_COLORS[i] or GOLD
			stroke.Transparency = if i == index then 0 else .59
			stroke.Thickness = if i == index and landed then 2.5 else 1.3
			fills[i].Color = ColorSequence.new(MIDNIGHT:Lerp(accent, if i == index then .43 else .19), MIDNIGHT)
			bulbs[i].BackgroundTransparency = if i == index then 0 else .62
			bulbs[i].BackgroundColor3 = if i == index then accent else GOLD
		end
	end

	return {
		highlight = highlight,
		showMessage = function(heading: string, detail: string, landed: boolean?)
			title.Text = heading
			subtitle.Text = detail
			heroStroke.Transparency = if landed then .06 else .42
			heroStroke.Thickness = if landed then 2.5 else 1.4
		end,
	}
end

return table.freeze(WheelBoardView)
