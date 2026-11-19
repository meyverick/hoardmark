-- test_mutations.lua -- IP-only ledger mutations, refusals, replication, gap replay, watermarks.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local serverTime = 1700000100
GetServerTime = function()
	return serverTime
end

local function host()
	local ns = S.fullLoad()
	S.setGroup({ "Alice" })
	S.lootMethod = { 2, 0, nil }
	return ns, ns.session, ns.mut
end

local ns, session, mut = host()

-- Removed EP/bulk/resetAll surfaces stay gone.
check("bulk removed", mut.bulk == nil)
check("resetAll removed", mut.resetAll == nil)

-- Sealed wins charge by tier: Need with price, free need at 0, free greed, free roll.
local result = assert(mut.award("Alice-Realm", ns.TIER.NEED, 40, "[Sword]"))
check("Need win charges 40 IP", result.seq == 1 and result.charged == 40 and session.row("Alice-Realm").ip == 40)
check(
	"Need win log shows +40 IP",
	ns.logs.newestFirst()[1].delta == "+40 IP" and ns.logs.newestFirst()[1].category == "award"
)

result = assert(mut.award("Alice-Realm", ns.TIER.NEED, 0, "[Ring]"))
check("Need win at 0 IP leaves balance unchanged", result.charged == 0 and session.row("Alice-Realm").ip == 40)
check("Need win at 0 IP logs as free need", ns.logs.newestFirst()[1].delta == "free need")

result = assert(mut.award("Alice-Realm", ns.TIER.GREED, 99, "[Cloak]"))
check(
	"free greed logged and uncharged",
	result.charged == 0 and session.row("Alice-Realm").ip == 40 and ns.logs.newestFirst()[1].delta == "free greed"
)

result = assert(mut.award("Alice-Realm", ns.TIER.ROLL, 99, "[Shield]"))
check(
	"free roll logged and uncharged",
	result.charged == 0 and session.row("Alice-Realm").ip == 40 and ns.logs.newestFirst()[1].delta == "free roll"
)

check(
	"deltaText helper covers all four cases",
	mut.deltaText("N", 40) == "+40 IP"
		and mut.deltaText("N", 0) == "free need"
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
check("adjust refused while a draw is open", select(2, mut.adjust("Alice-Realm", 10, "Correction")) == "a draw is open")
check("new session refused while a draw is open", select(2, mut.newSession("Correction")) == "a draw is open")
check("import refused while a draw is open", select(2, mut.importSwap({}, "x", {})) == "a draw is open")
ns.draw = nil

local seqBefore = session.seq()
check("empty reason refused", select(2, mut.adjust("Alice-Realm", 10, "   ")) == "a reason is required")
check(
	"over-long reason refused",
	select(2, mut.adjust("Alice-Realm", 10, string.rep("r", 81))) == "reason is longer than 80 characters"
)
check("80 characters accepted", mut.adjust("Alice-Realm", 10, string.rep("r", 80)) ~= nil)
check("zero amount refused", mut.adjust("Alice-Realm", 0, "Correction") == nil)
check("amount over 50000 refused", mut.adjust("Alice-Realm", 50001, "Correction") == nil)
check("amount 50000 accepted", mut.adjust("Alice-Realm", 50000, "Correction") ~= nil)
check("refusals bump nothing", session.seq() == seqBefore + 2)
for _, preset in ipairs(mut.PRESETS) do
	check("preset reason " .. preset, mut.validReason(preset) == preset)
end
check("three presets without Attendance or Boss kill", #mut.PRESETS == 3)
S.lootMethod = { 2, 1, nil }
check(
	"non-host refused",
	select(2, mut.adjust("Alice-Realm", 10, "Correction")) == "only the Master Looter can change standings"
)
S.lootMethod = { 2, 0, nil }

-- Adjust floors at zero and logs the clamped IP result.
ns, session, mut = host()
session.row("Alice-Realm", true).ip = 30
local adjusted = assert(mut.adjust("Alice-Realm", -100, "Correction"))
check("floored at zero", session.row("Alice-Realm").ip == 0 and adjusted.rows[1].ip == 0)
check("clamped delta logged", ns.logs.newestFirst()[1].delta == "-30 IP")
adjusted = assert(mut.adjust("Alice-Realm", 25, "Loot received"))
check("signed up button", session.row("Alice-Realm").ip == 25 and ns.logs.newestFirst()[1].delta == "+25 IP")

-- Step range and default.
check("step defaults to 100", mut.getStep() == 100)
check("step clamps", mut.setStep(0) == 1 and mut.setStep(99999) == 10000 and mut.setStep("x") == 100)

-- New session: zeroes every tracked player's IP (absent included), stamps sessionStart, requires reason.
ns, session, mut = host()
session.row("Alice-Realm", true).ip = 300
session.row("Absent-Realm", true).ip = 40
local before = session.seq()
serverTime = 1700009999
local reset = assert(mut.newSession("Raid night"))
check(
	"new session zeroes IP for all including absent",
	session.row("Alice-Realm").ip == 0 and session.row("Absent-Realm").ip == 0
)
check("new session stamps sessionStart", session.sessionStart() == 1700009999 and reset.sessionStart == 1700009999)
check(
	"new session bumps seq and records watermark",
	session.seq() == before + 1 and reset.op == "SESSION" and session.state.watermarks.SESSION ~= nil
)
check("new session needs a reason", select(2, mut.newSession("")) == "a reason is required")

-- Import swap: fresh chain past highest seen epoch, seq restarts at 1, IP-only rows.
ns, session, mut = host()
session.state.epoch, session.state.seq, session.highestVerified = 4, 30, 6
session.row("Old-Realm", true)
local swapped = assert(
	mut.importSwap(
		{ ["New-Realm"] = { ip = 10 }, ["Alice-Realm"] = { ip = 0 } },
		"Import baseline",
		{ ["Alice-Realm"] = true }
	)
)
check("epoch past the highest seen", swapped.epoch == 7 and session.epoch() == 7 and session.state.importEpoch == 7)
check(
	"seq restarts at 1 with the import as first entry",
	session.seq() == 1 and ns.logs.count() == 1 and ns.logs.newestFirst()[1].category == "import"
)
check("old rows gone, new rows in", session.row("Old-Realm") == nil and session.row("New-Realm").ip == 10)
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

-- Free need replicates as free need on peers.
local freeNeed = assert(mut.award("Alice-Realm", ns.TIER.NEED, 0, "[Ring]"))
peerNs.mutwire.onValidate("Me-Realm", ns.mutwire.validateFields(freeNeed, "3:2", "[Ring]"))
check(
	"peer logs free need",
	peerNs.logs.newestFirst()[1].delta == "free need" and peerSession.row("Alice-Realm").ip == 40
)

-- ADJUST replicates Name~ip rows.
ns, session, mut = host()
session.state.epoch = 3
session.row("Alice-Realm", true).ip = 10
local adjResult = assert(mut.adjust("Alice-Realm", 25, "Correction"))
local adjustFields = ns.mutwire.adjustFields(adjResult)
local chunks = assert(ns.chunk("ADJUST", "a1", adjustFields))
local assembled
for _, text in ipairs(chunks) do
	assembled = ns.assemble("Me-Realm", ns.decode(text)) or assembled
end
peer()
peerSession.state.epoch = 3
peerNs.mutwire.onAdjust("Me-Realm", assembled)
check(
	"peer applies Name~ip adjust row",
	peerSession.row("Alice-Realm").ip == 35 and peerSession.row("Alice-Realm").seq == adjResult.seq
)
check("peer logs the adjust", peerNs.logs.newestFirst()[1].category == "adjust")

-- OP=SESSION replicates to absent rows and syncs sessionStart.
ns, session, mut = host()
session.state.epoch = 3
session.row("Alice-Realm", true).ip = 90
session.row("Absent-Realm", true).ip = 90
serverTime = 1700055555
local op = assert(mut.newSession("Fresh raid"))
local opFields = ns.mutwire.opFields(op)
peer()
peerSession.state.epoch = 3
peerSession.row("Absent-Realm", true).ip = 90
peerNs.mutwire.onOp("Me-Realm", opFields)
check("OP zeroes absent rows on peers", peerSession.row("Absent-Realm").ip == 0)
check("OP syncs sessionStart on peers", peerSession.sessionStart() == 1700055555)
check("OP logged on peers", peerNs.logs.newestFirst()[1].category == "session")
peerNs.mutwire.onOp("Me-Realm", opFields)
check("duplicate OP is stale", peerNs.logs.count() == 1)

-- OP=IMPORT on a peer clears non-present rows and marks partial.
peer()
peerSession.state.epoch = 3
peerSession.row("Ghost-Realm", true)
peerSession.row("Alice-Realm", true)
peerNs.mutwire.onOp("Me-Realm", { "6", "1", "IMPORT", "6", "Me-Realm", "Import baseline", "2 rows", "1700066666" })
check(
	"peer import clears absent rows and marks partial",
	peerSession.row("Ghost-Realm") == nil and peerSession.row("Alice-Realm") ~= nil and peerSession.isPartial()
)
check(
	"peer import baseline",
	peerSession.state.importEpoch == 6 and peerSession.seq() == 1 and peerNs.logs.count() == 1
)

-- Gap replay: historical SESSION ops touch only rows older than the op.
peer()
local rows = peerSession.state.rows
rows["Old-Realm"] = { ip = 300, seq = 2 }
rows["Fresh-Realm"] = { ip = 300, seq = 12 }
local replayed = peerNs.mutwire.replayLogs({
	{ epoch = 1, seq = 10, category = "session", target = "All", delta = "", reason = "", actor = "" },
	{ epoch = 1, seq = 11, category = "award", target = "x", delta = "", reason = "", actor = "" },
})
check("only session op entries replay", replayed == 1)
check("older row gets the op", rows["Old-Realm"].ip == 0 and rows["Old-Realm"].seq == 10)
check("current present row is never rolled back", rows["Fresh-Realm"].ip == 300)
peerSession.state.importEpoch = 5
rows["Old-Realm"].ip = 50
rows["Old-Realm"].seq = 1
check("pre-import ops never replay", peerNs.mutwire.replayLogs({
	{ epoch = 4, seq = 3, category = "session", target = "All", delta = "", reason = "", actor = "" },
}) == 0)
check("pre-import op leaves rows alone", rows["Old-Realm"].ip == 50)

-- Ops evicted past the 200-entry log cap still apply through snapshot watermarks.
peer()
rows = peerSession.state.rows
rows["Absent-Realm"] = { ip = 300, seq = 2 }
rows["Present-Realm"] = { ip = 300, seq = 2 }
local snapshot = {
	epoch = 1,
	seq = 400,
	importEpoch = 0,
	partial = true,
	rows = { { name = "Present-Realm", ip = 5 } },
	watermarks = { SESSION = { epoch = 1, seq = 250 } },
}
check("snapshot with watermarks applies", peerSession.adopt(snapshot) == "applied")
check("watermarks reach the absent row", rows["Absent-Realm"].ip == 0)
check("present row at the snapshot sequence is not rolled back", rows["Present-Realm"].ip == 5)
check("watermarks persist", peerSession.state.watermarks.SESSION.seq == 250)

-- Gap triggers one rate-limited state+log resync; repeats stay silent.
peer()
peerSession.state.epoch, peerSession.state.seq = 3, 1
peerNs.mutwire.onValidate("Me-Realm", { "3:9", "3", "9", "Alice-Realm", "N", "10", "10", "0", "Me-Realm", "" })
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
peerNs.mutwire.onValidate("Me-Realm", { "3:9", "3", "9", "Alice-Realm", "N", "10", "10", "0", "Me-Realm", "" })
check("duplicate gap delivery stays silent", #S.sent == sentAfterGap)

-- In-memory writes mutate the saved tables.
ns, session, mut = host()
local db = {}
session.loadSaved(db)
assert(mut.adjust("Alice-Realm", 77, "Correction"))
check("write-through to saved profile", db.profiles[session.key].rows["Alice-Realm"].ip == 77)
check("logs write through", #db.profiles[session.key].logs == 1)
check(
	"watermarks write through",
	(function()
		assert(mut.newSession("Correction"))
		return db.profiles[session.key].watermarks.SESSION ~= nil
	end)()
)

print = S.realPrint
io.write("test_mutations ok\n")
