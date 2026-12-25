-- test_eligibility.lua -- Need/Greed filter, tier gating, owned-gear pending, host re-check over facts.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local elig, filter = ns.eligibility, ns.filter

local function f(fields)
	local out = filter.empty()
	for key, value in pairs(fields or {}) do
		out[key] = value
	end
	return out
end

-- Fixtures are library snapshots plus answers (task 3.1): same field names as
-- the old legacy tables, translated here. Default usable-now true: class/gear
-- Need requires it. Answers ride in snapshot.answers (tiers reads them there).
local function facts(fields)
	fields = fields or {}
	local snap = {
		class = fields.classToken == nil and "MAGE" or fields.classToken,
		level = fields.level,
		answers = {},
	}
	if fields.specName ~= nil or fields.secondSpec ~= nil then
		snap.spec = { active = fields.specName, second = fields.secondSpec }
	end
	local profs = fields.professions
	if profs == nil and fields.professions ~= false then
		profs = {}
	end
	if type(profs) == "table" then
		local list = {}
		for name, rank in pairs(profs) do
			list[#list + 1] = { name = name, rank = rank }
		end
		table.sort(list, function(a, b)
			return a.name < b.name
		end)
		snap.professions = list
	end
	local answers = snap.answers
	if type(fields.canUse) == "boolean" then
		answers.canuse = fields.canUse
	elseif type(fields.canUse) == "function" then
		answers.canuse = fields.canUse(777)
	elseif fields.canUse == nil then
		answers.canuse = true
	end
	if answers.canuse == nil and fields.canUse == nil then
		answers.canuse = true
	end
	if type(fields.knowsSpell) == "function" then
		answers.recipe = fields.knowsSpell()
	end
	if fields.knowsRecipe ~= nil then
		answers.recipe = fields.knowsRecipe
	end
	if type(fields.owns) == "function" then
		answers.mount = fields.owns("mount", 777)
		answers.toy = fields.owns("toy", 777)
		answers.heirloom = fields.owns("heirloom", 777)
	end
	if fields.ownsCollectible ~= nil then
		answers.mount = fields.ownsCollectible
		answers.toy = fields.ownsCollectible
		answers.heirloom = fields.ownsCollectible
	end
	if type(fields.requiredLevel) == "number" then
		answers.requiredLevel = fields.requiredLevel
	elseif type(fields.requiredLevel) == "function" then
		answers.requiredLevel = fields.requiredLevel(777)
	end
	if fields.answers then
		for key, value in pairs(fields.answers) do
			answers[key] = value
		end
	end
	return snap
end

-- Roll and Pass are always open; an empty filter opens Need and closes Greed with a pointer to Roll.
local tiers, reasons = elig.tiers(filter.empty(), facts())
check("unrestricted: Need, Roll, Pass open", tiers.N and tiers.R and tiers.X)
check("unrestricted: Greed closed and points to Roll", tiers.G == false and reasons.G:find("use Roll", 1, true) ~= nil)
tiers = elig.tiers(nil, facts())
check("a nil filter is unrestricted", tiers.N and not tiers.G)

-- No owned-gear level gates any tier any more (the requirement was removed).
local pending
tiers, reasons, _, pending = elig.tiers(filter.empty(), facts({ ownedUnknown = true }))
check(
	"owned level no longer gates Need: unrestricted usable Need stays open",
	tiers.N and not pending.N and tiers.R and tiers.X
)

-- Class rule: class key, spec key with a readable spec, spec key without one.
local warrior = f({ specs = { "Warrior:All" } })
tiers, reasons = elig.tiers(warrior, facts({ classToken = "MAGE" }))
-- check: class_key_passes
check("class_key_passes: another class loses Need and Greed", not tiers.N and not tiers.G and tiers.R and tiers.X)
check("the reason names the class", reasons.N:find("Needs Warrior", 1, true) ~= nil and reasons.G == reasons.N)
tiers = elig.tiers(warrior, facts({ classToken = "WARRIOR" }))
check("class_key_passes: Warrior passes Need and Greed", tiers.N and tiers.G)
local arms = f({ specs = { "Warrior:Arms" } })
tiers = elig.tiers(arms, facts({ classToken = "WARRIOR", specName = "Arms" }))
-- check: active_spec_passes_both
check("active_spec_passes_both: Arms Warrior passes Need and Greed", tiers.N and tiers.G)
check(
	"active_spec_passes_both: matching spec ignores case",
	elig.tiers(arms, facts({ classToken = "WARRIOR", specName = "arms" })).G
)
check(
	"active_spec_passes_both: Fury Warrior fails both",
	(function()
		local t = elig.tiers(arms, facts({ classToken = "WARRIOR", specName = "Fury", secondSpec = false }))
		return not t.N and not t.G
	end)()
)
check(
	"active_spec_passes_both: tied Arms/Fury matches either spec key",
	elig.tiers(arms, facts({ classToken = "WARRIOR", specName = "Arms/Fury" })).N
		and elig.tiers(f({ specs = { "Warrior:Fury" } }), facts({ classToken = "WARRIOR", specName = "Arms/Fury" })).N
)
check(
	"active_spec_passes_both: Feral and Feral Combat normalise",
	elig.tiers(f({ specs = { "Druid:Feral" } }), facts({ classToken = "DRUID", specName = "Feral Combat" })).N
		and elig.tiers(f({ specs = { "Druid:Feral Combat" } }), facts({ classToken = "DRUID", specName = "Feral" })).N
)
tiers, reasons = elig.tiers(arms, facts({ classToken = "WARRIOR", specName = "Fury", secondSpec = "Protection" }))
-- check: second_spec_opens_greed_only
check(
	"second_spec_opens_greed_only: Fury with Protection second fails Need naming Arms",
	not tiers.N and reasons.N:find("Warrior:Arms", 1, true) ~= nil
)
tiers = elig.tiers(
	f({ specs = { "Warrior:Protection" } }),
	facts({ classToken = "WARRIOR", specName = "Fury", secondSpec = "Protection" })
)
check("second_spec_opens_greed_only: second spec opens Greed only", not tiers.N and tiers.G)
tiers, _, _, pending = elig.tiers(arms, facts({ classToken = "WARRIOR", specName = false, secondSpec = false }))
-- check: no_spec_yet_passes_on_class_alone
check(
	"no_spec_yet_passes_on_class_alone: legacy known-none false passes both tiers, not pending",
	tiers.N and tiers.G and pending.N ~= true and pending.G ~= true
)
tiers, reasons = elig.tiers(arms, facts({ classToken = "WARRIOR" }), nil, true)
check(
	"unreadable_spec_pending: an unreadable spec does not pass and says so",
	not tiers.N and reasons.N == "Could not check your spec"
)
check("unanswered_at_draw_end: Roll and Pass stay open then", tiers.R and tiers.X)
check(
	"other_rules_rescue_unreadable_spec: another rule still counts when the spec is unreadable",
	elig.tiers(f({ specs = { "Warrior:Arms", "Warrior:All" } }), facts({ classToken = "WARRIOR" })).G
)
check(
	"class names normalise spaces",
	elig.tiers(f({ specs = { "Death Knight:All" } }), facts({ classToken = "DEATHKNIGHT" })).N
)
tiers, reasons = elig.tiers(warrior, facts({ classToken = false }), nil, true)
check("an unreadable class fails closed", not tiers.N and reasons.N == "Could not check your class")

-- Profession rule: held primary profession; nil professions is unanswerable; empty {} is definite fail.
local mining = f({ professions = { "Mining" } })
-- check: profession_holder_passes
check("profession_holder_passes: holder passes", elig.tiers(mining, facts({ professions = { Mining = 1 } })).G)
tiers, reasons = elig.tiers(mining, facts({ professions = { Skinning = 50 } }))
check("a non-holder fails with the profession named", not tiers.N and reasons.N == "Needs Mining")
tiers, reasons, _, pending = elig.tiers(mining, { class = "MAGE" })
check("nil professions is pending (unanswerable)", not tiers.N and pending.N and reasons.N == elig.CHECKING)

local recipe = f({ professions = { "Blacksmithing" }, recipe = { spell = 3100, skill = 250 } })
local known = false
local function smith(rank)
	return facts({
		professions = { Blacksmithing = rank },
		knowsSpell = function()
			return known
		end,
	})
end
tiers, reasons = elig.tiers(recipe, smith(100))
check("skill too low fails", not tiers.N and reasons.N == "Needs Blacksmithing skill 250")
known = true
tiers, reasons = elig.tiers(recipe, smith(300))
check("a known recipe fails", not tiers.N and reasons.N == "Already learned")
known = false
check("Greed on a learnable recipe passes", elig.tiers(recipe, smith(300)).G)
local function smithAt(rank, level, required)
	local out = smith(rank)
	out.level = level
	out.answers.requiredLevel = required
	return out
end
tiers = elig.tiers(recipe, smithAt(300, 40, 40))
check("Need passes with skill and level reached", tiers.N and tiers.G)
tiers, reasons = elig.tiers(recipe, smithAt(300, 39, 40))
check(
	"Need fails below the required level, Greed ignores it",
	not tiers.N and tiers.G and reasons.N == "Needs level 40"
)
tiers, reasons = elig.tiers(recipe, smithAt(100, 60, 40))
check(
	"Need fails below the skill, Greed ignores it",
	not tiers.N and tiers.G and reasons.N == "Needs Blacksmithing skill 250"
)
tiers, reasons = elig.tiers(recipe, smithAt(300, nil, 40), nil, true)
check("an unreadable level does not pass Need", not tiers.N and tiers.G and reasons.N == "Could not check your level")
known = true
tiers = elig.tiers(recipe, smithAt(300, 60, 40))
check("a known recipe closes both tiers", not tiers.N and not tiers.G)
tiers = elig.tiers(recipe, facts({ professions = { Mining = 300 }, level = 60 }))
check("a non-holder gets neither tier", not tiers.N and not tiers.G)
known = false
tiers, reasons = elig.tiers(recipe, facts({ professions = { Blacksmithing = 300 } }), nil, true)
check("no spell API fails and says so", not tiers.N and reasons.N == "Could not check your recipes")

-- Collectible rule.
local mount = f({ collect = "mount" })
local function owner(value)
	return facts({
		owns = function()
			return value
		end,
	})
end
-- check: owned_collectible_fails
check("an unowned collectible passes", elig.tiers(mount, owner(false)).G)
tiers, reasons = elig.tiers(mount, owner(true))
check("owned_collectible_fails: an owned collectible fails", not tiers.N and reasons.N == "Already collected")
tiers, reasons = elig.tiers(mount, owner(nil), nil, true)
check("an unanswerable collectible does not pass", not tiers.N and reasons.N == "Could not check your collection")

-- Gear with class keys: Need needs wear AND class/active-spec; Greed reads class/spec
-- (active or second spec) and ignores wear. Without class keys both tiers read wear.
local gear = f({ specs = { "Druid:All" }, collect = "wear" })
local function usable(value, class)
	return facts({
		classToken = class or "DRUID",
		canUse = function()
			return value
		end,
	})
end
tiers, reasons = elig.tiers(gear, usable(true))
check("need_wear_default_gear: a usable item opens Need and Greed", tiers.N and tiers.G)
tiers, reasons = elig.tiers(gear, usable(false))
-- check: greed_expected_wearer
check(
	"greed_expected_wearer: an item above the level closes Need but Greed follows the class",
	not tiers.N and tiers.G and reasons.N == "Cannot use this item yet"
)
tiers = elig.tiers(gear, usable(true, "MAGE"))
check("wear_and_spec_conjunction_on_need: another class fails Need alongside wear", not tiers.N and not tiers.G)
tiers = elig.tiers(f({ collect = "wear" }), usable(false))
check("greed_expected_wearer: wear-only filter reads wear on Greed too", not tiers.N and not tiers.G)
tiers = elig.tiers(f({ specs = { "Warrior:All", "Druid:All" }, collect = "wear" }), usable(false))
check("greed_expected_wearer: expected-wearer class opens Greed above level", not tiers.N and tiers.G)
tiers = elig.tiers(f({ specs = { "Warrior:All" }, collect = "wear" }), usable(false))
check("greed_expected_wearer: non-expected class closes Greed", not tiers.N and not tiers.G)
-- Plate narrowed to Warrior:Protection with wear: only active Protection passes Need;
-- Fury with Protection second passes Greed only; a Paladin fails both.
local plate = f({ specs = { "Warrior:Protection" }, collect = "wear" })
local function plateFacts(classToken, specName, secondSpec, canUseItem)
	return facts({
		classToken = classToken,
		specName = specName,
		secondSpec = secondSpec,
		canUse = function()
			return canUseItem
		end,
	})
end
check(
	"wear_and_spec_conjunction_on_need: Protection Warrior passes Need",
	elig.tiers(plate, plateFacts("WARRIOR", "Protection", false, true)).N
)
tiers = elig.tiers(plate, plateFacts("WARRIOR", "Fury", "Protection", true))
check("wear_and_spec_conjunction_on_need: Fury with Protection second passes Greed only", not tiers.N and tiers.G)
tiers = elig.tiers(plate, plateFacts("PALADIN", "Protection", false, true))
check("wear_and_spec_conjunction_on_need: Paladin fails both", not tiers.N and not tiers.G)
tiers = elig.tiers(plate, plateFacts("WARRIOR", "Protection", false, false))
check("wear_and_spec_conjunction_on_need: Protection spec without wear fails Need", not tiers.N and tiers.G)
tiers = elig.tiers(
	f({ specs = { "Warrior:Protection" }, professions = { "Mining" }, collect = "wear" }),
	facts({
		classToken = "WARRIOR",
		specName = "Fury",
		secondSpec = false,
		professions = { Mining = 200 },
		canUse = function()
			return true
		end,
	})
)
check("wear_and_spec_conjunction_on_need: another rule still rescues Need", tiers.N)
tiers, reasons, _, pending = elig.tiers(gear, usable(nil))
check(
	"wear_check_unanswerable: an unanswered wear check is pending",
	not tiers.N and pending.N and reasons.N == elig.CHECKING
)
tiers, reasons, _, pending = elig.tiers(gear, usable(nil), nil, true)
check(
	"unanswered_at_draw_end: a pending tier at the end says it could not be checked",
	pending.N and reasons.N == "Could not check whether you can use this"
)
check("Roll and Pass stay open while pending", tiers.R and tiers.X)

-- Any rule passes.
local mixed = f({ specs = { "Warrior:All" }, professions = { "Mining" } })
check("the profession rule rescues a failed class rule", elig.tiers(mixed, facts({ professions = { Mining = 1 } })).N)
tiers, reasons = elig.tiers(mixed, facts())
check("both failing lists both reasons", not tiers.N and reasons.N == "Needs Warrior; Needs Mining")

-- Host re-check (Design D5): verifies reported facts, verifies roster class & level, accepts unknowns as unverified.
S.setGroup({ "Warrior", "Mage" }, {})
S.classes = { party1 = "WARRIOR", party2 = "MAGE" }
local levels = { player = 60, party1 = 60, party2 = 55 }
UnitLevel = function(unit)
	return levels[unit]
end

check(
	"Roll and Pass always allowed",
	elig.hostAllows(warrior, "Mage-Realm", "R") and elig.hostAllows(warrior, "Mage-Realm", "X")
)
-- check: untagged_drops_greed
check(
	"untagged_drops_greed: unrestricted Need allowed, Greed dropped",
	elig.hostAllows(filter.empty(), "Mage-Realm", "N", facts({ classToken = "MAGE", level = 55 }))
		and not elig.hostAllows(filter.empty(), "Mage-Realm", "G", facts({ classToken = "MAGE", level = 55 }))
)
check(
	"unknown tier dropped",
	not elig.hostAllows(warrior, "Warrior-Realm", "S") and not elig.hostAllows(warrior, "Warrior-Realm", "P")
)

-- Class-only filter checks roster class.
local ok, why, unv =
	elig.hostAllows(warrior, "Warrior-Realm", "N", facts({ classToken = "WARRIOR", level = 60, canUse = true }))
-- check: class_only_checks_roster
check("class_only_checks_roster: tagged class allowed and verified", ok and not unv)
ok, why = elig.hostAllows(warrior, "Mage-Realm", "N", facts({ classToken = "MAGE", level = 55, canUse = true }))
check("class_only_checks_roster: other class dropped with reason", not ok and why:find("Needs Warrior", 1, true) ~= nil)
ok, why = elig.hostAllows(
	arms,
	"Warrior-Realm",
	"G",
	facts({ classToken = "WARRIOR", level = 60, specName = "Fury", secondSpec = "Arms" })
)
check("second_spec_opens_greed_only: host accepts Greed on second spec", ok)
ok, why = elig.hostAllows(
	arms,
	"Warrior-Realm",
	"N",
	facts({ classToken = "WARRIOR", level = 60, specName = "Fury", secondSpec = "Arms", canUse = true })
)
check("second_spec_opens_greed_only: host rejects Need on second spec only", not ok)

-- Reported profession facts are re-checked: definite lack rejects naming the failed test.
ok, why = elig.hostAllows(mining, "Mage-Realm", "N", facts({ classToken = "MAGE", level = 55, professions = {} }))
check("missing profession rejected with failed test named", not ok and why == "Needs Mining")
ok, why, unv = elig.hostAllows(
	mining,
	"Mage-Realm",
	"N",
	facts({ classToken = "MAGE", level = 55, professions = { Mining = 300 } })
)
check("held profession accepted and verified", ok and not unv)

-- Unknown fact holds the declaration (task 4.2): not open, not rejected.
ok, why, unv =
	elig.hostAllows(mining, "Mage-Realm", "N", facts({ classToken = "MAGE", level = 55, professions = false }))
check("unknown professions hold the declaration", not ok and why == "hold")
ok, why, unv = elig.hostAllows(
	gear,
	"Mage-Realm",
	"N",
	facts({
		classToken = "MAGE",
		level = 55,
		canUse = function()
			return nil
		end,
	})
)
check(
	"wear_and_spec_conjunction_on_need: wrong-class Mage rejected despite unknown canUse",
	not ok and why:find("Druid", 1, true) ~= nil
)
ok, why, unv = elig.hostAllows(
	f({ specs = { "Warrior:All" }, collect = "wear" }),
	"Warrior-Realm",
	"N",
	facts({
		classToken = "WARRIOR",
		level = 60,
		canUse = function()
			return nil
		end,
	})
)
check("unknown canUse holds the declaration", not ok and why == "hold")
ok, why = elig.hostAllows(gear, "Mage-Realm", "N", facts({ classToken = "MAGE", level = 55, canUse = false }))
check("definite canUse=false rejected", not ok and why:find("Druid", 1, true) ~= nil)
ok, why = elig.hostAllows(gear, "Mage-Realm", "G", facts({ classToken = "MAGE", level = 55, canUse = true }))
check("wear filter class-checks Greed", not ok)

-- Roster contradiction (class or level) drops immediately.
ok, why = elig.hostAllows(warrior, "Mage-Realm", "N", facts({ classToken = "WARRIOR", level = 55 }))
-- check: roster_contradiction_dropped
check(
	"roster_contradiction_dropped: reported class contradicting roster dropped",
	not ok and why:find("contradicts roster", 1, true) ~= nil
)
ok, why = elig.hostAllows(filter.empty(), "Mage-Realm", "N", facts({ classToken = "MAGE", level = 60 }))
check(
	"roster_contradiction_dropped: reported level contradicting roster dropped",
	not ok and why:find("contradicts roster", 1, true) ~= nil
)

-- Roster readings fill a missing snapshot class/level; requiredLevel is the
-- item's own property, read locally for any voter when the draw lacks it.
-- check: roster_fills_missing_snapshot_facts
ok, why = elig.hostAllows(warrior, "Warrior-Realm", "N", { level = 60, professions = {}, answers = { canuse = true } })
check(
	"roster_fills_missing_snapshot_facts: missing snapshot class filled from roster accepts",
	ok == true,
	tostring(why)
)
local recipeHostFilter = f({ professions = { "Blacksmithing" }, recipe = { skill = 250 } })
ok, why = elig.hostAllows(recipeHostFilter, "Warrior-Realm", "N", {
	class = "WARRIOR",
	professions = { { name = "Blacksmithing", rank = 300 } },
	spec = { active = "Arms", second = false },
}, { recipe = false, requiredLevel = 40 })
check(
	"roster_fills_missing_snapshot_facts: missing snapshot level filled from roster accepts",
	ok == true,
	tostring(why)
)
-- check: required_level_read_locally_for_any_voter
check(
	"required_level_read_locally_for_any_voter: draw without requiredLevel answered from the item for a peer",
	ns.facts.answersFor("Bob-Realm", { itemId = 777 }).requiredLevel == 60
)

-- Unreadable or sealed roster class on a class-only filter holds (fails closed).
ok, why = elig.hostAllows(warrior, "Nobody-Realm", "N", facts({ classToken = "WARRIOR" }))
check("unknown voter holds on class-only filter", not ok and why == "hold")
local realUnitClass = UnitClass
local sealed = S.sealed()
UnitClass = function()
	return sealed, sealed
end
ok, why = elig.hostAllows(warrior, "Warrior-Realm", "N", facts({ classToken = "WARRIOR" }))
check("sealed roster class holds and fails closed", not ok and why == "hold")
UnitClass = realUnitClass
UnitLevel = nil

-- Snapshot evaluator (design D1/D4): LibCharacterFacts:Get shape plus item answers.
-- Answer polarity follows the library contract: canuse true=usable now, recipe
-- true=already learned, mount/toy/heirloom true=already collected. nil unanswered.
local function snap(class, level, active, second, profs)
	return {
		class = class,
		level = level,
		spec = (active == nil and second == nil) and nil or { active = active, second = second },
		professions = profs or {},
	}
end
local function ev(filterTable, snapshot, answers)
	return elig.evaluateFacts(filterTable, snapshot, answers or {})
end
local function st(result, tier)
	return result[tier].state
end

local warriorAll = f({ specs = { "Warrior:All" } })
local r = ev(warriorAll, snap("WARRIOR", 60, "Arms", false), { canuse = true })
check("class_key_passes: snapshot Warrior passes Need and Greed", st(r, "need") == "open" and st(r, "greed") == "open")
r = ev(warriorAll, snap("MAGE", 60, "Fire", false), { canuse = true })
check(
	"class_key_passes: snapshot Mage fails both naming Warrior",
	st(r, "need") == "closed" and st(r, "greed") == "closed" and r.need.reason:find("Warrior", 1, true) ~= nil
)
local wt = elig.tiers(warriorAll, {
	class = "MAGE",
	level = 60,
	spec = { active = "Fire", second = false },
	professions = {},
	answers = { canuse = true },
})
-- check: wrong_class_need_and_greed_closed
check("wrong_class_need_and_greed_closed: snapshot tiers N/G closed, R/X open", not wt.N and not wt.G and wt.R and wt.X)
local wt2 = elig.tiers(warriorAll, {
	class = "WARRIOR",
	level = 60,
	spec = { active = "Arms", second = false },
	professions = {},
	answers = { canuse = true },
})
-- check: matching_class_all_tiers_open
check("matching_class_all_tiers_open: snapshot Warrior all tiers open", wt2.N and wt2.G and wt2.R and wt2.X)
r = ev(arms, snap("WARRIOR", 60, "Arms", false), { canuse = true })
check("active_spec_passes_both: Arms active opens both", st(r, "need") == "open" and st(r, "greed") == "open")
r = ev(arms, snap("WARRIOR", 60, "Fury", false), { canuse = true })
check(
	"active_spec_passes_both: Fury with known single spec fails both",
	st(r, "need") == "closed" and st(r, "greed") == "closed"
)
r = ev(f({ specs = { "Warrior:Protection" } }), snap("WARRIOR", 60, "Fury", "Protection"), { canuse = true })
check(
	"second_spec_opens_greed_only: second spec Greed only, Need names Protection",
	st(r, "need") == "closed" and r.need.reason:find("Protection", 1, true) ~= nil and st(r, "greed") == "open"
)
r = ev(mining, snap("MAGE", 60, "Fire", false, { { name = "Mining", rank = 5 } }), {})
check("profession_holder_passes: holder opens both", st(r, "need") == "open" and st(r, "greed") == "open")
r = ev(mining, snap("MAGE", 60, "Fire", false, {}), {})
check("profession_holder_passes: non-holder fails both", st(r, "need") == "closed" and st(r, "greed") == "closed")
r = ev(mount, snap("MAGE", 60, "Fire", false), { mount = true, canuse = true })
check(
	"owned_collectible_fails: owned mount closes both",
	st(r, "need") == "closed" and st(r, "greed") == "closed" and r.need.reason == "Already collected"
)
r = ev(mount, snap("MAGE", 60, "Fire", false), { mount = false, canuse = true })
check("owned_collectible_fails: unowned mount opens both", st(r, "need") == "open" and st(r, "greed") == "open")
r = ev(f({ specs = { "Mage:Fire" } }), snap("MAGE", 9, false, false), { canuse = true })
check(
	"no_spec_yet_passes_on_class_alone: known no-spec opens both on Mage:Fire",
	st(r, "need") == "open" and st(r, "greed") == "open"
)
r = ev(f({ specs = { "Mage:Fire" } }), snap("MAGE", 9, nil, nil), { canuse = true })
-- check: unreadable_spec_is_not_no_spec
check(
	"unreadable_spec_is_not_no_spec: unreadable spec stays checking",
	st(r, "need") == "checking" and st(r, "greed") == "checking"
)
r = ev(f({ specs = { "Mage:Fire" } }), { class = "MAGE", level = 9, professions = {} }, { canuse = true })
-- check: known_none_vs_unreadable_spec
-- check: member_specs_consumed_from_facts
check("known_none_vs_unreadable_spec: absent spec table is unreadable, not no-spec", st(r, "need") == "checking")
r = ev(arms, snap("WARRIOR", 60, "Arms", "Protection"), { canuse = true })
check("member_specs_consumed_from_facts: active Arms from snapshot opens Need", st(r, "need") == "open")
local druidGear = f({ specs = { "Druid:All" } })
local druid = snap("DRUID", 43, "Feral Combat", false)
-- check: need_usable_now_default_gear
check(
	"need_usable_now_default_gear: usable leather opens Need",
	st(ev(druidGear, druid, { canuse = true }), "need") == "open"
)
check(
	"need_usable_now_default_gear: unusable mail closes Need",
	st(ev(druidGear, druid, { canuse = false }), "need") == "closed"
)
check(
	"need_usable_now_default_gear: level 60 leather closes Need at 43",
	st(ev(druidGear, druid, { canuse = false, requiredLevel = 60 }), "need") == "closed"
)
check(
	"greed_expected_wearer: Druid Greed open above level, Need closed",
	st(ev(druidGear, druid, { canuse = false, requiredLevel = 60 }), "greed") == "open"
		and st(ev(druidGear, druid, { canuse = false, requiredLevel = 60 }), "need") == "closed"
)
local plateFilter = f({ specs = { "Warrior:All", "Paladin:All" } })
check(
	"greed_expected_wearer: mail Greed closed for a Druid",
	st(ev(plateFilter, druid, { canuse = false }), "greed") == "closed"
)
r = ev(druidGear, druid, {})
-- check: usable_now_unavailable_stays_pending
check(
	"usable_now_unavailable_stays_pending: Need checking, Greed unaffected",
	st(r, "need") == "checking" and st(r, "greed") == "open"
)
local protPlate = f({ specs = { "Warrior:Protection" } })
-- check: usable_now_and_spec_conjunction_on_need
check(
	"usable_now_and_spec_conjunction_on_need: Protection usable passes Need",
	st(ev(protPlate, snap("WARRIOR", 60, "Protection", false), { canuse = true }), "need") == "open"
)
r = ev(protPlate, snap("WARRIOR", 60, "Fury", "Protection"), { canuse = true })
check(
	"usable_now_and_spec_conjunction_on_need: Fury second Protection Greed only",
	st(r, "need") == "closed" and st(r, "greed") == "open"
)
r = ev(protPlate, snap("PALADIN", 60, "Protection", false), { canuse = true })
check(
	"usable_now_and_spec_conjunction_on_need: Paladin fails both",
	st(r, "need") == "closed" and st(r, "greed") == "closed"
)
r = ev(protPlate, snap("WARRIOR", 60, "Protection", false), { canuse = false })
check(
	"usable_now_and_spec_conjunction_on_need: Protection without wear fails Need, Greed open",
	st(r, "need") == "closed" and st(r, "greed") == "open"
)
r = ev(mount, snap("WARRIOR", 30, "Arms", false), { mount = false, canuse = false, requiredLevel = 40 })
-- check: greed_never_needs_usable_now
check(
	"greed_never_needs_usable_now: level 30 mount Need names level 40, Greed open",
	st(r, "need") == "closed" and r.need.reason:find("40", 1, true) ~= nil and st(r, "greed") == "open"
)
local tokenFilter = f({ specs = { "Priest:All", "Mage:All", "Warlock:All" } })
r = ev(tokenFilter, snap("MAGE", 60, "Fire", false), { canuse = false })
-- check: class_token_need_requires_usable_now
check(
	"class_token_need_requires_usable_now: listed Mage unusable closes Need only, Greed follows class",
	st(r, "need") == "closed" and st(r, "greed") == "open"
)
r = ev(f({ specs = { "Warrior:All", "Paladin:All" } }), snap("MAGE", 60, "Fire", false), { canuse = false })
check(
	"class_token_need_requires_usable_now: token restricted to other classes closes both",
	st(r, "need") == "closed" and st(r, "greed") == "closed"
)
check(
	"class_token_need_requires_usable_now: usable token opens Need for listed Mage",
	st(ev(tokenFilter, snap("MAGE", 60, "Fire", false), { canuse = true }), "need") == "open"
)
local wornStronger = snap("DRUID", 60, "Restoration", false)
wornStronger.gear = { { slot = 5, ilvl = 999 } }
-- check: weaker_item_still_needs
check(
	"weaker_item_still_needs: worn stronger gear never closes Need",
	st(ev(druidGear, wornStronger, { canuse = true }), "need") == "open"
)
r = ev(tokenFilter, snap("DRUID", 60, "Balance", false), { canuse = true })
-- check: item_class_restriction_gates_both_tiers
check(
	"item_class_restriction_gates_both_tiers: Druid closed on PMC cloth",
	st(r, "need") == "closed" and st(r, "greed") == "closed"
)
check(
	"item_class_restriction_gates_both_tiers: Mage open on PMC cloth",
	st(ev(tokenFilter, snap("MAGE", 60, "Frost", false), { canuse = true }), "need") == "open"
		and st(ev(tokenFilter, snap("MAGE", 60, "Frost", false), { canuse = true }), "greed") == "open"
)
local recipeFilter = f({ professions = { "Blacksmithing" }, recipe = { spell = 3100, skill = 250 } })
local function smithSnap(rank, level)
	return snap("WARRIOR", level, "Arms", false, { { name = "Blacksmithing", rank = rank } })
end
r = ev(recipeFilter, smithSnap(100, 60), { recipe = false, requiredLevel = 40 })
-- check: recipe_skill_too_low
check(
	"recipe_skill_too_low: Need names skill 250, Greed open",
	st(r, "need") == "closed" and r.need.reason:find("skill 250", 1, true) ~= nil and st(r, "greed") == "open"
)
r = ev(recipeFilter, smithSnap(300, 39), { recipe = false, requiredLevel = 40 })
-- check: recipe_level_too_low
check(
	"recipe_level_too_low: Need reads Needs level 40, Greed open",
	st(r, "need") == "closed" and r.need.reason == "Needs level 40" and st(r, "greed") == "open"
)
r = ev(recipeFilter, smithSnap(300, nil), { recipe = false, requiredLevel = 40 })
-- check: recipe_level_unreadable
check(
	"recipe_level_unreadable: Need checking naming the level, Greed open",
	st(r, "need") == "checking" and r.need.reason:find("level", 1, true) ~= nil and st(r, "greed") == "open"
)
r = ev(recipeFilter, smithSnap(300, 60), { recipe = true, requiredLevel = 40 })
-- check: recipe_already_known_closes_both
check(
	"recipe_already_known_closes_both: Already learned both tiers",
	st(r, "need") == "closed" and st(r, "greed") == "closed" and r.need.reason == "Already learned"
)
r = ev(recipeFilter, smithSnap(300, 60), { recipe = false, requiredLevel = 40 })
-- check: learnable_recipe_passes
check(
	"learnable_recipe_passes: skilled, levelled, unlearned opens both",
	st(r, "need") == "open" and st(r, "greed") == "open"
)
r = ev(recipeFilter, smithSnap(300, 60), { requiredLevel = 40 })
check("recipe knowledge unanswered stays checking", st(r, "need") == "checking" and st(r, "greed") == "checking")
local cookingFilter =
	assert(filter.normalize({ professions = { "Cooking" }, recipe = { skill = 75, profession = "Cooking" } }))
r = ev(
	cookingFilter,
	snap("MAGE", 60, "Fire", false, { { name = "Cooking", rank = 100 } }),
	{ recipe = false, requiredLevel = 10 }
)
-- check: cooking_recipe_same_conditions
check(
	"cooking_recipe_same_conditions: cook passes under profession conditions",
	st(r, "need") == "open" and st(r, "greed") == "open"
)
r = ev(cookingFilter, snap("MAGE", 60, "Fire", false, {}), { recipe = false, requiredLevel = 10 })
check("cooking_recipe_same_conditions: non-cook fails both", st(r, "need") == "closed" and st(r, "greed") == "closed")
r = ev(
	cookingFilter,
	snap("MAGE", 60, "Fire", false, { { name = "Cooking", rank = 10 } }),
	{ recipe = false, requiredLevel = 10 }
)
check(
	"cooking_recipe_same_conditions: low-skill cook Greed only",
	st(r, "need") == "closed" and st(r, "greed") == "open"
)
r = ev(filter.empty(), snap("MAGE", 60, "Fire", false), { canuse = true })
-- check: unrestricted_offers_need_roll_not_greed
check(
	"unrestricted_offers_need_roll_not_greed: Need open, Greed closed pointing to Roll",
	st(r, "need") == "open" and st(r, "greed") == "closed" and r.greed.reason:find("Roll", 1, true) ~= nil
)
r = ev(filter.empty(), snap("MAGE", 60, "Fire", false), { canuse = false })
-- check: unrestricted_unusable_closes_need
check(
	"unrestricted_unusable_closes_need: Need closed naming usable-now",
	st(r, "need") == "closed" and r.need.reason:find("use", 1, true) ~= nil
)
local ut, ur = elig.tiers(filter.empty(), {
	class = "MAGE",
	level = 60,
	spec = { active = "Fire", second = false },
	professions = {},
	answers = { canuse = true },
})
-- check: unrestricted_draw_offers_need_roll_not_greed
check(
	"unrestricted_draw_offers_need_roll_not_greed: tiers N/R/X open, G points to Roll",
	ut.N and ut.R and ut.X and not ut.G and ur.G:find("Roll", 1, true) ~= nil
)
check(
	"no owned level gates Need: snapshot tiers ignore any owned reading",
	elig.tiers(
		filter.empty(),
		{ class = "MAGE", level = 60, professions = {}, answers = { canuse = true }, ownedUnknown = true }
	).N == true
)

-- Local re-read duty (moved from filter_retry into eligibility): unanswered local
-- checks keep resolving on item/skill/talent events and the capped interval, card
-- hidden or not, and stop on answer, declaration, or draw end. Reads go through
-- the library double (task 3.1): own facts via S.setFacts, item answers via
-- S.setFactAnswer; Asks resolve synchronously from held answers.
-- Save every global this block overrides; restored before the final print so the
-- shared-interpreter gate (coverage.lua) sees the same world the next file expects.
local savedRequestLoad = C_Item.RequestLoadItemDataByID
S.setGroup({ "Host" })
S.lootMethod = { 2, 1, nil }
local function seedOwn(snap)
	S.setFacts("Me", snap)
	S.facts["Me-Realm"] = S.facts["Me"]
end
local function seedAnswer(kind, itemId, answer)
	S.setFactAnswer("Me", kind, itemId, answer)
	S.factAnswers["Me-Realm"] = S.factAnswers["Me"]
end
seedOwn({
	class = "WARRIOR",
	level = 60,
	spec = { active = "Arms", second = false },
	professions = {},
})
local recheckRequested = {}
C_Item.RequestLoadItemDataByID = function(id)
	recheckRequested[#recheckRequested + 1] = id
end
local recheckRepaints = 0
elig.onRecheckChange = function()
	recheckRepaints = recheckRepaints + 1
end
local drawLink = "|cffffffff|Hitem:777::::::::60:::::|h[Helm]|h|r"
local wearDraw = {
	id = "9:1",
	phase = "open",
	host = false,
	itemId = 777,
	link = drawLink,
	filter = { specs = {}, professions = {}, collect = "wear" },
	tally = {},
}
ns.draw.current = wearDraw
S.items[777] = { equipLoc = "INVTYPE_HEAD", ilvl = 60, req = 55 }
elig.recheckBegin(wearDraw)
elig.recheckBegin(wearDraw)
-- check: item_arrival_resolves_tier_without_action
check(
	"item_arrival_resolves_tier_without_action: item requested once, tier pending while uncached",
	#recheckRequested == 1 and recheckRequested[1] == 777 and elig.recheckPending(wearDraw)
)
seedAnswer("canuse", 777, true)
elig.recheckOnItemInfo(777)
check(
	"item_arrival_resolves_tier_without_action: item event resolves the tier with no player action",
	recheckRepaints == 1 and not elig.recheckPending(wearDraw)
)
elig.recheckOnItemInfo(999)
check("item_arrival_resolves_tier_without_action: unrelated item changes nothing", recheckRepaints == 1)
local slowDraw =
	{ id = "9:3", phase = "open", host = false, itemId = 778, link = drawLink, filter = wearDraw.filter, tally = {} }
ns.draw.current = slowDraw
elig.recheckBegin(slowDraw)
-- check: pending_read_resolves_without_action
check("pending_read_resolves_without_action: no re-read before the first interval", elig.recheckStep(0.1) == false)
seedAnswer("canuse", 778, true)
local repaintsBeforeStep = recheckRepaints
check(
	"pending_read_resolves_without_action: the interval re-read opens the tier",
	elig.recheckStep(0.2) == true and recheckRepaints == repaintsBeforeStep + 1 and not elig.recheckPending(slowDraw)
)
-- check: local_checks_stop_on_answer_or_draw_end
check(
	"local_checks_stop_on_answer_or_draw_end: answered checks are not re-read",
	elig.recheckStep(5) == false and recheckRepaints == repaintsBeforeStep + 1
)
slowDraw.phase = "locked"
check(
	"local_checks_stop_on_answer_or_draw_end: a locked draw is not pending",
	not elig.recheckPending(slowDraw) and elig.recheckStep(5) == false
)
slowDraw.phase = "open"
slowDraw.myTier = "R"
check("local_checks_stop_on_answer_or_draw_end: a declared player is not pending", not elig.recheckPending(slowDraw))
slowDraw.myTier = nil
seedOwn({ class = "WARRIOR", level = 60, professions = nil })
local requestedBefore = #recheckRequested
local hiddenDraw = ns.draw.open({
	id = "9:6",
	epoch = 9,
	phase = "open",
	host = false,
	itemId = 777,
	link = drawLink,
	filter = { specs = { "Warrior:Arms" }, professions = { "Mining" }, collect = "wear" },
})
-- check: hidden_card_skill_event_resolves_locally
check(
	"hidden_card_skill_event_resolves_locally: re-read begins at draw open without the card",
	#recheckRequested == requestedBefore + 1 and ns.cardView.frame == nil
)
check(
	"hidden_card_skill_event_resolves_locally: unready spec read is pending",
	elig.recheckPending(hiddenDraw) and elig.recheckCoreUnknown(hiddenDraw) == true
)
S.fire("SKILL_LINES_CHANGED")
check(
	"hidden_card_skill_event_resolves_locally: skill event while still unready stays pending",
	elig.recheckPending(hiddenDraw)
)
seedOwn({
	class = "WARRIOR",
	level = 60,
	spec = { active = "Arms", second = false },
	professions = { { name = "Mining", rank = 200 } },
})
seedAnswer("canuse", 777, true)
local repaintsBeforeHidden = recheckRepaints
S.fire("PLAYER_TALENT_UPDATE")
check(
	"hidden_card_skill_event_resolves_locally: talent event resolves tiers without the card",
	not elig.recheckPending(hiddenDraw)
		and recheckRepaints == repaintsBeforeHidden + 1
		and ns.votecard.tierState(hiddenDraw).N.enabled == true
)
C_Item.RequestLoadItemDataByID = savedRequestLoad
S.resetFacts()
elig.onRecheckChange = nil

-- Library-sourced member profiles (task 3.1, hoardmark-ilvl): specs are
-- consumed exactly as reported, shown specs follow the watch, and leaving the
-- group discards peer facts (nothing persists in saved variables).
do
	S.setGroup({})
	S.lootMethod = { 2, 0, nil }
	local function seedPlayer(bare, snap)
		S.setFacts(bare, snap)
		S.facts[bare .. "-Realm"] = S.facts[bare]
	end
	seedPlayer("Me", {
		class = "WARRIOR",
		level = 60,
		spec = { active = "Arms", second = "Protection" },
		professions = { { name = "Mining", rank = 200 }, { name = "Skinning", rank = 150 } },
	})
	-- check: solo_profile_from_library_facts
	local soloEntry = ns.facts.entry("Me-Realm")
	check(
		"solo_profile_from_library_facts: solo own specs and professions read from the library",
		soloEntry ~= nil
			and soloEntry.specName == "Arms"
			and soloEntry.secondSpec == "Protection"
			and soloEntry.professions.Mining == 200
	)
	S.setGroup({ "Bob" })
	S.fire("GROUP_ROSTER_UPDATE")
	seedPlayer("Bob", {
		class = "MAGE",
		level = 60,
		spec = { active = "Fire", second = false },
		professions = { { name = "Tailoring", rank = 250 } },
	})
	local bobEntry = ns.facts.entry("Bob-Realm")
	check(
		"member spec consumed: grouped peer entry shows reported spec and professions",
		bobEntry ~= nil and bobEntry.specName == "Fire" and bobEntry.professions.Tailoring == 250
	)
	seedPlayer("Bob", {
		class = "MAGE",
		level = 60,
		spec = { active = "Frost", second = false },
		professions = { { name = "Tailoring", rank = 250 } },
	})
	-- check: spec_change_updates_shown_spec
	check(
		"spec_change_updates_shown_spec: shown spec follows the library report with no Hoardmark traffic",
		ns.facts.entry("Bob-Realm").specName == "Frost"
	)
	seedPlayer("Bob", { class = "MAGE", level = 60 })
	-- check: unreadable_spec_shows_unknown
	local unreadable = ns.facts.entry("Bob-Realm")
	check(
		"unreadable_spec_shows_unknown: unreadable spec has no entry spec and cells as unknown",
		(unreadable == nil or unreadable.specName == nil) and ns.standingsRows.specsCell(unreadable, "waiting") == "?"
	)
	seedPlayer("Bob", {
		class = "MAGE",
		level = 60,
		spec = { active = "Fire", second = false },
		professions = {},
	})
	S.setGroup({})
	S.fire("GROUP_ROSTER_UPDATE")
	-- check: peer_profiles_clear_on_leave
	check(
		"peer_profiles_clear_on_leave: peer snapshot and entry discarded after leaving, own entry remains",
		ns.facts.snapshot("Bob-Realm").class == nil
			and ns.facts.entry("Bob-Realm") == nil
			and ns.facts.entry("Me-Realm") ~= nil
	)
	-- Prune on leave while the group continues: Bob leaves with no departure
	-- notice delivered (member set changes under the roster event), his
	-- publisher goes silent, Bob rejoins -- nothing stale is shown.
	S.setGroup({ "Alice", "Bob" })
	S.fire("GROUP_ROSTER_UPDATE")
	seedPlayer("Bob", {
		class = "MAGE",
		level = 60,
		spec = { active = "Fire", second = false },
		professions = { { name = "Mining", rank = 200 } },
		ilvl = 300,
	})
	check(
		"peer_profiles_clear_on_leave: grouped peer facts held before leaving",
		ns.facts.snapshot("Bob-Realm").spec.active == "Fire" and ns.facts.snapshot("Bob-Realm").ilvl == 300
	)
	S.members = { player = "Me", party1 = "Alice" }
	S.fire("GROUP_ROSTER_UPDATE")
	S.setFacts("Bob", {})
	S.facts["Bob-Realm"] = S.facts["Bob"]
	S.members = { player = "Me", party1 = "Alice", party2 = "Bob" }
	local rejoined = ns.facts.snapshot("Bob-Realm")
	check(
		"peer_profiles_clear_on_leave: rejoin with no new facts shows nothing stale",
		rejoined.class == nil
			and rejoined.spec == nil
			and rejoined.professions == nil
			and rejoined.ilvl == nil
			and ns.facts.entry("Bob-Realm") == nil
	)
	-- Solo clear: the group ends entirely with no departure notice; the next
	-- read clears the mirror, so regrouping silently shows nothing stale.
	seedPlayer("Bob", {
		class = "MAGE",
		level = 60,
		spec = { active = "Frost", second = false },
		professions = { { name = "Mining", rank = 200 } },
		ilvl = 310,
	})
	check("solo clear setup: peer facts held", ns.facts.snapshot("Bob-Realm").ilvl == 310)
	S.members = { player = "Me" }
	ns.facts.snapshot("Bob-Realm")
	S.setFacts("Bob", {})
	S.facts["Bob-Realm"] = S.facts["Bob"]
	S.members = { player = "Me", party1 = "Alice", party2 = "Bob" }
	local regrouped = ns.facts.snapshot("Bob-Realm")
	check(
		"peer_profiles_clear_on_leave: regroup after solo shows nothing stale",
		regrouped.class == nil and regrouped.spec == nil and regrouped.professions == nil and regrouped.ilvl == nil
	)
	S.resetFacts()
end

S.realPrint("test_eligibility ok")
