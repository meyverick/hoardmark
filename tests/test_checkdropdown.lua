-- test_checkdropdown.lua -- checkbox dropdown groups, checks, toggles and combat guard.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local UIStyle = ns.UIStyle

local selected = { ["Warrior:Arms"] = true }
local toggled = {}
local function groups()
	return {
		{
			title = "Warrior",
			items = { { key = "Warrior:Arms", label = "Arms" }, { key = "Warrior:Fury", label = "Fury" } },
		},
		{ title = "Mage", items = { { key = "Mage:Fire", label = "Fire" } } },
	}
end

local host = CreateFrame("Frame", nil, UIParent)
local dd = UIStyle.CreateCheckDropdown(host, 145, {
	groups = groups,
	isChecked = function(key)
		return selected[key] == true
	end,
	onToggle = function(key)
		toggled[#toggled + 1] = key
		if selected[key] then
			selected[key] = nil
		else
			selected[key] = true
		end
	end,
	defaultText = function()
		local count = 0
		for _ in pairs(selected) do
			count = count + 1
		end
		if count == 0 then
			return "Select a class"
		elseif count == 1 then
			return "1 Spec"
		end
		return count .. " Specs"
	end,
})

check("shows default text", dd.defaultText == "1 Spec")
local menu = dd._menu
check("two titles", #menu.titles == 2 and menu.titles[1] == "Warrior" and menu.titles[2] == "Mage")
check("three checkboxes", #menu.boxes == 3)
check(
	"labels per group",
	menu.boxes[1].label == "Arms" and menu.boxes[2].label == "Fury" and menu.boxes[3].label == "Fire"
)
check("keys per group", menu.boxes[1].key == "Warrior:Arms" and menu.boxes[3].key == "Mage:Fire")
check(
	"isChecked read through",
	menu.boxes[1].isChecked("Warrior:Arms") == true and menu.boxes[2].isChecked("Warrior:Fury") == false
)
check("selection ignored", menu.boxes[1].ignored == true and menu.boxes[2].ignored == true)

menu.boxes[2].onToggle("Warrior:Fury")
check("toggle calls onToggle", #toggled == 1 and toggled[1] == "Warrior:Fury")
check("toggle refreshes text", dd.defaultText == "2 Specs")

S.combat = true
menu.boxes[3].onToggle("Mage:Fire")
check("combat refuses toggle", #toggled == 1 and selected["Mage:Fire"] == nil)
S.combat = false

dd:Refresh()
check("refresh keeps text", dd.defaultText == "2 Specs" and #dd._menu.boxes == 3)

-- The label is painted through OverrideText, and an open menu is never rebuilt under the player.
check("label painted through OverrideText", dd.overridden == true)
local rebuilds, inner = 0, dd.GenerateMenu
dd.GenerateMenu = function(self)
	rebuilds = rebuilds + 1
	return inner(self)
end
dd:SetMenuOpen(true)
dd._menu.boxes[2].onToggle("Warrior:Fury")
check("a toggle in an open menu repaints the label", dd.defaultText == "1 Spec")
check("a toggle in an open menu does not rebuild it", rebuilds == 0)
dd:Refresh()
check("refresh with the menu open does not rebuild it", rebuilds == 0)
dd:SetMenuOpen(false)
dd:Refresh()
check("refresh with the menu closed rebuilds it", rebuilds == 1)

S.realPrint("test_checkdropdown ok")
