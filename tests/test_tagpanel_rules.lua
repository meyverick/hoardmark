-- test_tagpanel_rules.lua -- the editor control row: spec dropdown, Item check, Recipe check.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local filter = ns.filter

local WIDTH = 445

local function panel()
	local host = CreateFrame("Frame", nil, UIParent)
	return ns.tagpanel.create(host, WIDTH, { rows = 3 })
end

local function stubSpecs(mode)
	if mode == "none" then
		_G.C_SpecializationInfo, _G.GetSpecializationInfoForClassID = nil, nil
	elseif mode == "named" then
		_G.C_SpecializationInfo = {
			IsSpecSelectionEnabled = function()
				return true
			end,
		}
		_G.GetSpecializationInfoForClassID = function(classId, index)
			if classId == 1 and index == 1 then
				return 101, "Warrior"
			end
		end
	else
		_G.C_SpecializationInfo = {
			IsSpecSelectionEnabled = function()
				return true
			end,
		}
		_G.GetSpecializationInfoForClassID = function(classId, index)
			local names = { [1] = { "Arms", "Fury", "Protection" }, [8] = { "Arcane", "Fire", "Frost" } }
			local name = names[classId] and names[classId][index]
			if name then
				return classId * 100 + index, name
			end
		end
	end
end

-- Item check: a button cycles None, Mount, Toy, Heirloom, None and the summary follows.
local p = panel()
check("collectible starts at None", p.collectBtn:GetText() == "Item check: None" and p:GetFilter().collect == nil)
p.collectBtn:Click()
check("first click picks Mount", p.collect == "mount" and p:GetFilter().collect == "mount")
check("the button names it", p.collectBtn:GetText() == "Item check: Mount")
check("the summary names it", p.summary.text:find("Item check: Mount", 1, true) ~= nil)
p.collectBtn:Click()
p.collectBtn:Click()
check("then Toy, then Heirloom", p.collect == "heirloom")
p.collectBtn:Click()
check("and back to None (no wearable choice is offered)", p.collect == nil and p:GetFilter().collect == nil)
p:SetEditable(false)
check("locked while editing is off", p.collectBtn.enabled == false and p.specDrop.enabled == false)
p:SetEditable(true)

-- Set restores carried rules; unrestricted filters round trip.
p:Set({ specs = {}, professions = {}, collect = "toy" }, "")
check("Set restores the collectible", p.collectBtn:GetText() == "Item check: Toy" and p:GetFilter().collect == "toy")
p:Set(filter.empty(), "")
check("an empty filter clears it", p:GetFilter().collect == nil and p.collectBtn:GetText() == "Item check: None")

-- Recipe switch: shown only for an item with a recipe entry; On adds the profession and the rule.
-- 900003 is a Cooking recipe (bit 9 = Cooking in ALL_PROFESSIONS order, mask 512).
ns.filterdb.feed("recipes", { "900002:3100:250:2;900003:3300:75:512;" })
p:Set(filter.empty(), "", 900001)
check("no recipe entry hides the switch", p.recipeBtn:IsShown() == false)
p:Set(filter.empty(), "", 900002)
check(
	"a recipe item shows the switch, off",
	p.recipeBtn:IsShown() == true and p.recipeBtn:GetText() == "Recipe check: Off"
)
p.recipeBtn:Click()
local on = p:GetFilter()
check("On carries the spell and skill", on.recipe.spell == 3100 and on.recipe.skill == 250)
check("On ticks the recipe's profession", on.professions[1] == "Blacksmithing")
p.recipeBtn:Click()
check("Off drops the rule", p:GetFilter().recipe == nil and p.recipeBtn:GetText() == "Recipe check: Off")
p:Set({ specs = {}, professions = { "Blacksmithing" }, recipe = { spell = 9, skill = 1 } }, "", 900002)
check(
	"an override's recipe rule shows On",
	p.recipeBtn:GetText() == "Recipe check: On" and p:GetFilter().recipe.spell == 9
)

-- check: secondary_professions_only_on_recipes
-- On the Cooking recipe the recipe switch ticks Cooking; on a material item no
-- Cooking chip is offered at all (secondary professions are recipe-only).
do
	local recipePanel = panel()
	recipePanel:Set(filter.empty(), "", 900003)
	recipePanel.recipeBtn:Click()
	local cooking = recipePanel:GetFilter()
	local materialPanel = panel()
	materialPanel:Set(filter.empty(), "", 900001)
	check(
		"secondary_professions_only_on_recipes: Cooking via the recipe switch only",
		recipePanel.recipeBtn:IsShown() == true
			and cooking.professions[1] == "Cooking"
			and materialPanel.professions.Cooking == nil
			and materialPanel.recipeBtn:IsShown() == false
	)
end

-- Spec dropdown: hidden with no spec list.
stubSpecs("none")
local hidden = panel()
check("hidden with no spec list", hidden.specDrop:IsShown() == false)

-- A saved filter naming specs survives a hidden dropdown: kept, read back, and named in the summary.
hidden:Set({ specs = { "Warrior:Arms" }, professions = {} }, "")
check("saved spec keys survive a hidden dropdown", hidden:GetFilter().specs[1] == "Warrior:Arms")
check("the dropdown stays hidden with saved spec keys", hidden.specDrop:IsShown() == false)
check("the summary still names the saved spec", hidden.summary.text:find("Warrior Arms", 1, true) ~= nil)
hidden:Set(ns.filter.empty(), "")

-- Hidden with a class-named entry.
stubSpecs("named")
local named = panel()
check("hidden with a class-named entry", named.specDrop:IsShown() == false)

-- Forever traits present: the dropdown shows with the Warrior trees.
S.setTraits({
	trees = { "Arms", "Fury", "Protection" },
	spent = { { 31, 20, 0 }, { 0, 5, 46 } },
	activeGroup = 1,
	numGroups = 2,
	initialized = true,
	configIDs = { 101, 102 },
})
_G.C_SpecializationInfo, _G.GetSpecializationInfoForClassID = nil, nil
local foreverPanel = panel()
check("forever traits show the spec dropdown", foreverPanel.specDrop:IsShown() == true)
foreverPanel.specs.chips[1]:Click()
local foreverArms = false
for _, box in ipairs(foreverPanel.specDrop._menu.boxes) do
	if box.key == "Warrior:Arms" then
		foreverArms = true
	end
end
check("forever dropdown lists Warrior:Arms", foreverArms)
S.clearTraits()

-- Shown with real specs.
stubSpecs("full")
local q = panel()
check("shown with Arms Fury Protection", q.specDrop:IsShown() == true)

-- Select a class and disabled with none selected.
check("Select a class and disabled", q.specDrop.defaultText == "Select a class" and q.specDrop.enabled == false)

-- Selecting Warrior shows All Specs and a Warrior group.
q.specs.chips[1]:Click()
check("selecting Warrior shows All Specs", q.specDrop.defaultText == "All Specs" and q.specDrop.enabled == true)
local hasWarrior, armsLabel = false, nil
for _, box in ipairs(q.specDrop._menu.boxes) do
	if box.key == "Warrior:Arms" then
		hasWarrior, armsLabel = true, box.label
	end
end
check("Warrior group lists Arms", hasWarrior and armsLabel == "Arms")
-- Selecting Mage too shows Arcane Fire Frost.
q.specs.chips[7]:Click()
local mageCount = 0
for _, box in ipairs(q.specDrop._menu.boxes) do
	if box.key:match("^Mage:") then
		mageCount = mageCount + 1
	end
end
check("Mage lists Arcane Fire Frost", mageCount == 3)
-- Deselect Mage again so the narrowing checks see Warrior alone.
q.specs.chips[7]:Click()

-- Checking Arms writes Warrior:Arms and no Warrior:All.
local armsBox = nil
for _, box in ipairs(q.specDrop._menu.boxes) do
	if box.key == "Warrior:Arms" then
		armsBox = box
	end
end
armsBox.onToggle("Warrior:Arms")
check(
	"checking Arms narrows",
	(function()
		local keys = q:GetFilter().specs
		return #keys == 1 and keys[1] == "Warrior:Arms"
	end)()
)
check("dropdown reads the spec name", q.specDrop.defaultText == "Arms")

-- Unchecking restores Warrior:All.
armsBox = nil
for _, box in ipairs(q.specDrop._menu.boxes) do
	if box.key == "Warrior:Arms" then
		armsBox = box
	end
end
armsBox.onToggle("Warrior:Arms")
check(
	"unchecking restores All",
	(function()
		local keys = q:GetFilter().specs
		return #keys == 1 and keys[1] == "Warrior:All"
	end)()
)
check("dropdown reads All Specs", q.specDrop.defaultText == "All Specs")

-- Clearing the Warrior chip removes its keys.
q.specs.chips[1]:Click()
check("clearing chip removes keys", #q:GetFilter().specs == 0)
check(
	"no Warrior group after clear",
	(function()
		for _, box in ipairs(q.specDrop._menu.boxes) do
			if box.key:match("^Warrior:") then
				return false
			end
		end
		return true
	end)()
)

-- Control row slots are columnWidth wide at columns 1, 2, 3.
local col = ns.chipgrid.columnWidth(WIDTH)
local r = panel()
r.specs.chips[1]:Click()
local function slotX(control)
	local _, _, _, x = control:GetPoint(1)
	return x
end
check("dropdown slot width", r.specDrop:GetWidth() == col)
check("Item check slot width", r.collectBtn:GetWidth() == col)
check("slots at columns 1 2 3", slotX(r.specDrop) == 0 and slotX(r.collectBtn) == col + 4)
r:Set(filter.empty(), "", 900002)
check("Recipe slot width", r.recipeBtn:GetWidth() == col and slotX(r.recipeBtn) == 2 * (col + 4))

-- Item check sits in column 1 with no spec list.
stubSpecs("none")
local solo = panel()
check("Item check in column 1 alone", solo.specDrop:IsShown() == false and slotX(solo.collectBtn) == 0)
stubSpecs("full")

-- Issue #6: Item check fits its label in every row composition. The fake widths are the
-- real-client FontString:GetStringWidth numbers from design.md (body, then small).
do
	local MEASURED = {
		["Item check: None"] = { 99.1, 82.6 },
		["Item check: Mount"] = { 106.0, 88.4 },
		["Item check: Toy"] = { 87.6, 73.0 },
		["Item check: Heirloom"] = { 121.1, 100.9 },
		["Item check: Wearable now"] = { 148.3, 123.6 },
	}
	local function btnLabel(btn)
		return btn.Text or (btn.GetFontString and btn:GetFontString()) or btn.label
	end
	local SMALL, PAD, GAP = ns.UIStyle.ROLES.small, ns.UIStyle.BUTTON_PAD or 16, ns.chipgrid.GAP
	local function measured()
		local made = panel()
		local label = btnLabel(made.collectBtn)
		label.SetFontObject = function(self, font)
			self.font = font
		end
		label.GetStringWidth = function(self)
			local m = MEASURED[self.text]
			if not m then
				return #tostring(self.text or "") * 6
			end
			return self.font == SMALL and m[2] or m[1]
		end
		return made
	end
	local function expect(room, text)
		local m = MEASURED[text]
		local small = m[1] > room - 2 * PAD
		return math.min(room, math.max(col, (small and m[2] or m[1]) + 2 * PAD)), small
	end
	-- Four clicks from None visit Mount, Toy, Heirloom, then None again.
	local function checkRow(made, room, where)
		for _ = 1, 4 do
			made.collectBtn:Click()
			local lbl = btnLabel(made.collectBtn)
			local text = lbl.text
			local got = made.collectBtn:GetWidth()
			local labelW = (lbl.font == SMALL) and MEASURED[text][2] or MEASURED[text][1]
			check(where .. " " .. text .. " fits within room", got <= room + 0.01 and got >= col)
			check(where .. " " .. text .. " keeps 16 units clear", got >= room - 0.01 or labelW + 16 <= got + 0.01)
			local widths, count = 0, 0
			if made.specDrop:IsShown() then
				widths, count = widths + made.specDrop:GetWidth(), count + 1
			end
			widths, count = widths + got, count + 1
			if made.recipeBtn:IsShown() then
				widths, count = widths + made.recipeBtn:GetWidth(), count + 1
			end
			check(where .. " " .. text .. " row stays inside the editor", widths + (count - 1) * GAP <= WIDTH + 0.01)
		end
		if made.recipeBtn:IsShown() then
			check(
				where .. " recipe follows item with one gap",
				math.abs(slotX(made.recipeBtn) - (slotX(made.collectBtn) + made.collectBtn:GetWidth() + GAP)) < 0.01
			)
		end
	end
	-- A: dropdown and recipe shown (crowded); B: dropdown only; C: recipe only; D: neither.
	stubSpecs("full")
	local crowded = measured()
	crowded.specs.chips[1]:Click()
	crowded:Set(filter.empty(), "", 900002)
	check("crowded shows both companions", crowded.specDrop:IsShown() and crowded.recipeBtn:IsShown())
	checkRow(crowded, WIDTH - 2 * (col + GAP), "crowded")
	ns.tagpanelRules.layout(crowded)
	local once = crowded.collectBtn:GetWidth()
	ns.tagpanelRules.layout(crowded)
	check("layout twice keeps the width", crowded.collectBtn:GetWidth() == once)
	local backWidth, backFont = crowded.collectBtn:GetWidth(), btnLabel(crowded.collectBtn).font
	for _ = 1, 4 do
		crowded.collectBtn:Click()
	end
	check(
		"a full cycle round-trips width and font",
		crowded.collectBtn:GetWidth() == backWidth and btnLabel(crowded.collectBtn).font == backFont
	)
	local roomy = measured()
	roomy.specs.chips[1]:Click()
	roomy:Set(filter.empty(), "")
	check("dropdown only", roomy.specDrop:IsShown() and not roomy.recipeBtn:IsShown())
	checkRow(roomy, WIDTH - (col + GAP), "dropdown only")
	stubSpecs("none")
	local recipeOnly = measured()
	recipeOnly:Set(filter.empty(), "", 900002)
	check("recipe only", not recipeOnly.specDrop:IsShown() and recipeOnly.recipeBtn:IsShown())
	checkRow(recipeOnly, WIDTH - (col + GAP), "recipe only")
	local alone = measured()
	check("neither companion", not alone.specDrop:IsShown() and not alone.recipeBtn:IsShown())
	checkRow(alone, WIDTH, "alone")
	stubSpecs("full")
end

-- check: every_rule_editable_by_controller
-- A controller-only edit walks every rule without typed text: class chip,
-- profession chip, spec narrowing, Item check cycle, and the recipe switch;
-- the summary line follows each change.
do
	local ctrl = panel()
	ctrl:Set(filter.empty(), "", 900002)
	ctrl.specs.chips[1]:Click() -- Warrior class chip
	ctrl.professions.Mining:Click()
	for _, box in ipairs(ctrl.specDrop._menu.boxes) do
		if box.key == "Warrior:Arms" then
			box.onToggle(box.key)
		end
	end
	ctrl.collectBtn:Click() -- Item check: Mount
	ctrl.recipeBtn:Click() -- Recipe check: On (ticks Blacksmithing)
	local edited = ctrl:GetFilter()
	local function has(list, value)
		for _, entry in ipairs(list) do
			if entry == value then
				return true
			end
		end
		return false
	end
	check(
		"every_rule_editable_by_controller: classes, professions, specs, collect and recipe edit without typing",
		has(edited.specs, "Warrior:Arms")
			and has(edited.professions, "Mining")
			and has(edited.professions, "Blacksmithing")
			and edited.collect == "mount"
			and edited.recipe ~= nil
			and ctrl.summary.text:find("Warrior Arms", 1, true) ~= nil
			and ctrl:GetNote() == ""
	)
end

-- Focus order matches 2.5: class chips, profession chips, dropdown, Item, Recipe, note.
local f = panel()
f.specs.chips[1]:Click()
f:Set(filter.empty(), "", 900002)
local ctrls = ns.tagpanel.controls(f)
check("nine class chips first", ctrls[1] == f.specs.chips[1] and ctrls[9] == f.specs.chips[9])
check("profession chips next", ctrls[10] == f.professions.chips[1] and ctrls[18] == f.professions.chips[9])
check(
	"dropdown then checks then note",
	ctrls[19] == f.specDrop and ctrls[20] == f.collectBtn and ctrls[21] == f.recipeBtn and ctrls[22] == f.note
)

-- Dropdown opens on mouse down/menu toggle when a class is selected.
do
	f:Set({ specs = { "Warrior:All" }, professions = {} }, "")
	check("the dropdown is enabled with a class selected", f.specDrop.enabled == true)
	f.specDrop:SetMenuOpen(true)
	check("SetMenuOpen opens the dropdown menu", f.specDrop:IsMenuOpen() == true)
	f.specDrop:SetMenuOpen(false)
	check("SetMenuOpen closes it", f.specDrop:IsMenuOpen() == false)
end

-- Height equals the constant sum and covers the note bottom.
local step = ns.UIStyle.Size("target") + ns.chipgrid.GAP
local grid = 3 * step - ns.chipgrid.GAP
local expected = 14 + grid + 4 + 10 + 2 + grid + 4 + step + 4 + ns.UIStyle.Size("target")
check("height equals constant sum", ns.tagpanel.height(3) == expected)
local _, rel = f.note:GetPoint(1)
check("note hangs under the control row", rel == f.row)

-- An empty filter says so: open to everyone, Greed off.
stubSpecs("none")
local open = panel()
check("an empty filter reads as open", open.summary.text == "Open to everyone: Greed is off")
open.collectBtn:Click()
check("any rule replaces that line", open.summary.text:find("Item check: Mount", 1, true) ~= nil)
_G.C_SpecializationInfo, _G.GetSpecializationInfoForClassID = nil, nil

S.realPrint("test_tagpanel_rules ok")
