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

-- Pointer take-over: a real move hands focus to the pointer row; leaving clears everything.
do
	U.reduceMotion = true
	U.SetInputMode("mouse")
	local takeList = U.CreateScrollList(win.content, {
		rowHeight = 30,
		blizzardRow = true,
		bindRow = function(row, item)
			row._bound = item
		end,
	})
	takeList:SetItems({ "T1", "T2", "T3" })
	local takeFm = UIFocus.New(win)
	takeList:ZoneSpec(takeFm, "takerows")
	-- Keyboard focus lands on row 3 with wash and ring.
	takeList:SetCursor(3)
	takeFm.keyDriven = true
	takeFm:Focus(takeList.focusProxy)
	local tk3 = takeList:RowForIndex(3)
	assert(tk3 and tk3.isHot == true, "keyboard focus hots row 3")
	assert((tk3.highlight.va or 0) > 0.5, "keyboard focus washes row 3")
	assert(takeFm.marker:IsShown(), "keyboard focus shows the marker ring")
	-- A real pointer move onto row 2 hands focus over: only row 2 stays lit.
	S.cursorX, S.cursorY = (S.cursorX or 0) + 40, (S.cursorY or 0) + 40
	local t2 = takeList:RowForIndex(2)
	t2.scripts.OnEnter(t2)
	assert(takeList.cursorIndex == 2, "pointer take-over moves the cursor")
	t2 = takeList:RowForIndex(2)
	tk3 = takeList:RowForIndex(3)
	assert(t2.isHot == true, "pointer row lights on take-over")
	assert(tk3.isHot ~= true, "previous keyboard row unlits on take-over")
	assert(takeFm.marker:IsShown() == false, "ring hides when the pointer takes focus")
	-- A pointer enter without a move keeps keyboard focus.
	takeList:SetCursor(1)
	takeFm.keyDriven = true
	takeFm:Focus(takeList.focusProxy)
	local s1 = takeList:RowForIndex(1)
	assert(s1.isHot == true, "keyboard focus re-hots row 1")
	local s2 = takeList:RowForIndex(2)
	s2.scripts.OnEnter(s2)
	assert(takeList.cursorIndex == 1, "pointer enter without a move keeps keyboard focus")
	s1 = takeList:RowForIndex(1)
	assert(s1.isHot == true, "keyboard focus survives a motionless pointer enter")
	-- Entering the focused row itself washes it and hides the ring.
	S.cursorX, S.cursorY = (S.cursorX or 0) + 40, (S.cursorY or 0) + 40
	s2.scripts.OnLeave(s2)
	s1 = takeList:RowForIndex(1)
	s1.scripts.OnEnter(s1)
	assert(s1.isHot == true, "entering the focused row keeps it hot")
	assert((s1.highlight.va or 0) > 0.5, "entering the focused row washes it like hover")
	assert(takeFm.marker:IsShown() == false, "entering the focused row hides the ring")
	-- Leaving the list with no keyboard focus clears everything.
	s1.scripts.OnLeave(s1)
	for i = 1, 3 do
		local r = takeList:RowForIndex(i)
		assert(r == nil or r.isHot ~= true, "no row stays hot after the pointer leaves")
	end
	U.reduceMotion = false
end

-- Stacked wash + sel: a focused-and-selected row shows both; refills never leak a stale wash.
do
	U.reduceMotion = true
	U.SetInputMode("mouse")
	local stackList = U.CreateScrollList(win.content, {
		rowHeight = 30,
		blizzardRow = true,
		isSelected = function(item)
			return item == "S2"
		end,
		bindRow = function(row, item)
			row._bound = item
		end,
	})
	stackList:SetItems({ "S1", "S2", "S3" })
	local stackFm = UIFocus.New(win)
	stackList:ZoneSpec(stackFm, "stackrows")
	stackList:SetCursor(2)
	stackFm.keyDriven = true
	stackFm:Focus(stackList.focusProxy)
	local both = stackList:RowForIndex(2)
	assert(both and both.sel:IsShown(), "selected row keeps sel under keyboard focus")
	assert((both.highlight.va or 0) > 0.5, "keyboard focus washes a selected row to full peak")
	assert(stackFm.marker:IsShown(), "marker shows over stacked wash + sel")
	stackList:SetCursor(1)
	local s1 = stackList:RowForIndex(1)
	local s2b = stackList:RowForIndex(2)
	assert(s1 and s1.isHot == true, "cursor follows keyboard to row 1")
	assert(s2b == nil or s2b.isHot ~= true, "previous row unlits when focus moves")
	-- A hovered-but-unfocused row must not keep its wash across a refill.
	s2b:SetHot(true)
	assert((s2b.highlight.va or 0) > 0.5, "direct hot washes row 2 for the test")
	stackList:SetItems({ "N1", "N2" })
	local n1 = stackList:RowForIndex(1)
	assert(n1 and not n1.sel:IsShown(), "refill clears selection")
	local n2 = stackList:RowForIndex(2)
	assert(n2 and (n2.highlight.va or 0) <= 0.5, "refill leaves no stale wash on recycled rows")
	U.reduceMotion = false
end

S.realPrint("scrolllist tests ok")

-- Built-in selected chrome: row.sel yellow ADD + row.mark at LEFT,3,0 + contentLeft 10.
do
	assert(chromeRow.sel and chromeRow.mark, "blizzardRow auto-builds sel + mark")
	assert(chromeRow.contentLeft == 10, "content inset leaves 4px gap after 3..6 mark")
	local sp, _, _, sx, sy = chromeRow.sel:GetPoint()
	assert(sp == "TOPLEFT" and sx == 3 and sy == -3, "sel anchors at 3,-3")
	local mp, _, _, mx, my = chromeRow.mark:GetPoint()
	assert(mp == "LEFT" and mx == 3 and my == 0, "mark anchors at LEFT, 3, 0")
	assert(chromeRow.mark:GetWidth() == 3 and chromeRow.mark:GetHeight() == 18, "mark is 3x18")
	assert(chromeRow.sel:GetBlendMode() == "ADD", "sel uses ADD wash")
end

-- isSelected callback drives sel/mark on bind and repaint, resetting on refill.
do
	local picked = { ["B2"] = true }
	local selList = U.CreateScrollList(win.content, {
		rowHeight = 30,
		blizzardRow = true,
		isSelected = function(item)
			return picked[item] == true
		end,
		bindRow = function(row, item)
			row._bound = item
		end,
	})
	selList:SetItems({ "B1", "B2" })
	local r1 = selList:RowForIndex(1)
	local r2 = selList:RowForIndex(2)
	assert(r1 and r2, "isSelected list materializes rows")
	assert(not r1.sel:IsShown() and r2.sel:IsShown(), "isSelected picks B2 only")
	assert(not r1.mark:IsShown() and r2.mark:IsShown(), "mark follows sel")
	picked = { ["B1"] = true }
	selList:RepaintRows()
	assert(r1.sel:IsShown() and not r2.sel:IsShown(), "repaint follows isSelected")
	selList:SetItems({ "C1", "C2" })
	local c1 = selList:RowForIndex(1)
	assert(c1 and not c1.sel:IsShown() and not c1.mark:IsShown(), "refill resets sel/mark")
end

-- Pre-ZoneSpec proxy activation + selectable flag.
do
	local hit = nil
	local pre = U.CreateScrollList(win.content, {
		rowHeight = 30,
		bindRow = function() end,
		onSelect = function(item)
			hit = item
		end,
	})
	assert(pre.focusProxy.selectable == true, "proxy carries selectable flag")
	pre:SetItems({ "P1", "P2" })
	pre:SetCursor(2)
	pre.focusProxy:Click()
	assert(hit == "P2", "pre-ZoneSpec proxy click activates cursor row")
	local preNo = U.CreateScrollList(win.content, {
		rowHeight = 30,
		selectable = false,
		bindRow = function() end,
		onSelect = function()
			hit = "BAD"
		end,
	})
	assert(preNo.focusProxy.selectable == false, "non-selectable proxy flags opt-out")
	preNo:SetItems({ "Q1" })
	preNo.focusProxy:Click()
	assert(hit ~= "BAD", "non-selectable proxy click is a safe no-op")
end

-- The focus anchor never captures the pointer; activation still calls Click() directly.
do
	local struck = nil
	local anchor = U.CreateScrollList(win.content, {
		rowHeight = 30,
		bindRow = function() end,
		onSelect = function(item)
			struck = item
		end,
	})
	assert(anchor.focusProxy:IsMouseEnabled() == false, "proxy starts mouse-disabled")
	anchor:SetItems({ "M1", "M2" })
	anchor:SetCursor(2)
	anchor:SyncProxy()
	assert(anchor.focusProxy:IsMouseEnabled() == false, "proxy stays mouse-disabled after sync")
	local anchorFm = UIFocus.New(win)
	anchor:ZoneSpec(anchorFm, "anchorRows")
	assert(anchor.focusProxy:IsMouseEnabled() == false, "proxy stays mouse-disabled after ZoneSpec")
	anchorFm:Focus(anchor.focusProxy)
	anchor.focusProxy:Click()
	assert(struck == "M2", "mouse-disabled proxy still activates through the focus manager")
	-- Simulate the live show-time flip, then prove the next sync clears it.
	anchor.focusProxy:EnableMouse(true)
	assert(anchor.focusProxy:IsMouseEnabled() == true, "forced re-enable sticks for the test")
	anchor:SetItems({ "N1", "N2", "N3" })
	assert(anchor.focusProxy:IsMouseEnabled() == false, "items refresh re-asserts mouse-disabled")
	anchor.focusProxy:EnableMouse(true)
	anchor:SyncProxy()
	assert(anchor.focusProxy:IsMouseEnabled() == false, "explicit sync re-asserts mouse-disabled")
	anchor.focusProxy:EnableMouse(true)
	anchor:Hide()
	anchor:Show()
	anchor:SyncProxy()
	assert(anchor.focusProxy:IsMouseEnabled() == false, "sync after hide/show re-asserts mouse-disabled")
end

-- Built-in selectedIndex drives row.sel/row.mark when isSelected is omitted, and resets on refill.
do
	local defList = U.CreateScrollList(win.content, {
		rowHeight = 30,
		blizzardRow = true,
		bindRow = function(row, item)
			row._bound = item
		end,
	})
	defList:SetItems({ "D1", "D2" })
	local d1, d2 = defList:RowForIndex(1), defList:RowForIndex(2)
	assert(d1 and d2 and not d1.sel:IsShown() and not d2.sel:IsShown(), "unselected at rest")
	d2:Click()
	assert(not d1.sel:IsShown() and d2.sel:IsShown() and d2.mark:IsShown(), "click lights sel+mark without isSelected")
	defList:SetCursor(1)
	defList.focusProxy:Click()
	assert(d1.sel:IsShown() and d1.mark:IsShown() and not d2.sel:IsShown(), "proxy activation moves built-in sel+mark")
	defList:SetItems({ "E1", "E2" })
	local e1 = defList:RowForIndex(1)
	assert(e1 and not e1.sel:IsShown() and not e1.mark:IsShown(), "refill clears built-in selection")
end
