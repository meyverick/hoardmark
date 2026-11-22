-- test_ledger_views.lua -- Standings sorting/adjustments/locks and Logs live/archive/filters/scrolling.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 0, nil }
S.classes = { player = "WARRIOR", party1 = "MAGE", party2 = "PRIEST" }
S.login()
local tool = ns.tool

-- Standings: sorting, WowScrollBoxList rows, split-pane right inspector, locks and non-host 1-pane view.
tool.open("standings")
local sv, spage, insp = ns.standingsView, ns.standingsView.page, ns.standingsInspector
check("three active", spage.count.text == "3 Active" and #spage.list.items == 3)
check(
	"session start header shown",
	spage.sessionStart ~= nil and spage.sessionStart.text:find("Session started", 1, true) ~= nil
)
check("default sort is Tickets descending", sv.sort.key == "tickets" and sv.sort.dir == "desc")
spage.sortColDrop:SelectKey("name")
spage.sortDirDrop:SelectKey("asc")
check("dropdowns sort Raider ascending", sv.sort.key == "name" and sv.sort.dir == "asc")
spage.sortDirDrop:SelectKey("desc")
check("order dropdown flips to descending", sv.sort.dir == "desc")
spage.sortColDrop:SelectKey("ip")
check("column dropdown switches to IP", sv.sort.key == "ip" and sv.sort.dir == "desc")
spage.sortColDrop:SelectKey("tickets")
check(
	"headers carry hover and focus overlays",
	spage.colHitep == nil
		and spage.colHitpr == nil
		and spage.colHitip ~= nil
		and spage.colHittickets ~= nil
		and spage.colHitilvl ~= nil
)
spage.colHitip:SetHot(true)
check(
	"IP header explains competition charge on focus",
	GameTooltip.lines[1] == "Item Points" and (GameTooltip.lines[2] or ""):find("competition", 1, true) ~= nil
)
spage.colHitip:SetHot(false)
spage.colHittickets:SetHot(true)
check(
	"Tickets header explains halving rule on focus",
	GameTooltip.lines[1] == "Need Tickets" and (GameTooltip.lines[2] or ""):find("50 IP halves", 1, true) ~= nil
)
spage.colHittickets:SetHot(false)
local srow1 = spage.list:RowForIndex(1)
local pickedTarget = srow1.target
srow1:Click()
check("row click selects the focused raider", sv.selectedTarget == pickedTarget)
local pickedRow = spage.list:RowForIndex(1)
check("selected standings row shows yellow wash", pickedRow.sel ~= nil and pickedRow.sel:IsShown())
check(
	"selected standings wash is Forever yellow atlas",
	pickedRow.sel.atlas == "groupfinder-highlightbar-yellow" and pickedRow.sel:GetBlendMode() == "ADD"
)
check("selected standings row shows mark", pickedRow.mark ~= nil and pickedRow.mark:IsShown())
local srow2 = spage.list:RowForIndex(2)
srow2:Click()
check("second click moves selection", sv.selectedTarget == srow2.target)
check("previous standings row drops yellow wash", not spage.list:RowForIndex(1).sel:IsShown())
check("previous standings row drops mark", not spage.list:RowForIndex(1).mark:IsShown())
check("new standings row gains yellow wash", spage.list:RowForIndex(2).sel:IsShown())
spage.list:RowForIndex(1):Click()
check("selection restored to first row for inspector", sv.selectedTarget == pickedTarget)
insp.ipUp:Click()
check(
	"inspector +IP arms inline confirmation without leaving standings",
	tool.active == "standings"
		and ns.standingsConfirm.wrap:IsShown()
		and ns.standingsConfirm.pending.target == pickedTarget
		and ns.standingsConfirm.pending.delta == 1
)
insp.preset1:Click()
insp.confirm:Click()
check(
	"adjust +IP applied to selected raider inline",
	tool.active == "standings" and ns.standingsConfirm.pending == nil and ns.session.row(pickedTarget).ip == 100
)
insp.newSession:Click()
check(
	"new session arms without an amount stepper",
	ns.standingsConfirm.pending.kind == "session" and insp.amount.shown == false
)
insp.preset1:Click()
_G.GetServerTime = function()
	return 7200
end
insp.confirm:Click()
_G.GetServerTime = nil
check(
	"new session zeroes balances and updates session start",
	ns.session.row(pickedTarget).ip == 0 and ns.session.sessionStart() == 7200
)
insp.stepRow:Step(1)
check("step stepper", ns.mut.getStep() == 110)
ns.mut.setStep(100)
insp.export:Click()
check("export opens the inline envelope sub-page", tool.active == "envelope" and ns.iowindow.window:IsShown())
tool.closeSubpage(true)
ns.draw.open({ id = "1:1", epoch = 1, link = "x", filter = ns.filter.empty(), host = true })
sv.refresh()
check(
	"lock banner while a draw is open",
	insp.lock.text:find("locked", 1, true) ~= nil and insp.newSession.enabled == false and insp.ipUp.enabled == false
)
ns.draw.clear()
check(
	"standings zones: sort dropdowns, header tips, scroll rows, adjust, step, session, io",
	(function()
		local zones = sv.zones()
		return #zones == 7
			and zones[1].columns == 4
			and zones[2].columns == 3
			and zones[3].columns == 1
			and zones[4].columns == 2
			and zones[5].columns == 1
			and zones[6].columns == 1
			and zones[7].columns == 2
	end)()
)
S.lootMethod = { 2, 1, nil }
sv.refresh()
check(
	"non-host collapses to 1-pane standings without inspector panes",
	spage.leftPane.shown == false and spage.rightPane.shown == false and #sv.zones() == 3
)
check("non-host legend is empty", #sv.legend() == 0)
S.lootMethod = { 2, 0, nil }
sv.refresh()
check(
	"host legend names stepping, scroll, and sync",
	#sv.legend() == 2 and sv.legend()[2].verb == "Sync, Verify selected"
)
S.combat = true
local sentBefore = #S.sent
spage.syncBtn:Click()
check("sync refused in combat", #S.sent == sentBefore)
spage.verifyBtn:Click()
check("verify refused in combat", #S.sent == sentBefore)
S.combat = false
spage.syncBtn:Click()
check("sync pulls outside combat", #S.sent == sentBefore + 1 and S.sent[#S.sent].text:find("REQILVL", 1, true) ~= nil)
spage.verifyBtn:Click()
check("verify pulls outside combat", #S.sent == sentBefore + 2 and S.sent[#S.sent].text:find("REQVER", 1, true) ~= nil)

-- Logs: live and archive modes, PAD3 filter cycle, empty text, focus.
tool.open("logs")
local lv, lpage = ns.logsView, ns.logsView.page
lv.filterIndex = 1
ns.logs.clear()
lv.refresh()
check("empty log text", lpage.count.text == "0 Entries" and lpage.empty.text == "No log entries yet.")
lpage.archive:Click()
check(
	"archive empty text",
	lpage.empty.text:find("No archived history", 1, true) ~= nil and lpage.archive.enabled == false
)
ns.logs.setHistory({
	{ epoch = 1, seq = 1, category = "award", target = "Bob-Realm", delta = "+5 IP", reason = "x", actor = "Me-Realm" },
})
lv.refresh()
check("archive rows show history", lpage.count.text == "1 Entry")
lpage.live:Click()
ns.logs.append({
	epoch = 1,
	seq = 1,
	time = 0,
	category = "adjust",
	actor = "Me",
	target = "Bob-Realm",
	delta = "+10 IP",
	reason = "r",
	ipAfter = 10,
})
lv.refresh()
S.cursorX, S.cursorY = (S.cursorX or 0) + 10, (S.cursorY or 0) + 10
local lrow1 = lpage.list:RowForIndex(1)
lrow1.scripts.OnEnter(lrow1)
check("log tooltip shows the detail", GameTooltip.lines[2]:find("1:1", 1, true) ~= nil)
check("logs zones", #lv.zones() == 2 and lv.default() ~= nil)
check("logs list is hover-only", lpage.list.selectable == false)
local logCursor = lpage.list:GetSelectedIndex()
lrow1:Click()
check("log row click moves no cursor", lpage.list:GetSelectedIndex() == logCursor)
lpage.list:SelectIndex(1)
check("direct select is a no-op on logs", lpage.list:GetSelectedIndex() == logCursor)
lpage.list.focusProxy:Click()
check("log proxy activation keeps focus without selecting", lpage.list:GetSelectedIndex() == logCursor)
check("log rows carry no selected overlay", lrow1.sel == nil and lrow1.mark == nil)
-- Logs Filter is controller-only so mouse mode never renders a blank key gap.
local logFm = ns.toolfocus.managers.logs
check("logs PAD3 Filter is padOnly", logFm.binds["PAD3"] ~= nil and logFm.binds["PAD3"].padOnly == true)
-- Focusing the non-selectable log list omits PAD1 Select from the footer legend.
ns.toolfocus.rebuild("logs")
local lfm = ns.toolfocus.fm
lfm:Focus(lpage.list.focusProxy)
local entries = ns.toolfocus.legendEntries()
local hasSelect = false
for _, e in ipairs(entries) do
	if e.button == "PAD1" then
		hasSelect = true
	end
end
check("logs focus omits PAD1 Select", hasSelect == false)
lrow1:SetHot(true)
for _ = 1, 8 do
	S.advance(0.05)
end
check("log hover wash still eases in", (lrow1.highlight.va or 0) > 0.5)
lrow1:SetHot(false)
check(
	"filter button cycles categories and filters rows",
	(function()
		local seen = lv.cycleFilter()
		return seen == "award"
			and lpage.count.text == "0 Entries"
			and lv.cycleFilter() == "adjust"
			and lpage.count.text == "1 Entry"
	end)()
)
lv.filterIndex = 1
lv.refresh()

-- Controller ScrollList stepping across long log history.
for index = 1, 40 do
	ns.logs.append({
		epoch = 2,
		seq = index,
		time = 0,
		category = "adjust",
		actor = "Me",
		target = "Bob-Realm",
		delta = "+10 IP",
		reason = "r",
		ipAfter = 10,
	})
end
lv.refresh()
check("long list holds all 41 entries in ScrollList", #lpage.list.items == 41)
local fm = ns.toolfocus.managers.logs
ns.toolfocus.rebuild("logs")
fm:Open()
fm:Focus(lpage.list.focusProxy)
fm:Move(0, -1)
check("controller Down steps log ScrollList cursor", lpage.list:GetSelectedIndex() == 2)
fm:Move(0, 1)
check("controller Up steps log ScrollList cursor back", lpage.list:GetSelectedIndex() == 1)
-- Keyboard focus washes a log row like hover, with marker, and selects nothing.
do
	local kbfm = ns.toolfocus.managers.logs
	local kbCursor = lpage.list:GetSelectedIndex()
	kbfm.keyDriven = true
	kbfm:Focus(lpage.list.focusProxy)
	local kbRow = lpage.list:RowForIndex(lpage.list:GetSelectedIndex())
	for _ = 1, 8 do
		S.advance(0.05)
	end
	check(kbRow and kbRow.isHot == true, "keyboard focus hots a log row")
	check(kbRow and (kbRow.highlight.va or 0) > 0.5, "keyboard focus washes a log row like hover")
	check(kbfm.marker:IsShown(), "keyboard focus shows the marker on logs")
	check(lpage.list:GetSelectedIndex() == kbCursor, "keyboard focus keeps logs unselected")
end

print = S.realPrint
io.write("test_ledger_views ok\n")
