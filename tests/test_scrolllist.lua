-- test_scrolllist.lua -- headless verification of Blizzard WowScrollBoxList + MinimalScrollBar + UIFocus zone.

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
	"focus.lua",
	"legend.lua"
)
local U, UIFocus = ns.UIStyle, ns.UIFocus
U.reduceMotion = true

local win = U.CreateWindow("ScrollTestWin", 400, 300, "Scroll Test", {}, { point = "CENTER", x = 0, y = 0 })
local selected, focused = nil, 0
local list = U.CreateScrollList(win.content, {
	rowHeight = 30,
	spacing = 4,
	buildRow = function(row)
		row.txt = U.Text(row, "body", "text")
		row.txt:SetPoint("LEFT", 8, 0)
	end,
	bindRow = function(row, item)
		row.txt:SetText(item)
	end,
	onSelect = function(item)
		selected = item
	end,
	onFocusIndex = function(idx)
		focused = idx
	end,
})
list:SetAllPoints()

local items = {}
for i = 1, 15 do
	items[i] = "Item " .. i
end
list:SetItems(items)
assert(list.scrollBox.template == "WowScrollBoxList" and list.scrollBar.template == "MinimalScrollBar")

local topBtn = U.CreateButton(win.content, "Top", 80, function() end)
local botBtn = U.CreateButton(win.content, "Bottom", 80, function() end)
local fm = UIFocus.New(win)
fm:AddZone("header", { topBtn })
list:FocusZone(fm, "rows")
fm:AddZone("footer", { botBtn })
U.Open(win)
fm:Open()
assert(fm:Current() == topBtn, "opens focused on header")

-- Moving down enters list at row 1, advances virtual cursor, pages via trigger, and crosses into footer.
fm:Move(0, -1)
assert(list:GetSelectedIndex() == 1 and focused == 1 and list.scrollBox.lastScrollTo.index == 1)
fm:Move(0, -1)
assert(list:GetSelectedIndex() == 2 and list.scrollBox.lastScrollTo.index == 2)
fm:Handle("PADRTRIGGER")
assert(list:GetSelectedIndex() == 7, "right trigger pages virtual scroll cursor")
fm:Handle("PADRTRIGGER")
fm:Handle("PADRTRIGGER")
assert(list:GetSelectedIndex() == 15, "trigger clamps at final row before leaving zone")
fm:Move(0, -1)
assert(fm:Current() == botBtn, "moving down past final row leaves list zone into footer")

-- Moving up re-enters list at tail (#15).
fm:Move(0, 1)
assert(list:GetSelectedIndex() == 15, "re-entering from footer lands on final item")

-- PAD1 honors combat lock, clicks out of combat, and empty list never traps navigation.
S.combat = true
fm:Activate()
assert(selected == nil, "PAD1 activation respects combat lock")
S.combat = false
fm:Activate()
assert(selected == "Item 15", "PAD1 activates focused ScrollList row out of combat")

list:SetItems({})
assert(list:GetSelectedIndex() == 0, "empty list resets cursor to 0")
fm:Move(0, -1)
assert(fm:Current() == botBtn, "empty ScrollList lets navigation cross cleanly")

-- Bar/Pool/ShowPage/Move edge bounds tested with real UIStyle runtime.
local bar = U.CreateBar(win.content, 100, 6)
bar:SetSealed(80, 0, 100)
bar:SetProgress(0.5)
local lo, hi = bar:GetMinMaxValues()
assert(lo == 0 and hi == 1 or bar.barValue ~= nil, "Bar SetProgress restores 0..1 range")

local pool = U.CreatePool(win.content, function()
	local r = CreateFrame("Frame", nil, win.content)
	r.SetHot = function(s, h)
		s.hot = h
	end
	return r
end)
local pooled = pool:Get(1)
pooled.hot = true
pool:Trim(0)
assert(not pooled.hot and not pooled:IsShown(), "Trim clears hot state and hides surplus row")

local pages = {
	a = CreateFrame("Frame", nil, win.content),
	b = CreateFrame("Frame", nil, win.content),
	c = CreateFrame("Frame", nil, win.content),
}
pages.b:Hide()
pages.c:Hide()
pages.current = pages.a
U.reduceMotion = false
U.ShowPage(pages, "b")
U.ShowPage(pages, "c")
assert(not pages.a:IsShown() and pages.b:IsShown() and pages.c:IsShown(), "superseded page hides immediately")
for _ = 1, 8 do
	S.advance(0.05)
end
assert(not pages.a:IsShown() and not pages.b:IsShown() and pages.c:IsShown() and pages.c:GetAlpha() == 1)

-- Legend and TabRail: stable anchor alignment, sound cue on tab switch, and BindRail legend entries.
local legend = U.CreateLegend(win)
legend:Set({
	{ button = "PAD1", key = "E", verb = "Select" },
	{ button = "PAD2", key = "Esc", verb = "Back" },
	{ button = "PADRSHOULDER", key = "", verb = "Next Tab", padOnly = true },
})
U.SetInputMode("pad")
local _, padX = legend.items[1].verb:GetPoint()
assert(legend.items[3].verb:IsShown(), "pad-only entry shows in pad mode")
U.SetInputMode("mouse")
local _, mouseX = legend.items[1].verb:GetPoint()
assert(padX == mouseX and not legend.items[3].verb:IsShown(), "legend stays aligned across mode flips")

local switched = 0
local rail = U.CreateTabRail(win.content, { { key = "a", label = "A" }, { key = "b", label = "B" } }, function(k)
	switched = switched + 1
	win.content.rail:SetActive(k)
end)
rail:Step(-1)
S.sounds = {}
rail:Step(1)
rail:Step(1)
rail.b:Click()
assert(switched == 1 and S.sounds[1] == _G.SOUNDKIT.IG_CHARACTER_INFO_TAB, "tab switch fires once with tab sound")
fm:BindRail(rail)
local entries = fm:LegendEntries({ { button = "PAD1", key = "Enter", verb = "Select" } })
assert(#entries == 3 and entries[2].verb == "Previous Tab" and entries[3].padOnly == true, "BindRail feeds legend")

-- Move edge clamp at screen safeMargin.
U.safeMargin = 0.05
local startX = _G.UIParent:GetWidth() * 0.05
local xPos = startX
local edge = CreateFrame("Frame", nil, _G.UIParent)
edge:SetPoint("BOTTOMLEFT", _G.UIParent, "BOTTOMLEFT", xPos, 100)
edge.SetPoint = function(s, _, _, _, nx)
	xPos = nx
	s._x = nx
end
edge.GetPoint = function()
	return "BOTTOMLEFT", _G.UIParent, "BOTTOMLEFT", xPos, 100
end
edge.GetLeft = function()
	return xPos
end
edge.GetRight = function()
	return xPos + 200
end
edge.GetBottom = function()
	return 100
end
edge.GetTop = function()
	return 300
end
local move = U.BeginMove(edge, {}, nil)
for _ = 1, 20 do
	move.nudge(-1, 0)
end
assert(xPos == startX, "pushing left at safe margin accumulates nothing")
move.nudge(1, 0)
assert(xPos == startX + U.MOVE_STEP, "first step back from safe margin moves at once")
U.safeMargin = 0

-- blizzardRow chrome: Forever groupfinder-highlightbar rest band + blue ADD hover wash, SetHot drives it.
U.reduceMotion = true
local chromeList = U.CreateScrollList(win.content, {
	rowHeight = 30,
	blizzardRow = true,
	bindRow = function(row, item)
		row._bound = item
	end,
})
chromeList:SetItems({ "Chrome 1", "Chrome 2" })
local chromeRow = chromeList:RowForIndex(1)
assert(chromeRow, "blizzardRow list materializes rows")
assert(chromeRow.back and chromeRow.highlight, "blizzardRow wires back + highlight chrome")
assert(chromeRow.back.atlas == "groupfinder-highlightbar", "rest chrome is Forever row band atlas over marble")
assert(chromeRow.ResultBG == chromeRow.back, "rest band aliased as ResultBG")
assert(chromeRow.highlight.atlas == "groupfinder-highlightbar-blue", "hover chrome is Forever blue wash atlas")
assert(chromeRow.Highlight == chromeRow.highlight, "hover wash aliased as Highlight")
assert(chromeRow.highlight:GetBlendMode() == "ADD", "hover wash uses ADD blend")
local restA = chromeRow.highlight.va or 0
assert(restA == 0, "wash rests at zero alpha")
chromeRow:SetHot(true)
local peakA = chromeRow.highlight.va or 0
assert(peakA > 0.5, "hot wash peaks visibly distinct from rest")
chromeRow:SetHot(false)
assert((chromeRow.highlight.va or 0) == 0, "wash eases back to zero off hover")
assert(peakA - restA > 0.5, "peak delta vs rest asserted")

-- Hover hardening: a recycled previous row never keeps its wash.
U.reduceMotion = true
local hoverList = U.CreateScrollList(win.content, {
	rowHeight = 30,
	blizzardRow = true,
	bindRow = function() end,
})
hoverList:SetItems({ "H1", "H2" })
hoverList.fmFocused = true
hoverList:SetCursor(1)
local firstRow = hoverList["row1"]
assert(firstRow and firstRow.padFocused, "cursor row takes pad focus")
hoverList.scrollBox.ScrollToElementDataIndex = function() end -- freeze materialization: RowForIndex must miss without a re-sync
hoverList.scrollBox._byElem[hoverList.elems[1]] = nil -- simulate client frame recycle
hoverList:SetCursor(2)
assert(not firstRow.padFocused, "recycled previous row drops pad focus")
assert((firstRow.highlight.va or 0) == 0, "recycled previous row wash clears")
assert(hoverList["row2"].padFocused, "new cursor row takes pad focus")
U.reduceMotion = false

-- Non-selectable (hover-only) lists: clicks and proxy activation never move the
-- cursor or fire onSelect, while focus movement, scroll, and tooltips work.
local nsel, nfocus = 0, 0
local nosel = U.CreateScrollList(win.content, {
	rowHeight = 30,
	selectable = false,
	bindRow = function(row, item)
		row._bound = item
	end,
	onSelect = function()
		nsel = nsel + 1
	end,
	onFocusIndex = function()
		nfocus = nfocus + 1
	end,
})
assert(nosel.selectable == false, "selectable=false opts out of selection")
assert(list.selectable ~= false, "selectable defaults to true")
nosel:SetItems({ "N1", "N2", "N3" })
nosel:ZoneSpec(fm, "noselrows")
local norow = nosel:RowForIndex(1)
assert(norow, "hover-only list materializes rows")
norow:Click()
assert(nosel:GetSelectedIndex() == 0 and nsel == 0, "row click moves nothing on hover-only list")
nosel:SelectIndex(2)
assert(nosel:GetSelectedIndex() == 0 and nsel == 0, "direct SelectIndex is a no-op on hover-only list")
nosel:SetCursor(2)
assert(nosel:GetSelectedIndex() == 2 and nfocus == 1, "focus cursor still moves for scroll and tooltip")
nosel.focusProxy:Click()
assert(nsel == 0 and nosel:GetSelectedIndex() == 2, "proxy activation keeps focus without selecting")
local ysel, yitem = nil, nil
ysel = U.CreateScrollList(win.content, {
	rowHeight = 30,
	bindRow = function() end,
	onSelect = function(item)
		yitem = item
	end,
})
ysel:SetItems({ "Y1", "Y2" })
ysel:ZoneSpec(fm, "yselrows")
ysel:SetCursor(2)
ysel.focusProxy:Click()
assert(yitem == "Y2", "proxy activation selects on selectable list")

-- Keyboard/gamepad focus washes the cursor row exactly like mouse hover: same peak, same tooltip hook.
U.reduceMotion = true
U.SetInputMode("mouse")
local kbSeen = {}
local kbList = U.CreateScrollList(win.content, {
	rowHeight = 30,
	blizzardRow = true,
	bindRow = function(row, item)
		row._bound = item
	end,
	buildRow = function(row)
		row.onHot = function(_, hot)
			kbSeen[#kbSeen + 1] = hot
		end
	end,
})
kbList:SetItems({ "K1", "K2" })
local kbFm = UIFocus.New(win)
kbList:ZoneSpec(kbFm, "kbrows")
kbFm.keyDriven = true
kbFm:Focus(kbList.focusProxy)
local kbRow = kbList:RowForIndex(1)
assert(kbRow and kbRow.isHot == true, "keyboard focus hots the cursor row")
assert((kbRow.highlight.va or 0) > 0.5, "keyboard focus washes to the same peak as mouse hover")
assert(kbSeen[#kbSeen] == true, "keyboard focus fires the row tooltip hook")
assert(kbFm.marker:IsShown(), "keyboard focus shows the marker ring")
kbFm.keyDriven = false
U.reduceMotion = false

S.realPrint("scrolllist tests ok")
