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
check("specs sorted and unique", #full.specs == 2 and full.specs[1] == "Mage:All" and full.specs[2] == "Warrior:Arms")
check("professions sorted", full.professions[1] == "Blacksmithing" and full.professions[2] == "Mining")
check("recipe and collect kept", full.recipe.spell == 3100 and full.recipe.skill == 250 and full.collect == "mount")

-- Refusals name their reason.
local bad, why = filter.normalize({ professions = { "Cooking" } })
check("secondary profession refused", bad == nil and why:find("Cooking", 1, true) ~= nil)
check("first aid refused", filter.normalize({ professions = { "First Aid" } }) == nil)
bad, why = filter.normalize({ specs = { "Warrior" } })
check("spec tag without a colon refused", bad == nil and why:find("Class:Spec", 1, true) ~= nil)
bad, why = filter.normalize({ collect = "dragon" })
check("unknown collectible kind refused", bad == nil and why:find("mount, toy, heirloom, or wear", 1, true) ~= nil)
check("recipe without a profession refused", filter.normalize({ recipe = { spell = 1, skill = 1 } }) == nil)
check("recipe without a skill refused", filter.normalize({ professions = { "Mining" }, recipe = { spell = 1 } }) == nil)
check("a non-table is refused", filter.normalize("x") == nil)
check("an empty table is valid", filter.normalize({}) ~= nil)

-- Every class ticked collapses to no class rule; spec keys and a missing class do not.
local all = assert(filter.normalize({ specs = ALL }))
check("all nine classes normalize away", #all.specs == 0 and filter.isEmpty(all))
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

S.realPrint("test_filter ok")
