-- data/professions.lua -- the nine primary professions a Profession tag may name. Secondary
-- skills (Cooking, Fishing, First Aid) and skill-line headers are never listed, so they never match.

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
