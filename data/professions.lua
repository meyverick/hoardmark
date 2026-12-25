-- data/professions.lua -- the nine primary professions a Profession tag may name, plus the
-- three secondary professions (Cooking, First Aid, Fishing). Secondaries are accepted only
-- together with a recipe rule (filter.normalize refuses them anywhere else), never as
-- reagent/material professions; data/professions keeps the two lists separate for that.

local ns = _G.Hoardmark

ns.PROFESSIONS = {
	"Alchemy",
	"Blacksmithing",
	"Enchanting",
	"Engineering",
	"Herbalism",
	"Leatherworking",
	"Mining",
	"Skinning",
	"Tailoring",
}

ns.PROFESSION_SET = {}
for _, name in ipairs(ns.PROFESSIONS) do
	ns.PROFESSION_SET[name] = true
end

-- Secondary professions in filterdb recipe-bit order (design D9: bits 9, 10, 11).
ns.SECONDARY_PROFESSIONS = { "Cooking", "First Aid", "Fishing" }

ns.SECONDARY_PROFESSION_SET = {}
for _, name in ipairs(ns.SECONDARY_PROFESSIONS) do
	ns.SECONDARY_PROFESSION_SET[name] = true
end

-- Every profession a recipe rule may name: primary order first, then secondaries.
-- voters.lua travels professions in this order and filterdb recipe bits index it.
ns.ALL_PROFESSIONS = {}
for _, name in ipairs(ns.PROFESSIONS) do
	ns.ALL_PROFESSIONS[#ns.ALL_PROFESSIONS + 1] = name
end
for _, name in ipairs(ns.SECONDARY_PROFESSIONS) do
	ns.ALL_PROFESSIONS[#ns.ALL_PROFESSIONS + 1] = name
end

ns.ALL_PROFESSION_SET = {}
for _, name in ipairs(ns.ALL_PROFESSIONS) do
	ns.ALL_PROFESSION_SET[name] = true
end
