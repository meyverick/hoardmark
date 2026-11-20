-- test_ilvl_rows.lua -- Standings row item levels: cell states, numeric sorts with
-- unknowns last, mismatch badge priority, and tooltip lines without versions.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice", "Bob", "Cara" })
S.lootMethod = { 2, 0, nil } -- player hosts
S.addonVersion = "0.2.0"
local rows, ilvl = ns.standingsRows, ns.ilvl
ns.session.row("Alice-Realm", true)
ns.session.row("Bob-Realm", true)
ns.session.row("Cara-Realm", true)

-- Fresh map: every present member reports no answer.
local list = rows.build(rows.presentNames())
local byName = {}
for _, item in ipairs(list) do
	byName[item.name] = item
end
check("noaddon without traffic", byName["Alice-Realm"].ilvlState == "noaddon")
check("unknown cur and max", byName["Bob-Realm"].ilvlCur == nil and byName["Bob-Realm"].ilvlMax == nil)
check("no badge without data", byName["Cara-Realm"].outdated == false)

-- Reports drive states; a version-only entry waits.
ilvl.record("Alice-Realm", 412.355, "0.1.0")
ilvl.onVer("Bob-Realm", { "0.1.0" })
list = rows.build(rows.presentNames())
byName = {}
for _, item in ipairs(list) do
	byName[item.name] = item
end
check("ok with data", byName["Alice-Realm"].ilvlState == "ok")
check("cur and max stored", byName["Alice-Realm"].ilvlCur == 412.355 and byName["Alice-Realm"].ilvlMax == 412.355)
check("waiting on version only", byName["Bob-Realm"].ilvlState == "waiting")
check("older member outdated", byName["Alice-Realm"].outdated == true)
check("waiting never outdated", byName["Bob-Realm"].outdated == false)

-- A lower report drops current but keeps the session max.
ilvl.record("Alice-Realm", 409.0, "0.1.0")
list = rows.build(rows.presentNames())
byName = {}
for _, item in ipairs(list) do
	byName[item.name] = item
end
check("cur drops, max sticks", byName["Alice-Realm"].ilvlCur == 409.0 and byName["Alice-Realm"].ilvlMax == 412.355)

-- Numeric sorts pin members lacking data last in both directions.
rows.sort(list, "ilvlMax", "desc")
check(
	"max desc ranks then unknowns",
	list[1].name == "Alice-Realm" and list[2].name == "Bob-Realm" and list[3].name == "Cara-Realm"
)
rows.sort(list, "ilvlMax", "asc")
check(
	"max asc keeps unknowns last",
	list[1].name == "Alice-Realm" and list[2].name == "Bob-Realm" and list[3].name == "Cara-Realm"
)
ilvl.record("Cara-Realm", 500.0, "0.2.0")
list = rows.build(rows.presentNames())
rows.sort(list, "ilvlCur", "desc")
check("cur desc orders numerically", list[1].name == "Cara-Realm" and list[2].name == "Alice-Realm")
rows.sort(list, "ilvlCur", "asc")
check("cur asc orders numerically", list[1].name == "Alice-Realm" and list[2].name == "Cara-Realm")
check("new key starts descending", rows.toggle({ key = "pr", dir = "desc" }, "ilvlCur").dir == "desc")
check("new key starts descending max", rows.toggle({ key = "pr", dir = "desc" }, "ilvlMax").dir == "desc")
check("same key flips", rows.toggle({ key = "ilvlCur", dir = "desc" }, "ilvlCur").dir == "asc")
check("header tip names no versions", (rows.HEADER_TIPS.ilvl[2] or ""):find("never shown") ~= nil)

-- Row binding: cell text, marks, badge, and tooltip line per state.
local function bind(item)
	local row = CreateFrame("Frame")
	rows.buildRow(row)
	rows.bindRow(row, item, nil, 400)
	return row
end
local okRow = bind({
	name = "Alice-Realm",
	ep = 500,
	ip = 0,
	pr = 5,
	ilvlCur = 409.0,
	ilvlMax = 412.355,
	ilvlState = "ok",
	outdated = true,
})
check("cell two decimals", okRow.ilvl.text == "409.00/412.36")
check("marks hidden on data", okRow.waitMark.shown == false and okRow.noAddonMark.shown == false)
check("badge on outdated", okRow.outBadge.shown == true)
check("tooltip carries cause", (okRow.ilvlLine or ""):find("outdated") ~= nil)
local waitRow = bind({
	name = "Bob-Realm",
	ep = 500,
	ip = 0,
	pr = 5,
	ilvlCur = nil,
	ilvlMax = nil,
	ilvlState = "waiting",
	outdated = false,
})
check("waiting mark", waitRow.waitMark.shown == true and waitRow.noAddonMark.shown == false)
check("waiting clears text", waitRow.ilvl.text == "")
check("waiting line", waitRow.ilvlLine == "iLvl: not reported yet")
check("waiting hint host", (waitRow.ilvlHint or ""):find("has sent no item level", 1, true) ~= nil)
check("waiting hint names Sync for host", (waitRow.ilvlHint or ""):find("Sync asks again", 1, true) ~= nil)
check("no badge while waiting", waitRow.outBadge.shown == false)
local missingRow = bind({
	name = "Cara-Realm",
	ep = 500,
	ip = 0,
	pr = 5,
	ilvlCur = nil,
	ilvlMax = nil,
	ilvlState = "noaddon",
	outdated = false,
})
check("no-addon mark", missingRow.noAddonMark.shown == true and missingRow.waitMark.shown == false)
check("missing line", missingRow.ilvlLine == "iLvl: no reply yet")
check("missing hint host", (missingRow.ilvlHint or ""):find("has not answered", 1, true) ~= nil)
check("missing hint names Sync for host", (missingRow.ilvlHint or ""):find("Sync asks again", 1, true) ~= nil)
check("level line has no hint", okRow.ilvlHint == nil)
S.lootMethod = { 2, 1, nil } -- peer: someone else is Master Looter
local peerWait = bind({
	name = "Bob-Realm",
	ep = 500,
	ip = 0,
	pr = 5,
	ilvlCur = nil,
	ilvlMax = nil,
	ilvlState = "waiting",
	outdated = false,
})
check("peer hint omits Sync", (peerWait.ilvlHint or ""):find("Sync", 1, true) == nil)
local peerMissing = bind({
	name = "Cara-Realm",
	ep = 500,
	ip = 0,
	pr = 5,
	ilvlCur = nil,
	ilvlMax = nil,
	ilvlState = "noaddon",
	outdated = false,
})
check("peer missing omits Sync", (peerMissing.ilvlHint or ""):find("Sync", 1, true) == nil)
S.lootMethod = { 2, 0, nil }

-- Controller focus reaches the same tooltip: a pad-focused row runs SetHot(true) through
-- UIStyle.Interactive, exactly as the pointer does.
do
	local padRow = CreateFrame("Frame")
	rows.buildRow(padRow)
	ns.UIStyle.Interactive(padRow, function() end)
	rows.bindRow(padRow, {
		name = "Dora-Realm",
		ip = 0,
		tickets = 100,
		ilvlCur = nil,
		ilvlMax = nil,
		ilvlState = "noaddon",
		outdated = false,
	}, nil, 400)
	padRow.padFocused = true
	padRow:SetHot(true)
	local shown = table.concat(GameTooltip.lines, "|")
	check("pad focus shows the headline", shown:find("iLvl: no reply yet", 1, true) ~= nil)
	check("pad focus shows the cause", shown:find("has not answered", 1, true) ~= nil)
	padRow:SetHot(false)
	check("leaving pad focus hides the tooltip", GameTooltip.visible == false)
end
check("name clip keeps reserve", missingRow.name.text ~= nil)

S.realPrint("test_ilvl_rows ok\n")
