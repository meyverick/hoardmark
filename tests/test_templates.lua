-- test_templates.lua -- overrides: filter fields, older templates, forget.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice" })
S.lootMethod = { 2, 0, nil }
local templates = ns.templates

-- A full override keeps every filter rule and the note.
local saved = assert(templates.save(7, {
	specs = { "Warrior:All" },
	professions = { "Mining" },
	recipe = { spell = 3100, skill = 250 },
	collect = "toy",
	note = "n",
}))
check("recipe kept", saved.recipe.spell == 3100 and saved.recipe.skill == 250)
check("collect kept", templates.get(7).collect == "toy" and templates.get(7).note == "n")

-- Refusals reach the caller as reasons and change nothing.
local before = templates.get(7)
local none, why = templates.save(7, { professions = { "Cooking" } })
check("secondary profession refused", none == nil and why:find("Cooking", 1, true) ~= nil)
check("a refused save changes nothing", templates.get(7) == before)
check("bad collect refused", templates.save(7, { collect = "pet" }) == nil)
check("a non-table refused", select(2, templates.validate("x")) == "template is not a table")

-- Templates written before this change load: no recipe, no collect.
local old = assert(templates.validate({ specs = { "Mage:Fire" }, professions = { "Tailoring" }, note = "old" }))
check("old template has no recipe or collect", old.recipe == nil and old.collect == nil and old.note == "old")

-- All nine classes saved equal no class rule.
local nine = {}
for _, class in ipairs(ns.filter.CLASS_NAMES) do
	nine[#nine + 1] = class .. ":All"
end
check("all classes save as none", #assert(templates.save(8, { specs = nine })).specs == 0)

-- Forget removes the override and nothing else.
check("forget removes", templates.forget(7) and templates.get(7) == nil and templates.get(8) ~= nil)

-- A saved template keeps every filter field exactly as saved.
assert(templates.save(9, {
	specs = { "Rogue:All" },
	professions = { "Alchemy" },
	recipe = { spell = 5, skill = 1 },
	collect = "mount",
	note = "x",
}))
local entry = templates.get(9)
check(
	"saved template keeps recipe and collect",
	entry.recipe.spell == 5 and entry.recipe.skill == 1 and entry.collect == "mount"
)

-- check: override_stays_apart_from_shipped_data
-- Saving an override for an item with a shipped default leaves the shipped
-- filter data (and its counts) untouched; only the override differs.
do
	ns.filterdb.feed("reagents", { "900001:1;" }) -- Alchemy reagent shipped default
	local facts = { classId = 5, subclassId = 0 }
	local shippedBefore = ns.filterDefaults.build(900001, facts)
	local r0, c0, g0 = ns.filterdb.counts()
	assert(templates.save(900001, { specs = {}, professions = { "Mining" }, note = "mine" }))
	local shippedAfter = ns.filterDefaults.build(900001, facts)
	local r1, c1, g1 = ns.filterdb.counts()
	local override = templates.get(900001)
	check(
		"override_stays_apart_from_shipped_data: shipped default unchanged, override differs",
		ns.filter.equal(shippedAfter, shippedBefore)
			and shippedAfter.professions[1] == "Alchemy"
			and override.professions[1] == "Mining"
			and r0 == r1
			and c0 == c1
			and g0 == g1
	)
end

-- check: template_round_trips_through_editor
-- Edit in the tagpanel editor, save the override, then socket the item again:
-- a fresh editor seeded from the saved template reads back the same filter and note.
do
	local host = CreateFrame("Frame", nil, UIParent)
	local editor = ns.tagpanel.create(host, 445, { rows = 3 })
	local edited = { specs = { "Mage:Fire" }, professions = { "Tailoring" }, note = "for the mage" }
	editor:Set(edited, edited.note, 424242)
	local override = editor:GetFilter()
	override.note = editor:GetNote()
	assert(templates.save(424242, override))
	local reopened = ns.tagpanel.create(host, 445, { rows = 3 })
	local restored = templates.forItem(424242)
	reopened:Set(restored, restored.note, 424242)
	check(
		"template_round_trips_through_editor: saved filter and note restore on re-socket",
		ns.filter.equal(reopened:GetFilter(), assert(ns.filter.normalize(edited)))
			and reopened:GetNote() == "for the mage"
	)
end

S.realPrint("test_templates ok")
