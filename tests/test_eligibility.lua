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

local function facts(fields)
	local out = { classToken = "MAGE", professions = {} }
	for key, value in pairs(fields or {}) do
		out[key] = value
	end
	return out
end

-- Roll and Pass are always open; an empty filter opens Need and closes Greed with a pointer to Roll.
local tiers, reasons = elig.tiers(filter.empty(), facts())
check("unrestricted: Need, Roll, Pass open", tiers.N and tiers.R and tiers.X)
check("unrestricted: Greed closed and points to Roll", tiers.G == false and reasons.G:find("use Roll", 1, true) ~= nil)
tiers = elig.tiers(nil, facts())
check("a nil filter is unrestricted", tiers.N and not tiers.G)

-- Unreadable owned level keeps Need on checking even on an unrestricted item.
local pending
tiers, reasons, _, pending = elig.tiers(filter.empty(), facts({ ownedUnknown = true }))
check(
	"unreadable owned level keeps Need checking",
	not tiers.N and pending.N and reasons.N == elig.CHECKING and tiers.R and tiers.X
)
tiers, reasons, _, pending = elig.tiers(filter.empty(), facts({ ownedUnknown = true }), nil, true)
check(
	"ended draw explains unreadable owned gear",
	not tiers.N and pending.N and reasons.N == "Could not check your owned gear"
)

-- Class rule: class key, spec key with a readable spec, spec key without one.
local warrior = f({ specs = { "Warrior:All" } })
tiers, reasons = elig.tiers(warrior, facts({ classToken = "MAGE" }))
check("another class loses Need and Greed", not tiers.N and not tiers.G and tiers.R and tiers.X)
check("the reason names the class", reasons.N:find("Needs Warrior", 1, true) ~= nil and reasons.G == reasons.N)
tiers = elig.tiers(warrior, facts({ classToken = "WARRIOR" }))
check("the class passes", tiers.N and tiers.G)
local arms = f({ specs = { "Warrior:Arms" } })
check("matching spec passes", elig.tiers(arms, facts({ classToken = "WARRIOR", specName = "Arms" })).G)
check("matching spec ignores case", elig.tiers(arms, facts({ classToken = "WARRIOR", specName = "arms" })).G)
check("another spec fails", not elig.tiers(arms, facts({ classToken = "WARRIOR", specName = "Fury" })).G)
tiers, reasons = elig.tiers(arms, facts({ classToken = "WARRIOR" }), nil, true)
check("an unreadable spec does not pass and says so", not tiers.N and reasons.N == "Could not check your spec")
check("Roll and Pass stay open then", tiers.R and tiers.X)
check(
	"another rule still counts when the spec is unreadable",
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
check("holder passes", elig.tiers(mining, facts({ professions = { Mining = 1 } })).G)
tiers, reasons = elig.tiers(mining, facts({ professions = { Skinning = 50 } }))
check("a non-holder fails with the profession named", not tiers.N and reasons.N == "Needs Mining")
tiers, reasons, _, pending = elig.tiers(mining, { classToken = "MAGE", professions = nil })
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
	out.requiredLevel = function()
		return required
	end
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
check("an unowned collectible passes", elig.tiers(mount, owner(false)).G)
tiers, reasons = elig.tiers(mount, owner(true))
check("an owned collectible fails", not tiers.N and reasons.N == "Already collected")
tiers, reasons = elig.tiers(mount, owner(nil), nil, true)
check("an unanswerable collectible does not pass", not tiers.N and reasons.N == "Could not check your collection")

-- Gear: Need reads `wear`; Greed reads class keys.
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
check("a usable item opens Need and Greed", tiers.N and tiers.G)
tiers, reasons = elig.tiers(gear, usable(false))
check(
	"an item above the level closes Need but Greed follows the class",
	not tiers.N and tiers.G and reasons.N == "Cannot use this item yet"
)
tiers = elig.tiers(gear, usable(true, "MAGE"))
check("another class can Need only what its client says is wearable", tiers.N and not tiers.G)
tiers, reasons, _, pending = elig.tiers(gear, usable(nil))
check("an unanswered wear check is pending", not tiers.N and pending.N and reasons.N == elig.CHECKING)
tiers, reasons, _, pending = elig.tiers(gear, usable(nil), nil, true)
check(
	"a pending tier at the end of the draw says it could not be checked",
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
check(
	"unrestricted: Need allowed, Greed dropped",
	elig.hostAllows(filter.empty(), "Mage-Realm", "N", { classToken = "MAGE", level = 55 })
		and not elig.hostAllows(filter.empty(), "Mage-Realm", "G", { classToken = "MAGE", level = 55 })
)
check(
	"unknown tier dropped",
	not elig.hostAllows(warrior, "Warrior-Realm", "S") and not elig.hostAllows(warrior, "Warrior-Realm", "P")
)

-- Class-only filter checks roster class.
local ok, why, unv = elig.hostAllows(warrior, "Warrior-Realm", "N", { classToken = "WARRIOR", level = 60 })
check("class-only: tagged class allowed and verified", ok and not unv)
ok, why = elig.hostAllows(warrior, "Mage-Realm", "N", { classToken = "MAGE", level = 55 })
check("class-only: other class dropped with reason", not ok and why:find("Needs Warrior", 1, true) ~= nil)

-- Reported profession facts are re-checked: definite lack rejects naming the failed test.
ok, why = elig.hostAllows(mining, "Mage-Realm", "N", { classToken = "MAGE", level = 55, professions = {} })
check("missing profession rejected with failed test named", not ok and why == "Needs Mining")
ok, why, unv =
	elig.hostAllows(mining, "Mage-Realm", "N", { classToken = "MAGE", level = 55, professions = { Mining = 300 } })
check("held profession accepted and verified", ok and not unv)

-- Unknown non-roster fact accepts and marks unverified.
ok, why, unv = elig.hostAllows(mining, "Mage-Realm", "N", { classToken = "MAGE", level = 55, professions = nil })
check("unknown professions accepted as unverified", ok and unv == true)
ok, why, unv = elig.hostAllows(gear, "Mage-Realm", "N", { classToken = "MAGE", level = 55, canUse = nil }, 777)
check("unknown canUse accepted as unverified", ok and unv == true)
ok, why = elig.hostAllows(gear, "Mage-Realm", "N", { classToken = "MAGE", level = 55, canUse = false }, 777)
check("definite canUse=false rejected", not ok and why == "Cannot use this item yet")
ok, why = elig.hostAllows(gear, "Mage-Realm", "G", { classToken = "MAGE", level = 55, canUse = true }, 777)
check("wear filter class-checks Greed", not ok)

-- Roster contradiction (class or level) drops immediately.
ok, why = elig.hostAllows(warrior, "Mage-Realm", "N", { classToken = "WARRIOR", level = 55 })
check("reported class contradicting roster dropped", not ok and why:find("contradicts roster", 1, true) ~= nil)
ok, why = elig.hostAllows(filter.empty(), "Mage-Realm", "N", { classToken = "MAGE", level = 60 })
check("reported level contradicting roster dropped", not ok and why:find("contradicts roster", 1, true) ~= nil)

-- Host eligible Need count excludes unknown facts and unreadable owned levels.
check(
	"hostEligibleNeed counts verified Need pass",
	elig.hostEligibleNeed(
		mining,
		"Mage-Realm",
		{ classToken = "MAGE", level = 55, professions = { Mining = 100 }, ownedLevel = 40 }
	)
)
check(
	"hostEligibleNeed excludes unknown professions",
	not elig.hostEligibleNeed(
		mining,
		"Mage-Realm",
		{ classToken = "MAGE", level = 55, professions = nil, ownedLevel = 40 }
	)
)
check(
	"hostEligibleNeed excludes unknown ownedLevel",
	not elig.hostEligibleNeed(
		mining,
		"Mage-Realm",
		{ classToken = "MAGE", level = 55, professions = { Mining = 100 }, ownedLevel = nil }
	)
)
check(
	"hostEligibleNeed accepts non-equip ownedLevel=false",
	elig.hostEligibleNeed(
		mining,
		"Mage-Realm",
		{ classToken = "MAGE", level = 55, professions = { Mining = 100 }, ownedLevel = false }
	)
)

-- Unreadable or sealed roster class on a class-only filter holds (fails closed).
ok, why = elig.hostAllows(warrior, "Nobody-Realm", "N", { classToken = "WARRIOR" })
check("unknown voter holds on class-only filter", not ok and why == "hold")
local realUnitClass = UnitClass
local sealed = S.sealed()
UnitClass = function()
	return sealed, sealed
end
ok, why = elig.hostAllows(warrior, "Warrior-Realm", "N", { classToken = "WARRIOR" })
check("sealed roster class holds and fails closed", not ok and why == "hold")
UnitClass = realUnitClass
UnitLevel = nil

S.realPrint("test_eligibility ok")
