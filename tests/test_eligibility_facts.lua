-- test_eligibility_facts.lua -- the local reads behind the filter: class, spec, professions, recipes, collections.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local facts = ns.eligibilityFacts

local function classWithId()
	UnitClass = function()
		return "Warrior", "WARRIOR", 1
	end
end
classWithId()

-- Unready professions: no skill lines loaded yet reads nil (pending), never a definite
-- empty {} that would fail a profession rule outright.
S.numSkillLines = 0
check("unready_professions_nil_pending: no skill lines yet is nil", facts.read().professions == nil)
S.numSkillLines = 3
check(
	"unready_professions_nil_pending: skill lines present flips loaded-but-empty to a definite {}",
	type(facts.read().professions) == "table" and next(facts.read().professions) == nil
)
S.fire("SKILL_LINES_CHANGED")
check(
	"unready_professions_nil_pending: loaded-but-empty professions are a definite {}",
	type(facts.read().professions) == "table" and next(facts.read().professions) == nil
)
local keepGetProfessions = GetProfessions
GetProfessions = nil
check("unready_professions_nil_pending: missing profession API is nil", facts.read().professions == nil)
GetProfessions = keepGetProfessions
S.numSkillLines = nil

-- Class and spec.
local read = facts.read()
check("class token read", read.classToken == "WARRIOR")
check("no spec system leaves the spec unknown", read.specName == nil)
_G.C_SpecializationInfo = {
	IsSpecSelectionEnabled = function(id)
		return id == 1
	end,
	GetSpecialization = function()
		return 2
	end,
	GetSpecializationInfo = function(index)
		return 100 + index, "Fury"
	end,
}
check("a readable spec is returned by name", facts.read().specName == "Fury")
C_SpecializationInfo.IsSpecSelectionEnabled = function()
	return false
end
check("spec selection off leaves it unknown", facts.read().specName == nil)
C_SpecializationInfo.IsSpecSelectionEnabled = function()
	return true
end
C_SpecializationInfo.GetSpecialization = function()
	return nil
end
check("no chosen spec is unknown", facts.read().specName == nil)
C_SpecializationInfo.GetSpecialization = function()
	error("refused")
end
check("an erroring spec read is unknown", facts.read().specName == nil)
local sealed = S.sealed()
C_SpecializationInfo.GetSpecialization = function()
	return 1
end
C_SpecializationInfo.GetSpecializationInfo = function()
	return 1, sealed
end
check("a sealed spec name is unknown", facts.read().specName == nil)

-- Forever C_Traits: active group 31/20/0 is Arms, Dual Spec group 2 at 0/5/46 is Protection.
S.setTraits({
	trees = { "Arms", "Fury", "Protection" },
	spent = { { 31, 20, 0 }, { 0, 5, 46 } },
	activeGroup = 1,
	numGroups = 2,
	initialized = true,
	configIDs = { 101, 102 },
})
local traitRead = facts.read()
check("forever_traits_active_and_second_spec: active spec Arms", traitRead.specName == "Arms")
check("forever_traits_active_and_second_spec: second spec Protection", traitRead.secondSpec == "Protection")
check(
	"forever_traits_active_and_second_spec: readTraitSpec resolves each config",
	facts.readTraitSpec(101) == "Arms" and facts.readTraitSpec(102) == "Protection"
)
S.traitFixture.activeGroup = 2
traitRead = facts.read()
check(
	"forever_traits_active_and_second_spec: active group 2 swaps active and second",
	traitRead.specName == "Protection" and traitRead.secondSpec == "Arms"
)
S.traitFixture.activeGroup = 1
S.traitFixture.numGroups = 1
check("forever_traits_active_and_second_spec: locked Dual Spec second is false", facts.read().secondSpec == false)
S.traitFixture.numGroups = 2

-- Zero spent is known-unspecialized (false, not pending); an exact top tie joins both trees.
S.traitFixture.spent = { { 0, 0, 0 }, { 0, 0, 0 } }
traitRead = facts.read()
check(
	"zero_and_tied_trees: 0/0/0 resolves no spec as known false",
	traitRead.specName == false and traitRead.secondSpec == false
)
S.traitFixture.spent = { { 25, 25, 1 }, { 0, 0, 0 } }
check("zero_and_tied_trees: 25/25/1 tie joins Arms/Fury", facts.read().specName == "Arms/Fury")

-- Sparse Forever currency: omitted 0-point trees (and empty currencyInfos) count as 0 spent,
-- while any sealed returned entry fails closed to unknown instead of collapsing to 0.
S.traitFixture.spent = { { 31, 20, 0 }, { 0, 5, 46 } }
S.traitFixture.currencyOverride = {
	{ traitNodeGroupID = 1101, currencyInfos = { { spent = 31 } } },
	{ traitNodeGroupID = 1102, currencyInfos = { { spent = 20 } } },
}
check(
	"sparse_zero_point_trees_resolve: 31/20/0 with 2 of 3 currency entries resolves Arms",
	facts.readTraitSpec(101) == "Arms" and facts.read().specName == "Arms"
)
S.traitFixture.currencyOverride = {}
check(
	"sparse_zero_point_trees_resolve: 0/0/0 with an empty currency table is known false",
	facts.readTraitSpec(101) == false and facts.read().specName == false and facts.read().secondSpec == false
)
S.traitFixture.currencyOverride = {
	{ traitNodeGroupID = 1101, currencyInfos = { { spent = 31 } } },
	{ traitNodeGroupID = 1102, currencyInfos = {} },
	{ traitNodeGroupID = 1103, currencyInfos = { { spent = 20 } } },
}
check(
	"sparse_zero_point_trees_resolve: empty currencyInfos for a tree counts as 0 spent",
	facts.readTraitSpec(101) == "Arms"
)
S.traitFixture.currencyOverride = { { traitNodeGroupID = 1101, currencyInfos = {} } }
check(
	"sparse_zero_point_trees_resolve: only empty currencyInfos resolves known false",
	facts.readTraitSpec(101) == false
)
S.traitFixture.currencyOverride = nil
local stubCurrency = C_Traits.GetGroupCurrencyInfo(101, { 1101, 1102, 1103 })
check(
	"sparse_zero_point_trees_resolve: stub omits the 0-point tree entry",
	#stubCurrency == 2 and stubCurrency[1].traitNodeGroupID == 1101 and stubCurrency[2].traitNodeGroupID == 1102
)
check("sparse_zero_point_trees_resolve: stub-resolved 31/20/0 is Arms", facts.readTraitSpec(101) == "Arms")
S.traitFixture.spent = { { 0, 0, 0 }, { 0, 0, 0 } }
check(
	"sparse_zero_point_trees_resolve: stub omits every entry for 0/0/0 known false",
	#C_Traits.GetGroupCurrencyInfo(101, { 1101, 1102, 1103 }) == 0 and facts.readTraitSpec(101) == false
)
S.setTraits({
	trees = { "Balance", "Feral Combat", "Restoration" },
	spent = { { 31, 20, 0 } },
	activeGroup = 1,
	numGroups = 1,
	initialized = true,
	configIDs = { 201, 202 },
})
traitRead = facts.read()
check(
	"sparse_zero_point_trees_resolve: single-spec Druid active Balance with secondSpec false",
	traitRead.specName == "Balance" and traitRead.secondSpec == false and facts.readTraitSpec(201) == "Balance"
)
S.traitFixture.inspect = {
	trees = { "Balance", "Feral Combat", "Restoration" },
	spent = { { 31, 20, 0 } },
}
S.inspectValid = true
S.traitFixture.currencyOverride = {
	{ traitNodeGroupID = 1101, currencyInfos = { { spent = 31 } } },
	{ traitNodeGroupID = 1102, currencyInfos = { { spent = 20 } } },
}
check(
	"sparse_zero_point_trees_resolve: inspect -1 with sparse currency resolves Balance",
	facts.readTraitSpec(-1) == "Balance"
)
S.traitFixture.currencyOverride = {}
check("sparse_zero_point_trees_resolve: inspected 0/0/0 is known false", facts.readTraitSpec(-1) == false)
S.traitFixture.currencyOverride = nil
check(
	"sparse_zero_point_trees_resolve: inspect -1 stub-resolved 31/20/0 is Balance",
	facts.readTraitSpec(-1) == "Balance"
)
S.traitFixture.inspect.spent = { { 0, 0, 0 } }
check("sparse_zero_point_trees_resolve: stub-inspected 0/0/0 is known false", facts.readTraitSpec(-1) == false)
S.inspectValid = false
S.traitFixture.inspect = nil
S.setTraits({
	trees = { "Arms", "Fury", "Protection" },
	spent = { { 31, 20, 0 }, { 0, 5, 46 } },
	activeGroup = 1,
	numGroups = 2,
	initialized = true,
	configIDs = { 101, 102 },
})
S.traitFixture.currencyOverride = { S.sealed() }
check("sealed_trait_currency_fails_closed: sealed entry table is nil", facts.readTraitSpec(101) == nil)
S.traitFixture.currencyOverride = { { traitNodeGroupID = S.sealed(), currencyInfos = { { spent = 31 } } } }
check("sealed_trait_currency_fails_closed: sealed traitNodeGroupID is nil", facts.readTraitSpec(101) == nil)
S.traitFixture.currencyOverride = { { traitNodeGroupID = 1101, currencyInfos = S.sealed() } }
check("sealed_trait_currency_fails_closed: sealed currencyInfos is nil", facts.readTraitSpec(101) == nil)
S.traitFixture.currencyOverride = { { traitNodeGroupID = 1101, currencyInfos = { S.sealed() } } }
check("sealed_trait_currency_fails_closed: sealed infos[1] is nil", facts.readTraitSpec(101) == nil)
S.traitFixture.currencyOverride = { { traitNodeGroupID = 1101, currencyInfos = { { spent = S.sealed() } } } }
check("sealed_trait_currency_fails_closed: sealed first.spent is nil", facts.readTraitSpec(101) == nil)
S.traitFixture.currencyOverride = {
	{ traitNodeGroupID = 1101, currencyInfos = { { spent = 31 } } },
	{ traitNodeGroupID = 1102, currencyInfos = { { spent = S.sealed() } } },
}
check("sealed_trait_currency_fails_closed: sealed spent beside a valid entry is nil", facts.readTraitSpec(101) == nil)
S.traitFixture.currencyOverride = nil

-- Uninitialized, erroring and sealed trait reads stay unknown (nil), never a guess.
S.traitFixture.initialized = false
traitRead = facts.read()
check(
	"forever_traits_active_and_second_spec: uninitialized traits are nil",
	traitRead.specName == nil and traitRead.secondSpec == nil
)
S.traitFixture.initialized = true
local keepCurrency = C_Traits.GetGroupCurrencyInfo
C_Traits.GetGroupCurrencyInfo = function()
	error("refused")
end
check("forever_traits_active_and_second_spec: erroring currency read is nil", facts.readTraitSpec(101) == nil)
C_Traits.GetGroupCurrencyInfo = keepCurrency
S.traitFixture.currencyOverride = { { traitNodeGroupID = 1101, currencyInfos = { { spent = S.sealed() } } } }
check("forever_traits_active_and_second_spec: sealed spent is nil", facts.readTraitSpec(101) == nil)
S.traitFixture.currencyOverride = nil
S.clearTraits()
C_SpecializationInfo.GetSpecializationInfo = function()
	return 102, "Fury"
end
check(
	"forever_traits_active_and_second_spec: C_Traits-absent fallback leaves secondSpec nil",
	facts.read().specName == "Fury" and facts.read().secondSpec == nil
)

-- Professions: slots 1 and 2, primary names only, with skill.
S.professions = { "Mining", "Cooking" }
GetProfessionInfo = function(index)
	return S.professions[index], 134400, index == 1 and 150 or 20
end
local held = facts.read().professions
check("a primary profession reads with its skill", held.Mining == 150)
check("a secondary skill never matches", held.Cooking == nil)
GetProfessions = nil
check("unready_professions_nil_pending: no profession API is nil", facts.read().professions == nil)
GetProfessions = keepGetProfessions

-- Known spells.
IsPlayerSpell = function(id)
	return id == 3100
end
check("a known spell", facts.read().knowsSpell(3100) == true and facts.read().knowsSpell(1) == false)
IsPlayerSpell = nil
check("no spell API is unanswerable", facts.read().knowsSpell(3100) == nil)

-- Collections.
local owned = facts.read()
check(
	"no collection API is unanswerable",
	owned.owns("mount", 1) == nil and owned.owns("toy", 1) == nil and owned.owns("heirloom", 1) == nil
)
_G.C_MountJournal = {
	GetMountFromItem = function(id)
		return id == 10 and 99 or nil
	end,
	GetMountInfoByID = function(id)
		return "Mount", 1, 2, false, true, 0, false, false, nil, false, id == 99, id
	end,
}
check("an owned mount", facts.read().owns("mount", 10) == true)
local keepMountInfo = C_MountJournal.GetMountInfoByID
C_MountJournal.GetMountInfoByID = function(id)
	return "Mount", 1, 2, false, true, 0, false, false, nil, false, false, id
end
check("an uncollected mount is definite false, not unknown", facts.read().owns("mount", 10) == false)
C_MountJournal.GetMountInfoByID = keepMountInfo
check("an item that is no mount is unanswerable", facts.read().owns("mount", 11) == nil)
_G.PlayerHasToy = function(id)
	return id == 20
end
check("toy ownership", facts.read().owns("toy", 20) == true and facts.read().owns("toy", 21) == false)
_G.C_Heirloom = {
	PlayerHasHeirloom = function(id)
		return id == 30
	end,
}
check("heirloom ownership", facts.read().owns("heirloom", 30) == true and facts.read().owns("heirloom", 31) == false)
check("an unknown kind is unanswerable", facts.read().owns("pet", 1) == nil)

-- Level facts: the character level and the level an item requires; either may be unanswerable.
UnitLevel = function()
	return 43
end
S.items[777] = { req = 40 }
local lv = facts.read()
check("character level read", lv.level == 43)
check("required level read", type(lv.requiredLevel(777)) == "number")
UnitLevel = nil
check("no level API leaves the level unknown", facts.read().level == nil)
local keep = C_Item.GetItemInfo
C_Item.GetItemInfo = function()
	return nil
end
check("an uncached item has no required level", facts.read().requiredLevel(777) == nil)
C_Item.GetItemInfo = keep

-- The usable-now answer counts only for a cached item: an uncached item answers false in game.
_G.C_PlayerInfo = {
	CanUseItem = function()
		return false
	end,
}
local realGet = C_Item.GetItemInfo
C_Item.GetItemInfo = function()
	return nil
end
check("an uncached item has no usable-now answer even when the game says false", facts.read().canUse(555) == nil)
C_Item.GetItemInfo = realGet
check("a cached item passes the game's answer through", facts.read().canUse(555) == false)
_G.C_PlayerInfo.CanUseItem = function()
	return true
end
check("a cached usable item reads true", facts.read().canUse(555) == true)
_G.C_PlayerInfo.CanUseItem = function()
	return "maybe"
end
check("a non-boolean answer is unanswered", facts.read().canUse(555) == nil)
_G.C_PlayerInfo = nil
check("a missing function is unanswered", facts.read().canUse(555) == nil)

-- Snapshot must preserve a definite canUse false as false, never collapse it to unknown:
-- the wire encodes false as "0" and unknown as "?", and "?" alone drives host REQFACTS.
_G.C_PlayerInfo = {
	CanUseItem = function()
		return false
	end,
}
check("snapshot canUse false preserved", facts.snapshot({ collect = "wear" }, 555).canUse == false)
_G.C_PlayerInfo.CanUseItem = function()
	return true
end
check("snapshot canUse true preserved", facts.snapshot({ collect = "wear" }, 555).canUse == true)
_G.C_PlayerInfo = nil
check("snapshot canUse unknown preserved", facts.snapshot({ collect = "wear" }, 555).canUse == nil)

-- On a fresh load the SKILL_LINES_CHANGED event alone flips readiness.
S.professions = {}
local ns2 = S.fullLoad()
S.numSkillLines = 0
check(
	"unready_professions_nil_pending: fresh load with no skill lines is nil",
	ns2.eligibilityFacts.read().professions == nil
)
ns2.dispatch("SKILL_LINES_CHANGED")
check(
	"unready_professions_nil_pending: SKILL_LINES_CHANGED flips to a definite {}",
	type(ns2.eligibilityFacts.read().professions) == "table"
)

-- D5: any GetProfessions() slot (secondary included) flips skillsReady, held map stays primary-only.
local ns3 = S.fullLoad()
S.numSkillLines = 0
local stubGetProfessions = GetProfessions
GetProfessions = function()
	return nil, nil, 3, nil, nil
end
local secondaryProfessions = ns3.eligibilityFacts.read().professions
check(
	"secondary_profession_slot_flips_skills_ready: only a secondary slot non-nil with zero skill lines is a definite empty {}",
	type(secondaryProfessions) == "table" and next(secondaryProfessions) == nil
)
check(
	"secondary_profession_slot_flips_skills_ready: skillsReady flips on the secondary slot",
	ns3.eligibilityFacts.skillsReady() == true
)
GetProfessions = stubGetProfessions

S.realPrint("test_eligibility_facts ok")
