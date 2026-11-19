-- test_templates.lua -- overrides: filter fields, older templates, forget, archive round trips.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice" })
S.lootMethod = { 2, 0, nil }
local templates, ie = ns.templates, ns.importexport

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

-- The archive carries every filter field and reads back.
assert(templates.save(9, {
	specs = { "Rogue:All" },
	professions = { "Alchemy" },
	recipe = { spell = 5, skill = 1 },
	collect = "mount",
	note = "x",
}))
local text = assert(ie.export("A"))
local scratch = assert(ie.decode(text))
local entry = scratch.templates[9]
check(
	"archive keeps recipe and collect",
	entry.recipe.spell == 5 and entry.recipe.skill == 1 and entry.collect == "mount"
)

-- An archive from before envelope v2 is rejected with the unsupported-version cause.
local legacy = ie.encode({
	v = 1,
	k = "A",
	epoch = 1,
	partial = false,
	standings = {},
	templates = { [11] = { specs = { "Mage:All" }, professions = {}, note = "legacy" } },
})
local badScratch, badWhy = ie.decode(assert(legacy))
check("v1 archive rejected", badScratch == nil and badWhy == "unsupported version 1")

-- A v2 archive with minimal templates (no recipe/collect) decodes and imports cleanly.
local minimal = ie.encode({
	v = 2,
	k = "A",
	epoch = 1,
	partial = false,
	standings = {},
	templates = { [11] = { specs = { "Mage:All" }, professions = {}, note = "minimal" } },
})
local minScratch = assert(ie.decode(assert(minimal)))
check("minimal v2 archive decodes", minScratch.templates[11].note == "minimal")
local result = assert(ie.import(minimal, {}))
check(
	"minimal v2 archive imports",
	result ~= nil and templates.get(11).specs[1] == "Mage:All" and templates.get(11).recipe == nil
)

S.realPrint("test_templates ok")
