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
check("default sort is PR descending", sv.sort.key == "pr" and sv.sort.dir == "desc")
spage.sortColDrop:SelectKey("name")
spage.sortDirDrop:SelectKey("asc")
check("dropdowns sort Raider ascending", sv.sort.key == "name" and sv.sort.dir == "asc")
spage.sortDirDrop:SelectKey("desc")
check("order dropdown flips to descending", sv.sort.dir == "desc")
spage.sortColDrop:SelectKey("ep")
check("column dropdown switches to EP", sv.sort.key == "ep" and sv.sort.dir == "desc")
spage.sortColDrop:SelectKey("pr")
check(
	"headers carry hover and focus overlays",
	spage.colHitep ~= nil and spage.colHitip ~= nil and spage.colHitpr ~= nil
)
spage.colHitep:SetHot(true)
check(
	"EP header explains effort on focus",
	GameTooltip.lines[1] == "Effort Points" and (GameTooltip.lines[2] or ""):find("Higher EP", 1, true) ~= nil
)
spage.colHitep:SetHot(false)
spage.colHitpr:SetHot(true)
check("PR header names the ratio", GameTooltip.lines[1] == "Priority")
spage.colHitpr:SetHot(false)
local srow1 = spage.list:RowForIndex(1)
srow1:Click()
check("row click selects the focused raider", sv.selectedTarget == srow1.target)
insp.epUp:Click()
check(
	"inspector +EP arms inline confirmation without leaving standings",
	tool.active == "standings"
		and ns.standingsConfirm.wrap:IsShown()
		and ns.standingsConfirm.pending.target == srow1.target
		and ns.standingsConfirm.pending.delta == 1
)
insp.cancel:Click()
check("cancel restores idle inspector on standings", tool.active == "standings" and ns.standingsConfirm.pending == nil)
insp.bulkEp:Click()
check("bulk arms inline confirmation", tool.active == "standings" and ns.standingsConfirm.pending.kind == "bulk")
insp.preset2:Click()
insp.confirm:Click()
check(
	"bulk +EP All applied to everyone present inline",
	tool.active == "standings"
		and ns.standingsConfirm.pending == nil
		and ns.session.row("Bob-Realm").ep == 600
		and ns.session.row("Me-Realm").ep == 600
)
insp.sessionReset:Click()
check(
	"session reset arms without an amount stepper",
	ns.standingsConfirm.pending.kind == "session" and insp.amount.shown == false
)
insp.cancel:Click()
insp.stepRow:Step(1)
check("step stepper", ns.mut.getStep() == 110)
ns.mut.setStep(100)
insp.export:Click()
check("export opens the inline envelope sub-page", tool.active == "envelope" and ns.iowindow.window:IsShown())
tool.closeSubpage(true)
ns.draw.open({ id = "1:1", epoch = 1, link = "x", cost = 1, tags = {}, host = true })
sv.refresh()
check(
	"lock banner while a draw is open",
	insp.lock.text:find("locked", 1, true) ~= nil and insp.bulkEp.enabled == false and insp.epUp.enabled == false
)
ns.draw.clear()
check(
	"standings zones: sort dropdowns, header tips, scroll rows, adjust, step, bulk, io",
	(function()
		local zones = sv.zones()
		return #zones == 7
			and zones[1].columns == 4
			and zones[2].columns == 4
			and zones[3].columns == 1
			and zones[4].columns == 4
			and zones[5].columns == 1
			and zones[6].columns == 2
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
	delta = "+1 EP",
	reason = "r",
	epAfter = 1,
	ipAfter = 0,
})
lv.refresh()
S.cursorX, S.cursorY = (S.cursorX or 0) + 10, (S.cursorY or 0) + 10
local lrow1 = lpage.list:RowForIndex(1)
lrow1.scripts.OnEnter(lrow1)
check("log tooltip shows the detail", GameTooltip.lines[2]:find("1:1", 1, true) ~= nil)
check("logs zones", #lv.zones() == 2 and lv.default() ~= nil)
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
		delta = "+1 EP",
		reason = "r",
		epAfter = 1,
		ipAfter = 0,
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

print = S.realPrint
io.write("test_ledger_views ok\n")
