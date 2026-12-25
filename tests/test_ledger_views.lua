-- test_ledger_views.lua -- Standings sorting/adjustments/locks, Reset/Restore, and Logs filters/scrolling.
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
-- Restore with no backup: the displayed plate is disabled, the reason is shown,
-- and activating it arms nothing. (Enabled once a reset below saves a backup.)
check(
	"restore disabled with no backup and the reason shown",
	insp.restoreBtn.enabled == false and insp.lock.text == "No backup yet"
)
insp.restoreBtn:Click()
check(
	"restore with no backup activates nothing",
	ns.standingsConfirm.pending == nil and insp.lock.text == "No backup yet"
)
check(
	"session start header shown",
	spage.sessionStart ~= nil and spage.sessionStart.text:find("Session started", 1, true) ~= nil
)
check("default sort is Need ascending", sv.sort.key == "need" and sv.sort.dir == "asc")
spage.sortColDrop:SelectKey("name")
spage.sortDirDrop:SelectKey("asc")
check("dropdowns sort Raider ascending", sv.sort.key == "name" and sv.sort.dir == "asc")
spage.sortDirDrop:SelectKey("desc")
check("order dropdown flips to descending", sv.sort.dir == "desc")
spage.sortColDrop:SelectKey("need")
check("column dropdown switches to Need", sv.sort.key == "need" and sv.sort.dir == "desc")
check(
	"headers carry hover and focus overlays",
	spage.colHitep == nil and spage.colHitpr == nil and spage.colHitneed ~= nil and spage.colHitilvl ~= nil
)
spage.colHitneed:GetScript("OnEnter")(spage.colHitneed)
-- check: need_header_tip_states_counter_rules
check(
	"need_header_tip_states_counter_rules: counts Need wins, lowest wins with ties drawn, Greed/Roll/Pass change nothing",
	GameTooltip.lines[1] == "Need counter"
		and (GameTooltip.lines[2] or ""):find("Counts Need wins", 1, true) ~= nil
		and (GameTooltip.lines[2] or ""):find("lowest counter wins Need with ties drawn", 1, true) ~= nil
		and (GameTooltip.lines[2] or ""):find("Greed, Roll, and Pass change nothing", 1, true) ~= nil
)
spage.colHitneed:GetScript("OnLeave")(spage.colHitneed)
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
insp.needUp:Click()
check(
	"inspector +Need arms inline confirmation without leaving standings and keeps MKB focus dormant",
	tool.active == "standings"
		and ns.standingsConfirm.wrap:IsShown()
		and ns.standingsConfirm.pending.target == pickedTarget
		and ns.standingsConfirm.pending.delta == 1
		and ns.toolfocus.fm:Current() == nil
		and not ns.toolfocus.fm.ring:IsShown()
		and not insp.needUp:IsShown()
		and not insp.needDown:IsShown()
		and not insp.stepRow:IsShown()
)
do
	S.padDevice = 1
	S.inputStyle = 1
	ns.toolfocus.fm:SetListening(true)
	ns.standingsConfirm.cancel(true)
	insp.needUp:Click()
	check(
		"inspector +Need focuses amount holder and lights ring when Gamepad UI is active",
		ns.toolfocus.fm:Current() == insp.amount.holder and ns.toolfocus.fm.ring:IsShown()
	)
	-- check: controller_correction_without_typing
	local padRow = ns.session.row(pickedTarget)
	local padNeedBefore = padRow and padRow.need or 0
	insp.preset1:Click()
	insp.confirm:Click()
	check(
		"controller_correction_without_typing: preset plus Apply completes by controller alone",
		ns.standingsConfirm.pending == nil and ns.session.row(pickedTarget).need == padNeedBefore + 1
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
-- check: need_correction_default_adds_one
check(
	"need_correction_default_adds_one: one +Need then Apply with untouched defaults adds exactly 1",
	tool.active == "standings"
		and ns.standingsConfirm.pending == nil
		and ns.session.row(pickedTarget).need == 1
		and insp.needUp:IsShown()
		and insp.stepRow:IsShown()
)
-- check: profile_hidden_during_confirmation
do
	insp.needUp:Click()
	local armedHidden = ns.standingsConfirm.pending ~= nil and insp.idleWrap:IsShown() == false
	insp.cancel:Click()
	check(
		"profile_hidden_during_confirmation: Raider Profile hidden while armed, back after cancel",
		armedHidden and ns.standingsConfirm.pending == nil and insp.idleWrap:IsShown() == true
	)
end
-- check: preset_reason_and_stepped_amount
do
	ns.mut.setStep(3)
	local needBefore = ns.session.row(pickedTarget).need
	insp.needUp:Click()
	insp.preset1:Click()
	insp.confirm:Click()
	local newest = ns.logs.newestFirst()[1]
	check(
		"preset_reason_and_stepped_amount: preset reason and stepped amount apply",
		ns.standingsConfirm.pending == nil
			and ns.session.row(pickedTarget).need == needBefore + 3
			and newest ~= nil
			and newest.reason == "Correction"
	)
end

-- check: need_adjustment_requires_reason
do
	insp.needUp:Click()
	insp.reason:SetText("")
	local needBefore = ns.session.row(pickedTarget).need
	insp.confirm:Click()
	check(
		"need_adjustment_requires_reason: empty reason refused, confirmation stays open",
		ns.standingsConfirm.pending ~= nil and ns.session.row(pickedTarget).need == needBefore
	)
	insp.cancel:Click()
	check("adjustment cancel changes nothing", ns.standingsConfirm.pending == nil)
end

-- check: need_adjustment_clamps_at_zero
do
	ns.session.row(pickedTarget).need = 1
	ns.mut.setStep(5)
	insp.needDown:Click()
	insp.preset1:Click()
	insp.confirm:Click()
	check(
		"need_adjustment_clamps_at_zero: counter never falls below zero",
		ns.standingsConfirm.pending == nil and ns.session.row(pickedTarget).need == 0
	)
end

-- Reset counters: inline reason + confirmation, backup first, zeroes every counter.
ns.session.row(pickedTarget).need = 7
insp.resetBtn:Click()
local _, resetSub = ns.standingsConfirm.headerLines()
check(
	"reset arms without an amount stepper and names the backup",
	ns.standingsConfirm.pending ~= nil
		and ns.standingsConfirm.pending.kind == "reset"
		and insp.amount.shown == false
		and (resetSub or ""):find("backup", 1, true) ~= nil
)
insp.confirm:Click()
check(
	"reset with an empty reason is refused and changes nothing",
	ns.standingsConfirm.pending ~= nil and ns.session.row(pickedTarget).need == 7
)
insp.preset1:Click()
_G.GetServerTime = function()
	return 7200
end
insp.confirm:Click()
_G.GetServerTime = nil
check(
	"reset zeroes counters and updates session start",
	ns.standingsConfirm.pending == nil and ns.session.row(pickedTarget).need == 0 and ns.session.sessionStart() == 7200
)

-- Restore last backup: confirmation backs current data up first; Cancel changes nothing.
check("restore is enabled once a backup exists", insp.restoreBtn.enabled == true)
insp.restoreBtn:Click()
check(
	"restore arms its inline confirmation",
	ns.standingsConfirm.pending ~= nil and ns.standingsConfirm.pending.kind == "restore"
)
insp.cancel:Click()
check("restore cancel changes nothing", ns.standingsConfirm.pending == nil and ns.session.row(pickedTarget).need == 0)
ns.session.row(pickedTarget).need = 42
insp.restoreBtn:Click()
insp.confirm:Click()
check(
	"restore puts the backed-up counters back",
	ns.standingsConfirm.pending == nil and ns.session.row(pickedTarget).need == 7
)

-- check: controller_reaches_restore_control
do
	local collectable = false
	for _, control in ipairs(ns.tool.window.padNav:Controls()) do
		if control == insp.restoreBtn then
			collectable = true
		end
	end
	S.padDevice = 1
	S.inputStyle = 1
	ns.toolfocus.fm:SetListening(true)
	ns.toolfocus.rebuild("standings", true)
	ns.toolfocus.fm:Focus(insp.restoreBtn)
	ns.tool.window.padNav:Press("PAD1")
	local armed = ns.standingsConfirm.pending ~= nil and ns.standingsConfirm.pending.kind == "restore"
	if armed then
		ns.standingsConfirm.cancel(true)
	end
	ns.toolfocus.fm:SetListening(false)
	S.padDevice = -1
	S.inputStyle = nil
	check("controller_reaches_restore_control: focus walk reaches Restore and PAD1 arms it", collectable and armed)
end
ns.mut.setStep(5)
insp.stepRow:Refresh()
insp.stepRow.inc:Click()
check("step stepper clamps at the new maximum", ns.mut.getStep() == 10)
insp.stepRow.slider:SetValue(0)
check(
	"step slider at minimum displays 1 (not 0) and stores 1",
	insp.stepRow.valueText.text == "1" and ns.mut.getStep() == 1
)
ns.mut.setStep(10)
check("no import or export control on the inspector", insp.import == nil and insp.export == nil)
ns.draw.open({ id = "1:1", epoch = 1, link = "x", filter = ns.filter.empty(), host = true })
sv.refresh()
check(
	"lock banner while a draw is open",
	insp.lock.text:find("locked", 1, true) ~= nil and insp.resetBtn.enabled == false and insp.needUp.enabled == false
)
ns.draw.clear()
S.combat = true
S.fire("PLAYER_REGEN_DISABLED")
-- check: inspector_combat_lock
check(
	"inspector_combat_lock: regen-driven lock line names the refusal and disables -Need/+Need/Step/Reset",
	insp.lock.text:find("combat", 1, true) ~= nil
		and insp.resetBtn.enabled == false
		and insp.needUp.enabled == false
		and insp.needDown.enabled == false
		and insp.stepRow.holder.enabled == false
		and insp.stepRow.slider.enabled == false
)
S.combat = false
S.fire("PLAYER_REGEN_ENABLED")
check(
	"inspector_combat_lock: combat end re-enables the mutating controls without a manual refresh",
	insp.lock.text:find("combat", 1, true) == nil
		and insp.needUp.enabled == true
		and insp.stepRow.holder.enabled == true
)
sv.refresh()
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
spage.verifyBtn:Click()
check("verify refused in combat", #S.sent == sentBefore)
check("no Sync control on the standings page", spage.syncBtn == nil)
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
local beforeVerifyDelta = #S.sent
spage.verifyBtn:Click()
local verifyDelta = sentSince(beforeVerifyDelta)
check("verify pulls outside combat", deltaHas(verifyDelta, "REQVER") and not deltaHas(verifyDelta, "REQPROFILE"))

-- Logs: live feed only (no Archive), PAD3 filter cycle, empty text, focus.
tool.open("logs")
local lv, lpage = ns.logsView, ns.logsView.page
lv.filterIndex = 1
ns.logs.clear()
lv.refresh()
check("empty log text", lpage.count.text == "0 Entries" and lpage.empty.text == "No log entries yet.")
local ipOnlyDetail = lv.detail({ actor = "Me", target = "Bob-Realm", epoch = 1, seq = 2, ipAfter = 10 })
check(
	"logs detail never shows an old ipAfter balance as Need",
	ipOnlyDetail:find("Need 0", 1, true) ~= nil and ipOnlyDetail:find("Need 10", 1, true) == nil,
	ipOnlyDetail
)
check("no Archive plate on the Logs page", lpage.archive == nil)
ns.logs.append({
	epoch = 1,
	seq = 1,
	time = 0,
	category = "award",
	actor = "Me-Realm",
	target = "Bob-Realm",
	delta = "+5 Need",
	reason = "x",
})
ns.logs.append({
	epoch = 1,
	seq = 2,
	time = 0,
	category = "adjust",
	actor = "Me",
	target = "Bob-Realm",
	delta = "+10 Need",
	reason = "r",
	ipAfter = 10,
})
lv.refresh()
S.cursorX, S.cursorY = (S.cursorX or 0) + 10, (S.cursorY or 0) + 10
local lrow1 = lpage.list:RowForIndex(1)
lrow1.scripts.OnEnter(lrow1)
check("log tooltip shows the detail", GameTooltip.lines[2]:find("1:2", 1, true) ~= nil)
check("logs list populates rows", #lpage.list.items > 0 and lpage.list:RowForIndex(1) ~= nil)
-- check: logs_never_select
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
	lpage.filterBtn:GetHeight() == 28 and lpage.filterBtn:GetHeight() == lpage.live:GetHeight()
)
-- check: log_filter_cycles_by_button_and_pad3
do
	local seen1 = lv.cycleFilter()
	local count1 = lpage.count.text
	local seen2 = lv.cycleFilter()
	local count2 = lpage.count.text
	local seen3 = lv.cycleFilter()
	local resetLabel = lpage.filterBtn:GetText()
	local count3 = lpage.count.text
	local seen4 = lv.cycleFilter()
	local cycled = seen1 == "award"
		and count1 == "1 Entry"
		and seen2 == "adjust"
		and count2 == "1 Entry"
		and seen3 == "reset"
		and resetLabel == "Filter: Resets"
		and count3 == "0 Entries"
		and seen4 == "all"
		and lpage.count.text == "2 Entries"
	S.padDevice = 1
	S.inputStyle = 1
	ns.toolfocus.fm:SetListening(true)
	ns.tool.window.padNav:Press("PAD3")
	local padded = lv.activeFilter().key == "award" and lpage.filterBtn:GetText() == "Filter: Awards"
	ns.toolfocus.fm:SetListening(false)
	S.padDevice = -1
	S.inputStyle = nil
	check("log_filter_cycles_by_button_and_pad3: button and PAD3 cycle All/Awards/Adjust/Resets", cycled and padded)
end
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
		delta = "+10 Need",
		reason = "r",
		ipAfter = 10,
	})
end
lv.refresh()
check("long list holds all 42 entries in ScrollList", #lpage.list.items == 42)

print = S.realPrint
io.write("test_ledger_views ok\n")
