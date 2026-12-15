--!strict
-- Photobook de Eras (cosmetic only, derived 100% from the existing catalog + indexUnlocked).
--   - No new catalog data, no persistence, no rewards, no economy, no remotes.
--   - An "era" is (group x editorial chapter). Chapters group the existing `concept` field of each card.
--   - Completing an era (every card of that group+chapter discovered) unlocks, for the session view only,
--     the chapter's cosmetic cover theme on the photobook cover and a gold frame on that era's pages.

local Types = require("../Rules/Types")

type CardDefinition = Types.CardDefinition

export type EraChapter = {
	id: string,
	numeral: string,
	title: string,
	coverTitle: string,
	concepts: { string },
	order: number,
}

export type EraPage = {
	key: string,
	group: string,
	chapter: EraChapter,
	part: number,
	parts: number,
	defs: { CardDefinition },
	eraSize: number,
}

export type EraProgress = {
	key: string,
	group: string,
	chapter: EraChapter,
	owned: number,
	total: number,
	complete: boolean,
}

local PhotobookErasConfig = {}

-- Editorial chapters (order matters: I -> IV). Unknown concepts fall back to chapter I.
PhotobookErasConfig.CHAPTERS = {
	{
		id = "debut",
		numeral = "I",
		title = "Debut",
		coverTitle = "Capa Debut",
		concepts = { "Bronze", "Prata" },
		order = 1,
	},
	{
		id = "ouro",
		numeral = "II",
		title = "Era de Ouro",
		coverTitle = "Capa Ouro",
		concepts = { "Ouro", "Platina" },
		order = 2,
	},
	{
		id = "diamante",
		numeral = "III",
		title = "Era Diamante",
		coverTitle = "Capa Diamante",
		concepts = { "Diamante", "Toxico" },
		order = 3,
	},
	{
		id = "eclipse",
		numeral = "IV",
		title = "Era Eclipse",
		coverTitle = "Capa Eclipse",
		concepts = { "Sombra", "Cosmico", "Infernal", "Pesadelo" },
		order = 4,
	},
} :: { EraChapter }

local _chapterById: { [string]: EraChapter } = {}
local _chapterByConcept: { [string]: EraChapter } = {}
local _conceptRank: { [string]: number } = {}
for _, chapter in PhotobookErasConfig.CHAPTERS do
	_chapterById[chapter.id] = chapter
	for rank, concept in chapter.concepts do
		_chapterByConcept[string.lower(concept)] = chapter
		_conceptRank[string.lower(concept)] = rank
	end
end

function PhotobookErasConfig.getChapter(chapterId: string): EraChapter?
	return _chapterById[chapterId]
end

function PhotobookErasConfig.getChapterForConcept(concept: string?): EraChapter
	local found = if concept then _chapterByConcept[string.lower(concept)] else nil
	return found or PhotobookErasConfig.CHAPTERS[1]
end

function PhotobookErasConfig.eraKey(group: string, chapterId: string): string
	return group .. "::" .. chapterId
end

function PhotobookErasConfig.getEraKeyForCard(def: CardDefinition): string
	return PhotobookErasConfig.eraKey(def.group, PhotobookErasConfig.getChapterForConcept(def.concept).id)
end

-- Short printed catalog code for the insert ("encarte"), e.g. "PB-TWI-II".
function PhotobookErasConfig.catalogCode(group: string, chapter: EraChapter): string
	local cleaned = string.gsub(group, "[^%w]", "")
	local letters = string.upper(cleaned)
	return string.format("PB-%s-%s", string.sub(letters, 1, 3), chapter.numeral)
end

local function conceptRank(concept: string?): number
	return if concept then (_conceptRank[string.lower(concept)] or 99) else 99
end

-- Deterministic photobook order: group, chapter (I..IV), pinned card first inside its era, concept, defId.
function PhotobookErasConfig.sortForEras(defs: { CardDefinition }, pinDefId: number?): { CardDefinition }
	local out = table.clone(defs)
	table.sort(out, function(a: CardDefinition, b: CardDefinition): boolean
		if a.group ~= b.group then
			return a.group < b.group
		end
		local ca = PhotobookErasConfig.getChapterForConcept(a.concept)
		local cb = PhotobookErasConfig.getChapterForConcept(b.concept)
		if ca.order ~= cb.order then
			return ca.order < cb.order
		end
		local aPinned = pinDefId ~= nil and a.defId == pinDefId
		local bPinned = pinDefId ~= nil and b.defId == pinDefId
		if aPinned ~= bPinned then
			return aPinned
		end
		local ra, rb = conceptRank(a.concept), conceptRank(b.concept)
		if ra ~= rb then
			return ra < rb
		end
		return a.defId < b.defId
	end)
	return out
end

-- One era per insert page; eras larger than pageSize continue on "Parte 2/2" pages.
function PhotobookErasConfig.buildEraPages(defs: { CardDefinition }, pageSize: number, pinDefId: number?): { EraPage }
	local size = math.max(1, math.floor(pageSize))
	local sorted = PhotobookErasConfig.sortForEras(defs, pinDefId)
	local pages: { EraPage } = {}
	local i = 1
	while i <= #sorted do
		local first = sorted[i]
		local chapter = PhotobookErasConfig.getChapterForConcept(first.concept)
		local key = PhotobookErasConfig.eraKey(first.group, chapter.id)
		local eraDefs: { CardDefinition } = {}
		while i <= #sorted and PhotobookErasConfig.getEraKeyForCard(sorted[i]) == key do
			table.insert(eraDefs, sorted[i])
			i += 1
		end
		local parts = math.max(1, math.ceil(#eraDefs / size))
		for part = 1, parts do
			local chunk: { CardDefinition } = {}
			for j = (part - 1) * size + 1, math.min(part * size, #eraDefs) do
				table.insert(chunk, eraDefs[j])
			end
			table.insert(pages, {
				key = key,
				group = first.group,
				chapter = chapter,
				part = part,
				parts = parts,
				defs = chunk,
				eraSize = #eraDefs,
			})
		end
	end
	return pages
end

-- Mirrors BinderView group-completion semantics: retired cards only count once discovered.
function PhotobookErasConfig.computeProgress(
	defs: { CardDefinition },
	unlockedMap: { [string]: boolean }
): ({ [string]: EraProgress }, { EraProgress })
	local byKey: { [string]: EraProgress } = {}
	local ordered: { EraProgress } = {}
	for _, def in PhotobookErasConfig.sortForEras(defs, nil) do
		local isUnlocked = unlockedMap[tostring(def.defId)] == true
		if def.status == "ACTIVE" or isUnlocked then
			local chapter = PhotobookErasConfig.getChapterForConcept(def.concept)
			local key = PhotobookErasConfig.eraKey(def.group, chapter.id)
			local entry = byKey[key]
			if not entry then
				local created: EraProgress = {
					key = key,
					group = def.group,
					chapter = chapter,
					owned = 0,
					total = 0,
					complete = false,
				}
				byKey[key] = created
				table.insert(ordered, created)
				entry = created
			end
			assert(entry, "era progress entry")
			entry.total += 1
			if isUnlocked then
				entry.owned += 1
			end
		end
	end
	for _, entry in ordered do
		entry.complete = entry.total > 0 and entry.owned >= entry.total
	end
	return byKey, ordered
end

-- Cosmetic cover themes unlocked this session: a chapter's cover unlocks once any era of that chapter is complete.
function PhotobookErasConfig.getUnlockedCovers(ordered: { EraProgress }): { EraChapter }
	local unlocked: { [string]: boolean } = {}
	for _, entry in ordered do
		if entry.complete then
			unlocked[entry.chapter.id] = true
		end
	end
	local out: { EraChapter } = {}
	for _, chapter in PhotobookErasConfig.CHAPTERS do
		if unlocked[chapter.id] then
			table.insert(out, chapter)
		end
	end
	return out
end

return PhotobookErasConfig
