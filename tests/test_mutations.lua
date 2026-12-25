-- test_mutations.lua -- Need-counter ledger mutations, refusals, replication, gap replay, watermarks.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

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

-- Sealed wins charge by tier: Need charges exactly one point, Greed and Roll are free.
local result = assert(mut.award("Alice-Realm", ns.TIER.NEED, "[Sword]"))
check("Need win charges one point", result.seq == 1 and result.charged == 1 and session.row("Alice-Realm").need == 1)
check(
	"Need win log shows +1 Need",
	ns.logs.newestFirst()[1].delta == "+1 Need" and ns.logs.newestFirst()[1].category == "award"
)

result = assert(mut.award("Alice-Realm", ns.TIER.NEED, "[Ring]"))
check("second Need win charges one more", result.charged == 1 and session.row("Alice-Realm").need == 2)
check("second Need win logs +1 Need", ns.logs.newestFirst()[1].delta == "+1 Need")

result = assert(mut.award("Alice-Realm", ns.TIER.GREED, "[Cloak]"))
check(
	"free greed logged and uncharged",
	result.charged == 0 and session.row("Alice-Realm").need == 2 and ns.logs.newestFirst()[1].delta == "free greed"
)

result = assert(mut.award("Alice-Realm", ns.TIER.ROLL, "[Shield]"))
check(
	"free roll logged and uncharged",
	result.charged == 0 and session.row("Alice-Realm").need == 2 and ns.logs.newestFirst()[1].delta == "free roll"
)

check(
	"deltaText helper covers the tier cases",
	mut.deltaText("N", 1) == "+1 Need"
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
		return mut.award("Alice-Realm", ns.TIER.NEED, "x") ~= nil
	end)()
)

-- Refusals: open draw, non-host, bounded reason and amount.
-- check: correction_refused_during_draw_or_combat
check(
	"correction_refused_during_draw_or_combat: adjust refused while a draw is open",
	select(2, mut.adjust("Alice-Realm", 10, "Correction")) == "a draw is open"
)
-- check: reset_refused_during_draw
check(
	"reset_refused_during_draw: reset refused while a draw is open",
	select(2, mut.newSession("Correction")) == "a draw is open"
)
ns.draw = nil
local realAdjustInCombat = ns.UIStyle.InCombat
ns.UIStyle.InCombat = function()
	return true
end
local combatAdjustWhy = select(2, mut.adjust("Alice-Realm", 10, "Correction"))
ns.UIStyle.InCombat = realAdjustInCombat
check(
	"correction_refused_during_draw_or_combat: adjust refused in combat",
	combatAdjustWhy == "not available in combat"
)

local seqBefore = session.seq()
-- check: correction_reason_required
check(
	"correction_reason_required: empty reason refused with no change",
	select(2, mut.adjust("Alice-Realm", 10, "   ")) == "a reason is required"
)
check(
	"over-long reason refused",
	select(2, mut.adjust("Alice-Realm", 10, string.rep("r", 81))) == "reason is longer than 80 characters"
)
check("80 characters accepted", mut.adjust("Alice-Realm", 10, string.rep("r", 80)) ~= nil)
check("zero amount refused", mut.adjust("Alice-Realm", 0, "Correction") == nil)
check("amount over 100 refused", mut.adjust("Alice-Realm", 101, "Correction") == nil)
check("amount 100 accepted", mut.adjust("Alice-Realm", 100, "Correction") ~= nil)
check("refusals bump nothing", session.seq() == seqBefore + 2)
for _, preset in ipairs(mut.PRESETS) do
	check("preset reason " .. preset, mut.validReason(preset) == preset)
end
check("two presets without Attendance or Boss kill", #mut.PRESETS == 2)
S.lootMethod = { 2, 1, nil }
check(
	"non-host refused",
	select(2, mut.adjust("Alice-Realm", 10, "Correction")) == "only the Master Looter can change standings"
)
S.lootMethod = { 2, 0, nil }

-- Adjust floors at zero and logs the clamped Need result.
ns, session, mut = host()
session.row("Alice-Realm", true).need = 30
local adjusted = assert(mut.adjust("Alice-Realm", -100, "Correction"))
-- check: correction_clamps_at_zero
check(
	"correction_clamps_at_zero: counter lands on zero, never below",
	session.row("Alice-Realm").need == 0 and adjusted.rows[1].need == 0
)
check("clamped delta logged", ns.logs.newestFirst()[1].delta == "-30 Need")
adjusted = assert(mut.adjust("Alice-Realm", 25, "Loot received"))
check("signed up button", session.row("Alice-Realm").need == 25 and ns.logs.newestFirst()[1].delta == "+25 Need")

-- Counter conservation: the sum of every counter equals Need wins sealed, plus
-- signed adjustments actually applied, minus voids; no counter ever goes negative.
do
	local cns, csession, cmut = host()
	local sealed, applied = 0, 0
	local function totalNeed()
		local sum = 0
		for _, stored in pairs(csession.state.rows) do
			sum = sum + (stored.need or 0)
			check("conservation: no counter negative", (stored.need or 0) >= 0)
		end
		return sum
	end
	for _ = 1, 3 do
		assert(cmut.award("Alice-Realm", cns.TIER.NEED, "[x]"))
		sealed = sealed + 1
	end
	assert(cmut.award("Alice-Realm", cns.TIER.GREED, "[x]"))
	assert(cmut.award("Bob-Realm", cns.TIER.ROLL, "[x]"))
	check("conservation: sealed Need wins sum matches", totalNeed() == sealed + applied)
	local beforeVoid = totalNeed()
	assert(cmut.adjust("Alice-Realm", -1, "Void handoff: 1"))
	applied = applied - 1
	check("conservation: a one-point void refunds one", totalNeed() == beforeVoid - 1)
	assert(cmut.adjust("Bob-Realm", 5, "Correction"))
	applied = applied + 5
	assert(cmut.adjust("Bob-Realm", -99, "Correction"))
	applied = applied - 5 -- clamped at zero: only the 5 actually applied count
	check("conservation: sum == sealed + adjustments - voids", totalNeed() == sealed + applied)
end

-- Step range and default.
-- check: step_defaults_to_one
check("step_defaults_to_one: default step is 1", mut.getStep() == 1)
check("step clamps", mut.setStep(0) == 1 and mut.setStep(99999) == 10 and mut.setStep("x") == 1)

-- New session: zeroes every tracked player's counter (absent included), stamps sessionStart, requires reason.
ns, session, mut = host()
session.row("Alice-Realm", true).need = 300
session.row("Absent-Realm", true).need = 40
local before = session.seq()
serverTime = 1700009999
local reset = assert(mut.newSession("Raid night"))
check(
	"new session zeroes counters for all including absent",
	session.row("Alice-Realm").need == 0 and session.row("Absent-Realm").need == 0
)
check("new session stamps sessionStart", session.sessionStart() == 1700009999 and reset.sessionStart == 1700009999)
check(
	"new session bumps seq and records watermark",
	session.seq() == before + 1 and reset.op == "SESSION" and session.state.watermarks.SESSION ~= nil
)
-- check: reset_needs_reason
check(
	"reset_needs_reason: reset with an empty reason is refused",
	select(2, mut.newSession("")) == "a reason is required"
)

-- There is no import swap any more: the mutation surface refuses nothing for it because it does not exist.
check("no import swap mutation", mut.importSwap == nil and ns.actions.import == nil)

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
local award = assert(mut.award("Alice-Realm", ns.TIER.NEED, "[Axe]"))
local validateFields = ns.mutwire.validateFields(award, "3:1", "[Axe]")
peer()
peerSession.state.epoch, peerSession.state.seq = 3, 0
peerNs.mutwire.onValidate("Me-Realm", validateFields)
-- check: log_converges_on_peers
check(
	"log_converges_on_peers: peer applies the charge and the identical log entry",
	peerSession.row("Alice-Realm").need == 1
		and peerNs.logs.count() == 1
		and peerNs.logs.newestFirst()[1].delta == "+1 Need"
)
peerNs.mutwire.onValidate("Me-Realm", validateFields)
check("duplicate validate applies once", peerSession.row("Alice-Realm").need == 1 and peerNs.logs.count() == 1)

-- A second Need win replicates as a second point on peers.
local secondNeed = assert(mut.award("Alice-Realm", ns.TIER.NEED, "[Ring]"))
peerNs.mutwire.onValidate("Me-Realm", ns.mutwire.validateFields(secondNeed, "3:2", "[Ring]"))
check(
	"peer logs the second Need point",
	peerNs.logs.newestFirst()[1].delta == "+1 Need" and peerSession.row("Alice-Realm").need == 2
)

-- ADJUST replicates Name~need rows.
ns, session, mut = host()
session.state.epoch = 3
session.row("Alice-Realm", true).need = 10
serverTime = 1700007777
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
	"peer applies Name~need adjust row",
	peerSession.row("Alice-Realm").need == 35 and peerSession.row("Alice-Realm").seq == adjResult.seq
)
check(
	"peer logs the adjust with the host time",
	peerNs.logs.newestFirst()[1].category == "adjust" and peerNs.logs.newestFirst()[1].time == adjResult.entry.time
)

-- OP=SESSION replicates to absent rows and syncs sessionStart.
ns, session, mut = host()
session.state.epoch = 3
session.row("Alice-Realm", true).need = 90
session.row("Absent-Realm", true).need = 90
session.state.partial = true
serverTime = 1700055555
local op = assert(mut.newSession("Fresh raid"))
check("reset clears the host partial flag", not session.isPartial())
local opFields = ns.mutwire.opFields(op)
peer()
peerSession.state.epoch = 3
peerSession.row("Absent-Realm", true).need = 90
peerSession.state.partial = true
peerNs.mutwire.onOp("Me-Realm", opFields)
check("reset clears the peer partial flag", not peerSession.isPartial())
check("OP zeroes absent rows on peers", peerSession.row("Absent-Realm").need == 0)
check("OP syncs sessionStart on peers", peerSession.sessionStart() == 1700055555)
check(
	"OP logged on peers with the host time",
	peerNs.logs.newestFirst()[1].category == "session" and peerNs.logs.newestFirst()[1].time == op.entry.time
)

-- check: recovery_replica_marks_partial_reset_clears
do
	peer()
	peerSession.state.epoch, peerSession.state.seq = 3, 0
	peerSession.row("Alice-Realm", true)
	local replica = { epoch = 5, seq = 1, partial = true, rows = { { name = "Alice-Realm", need = 7 } } }
	local marked = peerNs.session.adopt(replica, { recovery = true }) == "applied" and peerSession.isPartial()
	ns, session, mut = host()
	session.state.epoch, session.state.seq = 5, 1
	session.state.partial = true
	local resetOp = assert(mut.newSession("Recovery reset"))
	local hostCleared = not session.isPartial()
	peerNs.mutwire.onOp("Me-Realm", ns.mutwire.opFields(resetOp))
	check(
		"recovery_replica_marks_partial_reset_clears: replica adopt marks partial; Reset clears it on host and peer",
		marked and hostCleared and not peerSession.isPartial()
	)
end
peerNs.mutwire.onOp("Me-Realm", opFields)
check("duplicate OP is stale", peerNs.logs.count() == 1)

-- An unknown OP kind on a peer is ignored: rows, logs and partial all stay untouched.
peer()
peerSession.state.epoch = 3
peerSession.row("Ghost-Realm", true)
peerSession.row("Alice-Realm", true)
peerNs.mutwire.onOp("Me-Realm", { "6", "1", "IMPORT", "6", "Me-Realm", "Import baseline", "2 rows", "1700066666" })
check(
	"unknown op leaves peer rows untouched",
	peerSession.row("Ghost-Realm") ~= nil and peerSession.row("Alice-Realm") ~= nil and not peerSession.isPartial()
)
check("unknown op logs nothing", peerNs.logs.count() == 0)

-- Historical SESSION ops touch only rows older than the op.
peer()
local rows = peerSession.state.rows
rows["Old-Realm"] = { need = 300, seq = 2 }
rows["Fresh-Realm"] = { need = 300, seq = 12 }
local replayed = peerSession.applyHistoricalOp("SESSION", 10)
check("only the historical session op applies", replayed == 1)
check("older row gets the op", rows["Old-Realm"].need == 0 and rows["Old-Realm"].seq == 10)
check("current present row is never rolled back", rows["Fresh-Realm"].need == 300)
-- Ops evicted past the 200-entry log cap still apply through snapshot watermarks.
peer()
rows = peerSession.state.rows
rows["Absent-Realm"] = { need = 300, seq = 2 }
rows["Present-Realm"] = { need = 300, seq = 2 }
local snapshot = {
	epoch = 1,
	seq = 400,
	partial = true,
	rows = { { name = "Present-Realm", need = 5 } },
	watermarks = { SESSION = { epoch = 1, seq = 250 } },
}
check("snapshot with watermarks applies", peerSession.adopt(snapshot) == "applied")
check("watermarks reach the absent row", rows["Absent-Realm"].need == 0)
check("present row at the snapshot sequence is not rolled back", rows["Present-Realm"].need == 5)
check("watermarks persist", peerSession.state.watermarks.SESSION.seq == 250)

-- Gap triggers one rate-limited state+log resync; repeats stay silent.
peer()
peerSession.state.epoch, peerSession.state.seq = 3, 1
peerNs.mutwire.onValidate("Me-Realm", { "3:9", "3", "9", "Alice-Realm", "N", "10", "10", "0", "Me-Realm", "" })
local resyncKinds = {}
for _, entry in ipairs(S.sent) do
	resyncKinds[#resyncKinds + 1] = entry.text:match("^HDM2|(%w+)")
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
check("write-through to saved profile", db.profiles[session.key].rows["Alice-Realm"].need == 77)
check("logs write through", #db.profiles[session.key].logs == 1)
check(
	"watermarks write through",
	(function()
		assert(mut.newSession("Correction"))
		return db.profiles[session.key].watermarks.SESSION ~= nil
	end)()
)

-- Reset zeroes every counter and clears history on host and peer (new history generation).
ns, session, mut = host()
session.state.epoch = 3
session.row("Alice-Realm", true).need = 90
session.row("Absent-Realm", true).need = 90
assert(ns.history.storeRecord({
	rollSeq = 1,
	gen = 1,
	time = serverTime,
	drawId = "d1",
	link = "[Axe]",
	itemId = 19019,
	winner = "Alice-Realm",
	tier = "N",
	u = 1,
	tiedN = 1,
	counterBefore = 90,
	voters = {},
}))
local resetOp = assert(mut.newSession("Fresh raid"))
check(
	"host reset clears its own history into generation 2",
	ns.history.count() == 0 and ns.history.gen() == 2 and resetOp.gen == 2
)
peer()
peerSession.state.epoch = 3
peerSession.row("Alice-Realm", true).need = 90
peerSession.row("Absent-Realm", true).need = 90
assert(peerNs.history.storeRecord({
	rollSeq = 1,
	gen = 1,
	time = serverTime,
	drawId = "d1",
	link = "[Axe]",
	itemId = 19019,
	winner = "Alice-Realm",
	tier = "N",
	u = 1,
	tiedN = 1,
	counterBefore = 90,
	voters = {},
}))
peerNs.mutwire.onOp("Me-Realm", ns.mutwire.opFields(resetOp))
-- check: reset_zeroes_counters_and_clears_history
check(
	"reset_zeroes_counters_and_clears_history: peer counters zero for present and absent rows, history empty in the new generation",
	peerSession.row("Alice-Realm").need == 0
		and peerSession.row("Absent-Realm").need == 0
		and peerNs.history.count() == 0
		and peerNs.history.gen() == 2
)

-- Reset refused with a pending handoff or in combat; no counter changes either time.
ns, session, mut = host()
session.row("Alice-Realm", true).need = 55
local pendingEntry = assert(ns.handoff.add({
	winner = "Bob-Realm",
	itemId = 19019,
	name = "Sword",
	tier = "N",
	charged = 1,
	drawId = "d9",
}))
-- check: reset_refused_handoff_or_combat
check(
	"reset_refused_handoff_or_combat: pending handoff refuses the reset",
	select(2, mut.newSession("Fresh raid")) == "a handoff is pending" and session.row("Alice-Realm").need == 55
)
assert(ns.handoff.done(pendingEntry))
local realInCombat = ns.UIStyle.InCombat
ns.UIStyle.InCombat = function()
	return true
end
local combatWhy = select(2, mut.newSession("Fresh raid"))
ns.UIStyle.InCombat = realInCombat
check(
	"reset_refused_handoff_or_combat: combat refuses the reset",
	combatWhy == "not available in combat" and session.row("Alice-Realm").need == 55 and ns.history.count() == 0
)
-- Restore refuses with a pending handoff too, through mut and through actions;
-- the availability query names the same refusal. Counters stay untouched.
assert(mut.newSession("Fresh raid")) -- backup of Alice at 55, counters zeroed
session.row("Alice-Realm", true).need = 5
local pendingAgain = assert(ns.handoff.add({
	winner = "Bob-Realm",
	itemId = 19020,
	name = "Ring",
	tier = "N",
	charged = 1,
	drawId = "d10",
}))
check(
	"reset_refused_handoff_or_combat: restore refused with a pending handoff",
	select(2, mut.restoreLastBackup()) == "a handoff is pending"
		and select(2, ns.actions.restoreLastBackup()) == "a handoff is pending"
		and select(2, ns.actions.reset("Fresh raid")) == "a handoff is pending"
		and session.row("Alice-Realm").need == 5
)
local restoreOk, restoreWhy = ns.actions.restoreAvailability()
check(
	"reset_refused_handoff_or_combat: restore availability names the pending handoff",
	restoreOk == false and restoreWhy == "a handoff is pending"
)
assert(ns.handoff.done(pendingAgain))
check(
	"restore applies once the handoff clears",
	ns.actions.restoreLastBackup() ~= nil and session.row("Alice-Realm").need == 55
)

-- Peer RESTORE log entry carries the host time, like ADJUST and SESSION.
ns, session, mut = host()
session.state.epoch = 3
session.row("Alice-Realm", true).need = 42
assert(mut.newSession("backup point"))
session.row("Alice-Realm", true).need = 5
serverTime = 1700099999
local restoreResult = assert(mut.restoreLastBackup())
peer()
peerSession.state.epoch = 3
peerNs.mutwire.onOp("Me-Realm", ns.mutwire.opFields(restoreResult))
check(
	"peer restore log carries the host time",
	peerNs.logs.newestFirst()[1].category == "restore"
		and peerNs.logs.newestFirst()[1].time == restoreResult.entry.time
		and peerSession.row("Alice-Realm").need == 42
)

-- Live log window is bounded at 200 entries; a joiner slice is the newest 50.
do
	local lns = host()
	for seq = 1, 205 do
		lns.logs.append({
			epoch = 1,
			seq = seq,
			time = seq,
			category = "award",
			actor = "Me-Realm",
			target = "Alice-Realm",
			delta = "+1 Need",
			reason = "",
			needAfter = 1,
		})
	end
	local newest = lns.logs.newestFirst()
	-- check: live_window_bounded_at_200
	check(
		"live_window_bounded_at_200: only the newest 200 entries remain, newest first",
		lns.logs.count() == 200 and newest[1].seq == 205 and newest[200].seq == 6
	)
	local slice = lns.logs.recent(lns.logs.JOINER_SLICE)
	-- check: joiner_receives_newest_50_logs
	check(
		"joiner_receives_newest_50_logs: joiner slice is the newest 50 entries in order",
		#slice == 50 and slice[1].seq == 156 and slice[50].seq == 205
	)
end

-- Two clients: reset replicates, restore replicates the counters, the peer
-- pulls the restored rolls from the Master Looter in the new generation, and
-- a roll sealed after the restore is stored by the peer.
do
	S.sent = {}
	S.combat, S.trial = false, false
	local world = W.new({ "Me", "Bob" }, "Me")
	for _, name in ipairs(world.names) do
		world.classes[name] = "WARRIOR"
		world.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world.advance(0.5)
	local hostNs = world.as("Me")
	local bobNs = world.as("Bob")
	local function seed(clientNs)
		clientNs.session.row("Me-Realm", true).need = 3
		clientNs.session.row("Bob-Realm", true).need = 7
		assert(clientNs.history.storeRecord({
			rollSeq = 1,
			gen = 1,
			time = 1700001000,
			drawId = "d1",
			link = "[Axe]",
			itemId = 19019,
			winner = "Bob-Realm",
			tier = "N",
			u = 1,
			tiedN = 1,
			counterBefore = 7,
			voters = {},
		}))
		assert(clientNs.history.storeRecord({
			rollSeq = 2,
			gen = 1,
			time = 1700001100,
			drawId = "d2",
			link = "[Ring]",
			itemId = 19020,
			winner = "Me-Realm",
			tier = "G",
			u = 1,
			tiedN = 1,
			counterBefore = 3,
			voters = {},
		}))
	end
	seed(hostNs)
	seed(bobNs)
	-- Count the OP broadcasts actually put on the wire: a snapshot answer must
	-- not be able to mask a broken actions broadcast.
	local wireSessionOps, wireRestoreOps = 0, 0
	local realSend = C_ChatInfo.SendAddonMessage
	C_ChatInfo.SendAddonMessage = function(prefix, text, channel, target)
		if type(text) == "string" and text:find("|SESSION|", 1, true) then
			wireSessionOps = wireSessionOps + 1
		end
		if type(text) == "string" and text:find("|RESTORE|", 1, true) then
			wireRestoreOps = wireRestoreOps + 1
		end
		return realSend(prefix, text, channel, target)
	end
	world.use(hostNs and world.byName.Me or nil)
	assert(hostNs.actions.reset("Raid night"))
	world.advance(3)
	check("actions.reset broadcasts OP SESSION on the wire", wireSessionOps >= 1)
	check(
		"two-client reset: peer counters zeroed and history cleared into generation 2",
		bobNs.session.row("Bob-Realm").need == 0
			and bobNs.history.count() == 0
			and bobNs.history.gen() == 2
			and hostNs.history.gen() == 2
	)
	-- A player first tracked after the backup was taken must not survive the
	-- restore on either client: restored counters REPLACE, never merge.
	world.use(world.byName.Me)
	hostNs.session.row("Late-Realm", true).need = 9
	world.use(world.byName.Bob)
	bobNs.session.row("Late-Realm", true).need = 9
	world.use(world.byName.Me)
	assert(hostNs.actions.restoreLastBackup())
	world.advance(3)
	check("actions.restoreLastBackup broadcasts OP RESTORE on the wire", wireRestoreOps >= 1)
	check(
		"two-client restore: host counters and history restored into generation 3, post-backup player gone",
		hostNs.session.row("Bob-Realm").need == 7
			and hostNs.session.row("Me-Realm").need == 3
			and hostNs.session.row("Late-Realm") == nil
			and hostNs.history.count() == 2
			and hostNs.history.gen() == 3
	)
	-- The OP apply already kicks the history pull, so rolls may start landing
	-- immediately; every held roll must be a restored one in generation 3.
	local heldOk = bobNs.history.count() <= 2
	for _, held in ipairs(bobNs.history.records()) do
		heldOk = heldOk and held.gen == 3 and (held.rollSeq == 1 or held.rollSeq == 2)
	end
	check(
		"two-client restore: peer adopted the restored counters and the new generation head, post-backup player gone",
		bobNs.session.row("Bob-Realm").need == 7
			and bobNs.session.row("Me-Realm").need == 3
			and bobNs.session.row("Late-Realm") == nil
			and bobNs.history.gen() == 3
			and bobNs.history.head().newest == 2
			and heldOk
	)
	world.use(world.byName.Bob)
	bobNs.history.fetchMissing()
	world.advance(6)
	check(
		"two-client restore: peer fetched the restored rolls from the Master Looter",
		bobNs.history.count() == 2
			and bobNs.history.get(2) ~= nil
			and bobNs.history.get(2).winner == "Me-Realm"
			and bobNs.history.get(1).winner == "Bob-Realm"
	)
	-- A roll sealed afterwards (record created on the host, head learned as a
	-- CLOSE/snapshot head would teach it) is fetched and stored by the peer.
	world.use(world.byName.Me)
	assert(hostNs.history.storeRecord({
		rollSeq = 3,
		gen = hostNs.history.gen(),
		time = 1700001200,
		drawId = "d3",
		link = "[Cloak]",
		itemId = 19021,
		winner = "Bob-Realm",
		tier = "N",
		u = 1,
		tiedN = 1,
		counterBefore = 7,
		voters = {},
	}))
	world.use(world.byName.Bob)
	bobNs.history.noteHead(hostNs.history.gen(), 3, {})
	bobNs.history.fetchMissing()
	-- The holder honours one request per requester per 10s and the requester
	-- re-asks after 10s, so the clock must cross both windows.
	world.advance(14)
	check(
		"two-client restore: roll sealed after the restore is stored by the peer",
		bobNs.history.count() == 3 and bobNs.history.get(3) ~= nil and bobNs.history.get(3).winner == "Bob-Realm"
	)
	C_ChatInfo.SendAddonMessage = realSend
end

print = S.realPrint
io.write("test_mutations ok\n")
