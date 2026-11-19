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

-- Professions: slots 1 and 2, primary names only, with skill.
S.professions = { "Mining", "Cooking" }
GetProfessionInfo = function(index)
	return S.professions[index], 134400, index == 1 and 150 or 20
end
local held = facts.read().professions
check("a primary profession reads with its skill", held.Mining == 150)
check("a secondary skill never matches", held.Cooking == nil)
GetProfessions = nil
check("no profession API holds none", next(facts.read().professions) == nil)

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

S.realPrint("test_eligibility_facts ok")
