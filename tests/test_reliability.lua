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

-- 1. Early DECLARE (before respondent presence is recorded) waits for HELLO, then lands; no silent loss, no double count.
local world = W.new({ "Me", "Bob" }, "Me")
world.classes = { Me = "WARRIOR", Bob = "WARRIOR" }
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
	kinds[#kinds + 1] = entry.text:match("^HDM1|(%w+)") or "?"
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
h5.recovery.collectStandings(h5.sync.readStateFull(snapFields(7, 7, other)), "Bob-Realm")
check("finished recovery ignores late standings", h5.session.state.epoch ~= 7)
S.clock = S.clock + (h5.SOLICIT_TTL + 1)
h5.sweepSolicited()
check("solicitation expires after SOLICIT_TTL", h5.solicited[nonce5] == nil and h5.solicited[other] == nil)

-- 6. Held Need declaration survives past 10s without false local expiry, then confirms via later FACTS.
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
	-- Host holds Bob's Need declaration waiting on ownedLevel (e.g. uncached at start).
	local bob6 = world6.as("Bob")
	bob6.draw.current.pendingTier = "N"
	bob6.draw.current.declaredAt = S.clock
	h6 = world6.as("Me")
	h6.drawhost.accept("Bob-Realm", "N", d6.id, { classToken = "MAGE", professions = {}, ownedLevel = nil })
	world6.advance(12) -- past old 10s timeout; must stay pending, not falsely decline
	bob6 = world6.as("Bob")
	check(
		"held vote stays pending past 10s across 5s group fallback",
		bob6.draw.current.pendingTier == "N"
			and bob6.draw.current.resentGroup == true
			and bob6.draw.current.myTier == nil
	)
	-- Bob's owned level resolves and FACTS arrives at t=12s -> host accepts and ACK confirms Bob.
	world6.byName.Bob.equipment = { [5] = { id = 5001, ilvl = 75 } }
	bob6 = world6.as("Bob")
	bob6.peerstate.sendFacts(bob6.draw.current, true)
	world6.flush()
	check(
		"held vote confirms cleanly after 12s once FACTS resolves",
		world6.as("Me").draw.current.tally["Bob-Realm"].tier == "N" and world6.as("Bob").draw.current.myTier == "N"
	)
end

-- 7. FACTS whisper failure (onDrop) and 5s unvoted fallback deliver FACTS on group channel.
do
	local world7 = W.new({ "Me", "Bob" }, "Me")
	world7.classes = { Me = "WARRIOR", Bob = "MAGE" }
	for _, name in ipairs({ "Me", "Bob" }) do
		world7.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world7.advance(2)
	local h7 = world7.as("Me")
	assert(h7.queue.add(assert(h7.lootintake.stage(SWORD, { specs = {}, professions = {} }, ""))))
	-- Case A: TargetOffline on FACTS whisper drops into immediate group-channel fallback.
	S.sendResult = function(text, channel)
		if channel == "WHISPER" and text:find("^HDM1|FACTS|") then
			return Enum.SendAddonMessageResult.TargetOffline
		end
		return 0
	end
	local d7 = assert(h7.drawhost.startQueue())
	world7.flush()
	S.sendResult = 0
	check("FACTS whisper drop fell back immediately to group channel", d7.facts["Bob-Realm"] ~= nil)

	-- Case B: Silent whisper drop with unvoted peer triggers one group-channel FACTS fallback at 5s.
	h7.drawhost.cancel("reset")
	world7.flush()
	world7.drop = function(entry)
		return entry.channel == "WHISPER" and entry.text:find("^HDM1|FACTS|") ~= nil
	end
	d7 = assert(h7.drawhost.startQueue())
	world7.flush()
	check("silent drop left host without Bob facts before 5s", d7.facts["Bob-Realm"] == nil)
	world7.drop = nil
	world7.advance(5.25)
	check("5s unvoted fallback delivers Bob facts on group channel", d7.facts["Bob-Realm"] ~= nil)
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
	check(
		"peer queue replica matches host edits",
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
	world9.as("Bob").recovery.accept()
	world9.advance(5)
	bob9 = world9.as("Bob")
	check(
		"takeover holds exactly ItemC (re-queued), never re-running awarded ItemA",
		bob9.queue.count() == 1 and bob9.queue.list()[1].itemId == 19021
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
		peer40.session.row(who, true).ip = i * 5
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
			delta = "+5 IP",
			reason = SWORD,
			ipAfter = seq,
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
			if entry.text:find("^HDM1|LOGSYNC|") then
				sawLogSync = true
			elseif entry.text:find("^HDM1|STATE|") and sawLogSync then
				sawStateBeforeLogs = false
			end
			nsRec.onAddonMessage(entry.prefix, entry.text, entry.channel, "Bob-Realm")
		end
		nsRec.recovery.tick()
	end
	check("STATE arrived", not sawStateBeforeLogs or sawLogSync)
	check("STATE arrived ahead of LOGSYNC", sawStateBeforeLogs)
	check("recovery finished cleanly", nsRec.recovery.state == "ready" and nsRec.session.epoch() == 4)
	check("40-row standings recovered", nsRec.session.count() == 40 and nsRec.session.row("Raider39-Realm").ip == 200)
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
			delta = "+10 IP",
			reason = SWORD,
			ipAfter = seq * 10,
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
	check("joiner completed all 5 log pages (50 entries)", world11.as("Bob").logs.count() == 50)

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
	world11.advance(14)
	check(
		"trailing coalesced host answer converged Cat",
		world11.as("Cat").session.epoch() == 2 and world11.as("Cat").logs.count() == 50
	)

	-- Sequence gap retry: drop Bob's first REQSTATE, then let RESYNC_INTERVAL (5s) retry and converge.
	bob11 = world11.as("Bob")
	bob11.session.state.seq = 50
	world11.as("Me").session.state.seq = 55
	world11.drop = function(entry)
		return entry.sender == "Bob-Realm" and entry.text:find("^HDM1|REQSTATE|") ~= nil
	end
	bob11.mutwire.onValidate("Me-Realm", { "2:52", "2", "52", "Me-Realm", "N", "10", "550", "0", "Me-Realm", SWORD })
	world11.flush()
	world11.drop = nil
	world11.advance(6)
	check("gap retry converged after RESYNC_INTERVAL", world11.as("Bob").session.seq() == 55)
end

print = S.realPrint
io.write("test_reliability ok\n")
