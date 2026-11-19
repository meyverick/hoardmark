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

-- Standings rows: present members only, PR descending by default, per-column directions.
local rows = ns.standingsRows
session.row("Alice-Realm", true).ep = 900
session.row("Bob-Realm", true).ip = 400
session.row("Absent-Realm", true).ep = 9999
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
check("PR descending", list[1].name == "Alice-Realm" and list[3].name == "Bob-Realm")
rows.sort(list, "name", "asc")
check("Raider ascending", list[1].name == "Alice-Realm" and list[3].name == "Me-Realm")
rows.sort(list, "ep", "desc")
check("EP descending", list[1].ep >= list[2].ep and list[2].ep >= list[3].ep)
check(
	"a new column starts in its own direction",
	rows.toggle({ key = "pr", dir = "desc" }, "name").dir == "asc"
		and rows.toggle({ key = "pr", dir = "asc" }, "ep").dir == "desc"
)
check("the same column flips", rows.toggle({ key = "ep", dir = "desc" }, "ep").dir == "asc")
check(
	"arrow marks only the sorted column",
	rows.arrow({ key = "ep", dir = "asc" }, "ep") == " ^" and rows.arrow({ key = "ep", dir = "asc" }, "ip") == ""
)
check("display name drops the realm", rows.displayName("Thrall Stormrage-Area52") == "Thrall Stormrage")
check(
	"priority text",
	rows.priorityText({ ep = 500, ip = 0 }) == "5.00" and rows.priorityText({ ep = 500, ip = 400 }) == "1.00"
)
check(
	"header tips exist for every column",
	rows.HEADER_TIPS.ep and rows.HEADER_TIPS.ip and rows.HEADER_TIPS.pr and rows.HEADER_TIPS.name
)

-- UIStyle frame pool lifecycle replaces legacy vlist.
do
	local host = CreateFrame("Frame", nil, UIParent)
	local built = 0
	local pool = ns.UIStyle.CreatePool(host, function(p)
		built = built + 1
		return CreateFrame("Button", nil, p)
	end)
	local a = pool:Get(1)
	local b = pool:Get(2)
	check("pool builds and shows indexed rows", built == 2 and a:IsShown() and b:IsShown() and a ~= b)
	pool:Trim(1)
	local c = pool:Get(2)
	check("pool trims surplus and reuses rows", built == 2 and not a.shown == false and c == b and c:IsShown())
end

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
	lv.categoryToken("award") == "voice" and lv.categoryToken("reset") == "bad" and lv.categoryToken("zzz") == "text"
)
check(
	"filter matching isolates categories",
	(function()
		lv.filterIndex = 1
		local all = lv.matchesFilter({ category = "award" }) and lv.matchesFilter({ category = "reset" })
		lv.filterIndex = 2
		local awards = lv.matchesFilter({ category = "award" }) and not lv.matchesFilter({ category = "adjust" })
		lv.filterIndex = 5
		local resets = lv.matchesFilter({ category = "session" }) and not lv.matchesFilter({ category = "bulk" })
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
	delta = "+10 EP",
	reason = "a|b",
	epAfter = 510,
	ipAfter = 0,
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
	"archive mode lists history newest first",
	(function()
		ns.logs.setHistory({ { epoch = 1, seq = 1 }, { epoch = 1, seq = 2 } })
		lv.mode = "archive"
		local items = lv.items()
		lv.mode = "live"
		return items[1].seq == 2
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

-- Import/export window helpers.
local iow = ns.iowindow
check("count text", iow.countText(10, 10) == "10 characters")
check("truncation named", iow.countText(10, 6):find("TRUNCATED", 1, true) ~= nil)
check("empty paste prompt", select(2, iow.report("   ")) == false)
check("bad string named", iow.report("junk"):find("missing the LVR1: header", 1, true) ~= nil)
session.state.epoch = 1
local text = assert(ns.importexport.export("A"))
local report, ok = iow.report(text)
check(
	"good string ready",
	ok and report:find("rows ready", 1, true) ~= nil and report:find("archived log", 1, true) ~= nil
)

print = S.realPrint
io.write("test_views ok\n")
