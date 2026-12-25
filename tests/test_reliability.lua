-- test_reliability.lua -- hoardmark-comms-reliability regressions: held declares,
-- assembly bounds, gap resync, roster-bound recovery. No new wire kinds.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local SWORD = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"

S.items[19019] = { name = "Thunderfury", quality = 4, ilvl = 80, req = 60, equipLoc = "INVTYPE_WEAPONMAINHAND" }
S.items[SWORD] = S.items[19019]

-- 1. Early DECLARE (before respondent presence is recorded) waits for HELLO, then lands; no silent loss, no double count.
local world = W.new({ "Me", "Bob" }, "Me")
world.classes = { Me = "WARRIOR", Bob = "WARRIOR" }
for _, name in ipairs({ "Me", "Bob" }) do
	world.fire(name, "GROUP_ROSTER_UPDATE")
end
world.advance(2)
local hostNs = world.as("Me")
local staged = assert(hostNs.lootintake.stage(SWORD, { specs = {}, professions = {} }, ""))
assert(hostNs.queue.add(staged))
assert(hostNs.drawhost.startQueue())
world.flush()
local peerNs = world.as("Bob")
peerNs.draw.current.pendingTier = "N"
hostNs = world.as("Me")
hostNs.draw.respondents["Bob-Realm"] = nil
hostNs.drawhost.accept(
	"Bob-Realm",
	"N",
	hostNs.draw.current.id,
	{ classToken = "WARRIOR", professions = {}, ownedLevel = 0 }
)
world.flush()
local held = 0
for _ in pairs(hostNs.draw.current.tally) do
	held = held + 1
end
check("early declare held, not dropped or applied", held == 0 and peerNs.draw.current.pendingTier == "N")
world.fire("Bob", "GROUP_ROSTER_UPDATE")
world.advance(1.5)
world.flush()
local landed = 0
for _ in pairs(hostNs.draw.current.tally) do
	landed = landed + 1
end
check("held declare lands after HELLO", landed == 1 and peerNs.draw.current.myTier == "N")
peerNs = world.as("Bob")
check("no duplicate on redeclare", peerNs.peerstate.declare("N") == false)

-- 2. Missing row at lock clears the vote with a visible DECLINE.
local declined = 0
peerNs.on("DRAW_DECLINE", function()
	declined = declined + 1
end)
local d = hostNs.draw.current
local closeFields = { d.id, d.winner or "", d.winnerTier or "", "0", "0", "0", "0", "0" }
for _, text in ipairs(assert(hostNs.chunk("CLOSE", "c9", closeFields))) do
	peerNs.onAddonMessage("Hoardmark", text, "PARTY", "Me-Realm")
end
check("unconfirmed vote cleared at lock", peerNs.draw.current.myTier == nil and declined == 1)

-- 3. Assembly: per-sender overflow evicts oldest; stale partials expire.
local ns3 = S.fullLoad()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 1, nil }
ns3.resetAssembly()
for i = 1, 8 do
	local msgs = assert(ns3.chunk("STATEFULL", "pin" .. i, { string.rep("x", 500) }))
	ns3.assemble("Bob-Realm", ns3.decode(msgs[1]))
end
local ninth = assert(ns3.chunk("STATEFULL", "ninth", { "a" }))
check("ninth partial evicts oldest instead of dropping", ns3.assemble("Bob-Realm", ns3.decode(ninth[1])) ~= nil)
local two = assert(ns3.chunk("STATEFULL", "ttl", { string.rep("y", 500) }))
ns3.assemble("Bob-Realm", ns3.decode(two[1]))
S.clock = S.clock + (ns3.ASSEMBLY_TTL + 1)
local late = ns3.assemble("Bob-Realm", ns3.decode(two[2]))
check("expired partial never completes", late == nil)

-- 4. Gap resync already covered in test_mutations; convergence stays exactly-once here.
local world4 = W.new({ "Me", "Bob" }, "Me")
world4.classes = { Me = "WARRIOR", Bob = "WARRIOR" }
local h4 = world4.as("Me")
world4.fire("Me", "GROUP_ROSTER_UPDATE")
world4.fire("Bob", "GROUP_ROSTER_UPDATE")
world4.advance(1.5)
local before = h4.session.state.seq
h4.mutwire.onValidate(
	"Me-Realm",
	{ "9:9", tostring(before + 3), tostring(before + 3), "Bob-Realm", "N", "10", "10", "0", "Me-Realm", "" }
)
local kinds = {}
for _, entry in ipairs(S.sent) do
	kinds[#kinds + 1] = entry.text:match("^HDM2|(%w+)") or "?"
end
local sawState, sawLogs = false, false
for _, kind in ipairs(kinds) do
	if kind == "REQSTATE" then
		sawState = true
	elseif kind == "REQLOGS" then
		sawLogs = true
	end
end
check("gap asks for state and logs", sawState and sawLogs)

-- 5. Recovery: roster outranks stranger; concurrent nonces isolated; stale dropped.
local world5 = W.new({ "Me", "Bob" }, "Me")
world5.classes = { Me = "WARRIOR", Bob = "WARRIOR" }
local h5 = world5.as("Me")
local nonce5 = h5.recovery.begin("test")
local function snapFields(epoch, seq, nonce)
	local fields = h5.sync.stateFullFields(nonce)
	fields[2], fields[3] = tostring(epoch), tostring(seq)
	return fields
end
h5.recovery.collectStandings(h5.sync.readStateFull(snapFields(9, 9, nonce5)), "Mallory-Realm")
check("stranger replica buffered, not adopted", h5.session.state.epoch == 0)
h5.recovery.collectStandings(h5.sync.readStateFull(snapFields(3, 3, nonce5)), "Bob-Realm")
check("roster replica adopted at once", h5.session.state.epoch == 3)
h5.recovery.finish()
check("stranger epoch never wins after roster reply", h5.session.state.epoch == 4)
check("solicitation stays alive until SOLICIT_TTL for trailing logs", type(h5.solicited[nonce5]) == "number")
local other = h5.recovery.begin("test")
h5.recovery.finish()
local lateConsumed = h5.recovery.collectStandings(h5.sync.readStateFull(snapFields(7, 7, other)), "Bob-Realm")
check(
	"trailing standings after finish are not consumed by recovery",
	lateConsumed == false and h5.session.state.epoch ~= 7
)
-- check: finished_recovery_stranger_head_only
do
	local epochBefore = h5.session.state.epoch
	local headFields = snapFields(9, 9, other)
	headFields[#headFields - 2] = "3"
	headFields[#headFields - 1] = "42"
	headFields[#headFields] = "5"
	local consumed = h5.recovery.collectStandings(h5.sync.readStateFull(headFields), "Mallory-Realm")
	local head = h5.history.head()
	local voidedHas5 = false
	for _, roll in ipairs(head.voided or {}) do
		voidedHas5 = voidedHas5 or roll == 5
	end
	check(
		"finished_recovery_stranger_head_only: solicited stranger after finish notes the history head only, standings unchanged",
		consumed == true
			and h5.session.state.epoch == epochBefore
			and head.gen == 3
			and head.newest >= 42
			and voidedHas5
	)
end
-- check: late_draw_reply_after_finish_is_dropped
do
	local queueBefore = h5.queue.count()
	h5.recovery.collectDraw({
		id = "late:1",
		link = "[LateSword]",
		itemId = 19019,
		filter = h5.filter.empty(),
		note = "",
		origin = "loot",
	})
	h5.recovery.begin("test-late")
	h5.recovery.finish()
	local resurfaced = false
	for _, entry in ipairs(h5.queue.list()) do
		if entry.link == "[LateSword]" then
			resurfaced = true
		end
	end
	check(
		"late_draw_reply_after_finish_is_dropped: post-finish draw reply neither requeues now nor resurfaces at the next recovery",
		h5.queue.count() == queueBefore and not resurfaced
	)
end
S.clock = S.clock + (h5.SOLICIT_TTL + 1)
h5.sweepSolicited()
check("solicitation expires after SOLICIT_TTL", h5.solicited[nonce5] == nil and h5.solicited[other] == nil)

-- 6. Held Need declaration survives past 10s without false local expiry, then confirms via later facts.
do
	local world6 = W.new({ "Me", "Bob", "Cat" }, "Me")
	world6.classes = { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" }
	local CHEST = "|cffa335ee|Hitem:19019::::::::60:::::|h[Chestplate]|h|r"
	S.items[19019] = { equipLoc = "INVTYPE_CHEST", ilvl = 150, req = 60, quality = 4, class = 4, subclass = 4 }
	S.items[CHEST] = S.items[19019]
	S.items[5001] = { equipLoc = "INVTYPE_CHEST" }
	world6.byName.Bob.equipment = { [5] = { id = 5001, unknownIlvl = true } }
	for _, name in ipairs({ "Me", "Bob", "Cat" }) do
		world6.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world6.advance(2)
	local h6 = world6.as("Me")
	assert(h6.queue.add(assert(h6.lootintake.stage(CHEST, { specs = {}, professions = {} }, ""))))
	local d6 = assert(h6.drawhost.startQueue())
	world6.flush()
	-- No owned level is asked for any more: Bob's Need declaration with an unknown
	-- owned level is accepted at once, and the vote never falsely expires afterwards.
	local bob6 = world6.as("Bob")
	bob6.draw.current.pendingTier = "N"
	bob6.draw.current.declaredAt = S.clock
	h6 = world6.as("Me")
	local accepted = h6.drawhost.accept("Bob-Realm", "N", d6.id)
	world6.advance(12)
	bob6 = world6.as("Bob")
	check(
		"accepted vote stays confirmed past 12s with no false decline",
		accepted == true
			and bob6.draw.current.myTier == "N"
			and bob6.draw.current.pendingTier == nil
			and world6.as("Me").draw.current.tally["Bob-Realm"].tier == "N"
	)
	-- Later library facts still record cleanly against the accepted vote.
	world6.byName.Bob.equipment = { [5] = { id = 5001, ilvl = 75 } }
	world6.flush()
	check(
		"vote still confirmed after later facts arrive",
		world6.as("Me").draw.current.tally["Bob-Realm"].tier == "N" and world6.as("Bob").draw.current.myTier == "N"
	)
end

-- 7. DECLARE whisper failure falls back to the group channel after 5s (peerstate).
do
	local world7 = W.new({ "Me", "Bob" }, "Me")
	world7.classes = { Me = "WARRIOR", Bob = "MAGE" }
	for _, name in ipairs({ "Me", "Bob" }) do
		world7.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world7.advance(2)
	local h7 = world7.as("Me")
	assert(h7.queue.add(assert(h7.lootintake.stage(SWORD, { specs = {}, professions = {} }, ""))))
	local d7 = assert(h7.drawhost.startQueue())
	world7.flush()
	-- Drop Bob's whispered DECLARE to the host; the group fallback must deliver it.
	world7.drop = function(entry, to)
		return to == "Me" and entry.channel == "WHISPER" and entry.text:find("^HDM2|DECLARE|") ~= nil
	end
	local bob7 = world7.as("Bob")
	check("Bob declares with whisper dropped", bob7.peerstate.declare("N") == true)
	world7.flush()
	check("dropped whisper leaves host tally empty before 5s", d7.tally["Bob-Realm"] == nil)
	world7.drop = nil
	world7.advance(5.25)
	world7.flush()
	check(
		"5s group-channel DECLARE fallback delivered and accepted once",
		d7.tally["Bob-Realm"] ~= nil and d7.tally["Bob-Realm"].tier == "N"
	)
	check("Bob confirmed via ACK after fallback", world7.as("Bob").draw.current.myTier == "N")
end

-- 8. Multi-chunk CLOSE completing after VALIDATE (or next START) still runs peer audit.check.
do
	local world8 = W.new({ "Me", "Bob" }, "Me")
	world8.classes = { Me = "WARRIOR", Bob = "MAGE" }
	for _, name in ipairs({ "Me", "Bob" }) do
		world8.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world8.advance(2)
	local h8 = world8.as("Me")
	assert(h8.queue.add(assert(h8.lootintake.stage(SWORD, { specs = {}, professions = {} }, ""))))
	local d8 = assert(h8.drawhost.startQueue())
	world8.flush()
	local bob8 = world8.as("Bob")
	local mismatches = 0
	bob8.on("DRAW_AUDIT_MISMATCH", function()
		mismatches = mismatches + 1
	end)
	-- Deliver VALIDATE first, clearing ns.draw.current on Bob before CLOSE completes.
	bob8.onAddonMessage(
		"Hoardmark",
		assert(
			h8.chunk(
				"VALIDATE",
				"v8",
				{ d8.id, h8.session.epoch(), h8.session.seq() + 1, "Me-Realm", "N", "10", "10", "0", "Me-Realm", SWORD }
			)
		)[1],
		"PARTY",
		"Me-Realm"
	)
	check("VALIDATE cleared current draw on Bob", bob8.draw.current == nil)
	-- Now deliver a rigged CLOSE for d8: audit must still fire using retained draw context!
	local badClose = assert(h8.chunk("CLOSE", "c8", {
		d8.id,
		"Bob-Realm",
		"N",
		"101",
		"200",
		"2",
		"2",
		"99",
		"150",
		"Bob-Realm~N~100~150~",
		"Me-Realm~N~100~75~",
	}))
	for _, msg in ipairs(badClose) do
		bob8.onAddonMessage("Hoardmark", msg, "PARTY", "Me-Realm")
	end
	check("late CLOSE after VALIDATE still runs audit.check", mismatches == 1)
end

-- 9. Live queue edits replicate to peers, START pops & CANCEL pushes front; crash recovery never loses or re-runs items.
do
	local ITEM_A = "|cffa335ee|Hitem:19019::::::::60:::::|h[ItemA]|h|r"
	local ITEM_B = "|cffa335ee|Hitem:19020::::::::60:::::|h[ItemB]|h|r"
	local ITEM_C = "|cffa335ee|Hitem:19021::::::::60:::::|h[ItemC]|h|r"
	S.items[19019] = { name = "ItemA", quality = 4, ilvl = 80, req = 60, equipLoc = "" }
	S.items[ITEM_A] = S.items[19019]
	S.items[19020] = { name = "ItemB", quality = 4, ilvl = 80, req = 60, equipLoc = "" }
	S.items[ITEM_B] = S.items[19020]
	S.items[19021] = { name = "ItemC", quality = 4, ilvl = 80, req = 60, equipLoc = "" }
	S.items[ITEM_C] = S.items[19021]

	local world9 = W.new({ "Me", "Bob", "Cat" }, "Me")
	world9.classes = { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" }
	for _, name in ipairs({ "Me", "Bob", "Cat" }) do
		world9.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world9.advance(2)

	local h9 = world9.as("Me")
	assert(h9.queue.add(assert(h9.lootintake.stage(ITEM_A, { specs = {}, professions = {} }, ""))))
	assert(h9.queue.add(assert(h9.lootintake.stage(ITEM_B, { specs = {}, professions = {} }, ""))))
	assert(h9.queue.add(assert(h9.lootintake.stage(ITEM_C, { specs = {}, professions = {} }, ""))))
	assert(h9.queue.remove(2)) -- removes Item B -> queue is [ItemA, ItemC]
	world9.advance(1)
	local bob9 = world9.as("Bob")
	-- check: queue_replicates_for_recovery
	check(
		"queue_replicates_for_recovery: peer queue replica matches host edits",
		bob9.queue.count() == 2 and bob9.queue.list()[1].itemId == 19019 and bob9.queue.list()[2].itemId == 19021
	)

	-- Host starts ItemA and seals it; peer popped ItemA on START.
	h9 = world9.as("Me")
	assert(h9.drawhost.startQueue())
	world9.flush()
	check(
		"peer popped started item on START",
		world9.as("Bob").queue.count() == 1 and world9.as("Bob").queue.list()[1].itemId == 19021
	)
	world9.as("Bob").peerstate.declare("R")
	world9.as("Me").peerstate.declare("X")
	world9.as("Cat").peerstate.declare("X")
	world9.advance(4) -- ItemA seals and auto-advances to ItemC!
	check(
		"auto-advance popped ItemC and left ItemA gone from peer",
		world9.as("Me").draw.current.itemId == 19021 and world9.as("Bob").queue.count() == 0
	)

	-- Host cancels ItemC: peer pushes ItemC back to front; then host crashes before next start.
	world9.as("Me").drawhost.cancel("test")
	world9.flush()
	world9.advance(1) -- drain the paced CANCEL to Bob
	world9.flush()
	check(
		"peer pushed cancelled item back to front",
		world9.as("Bob").queue.count() == 1 and world9.as("Bob").queue.list()[1].itemId == 19021
	)
	-- Host restarts ItemC and crashes mid-draw; Bob takes over via recovery!
	assert(world9.as("Me").drawhost.startQueue())
	world9.flush()
	world9.advance(1)
	world9.host = "Bob"
	for _, name in ipairs({ "Me", "Bob", "Cat" }) do
		world9.fire(name, "PARTY_LOOT_METHOD_CHANGED")
	end
	world9.flush()
	world9.advance(1)
	-- check: open_draw_aborts_on_mastership_move
	check(
		"open_draw_aborts_on_mastership_move: every client aborted unsealed, item at the queue front",
		world9.as("Me").draw.current == nil
			and world9.as("Bob").draw.current == nil
			and world9.as("Cat").draw.current == nil
			and world9.as("Bob").queue.list()[1] ~= nil
			and world9.as("Bob").queue.list()[1].itemId == 19021
	)
	local epochBeforeTakeover = world9.as("Bob").session.epoch()
	world9.as("Bob").recovery.accept()
	world9.advance(5)
	bob9 = world9.as("Bob")
	-- check: new_host_recovers_the_night
	check(
		"new_host_recovers_the_night: takeover holds exactly ItemC, never re-running awarded ItemA",
		bob9.queue.count() == 1
			and bob9.queue.list()[1].itemId == 19021
			and bob9.session.epoch() > epochBeforeTakeover
			and bob9.session.isPartial() == true
	)
end

-- 10. Late-slot 40-player recovery delivers STATE, 40-row STATEFULL, QUEUESTATE, and trailing 50-entry LOGSYNC.
do
	local nsRec = S.fullLoad()
	local peer40 = S.fullLoad()
	local members40 = {}
	for i = 1, 39 do
		members40[i] = "Raider" .. string.format("%02d", i)
	end
	S.setGroup(members40)
	-- Build raid tokens on S.members so both clients see 40 roster entries.
	S.members = { player = "Me" }
	S.members["raid1"] = "Me"
	S.members["raid2"] = "Bob"
	for i = 2, 39 do
		S.members["raid" .. (i + 1)] = members40[i]
	end
	S.lootMethod = { 2, nil, 1 } -- Me is raid ML

	-- Populate peer40 (Bob) with 40 rows, 1 queued item, 50 log entries, and an open draw.
	peer40.playerName = function()
		return "Bob-Realm"
	end
	for i = 1, 40 do
		local who = i == 1 and "Me-Realm" or (i == 2 and "Bob-Realm" or (members40[i - 1] .. "-Realm"))
		peer40.session.row(who, true).need = i * 5
	end
	peer40.session.state.epoch = 3
	peer40.session.state.seq = 60
	for seq = 11, 60 do
		peer40.logs.append({
			epoch = 3,
			seq = seq,
			time = 1000 + seq,
			category = "award",
			actor = "Me-Realm",
			target = "Bob-Realm",
			delta = "+5 Need",
			reason = SWORD,
			needAfter = seq,
		})
	end
	peer40.queue.replace({
		{
			uid = "q.1",
			link = SWORD,
			itemId = 19019,
			name = "Thunderfury",
			quality = 4,
			filter = peer40.filter.empty(),
			note = "queued",
		},
	}, 7)
	peer40.draw.open({
		id = "3:9",
		epoch = 3,
		link = SWORD,
		itemId = 19019,
		name = "Thunderfury",
		quality = 4,
		filter = peer40.filter.empty(),
		note = "open",
		phase = "open",
		remaining = 45,
	})

	-- Pump peer40's reply through real sync_tx token pacing into nsRec.
	local recoveryNonce = nsRec.recovery.begin("reload")
	S.sent = {}
	-- Simulate late response arriving inside the 3.5s recovery window (1.5s + slot*0.25s <= 3.25s).
	for _ = 1, 6 do
		S.clock = S.clock + 0.25
		nsRec.recovery.tick()
	end
	peer40.recovery.onSolicit("Me-Realm", { recoveryNonce, "R" })
	local sawStateBeforeLogs = true
	local sawLogSync = false
	for _ = 1, 60 do
		S.clock = S.clock + 0.25
		peer40.recovery.tick()
		peer40.tx.pump()
		local batch = S.sent
		S.sent = {}
		for _, entry in ipairs(batch) do
			if entry.text:find("^HDM2|LOGSYNC|") then
				sawLogSync = true
			elseif entry.text:find("^HDM2|STATE|") and sawLogSync then
				sawStateBeforeLogs = false
			end
			nsRec.onAddonMessage(entry.prefix, entry.text, entry.channel, "Bob-Realm")
		end
		nsRec.recovery.tick()
	end
	-- check: recovery_converges_fully
	check("STATE arrived", not sawStateBeforeLogs or sawLogSync)
	check("STATE arrived ahead of LOGSYNC", sawStateBeforeLogs)
	check("recovery finished cleanly", nsRec.recovery.state == "ready" and nsRec.session.epoch() == 4)
	check("40-row standings recovered", nsRec.session.count() == 40 and nsRec.session.row("Raider39-Realm").need == 200)
	-- check: recovery_pacing_open_draw_and_trailing_logs
	check(
		"open draw and queued item both restored",
		nsRec.queue.count() == 2 and nsRec.queue.list()[1].note == "open" and nsRec.queue.list()[2].note == "queued"
	)
	check("trailing LOGSYNC pages all appended after finish", nsRec.logs.count() == 50)
end

-- 11. 5-page joiner log sync, trailing cooldown answers, and gap-resync retry.
do
	local world11 = W.new({ "Me", "Bob", "Cat" }, "Me")
	world11.classes = { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" }
	for _, name in ipairs({ "Me", "Bob", "Cat" }) do
		world11.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world11.advance(2)
	local h11 = world11.as("Me")
	h11.session.state.epoch = 2
	for seq = 1, 50 do
		h11.session.state.seq = seq
		h11.logs.append({
			epoch = 2,
			seq = seq,
			time = 100 + seq,
			category = "award",
			actor = "Me-Realm",
			target = "Me-Realm",
			delta = "+10 Need",
			reason = SWORD,
			needAfter = seq * 10,
		})
	end
	-- Bob joins fresh -> HELLO triggers STATEFULL + 5 pages of LOGSYNC without hitting REQ_LIMIT.
	local bob11 = world11.as("Bob")
	bob11.session.state.epoch = 1
	bob11.session.state.seq = 0
	bob11.logs.clear()
	bob11.sync.reset()
	bob11.peerstate.sendHello()
	world11.advance(28)
	local _, firstPageCount = h11.sync.logFields("pg", 1)
	local maxPageCount, pageTotal = 0, 0
	for page = 1, 5 do
		local _, pageCount = h11.sync.logFields("pg", page)
		maxPageCount = math.max(maxPageCount, pageCount)
		pageTotal = pageTotal + pageCount
	end
	-- check: paged_logs_and_bounded_ops
	-- check: joiner_completes_five_log_pages
	check(
		"joiner_completes_five_log_pages: all 5 log pages (50 entries), no page bursts past 10 entries",
		world11.as("Bob").logs.count() == 50 and firstPageCount == 10 and maxPageCount <= 10 and pageTotal == 50
	)

	-- Two requests inside 3s host cooldown: Cat requests within 1s of Bob -> trailing answer arrives after cooldown.
	world11
		.as("Bob").tx
		.enqueue(world11.as("Bob").tx.LANE_CONTROL, assert(world11.as("Bob").encode("REQSTATE", { "n1" })))
	world11.as("Bob").sync.requestLogs(1)
	world11.flush()
	world11.advance(0.5)
	-- Cat's REQSTATE and REQLOGS(1) arrive inside the 3s cooldown window.
	local cat11 = world11.as("Cat")
	cat11.session.state.epoch = 1
	cat11.session.state.seq = 0
	cat11.logs.clear()
	cat11.sync.reset()
	cat11.tx.enqueue(cat11.tx.LANE_CONTROL, assert(cat11.encode("REQSTATE", { "n2" })))
	cat11.sync.requestLogs(1)
	world11.flush()
	check(
		"Cat did not receive answer during cooldown",
		world11.as("Cat").session.epoch() == 1 and world11.as("Cat").logs.count() == 0
	)
	local catKinds = {}
	world11.drop = function(entry, to)
		if to == "Cat" then
			catKinds[#catKinds + 1] = entry.text:match("^HDM2|(%w+)")
		end
		return false
	end
	world11.advance(14)
	world11.drop = nil
	local catStatefuls, firstStateAt, firstLogAt = 0, nil, nil
	for index, kind in ipairs(catKinds) do
		if kind == "STATEFULL" then
			catStatefuls = catStatefuls + 1
			firstStateAt = firstStateAt or index
		end
		if kind == "LOGSYNC" then
			firstLogAt = firstLogAt or index
		end
	end
	-- check: cooldown_request_coalesces_trailing_broadcast
	check(
		"cooldown_request_coalesces_trailing_broadcast: one trailing standings broadcast, logs behind it on the lane order",
		world11.as("Cat").session.epoch() == 2
			and world11.as("Cat").logs.count() == 50
			and catStatefuls == 1
			and firstStateAt ~= nil
			and (firstLogAt == nil or firstStateAt < firstLogAt)
	)

	-- Sequence gap retry: drop Bob's first REQSTATE, then let RESYNC_INTERVAL (5s) retry and converge.
	bob11 = world11.as("Bob")
	bob11.session.state.seq = 50
	world11.as("Me").session.state.seq = 55
	world11.drop = function(entry)
		return entry.sender == "Bob-Realm" and entry.text:find("^HDM2|REQSTATE|") ~= nil
	end
	bob11.mutwire.onValidate("Me-Realm", { "2:52", "2", "52", "Me-Realm", "N", "10", "550", "0", "Me-Realm", SWORD })
	world11.flush()
	world11.drop = nil
	world11.advance(6)
	check("gap retry converged after RESYNC_INTERVAL", world11.as("Bob").session.seq() == 55)
end

-- Wire kinds (task 4.1): large kinds always chunked, oversize snapshots reassemble
-- before adoption, and accepted votes stream while the draw is open.
do
	local nsW = S.fullLoad()
	S.setGroup({ "Alice", "Bob" })
	S.lootMethod = { 2, 1, nil }
	local allChunked = nsW.WIRE_KINDS.chunked.ROSTER == true and nsW.WIRE_KINDS.chunked.HISTPAGE == true
	for kind in pairs(nsW.WIRE_KINDS.chunked) do
		local messages = assert(nsW.chunk(kind, "tiny", { "x" }))
		allChunked = allChunked
			and #messages >= 1
			and messages[1]:find("|1/", 1, true) ~= nil
			and nsW.encode(kind, { "x" }) == nil
	end
	-- check: large_kinds_always_chunked
	check("large_kinds_always_chunked: every large kind travels chunked even when tiny", allChunked)
end

do
	local worldW = W.new({ "Me", "Bob" }, "Me")
	worldW.classes = { Me = "WARRIOR", Bob = "MAGE" }
	for _, name in ipairs({ "Me", "Bob" }) do
		worldW.fire(name, "GROUP_ROSTER_UPDATE")
	end
	worldW.advance(2)
	local hostW = worldW.as("Me")
	local fields = { "wire12", tostring(worldW.as("Bob").session.epoch() + 5), "500", "0", "", "0" }
	for i = 1, 40 do
		fields[#fields + 1] = hostW.escapeField("Raider" .. i .. "-Realm") .. "~" .. (i * 10)
	end
	-- The three trailing history-head fields every real STATEFULL carries.
	fields[#fields + 1] = "1"
	fields[#fields + 1] = "0"
	fields[#fields + 1] = ""
	local chunks = assert(hostW.chunk("STATEFULL", "wire12", fields))
	local bobW = worldW.as("Bob")
	local beforeNeed = bobW.session.row("Raider7-Realm", true).need
	for index = 1, #chunks - 1 do
		bobW.onAddonMessage("Hoardmark", chunks[index], "PARTY", "Me-Realm")
	end
	local adoptedEarly = bobW.session.row("Raider7-Realm", true).need
	bobW.onAddonMessage("Hoardmark", chunks[#chunks], "PARTY", "Me-Realm")
	-- check: oversize_snapshot_chunks_reassembled
	check(
		"oversize_snapshot_chunks_reassembled: nothing adopted until the last chunk lands, then whole",
		#chunks >= 2 and adoptedEarly == beforeNeed and bobW.session.row("Raider7-Realm").need == 70
	)
end

do
	local worldV = W.new({ "Me", "Bob", "Cat" }, "Me")
	worldV.classes = { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" }
	for _, name in ipairs({ "Me", "Bob", "Cat" }) do
		worldV.fire(name, "GROUP_ROSTER_UPDATE")
	end
	worldV.advance(2)
	local hostV = worldV.as("Me")
	assert(hostV.queue.add(assert(hostV.lootintake.stage(SWORD, { specs = {}, professions = {} }, ""))))
	assert(hostV.drawhost.startQueue())
	worldV.flush()
	worldV.advance(1)
	local seenKinds = {}
	worldV.drop = function(entry, to)
		if to == "Cat" then
			seenKinds[#seenKinds + 1] = entry.text:match("^HDM2|(%w+)")
		end
		return false
	end
	worldV.as("Bob").peerstate.declare("N")
	worldV.flush()
	worldV.advance(2)
	worldV.drop = nil
	local catV = worldV.as("Cat")
	local voteAt, logAt
	for index, kind in ipairs(seenKinds) do
		voteAt = voteAt or (kind == "VOTE" and index or nil)
		logAt = logAt or (kind == "LOGSYNC" and index or nil)
	end
	-- check: vote_updates_stream_while_draw_open
	check(
		"vote_updates_stream_while_draw_open: Cat got the vote on her open card, ahead of any log page",
		voteAt ~= nil
			and (logAt == nil or voteAt < logAt)
			and catV.draw.current ~= nil
			and catV.draw.current.phase == "open"
			and catV.voters.voteOf(catV.draw.current.roster, "Bob-Realm") == "n"
	)
end

local function freshWorld(classes)
	local w = W.new({ "Me", "Bob", "Cat" }, "Me")
	for name, cls in pairs(classes) do
		w.classes[name] = cls
	end
	for _, name in ipairs({ "Me", "Bob", "Cat" }) do
		w.fire(name, "GROUP_ROSTER_UPDATE")
	end
	w.advance(2)
	return w
end
-- Late joiner converges on the live state (standings, open draw, suppressed list, logs).
do
	local worldL = freshWorld({ Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	local hostL = worldL.as("Me")
	hostL.session.row("Bob-Realm", true).need = 7
	hostL.session.bump() -- a seq the joiner's fresh ledger is behind
	local le = { epoch = 1, seq = 99, time = 100, category = "award", actor = "Me-Realm" }
	le.target, le.delta, le.reason, le.needAfter = "Bob-Realm", "+1 Need", SWORD, 7
	hostL.logs.append(le)
	assert(hostL.queue.add(assert(hostL.lootintake.stage(SWORD, { specs = {}, professions = {} }, ""))))
	assert(hostL.drawhost.startQueue())
	worldL.flush()
	worldL.advance(5)
	hostL = worldL.as("Me")
	hostL.draw.current.remaining = 45
	hostL.draw.current.suppressed = { "Cat-Realm" } -- a forced-resume suppression: Cat is in combat
	S.combatNames = { Cat = true }
	local catL = worldL.as("Cat")
	catL.draw.clear() -- Cat joins the group mid-draw, with no draw of its own
	catL.tx.enqueue(catL.tx.LANE_CONTROL, assert(catL.encode("REQSTATE", { catL.newNonce() })))
	worldL.flush()
	worldL.advance(3)
	catL = worldL.as("Cat")
	local suppressedSeen = false
	for _, unit in ipairs(catL.draw.current and catL.draw.current.suppressedList or {}) do
		suppressedSeen = suppressedSeen or unit == "Cat-Realm"
	end
	-- check: late_joiner_converges_on_live_state
	check(
		"late_joiner_converges_on_live_state: standings, open draw with time and suppressed list, logs",
		catL.draw.current ~= nil
			and catL.draw.current.phase == "open"
			and catL.draw.current.remaining > 40
			and catL.draw.current.remaining <= 45
			and suppressedSeen
			and catL.session.row("Bob-Realm") ~= nil
			and catL.session.row("Bob-Realm").need == 7
			and catL.logs.count() >= 1
	)
	S.combatNames = {}
end
do
	local nsS = S.fullLoad()
	S.setGroup({ "Alice", "Bob" })
	S.lootMethod = { 2, 1, nil }
	nsS.session.state.epoch, nsS.session.state.seq = 5, 10
	nsS.draw.open({ id = "5:1", epoch = 5, link = SWORD, itemId = 19019, filter = nsS.filter.empty(), remaining = 30 })
	local before = nsS.draw.current
	nsS.msgHandlers.START("Alice-Realm", { "", "4:1", "4", SWORD, "19019", "99", "", "", "", "open", "60", "", "", "" })
	local staleAdopt = nsS.session.adopt({ epoch = 4, seq = 99, rows = { { name = "Alice-Realm", need = 9 } } })
	-- check: stale_host_traffic_dies
	check(
		"stale_host_traffic_dies: old-epoch snapshot and replica change nothing",
		nsS.draw.current == before
			and nsS.draw.current.id == "5:1"
			and nsS.session.epoch() == 5
			and staleAdopt == "stale"
	)
end
do
	local worldR = freshWorld({ Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	local hostR = worldR.as("Me")
	assert(hostR.queue.add(assert(hostR.lootintake.stage(SWORD, { specs = {}, professions = {} }, ""))))
	assert(hostR.drawhost.startQueue())
	worldR.flush()
	worldR.advance(1)
	assert(worldR.as("Me").mut.award("Bob-Realm", "R", SWORD))
	worldR.flush()
	worldR.advance(1)
	local peerEpochR = worldR.as("Bob").session.epoch()
	local peerSeqR = worldR.as("Bob").session.seq()
	hostR = worldR.as("Me")
	hostR.session.state.seq = 0
	hostR.draw.clear()
	worldR.fire("Me", "PLAYER_ENTERING_WORLD", false, true)
	local refusedWhy = select(2, worldR.as("Me").drawhost.startQueue())
	worldR.advance(4)
	hostR = worldR.as("Me")
	-- check: returning_host_reclaims_after_reload
	check(
		"returning_host_reclaims_after_reload: replica merged under a new epoch before any draw",
		refusedWhy == "recover the session before starting a draw"
			and hostR.recovery.state == "ready"
			and hostR.session.seq() >= peerSeqR
			and hostR.session.epoch() > peerEpochR
			and worldR.as("Bob").draw.current == nil
			and (worldR.as("Bob").queue.list()[1] or {}).itemId == 19019
	)
end
do
	local worldZ = freshWorld({ Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	local function tookOverSince(list, from)
		for index = from + 1, #list do
			local text = type(list[index]) == "table" and list[index].text or list[index]
			if text and text:find("took over", 1, true) then
				return true
			end
		end
		return false
	end
	local chatBefore, announcedBefore = #S.chat, #S.announced
	worldZ.fire("Me", "PLAYER_ENTERING_WORLD", false, true)
	worldZ.advance(4)
	-- check: zone_in_reclaim_stays_local
	check(
		"zone_in_reclaim_stays_local: one local notice, zero group announcements",
		tookOverSince(S.chat, chatBefore) and not tookOverSince(S.announced, announcedBefore)
	)
	worldZ.host = "Bob"
	for _, name in ipairs({ "Me", "Bob", "Cat" }) do
		worldZ.fire(name, "PARTY_LOOT_METHOD_CHANGED")
	end
	worldZ.flush()
	local announcedTakeover = #S.announced
	worldZ.as("Bob").recovery.accept()
	worldZ.advance(4)
	-- check: recovery_notice_follows_the_cause
	check(
		"recovery_notice_follows_the_cause: takeover announces in the group channel",
		tookOverSince(S.announced, announcedTakeover)
	)
end
do
	local worldH = freshWorld({ Me = "WARRIOR", Bob = "WARRIOR", Cat = "WARRIOR" })
	local function sealOnce()
		local hostH = worldH.as("Me")
		hostH.draw.random = function()
			return 1
		end
		assert(hostH.queue.add(assert(hostH.lootintake.stage(SWORD, { specs = {}, professions = {} }, ""))))
		assert(hostH.drawhost.startQueue())
		worldH.flush()
		worldH.advance(1)
		for _, name in ipairs(worldH.names) do
			worldH.as(name).peerstate.declare("N")
		end
		worldH.flush()
		worldH.advance(3.5)
		worldH.flush()
		return worldH.as("Me")
	end
	local hostH = sealOnce()
	local oldRecord = hostH.history.get(1)
	assert(oldRecord ~= nil and oldRecord.gen == 1)
	hostH.history.applyReset()
	worldH.as("Bob").history.applyReset()
	worldH.as("Cat").history.applyReset()
	hostH = sealOnce()
	assert(hostH.history.get(1) ~= nil and hostH.history.get(1).gen == 2)
	local bobH = worldH.as("Bob")
	bobH.session.state.historyRecords = {} -- missed the post-reset roll; head still knows it
	bobH.history.noteHead(2, 1, {})
	local catH = worldH.as("Cat") -- stale holder: never applied the reset
	catH.session.state.historyGen = 1
	catH.session.state.historyRecords = { oldRecord }
	catH.session.state.historySeq = 1
	catH.session.state.historyVoided = {}
	bobH.history.fetchMissing()
	worldH.advance(16)
	bobH = worldH.as("Bob")
	-- check: reset_head_refuses_pre_reset_records
	check(
		"reset_head_refuses_pre_reset_records: gen-2 roll fetched, gen-1 roll never stored",
		bobH.history.count() == 1 and bobH.history.records()[1].gen == 2 and bobH.history.records()[1].rollSeq == 1
	)
end
print = S.realPrint
io.write("test_reliability ok\n")
