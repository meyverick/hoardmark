-- test_filter_defaults.lua -- default filters, overrides, collectible classification, read-only data.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local defaults, filter, templates, db = ns.filterDefaults, ns.filter, ns.templates, ns.filterdb

-- Fixture rows through the generated files' own entry point, on ids no shipped row uses.
db.feed("reagents", { "900001:1;900004:65;900020:513;" })
db.feed("recipes", { "900002:3100:250:2;900021:330:75:512;" })
db.feed("itemclasses", { "900030:208;900031:64;900032:3;" })

-- Nothing matches: an empty filter, which means usable by everyone.
check("an unknown item has an empty filter", filter.isEmpty(defaults.build(900099, { classId = 0, subclassId = 0 })))
check("no facts and no data is empty", filter.isEmpty(defaults.build(900099)))

-- Gear: plate names the classes that can wear it; cloth and jewelry name none, and no
-- generated default carries the legacy wear rule (usable-now is a tier rule now).
local plate = defaults.build(900099, { classId = 4, subclassId = 4 })
check("plate is Warrior and Paladin", table.concat(plate.specs, ",") == "Paladin:All,Warrior:All")
check(
	"cloth and a ring have no class rule and no collect rule",
	(function()
		local cloth = defaults.build(900099, { classId = 4, subclassId = 1 })
		local ring = defaults.build(900099, { classId = 4, subclassId = 0 })
		return #cloth.specs == 0 and cloth.collect == nil and #ring.specs == 0 and ring.collect == nil
	end)()
)
check("generated defaults never carry the wear rule", plate.collect == nil)
check(
	"a non-gear class ignores the gear table",
	filter.isEmpty(defaults.build(900099, { classId = 15, subclassId = 4 }))
)

-- Professions: a reagent names the primary professions that use it; a recipe adds its rule.
local reagent = defaults.build(900001, { classId = 7, subclassId = 0 })
check(
	"reagent names Alchemy",
	#reagent.professions == 1 and reagent.professions[1] == "Alchemy" and reagent.recipe == nil
)
local two = defaults.build(900004, { classId = 7, subclassId = 0 })
check("a two-profession reagent names both", table.concat(two.professions, ",") == "Alchemy,Mining")
local recipe = defaults.build(900002, { classId = 9, subclassId = 4 })
check(
	"recipe names its profession and rule",
	recipe.professions[1] == "Blacksmithing" and recipe.recipe.spell == 3100 and recipe.recipe.skill == 250
)
check("recipeFor reports the record", defaults.recipeFor(900002).skill == 250 and defaults.recipeFor(900001) == nil)
check(
	"reagent_default_primary_only: Cooking bit on a reagent names Alchemy only",
	table.concat(defaults.build(900020, { classId = 7 }).professions, ",") == "Alchemy"
)
local cookingRecipe = defaults.build(900021, { classId = 9 })
check(
	"cooking_recipe_default_includes_cooking: Cooking with its learn skill",
	cookingRecipe.professions[1] == "Cooking"
		and cookingRecipe.recipe.skill == 75
		and cookingRecipe.recipe.profession == "Cooking"
)

-- Collectibles: classified by the host client's own data, whatever the host owns.
_G.C_MountJournal = {
	GetMountFromItem = function(id)
		return id == 900010 and 77 or nil
	end,
}
_G.C_ToyBox = {
	GetToyInfo = function(id)
		if id == 900011 then
			return id, "Toy"
		end
	end,
}
_G.C_Heirloom = {
	GetHeirloomInfo = function(id)
		if id == 900012 then
			return "Heirloom"
		end
	end,
}
check("mount classified", defaults.build(900010).collect == "mount")
check("toy classified", defaults.build(900011).collect == "toy")
check("heirloom classified", defaults.build(900012).collect == "heirloom")
check("unclassified item has no collectible rule", defaults.build(900013).collect == nil)
_G.C_MountJournal.GetMountFromItem = function()
	error("the game refused")
end
check("an erroring probe is not a classification", defaults.build(900010).collect == nil)
_G.C_MountJournal, _G.C_ToyBox, _G.C_Heirloom = nil, nil, nil
check("absent APIs classify nothing", defaults.build(900010).collect == nil)

-- Item class restrictions: intersected with the type list, empty falls back to the item list.
local restrictedCloth = defaults.build(900030, { classId = 4, subclassId = 1 })
-- check: item_class_restriction_narrows_default
check(
	"item_class_restriction_narrows_default: cloth restricted to Priest, Mage, Warlock",
	table.concat(restrictedCloth.specs, ",") == "Mage:All,Priest:All,Warlock:All"
)
local emptyHit = defaults.build(900031, { classId = 4, subclassId = 4 })
-- check: empty_intersection_uses_item_classes
check(
	"empty_intersection_uses_item_classes: plate type vs Mage-only item keeps Mage",
	table.concat(emptyHit.specs, ",") == "Mage:All"
)
local narrowedPlate = defaults.build(900032, { classId = 4, subclassId = 4 })
check(
	"item_class_restriction_narrows_default: plate restricted to Warrior, Paladin",
	table.concat(narrowedPlate.specs, ",") == "Paladin:All,Warrior:All"
)
local function noSpecKeys(f)
	for _, key in ipairs(f.specs) do
		if not key:find(":All$") then
			return false
		end
	end
	return true
end
-- check: generated_default_lists_no_specs
check(
	"generated_default_lists_no_specs: every build holds Class:All or nothing",
	noSpecKeys(defaults.build(900099, { classId = 4, subclassId = 4 }))
		and noSpecKeys(restrictedCloth)
		and noSpecKeys(defaults.build(900002, { classId = 9, subclassId = 4 }))
		and noSpecKeys(cookingRecipe)
)

-- Curated layer sits between saved override and generated default, each used whole.
ns.CURATED_FILTERS[900040] = { specs = { "Warrior:Arms" }, professions = { "Mining" }, note = "curated note" }
local curatedHit, curatedSource = defaults.resolve(900040, { classId = 4, subclassId = 4 })
-- check: curated_wins_over_generated
check(
	"curated_wins_over_generated: curated entry used whole",
	curatedSource == "curated" and curatedHit.specs[1] == "Warrior:Arms" and curatedHit.professions[1] == "Mining"
)
assert(templates.save(900040, { specs = { "Mage:All" }, professions = {} }))
local savedHit, savedSource = defaults.resolve(900040, { classId = 4, subclassId = 4 })
-- check: saved_filter_wins_over_curated
check(
	"saved_filter_wins_over_curated: saved override used whole",
	savedSource == "override" and savedHit.specs[1] == "Mage:All" and #savedHit.professions == 0
)
templates.forget(900040)
local generatedHit, generatedSource = defaults.resolve(900099, { classId = 4, subclassId = 4 })
-- check: generated_applies_without_saved_or_curated
check(
	"generated_applies_without_saved_or_curated",
	generatedSource == "default" and generatedHit.specs[1] == "Paladin:All"
)
local firstStage = defaults.resolve(900040, { classId = 4, subclassId = 4 })
local secondStage = defaults.resolve(900040, { classId = 4, subclassId = 4 })
-- check: late_peer_same_staged_filter
check(
	"late_peer_same_staged_filter: resolving twice yields the same frozen filter",
	filter.equal(firstStage, secondStage) and firstStage.specs[1] == "Warrior:Arms"
)
ns.CURATED_FILTERS[900040] = nil

-- Overrides win whole and never touch the shipped data.
local r0, c0, g0 = db.counts()
local before = table.concat(defaults.build(900001).professions, ",")
assert(templates.save(900001, { specs = {}, professions = { "Mining" } }))
local resolved, source = defaults.resolve(900001, { classId = 7, subclassId = 0 })
check(
	"the override replaces the default whole",
	source == "override" and #resolved.professions == 1 and resolved.professions[1] == "Mining"
)
check("customized is reported", defaults.isCustomized(900001))
local _, again = defaults.resolve(900002, { classId = 9, subclassId = 4 })
check("an item without an override uses the default", again == "default")
templates.forget(900001)
resolved, source = defaults.resolve(900001, { classId = 7, subclassId = 0 })
check(
	"forget restores the default",
	source == "default" and resolved.professions[1] == "Alchemy" and not defaults.isCustomized(900001)
)
local r1, c1, g1 = db.counts()
check(
	"saving and forgetting left the shipped data unchanged",
	r0 == r1 and c0 == c1 and g0 == g1 and before == "Alchemy"
)

S.realPrint("test_filter_defaults ok")
