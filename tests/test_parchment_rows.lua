-- test_parchment_rows.lua -- Forever parchment rest + blue hover wash survive pooled refills.
local S = assert(loadfile("tests/stub.lua"))()
local ns = S.load(
	"core.lua",
	"style.lua",
	"motion.lua",
	"palette.lua",
	"layout.lua",
	"widgets.lua",
	"widgets_more.lua",
	"scrolllist.lua",
	"standings_rows.lua",
	"focus.lua",
	"legend.lua"
)
local U = ns.UIStyle
U.reduceMotion = true

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

-- Generic blizzardRow chrome pool-reuse: atlas + ADD blend survive refills and SetHot cycles.
local win = U.CreateWindow("ParchmentTestWin", 400, 300, "Parchment Test", {}, { point = "CENTER", x = 0, y = 0 })
local fills = 0
local list = U.CreateScrollList(win.content, {
	rowHeight = 30,
	blizzardRow = true,
	bindRow = function(row, item)
		fills = fills + 1
		row._bound = item
		if row.ResultBG then
			row.ResultBG:Show()
		end
		if row.Highlight then
			row.Highlight:Show()
		end
	end,
})
list:SetItems({ "Row 1", "Row 2", "Row 3" })
local row = list:RowForIndex(1)
check("blizzardRow materializes pooled row", row ~= nil)
check("rest band is Forever parchment atlas", row.back.atlas == "groupfinder-highlightbar")
check("rest band aliased as ResultBG", row.ResultBG == row.back)
check("hover wash is Forever blue atlas", row.highlight.atlas == "groupfinder-highlightbar-blue")
check("hover wash aliased as Highlight", row.Highlight == row.highlight)
check("hover wash uses ADD blend", row.highlight:GetBlendMode() == "ADD")
check("wash rests transparent", (row.highlight.va or 0) == 0)
row:SetHot(true)
local peak = row.highlight.va or 0
check("hot wash peaks visibly distinct from rest", peak > 0.5)
row:SetHot(false)
check("wash eases back to zero off hover", (row.highlight.va or 0) == 0)

-- Pooled refill: same chrome objects keep atlas + blend across fills.
local fillsBefore = fills
list:SetItems({ "Row A", "Row B" })
list:RepaintRows()
local row2 = list:RowForIndex(1)
check("refill reuses pooled row chrome", row2 ~= nil and row2.back ~= nil and row2.highlight ~= nil)
check("rest atlas survives refill", row2.back.atlas == "groupfinder-highlightbar")
check("hover atlas survives refill", row2.highlight.atlas == "groupfinder-highlightbar-blue")
check("ADD blend survives refill", row2.highlight:GetBlendMode() == "ADD")
check("bindRow ran on refill", fills > fillsBefore)
row2:SetHot(true)
check("refilled row still peaks on hot", (row2.highlight.va or 0) > 0.5)
row2:SetHot(false)
check("refilled row still rests at zero", (row2.highlight.va or 0) == 0)

-- Standings rows: no opaque BACKGROUND rest fill, ARTWORK accents kept, chrome reset each fill.
ns.bareName = ns.bareName or function(full)
	return full or ""
end
ns.senderToken = function()
	return nil
end
ns.session = ns.session or {}
ns.session.PR_BASE = ns.session.PR_BASE or 100
local srow = U.CreateScrollList(win.content, {
	rowHeight = 30,
	blizzardRow = true,
	buildRow = ns.standingsRows.buildRow,
	bindRow = function(r, item)
		ns.standingsRows.bindRow(r, item, nil, 320)
		if r.ResultBG then
			r.ResultBG:Show()
		end
		if r.Highlight then
			r.Highlight:Show()
		end
	end,
})
srow:SetItems({ { name = "Alice-Realm", ep = 600, ip = 100, pr = 3.0 } })
local sbuilt = srow:RowForIndex(1)
check("standings pooled row builds", sbuilt ~= nil)
check("standings has no opaque BACKGROUND select fill", sbuilt.selectFill == nil)
check("standings keeps ARTWORK mark accent", sbuilt.mark ~= nil)
check("standings keeps role icon slot", sbuilt.roleIcon ~= nil)
check("standings rest chrome survives buildRow", sbuilt.back.atlas == "groupfinder-highlightbar")
check("standings hover chrome survives buildRow", sbuilt.highlight.atlas == "groupfinder-highlightbar-blue")
sbuilt:SetHot(true)
check("standings blue washes on SetHot(true)", (sbuilt.highlight.va or 0) > 0.5)
sbuilt:SetHot(false)
check("standings rest shows marble band at zero wash", (sbuilt.highlight.va or 0) == 0)

-- Logs lines: same rest/hover recipe, 2px ARTWORK band above rest and below HIGHLIGHT.
local full = S.fullLoad()
S.setGroup({ "Alice", "Bob" })
S.login()
full.tool.open("logs")
local lv, lpage = full.logsView, full.logsView.page
lv.filterIndex = 1
full.logs.clear()
full.logs.append({
	epoch = 2,
	seq = 1,
	time = 0,
	category = "award",
	actor = "Me-Realm",
	target = "Bob-Realm",
	delta = "+5 IP",
	reason = "Blade of Eternal Darkness",
	epAfter = 600,
	ipAfter = 100,
})
lv.refresh()
full.UIStyle.reduceMotion = true
local lrow = lpage.list:RowForIndex(1)
check("logs pooled row builds", lrow ~= nil)
check("logs rest band is Forever parchment atlas", lrow.back.atlas == "groupfinder-highlightbar")
check("logs hover wash is Forever blue atlas", lrow.highlight.atlas == "groupfinder-highlightbar-blue")
check("logs hover wash uses ADD blend", lrow.highlight:GetBlendMode() == "ADD")
check("logs keeps 2px ARTWORK band marker", lrow.band ~= nil and lrow.band:IsShown())
check("logs keeps band text readable", lrow.text ~= nil and lrow.text:IsShown())
lrow:SetHot(true)
check("logs blue washes on SetHot(true)", (lrow.highlight.va or 0) > 0.5)
check("logs band text stays shown under wash", lrow.band:IsShown() and lrow.text:IsShown())
lrow:SetHot(false)
check("logs rest shows marble band at zero wash", (lrow.highlight.va or 0) == 0)
full.UIStyle.reduceMotion = false

U.reduceMotion = false
S.realPrint("parchment rows tests ok")
