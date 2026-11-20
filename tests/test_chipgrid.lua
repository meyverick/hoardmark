-- test_chipgrid.lua -- shared column width and optional chip state callbacks.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local chipgrid = ns.chipgrid

check("columnWidth(445) == 145", chipgrid.columnWidth(445) == 145)
check("columnWidth(100) == 72", chipgrid.columnWidth(100) == 72)

local host = CreateFrame("Frame", nil, UIParent)
local grid = chipgrid.create(host, {
	{ key = "Warrior:All", label = "Warrior" },
	{ key = "Mage:All", label = "Mage" },
}, { width = 445, rows = 1 })
grid:Paint()
check("default chips start off", grid.chips[1].label.text == "Warrior")
grid.chips[1]:Click()
check("click toggles Class:All", chipgrid.has(grid:GetSelected(), "Warrior:All"))
check("chip draws on", grid.chips[1].label.text == "[x] Warrior")
check("summary unchanged", chipgrid.summary(grid:GetSelected(), "None") == "Warrior")
grid.chips[1]:Click()
check("second click clears", #grid:GetSelected() == 0)

local seen = {}
local custom = chipgrid.create(host, {
	{ key = "Warrior:All", label = "Warrior" },
	{ key = "Warrior:Arms", label = "Arms" },
}, {
	width = 445,
	rows = 1,
	isOn = function(selected, key)
		seen[#seen + 1] = key
		for _, value in ipairs(selected) do
			if value:match("^Warrior:") then
				return true
			end
		end
		return false
	end,
	toggle = function(selected, key)
		local out = {}
		for _, value in ipairs(selected) do
			if value ~= key and value ~= "Warrior:All" then
				out[#out + 1] = value
			end
		end
		out[#out + 1] = key
		table.sort(out)
		return out
	end,
})
custom:SetSelected({ "Warrior:All" })
check("custom isOn draws through", custom.chips[2].label.text == "[x] Arms")
custom.chips[2]:Click()
check("custom toggle draws through", chipgrid.has(custom:GetSelected(), "Warrior:Arms"))
check("custom isOn consulted", #seen > 0)

S.realPrint("test_chipgrid ok")
