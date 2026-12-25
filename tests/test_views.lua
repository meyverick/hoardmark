-- test_views.lua -- the pure helpers behind every view: rows, sorting, windows, chips, summaries,
-- log text, config entries, import reports, card status, drawer items and the validation banner.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 0, nil }
local session = ns.session

-- Standings rows: present members only, Need ascending by default, per-column directions.
local rows = ns.standingsRows
session.row("Alice-Realm", true).need = 50
session.row("Bob-Realm", true).need = 400
session.row("Absent-Realm", true).need = 9999
local list = rows.build(rows.presentNames())
check("present members only", #list == 3 and (function()
	for _, row in ipairs(list) do
		if row.name == "Absent-Realm" then
			return false
		end
	end
	return true
end)())
rows.sort(list, rows.DEFAULT_SORT.key, rows.DEFAULT_SORT.dir)
check(
	"Need ascending by default",
	list[1].name == "Me-Realm" and list[2].name == "Alice-Realm" and list[3].name == "Bob-Realm"
)
check("counters ride on the rows", list[1].need == 0 and list[2].need == 50 and list[3].need == 400)
rows.sort(list, "name", "asc")
check("Raider ascending", list[1].name == "Alice-Realm" and list[3].name == "Me-Realm")
rows.sort(list, "need", "desc")
check("Need descending", list[1].need >= list[2].need and list[2].need >= list[3].need)
check(
	"a new column starts in its own direction",
	rows.toggle({ key = "need", dir = "desc" }, "name").dir == "asc"
		and rows.toggle({ key = "need", dir = "desc" }, "ilvlCur").dir == "desc"
)
check("the same column flips", rows.toggle({ key = "need", dir = "desc" }, "need").dir == "asc")
check(
	"arrow marks only the sorted column",
	rows.arrow({ key = "need", dir = "asc" }, "need") == " ^"
		and rows.arrow({ key = "need", dir = "asc" }, "name") == ""
)
check("display name drops the realm", rows.displayName("Thrall Stormrage-Area52") == "Thrall Stormrage")
check(
	"session start text",
	rows.sessionStartText(0) == "Session started --:--"
		and rows.sessionStartText(3600):match("^Session started %d%d:%d%d$") ~= nil
)
check(
	"header tips exist for every column",
	rows.HEADER_TIPS.need
		and rows.HEADER_TIPS.name
		and rows.HEADER_TIPS.ilvl
		and rows.HEADER_TIPS.specs
		and rows.HEADER_TIPS.profs
)

-- Chip grid helpers.
local chips = ns.chipgrid
local col, row = chips.cell(5, 3)
check("cell maths", col == 1 and row == 1 and chips.rows(9, 3) == 3 and chips.rows(10, 3) == 4)
local toggled = chips.toggle({ "B:All" }, "A:All")
check("toggle adds sorted", toggled[1] == "A:All" and toggled[2] == "B:All")
check("toggle removes", #chips.toggle(toggled, "A:All") == 1 and chips.has(toggled, "B:All"))
check("summary for empty", chips.summary({}, "All Specs") == "All Specs")
check("summary names classes", chips.summary({ "Mage:All", "Warrior:All" }, "x") == "Mage, Warrior")
check("summary shortens", chips.summary({ "A:All", "B:All", "C:All", "D:All", "E:All" }, "x", 3) == "A, B, C, +2")
check(
	"nine class chips in CLASS_SORT_ORDER",
	#chips.classEntries() == 9 and chips.classEntries()[1].key == "Warrior:All"
)
check("nine profession chips", #chips.professionEntries() == 9)
check(
	"tag panel summary",
	ns.tagpanel.summary({ specs = {}, professions = { "Mining" } }) == "Classes: Any   Professions: Mining"
)
do
	local host = CreateFrame("Frame", nil, UIParent)
	local tp = ns.tagpanel.create(host, 486, { rows = 3 })
	local ctrls = ns.tagpanel.controls(tp)
	check(
		"tagpanel exposes 18 chips, the collectible button and the note without wheel script",
		#ctrls == 20
			and ctrls[19] == tp.collectBtn
			and ctrls[20] == tp.note
			and tp.specs.scripts.OnMouseWheel == nil
			and tp.professions.scripts.OnMouseWheel == nil
	)
	tp:Set({ specs = { "Mage:All" }, professions = {} }, "")
	check(
		"active chip renders [x] prefix and accent band",
		tp.specs["Mage:All"].label.text == "[x] Mage" and tp.specs["Mage:All"].band.shown ~= false
	)
end

-- Logs helpers.
local lv = ns.logsView
check(
	"category tokens",
	lv.categoryToken("award") == "voice" and lv.categoryToken("session") == "bad" and lv.categoryToken("zzz") == "text"
)
check(
	"filter matching isolates categories",
	(function()
		lv.filterIndex = 1
		local all = lv.matchesFilter({ category = "award" }) and lv.matchesFilter({ category = "reset" })
		lv.filterIndex = 2
		local awards = lv.matchesFilter({ category = "award" }) and not lv.matchesFilter({ category = "adjust" })
		lv.filterIndex = 4
		local resets = lv.matchesFilter({ category = "session" }) and not lv.matchesFilter({ category = "adjust" })
		lv.filterIndex = 1
		return all and awards and resets
	end)()
)
check(
	"time text",
	lv.timeText(nil) == "--:--" and lv.timeText(0) == "--:--" and lv.timeText(3600):match("^%d%d:%d%d$") ~= nil
)
local entry = {
	epoch = 2,
	seq = 7,
	time = 0,
	category = "adjust",
	actor = "Me-Realm",
	target = "Bob-Realm",
	delta = "+10 Need",
	reason = "a|b",
	needAfter = 10,
}
check("typed reasons double their pipes", lv.format(entry):find("a||b", 1, true) ~= nil)
entry.category, entry.reason = "award", "|cffffffff|Hitem:1::|h[X]|h|r"
check(
	"award links pass through",
	lv.format(entry):find("|Hitem:1", 1, true) ~= nil and not lv.format(entry):find("||H", 1, true)
)
check("detail line", lv.detail(entry):find("2:7", 1, true) ~= nil)
check(
	"count text",
	lv.countText(1) == "1 Entry" and lv.countText(0) == "0 Entries" and lv.countText(200) == "200 Entries"
)
check(
	"live-only logs: no archive surface enters the live feed",
	(function()
		lv.mode = "archive" -- stale field: the view has no archive mode anymore
		local items = lv.items()
		lv.mode = "live"
		return lv.archive == nil and #items == ns.logs.count()
	end)()
)

-- Config entries merge catalog, saved and active items.
local cv = ns.configView
local facts = function(id)
	return { name = "Item " .. id, cost = id }
end
local entries = cv.buildEntries(
	{ { id = 3 } },
	{ [2] = {} },
	{ { itemId = 1, link = "item:1" }, { itemId = 3, link = "item:3" } },
	facts
)
check("merged without duplicates", #entries == 3)
check("saved items lead", entries[1].itemId == 2 and entries[1].saved == true)
check(
	"active link wins for a known item",
	(function()
		for _, e in ipairs(entries) do
			if e.itemId == 3 then
				return e.link == "item:3"
			end
		end
	end)()
)
check(
	"row text marks saved",
	cv.rowText({ saved = true, name = "N" }) == "* N" and cv.rowText({ saved = false, itemId = 9 }) == "  Item 9"
)
check("saved count text", cv.savedCountText(4) == "4 Saved")

-- Forget guards the empty state: no-op reports, existing template removed.
do
	local realRefresh = cv.refresh
	cv.refresh = function() end
	cv.selected = { itemId = 424242 }
	cv.page = {
		toast = { SetText = function() end },
		tags = { Set = function() end },
	}
	ns.templates.forget(424242)
	local ok, why = cv.forget()
	check("forget reports when nothing to forget", ok == nil and why == "nothing to forget")
	ns.templates.save(424242, { specs = {}, professions = {}, note = "" })
	local ok2 = cv.forget()
	check("forget removes an existing template", ok2 == true and ns.templates.get(424242) == nil)
	cv.refresh = realRefresh
	cv.selected = nil
	cv.page = nil
	cv.toast = 0
end

-- Unified Create roll list: selection, hover remove, drag/button reorder, bag/picker adds.
do
	local SWORD = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"
	local AXE = "|cffa335ee|Hitem:12345::::::::60:::::|h[Axe]|h|r"
	local function centerY(row)
		local cx, cy = row:GetCenter()
		if cy and not (cx == 0 and cy == 0) then
			return cy
		end
		return row:GetBottom() + row:GetHeight() / 2
	end
	S.login()
	ns.tool.open("create")
	local create, page = ns.createView, ns.createView.page
	create.clearList()
	local first = assert(create.addItem(SWORD))
	assert(create.addItem(AXE))
	local third = assert(create.addItem(SWORD))
	check("duplicate items queue separately", ns.queue.count() == 3 and first.uid ~= third.uid)

	-- row_body_selects_without_delete
	page.queueList:RowForIndex(2):Click()
	check(
		"row_body_selects_without_delete: body selects, count unchanged",
		create.selectedEntry() ~= nil and create.selectedEntry().itemId == 12345 and ns.queue.count() == 3
	)
	-- check: create_inspector_shows_no_price
	-- Scan every visible FontString reachable from the inspector (header card + tag panel):
	-- a nil cost field proves nothing if a price label were painted elsewhere.
	local function visibleTexts(root)
		local out, seen = {}, {}
		local function walk(node)
			if type(node) ~= "table" or seen[node] then
				return
			end
			seen[node] = true
			if node.kind == "FontString" and type(node.text) == "string" and node.text ~= "" then
				local vis = true
				local cur = node
				while cur do
					if cur.shown == false then
						vis = false
						break
					end
					cur = cur.parent
				end
				if vis then
					out[#out + 1] = node.text
				end
			end
			for key, value in pairs(node) do
				if key ~= "scripts" and key ~= "points" and key ~= "events" and type(value) == "table" then
					walk(value)
				end
			end
		end
		walk(root)
		return out
	end
	local inspectorTexts = {}
	for _, root in ipairs({ page.header, page.tags }) do
		for _, text in ipairs(visibleTexts(root)) do
			inspectorTexts[#inspectorTexts + 1] = text
		end
	end
	local priceText = nil
	for _, text in ipairs(inspectorTexts) do
		for word in text:gmatch("[%a]+") do
			local lower = word:lower()
			if word == "IP" or lower:sub(1, 5) == "price" or lower:sub(1, 4) == "cost" then
				priceText = text
			end
		end
	end
	check(
		"create_inspector_shows_no_price: no price/cost/IP text on any visible inspector line",
		create.selectedEntry() ~= nil and page.header.cost == nil and #inspectorTexts >= 3 and priceText == nil
	)

	-- check: refresh_reenables_after_cooldown
	page.refreshBtn:Click()
	check("refresh_reenables_after_cooldown: Refresh is disabled during its cooldown", page.refreshBtn.enabled == false)
	S.advance(6)
	check(
		"refresh_reenables_after_cooldown: Refresh re-enables by itself when the cooldown ends",
		page.refreshBtn.enabled == true
	)

	-- hover_remove_deletes_single_entry: hidden at rest, revealed on hover, stays while the
	-- pointer moves onto it, and only the remove button deletes.
	local row2 = page.queueList:RowForIndex(2)
	check("remove is hidden at rest", row2.remove.shown == false)
	row2.scripts.OnEnter(row2)
	check("remove reveals on row hover", row2.remove.shown ~= false)
	row2.remove.scripts.OnEnter(row2.remove)
	row2.scripts.OnLeave(row2)
	check("remove stays while the pointer is on it", row2.remove.shown ~= false)
	row2.remove:Click()
	check(
		"hover_remove_deletes_single_entry: only that entry leaves",
		ns.queue.count() == 2
			and ns.queue.list()[1].itemId == 19019
			and ns.queue.list()[2].itemId == 19019
			and create.selectedEntry() == ns.queue.list()[2]
	)

	-- reorder_drag_and_buttons: Up/Down and vertical drag land on the same move.
	assert(create.addItem(AXE))
	create.select(3)
	page.up:Click()
	check("Up moves the selected entry", ns.queue.list()[2].itemId == 12345 and create.selectedIndex == 2)
	page.down:Click()
	check("Down moves it back", ns.queue.list()[3].itemId == 12345 and create.selectedIndex == 3)
	local dragRow = page.queueList:RowForIndex(3)
	S.cursorY = centerY(dragRow)
	dragRow.scripts.OnDragStart(dragRow, "LeftButton")
	check("drag starts with a drop indicator", create._drag ~= nil and page.dropMark.shown ~= false)
	S.cursorY = centerY(page.queueList:RowForIndex(1)) + 2
	dragRow.scripts.OnUpdate(dragRow)
	check("drop indicator targets the first position", page.dropMark.targetIndex == 1)
	dragRow.scripts.OnDragStop(dragRow)
	check(
		"reorder_drag_and_buttons: drag to the top reorders and selects",
		ns.queue.list()[1].itemId == 12345 and create.selectedIndex == 1 and create._drag == nil
	)
	dragRow = page.queueList:RowForIndex(1)
	dragRow.scripts.OnDragStart(dragRow, "LeftButton")
	S.combat = true
	create.dragCancel()
	S.combat = false
	check("combat aborts an in-progress drag", create._drag == nil and ns.queue.list()[1].itemId == 12345)

	-- manual_add_from_bags_and_picker: picker lists open loot plus bag items 0..4 (deduped),
	-- bag cursor drops append, and a drop onto the empty list works too.
	local CHARM = "|cffffffff|Hitem:777::::::::60:::::|h[Bag Charm]|h|r"
	ns.lootintake.list = { { slot = 1, link = CHARM, itemId = 777 } }
	S.bags[0] = { [1] = { id = 12345, link = AXE }, [2] = { id = 19019, link = SWORD } }
	S.bags[1] = { [1] = { id = 12345, link = AXE } }
	local entries = create.pickerEntries()
	local axeCount, sawCharm, sawSword = 0, false, false
	for _, entry in ipairs(entries) do
		if entry.link == AXE then
			axeCount = axeCount + 1
		end
		if entry.link == CHARM then
			sawCharm = true
		end
		if entry.link == SWORD then
			sawSword = true
		end
	end
	check("picker lists open loot and bag items once", sawCharm and sawSword and axeCount == 1)
	create.openPicker()
	check("Add opens the picker list", ns.PadNav.list ~= nil and ns.PadNav.list.shown ~= false)
	ns.PadNav.CloseList()
	local before = ns.queue.count()
	assert(create.addItem(AXE))
	check("picker add appends and selects", ns.queue.count() == before + 1 and create.selectedEntry().itemId == 12345)
	S.cursor = { kind = "item", id = 19019, link = SWORD }
	local dropped = assert(create.receiveBag())
	check("bag drop appends and clears the cursor", dropped.itemId == 19019 and S.cursor.link == nil)
	create.clearList()
	check(
		"empty list disables Validate & Roll",
		page.validate.enabled == false
			and page.validate:GetText() == "Validate & Roll"
			and page.queueEmpty.shown ~= false
	)
	S.cursor = { kind = "item", id = 12345, link = AXE }
	assert(create.receiveBag())
	check("drop onto the empty area queues", ns.queue.count() == 1 and create.selectedEntry().itemId == 12345)
	create.clearList()

	-- Audit W5/S1: bag drops forward from populated rows, the list, the scrollBox and the
	-- empty overlay (drag and click-drop), exactly one entry each; an empty-cursor row
	-- click still only selects; Add/Up/Down/Clear carry focus tooltips.
	assert(create.addItem(SWORD))
	assert(create.addItem(AXE))
	local function tipTitle(btn)
		GameTooltip.visible = false
		GameTooltip.lines = {}
		btn:onHot(true)
		local shown, title = GameTooltip.visible == true, GameTooltip.lines[1]
		btn:onHot(false)
		return shown and title or nil
	end
	local addTip = tipTitle(page.add)
	local upTip = tipTitle(page.up)
	local downTip = tipTitle(page.down)
	local clearTip = tipTitle(page.clearQueue)
	check(
		"audit S1: Add/Up/Down/Clear bind tooltips",
		page.add.onHot ~= nil
			and page.up.onHot ~= nil
			and page.down.onHot ~= nil
			and page.clearQueue.onHot ~= nil
			and addTip == "Add item"
			and upTip == "Move up"
			and downTip == "Move down"
			and clearTip == "Clear roll list"
	)
	local bagRow1 = page.queueList:RowForIndex(1)
	local bagRow2 = page.queueList:RowForIndex(2)
	check(
		"audit W5: roll rows forward bag drops",
		bagRow1.scripts.OnReceiveDrag ~= nil and bagRow1.scripts.OnMouseUp ~= nil
	)
	S.cursor = { kind = "item", id = 19019, link = SWORD }
	bagRow1.scripts.OnEnter(bagRow1)
	check("audit W5: bag-drop highlight shows over a populated row", page.dropOutline.shown ~= false)
	bagRow1.scripts.OnLeave(bagRow1)
	check("audit W5: bag-drop highlight clears on leave", page.dropOutline.shown == false)
	S.cursor = { kind = "item", id = 19019, link = SWORD }
	bagRow1.scripts.OnReceiveDrag(bagRow1)
	check(
		"audit W5: drag drop onto a populated row appends exactly one and clears the cursor",
		ns.queue.count() == 3 and S.cursor.link == nil
	)
	S.cursor = { kind = "item", id = 12345, link = AXE }
	bagRow2.scripts.OnMouseUp(bagRow2, "LeftButton")
	check(
		"audit W5: click-drop onto a populated row appends exactly one and clears the cursor",
		ns.queue.count() == 4 and S.cursor.link == nil
	)
	S.cursor = {}
	page.queueList:RowForIndex(1).scripts.OnMouseUp(page.queueList:RowForIndex(1), "LeftButton")
	page.queueList:RowForIndex(1):Click()
	check(
		"audit W5: row click with an empty cursor still only selects",
		ns.queue.count() == 4 and create.selectedEntry() ~= nil and create.selectedEntry().itemId == 19019
	)
	check(
		"audit W5: list offers click-drop",
		page.queueList.scripts.OnMouseUp ~= nil and page.queueList.scrollBox.scripts.OnMouseUp ~= nil
	)
	S.cursor = { kind = "item", id = 19019, link = SWORD }
	page.queueList.scripts.OnMouseUp(page.queueList, "LeftButton")
	check("audit W5: click-drop on the list appends exactly one", ns.queue.count() == 5 and S.cursor.link == nil)
	S.cursor = { kind = "item", id = 12345, link = AXE }
	page.queueList.scrollBox.scripts.OnReceiveDrag(page.queueList.scrollBox)
	check("audit W5: drag drop on the scrollBox appends exactly one", ns.queue.count() == 6 and S.cursor.link == nil)
	S.cursor = { kind = "item", id = 19019, link = SWORD }
	page.queueList.scrollBox.scripts.OnMouseUp(page.queueList.scrollBox, "LeftButton")
	check("audit W5: click-drop on the scrollBox appends exactly one", ns.queue.count() == 7 and S.cursor.link == nil)
	-- Audit round 2 regression: queueEmpty is a FontString (UIStyle.Text); the real
	-- client gives FontString:Region no SetScript, so binding drop scripts to it
	-- crashes Create's build (attempt to call method 'SetScript' (a nil value)).
	-- The empty text is click-through: drops over it reach queueList/scrollBox,
	-- which must be explicitly mouse-enabled (plain Frames default to disabled).
	check(
		"audit round 2: empty FontString carries no drop scripts",
		page.queueEmpty.scripts.OnReceiveDrag == nil and page.queueEmpty.scripts.OnMouseUp == nil
	)
	check(
		"audit round 2: queueList and scrollBox are mouse-enabled for empty-area drops",
		page.queueList:IsMouseEnabled() == true
			and page.queueList.mouseEnabled == true
			and page.queueList.scrollBox:IsMouseEnabled() == true
			and page.queueList.scrollBox.mouseEnabled == true
	)
	create.clearList()
	S.cursor = { kind = "item", id = 12345, link = AXE }
	page.queueList.scrollBox.scripts.OnMouseUp(page.queueList.scrollBox, "LeftButton")
	check(
		"audit round 2: click-drop on the empty state (via scrollBox) appends exactly one",
		ns.queue.count() == 1 and S.cursor.link == nil
	)
	create.clearList()
	S.cursor = { kind = "item", id = 19019, link = SWORD }
	page.queueList.scripts.OnReceiveDrag(page.queueList)
	check(
		"audit round 2: drag onto the empty state (via queueList) appends exactly one",
		ns.queue.count() == 1 and S.cursor.link == nil
	)
	-- The same strict-widget contract for the sibling surfaces that share the
	-- makeList/buildHeader shapes: Config's page/header/empty and the Handoff
	-- overlay must build with no script bound to a FontString.
	ns.tool.open("config")
	local configPage = ns.configView.page
	check(
		"audit round 2: Config builds, empty FontString script-free",
		configPage ~= nil
			and configPage.empty.scripts.OnReceiveDrag == nil
			and configPage.empty.scripts.OnMouseUp == nil
	)
	local handoffFrame = ns.handoffView.build()
	check(
		"audit round 2: Handoff builds, empty FontString script-free",
		handoffFrame ~= nil
			and handoffFrame.empty.scripts.OnReceiveDrag == nil
			and handoffFrame.empty.scripts.OnMouseUp == nil
	)
	-- Hybrid Assign/Slot overlay layout: 376x220 dark overlay, 58u primary button aliased as
	-- primaryBtn (Done/Void stay 52u, 6u gaps), text column ends 192u from the right edge
	-- (textW = rowW - 224), so a worst-case English title clips inside that width.
	local layoutLink = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury, Blessed Blade of the Windseeker]|h|r"
	assert(ns.handoff.add({
		drawId = "layout1",
		link = layoutLink,
		itemId = 19019,
		name = "Thunderfury, Blessed Blade of the Windseeker",
		quality = 4,
		winner = "Bob-Realm",
		tier = "N",
		charged = 42,
	}))
	local layoutRow = handoffFrame.list:RowForIndex(1)
	local _, _, _, titleRightX = layoutRow.title:GetPoint(2)
	local _, _, _, subRightX = layoutRow.sub:GetPoint(2)
	check(
		"handoff layout: 376x220 overlay, 58u primary aliased, Done/Void 52u, >=20u tall, textW=rowW-224",
		ns.handoffView.WIDTH == 376
			and ns.handoffView.HEIGHT == 220
			and layoutRow.slotBtn == layoutRow.primaryBtn
			and layoutRow.slotBtn:GetWidth() == 58
			and layoutRow.doneBtn:GetWidth() == 52
			and layoutRow.voidBtn:GetWidth() == 52
			and layoutRow.slotBtn:GetHeight() >= 20
			and layoutRow.doneBtn:GetHeight() >= 20
			and layoutRow.voidBtn:GetHeight() >= 20
			and titleRightX == -192
			and subRightX == -192
	)
	check(
		"handoff layout: worst-case title clips to textW (rowW-224) with no overflow",
		layoutRow.title.text:sub(-3) == "..." and layoutRow.title:GetStringWidth() <= layoutRow:GetWidth() - 224
	)
	ns.tool.open("create")
	S.combat = true
	S.cursor = { kind = "item", id = 12345, link = AXE }
	page.queueList:RowForIndex(1).scripts.OnReceiveDrag(page.queueList:RowForIndex(1))
	page.queueList.scripts.OnMouseUp(page.queueList, "LeftButton")
	check(
		"audit W5: combat lock refuses drops and keeps the cursor item",
		ns.queue.count() == 1 and S.cursor.link == AXE
	)
	S.combat = false
	create.clearList()
	S.bags[0], S.bags[1], S.cursor = {}, {}, {}
	ns.lootintake.list = {}
end

-- check: headers_and_beacon_share_tooltips
-- Standings header explanations read identically on hover and PadNav focus,
-- and the minimap beacon shows its status tooltip the same way.
do
	ns.tool.open("standings")
	local hit = ns.standingsView.page.colHitneed
	hit.scripts.OnEnter(hit)
	local hoverLines = table.concat(GameTooltip.lines, "|")
	hit.scripts.OnLeave(hit)
	hit.padFocused = true
	hit:onHot(true)
	local padLines = table.concat(GameTooltip.lines, "|")
	hit:onHot(false)
	local beacon = ns.minimapButton.frame
	beacon:onHot(true)
	local beaconLines = table.concat(GameTooltip.lines, "|")
	beacon:onHot(false)
	check(
		"headers_and_beacon_share_tooltips: header hover equals pad focus; beacon names the window",
		hoverLines ~= ""
			and hoverLines == padLines
			and (hoverLines):find("Need counter", 1, true) ~= nil
			and (beaconLines):find("Hoardmark", 1, true) ~= nil
	)
end

print = S.realPrint
io.write("test_views ok\n")
