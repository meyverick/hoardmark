-- test_session.lua -- Need-counter ledger: charge, epochs, merge adoption, keying, persistence, logs.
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
-- check: new_player_starts_at_zero
check("new_player_starts_at_zero: first-seen player starts at 0", row.need == 0 and row.ip == nil and row.ep == nil)
check("first row stamps sessionStart", session.sessionStart() == serverTime)

-- check: need_win_charges_one_point
local _, seq1, _, charged = session.charge("Alice-Realm", ns.TIER.NEED)
check(
	"need_win_charges_one_point: a Need win charges exactly one",
	charged == 1 and row.need == 1 and seq1 == 1 and row.seq == 1
)
_, _, _, charged = session.charge("Alice-Realm", ns.TIER.NEED)
check("second Need win charges one more", charged == 1 and row.need == 2 and session.seq() == 2)
-- check: greed_win_charges_nothing
_, _, _, charged = session.charge("Alice-Realm", ns.TIER.GREED)
check("greed_win_charges_nothing", charged == 0 and row.need == 2 and session.seq() == 3)
-- check: roll_win_charges_nothing
_, _, _, charged = session.charge("Alice-Realm", ns.TIER.ROLL)
check("roll_win_charges_nothing", charged == 0 and row.need == 2 and session.seq() == 4)

-- An uncontested Need win still charges one, and queued draws judge by the counter
-- already raised by every earlier seal in the chain.
session.state.rows = {}
session.state.epoch, session.state.seq = 0, 0
session.charge("Solo-Realm", ns.TIER.NEED)
-- check: uncontested_need_win_charges_one
check("uncontested_need_win_charges_one: the only Need voter still pays one", session.row("Solo-Realm").need == 1)
local seenBeforeSecond = session.row("Solo-Realm").need
session.charge("Solo-Realm", ns.TIER.NEED)
local seenBeforeThird = session.row("Solo-Realm").need
session.charge("Solo-Realm", ns.TIER.NEED)
-- check: queued_draws_see_updated_counter
check(
	"queued_draws_see_updated_counter: later draws see each earlier charge",
	seenBeforeSecond == 1 and seenBeforeThird == 2 and session.row("Solo-Realm").need == 3
)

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
check("values from the message", session.row("Alice-Realm").need == 40 and session.row("Alice-Realm").seq == 11)
check("duplicate dropped, no double charge", session.applyValidate(7, 11, "Alice-Realm", 80) == "stale")
check("counter unchanged by duplicate", session.row("Alice-Realm").need == 40)
check("sequence gap flagged", session.applyValidate(7, 15, "Alice-Realm", 50) == "gap")

-- Merge adoption: stamping and absent rows kept under every snapshot kind.
session.state.rows = {
	["Alice-Realm"] = { need = 0, seq = 3 },
	["Absent-Realm"] = { need = 20, seq = 3 },
}
session.state.epoch, session.state.seq, session.state.partial = 7, 15, false
local snap = {
	epoch = 7,
	seq = 20,
	partial = true,
	sessionStart = 1700001234,
	rows = { { name = "Alice-Realm", need = 50 }, { name = "Bob-Realm", need = 0 } },
}
check("snapshot applies", session.adopt(snap) == "applied")
check(
	"adopted rows stamped with snapshot.seq",
	session.row("Alice-Realm").seq == 20 and session.row("Bob-Realm").seq == 20
)
check("adopted values and sessionStart", session.row("Alice-Realm").need == 50 and session.sessionStart() == 1700001234)
-- check: absent_members_survive_merge
check(
	"absent_members_survive_merge: absent member survives merge untouched",
	session.row("Absent-Realm").need == 20 and session.row("Absent-Realm").seq == 3
)
check("plain adoption is not partial", session.isPartial() == false)
-- check: stale_replica_ignored
check("stale_replica_ignored: stale snapshot ignored", session.adopt(snap) == "stale" and session.seq() == 20)

-- Takeover or recovery epoch bump preserves absent rows.
local takeover = { epoch = 8, seq = 0, partial = true, rows = { { name = "Alice-Realm", need = 50 } } }
check("takeover applies", session.adopt(takeover, { recovery = true }) == "applied")
check("takeover preserves absent rows", session.row("Absent-Realm") ~= nil)
check("recovery from a replica marks partial", session.isPartial() == true)
session.clearPartial()

-- A later present-subset snapshot still never clears absent rows.
local later = { epoch = 9, seq = 1, partial = true, rows = { { name = "Alice-Realm", need = 0 } } }
check("later snapshot applies", session.adopt(later) == "applied")
check(
	"later snapshot keeps absent rows and stays non-partial",
	session.row("Absent-Realm") ~= nil and session.row("Bob-Realm") ~= nil and not session.isPartial()
)

-- Snapshot is a sorted present subset with Need-only rows.
session.state.rows = { ["Zed-Realm"] = { need = 10, seq = 1 }, ["Amy-Realm"] = { need = 20, seq = 1 } }
local out = session.snapshot({ ["Zed-Realm"] = true, ["Amy-Realm"] = true, ["Ghost-Realm"] = true })
check(
	"snapshot sorted by name, unknown names skipped, no ep",
	#out.rows == 2 and out.rows[1].name == "Amy-Realm" and out.rows[1].need == 20 and out.rows[1].ep == nil
)
check("snapshot carries scope marker", out.partial == true)

-- Keying: per guild, realm, faction; named local profile for guildless hosts.
local db = {}
S.guild, S.faction = "Night Watch", "Alliance"
session.loadSaved(db)
session.row("Alice-Realm", true).need = 65
local guildKey = session.key
S.faction = "Horde"
session.loadSaved(db)
check("faction keeps profiles apart", session.key ~= guildKey and session.row("Alice-Realm") == nil)
S.guild, S.faction = nil, "Alliance"
_G.HoardmarkChar = {} -- a guildless character with no remembered key binds its local profile at once
session.loadSaved(db)
-- check: guildless_host_keeps_local_profile
check(
	"guildless_host_keeps_local_profile: named local profile binds fresh",
	session.key:find("^local:") ~= nil and session.row("Alice-Realm") == nil
)
S.guild = "Night Watch"
session.loadSaved(db)
check("guild profile restores unchanged", session.row("Alice-Realm").need == 65)

-- Persistence: in-memory writes mutate the saved table; a reload restores counters and sessionStart.
session.charge("Alice-Realm", ns.TIER.NEED)
check("write-through to the saved table", db.profiles[session.key].rows["Alice-Realm"].need == 66)
local reloaded = {}
for k, v in pairs(db) do
	reloaded[k] = v
end
S.fullLoad()
local fresh = _G.Hoardmark
fresh.session.loadSaved(reloaded)
-- check: counters_persist_across_reload
check(
	"counters_persist_across_reload: reload restores rows, seq and sessionStart",
	fresh.session.row("Alice-Realm").need == 66
		and fresh.session.seq() == 1
		and fresh.session.sessionStart() == serverTime
)

-- Pre-change saved balances are ignored without error: an old {ip=...} row loads at 0.
do
	local legacyDb = { profiles = {} }
	local key = "guild:Legacy-Realm-Alliance"
	legacyDb.profiles[key] = {
		epoch = 4,
		seq = 9,
		rows = { ["Old-Realm"] = { ip = 77, seq = 3 } },
	}
	local legacyNs = S.fullLoad()
	legacyNs.session.bind(legacyDb, key)
	local legacyRow = legacyNs.session.row("Old-Realm")
	-- check: pre_change_balances_ignored
	check(
		"pre_change_balances_ignored: old balances load as a zero counter without error",
		legacyRow ~= nil and legacyRow.need == 0 and legacyRow.ip == nil
	)
end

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
		delta = "+10 Need",
		reason = "r",
		needAfter = 10,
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
	back.reason == "pipe | here" and back.epoch == 4 and back.needAfter == 10 and back.epAfter == nil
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

do
	local pns = S.fullLoad()
	local persistDb = {}
	pns.session.bind(persistDb, "guild:Session-Realm-Alliance")
	local applied = pns.session.adopt({
		epoch = 5,
		seq = 7,
		partial = true,
		rows = { { name = "Alice-Realm", need = 41 } },
	})
	local rns = S.fullLoad()
	rns.session.bind(persistDb, "guild:Session-Realm-Alliance")
	-- check: newer_snapshot_applies_and_persists
	check(
		"newer_snapshot_applies_and_persists: epoch and seq survive reload",
		applied == "applied"
			and rns.session.epoch() == 5
			and rns.session.seq() == 7
			and rns.session.row("Alice-Realm").need == 41
	)
end

do
	local hns = S.fullLoad()
	local rows = hns.session.state.rows
	rows["Old-Realm"] = { need = 300, seq = 2 }
	rows["Fresh-Realm"] = { need = 300, seq = 12 }
	local replayed = hns.session.applyHistoricalOp("SESSION", 10)
	-- check: historical_ops_skip_current_rows
	check(
		"historical_ops_skip_current_rows: only rows older than the op are touched",
		replayed == 1
			and rows["Old-Realm"].need == 0
			and rows["Old-Realm"].seq == 10
			and rows["Fresh-Realm"].need == 300
			and rows["Fresh-Realm"].seq == 12
	)
end

print = S.realPrint
io.write("test_session ok\n")
