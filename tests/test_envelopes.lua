-- test_envelopes.lua -- LVR1 v2 IP-only codec, rejection of older versions, import swap, templates.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local function host()
	local ns = S.fullLoad()
	S.setGroup({ "Alice" })
	S.lootMethod = { 2, 0, nil }
	return ns, ns.session, ns.importexport
end

local ns, session, ie = host()
session.state.epoch, session.state.seq = 3, 9
session.row("Alice-Realm", true).ip = 65
session.row("Absent-Realm", true).ip = 40
ns.templates.save(19019, { specs = { "Warrior:Arms" }, professions = { "Blacksmithing" }, note = "tank first" })
ns.logs.append({
	epoch = 3,
	seq = 9,
	time = 1,
	category = "award",
	actor = "Me",
	target = "Alice",
	delta = "+5 IP",
	reason = "x",
	ipAfter = 65,
})

-- Session string: IP-only standings, version 2, absent members included.
local sessionText = assert(ie.export("S"))
check("header", sessionText:sub(1, 5) == "LVR1:")
local scratch = assert(ie.decode(sessionText))
check(
	"session carries v2 absent members without ep",
	scratch.v == 2
		and scratch.k == "S"
		and scratch.rows["Absent-Realm"].ip == 40
		and scratch.rows["Alice-Realm"].ip == 65
		and scratch.rows["Alice-Realm"].ep == nil
)
check("session has no templates or logs", scratch.templates == nil and scratch.logs == nil)

-- Archive string: templates and logs too.
local archiveText = assert(ie.export("A"))
scratch = assert(ie.decode(archiveText))
check("archive carries templates and logs", scratch.templates[19019].note == "tank first" and #scratch.logs == 1)

-- Named failures; live state untouched.
local rowsBefore = session.state.rows
local function fails(label, text, cause)
	local result, reason = ie.import(text, {})
	check(label .. " rejected", result == nil)
	check(label .. " names the cause: " .. tostring(reason), reason and reason:find(cause, 1, true) ~= nil)
	check(
		label .. " leaves live state",
		session.state.rows == rowsBefore and session.row("Absent-Realm") ~= nil and session.epoch() == 3
	)
end
local function craft(envelope)
	S.cbor[#S.cbor + 1] = envelope
	return "LVR1:" .. C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString("CBOR" .. #S.cbor))
end
fails("bad header", "XYZ:abcd", "LVR1: header")
fails("mockup FVR1 string", "FVR1:abcd", "FVR1")
fails("empty body", "LVR1:", "no data")
fails("bad base64", "LVR1:zz", "base64 decoding")
fails("not a string", nil, "nothing to import")
fails(
	"older v1 EP/IP string rejected",
	craft({ v = 1, k = "S", standings = { { n = "A-R", e = 500, i = 10 } } }),
	"unsupported version 1"
)
fails("future v3 string rejected", craft({ v = 3, k = "S", standings = {} }), "unsupported version 3")
fails("garbage data", "LVR1:" .. C_EncodingUtil.EncodeBase64(C_EncodingUtil.CompressString("nope")), "corrupt")
fails("unknown kind", craft({ v = 2, k = "Z", standings = {} }), "unknown string kind")
fails("missing standings", craft({ v = 2, k = "S" }), "standings are missing")
fails("invalid row name", craft({ v = 2, k = "S", standings = { { n = "", i = 1 } } }), "invalid name")
fails("negative IP", craft({ v = 2, k = "S", standings = { { n = "A-R", i = -1 } } }), "invalid IP")
fails("fractional IP", craft({ v = 2, k = "S", standings = { { n = "A-R", i = 1.5 } } }), "invalid IP")
fails("duplicate row", craft({ v = 2, k = "S", standings = { { n = "A-R", i = 1 }, { n = "A-R", i = 2 } } }), "repeats")
fails("over-large value", craft({ v = 2, k = "S", standings = { { n = "A-R", i = 1e9 } } }), "invalid IP")
fails(
	"bad template",
	craft({ v = 2, k = "A", standings = {}, templates = { [1] = { specs = { "nocolon" } } } }),
	"Class:Spec"
)
fails("bad log entry", craft({ v = 2, k = "A", standings = {}, logs = { { category = "x" } } }), "epoch and seq")

-- Codec step failures name their step.
S.codecFail.serialize = true
check("serialize failure named", select(2, ie.export("S")) == "serialization failed")
S.codecFail = { compress = true }
check("compress failure named", select(2, ie.export("S")) == "compression failed")
S.codecFail = { encode = true }
check("encode failure named", select(2, ie.export("S")) == "base64 encoding failed")
S.codecFail = {}

-- Session import: standings swap, local templates kept, fresh chain, empty live log but the import.
local swapped = assert(ie.import(sessionText, { ["Alice-Realm"] = true }))
check(
	"fresh chain past the highest epoch",
	swapped.epoch == 4 and session.seq() == 1 and session.state.importEpoch == 4
)
check("standings swapped in", session.row("Alice-Realm").ip == 65 and session.row("Absent-Realm").ip == 40)
check("local templates kept on session import", ns.templates.get(19019) ~= nil)
check("live log is the import alone", ns.logs.count() == 1 and ns.logs.newestFirst()[1].category == "import")
check("export prompt and follow-up", swapped.exportPrompt and #swapped.followup.rows == 1 and swapped.kind == "S")

-- Archive import: templates restored, archived logs become read-only history.
ns, session, ie = host()
ns.templates.save(1, { note = "local only" })
local imported = assert(ie.import(archiveText, {}))
check("archive kind", imported.kind == "A")
check("archive templates replace local", ns.templates.get(19019).note == "tank first" and ns.templates.get(1) == nil)
check("archived logs are read-only history", #ns.logs.history() == 1 and ns.logs.count() == 1)
check("history never joins live order", ns.logs.newestFirst()[1].category == "import")

-- Partial marker travels with the string.
ns, session, ie = host()
session.state.partial = true
local partialText = assert(ie.export("S"))
ns, session, ie = host()
assert(ie.import(partialText, {}))
check("partial export imports as partial", session.isPartial() == true)
ns, session, ie = host()
assert(ie.import(assert(ie.export("S")), {}))
check("full import clears partial", session.isPartial() == false)

-- Non-host refused with no change.
ns, session, ie = host()
S.lootMethod = { 2, 1, nil }
local before = session.epoch()
local refused, why = ie.import(sessionText, {})
check("non-host import refused", refused == nil and why:find("Master Looter") ~= nil and session.epoch() == before)
S.lootMethod = { 2, 0, nil }

-- Templates: overwrite, forget, validation, defaults.
ns, session = host()
local templates = ns.templates
check("untagged default enables all", #templates.forItem(5).specs == 0 and templates.forItem(5).note == "")
assert(
	templates.save(
		5,
		{ specs = { "Mage:Fire", "Mage:Fire", "Priest:Holy" }, professions = { "Tailoring" }, note = "n" }
	)
)
check("tags de-duplicated and sorted", templates.get(5).specs[1] == "Mage:Fire" and #templates.get(5).specs == 2)
assert(templates.save(5, { specs = {}, note = "second" }))
check("save overwrites", templates.get(5).note == "second" and #templates.get(5).specs == 0)
check("template round-trips to socket", templates.forItem(5).note == "second")
check("forget removes", templates.forget(5) and templates.get(5) == nil and templates.forget(5) == false)
check(
	"note over 42 refused",
	select(2, templates.save(5, { note = string.rep("n", 43) })) == "note is longer than 42 characters"
)
check("42-char note accepted", templates.save(5, { note = string.rep("n", 42) }) ~= nil)
check(
	"bad spec key refused",
	select(2, templates.save(5, { specs = { "Mage" } })) == "spec tag must look like Class:Spec"
)
check("bad item id refused", select(2, templates.save(0, {})) == "item id is required")
check("count", templates.count() == 1)
check("replaceAll validates", templates.replaceAll({ [9] = { specs = { "bad" } } }) == nil and templates.get(9) == nil)

-- A large database round-trips whole: 100 members, templates and a full log window.
ns, session, ie = host()
session.state.epoch = 2
for index = 1, 100 do
	local row = session.row("Raider" .. index .. "-Stormrage", true)
	row.ip = index % 37
end
for id = 1, 25 do
	ns.templates.save(id, { specs = { "Mage:All" }, professions = { "Mining" }, note = "n" .. id })
end
for seq = 1, 230 do
	ns.logs.append({
		epoch = 2,
		seq = seq,
		time = seq,
		category = "adjust",
		actor = "Me-Realm",
		target = "Raider1-Stormrage",
		delta = "+1 IP",
		reason = "r" .. seq,
		ipAfter = 1,
	})
end
local big = assert(ie.export("A"))
local decoded = assert(ie.decode(big))
local count = 0
for _ in pairs(decoded.rows) do
	count = count + 1
end
check(
	"100 rows, 25 templates and the 200-entry window travel",
	count == 100 and #decoded.logs == 200 and decoded.templates[25].note == "n25"
)
ns, session, ie = host()
assert(ie.import(big, {}))
check(
	"the import restores every row, template and archived log",
	session.count() == 100
		and session.row("Raider100-Stormrage").ip == (100 % 37)
		and ns.templates.count() == 25
		and #ns.logs.history() == 200
)
check("the live chain restarts with the import alone", ns.logs.count() == 1 and session.seq() == 1)

-- Catalog and attribution.
check("catalog entry", ns.itemEntry(19019).name:find("Thunderfury", 1, true) ~= nil and ns.itemEntry(1) == nil)
check("attribution link", ns.ATTRIBUTION_URL == "https://foreverdb.net")

print = S.realPrint
io.write("test_envelopes ok\n")
