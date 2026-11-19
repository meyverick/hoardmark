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
db.feed("reagents", { "2447:1;2453:3;", "9000:257;" })
db.feed("recipes", { "9999:3100:250:2;" })
db.feed("gear", { "4:4:3;", "2:19:208;" })

local names = db.reagentProfessions(2453)
check(
	"a reagent used by two professions lists both",
	#names == 2 and names[1] == "Alchemy" and names[2] == "Blacksmithing"
)
check("a single profession reagent", db.reagentProfessions(2447)[1] == "Alchemy" and #db.reagentProfessions(2447) == 1)
check("bit nine is Tailoring", db.reagentProfessions(9000)[2] == "Tailoring")
check("unknown item has no professions", db.reagentProfessions(1) == nil)

local recipe = db.recipe(9999)
check("recipe item gives spell and skill", recipe.spell == 3100 and recipe.skill == 250)
check("recipe item names its profession", recipe.profession == "Blacksmithing")
check("non-recipe has no recipe", db.recipe(2447) == nil)

local plate = db.gearClasses(4, 4)
check("plate is Warrior and Paladin", #plate == 2 and plate[1] == "Warrior" and plate[2] == "Paladin")
local wand = db.gearClasses(2, 19)
check("wand is Priest, Mage, Warlock", table.concat(wand, ",") == "Priest,Mage,Warlock")
check("cloth has no gear rule", db.gearClasses(4, 1) == nil)

local reagents, recipes, gear = db.counts()
check("counts", reagents == 3 and recipes == 1 and gear == 2)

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

S.realPrint("test_filterdb ok")
