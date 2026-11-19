-- test_eligibility.lua -- the shared Need and Greed filter, tier gating, host class check, local facts.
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

-- Profession rule: held primary profession; the recipe rule adds skill and not-yet-known.
local mining = f({ professions = { "Mining" } })
check("holder passes", elig.tiers(mining, facts({ professions = { Mining = 1 } })).G)
tiers, reasons = elig.tiers(mining, facts({ professions = { Skinning = 50 } }))
check("a non-holder fails with the profession named", not tiers.N and reasons.N == "Needs Mining")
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
-- Need judges a recipe now (skill and character level); Greed only needs the profession.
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
known = nil
check("an unanswered spell check does not pass", not elig.tiers(
	recipe,
	facts({
		professions = { Blacksmithing = 300 },
		knowsSpell = function()
			return nil
		end,
	})
).N)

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

-- Gear: Need reads `wear` (usable now, current level); Greed reads the class keys (expected wearer).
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
local pending
tiers, reasons, _, pending = elig.tiers(gear, usable(nil))
check(
	"an unanswered wear check is pending and reads checking while the draw is open",
	not tiers.N and pending.N and reasons.N == elig.CHECKING
)
tiers, reasons, _, pending = elig.tiers(gear, usable(false))
check("a definite no is not pending", not tiers.N and not pending.N and reasons.N == "Cannot use this item yet")
tiers, reasons, _, pending = elig.tiers(gear, usable(true))
check("an open tier is not pending", tiers.N and not pending.N and not pending.G)
tiers, reasons, _, pending =
	elig.tiers(f({ specs = { "Warrior:All" }, professions = { "Mining" } }), facts({ classToken = false }))
check("one definite fail plus one unanswered rule is pending", pending.N and reasons.N == elig.CHECKING)
tiers, reasons, _, pending = elig.tiers(gear, usable(nil), nil, true)
check(
	"a pending tier at the end of the draw says it could not be checked",
	pending.N and reasons.N == "Could not check whether you can use this"
)
check("Roll and Pass stay open while pending", tiers.R and tiers.X)
tiers = elig.tiers(gear, usable(nil))
check("an unanswerable wear check does not pass Need", not tiers.N)
tiers = elig.tiers(f({ collect = "wear" }), usable(false))
check("a wear filter with no class key gives Greed the wear check", not tiers.N and not tiers.G)
check("a wear filter is trusted for Need", elig.hostAllows(gear, "Mage-Realm", "N"))
check("a wear filter class-checks Greed", elig.hostAllows(gear, "Mage-Realm", "G") == false)

-- Any rule passes.
local mixed = f({ specs = { "Warrior:All" }, professions = { "Mining" } })
check("the profession rule rescues a failed class rule", elig.tiers(mixed, facts({ professions = { Mining = 1 } })).N)
tiers, reasons = elig.tiers(mixed, facts())
check("both failing lists both reasons", not tiers.N and reasons.N == "Needs Warrior; Needs Mining")

-- Host check: class-only filters verify the roster class; everything else is trusted.
S.setGroup({ "Warrior", "Mage" }, {})
S.classes = { party1 = "WARRIOR", party2 = "MAGE" }
check(
	"Roll and Pass always allowed",
	elig.hostAllows(warrior, "Mage-Realm", "R") and elig.hostAllows(warrior, "Mage-Realm", "X")
)
check(
	"class-only: tagged class allowed",
	elig.hostAllows(warrior, "Warrior-Realm", "N") and elig.hostAllows(warrior, "Warrior-Realm", "G")
)
check(
	"class-only: other class dropped",
	not elig.hostAllows(warrior, "Mage-Realm", "N") and not elig.hostAllows(warrior, "Mage-Realm", "G")
)
check("a profession rule is trusted", elig.hostAllows(mixed, "Mage-Realm", "N"))
check("a collectible rule is trusted", elig.hostAllows(mount, "Mage-Realm", "G"))
check(
	"unrestricted: Need allowed, Greed dropped",
	elig.hostAllows(filter.empty(), "Mage-Realm", "N") and not elig.hostAllows(filter.empty(), "Mage-Realm", "G")
)
check(
	"unknown tier dropped",
	not elig.hostAllows(warrior, "Warrior-Realm", "S") and not elig.hostAllows(warrior, "Warrior-Realm", "P")
)
check("an unknown voter fails closed on a class-only filter", not elig.hostAllows(warrior, "Nobody-Realm", "N"))
local sealed = S.sealed()
UnitClass = function()
	return sealed, sealed
end
check("a sealed roster class fails closed", not elig.hostAllows(warrior, "Warrior-Realm", "N"))

S.realPrint("test_eligibility ok")
