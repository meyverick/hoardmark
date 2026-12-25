-- test_tagpanel_specs.lua -- spec guard and narrowing keys.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local specs = ns.tagpanelSpecs

local function withSpecStubs(enabledFn, getFn)
	_G.C_SpecializationInfo = enabledFn and { IsSpecSelectionEnabled = enabledFn } or nil
	_G.GetSpecializationInfoForClassID = getFn
end

local function warriorMageStubs()
	withSpecStubs(function()
		return true
	end, function(classId, index)
		local names = { [1] = { "Arms", "Fury", "Protection" }, [8] = { "Arcane", "Fire", "Frost" } }
		local name = names[classId] and names[classId][index]
		if name then
			return classId * 100 + index, name
		end
	end)
end

-- Enabled false hides.
withSpecStubs(function()
	return false
end, function()
	return 1, "Arms"
end)
check("enabled false hides", #specs.catalogue("WARRIOR") == 0 and specs.available() == false)

-- Missing IsSpecSelectionEnabled hides.
withSpecStubs(nil, function()
	return 1, "Arms"
end)
check("missing gate hides", #specs.catalogue("WARRIOR") == 0 and specs.available() == false)

-- A class-named single entry yields an empty list.
withSpecStubs(function()
	return true
end, function(classId, index)
	if index == 1 then
		return 101, "Warrior"
	end
end)
check("class-named entry yields empty", #specs.catalogue("WARRIOR") == 0)

-- Arms, Fury and Protection list in order.
warriorMageStubs()
local arms = specs.catalogue("WARRIOR")
check(
	"Warrior lists Arms Fury Protection",
	#arms == 3 and arms[1] == "Arms" and arms[2] == "Fury" and arms[3] == "Protection"
)
check(
	"Mage lists in order",
	(function()
		local mage = specs.catalogue("MAGE")
		return #mage == 3 and mage[1] == "Arcane" and mage[2] == "Fire" and mage[3] == "Frost"
	end)()
)
check("available true with specs", specs.available() == true)

-- toggleSpec from Warrior:All with Arms.
local narrowed = specs.toggleSpec({ "Warrior:All" }, "Warrior", "Arms")
check("narrowing All gives spec", #narrowed == 1 and narrowed[1] == "Warrior:Arms")

-- Unchecking the last restores All.
local widened = specs.toggleSpec({ "Warrior:Arms" }, "Warrior", "Arms")
check("unchecking last gives All", #widened == 1 and widened[1] == "Warrior:All")

-- Two specs checked then one unchecked keeps the other.
local two = specs.toggleSpec({ "Warrior:Arms" }, "Warrior", "Fury")
check("second spec adds", #two == 2 and two[1] == "Warrior:Arms" and two[2] == "Warrior:Fury")
local one = specs.toggleSpec(two, "Warrior", "Arms")
check("unchecking one keeps other", #one == 1 and one[1] == "Warrior:Fury")

-- toggleClass on a narrowed class removes every Warrior key.
local cleared = specs.toggleClass({ "Warrior:Arms", "Warrior:Fury", "Mage:All" }, "Warrior:All")
check("toggleClass clears narrowed", #cleared == 1 and cleared[1] == "Mage:All")
check("classIsOn detects narrowed", specs.classIsOn({ "Warrior:Arms" }, "Warrior:All") == true)
check("classIsOn absent false", specs.classIsOn({ "Mage:All" }, "Warrior:All") == false)

-- toggleClass on an absent class adds Warrior:All.
local added = specs.toggleClass({ "Mage:All" }, "Warrior:All")
check(
	"toggleClass adds absent",
	(function()
		for _, key in ipairs(added) do
			if key == "Warrior:All" then
				return true
			end
		end
		return false
	end)()
)

-- Every function leaves its input list untouched.
local input = { "Warrior:All" }
local snapshot = { "Warrior:All" }
specs.toggleSpec(input, "Warrior", "Arms")
check("toggleSpec pure", #input == 1 and input[1] == snapshot[1])
specs.toggleClass(input, "Warrior:All")
check("toggleClass pure", #input == 1 and input[1] == snapshot[1])
specs.checked(input, "Warrior")
specs.classesOn(input)
specs.catalogue("WARRIOR")
check("all pure", #input == 1 and input[1] == snapshot[1])

check(
	"classesOn order",
	(function()
		local on = specs.classesOn({ "Mage:All", "Warrior:Arms" })
		return #on == 2 and on[1] == "Warrior" and on[2] == "Mage"
	end)()
)
check("checked empty with All", #specs.checked({ "Warrior:All" }, "Warrior") == 0)
check(
	"checked names specs",
	(function()
		local got = specs.checked({ "Warrior:Arms", "Warrior:Fury" }, "Warrior")
		return #got == 2 and got[1] == "Arms" and got[2] == "Fury"
	end)()
)

-- Round-trip: every shipped default filter loads and reads back unchanged.
warriorMageStubs()
ns.filterdb.feed("reagents", { "900001:1;900004:65;" })
ns.filterdb.feed("recipes", { "900002:3100:250:2;" })
local host = CreateFrame("Frame", nil, UIParent)
local function editor()
	return ns.tagpanel.create(host, 445, { rows = 3 })
end
-- The shipped catalog decodes lazily on first read and may hold thousands of entries once
-- the full Rare+ generation lands, so round-trip a bounded prefix (and decode first).
if ns.itemCatalog and ns.itemCatalog.search then
	ns.itemCatalog.search("e", 100000)
end
local roundTripped = 0
for _, entry in ipairs(ns.items or {}) do
	roundTripped = roundTripped + 1
	if roundTripped > 25 then
		break
	end
	local facts = { classId = entry.classId, subclassId = entry.subclassId }
	local def = ns.filterDefaults.build(entry.id, facts)
	local ed = editor()
	ed:Set(def, "", entry.id)
	check(
		"shipped default round-trips for " .. tostring(entry.id),
		ns.filter.equal(ed:GetFilter(), assert(ns.filter.normalize(def)))
	)
	check("untouched default not customized", ns.filterDefaults.isCustomized(entry.id) == false)
end
check("shipped catalog round-trip covered at least one entry", roundTripped > 0)
-- A filter holding only Warrior:Fury loads with the Warrior chip on and Fury checked.
do
	local ed = editor()
	ed:Set({ specs = { "Warrior:Fury" }, professions = {} }, "")
	check("Fury-only selects Warrior", ns.tagpanelSpecs.classIsOn(ed.specs:GetSelected(), "Warrior:All"))
	local got = ns.tagpanelSpecs.checked(ed.specs:GetSelected(), "Warrior")
	check("Fury-only checks Fury", #got == 1 and got[1] == "Fury")
	check(
		"Fury-only round-trips",
		ns.filter.equal(ed:GetFilter(), assert(ns.filter.normalize({ specs = { "Warrior:Fury" } })))
	)
end
-- A legacy filter holding both All and a spec loads as given until a spec toggles.
do
	local ed = editor()
	local legacy = { specs = { "Warrior:All", "Warrior:Fury" }, professions = {} }
	ed:Set(legacy, "")
	check("legacy loads as given", ns.filter.equal(ed:GetFilter(), assert(ns.filter.normalize(legacy))))
	local nextKeys = ns.tagpanelSpecs.toggleSpec(ed.specs:GetSelected(), "Warrior", "Arms")
	ed.specs:SetSelected(nextKeys)
	check(
		"legacy rewrites only on toggle",
		(function()
			local keys = ed:GetFilter().specs
			local hasAll, hasFury, hasArms = false, false, false
			for _, key in ipairs(keys) do
				if key == "Warrior:All" then
					hasAll = true
				elseif key == "Warrior:Fury" then
					hasFury = true
				elseif key == "Warrior:Arms" then
					hasArms = true
				end
			end
			return not hasAll and hasFury and hasArms
		end)()
	)
end

-- Forever C_Traits present: the full 9x3 Classic catalogue for every class, even
-- though Retail spec selection stays disabled on Forever.
S.setTraits({
	trees = { "Arms", "Fury", "Protection" },
	spent = { { 31, 20, 0 } },
	activeGroup = 1,
	numGroups = 1,
	initialized = true,
	configIDs = { 101 },
})
_G.C_SpecializationInfo.IsSpecSelectionEnabled = function()
	return false
end
local warriorTrees = specs.catalogue("WARRIOR")
check(
	"forever catalogue: Warrior lists Arms Fury Protection",
	#warriorTrees == 3 and warriorTrees[1] == "Arms" and warriorTrees[2] == "Fury" and warriorTrees[3] == "Protection"
)
local druidTrees = specs.catalogue("DRUID")
check(
	"forever catalogue: Druid lists Balance Feral Combat Restoration",
	#druidTrees == 3
		and druidTrees[1] == "Balance"
		and druidTrees[2] == "Feral Combat"
		and druidTrees[3] == "Restoration"
)
for token in pairs(specs.CLASS_IDS) do
	check("forever catalogue: three trees for " .. token, #specs.catalogue(token) == 3)
end
check("forever catalogue: available", specs.available() == true)
warriorTrees[1] = "Mutated"
check("forever catalogue: returned list is a copy", specs.catalogue("WARRIOR")[1] == "Arms")

-- The local player's live tree names win for their own class only.
S.classes.player = "WARRIOR"
S.traitFixture.trees = { "Alpha", "Beta", "Gamma" }
check(
	"forever catalogue: live tree names for the local class",
	#specs.catalogue("WARRIOR") == 3 and specs.catalogue("WARRIOR")[1] == "Alpha"
)
check("forever catalogue: embedded trees for other classes", specs.catalogue("MAGE")[1] == "Arcane")
S.traitFixture.trees = { "Arms", "Fury", "Protection" }
S.classes.player = nil

-- An explicit class-named-only override still hides that class's specs.
_G.C_SpecializationInfo.IsSpecSelectionEnabled = function()
	return true
end
_G.GetSpecializationInfoForClassID = function(classId, index)
	if classId == 1 and index == 1 then
		return 101, "Warrior"
	end
end
check("forever catalogue: class-named override hides Warrior", #specs.catalogue("WARRIOR") == 0)
check("forever catalogue: override leaves other classes listed", #specs.catalogue("MAGE") == 3)
S.clearTraits()

_G.C_SpecializationInfo, _G.GetSpecializationInfoForClassID = nil, nil

-- check: spec_chips_follow_client
-- When the client lists no specs for a class, that class shows no spec chips
-- (the dropdown stays hidden) and its class chip still works.
do
	withSpecStubs(nil, nil)
	local host = CreateFrame("Frame", nil, UIParent)
	local ed = ns.tagpanel.create(host, 445, { rows = 3 })
	check("spec_chips_follow_client: no spec list hides the dropdown", ed.specDrop:IsShown() == false)
	ed.specs.chips[1]:Click()
	check(
		"spec_chips_follow_client: the class chip still toggles the class rule",
		ed:GetFilter().specs[1] == "Warrior:All" and ed.specDrop:IsShown() == false
	)
end

S.realPrint("test_tagpanel_specs ok")
