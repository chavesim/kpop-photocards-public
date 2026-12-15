--!strict
-- Card mutation definitions including standard and rare chase mutations:
-- Standard: Foil, Holo, Gold, Neon, Diamond, Prism
-- Rare / Ultra-Rare / Secret: Galaxy, Ethereal, BloodMoon, Celestial, Glitch
-- ZERO extra textures: all mutation visuals are rendered via UIGradient, tint, and particles.

local Types = require("../Rules/Types")

export type MutationId = Types.MutationId
export type MutationDefinition = Types.MutationDefinition

local BY_ID: { [MutationId]: MutationDefinition } = {
	None = {
		id = "None",
		displayName = "Standard",
		sortOrder = 0,
		weight = 0, -- Rolled when mutationBaseChance misses
		cashMultiplier = 1.0,
		gradientStops = {
			{ time = 0, color = { r = 255, g = 255, b = 255 } },
			{ time = 1, color = { r = 255, g = 255, b = 255 } },
		},
		gradientRotation = 0,
		tintColor = { r = 255, g = 255, b = 255 },
		particlePreset = "none",
		badgeText = "",
		isRare = false,
	},
	Foil = {
		id = "Foil",
		displayName = "Foil",
		sortOrder = 1,
		weight = 460,
		cashMultiplier = 1.5,
		gradientStops = {
			{ time = 0, color = { r = 225, g = 232, b = 245 } },
			{ time = 0.5, color = { r = 255, g = 255, b = 255 } },
			{ time = 1, color = { r = 185, g = 198, b = 220 } },
		},
		gradientRotation = 35,
		tintColor = { r = 232, g = 240, b = 255 },
		particlePreset = "sparkle",
		badgeText = "FOIL",
		isRare = false,
	},
	Holo = {
		id = "Holo",
		displayName = "Holo",
		sortOrder = 2,
		weight = 240,
		cashMultiplier = 2.25,
		gradientStops = {
			{ time = 0, color = { r = 255, g = 148, b = 220 } },
			{ time = 0.5, color = { r = 132, g = 238, b = 255 } },
			{ time = 1, color = { r = 255, g = 236, b = 140 } },
		},
		gradientRotation = 45,
		tintColor = { r = 212, g = 242, b = 255 },
		particlePreset = "rainbow",
		badgeText = "HOLO",
		isRare = false,
	},
	Gold = {
		id = "Gold",
		displayName = "Gold",
		sortOrder = 3,
		weight = 150,
		cashMultiplier = 3.0,
		gradientStops = {
			{ time = 0, color = { r = 255, g = 232, b = 132 } },
			{ time = 0.5, color = { r = 255, g = 194, b = 52 } },
			{ time = 1, color = { r = 214, g = 140, b = 26 } },
		},
		gradientRotation = 40,
		tintColor = { r = 255, g = 214, b = 96 },
		particlePreset = "gold_glint",
		badgeText = "GOLD",
		isRare = false,
	},
	Neon = {
		id = "Neon",
		displayName = "Neon",
		sortOrder = 4,
		weight = 105,
		cashMultiplier = 4.0,
		gradientStops = {
			{ time = 0, color = { r = 255, g = 56, b = 184 } },
			{ time = 0.5, color = { r = 130, g = 88, b = 255 } },
			{ time = 1, color = { r = 46, g = 242, b = 255 } },
		},
		gradientRotation = 60,
		tintColor = { r = 255, g = 128, b = 232 },
		particlePreset = "neon_pulse",
		badgeText = "NEON",
		isRare = false,
	},
	Diamond = {
		id = "Diamond",
		displayName = "Diamond",
		sortOrder = 5,
		weight = 70,
		cashMultiplier = 5.5,
		gradientStops = {
			{ time = 0, color = { r = 210, g = 252, b = 255 } },
			{ time = 0.5, color = { r = 112, g = 224, b = 255 } },
			{ time = 1, color = { r = 168, g = 204, b = 255 } },
		},
		gradientRotation = 50,
		tintColor = { r = 148, g = 236, b = 255 },
		particlePreset = "diamond_frost",
		badgeText = "DIAMOND",
		isRare = false,
	},
	Prism = {
		id = "Prism",
		displayName = "Prism",
		sortOrder = 6,
		weight = 45,
		cashMultiplier = 7.0,
		gradientStops = {
			{ time = 0, color = { r = 255, g = 84, b = 120 } },
			{ time = 0.33, color = { r = 255, g = 224, b = 78 } },
			{ time = 0.66, color = { r = 74, g = 255, b = 198 } },
			{ time = 1, color = { r = 142, g = 112, b = 255 } },
		},
		gradientRotation = 75,
		tintColor = { r = 255, g = 232, b = 175 },
		particlePreset = "prism_shards",
		badgeText = "PRISM",
		isRare = false,
	},
	Galaxy = {
		id = "Galaxy",
		displayName = "Galaxy",
		sortOrder = 7,
		weight = 22,
		cashMultiplier = 10.0,
		gradientStops = {
			{ time = 0, color = { r = 168, g = 96, b = 255 } },
			{ time = 0.5, color = { r = 72, g = 46, b = 178 } },
			{ time = 1, color = { r = 255, g = 104, b = 218 } },
		},
		gradientRotation = 110,
		tintColor = { r = 196, g = 148, b = 255 },
		particlePreset = "galaxy_stars",
		badgeText = "GALAXY",
		isRare = true,
	},
	Ethereal = {
		id = "Ethereal",
		displayName = "Ethereal",
		sortOrder = 8,
		weight = 14,
		cashMultiplier = 12.5,
		gradientStops = {
			{ time = 0, color = { r = 196, g = 255, b = 250 } },
			{ time = 0.45, color = { r = 255, g = 176, b = 248 } },
			{ time = 1, color = { r = 138, g = 166, b = 255 } },
		},
		gradientRotation = 90,
		tintColor = { r = 228, g = 212, b = 255 },
		particlePreset = "ethereal_aura",
		badgeText = "ETHEREAL",
		isRare = true,
	},
	BloodMoon = {
		id = "BloodMoon",
		displayName = "Blood Moon",
		sortOrder = 9,
		weight = 8,
		cashMultiplier = 16.0,
		gradientStops = {
			{ time = 0, color = { r = 255, g = 62, b = 92 } },
			{ time = 0.5, color = { r = 164, g = 18, b = 46 } },
			{ time = 1, color = { r = 255, g = 132, b = 82 } },
		},
		gradientRotation = 125,
		tintColor = { r = 255, g = 94, b = 114 },
		particlePreset = "blood_eclipse",
		badgeText = "BLOOD MOON",
		isRare = true,
	},
	Celestial = {
		id = "Celestial",
		displayName = "Celestial",
		sortOrder = 10,
		weight = 4,
		cashMultiplier = 22.0,
		gradientStops = {
			{ time = 0, color = { r = 255, g = 246, b = 196 } },
			{ time = 0.5, color = { r = 255, g = 204, b = 96 } },
			{ time = 1, color = { r = 168, g = 232, b = 255 } },
		},
		gradientRotation = 80,
		tintColor = { r = 255, g = 238, b = 168 },
		particlePreset = "celestial_halo",
		badgeText = "CELESTIAL",
		isRare = true,
	},
	Glitch = {
		id = "Glitch",
		displayName = "Glitch",
		sortOrder = 11,
		weight = 2,
		cashMultiplier = 30.0,
		gradientStops = {
			{ time = 0, color = { r = 46, g = 255, b = 184 } },
			{ time = 0.35, color = { r = 255, g = 46, b = 176 } },
			{ time = 0.7, color = { r = 74, g = 212, b = 255 } },
			{ time = 1, color = { r = 255, g = 248, b = 92 } },
		},
		gradientRotation = 15,
		tintColor = { r = 104, g = 255, b = 210 },
		particlePreset = "glitch_matrix",
		badgeText = "GLITCH",
		isRare = true,
	},
}

local ORDERED_IDS: { MutationId } = {
	"None",
	"Foil",
	"Holo",
	"Gold",
	"Neon",
	"Diamond",
	"Prism",
	"Galaxy",
	"Ethereal",
	"BloodMoon",
	"Celestial",
	"Glitch",
} :: { MutationId }

local ROLLABLE_IDS: { MutationId } = {
	"Foil",
	"Holo",
	"Gold",
	"Neon",
	"Diamond",
	"Prism",
	"Galaxy",
	"Ethereal",
	"BloodMoon",
	"Celestial",
	"Glitch",
} :: { MutationId }

local RARE_IDS: { MutationId } = {
	"Galaxy",
	"Ethereal",
	"BloodMoon",
	"Celestial",
	"Glitch",
} :: { MutationId }

local ORDERED_DEFS: { MutationDefinition } = {}
for _, id: MutationId in ORDERED_IDS do
	table.insert(ORDERED_DEFS, BY_ID[id])
end

local MutationsConfig = {
	BY_ID = BY_ID :: { [MutationId]: MutationDefinition },
	ORDERED_IDS = ORDERED_IDS :: { MutationId },
	ROLLABLE_IDS = ROLLABLE_IDS :: { MutationId },
	RARE_IDS = RARE_IDS :: { MutationId },
}

function MutationsConfig.get(id: string): MutationDefinition?
	return (BY_ID :: any)[id]
end

function MutationsConfig.isValid(id: string): boolean
	return (BY_ID :: any)[id] ~= nil
end

function MutationsConfig.isRare(id: string): boolean
	local def = (BY_ID :: any)[id]
	return def ~= nil and def.isRare == true
end

function MutationsConfig.getAllOrdered(): { MutationDefinition }
	return ORDERED_DEFS
end

return table.freeze(MutationsConfig)
