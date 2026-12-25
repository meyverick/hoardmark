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
local function seedFacts(bare, snap)
	S.setFacts(bare, snap)
	S.facts[bare .. "-Realm"] = S.facts[bare]
end

-- Fresh map: every present member reports no answer.
local list = rows.build(rows.presentNames())
local byName = {}
for _, item in ipairs(list) do
	byName[item.name] = item
end
check("noaddon without traffic", byName["Alice-Realm"].ilvlState == "noaddon")
check("unknown cur", byName["Bob-Realm"].ilvlCur == nil and byName["Bob-Realm"].ilvlMax == nil)
check("no badge without data", byName["Cara-Realm"].outdated == false)

-- Reports drive states; a version-only entry waits. Levels come from the library.
seedFacts("Alice", { class = "WARRIOR", level = 60, ilvl = 412.355 })
ilvl.onVer("Alice-Realm", { "0.1.0" })
ilvl.onVer("Bob-Realm", { "0.1.0" })
list = rows.build(rows.presentNames())
byName = {}
for _, item in ipairs(list) do
	byName[item.name] = item
end
check("ok with data", byName["Alice-Realm"].ilvlState == "ok")
check(
	"cur stored (no second number)",
	byName["Alice-Realm"].ilvlCur == 412.355 and byName["Alice-Realm"].ilvlMax == nil
)
check("waiting on version only", byName["Bob-Realm"].ilvlState == "waiting")
check("older member outdated", byName["Alice-Realm"].outdated == true)

-- A lower report replaces the one current level; no maximum is kept.
seedFacts("Alice", { class = "WARRIOR", level = 60, ilvl = 409.0 })
list = rows.build(rows.presentNames())
byName = {}
for _, item in ipairs(list) do
	byName[item.name] = item
end
check("cur follows down, no max kept", byName["Alice-Realm"].ilvlCur == 409.0 and byName["Alice-Realm"].ilvlMax == nil)

-- Numeric sorts pin members lacking data last in both directions.
rows.sort(list, "ilvlCur", "desc")
check(
	"cur desc ranks then unknowns",
	list[1].name == "Alice-Realm" and list[2].name == "Bob-Realm" and list[3].name == "Cara-Realm"
)
rows.sort(list, "ilvlCur", "asc")
check(
	"cur asc keeps unknowns last",
	list[1].name == "Alice-Realm" and list[2].name == "Bob-Realm" and list[3].name == "Cara-Realm"
)
seedFacts("Cara", { class = "PRIEST", level = 60, ilvl = 500.0 })
ilvl.onVer("Cara-Realm", { "0.2.0" })
list = rows.build(rows.presentNames())
rows.sort(list, "ilvlCur", "desc")
check("cur desc orders numerically", list[1].name == "Cara-Realm" and list[2].name == "Alice-Realm")
rows.sort(list, "ilvlCur", "asc")
check("cur asc orders numerically", list[1].name == "Alice-Realm" and list[2].name == "Cara-Realm")
check("new key starts descending", rows.toggle({ key = "pr", dir = "desc" }, "ilvlCur").dir == "desc")
check(
	"same ilvlCur key flips",
	rows.toggle({ key = "ilvlCur", dir = "desc" }, "ilvlCur").dir == "asc" and rows.START_DIR.ilvlMax == nil
)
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
	ilvlState = "ok",
	outdated = true,
})
-- check: cell_shows_current_level_only
check("cell shows current level only", okRow.ilvl.text == "409.00")
check("marks hidden on data", okRow.waitMark.shown == false and okRow.noAddonMark.shown == false)
-- check: lower_version_badged_newest_clean
check("badge on outdated", okRow.outBadge.shown == true)
check("tooltip carries cause", (okRow.ilvlLine or ""):find("outdated") ~= nil)
local waitRow = bind({
	name = "Bob-Realm",
	ep = 500,
	ip = 0,
	pr = 5,
	ilvlCur = nil,
	ilvlState = "waiting",
	outdated = false,
})
-- check: missing_data_distinguished_from_missing_addon
check("waiting mark", waitRow.waitMark.shown == true and waitRow.noAddonMark.shown == false)
check("waiting clears text", waitRow.ilvl.text == "")
check("waiting line", waitRow.ilvlLine == "iLvl: not reported yet")
check("waiting hint host", (waitRow.ilvlHint or ""):find("has sent no item level", 1, true) ~= nil)
check("waiting hint names no absent control for host", (waitRow.ilvlHint or ""):find("Sync", 1, true) == nil)
check("no badge while waiting", waitRow.outBadge.shown == false)
-- check: outdated_badge_while_waiting
local waitOutdatedRow = bind({
	name = "Bob-Realm",
	ep = 500,
	ip = 0,
	pr = 5,
	ilvlCur = nil,
	ilvlState = "waiting",
	outdated = true,
})
check(
	"outdated_badge_while_waiting: badge shows whenever outdated and the waiting line names it",
	waitOutdatedRow.outBadge.shown == true
		and (waitOutdatedRow.ilvlLine or ""):find("not reported yet", 1, true) ~= nil
		and (waitOutdatedRow.ilvlLine or ""):find("outdated", 1, true) ~= nil
)
local missingRow = bind({
	name = "Cara-Realm",
	ep = 500,
	ip = 0,
	pr = 5,
	ilvlCur = nil,
	ilvlState = "noaddon",
	outdated = false,
})
check("no-addon mark", missingRow.noAddonMark.shown == true and missingRow.waitMark.shown == false)
check("missing line", missingRow.ilvlLine == "iLvl: no reply yet")
check("missing hint host", (missingRow.ilvlHint or ""):find("has not answered", 1, true) ~= nil)
check("missing hint names no absent control for host", (missingRow.ilvlHint or ""):find("Sync", 1, true) == nil)
check("level line has no hint", okRow.ilvlHint == nil)
S.lootMethod = { 2, 1, nil } -- peer: someone else is Master Looter
local peerWait = bind({
	name = "Bob-Realm",
	ep = 500,
	ip = 0,
	pr = 5,
	ilvlCur = nil,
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
	ilvlState = "noaddon",
	outdated = false,
})
check("peer missing omits Sync", (peerMissing.ilvlHint or ""):find("Sync", 1, true) == nil)
S.lootMethod = { 2, 0, nil }

-- Controller focus reaches the same tooltip: a pad-focused row runs onHot(true).
do
	local padRow = CreateFrame("Frame")
	rows.buildRow(padRow)
	rows.bindRow(padRow, {
		name = "Dora-Realm",
		need = 0,
		ilvlCur = nil,
		ilvlState = "noaddon",
		outdated = false,
	}, nil, 400)
	padRow.padFocused = true
	padRow:onHot(true)
	local shown = table.concat(GameTooltip.lines, "|")
	check("pad focus shows the headline", shown:find("iLvl: no reply yet", 1, true) ~= nil)
	check("pad focus shows the cause", shown:find("has not answered", 1, true) ~= nil)
	padRow:onHot(false)
	check("leaving pad focus hides the tooltip", GameTooltip.visible == false)
end
check("name clip keeps reserve", missingRow.name.text ~= nil)

-- Full profile tooltip details: one builder for mouse hover and PadNav focus.
seedFacts("Alice", {
	class = "WARRIOR",
	level = 60,
	spec = { active = "Protection", second = "Fury" },
	professions = { { name = "Blacksmithing", rank = 300 }, { name = "Engineering", rank = 285 } },
	ilvl = 409.0,
})
local aliceItem
for _, item in ipairs(rows.build(rows.presentNames())) do
	if item.name == "Alice-Realm" then
		aliceItem = item
	end
end
local aliceRow = bind(aliceItem)
-- check: tooltip_shows_full_profile_details
check("tooltip_shows_full_profile_details: spec line", aliceRow.specLine == "Spec: Protection (Dual: Fury)")
check(
	"tooltip_shows_full_profile_details: professions line",
	aliceRow.profsLine == "Professions: Blacksmithing 300, Engineering 285"
)
check("tooltip_shows_full_profile_details: ilvl line", (aliceRow.ilvlLine or ""):find("iLvl 409.00", 1, true) ~= nil)
check(
	"tooltip_shows_full_profile_details: compact cells",
	aliceRow.specs.text == "Prot / Fury" and aliceRow.profs.text == "BS / Eng"
)
aliceRow:onHot(true)
local aliceTip = table.concat(GameTooltip.lines, "|")
check(
	"tooltip_shows_full_profile_details: mouse hover shows all three lines",
	aliceTip:find("Spec: Protection (Dual: Fury)", 1, true) ~= nil
		and aliceTip:find("Professions: Blacksmithing 300, Engineering 285", 1, true) ~= nil
		and aliceTip:find("iLvl 409.00", 1, true) ~= nil
		and aliceTip:find("Need counter: " .. tostring(aliceItem.need or 0), 1, true) ~= nil
)
aliceRow:onHot(false)
aliceRow.padFocused = true
aliceRow:onHot(true)
check(
	"tooltip_shows_full_profile_details: PadNav focus shows identical lines",
	table.concat(GameTooltip.lines, "|") == aliceTip
)
aliceRow:onHot(false)

-- A reporting profile with no ilvl entry is 'waiting', never 'noaddon': the member
-- answered (PROFILE arrived), only the level is missing. Inspect-only stays noaddon.
S.setGroup({ "Alice", "Bob", "Cara", "Dora" })
seedFacts("Dora", { class = "WARRIOR", level = 60, spec = { active = "Fury", second = false } })
local function builtItem(name)
	for _, item in ipairs(rows.build({ name })) do
		return item
	end
end
local dora = builtItem("Dora-Realm")
-- check: reporting_profile_without_ilvl_waits
check("reporting_profile_without_ilvl_waits: ilvl state", dora.ilvlState == "waiting")
local _, doraProfileState = rows.profileFor(dora)
check("reporting_profile_without_ilvl_waits: never noaddon in profileFor", doraProfileState ~= "noaddon")
local doraRow = bind(dora)
check(
	"reporting_profile_without_ilvl_waits: waiting mark",
	doraRow.waitMark.shown == true and doraRow.noAddonMark.shown == false
)
check("reporting_profile_without_ilvl_waits: waiting line", doraRow.ilvlLine == "iLvl: not reported yet")
check(
	"reporting_profile_without_ilvl_waits: waiting hint",
	(doraRow.ilvlHint or ""):find("has sent no item level", 1, true) ~= nil
)
local eve = builtItem("Eve-Realm")
eve.profile = { specName = "Fury", source = "inspect" }
check("reporting_profile_without_ilvl_waits: inspect-only stays noaddon", eve.ilvlState == "noaddon")
local eveRow = bind(eve)
check(
	"reporting_profile_without_ilvl_waits: inspect-only no-addon mark",
	eveRow.noAddonMark.shown == true and eveRow.waitMark.shown == false
)
check("reporting_profile_without_ilvl_waits: inspect-only line", eveRow.ilvlLine == "iLvl: no reply yet")
-- The whole inspect-only row reads as no-reply: Profs dash + "no reply yet"
-- (matching iLvl), while Specs still shows the inspected active spec.
check(
	"reporting_profile_without_ilvl_waits: inspect-only profs dash and no-reply line",
	eveRow.profs.text == "-" and eveRow.profsLine == "Professions: no reply yet"
)
check(
	"reporting_profile_without_ilvl_waits: inspect-only spec still inspected",
	eveRow.specs.text == "Fury" and eveRow.specLine == "Spec: Fury (inspected)"
)
-- An inspect-sourced entry for a member who DID answer (ilvl ok) stays pending:
-- their PROFILE may still arrive, so Profs keeps "?" / "not reported yet".
S.setGroup({ "Frank" })
seedFacts("Frank", { class = "WARRIOR", level = 60, ilvl = 400 })
ilvl.onVer("Frank-Realm", { "0.2.0" })
local frank = builtItem("Frank-Realm")
frank.profile = { specName = "Fury", source = "inspect" }
check("reporting_profile_without_ilvl_waits: inspected member who answered ilvl is ok", frank.ilvlState == "ok")
local frankRow = bind(frank)
check(
	"reporting_profile_without_ilvl_waits: answered inspected profs stays pending",
	frankRow.profs.text == "?" and frankRow.profsLine == "Professions: not reported yet"
)
check(
	"reporting_profile_without_ilvl_waits: answered inspected spec still inspected",
	frankRow.specs.text == "Fury" and frankRow.specLine == "Spec: Fury (inspected)"
)

-- Confirmed absent Dual Spec (secondSpec == false): mouse hover, PadNav focus,
-- and the Master Looter Inspector Raider Profile all share specLine and must
-- mark it, while host-inspected addon-less entries keep (inspected).
S.setGroup({ "Grace", "Heidi" })
seedFacts("Grace", {
	class = "DRUID",
	level = 60,
	spec = { active = "Balance", second = false },
	professions = {},
})
seedFacts("Heidi", {
	class = "DRUID",
	level = 60,
	spec = { active = false, second = false },
	professions = {},
})
local graceItem = builtItem("Grace-Realm")
local graceRow = bind(graceItem)
-- check: tooltip_marks_absent_dual_spec
check(
	"tooltip_marks_absent_dual_spec: Balance cell and line mark confirmed no dual",
	graceRow.specs.text == "Bal / -" and graceRow.specLine == "Spec: Balance (Dual: None)"
)
graceRow:onHot(true)
local graceMouseTip = table.concat(GameTooltip.lines, "|")
check(
	"tooltip_marks_absent_dual_spec: mouse hover shows Spec: Balance (Dual: None)",
	graceMouseTip:find("Spec: Balance (Dual: None)", 1, true) ~= nil
)
graceRow:onHot(false)
graceRow.padFocused = true
graceRow:onHot(true)
check(
	"tooltip_marks_absent_dual_spec: PadNav focus shows identical Spec: Balance (Dual: None)",
	table.concat(GameTooltip.lines, "|") == graceMouseTip
)
graceRow:onHot(false)
local heidiItem = builtItem("Heidi-Realm")
local heidiRow = bind(heidiItem)
check(
	"tooltip_marks_absent_dual_spec: unspecialised cell and line mark confirmed no dual",
	heidiRow.specs.text == "-" and heidiRow.specLine == "Spec: None (Dual: None)"
)
heidiRow:onHot(true)
check(
	"tooltip_marks_absent_dual_spec: mouse hover shows Spec: None (Dual: None)",
	table.concat(GameTooltip.lines, "|"):find("Spec: None (Dual: None)", 1, true) ~= nil
)
heidiRow:onHot(false)
heidiRow.padFocused = true
graceRow.padFocused = false
heidiRow:onHot(true)
check(
	"tooltip_marks_absent_dual_spec: PadNav focus shows Spec: None (Dual: None)",
	table.concat(GameTooltip.lines, "|"):find("Spec: None (Dual: None)", 1, true) ~= nil
)
heidiRow:onHot(false)
check(
	"tooltip_marks_absent_dual_spec: inspected addon-less keeps (inspected)",
	eveRow.specLine == "Spec: Fury (inspected)" and eveRow.specs.text == "Fury"
)
do
	local inspPane = CreateFrame("Frame")
	inspPane:SetSize(381, 500)
	local inspPage = {}
	ns.standingsInspector.build(inspPane, inspPage, {})
	local insp = ns.standingsInspector
	local function inspectorSpec(item)
		insp.sync({ focused = item, host = true, canEdit = true })
		return insp.profileSpec.text
	end
	check(
		"tooltip_marks_absent_dual_spec: Inspector Raider Profile shows Spec: Balance (Dual: None)",
		inspectorSpec(graceItem) == "Spec: Balance (Dual: None)"
	)
	check(
		"tooltip_marks_absent_dual_spec: Inspector Raider Profile shows Spec: None (Dual: None)",
		inspectorSpec(heidiItem) == "Spec: None (Dual: None)"
	)
	check(
		"tooltip_marks_absent_dual_spec: Inspector keeps inspected wording",
		inspectorSpec(eve) == "Spec: Fury (inspected)"
	)
end

S.realPrint("test_ilvl_rows ok\n")
