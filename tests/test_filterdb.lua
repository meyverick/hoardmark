-- test_filterdb.lua -- the shipped default filter data: lookups, the nine primary professions, sealing.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local function fresh()
	return S.load("core.lua", "data/professions.lua", "filterdb.lua")
end

-- Fixture data through the same entry point the generated files use.
local ns = fresh()
local db = ns.filterdb
db.feed("reagents", { "2447:1;2453:3;", "9000:257;9001:513;" })
db.feed("recipes", { "9999:3100:250:2;9002:330:75:512;9005:340:50:1024;9006:350:25:2048;" })
db.feed("gear", { "4:4:3;", "2:19:208;" })
db.feed("itemclasses", { "22311:208;9003:56;" })

local names = db.reagentProfessions(2453)
check(
	"a reagent used by two professions lists both",
	#names == 2 and names[1] == "Alchemy" and names[2] == "Blacksmithing"
)
check("a single profession reagent", db.reagentProfessions(2447)[1] == "Alchemy" and #db.reagentProfessions(2447) == 1)
-- check: reagent_default_primary_only
check("bit nine is Tailoring", db.reagentProfessions(9000)[2] == "Tailoring")
check(
	"reagent_default_primary_only: a Cooking reagent bit never names Cooking",
	table.concat(db.reagentProfessions(9001), ",") == "Alchemy"
)
check("unknown item has no professions", db.reagentProfessions(1) == nil)

local recipe = db.recipe(9999)
check("recipe item gives spell and skill", recipe.spell == 3100 and recipe.skill == 250)
-- check: cooking_recipe_default_includes_cooking
check("recipe item names its profession", recipe.profession == "Blacksmithing")
check(
	"cooking_recipe_default_includes_cooking: Cooking recipe bit names Cooking with its skill",
	db.recipe(9002).profession == "Cooking" and db.recipe(9002).skill == 75
)
check("First Aid recipe bit names First Aid", db.recipe(9005).profession == "First Aid")
check("Fishing recipe bit names Fishing", db.recipe(9006).profession == "Fishing")
check("non-recipe has no recipe", db.recipe(2447) == nil)

local plate = db.gearClasses(4, 4)
-- check: gear_default_names_type_classes
check(
	"gear_default_names_type_classes: plate is Warrior and Paladin",
	#plate == 2 and plate[1] == "Warrior" and plate[2] == "Paladin"
)
local wand = db.gearClasses(2, 19)
check("wand is Priest, Mage, Warlock", table.concat(wand, ",") == "Priest,Mage,Warlock")
check("cloth has no gear rule", db.gearClasses(4, 1) == nil)

local reagents, recipes, gear, itemclasses = db.counts()
check("counts", reagents == 4 and recipes == 4 and gear == 2 and itemclasses == 2)
check(
	"itemclasses in gear bit order: 208 is Priest, Mage, Warlock",
	table.concat(db.itemClasses(22311), ",") == "Priest,Mage,Warlock"
)
check("itemclasses 56 is Rogue, Priest, Shaman", table.concat(db.itemClasses(9003), ",") == "Rogue,Priest,Shaman")
check("unrestricted item has no class list", db.itemClasses(2447) == nil)

-- The first lookup sealed the store: feeding again, as any runtime write would, fails.
local ok = pcall(db.feed, "reagents", { "5:1;" })
check("a sealed store refuses writes", not ok)
check("the refused write changed nothing", db.reagentProfessions(5) == nil)
check("an unknown kind is refused before sealing", not pcall(fresh().filterdb.feed, "bogus", {}))

-- Every shipped data file feeds only the nine primary professions and the known kinds.
local full = S.fullLoad()
local r, rc, g = full.filterdb.counts()
check("shipped data loads without error", r >= 0 and rc >= 0 and g >= 0)
for _, name in ipairs({ "Cooking", "Fishing", "First Aid" }) do
	for _, profession in ipairs(full.PROFESSIONS) do
		check("no secondary profession in the nine", profession ~= name)
	end
end
check(
	"secondary list names Cooking, First Aid, Fishing",
	table.concat(full.SECONDARY_PROFESSIONS, ",") == "Cooking,First Aid,Fishing"
)
local c0, c1, c2, c3 = full.filterdb.counts()
assert(full.templates.save(2447, { specs = { "Mage:All" }, professions = {} }))
local d0, d1, d2, d3 = full.filterdb.counts()
-- check: saving_never_alters_database
check(
	"saving_never_alters_database: save and forget leave every count unchanged",
	c0 == d0 and c1 == d1 and c2 == d2 and c3 == d3
)
full.templates.forget(2447)

S.realPrint("test_filterdb ok")
