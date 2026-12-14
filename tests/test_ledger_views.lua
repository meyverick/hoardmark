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
spage.colHitip:GetScript("OnEnter")(spage.colHitip)
check(
	"IP header explains competition charge on focus",
	GameTooltip.lines[1] == "Item Points" and (GameTooltip.lines[2] or ""):find("competition", 1, true) ~= nil
)
spage.colHitip:GetScript("OnLeave")(spage.colHitip)
spage.colHittickets:GetScript("OnEnter")(spage.colHittickets)
check(
	"Tickets header explains halving rule on focus",
	GameTooltip.lines[1] == "Need Tickets" and (GameTooltip.lines[2] or ""):find("50 IP halves", 1, true) ~= nil
)
spage.colHittickets:GetScript("OnLeave")(spage.colHittickets)
local srow1 = spage.list:RowForIndex(1)
local pickedTarget = srow1.target
srow1:Click()
check("row click selects the focused raider", sv.selectedTarget == pickedTarget)
local pickedRow = spage.list:RowForIndex(1)
check("selected standings row shows highlight", pickedRow.sel ~= nil and pickedRow.sel:IsShown())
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
	"inspector +IP arms inline confirmation without leaving standings and keeps MKB focus dormant",
	tool.active == "standings"
		and ns.standingsConfirm.wrap:IsShown()
		and ns.standingsConfirm.pending.target == pickedTarget
		and ns.standingsConfirm.pending.delta == 1
		and ns.toolfocus.fm:Current() == nil
		and not ns.toolfocus.fm.ring:IsShown()
)
do
	S.padDevice = 1
	S.inputStyle = 1
	ns.toolfocus.fm:SetListening(true)
	ns.standingsConfirm.cancel(true)
	insp.ipUp:Click()
	check(
		"inspector +IP focuses amount holder and lights ring when Gamepad UI is active",
		ns.toolfocus.fm:Current() == insp.amount.holder and ns.toolfocus.fm.ring:IsShown()
	)
	ns.toolfocus.fm:SetListening(false)
	S.padDevice = -1
	S.inputStyle = nil
end
check(
	"standings header title and inspector title wear titleYellow (not white fallback)",
	spage.header.title.colour[1] == ns.UIStyle.T.titleYellow[1]
		and spage.header.title.colour[3] == ns.UIStyle.T.titleYellow[3]
		and insp.title.colour[1] == ns.UIStyle.T.titleYellow[1]
		and insp.title.colour[3] == ns.UIStyle.T.titleYellow[3]
)
do
	local errs = 0
	local oldErr = _G.UIErrorsFrame
	_G.UIErrorsFrame = {
		AddMessage = function()
			errs = errs + 1
		end,
	}
	S.combat = true
	ns.standingsConfirm.syncButton()
	S.combat = false
	_G.UIErrorsFrame = oldErr
	check("standingsConfirm.syncButton in combat never spams UIErrorsFrame", errs == 0)
end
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
insp.stepRow.inc:Click()
check("step stepper", ns.mut.getStep() == 110)
insp.stepRow.slider:SetValue(0)
check(
	"step slider at minimum displays 1 (not 0) and stores 1",
	insp.stepRow.valueText.text == "1" and ns.mut.getStep() == 1
)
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
S.lootMethod = { 2, 1, nil }
sv.refresh()
check(
	"non-host expands left standings pane and hides right inspector pane",
	spage.leftPane:IsShown() and not spage.rightPane:IsShown()
)
S.lootMethod = { 2, 0, nil }
sv.refresh()
S.combat = true
local sentBefore = #S.sent
spage.syncBtn:Click()
check("sync refused in combat", #S.sent == sentBefore)
spage.verifyBtn:Click()
check("verify refused in combat", #S.sent == sentBefore)
S.combat = false
if ns.tx and ns.tx.reset then
	ns.tx.reset()
end
local function sentSince(mark)
	local texts = {}
	for index = mark + 1, #S.sent do
		texts[#texts + 1] = S.sent[index].text
	end
	return texts
end
local function deltaHas(texts, needle)
	for _, text in ipairs(texts) do
		if text:find(needle, 1, true) then
			return true
		end
	end
	return false
end
spage.syncBtn:Click()
local syncDelta = sentSince(sentBefore)
check("sync pulls outside combat", deltaHas(syncDelta, "REQILVL") and deltaHas(syncDelta, "REQPROFILE"))
local beforeVerifyDelta = #S.sent
spage.verifyBtn:Click()
local verifyDelta = sentSince(beforeVerifyDelta)
check("verify pulls outside combat", deltaHas(verifyDelta, "REQVER") and not deltaHas(verifyDelta, "REQPROFILE"))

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
	lpage.empty.text:find("No archived history", 1, true) ~= nil and lpage.archive.isSelected == true
)
ns.logs.setHistory({
	{ epoch = 1, seq = 1, category = "award", target = "Bob-Realm", delta = "+5 IP", reason = "x", actor = "Me-Realm" },
})
lv.refresh()
check("archive rows show history", lpage.count.text == "1 Entry")
local arow1 = lpage.list:RowForIndex(1)
check(
	"award log entry wears titleYellow (not white fallback)",
	arow1.text.colour[1] == ns.UIStyle.T.titleYellow[1] and arow1.text.colour[3] == ns.UIStyle.T.titleYellow[3]
)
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
check("logs list populates rows", #lpage.list.items > 0 and lpage.list:RowForIndex(1) ~= nil)
check("logs_never_select: logs list is hover-only (selectable == false)", lpage.list.selectable == false)
local logCursor = lpage.list.selectedIndex
lrow1:Click()
check(
	"logs_never_select: log row click moves no cursor and shows no selection",
	lpage.list.selectedIndex == logCursor and lrow1.sel == nil and lrow1.mark == nil
)
lpage.list:SelectIndex(1)
check("logs_never_select: direct select is a no-op on logs", lpage.list.selectedIndex == logCursor)
check("logs_never_select: no persistent gradient or gold bar after activation", lrow1.sel == nil and lrow1.mark == nil)
lrow1:onHot(true)
check("log row onHot renders full text tooltip", GameTooltip.visible == true and GameTooltip.lines[1] ~= nil)
lrow1:onHot(false)
check(
	"logs toolbar controls share 28u height",
	lpage.filterBtn:GetHeight() == 28
		and lpage.filterBtn:GetHeight() == lpage.live:GetHeight()
		and lpage.live:GetHeight() == lpage.archive:GetHeight()
)
check(
	"filter button cycles categories including longest Filter: Sessions label",
	(function()
		local seen1 = lv.cycleFilter()
		local count1 = lpage.count.text
		local seen2 = lv.cycleFilter()
		local count2 = lpage.count.text
		local seen3 = lv.cycleFilter()
		local sessionLabel = lpage.filterBtn:GetText()
		local seen4 = lv.cycleFilter()
		return seen1 == "award"
			and count1 == "0 Entries"
			and seen2 == "adjust"
			and count2 == "1 Entry"
			and seen3 == "session"
			and sessionLabel == "Filter: Sessions"
			and seen4 == "all"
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

print = S.realPrint
io.write("test_ledger_views ok\n")
