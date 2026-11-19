-- test_tagpanel_rules.lua -- the editor rows beyond the chips: spec chips per class, the collectible
-- cycle, and the recipe switch. Every control is a plain button, reachable without typing.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local filter = ns.filter

local function panel()
	local host = CreateFrame("Frame", nil, UIParent)
	return ns.tagpanel.create(host, 486, { rows = 3 })
end

-- Item check: a button cycles None, Mount, Toy, Heirloom, None and the summary follows.
local p = panel()
check("collectible starts at None", p.collectBtn.label.text == "Item check: None" and p:GetFilter().collect == nil)
p.collectBtn:Click()
check("first click picks Mount", p.collect == "mount" and p:GetFilter().collect == "mount")
check("the button names it", p.collectBtn.label.text == "Item check: Mount")
check("the summary names it", p.summary.text:find("Item check: Mount", 1, true) ~= nil)
p.collectBtn:Click()
p.collectBtn:Click()
check("then Toy, then Heirloom", p.collect == "heirloom")
p.collectBtn:Click()
check("then Wearable now", p.collect == "wear" and p.collectBtn.label.text == "Item check: Wearable now")
p.collectBtn:Click()
check("and back to None", p.collect == nil and p:GetFilter().collect == nil)
p:SetEditable(false)
check("locked while editing is off", p.collectBtn.enabled == false)
p:SetEditable(true)

-- Set restores carried rules; unrestricted filters round trip.
p:Set({ specs = {}, professions = {}, collect = "toy" }, "")
check("Set restores the collectible", p.collectBtn.label.text == "Item check: Toy" and p:GetFilter().collect == "toy")
p:Set(filter.empty(), "")
check("an empty filter clears it", p:GetFilter().collect == nil and p.collectBtn.label.text == "Item check: None")

-- Recipe switch: shown only for an item with a recipe entry; On adds the profession and the rule.
ns.filterdb.feed("recipes", { "900002:3100:250:2;" })
p:Set(filter.empty(), "", 900001)
check("no recipe entry hides the switch", p.recipeBtn:IsShown() == false)
p:Set(filter.empty(), "", 900002)
check(
	"a recipe item shows the switch, off",
	p.recipeBtn:IsShown() == true and p.recipeBtn.label.text == "Recipe check: Off"
)
p.recipeBtn:Click()
local on = p:GetFilter()
check("On carries the spell and skill", on.recipe.spell == 3100 and on.recipe.skill == 250)
check("On ticks the recipe's profession", on.professions[1] == "Blacksmithing")
p.recipeBtn:Click()
check("Off drops the rule", p:GetFilter().recipe == nil and p.recipeBtn.label.text == "Recipe check: Off")
p:Set({ specs = {}, professions = { "Blacksmithing" }, recipe = { spell = 9, skill = 1 } }, "", 900002)
check(
	"an override's recipe rule shows On",
	p.recipeBtn.label.text == "Recipe check: On" and p:GetFilter().recipe.spell == 9
)

-- Spec chips: absent without a client spec list, present per class with one.
check("no spec list hides the spec row", p.specClass:IsShown() == false and #p.specClasses == 0)
_G.GetSpecializationInfoForClassID = function(classId, index)
	local names = { [1] = { "Arms", "Fury", "Protection" }, [8] = { "Arcane", "Fire", "Frost" } }
	local name = names[classId] and names[classId][index]
	if name then
		return classId * 100 + index, name
	end
end
local q = panel()
check("a spec list shows the row for its classes", q.specClass:IsShown() == true and #q.specClasses == 2)
check("the cycler names the first class", q.specClass.label.text == "Specs: Warrior")
check("only that class's chips show", q.specGrids.WARRIOR:IsShown() and not q.specGrids.MAGE:IsShown())
q.specGrids.WARRIOR.chips[1]:Click()
check("a spec chip writes a Class:Spec key", q:GetFilter().specs[1] == "Warrior:Arms")
q.specClass:Click()
check(
	"the cycler moves to the next class",
	q.specClass.label.text == "Specs: Mage" and q.specGrids.MAGE:IsShown() and not q.specGrids.WARRIOR:IsShown()
)
q.specGrids.MAGE.chips[2]:Click()
local keys = q:GetFilter().specs
check("both classes' spec keys are kept", #keys == 2 and keys[1] == "Mage:Fire" and keys[2] == "Warrior:Arms")
q:Set({ specs = { "Warrior:Fury" }, professions = {} }, "")
q.specClassIndex = 1
ns.tagpanelRules.showSpecGrid(q)
check(
	"Set shows a saved spec key on its chip",
	q.specGrids.WARRIOR.chips[2].band.shown ~= false and q:GetFilter().specs[1] == "Warrior:Fury"
)
local ctrls = ns.tagpanel.controls(q)
check(
	"focus order: class chips, spec cycler and chips, profession chips, collectible, note",
	ctrls[10] == q.specClass
		and ctrls[11] == q.specGrids.WARRIOR.chips[1]
		and ctrls[#ctrls] == q.note
		and ctrls[#ctrls - 1] == q.collectBtn
)
_G.GetSpecializationInfoForClassID = nil

-- An empty filter says so: open to everyone, Greed off.
local open = panel()
check("an empty filter reads as open to everyone", open.summary.text == "Open to everyone: Greed is off")
open.collectBtn:Click()
check("any rule replaces that line", open.summary.text:find("Item check: Mount", 1, true) ~= nil)

S.realPrint("test_tagpanel_rules ok")
