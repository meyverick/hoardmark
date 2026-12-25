-- test_filter.lua -- the item filter model: normalization, refusals, equality, recipe encoding, summary.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.load("core.lua", "data/professions.lua", "filter.lua")
local filter = ns.filter

local ALL = {}
for _, class in ipairs(filter.CLASS_NAMES) do
	ALL[#ALL + 1] = class .. ":All"
end

-- A full filter keeps every rule, sorted and unique.
local full = assert(filter.normalize({
	specs = { "Warrior:Arms", "Mage:All", "Mage:All" },
	professions = { "Mining", "Blacksmithing" },
	recipe = { spell = 3100, skill = 250 },
	collect = "mount",
}))
-- check: filter_with_every_rule_valid
check(
	"filter_with_every_rule_valid: specs sorted and unique",
	#full.specs == 2 and full.specs[1] == "Mage:All" and full.specs[2] == "Warrior:Arms"
)
check(
	"filter_with_every_rule_valid: professions sorted",
	full.professions[1] == "Blacksmithing" and full.professions[2] == "Mining"
)
check(
	"filter_with_every_rule_valid: recipe and collect kept",
	full.recipe.spell == 3100 and full.recipe.skill == 250 and full.collect == "mount"
)

-- Refusals name their reason.
local bad, why = filter.normalize({ professions = { "Cooking" } })
-- check: secondary_profession_refused_without_recipe
check(
	"secondary_profession_refused_without_recipe: Cooking refused naming it",
	bad == nil and why:find("Cooking", 1, true) ~= nil
)
check(
	"secondary_profession_refused_without_recipe: Fishing refused",
	filter.normalize({ professions = { "Fishing" } }) == nil
)
check(
	"secondary_profession_refused_without_recipe: First Aid refused",
	filter.normalize({ professions = { "First Aid" } }) == nil
)
check(
	"secondary_profession_refused_without_recipe: secondary on a collect rule refused",
	filter.normalize({ professions = { "Cooking" }, collect = "mount" }) == nil
)
local cooking =
	assert(filter.normalize({ professions = { "Cooking" }, recipe = { skill = 75, profession = "Cooking" } }))
-- check: secondary_profession_allowed_on_recipe
check(
	"secondary_profession_allowed_on_recipe: Cooking kept with a recipe rule",
	cooking.professions[1] == "Cooking" and cooking.recipe.skill == 75 and cooking.recipe.profession == "Cooking"
)
check(
	"an unknown profession is refused",
	filter.normalize({ professions = { "Necromancy" }, recipe = { skill = 1 } }) == nil
)
bad, why = filter.normalize({ specs = { "Warrior" } })
-- check: unknown_collect_kind_refused
check("spec tag without a colon refused", bad == nil and why:find("Class:Spec", 1, true) ~= nil)
bad, why = filter.normalize({ collect = "dragon" })
check("unknown_collect_kind_refused: refused with a reason", bad == nil and why:find("mount", 1, true) ~= nil)
check("recipe without a profession refused", filter.normalize({ recipe = { spell = 1, skill = 1 } }) == nil)
check("recipe without a skill refused", filter.normalize({ professions = { "Mining" }, recipe = { spell = 1 } }) == nil)
check(
	"recipe profession must be named among professions",
	filter.normalize({ professions = { "Mining" }, recipe = { skill = 1, profession = "Cooking" } }) == nil
)
check("a non-table is refused", filter.normalize("x") == nil)
check("an empty table is valid", filter.normalize({}) ~= nil)

-- Every class ticked collapses to no class rule; spec keys and a missing class do not.
local all = assert(filter.normalize({ specs = ALL }))
-- check: all_classes_normalize_away
check("all_classes_normalize_away: nine Class:All become no class rule", #all.specs == 0 and filter.isEmpty(all))
local eight = {}
for index = 1, 8 do
	eight[#eight + 1] = ALL[index]
end
check("eight classes stay a rule", #assert(filter.normalize({ specs = eight })).specs == 8)
local arms = { "Warrior:Arms" }
for index = 2, 9 do
	arms[#arms + 1] = ALL[index]
end
check("a spec key keeps the rule", #assert(filter.normalize({ specs = arms })).specs == 9)
check(
	"all classes with a profession keeps the profession",
	#assert(filter.normalize({ specs = ALL, professions = { "Mining" } })).professions == 1
)

-- isEmpty counts specs, professions, and collect only.
check("empty filter", filter.isEmpty(filter.empty()) and filter.isEmpty(nil))
check("a profession is a rule", not filter.isEmpty({ specs = {}, professions = { "Mining" } }))
check("a collectible is a rule", not filter.isEmpty({ specs = {}, professions = {}, collect = "toy" }))

-- equal and copy.
local copy = filter.copy(full)
check("copy is equal", filter.equal(full, copy))
copy.specs[1] = "Druid:All"
check("copy is independent", full.specs[1] == "Mage:All" and not filter.equal(full, copy))
check(
	"recipe difference is noticed",
	not filter.equal(
		full,
		assert(filter.normalize({ specs = full.specs, professions = full.professions, collect = "mount" }))
	)
)
check("nil equals empty", filter.equal(nil, filter.empty()))

-- Recipe wire form round-trips.
check("encode", filter.encodeRecipe({ spell = 3100, skill = 250 }) == "3100:250" and filter.encodeRecipe(nil) == "")
local decoded = filter.decodeRecipe("3100:250")
check("decode", decoded.spell == 3100 and decoded.skill == 250)
check(
	"decode refuses junk",
	filter.decodeRecipe("") == nil and filter.decodeRecipe("a:b") == nil and filter.decodeRecipe(nil) == nil
)

-- Display names never repeat a class that is already whole.
check(
	"a whole class hides its own spec keys",
	table.concat(filter.specNames({ "Warrior:All", "Warrior:Fury", "Mage:Fire" }), ",") == "Warrior,Mage Fire"
)

-- Summary line.
check("open summary", filter.summary(filter.empty()) == "Open to everyone")
check("full summary", filter.summary(full) == "Mage, Warrior Arms | Blacksmithing, Mining | Mount")

-- Legacy shapes: an old queue entry (class/profession tags plus a note) and a saved
-- filter carrying the older usable-now marker or a stored recipe spell load intact.
local legacyEntry =
	{ itemId = 1234, filter = { specs = { "Mage:All" }, professions = { "Tailoring" }, note = "for clothies" } }
local legacyFilter = assert(filter.normalize(legacyEntry.filter))
-- check: old_queue_entry_loads
check(
	"old_queue_entry_loads: same classes and professions, no recipe or collect inferred",
	legacyFilter.specs[1] == "Mage:All"
		and legacyFilter.professions[1] == "Tailoring"
		and legacyFilter.recipe == nil
		and legacyFilter.collect == nil
)
local legacySaved = assert(filter.normalize({
	specs = { "Warrior:All" },
	professions = { "Mining" },
	collect = "wear",
	recipe = { spell = 3100, skill = 250 },
}))
-- check: legacy_filter_shape_loads
check(
	"legacy_filter_shape_loads: usable-now marker tolerated, classes intact",
	legacySaved.specs[1] == "Warrior:All" and legacySaved.professions[1] == "Mining" and legacySaved.skill == nil
)
check(
	"legacy_filter_shape_loads: stored spell tolerated",
	legacySaved.recipe.spell == 3100 and legacySaved.recipe.skill == 250
)

S.realPrint("test_filter ok")
