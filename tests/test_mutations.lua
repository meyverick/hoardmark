-- test_mutations.lua -- ledger mutation paths, refusals, replication to peers, gap replay, watermarks.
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
	return ns, ns.session, ns.mut
end

local ns, session, mut = host()
local wire = ns.mutwire

-- Award: bumps seq, logs, free roll charges zero.
local result = assert(mut.award("Alice-Realm", ns.TIER.NEED, 140, "[Sword]"))
check("award bumps seq and logs", result.seq == 1 and ns.logs.count() == 1 and result.charged == 140)
check("award log shape", ns.logs.newestFirst()[1].delta == "+140 IP" and ns.logs.newestFirst()[1].category == "award")
result = assert(mut.award("Alice-Realm", ns.TIER.ROLL, 99, "[Shield]"))
check("free roll logged and uncharged", result.charged == 0 and ns.logs.newestFirst()[1].delta == "free roll")
result = assert(mut.award("Alice-Realm", ns.TIER.GREED, 99, "[Cloak]"))
check("free greed logged and uncharged", result.charged == 0 and ns.logs.newestFirst()[1].delta == "free greed")
check(
	"log text helper",
	mut.deltaText("N", 40) == "+40 IP"
		and mut.deltaText("G", 0) == "free greed"
		and mut.deltaText("R", 0) == "free roll"
)
check(
	"award works with a draw open",
	(function()
		ns.draw = {
			isOpen = function()
				return true
			end,
		}
		return mut.award("Alice-Realm", ns.TIER.NEED, 5, "x") ~= nil
	end)()
)

-- Refusals: open draw, non-host, bounded reason and amount.
check(
	"adjust refused while a draw is open",
	select(2, mut.adjust("Alice-Realm", "EP", 10, "Correction")) == "a draw is open"
)
check(
	"bulk refused while a draw is open",
	select(2, mut.bulk("EP", 10, "Attendance", { "Alice-Realm" })) == "a draw is open"
)
check("reset refused while a draw is open", select(2, mut.resetAll("Correction")) == "a draw is open")
check("import refused while a draw is open", select(2, mut.importSwap({}, "x", {})) == "a draw is open")
ns.draw = nil
local seqBefore = session.seq()
check("empty reason refused", select(2, mut.adjust("Alice-Realm", "EP", 10, "   ")) == "a reason is required")
check(
	"over-long reason refused",
	select(2, mut.adjust("Alice-Realm", "EP", 10, string.rep("r", 81))) == "reason is longer than 80 characters"
)
check("80 characters accepted", mut.adjust("Alice-Realm", "EP", 10, string.rep("r", 80)) ~= nil)
check("zero amount refused", mut.adjust("Alice-Realm", "EP", 0, "Correction") == nil)
check("amount over 50000 refused", mut.adjust("Alice-Realm", "EP", 50001, "Correction") == nil)
check("amount 50000 accepted", mut.adjust("Alice-Realm", "EP", 50000, "Correction") ~= nil)
check("bad category refused", mut.adjust("Alice-Realm", "XP", 5, "Correction") == nil)
check("refusals bump nothing", session.seq() == seqBefore + 2)
for _, preset in ipairs(mut.PRESETS) do
	check("preset reason " .. preset, mut.validReason(preset) == preset)
end
check("five presets", #mut.PRESETS == 5)
S.lootMethod = { 2, 1, nil }
check(
	"non-host refused",
	select(2, mut.adjust("Alice-Realm", "EP", 10, "Correction")) == "only the Master Looter can change standings"
)
S.lootMethod = { 2, 0, nil }

-- Adjust floors at zero and logs the clamped result, not the requested delta.
ns, session, mut = host()
session.row("Alice-Realm", true).ep = 30
local adjusted = assert(mut.adjust("Alice-Realm", "EP", -100, "Correction"))
check("floored at zero", session.row("Alice-Realm").ep == 0 and adjusted.rows[1].ep == 0)
check("clamped delta logged", ns.logs.newestFirst()[1].delta == "-30 EP")
adjusted = assert(mut.adjust("Alice-Realm", "IP", 25, "Attendance"))
check("signed up button", session.row("Alice-Realm").ip == 25 and ns.logs.newestFirst()[1].delta == "+25 IP")

-- Step range and default.
check("step defaults to 100", mut.getStep() == 100)
check("step clamps", mut.setStep(0) == 1 and mut.setStep(99999) == 10000 and mut.setStep("x") == 100)

-- Bulk: one seq for every affected row.
ns, session, mut = host()
local before = session.seq()
local bulk = assert(mut.bulk("IP", 50, "Boss kill", { "Zed-Realm", "Amy-Realm" }))
check("bulk bumps once", session.seq() == before + 1 and bulk.seq == session.seq())
check("bulk rows sorted and stamped", bulk.rows[1].name == "Amy-Realm" and session.row("Zed-Realm").seq == bulk.seq)
check("bulk adds", session.row("Amy-Realm").ip == 50 and ns.logs.newestFirst()[1].category == "bulk")

-- Resets.
ns, session, mut = host()
session.row("Alice-Realm", true).ep = 900
session.row("Alice-Realm").ip = 300
session.row("Absent-Realm", true).ep = 700
session.row("Absent-Realm").ip = 40
before = session.seq()
local reset = assert(mut.sessionReset("Attendance"))
check(
	"session reset keeps EP, zeroes IP for all",
	session.row("Alice-Realm").ep == 900 and session.row("Alice-Realm").ip == 0 and session.row("Absent-Realm").ip == 0
)
check("session reset bumps seq", session.seq() == before + 1 and reset.op == "SESSION")
session.row("Alice-Realm").ip = 10
assert(mut.resetAll("Correction"))
check(
	"reset all restores defaults for everyone incl. absent",
	session.row("Absent-Realm").ep == 500 and session.row("Absent-Realm").ip == 0 and session.row("Alice-Realm").ip == 0
)
check("watermarks recorded", session.state.watermarks.RESET ~= nil and session.state.watermarks.SESSION ~= nil)
check("reset needs a reason", select(2, mut.resetAll("")) == "a reason is required")

-- Import swap: fresh chain past the highest seen epoch, seq restarts at 1, logs empty but the import.
ns, session, mut = host()
session.state.epoch, session.state.seq, session.highestVerified = 4, 30, 6
session.row("Old-Realm", true)
local swapped = assert(
	mut.importSwap(
		{ ["New-Realm"] = { ep = 800, ip = 10 }, ["Alice-Realm"] = { ep = 600, ip = 0 } },
		"Import baseline",
		{ ["Alice-Realm"] = true }
	)
)
check("epoch past the highest seen", swapped.epoch == 7 and session.epoch() == 7 and session.state.importEpoch == 7)
check(
	"seq restarts at 1 with the import as first entry",
	session.seq() == 1 and ns.logs.count() == 1 and ns.logs.newestFirst()[1].category == "import"
)
check("old rows gone, new rows in", session.row("Old-Realm") == nil and session.row("New-Realm").ep == 800)
check("present-subset follow-up and export prompt", #swapped.followup.rows == 1 and swapped.exportPrompt == true)
check("import clears partial", session.isPartial() == false)

-- Peers: VALIDATE, ADJUST, OP apply from the wire fields.
local peerNs, peerSession
local function peer()
	peerNs = S.fullLoad()
	S.setGroup({ "Alice" })
	peerSession = peerNs.session
	return peerNs, peerSession
end
ns, session, mut = host()
session.state.epoch = 3
local award = assert(mut.award("Alice-Realm", ns.TIER.NEED, 40, "[Axe]"))
local validateFields = ns.mutwire.validateFields(award, "3:1", "[Axe]")
peer()
peerSession.state.epoch, peerSession.state.seq = 3, 0
peerNs.mutwire.onValidate("Me-Realm", validateFields)
check("peer applies the charge from row values", peerSession.row("Alice-Realm").ip == 40 and peerNs.logs.count() == 1)
peerNs.mutwire.onValidate("Me-Realm", validateFields)
check("duplicate validate applies once", peerSession.row("Alice-Realm").ip == 40 and peerNs.logs.count() == 1)

ns, session, mut = host()
session.state.epoch = 3
session.row("Alice-Realm", true)
local bulkResult = assert(mut.bulk("EP", 25, "Attendance", { "Alice-Realm", "Bob-Realm" }))
local adjustFields = ns.mutwire.adjustFields(bulkResult)
local chunks = assert(ns.chunk("ADJUST", "a1", adjustFields))
local assembled
for _, text in ipairs(chunks) do
	assembled = ns.assemble("Me-Realm", ns.decode(text)) or assembled
end
peer()
peerSession.state.epoch = 3
peerNs.mutwire.onAdjust("Me-Realm", assembled)
check(
	"peer applies bulk rows under one seq",
	peerSession.row("Alice-Realm").ep == 525 and peerSession.row("Bob-Realm").seq == bulkResult.seq
)
check("peer logs the bulk", peerNs.logs.newestFirst()[1].category == "bulk")

-- OP entries replicate to absent rows (the crash-survival path).
ns, session, mut = host()
session.state.epoch = 3
session.row("Alice-Realm", true).ip = 90
session.row("Absent-Realm", true).ip = 90
local op = assert(mut.sessionReset("Attendance"))
local opFields = ns.mutwire.opFields(op)
peer()
peerSession.state.epoch = 3
peerSession.row("Absent-Realm", true).ip = 90
peerNs.mutwire.onOp("Me-Realm", opFields)
check("OP zeroes absent rows on peers", peerSession.row("Absent-Realm").ip == 0)
check("OP logged on peers", peerNs.logs.newestFirst()[1].category == "session")
peerNs.mutwire.onOp("Me-Realm", opFields)
check("duplicate OP is stale", peerNs.logs.count() == 1)

-- OP=IMPORT on a peer clears non-present rows and marks partial.
peer()
peerSession.state.epoch = 3
peerSession.row("Ghost-Realm", true)
peerSession.row("Alice-Realm", true)
peerNs.mutwire.onOp("Me-Realm", { "6", "1", "IMPORT", "6", "Me-Realm", "Import baseline", "2 rows" })
check(
	"peer import clears absent rows and marks partial",
	peerSession.row("Ghost-Realm") == nil and peerSession.row("Alice-Realm") ~= nil and peerSession.isPartial()
)
check(
	"peer import baseline",
	peerSession.state.importEpoch == 6 and peerSession.seq() == 1 and peerNs.logs.count() == 1
)

-- Gap replay: historical ops touch only rows older than the op.
peer()
local rows = peerSession.state.rows
rows["Old-Realm"] = { ep = 900, ip = 300, seq = 2 }
rows["Fresh-Realm"] = { ep = 900, ip = 300, seq = 12 }
local replayed = peerNs.mutwire.replayLogs({
	{ epoch = 1, seq = 10, category = "session", target = "All", delta = "", reason = "", actor = "" },
	{ epoch = 1, seq = 11, category = "award", target = "x", delta = "", reason = "", actor = "" },
})
check("only op entries replay", replayed == 1)
check(
	"older row gets the op",
	rows["Old-Realm"].ip == 0 and rows["Old-Realm"].ep == 900 and rows["Old-Realm"].seq == 10
)
check("current present row is never rolled back", rows["Fresh-Realm"].ip == 300)
peerSession.state.importEpoch = 5
rows["Old-Realm"].ip = 50
rows["Old-Realm"].seq = 1
check("pre-import ops never replay", peerNs.mutwire.replayLogs({
	{ epoch = 4, seq = 3, category = "reset", target = "All", delta = "", reason = "", actor = "" },
}) == 0)
check("pre-import op leaves rows alone", rows["Old-Realm"].ip == 50)

-- Ops evicted past the 200-entry log cap still apply through snapshot watermarks.
peer()
rows = peerSession.state.rows
rows["Absent-Realm"] = { ep = 900, ip = 300, seq = 2 }
rows["Present-Realm"] = { ep = 900, ip = 300, seq = 2 }
local snapshot = {
	epoch = 1,
	seq = 400,
	importEpoch = 0,
	partial = true,
	rows = { { name = "Present-Realm", ep = 650, ip = 5 } },
	watermarks = { SESSION = { epoch = 1, seq = 250 }, RESET = { epoch = 1, seq = 100 } },
}
check("snapshot with watermarks applies", peerSession.adopt(snapshot) == "applied")
check(
	"watermarks reach the absent row in sequence order",
	rows["Absent-Realm"].ep == 500 and rows["Absent-Realm"].ip == 0
)
check(
	"present row at the snapshot sequence is not rolled back",
	rows["Present-Realm"].ep == 650 and rows["Present-Realm"].ip == 5
)
check("watermarks persist", peerSession.state.watermarks.SESSION.seq == 250)

-- Gap triggers one rate-limited state+log resync; repeats stay silent.
peer()
peerSession.state.epoch, peerSession.state.seq = 3, 1
peerNs.mutwire.onValidate("Me-Realm", { "3:9", "3", "9", "Alice-Realm", "N", "10", "500", "10", "0", "Me-Realm", "" })
local resyncKinds = {}
for _, entry in ipairs(S.sent) do
	resyncKinds[#resyncKinds + 1] = entry.text:match("^HDM1|(%w+)")
end
local sawState, sawLogs = false, false
for _, kind in ipairs(resyncKinds) do
	if kind == "REQSTATE" then
		sawState = true
	elseif kind == "REQLOGS" then
		sawLogs = true
	end
end
check("gap requests state and logs", sawState and sawLogs)
local sentAfterGap = #S.sent
peerNs.mutwire.onValidate("Me-Realm", { "3:9", "3", "9", "Alice-Realm", "N", "10", "500", "10", "0", "Me-Realm", "" })
check("duplicate gap delivery stays silent", #S.sent == sentAfterGap)

-- In-memory writes mutate the saved tables.
ns, session, mut = host()
local db = {}
session.loadSaved(db)
assert(mut.adjust("Alice-Realm", "EP", 77, "Correction"))
check("write-through to saved profile", db.profiles[session.key].rows["Alice-Realm"].ep == 577)
check("logs write through", #db.profiles[session.key].logs == 1)
check(
	"watermarks write through",
	(function()
		assert(mut.resetAll("Correction"))
		return db.profiles[session.key].watermarks.RESET ~= nil
	end)()
)

print = S.realPrint
io.write("test_mutations ok\n")
