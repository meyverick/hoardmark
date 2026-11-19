-- test_session.lua -- IP-only session ledger: charge, epochs, merge adoption, keying, persistence, logs.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local serverTime = 1700000000
GetServerTime = function()
	return serverTime
end

local ns = S.fullLoad()
S.setGroup({ "Alice" })
local session, logs = ns.session, ns.logs

-- Removed EP/PR surface stays gone.
check("DEFAULT_EP removed", session.DEFAULT_EP == nil)
check("PR_BASE removed", session.PR_BASE == nil)
check("compare removed", session.compare == nil)
check("priority removed", session.priority == nil)

-- New player default, sessionStart stamp on first row, and charge rules.
check("sessionStart starts at 0 before first row", session.sessionStart() == 0)
local row = session.row("Alice-Realm", true)
check("new player starts at 0 IP only", row.ip == 0 and row.ep == nil)
check("first row stamps sessionStart", session.sessionStart() == serverTime)

local _, seq1, _, charged = session.charge("Alice-Realm", ns.TIER.NEED, 40)
check("need charges price", charged == 40 and row.ip == 40 and seq1 == 1 and row.seq == 1)
_, _, _, charged = session.charge("Alice-Realm", ns.TIER.NEED, 0)
check("free need charges zero", charged == 0 and row.ip == 40 and session.seq() == 2)
_, _, _, charged = session.charge("Alice-Realm", ns.TIER.GREED, 50)
check("greed charges zero", charged == 0 and row.ip == 40 and session.seq() == 3)
_, _, _, charged = session.charge("Alice-Realm", ns.TIER.ROLL, 99)
check("roll charges zero", charged == 0 and row.ip == 40 and session.seq() == 4)

-- Epoch rules.
session.state.epoch, session.state.seq, session.highestVerified = 2, 5, 2
check("non-host claim never raises", session.noteClaim(9, false) == false and session.highestVerified == 2)
check("claims >50 past local are anomalies", session.noteClaim(60, true) == false and session.anomalies == 1)
check("host claim raises verified", session.noteClaim(4, true) and session.highestVerified == 4)
check("claim is max(local, verified)+1", session.claim() == 5 and session.seq() == 5)
check("peer adopts host epoch exactly", session.adoptEpoch(7) and session.epoch() == 7)
check("peer never adopts a lower epoch", session.adoptEpoch(3) == false and session.epoch() == 7)

-- Stale drop and VALIDATE apply-once.
session.state.rows = {}
session.state.epoch, session.state.seq = 7, 10
check("stale validate dropped", session.applyValidate(7, 10, "Alice-Realm", 1) == "stale")
check("older epoch dropped", session.applyValidate(6, 99, "Alice-Realm", 1) == "stale")
check("next validate applies", session.applyValidate(7, 11, "Alice-Realm", 40) == "applied")
check("values from the message", session.row("Alice-Realm").ip == 40 and session.row("Alice-Realm").seq == 11)
check("duplicate dropped, no double charge", session.applyValidate(7, 11, "Alice-Realm", 80) == "stale")
check("ip unchanged by duplicate", session.row("Alice-Realm").ip == 40)
check("sequence gap flagged", session.applyValidate(7, 15, "Alice-Realm", 50) == "gap")

-- Merge adoption: stamping, absent rows kept, importEpoch clearing vs takeover preservation.
session.state.rows = {
	["Alice-Realm"] = { ip = 0, seq = 3 },
	["Absent-Realm"] = { ip = 20, seq = 3 },
}
session.state.epoch, session.state.seq, session.state.importEpoch, session.state.partial = 7, 15, 0, false
local snap = {
	epoch = 7,
	seq = 20,
	importEpoch = 0,
	partial = true,
	sessionStart = 1700001234,
	rows = { { name = "Alice-Realm", ip = 50 }, { name = "Bob-Realm", ip = 0 } },
}
check("snapshot applies", session.adopt(snap) == "applied")
check(
	"adopted rows stamped with snapshot.seq",
	session.row("Alice-Realm").seq == 20 and session.row("Bob-Realm").seq == 20
)
check("adopted values and sessionStart", session.row("Alice-Realm").ip == 50 and session.sessionStart() == 1700001234)
check(
	"absent member survives merge untouched",
	session.row("Absent-Realm").ip == 20 and session.row("Absent-Realm").seq == 3
)
check("plain adoption is not partial", session.isPartial() == false)
check("stale snapshot ignored", session.adopt(snap) == "stale" and session.seq() == 20)

-- Takeover or recovery epoch bump preserves absent rows.
local takeover = { epoch = 8, seq = 0, importEpoch = 0, partial = true, rows = { { name = "Alice-Realm", ip = 50 } } }
check("takeover applies", session.adopt(takeover, { recovery = true }) == "applied")
check("takeover preserves absent rows", session.row("Absent-Realm") ~= nil)
check("recovery from a replica marks partial", session.isPartial() == true)
session.clearPartial()

-- importEpoch advance clears non-present rows.
local import = { epoch = 9, seq = 1, importEpoch = 9, partial = true, rows = { { name = "Alice-Realm", ip = 0 } } }
check("import snapshot applies", session.adopt(import) == "applied")
check("import clears absent rows", session.row("Absent-Realm") == nil and session.row("Bob-Realm") == nil)
check("importEpoch baseline moves", session.state.importEpoch == 9 and session.isPartial())

-- Snapshot is a sorted present subset with IP-only rows.
session.state.rows = { ["Zed-Realm"] = { ip = 10, seq = 1 }, ["Amy-Realm"] = { ip = 20, seq = 1 } }
local out = session.snapshot({ ["Zed-Realm"] = true, ["Amy-Realm"] = true, ["Ghost-Realm"] = true })
check(
	"snapshot sorted by name, unknown names skipped, no ep",
	#out.rows == 2 and out.rows[1].name == "Amy-Realm" and out.rows[1].ip == 20 and out.rows[1].ep == nil
)
check("snapshot carries scope marker", out.partial == true)

-- Keying: per guild, realm, faction; named local profile for guildless hosts.
local db = {}
S.guild, S.faction = "Night Watch", "Alliance"
session.loadSaved(db)
session.row("Alice-Realm", true).ip = 65
local guildKey = session.key
S.faction = "Horde"
session.loadSaved(db)
check("faction keeps profiles apart", session.key ~= guildKey and session.row("Alice-Realm") == nil)
S.guild, S.faction = nil, "Alliance"
_G.HoardmarkChar = {} -- a guildless character with no remembered key binds its local profile at once
session.loadSaved(db)
check("guildless host gets a named local profile", session.key:find("^local:") ~= nil)
check("local profile is fresh", session.row("Alice-Realm") == nil)
S.guild = "Night Watch"
session.loadSaved(db)
check("guild profile restores unchanged", session.row("Alice-Realm").ip == 65)

-- Persistence: in-memory writes mutate the saved table; a reload restores IP and sessionStart.
session.charge("Alice-Realm", ns.TIER.NEED, 25)
check("write-through to the saved table", db.profiles[session.key].rows["Alice-Realm"].ip == 90)
local reloaded = {}
for k, v in pairs(db) do
	reloaded[k] = v
end
S.fullLoad()
local fresh = _G.Hoardmark
fresh.session.loadSaved(reloaded)
check(
	"reload restores rows, seq and sessionStart",
	fresh.session.row("Alice-Realm").ip == 90
		and fresh.session.seq() == 1
		and fresh.session.sessionStart() == serverTime
)

-- Log ordering, idempotency, window, joiner slice, pages.
ns = S.fullLoad()
logs = ns.logs
local function entry(epoch, seq, category)
	return {
		epoch = epoch,
		seq = seq,
		time = 100 + seq,
		category = category or "award",
		actor = "Me-Realm",
		target = "Alice-Realm",
		delta = "+10 IP",
		reason = "r",
		ipAfter = 10,
	}
end
check("insert", logs.append(entry(1, 2)))
check("insert before", logs.append(entry(1, 1)))
check("duplicate id ignored", logs.append(entry(1, 2)) == false)
check("later epoch sorts after", logs.append(entry(2, 1)))
check("ordered by epoch then seq", logs.recent(10)[1].seq == 1 and logs.recent(10)[3].epoch == 2)
check("newest first view", logs.newestFirst()[1].epoch == 2)
for seq = 2, 260 do
	logs.append(entry(3, seq))
end
check("live window bounded to 200", logs.count() == 200)
check("oldest evicted, newest kept", logs.newestFirst()[1].seq == 260 and logs.recent(200)[1].seq == 61)
check(
	"joiner slice is 50 oldest-first",
	#logs.recent() == 50 and logs.recent()[50].seq == 260 and logs.recent()[1].seq == 211
)
check("page holds 10 newest", #logs.page(1) == 10 and logs.page(1)[10].seq == 260)
check("page 2 steps back", logs.page(2)[10].seq == 250)
check(
	"archive history stays outside live order",
	(function()
		logs.setHistory({ entry(1, 1) })
		return #logs.history() == 1 and logs.count() == 200
	end)()
)

-- Wire round trip for a log entry.
local original = entry(4, 1, "adjust")
original.reason = "pipe | here"
local chunks = assert(ns.chunk("LOGENTRY", "L1", logs.toFields(original)))
local fields
for _, text in ipairs(chunks) do
	fields = ns.assemble("Me-Realm", ns.decode(text)) or fields
end
local back = logs.fromFields(fields)
check(
	"log entry round trips",
	back.reason == "pipe | here" and back.epoch == 4 and back.ipAfter == 10 and back.epAfter == nil
)
check("malformed entry rejected", logs.fromFields({ "x" }) == nil)

-- LOGENTRY after VALIDATE at the same (epoch, seq) inserts once; lane order never drops it.
ns = S.fullLoad()
session, logs = ns.session, ns.logs
session.state.epoch, session.state.seq = 5, 0
local validated = entry(5, 1, "award")
check("validate applies", session.applyValidate(5, 1, "Alice-Realm", 40, nil) == "applied")
ns.msgHandlers.LOGENTRY("Me-Realm", logs.toFields(validated))
check("LOGENTRY after VALIDATE inserts, not stale-dropped", logs.count() == 1)
ns.msgHandlers.LOGENTRY("Me-Realm", logs.toFields(validated))
check("repeat LOGENTRY dedups", logs.count() == 1)
session.state.seq = 1
check(
	"validate carrying the log inserts atomically",
	session.applyValidate(5, 2, "Alice-Realm", 45, entry(5, 2)) == "applied" and logs.count() == 2
)
ns.msgHandlers.LOGENTRY("Me-Realm", logs.toFields(entry(5, 2)))
check("late LOGENTRY dedups against the atomic insert", logs.count() == 2)

print = S.realPrint
io.write("test_session ok\n")
