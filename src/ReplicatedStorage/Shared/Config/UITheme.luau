--!strict
-- Mobile-first visual design tokens for Kpop Cards UI.
-- Pure Luau: colors stored as RgbColor tables; Client UIHelpers converts to Color3/Enum.Font.

local Types = require("../Rules/Types")

export type RgbColor = Types.RgbColor

local UITheme = {
	-- Photocard geometry & ergonomics
	CARD_ASPECT_RATIO = 2 / 3, -- Vertical 2:3 K-pop photocard
	MIN_TOUCH_TARGET_PX = 44, -- Minimum mobile touch target size
	SAFE_PADDING_PX = 12,
	GRID_GAP_PX = 10,
	VIRTUAL_POOL_SIZE = 32, -- Reused cells for inventory/binder (24-36 range)

	-- Radii
	RADIUS = {
		sm = 6,
		md = 10,
		lg = 16,
		pill = 999,
	},

	-- Backstage Live palette (2.03-preview): graphite surfaces, electric blue for action/navigation,
	-- champagne gold for currency & rewards. Token names are kept for compatibility:
	--   accentPink   -> electric blue FILL (textPrimary label 4.7:1, white 5.2:1: AA for 16px button text)
	--   accentCyan   -> electric blue LIGHT (text/strokes on graphite >= 6.5:1, dark text on it >= 7:1)
	--   accentPurple -> indigo blue (white text >= 5:1), used sparingly
	--   accentGold   -> champagne gold (currency/rewards; dark text on it >= 11:1)
	COLORS = {
		bgPrimary = { r = 17, g = 19, b = 24 } :: RgbColor, -- #111318 graphite black
		bgSurface = { r = 26, g = 29, b = 36 } :: RgbColor, -- #1A1D24 graphite
		bgElevated = { r = 37, g = 41, b = 51 } :: RgbColor, -- #252933 elevated graphite
		bgOverlay = { r = 8, g = 9, b = 12 } :: RgbColor,

		textPrimary = { r = 244, g = 245, b = 248 } :: RgbColor, -- #F4F5F8
		textSecondary = { r = 183, g = 189, b = 201 } :: RgbColor, -- #B7BDC9 (8.9:1 on surface)
		textMuted = { r = 138, g = 145, b = 160 } :: RgbColor, -- #8A91A0 (>= 4.6:1 on elevated)

		accentPink = { r = 34, g = 98, b = 240 } :: RgbColor, -- #2262F0 electric blue (fills)
		accentCyan = { r = 92, g = 164, b = 255 } :: RgbColor, -- #5CA4FF electric blue light (text/strokes)
		accentPurple = { r = 88, g = 96, b = 214 } :: RgbColor, -- #5860D6 indigo blue
		accentGold = { r = 230, g = 200, b = 143 } :: RgbColor, -- #E6C88F champagne gold

		success = { r = 74, g = 224, b = 152 } :: RgbColor,
		warning = { r = 255, g = 196, b = 82 } :: RgbColor,
		danger = { r = 255, g = 86, b = 112 } :: RgbColor,

		borderSubtle = { r = 52, g = 58, b = 72 } :: RgbColor, -- #343A48
		borderBright = { r = 244, g = 245, b = 248 } :: RgbColor,
	},

	-- Font names (mapped to Enum.Font[name] on client)
	FONTS = {
		display = "GothamBlack",
		heading = "GothamBold",
		body = "GothamMedium",
		mono = "RobotoMono",
	},

	-- Text sizes (scaled cleanly on mobile & desktop)
	TEXT_SIZES = {
		xs = 12,
		sm = 14,
		md = 16,
		lg = 20,
		xl = 26,
		hero = 34,
	},

	-- Layering order
	Z_INDEX = {
		hud = 10,
		modal = 30,
		packOpening = 50,
		toast = 70,
		directorPanel = 90,
	},
}

return table.freeze(UITheme)
