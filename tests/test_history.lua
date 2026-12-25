-- test_history.lua -- roll history (design D6): host record at seal, peer record from
-- CLOSE, 100-record ring, paged pull with holder fallback, snapshot head, HISTVOID,
-- reset generation guard. Records: {rollSeq, gen, time, drawId, link, itemId, winner,
-- tier, counterBefore, u, tiedN, voided, resultLine, voters[]}.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ITEM = "|cffa335ee|Hitem:20001::::::::60:::::|h[Epic A]|h|r"
S.items[ITEM] = { name = "Epic A", quality = 4, equipLoc = "", ilvl = 80, req = 60, class = 15, subclass = 0 }
S.items[20001] = S.items[ITEM]

local function resetFixtures()
	S.combat, S.sealedCombat, S.trial = false, false, false
	S.combatNames, S.offlineNames = {}, {}
end

local function group(names)
	local world = W.new(names, names[1])
	for _, name in ipairs(names) do
		world.classes[name] = "WARRIOR"
	end
	for _, name in ipairs(names) do
		world.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world.advance(2)
	return world
end

local function queueItem(ns)
	assert(ns.queue.add(assert(ns.lootintake.stage(ITEM, { specs = {}, professions = {} }, ""))))
end

-- Seal one draw: everyone declares Need, the settle window locks it. Returns host ns.
local function sealNeed(world)
	local host = world.as("Me")
	host.draw.random = function()
		return 1
	end
	queueItem(host)
	assert(host.drawhost.startQueue())
	world.flush()
	world.advance(1)
	for _, name in ipairs(world.names) do
		world.as(name).peerstate.declare("N")
	end
	world.flush()
	world.advance(3.5)
	world.flush()
	return world.as("Me")
end

local function clearHistory(ns)
	ns.session.state.historyRecords = {}
	ns.session.state.historyVoided = {}
	ns.session.state.historySeq = 0
end

-- 1. A sealed Need roll is recorded on host and peers, counters frozen before the roll.
do
	resetFixtures()
	local world = group({ "Me", "Bob", "Cat" })
	local host = sealNeed(world)
	local record = host.history.records()[1]
	-- check: sealed_roll_recorded
	check(
		"sealed_roll_recorded: host record carries item, winner, tier, time and every voter",
		record ~= nil
			and record.rollSeq == 1
			and record.gen == 1
			and record.itemId == 20001
			and record.link == ITEM
			and record.winner == "Bob-Realm"
			and record.tier == "N"
			and record.time > 0
			and #record.voters == 3
			and record.voters[1].name == "Bob-Realm"
			and record.voters[1].vote == "n"
	)
	local bobRecord = world.as("Bob").history.records()[1]
	check(
		"peer builds the same record from CLOSE",
		bobRecord ~= nil
			and bobRecord.rollSeq == 1
			and bobRecord.winner == "Bob-Realm"
			and bobRecord.tier == "N"
			and #bobRecord.voters == 3
			and bobRecord.voters[2].vote == "n"
	)
	-- check: record_counters_before_roll_frozen
	check(
		"record_counters_before_roll_frozen: winner row shows the pre-charge counter",
		record.voters[1].need == 0 and record.counterBefore == 0 and host.session.row("Bob-Realm").need == 1
	)
	-- check: duplicate_record_stored_once
	local before = host.history.count()
	check(
		"duplicate_record_stored_once: storing the same record again changes nothing",
		host.history.storeRecord(record) == nil and host.history.count() == before
	)
	-- check: duplicate_histpage_void_marks_held
	local voidCopy = {}
	for key, value in pairs(record) do
		voidCopy[key] = value
	end
	voidCopy.voided = true
	local heldRecord = host.history.get(record.rollSeq)
	check(
		"duplicate_histpage_void_marks_held: a duplicate page carrying voided=true voids the held record",
		host.history.storeRecord(voidCopy) == nil
			and host.history.count() == before
			and heldRecord ~= nil
			and heldRecord.voided == true
	)
end

-- 2. A no-winner seal is recorded with a no-votes result line.
do
	resetFixtures()
	local world = group({ "Me", "Bob" })
	local host = world.as("Me")
	queueItem(host)
	assert(host.drawhost.startQueue())
	world.flush()
	world.advance(1)
	for _, name in ipairs(world.names) do
		world.as(name).peerstate.declare("X")
	end
	world.flush()
	world.advance(3.5)
	world.flush()
	host = world.as("Me")
	local record = host.history.records()[1]
	-- check: no_winner_roll_recorded
	check(
		"no_winner_roll_recorded: winnerless seal stores a record naming no winner",
		record ~= nil
			and record.winner == nil
			and record.tier == nil
			and (host.history.resultLine(record)):find("no votes", 1, true) ~= nil
	)
end

-- 3. Late facts never rewrite a frozen record.
do
	resetFixtures()
	local world = group({ "Me", "Bob" })
	local host = sealNeed(world)
	local before = host.history.records()[1].voters[1].active
	world.byName.Bob.traits = {
		trees = { "Arms", "Fury", "Protection" },
		spent = { { 31, 0, 0 } },
		activeGroup = 1,
		numGroups = 1,
	}
	world.as("Bob")
	world.advance(1)
	local after = world.as("Me").history.records()[1].voters[1].active
	-- check: late_facts_do_not_rewrite_record
	check(
		"late_facts_do_not_rewrite_record: spec known after seal stays out of the record",
		before == nil and after == nil
	)
end

-- 4. Void marks the record everywhere (host local + HISTVOID travel).
do
	resetFixtures()
	local world = group({ "Me", "Bob", "Cat" })
	local host = sealNeed(world)
	local entry = host.handoff.pending()[1]
	assert(entry ~= nil and entry.winner == "Bob-Realm")
	assert(host.handoff.void(entry))
	world.flush()
	world.advance(1)
	-- check: voided_roll_stays_marked
	check(
		"voided_roll_stays_marked: host and peer records read voided with winner and voters unchanged",
		host.history.get(1).voided == true
			and host.history.get(1).winner == "Bob-Realm"
			and #host.history.get(1).voters == 3
			and world.as("Bob").history.get(1).voided == true
	)
end

-- 5. Snapshot head: carries gen/newest/voided, no records; joiner counters without history.
do
	resetFixtures()
	local world = group({ "Me", "Bob", "Cat" })
	local host = sealNeed(world)
	assert(host.handoff.void(host.handoff.pending()[1]))
	host = sealNeed(world)
	local fields = host.sync.stateFullFields("head1")
	local snap = host.sync.readStateFull(fields)
	-- check: snapshot_carries_history_head
	check(
		"snapshot_carries_history_head: head tells gen, newest roll and voided rolls",
		snap.historyHead ~= nil
			and snap.historyHead.gen == 1
			and snap.historyHead.newest == 2
			and snap.historyHead.voided[1] == 1
	)
	-- check: snapshot_carries_no_history
	check(
		"snapshot_carries_no_history: the snapshot object carries counters and a head, never records",
		snap.rows ~= nil and snap.records == nil and snap.history == nil
	)
	-- Bob clears his history, then adopts the host snapshot wire: head lands, no rolls added.
	local bob = world.as("Bob")
	clearHistory(bob)
	for _, text in ipairs(assert(host.chunk("STATEFULL", "head2", fields))) do
		bob.onAddonMessage("Hoardmark", text, "PARTY", "Me-Realm")
	end
	bob = world.as("Bob")
	-- check: history_absent_from_join_snapshot
	check(
		"history_absent_from_join_snapshot: counters arrive, history stays empty until a fetch",
		bob.session.row("Bob-Realm") ~= nil
			and bob.session.row("Bob-Realm").need >= 1
			and bob.history.count() == 0
			and bob.history.head().newest == 2
	)
end

-- 6. A void missed while offline arrives with the head on rejoin, without refetching.
do
	resetFixtures()
	local world = group({ "Me", "Bob", "Cat" })
	local host = sealNeed(world)
	world.drop = function(entry, to)
		return to == "Bob" and entry.text:find("HDM2|HISTVOID|", 1, true) ~= nil
	end
	assert(host.handoff.void(host.handoff.pending()[1]))
	world.flush()
	world.drop = nil
	local bob = world.as("Bob")
	check("void was missed while away", bob.history.get(1).voided == false)
	for _, text in ipairs(assert(host.chunk("STATEFULL", "head3", host.sync.stateFullFields("head3")))) do
		bob.onAddonMessage("Hoardmark", text, "PARTY", "Me-Realm")
	end
	bob = world.as("Bob")
	-- check: void_missed_offline_applied_on_rejoin
	check(
		"void_missed_offline_applied_on_rejoin: head voided list marks the held roll",
		bob.history.get(1).voided == true and bob.history.count() == 1
	)
end

-- 7. Fetch prefers the Master Looter, then any other holder.
do
	resetFixtures()
	local world = group({ "Me", "Bob", "Cat" })
	sealNeed(world)
	local firstSenders = {}
	world.drop = function(entry, to)
		if to == "Bob" and entry.text:find("|HISTPAGE|", 1, true) then
			firstSenders[#firstSenders + 1] = entry.sender
		end
		return false
	end
	local bob = world.as("Bob")
	clearHistory(bob)
	bob.history.noteHead(1, 1, {})
	bob.history.fetchMissing()
	world.advance(4)
	bob = world.as("Bob")
	-- check: fetch_prefers_master_looter_then_holders
	check(
		"fetch_prefers_master_looter_then_holders: first page comes from the Master Looter",
		bob.history.count() == 1 and firstSenders[1] == "Me-Realm"
	)
	-- Now only Cat holds it: the Master Looter has no copy, Cat answers after the slot delay.
	world.as("Me").session.state.historyRecords = {}
	clearHistory(world.as("Bob"))
	world.as("Bob").history.noteHead(1, 1, {})
	firstSenders = {}
	world.as("Bob").history.fetchMissing()
	world.advance(16) -- outlast Cat's 10s holder allowance from the first fetch
	bob = world.as("Bob")
	check("fetch falls back to another holder", bob.history.count() == 1 and firstSenders[1] == "Cat-Realm")
	world.drop = nil
end

-- 8. No holder answering leaves history unchanged, silently and with bounded asks.
do
	resetFixtures()
	local world = group({ "Me", "Bob" })
	sealNeed(world)
	sealNeed(world)
	sealNeed(world)
	local bob = world.as("Bob")
	-- Keep only roll 1 on Bob; nobody holds rolls 2-3 any more.
	bob.session.state.historyRecords = { bob.history.get(1) }
	bob.history.noteHead(1, 3, {})
	world.as("Me").session.state.historyRecords = {}
	local asks = 0
	world.drop = function(entry, to)
		if to == "Me" and entry.sender == "Bob-Realm" and entry.text:find("HDM2|HISTREQ|", 1, true) then
			asks = asks + 1
		end
		return false
	end
	bob.history.fetchMissing()
	world.advance(35)
	world.drop = nil
	bob = world.as("Bob")
	-- check: fetch_no_holder_leaves_history_unchanged
	check(
		"fetch_no_holder_leaves_history_unchanged: same single roll, bounded asks, no error",
		bob.history.count() == 1 and bob.history.get(1) ~= nil and asks >= 1 and asks <= 3
	)
end

-- 9. Fetch is paced (at most five rolls per request) and deferred while a draw is open.
do
	resetFixtures()
	local world = group({ "Me", "Bob", "Cat" })
	for _ = 1, 7 do
		sealNeed(world)
	end
	local bob = world.as("Bob")
	clearHistory(bob)
	bob.history.noteHead(1, 7, {})
	local host = world.as("Me")
	queueItem(host)
	assert(host.drawhost.startQueue())
	world.flush()
	world.advance(1)
	local pagesToBob, maxRollsPerAsk = 0, 0
	world.drop = function(entry, to)
		if to == "Bob" and entry.text:find("|HISTPAGE|", 1, true) then
			pagesToBob = pagesToBob + 1
		end
		if entry.sender == "Bob-Realm" and entry.text:find("HDM2|HISTREQ|", 1, true) then
			local parts = 0
			for _ in entry.text:gmatch("|") do
				parts = parts + 1
			end
			maxRollsPerAsk = math.max(maxRollsPerAsk, parts - 3)
		end
		return false
	end
	world.as("Bob").history.fetchMissing()
	world.advance(2)
	local deferredPages = pagesToBob
	-- Bob's own view closes but the holder's draw is still open: no page may leave either.
	world.as("Bob").draw.clear()
	world.as("Bob").history.fetchMissing()
	world.advance(2)
	local holderDeferredPages = pagesToBob
	world.as("Me").drawhost.cancel("test")
	world.flush()
	world.advance(1)
	world.advance(35)
	world.drop = nil
	bob = world.as("Bob")
	-- check: fetch_paced_and_deferred_during_draw
	check(
		"fetch_paced_and_deferred_during_draw: no page during the draw, at most five rolls per ask",
		deferredPages == 0
			and holderDeferredPages == 0
			and maxRollsPerAsk >= 1
			and maxRollsPerAsk <= 5
			and bob.history.count() == 7
	)
end

-- 10. Reset generation: pre-reset records never resurrect; the first new roll starts fresh.
do
	resetFixtures()
	local world = group({ "Me", "Bob" })
	local host = sealNeed(world)
	local oldRecord = host.history.records()[1]
	host.history.applyReset()
	local bob = world.as("Bob")
	bob.history.applyReset()
	-- check: stale_record_not_resurrected_after_reset
	check(
		"stale_record_not_resurrected_after_reset: a pre-reset record is refused after the reset",
		bob.history.storeRecord(oldRecord) == nil and bob.history.count() == 0
	)
	host = sealNeed(world)
	bob = world.as("Bob")
	-- check: history_after_reset_starts_empty
	check(
		"history_after_reset_starts_empty: exactly the first post-reset roll, gen 2 seq 1",
		bob.history.count() == 1 and bob.history.records()[1].gen == 2 and bob.history.records()[1].rollSeq == 1
	)
end

-- 10b. A member page with a foreign generation changes nothing; a Master Looter page may move it.
do
	resetFixtures()
	local world = group({ "Me", "Bob", "Cat" })
	sealNeed(world)
	local bob = world.as("Bob")
	bob.solicited["forgednonce"] = S.clock + 30 -- the request nonce is public on the group channel
	local forged = {
		rollSeq = 99,
		gen = 101,
		time = 1,
		drawId = "x",
		link = ITEM,
		itemId = 20001,
		winner = "Bob-Realm",
		tier = "N",
		u = 1,
		tiedN = 1,
		counterBefore = 0,
		voters = {},
	}
	bob.history.onHistPage("Cat-Realm", bob.history.pageFields("forgednonce", forged))
	check(
		"forged future-generation page changes nothing: gen, ring and head intact",
		bob.history.gen() == 1
			and bob.history.count() == 1
			and bob.history.get(99) == nil
			and bob.history.head().newest == 1
	)
	local mlRecord = {
		rollSeq = 1,
		gen = 2,
		time = 2,
		drawId = "y",
		link = ITEM,
		itemId = 20001,
		winner = "Bob-Realm",
		tier = "N",
		u = 1,
		tiedN = 1,
		counterBefore = 0,
		voters = {},
	}
	bob.history.onHistPage("Me-Realm", bob.history.pageFields("mlnonce", mlRecord))
	check(
		"Master Looter page adopts its generation",
		bob.history.gen() == 2 and bob.history.count() == 1 and bob.history.records()[1].gen == 2
	)
end

-- 10c. Reply storm: with ten other holders, exactly one page leaves per roll.
-- Multi-namespace harness with raid tokens (the world harness caps party rosters at
-- four slots, hiding holders from each other); delivery precedes each tick step.
local function stormWorld(masterHolds)
	local names = { "Me", "Bob" }
	for i = 1, 9 do
		names[#names + 1] = "H" .. i
	end
	local clients = {}
	for _, name in ipairs(names) do
		local ns = S.fullLoad()
		local clientName = name
		ns.playerName = function()
			return clientName .. "-Realm"
		end
		ns.canHost = function()
			return clientName == "Me"
		end
		clients[#clients + 1] = { name = name, ns = ns }
	end
	S.members = { player = "Me" }
	for i, name in ipairs(names) do
		S.members["raid" .. i] = name
	end
	S.lootMethod = { 2, nil, 1 }
	for _, client in ipairs(clients) do
		if client.name ~= "Bob" and (client.name ~= "Me" or masterHolds) then
			assert(client.ns.history.storeRecord({
				rollSeq = 1,
				gen = 1,
				time = 1,
				drawId = "1:1",
				link = ITEM,
				itemId = 20001,
				winner = "Me-Realm",
				tier = "N",
				u = 1,
				tiedN = 1,
				counterBefore = 0,
				voters = {},
			}))
		end
	end
	local bob = clients[2].ns
	bob.history.noteHead(1, 1, {})
	local seen, order = {}, {}
	local function deliver(batch)
		for _, entry in ipairs(batch) do
			local chunkNonce = entry.text:match("^HDM2|HISTPAGE|([^|]*)")
			if chunkNonce then
				local key = entry.sender .. "|" .. chunkNonce
				if not seen[key] then
					seen[key] = true
					order[#order + 1] = entry.sender
				end
			end
			for _, client in ipairs(clients) do
				S.sender = client.name .. "-Realm" -- sends raised while handling record this client
				client.ns.onAddonMessage(entry.prefix, entry.text, entry.channel, entry.sender)
			end
		end
	end
	S.sent = {}
	S.sender = "Bob-Realm"
	bob.history.fetchMissing()
	for _ = 1, 120 do
		local batch = S.sent
		S.sent = {}
		deliver(batch)
		for _, client in ipairs(clients) do
			S.sender = client.name .. "-Realm"
			client.ns.history.tick()
			client.ns.tx.pump()
		end
		S.clock = S.clock + 0.25
	end
	return #order, order[1], bob.history.count()
end

do
	local sent, first, bobCount = stormWorld(true)
	check(
		"reply storm suppressed when the Master Looter serves: one page, from the Master Looter",
		sent == 1 and first == "Me-Realm" and bobCount == 1
	)
end

do
	local sent, first, bobCount = stormWorld(false)
	check(
		"reply storm suppressed without the Master Looter: one page from one holder",
		sent == 1 and first ~= "Me-Realm" and bobCount == 1
	)
end

-- 10d. Thirty requesters for the same five rolls produce five pages, not thirty sets.
do
	resetFixtures()
	local ns = S.fullLoad()
	S.members = { player = "Me", raid1 = "Me" }
	for i = 1, 30 do
		S.members["raid" .. (i + 1)] = "R" .. i
	end
	S.lootMethod = { 2, nil, 1 }
	local db = {}
	ns.session.bind(db, "guild:Storm-Realm-Alliance")
	for seq = 1, 5 do
		assert(ns.history.storeRecord({
			rollSeq = seq,
			gen = 1,
			time = seq,
			drawId = "d" .. seq,
			link = ITEM,
			itemId = 20001,
			winner = "Me-Realm",
			tier = "N",
			u = 1,
			tiedN = 1,
			counterBefore = 0,
			voters = {},
		}))
	end
	S.sent = {}
	for i = 1, 30 do
		ns.history.onHistReq("R" .. i .. "-Realm", { "req" .. i, 1, 5, 4, 3, 2, 1 })
	end
	for _ = 1, 80 do
		S.advance(0.25)
	end
	local pageNonces = {}
	for _, entry in ipairs(S.sent) do
		local nonce = entry.text:match("^HDM2|HISTPAGE|([^|]*)")
		if nonce then
			pageNonces[nonce] = true
		end
	end
	local pages = 0
	for _ in pairs(pageNonces) do
		pages = pages + 1
	end
	check("thirty requesters, five rolls: exactly five pages leave", pages == 5)
end

-- 11. Unit level: 100-record ring, reload persistence, codec round trip, worst-case page.
do
	resetFixtures()
	local ns = S.fullLoad()
	S.setGroup({ "Alice" })
	local db = {}
	ns.session.bind(db, "guild:Test-Realm-Alliance")
	for seq = 1, 101 do
		local stored = ns.history.storeRecord({
			rollSeq = seq,
			gen = 1,
			time = 1000 + seq,
			drawId = "1:" .. seq,
			link = ITEM,
			itemId = 20001,
			winner = "Alice-Realm",
			tier = "N",
			u = 1,
			tiedN = 1,
			counterBefore = seq - 1,
			voters = {},
		})
		assert(stored ~= nil, "store " .. seq)
	end
	assert(ns.history.markVoided(1, 50))
	-- check: keeps_newest_100_rolls
	check(
		"keeps_newest_100_rolls: newest first, exactly 100, oldest gone",
		ns.history.count() == 100
			and ns.history.records()[1].rollSeq == 101
			and ns.history.records()[100].rollSeq == 2
			and ns.history.get(1) == nil
	)
	local ns2 = S.fullLoad()
	ns2.session.bind(db, "guild:Test-Realm-Alliance")
	-- check: history_survives_reload
	check(
		"history_survives_reload: same newest-first rolls, winners and voided marks after rebind",
		ns2.history.count() == 100
			and ns2.history.records()[1].rollSeq == 101
			and ns2.history.records()[1].winner == "Alice-Realm"
			and ns2.history.get(50).voided == true
	)
end

-- 11b. Out-of-order fetch arrival keeps records() newest-first by rollSeq.
do
	resetFixtures()
	local ns = S.fullLoad()
	S.setGroup({ "Alice" })
	local db = {}
	ns.session.bind(db, "guild:Test-Realm-Alliance")
	local function store(seq)
		return ns.history.storeRecord({
			rollSeq = seq,
			gen = 1,
			time = 2000 + seq,
			drawId = "1:" .. seq,
			link = ITEM,
			itemId = 20001,
			winner = "Alice-Realm",
			tier = "N",
			u = 1,
			tiedN = 1,
			counterBefore = seq - 1,
			voters = {},
		})
	end
	assert(store(1) ~= nil and store(3) ~= nil and store(2) ~= nil)
	-- check: records_newest_first_after_out_of_order_fetch
	check(
		"records_newest_first_after_out_of_order_fetch: rollSeq 3,2,1 despite arrival 1,3,2",
		ns.history.records()[1].rollSeq == 3
			and ns.history.records()[2].rollSeq == 2
			and ns.history.records()[3].rollSeq == 1
	)
	assert(store(4) ~= nil)
	check(
		"records_newest_first_after_out_of_order_fetch: later seal still lands first",
		ns.history.records()[1].rollSeq == 4 and ns.history.records()[2].rollSeq == 3
	)
end

do
	resetFixtures()
	local ns = S.fullLoad()
	S.setGroup({ "Alice" })
	ns.session.bind({}, "guild:Test-Realm-Alliance")
	local rows = assert(ns.voters.freeze({
		{
			name = "Bob-Realm",
			need = 3,
			available = 3,
			active = "Arms",
			professions = { { name = "Mining", rank = 200 } },
		},
		{ name = "Cat-Realm", need = 1, available = 2, active = "Fire", vote = "g" },
	}))
	ns.voters.setVote(rows, "Bob-Realm", "N")
	local record = {
		rollSeq = 9,
		gen = 2,
		time = 123456,
		drawId = "4:2",
		link = ITEM,
		itemId = 20001,
		note = "Tank prio",
		winner = "Bob-Realm",
		tier = "N",
		u = 1,
		tiedN = 1,
		counterBefore = 3,
		voided = false,
		voters = rows,
	}
	record.resultLine = ns.history.resultLine(record)
	local fields = ns.history.encodeRecordFields(record)
	local decoded = ns.history.decodeRecordFields(fields, record.gen)
	check(
		"history record codec round trip",
		decoded ~= nil
			and decoded.rollSeq == 9
			and decoded.gen == 2
			and decoded.time == 123456
			and decoded.winner == "Bob-Realm"
			and decoded.note == "Tank prio"
			and decoded.tier == "N"
			and decoded.counterBefore == 3
			and decoded.resultLine == record.resultLine
			and #decoded.voters == 2
			and decoded.voters[1].name == "Bob-Realm"
			and decoded.voters[1].vote == "n"
			and decoded.voters[2].vote == "g"
	)
	-- Worst case: forty 50-byte-name rows with both specs and three professions in one page.
	local worstMembers = {}
	for i = 1, 40 do
		local name = string.rep("é", 20) .. "-" .. string.format("%09d", i)
		worstMembers[i] = {
			name = name,
			need = 9999,
			available = 3,
			active = "Destruction",
			second = "Discipline",
			professions = {
				{ name = "Cooking", rank = 1000 },
				{ name = "First Aid", rank = 1000 },
				{ name = "Tailoring", rank = 1000 },
			},
		}
	end
	local worstRows = assert(ns.voters.freeze(worstMembers))
	for _, row in ipairs(worstRows) do
		ns.voters.setVote(worstRows, row.name, "Need")
	end
	local worstRecord = {
		rollSeq = 40,
		gen = 1,
		time = 1,
		drawId = "9:40",
		link = "|cffa335ee|Hitem:19019::::::::60:::::|h[" .. string.rep("Longitemname", 3) .. "]|h|r",
		itemId = 19019,
		winner = worstRows[1].name,
		tier = "N",
		note = string.rep("n", 42),
		u = 1,
		tiedN = 40,
		counterBefore = 9999,
		voided = false,
		voters = worstRows,
	}
	worstRecord.resultLine = ns.history.resultLine(worstRecord)
	local pageFields = ns.history.pageFields("wc", worstRecord)
	local chunks = assert(ns.chunk("HISTPAGE", "wchist", pageFields))
	local assembled
	for _, text in ipairs(chunks) do
		assert(#text <= 255)
		assembled = ns.assemble("Alice-Realm", assert(ns.decode(text))) or assembled
	end
	local whole = assembled ~= nil and #assembled == #pageFields
	if whole then
		for i, field in ipairs(pageFields) do
			whole = whole and assembled[i] == tostring(field)
		end
	end
	check("history_page_worst_case_fits: one worst-case record page reassembles whole", whole and #chunks <= 32)
	-- History pages ride the lowest send lane, below roster, vote, close and seal traffic.
	local lanes = {}
	local origEnqueueAll = ns.tx.enqueueAll
	ns.tx.enqueueAll = function(lane, payloads)
		lanes[#lanes + 1] = lane
		return origEnqueueAll(lane, payloads)
	end
	ns.history.sendPages("lane", { record })
	ns.tx.enqueueAll = origEnqueueAll
	check("history pages ride the lowest send lane", lanes[1] == ns.tx.LANE_LOGS)
	-- Result lines: Need tie, Greed pick.
	local tieRecord = {
		rollSeq = 1,
		gen = 1,
		winner = "Bob-Realm",
		tier = "N",
		u = 2,
		tiedN = 3,
		counterBefore = 2,
		voters = {},
	}
	local greedRecord = {
		rollSeq = 2,
		gen = 1,
		winner = "Cat-Realm",
		tier = "G",
		u = 1,
		tiedN = 4,
		counterBefore = 5,
		voters = {},
	}
	check(
		"result lines name the tie and the random pick",
		ns.history.resultLine(tieRecord):find("lowest counter 2", 1, true) ~= nil
			and ns.history.resultLine(tieRecord):find("tie broken by the draw", 1, true) ~= nil
			and ns.history.resultLine(greedRecord):find("random pick among 4", 1, true) ~= nil
	)
end

-- 12. The draw note (design D6 amended) rides the record: the host build, the
-- peer build from CLOSE, and a fetched page all carry the same 42-char note.
do
	resetFixtures()
	local world = group({ "Me", "Bob" })
	local host = world.as("Me")
	host.draw.random = function()
		return 1
	end
	assert(host.queue.add(assert(host.lootintake.stage(ITEM, { specs = {}, professions = {} }, "Tank prio"))))
	assert(host.drawhost.startQueue())
	world.flush()
	world.advance(1)
	for _, name in ipairs(world.names) do
		world.as(name).peerstate.declare("N")
	end
	world.flush()
	world.advance(3.5)
	world.flush()
	host = world.as("Me")
	local bob = world.as("Bob")
	-- check: record_carries_draw_note
	check(
		"record_carries_draw_note: host record and peer record from CLOSE carry the draw note",
		host.history.records()[1] ~= nil
			and host.history.records()[1].note == "Tank prio"
			and bob.history.records()[1] ~= nil
			and bob.history.records()[1].note == "Tank prio"
	)
	clearHistory(bob)
	bob.history.noteHead(1, 1, {})
	bob.history.fetchMissing()
	world.advance(4)
	bob = world.as("Bob")
	check(
		"record_carries_draw_note: fetched page carries the same note",
		bob.history.count() == 1 and bob.history.records()[1].note == "Tank prio"
	)
end

print = S.realPrint
io.write("test_history ok\n")
