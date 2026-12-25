-- test_voters.lua -- the frozen voters table (voters.lua): frozen rows, frozen order,
-- leaver/unavailable rows, and the design D7 row codec shared by roster, close and history.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.load("data/professions.lua", "voters.lua") -- voters reads ns.PROFESSIONS/SECONDARY lists at load (toc order)
local voters = ns.voters

local function deepEqual(a, b)
	if a == b then
		return true
	end
	if type(a) ~= "table" or type(b) ~= "table" then
		return false
	end
	for key, value in pairs(a) do
		if not deepEqual(value, b[key]) then
			return false
		end
	end
	for key in pairs(b) do
		if a[key] == nil then
			return false
		end
	end
	return true
end

local function namesOf(rows)
	local out = {}
	for index, row in ipairs(rows) do
		out[index] = row.name
	end
	return out
end

local function member(name, need, available, extra)
	local row = { name = name, need = need, available = available }
	if extra then
		for key, value in pairs(extra) do
			row[key] = value
		end
	end
	return row
end

-- check: later_joiner_has_no_row_and_cannot_vote
-- Pure part: the frozen roster has no row for a later joiner and refuses their vote.
-- The host-side declaration refusal is task 4.2.
do
	local rows = assert(voters.freeze({
		member("Alice-Realm", 0, 3),
		member("Bob-Realm", 1, 3),
	}))
	check(
		"later joiner has no row",
		voters.rowFor(rows, "Carol-Realm") == nil and not voters.hasRow(rows, "Carol-Realm")
	)
	check("later joiner cannot vote", voters.setVote(rows, "Carol-Realm", "Need") == false)
	check("roster unchanged by later joiner", #rows == 2 and voters.rowFor(rows, "Alice-Realm") ~= nil)
end

-- check: leaver_keeps_void_row
do
	local rows = assert(voters.freeze({
		member("Alice-Realm", 0, 3, { active = "Arms", second = "Fury" }),
		member("Bob-Realm", 2, 3),
	}))
	assert(voters.setVote(rows, "Alice-Realm", "Need"))
	local before = voters.rowFor(rows, "Alice-Realm")
	assert(voters.markLeaver(rows, "Alice-Realm"))
	local row = voters.rowFor(rows, "Alice-Realm")
	check(
		"leaver keeps the row in place",
		row == before and namesOf(rows)[1] == "Alice-Realm" and voters.flagText(row) == "Leaver"
	)
	check("leaver vote reads void", voters.voteChar(row) == "x")
	check("leaver is no winner candidate", #voters.candidates(rows, "Need") == 0)
	check("leaver cannot vote again", voters.setVote(rows, "Alice-Realm", "Greed") == false)
end

-- check: unavailable_member_keeps_row
do
	local rows = assert(voters.freeze({
		member("Alice-Realm", 0, 3),
		member("Bob-Realm", 1, 1, { active = "Fire", professions = { { name = "Tailoring", rank = 200 } } }),
	}))
	local snapshot = voters.newRow(voters.rowFor(rows, "Bob-Realm"))
	assert(voters.markUnavailable(rows, "Bob-Realm"))
	local row = voters.rowFor(rows, "Bob-Realm")
	check("unavailable member keeps the row", row ~= nil and voters.flagText(row) == "Unavailable")
	local cells = voters.newRow(row)
	cells.flag = nil
	snapshot.flag = nil
	check("unavailable row keeps its last known cells", deepEqual(cells, snapshot))
	assert(voters.markAvailable(rows, "Bob-Realm"))
	check("reconnected member is available again", voters.flagText(voters.rowFor(rows, "Bob-Realm")) == "")
end

-- check: row_order_frozen_at_draw_start
do
	local rows = assert(voters.freeze({
		member("Dan-Realm", 0, 0),
		member("Cara-Realm", 5, 2),
		member("Bob-Realm", 1, 3),
		member("Alice-Realm", 1, 3),
		member("Eve-Realm", 0, 2),
		member("Fred-Realm", 2, 1),
	}))
	-- Best tier (Need, Greed, Roll), then lowest counter, then name.
	local expected = { "Alice-Realm", "Bob-Realm", "Fred-Realm", "Eve-Realm", "Cara-Realm", "Dan-Realm" }
	check("freeze order is best tier, counter, name", deepEqual(namesOf(rows), expected))
	assert(voters.setVote(rows, "Dan-Realm", "Roll"))
	assert(voters.setVote(rows, "Alice-Realm", "Need"))
	assert(voters.markLeaver(rows, "Bob-Realm"))
	assert(voters.setVote(rows, "Cara-Realm", "Greed"))
	check("votes and flags never move rows", deepEqual(namesOf(rows), expected) and voters.isFrozenOrder(rows))
end

-- check: late_facts_keep_cells_and_judge_vote
-- Pure part: frozen cells never change when late facts arrive; the vote is still recorded.
-- Judging that vote against the host's fresh facts is task 4.2.
do
	local professions = { { name = "Mining", rank = 100 } }
	local spec = { active = "Arms" }
	local rows = assert(voters.freeze({
		member("Alice-Realm", 0, 3, { active = nil, second = nil, professions = professions, specRef = spec }),
	}))
	local row = voters.rowFor(rows, "Alice-Realm")
	professions[1].rank = 300
	spec.active = "Fury"
	check(
		"late facts do not reach frozen cells",
		row.active == nil and row.second == nil and row.professions[1].rank == 100
	)
	check("vote still recorded on frozen row", voters.setVote(rows, "Alice-Realm", "Need") == true)
	check("cells still frozen after the vote", row.active == nil and row.need == 0 and row.available == 3)
end

-- check: leaver_cannot_win_even_lowest_counter
-- Pure part: winner candidates exclude the leaver even at the lowest counter.
-- The pick itself (task 4.3) then lands on the next eligible voter.
do
	local rows = assert(voters.freeze({
		member("Alice-Realm", 0, 3),
		member("Bob-Realm", 2, 3),
		member("Cara-Realm", 1, 3),
	}))
	assert(voters.setVote(rows, "Alice-Realm", "Need"))
	assert(voters.setVote(rows, "Bob-Realm", "Need"))
	assert(voters.setVote(rows, "Cara-Realm", "Need"))
	assert(voters.markLeaver(rows, "Alice-Realm"))
	local candidates = voters.candidates(rows, "n")
	check(
		"lowest-counter leaver cannot win; next eligible candidates remain in order",
		#candidates == 2 and candidates[1].name == "Cara-Realm" and candidates[2].name == "Bob-Realm"
	)
end

-- First vote is final: a second declaration is refused and the first vote stands.
do
	local rows = assert(voters.freeze({
		member("Alice-Realm", 0, 3),
		member("Bob-Realm", 1, 3),
	}))
	check("first vote accepted", voters.setVote(rows, "Alice-Realm", "Greed") == true)
	check("second vote refused", voters.setVote(rows, "Alice-Realm", "Need") == false)
	check(
		"first vote stands after the refused second",
		voters.voteOf(rows, "Alice-Realm") == "g"
			and #voters.candidates(rows, "g") == 1
			and #voters.candidates(rows, "n") == 0
	)
	check("repeating the same vote is still refused", voters.setVote(rows, "Alice-Realm", "Greed") == false)
	-- The library-reported Druid tree name carries a wire position like every other spec.
	local feral = voters.encodeRow(assert(voters.newRow(member("Cara-Realm", 0, 3, { active = "Feral Combat" }))))
	local feralFields = {}
	for part in (feral .. "~"):gmatch("(.-)~") do
		feralFields[#feralFields + 1] = part
	end
	check(
		"Feral Combat travels by position and back",
		feralFields[4]:match("^%d+$") ~= nil and assert(voters.decodeRow(feral)).active == "Feral Combat"
	)
end

-- Order stability property: input order never changes the frozen order, ties included.
do
	local seed = 12345
	local function rnd(n)
		seed = (seed * 1103515245 + 12345) % 2147483648
		return seed % n
	end
	local pool = {}
	for i = 1, 12 do
		pool[i] = "Player" .. i .. "-Realm"
	end
	for trial = 1, 200 do
		local members = {}
		for i = 1, 12 do
			members[i] = member(pool[i], rnd(4), rnd(4))
		end
		local shuffled = {}
		for i = 1, 12 do
			shuffled[i] = members[i]
		end
		for i = 12, 2, -1 do
			local j = rnd(i) + 1
			shuffled[i], shuffled[j] = shuffled[j], shuffled[i]
		end
		local a = assert(voters.freeze(members))
		local b = assert(voters.freeze(shuffled))
		check("order stable under input shuffle (trial " .. trial .. ")", deepEqual(namesOf(a), namesOf(b)))
		check("frozen order verifies (trial " .. trial .. ")", voters.isFrozenOrder(a))
		for i = 2, #a do
			check("adjacent rows compare non-descending (trial " .. trial .. ")", voters.compare(a[i - 1], a[i]) <= 0)
			check("compare is antisymmetric (trial " .. trial .. ")", voters.compare(a[i], a[i - 1]) >= 0)
		end
	end
end

-- Codec round-trip property: decode(encode(rows)) re-encodes byte-identically, and
-- non-leaver rows come back field-for-field equal (a leaver vote travels as "x").
do
	local seed = 987654321
	local function rnd(n)
		seed = (seed * 1103515245 + 12345) % 2147483648
		return seed % n
	end
	local specChoices = { nil, false, "Arms", "Beast Mastery", "Destruction", "Custom Spec", "A%B~C,D:E" }
	local profChoices = {
		nil,
		{},
		{ { name = "Mining", rank = 300 } },
		{ { name = "Cooking", rank = 1000 }, { name = "Odd Prof%~,:", rank = 0 } },
		{ { name = "First Aid", rank = 75 }, { name = "Tailoring", rank = 1 } },
	}
	local voteChoices = { nil, "n", "g", "r", "p" }
	for trial = 1, 100 do
		local members = {}
		for i = 1, 8 do
			members[i] = member("P" .. trial .. "x" .. i .. "-Realm", rnd(10000), rnd(4), {
				active = specChoices[rnd(#specChoices) + 1],
				second = specChoices[rnd(#specChoices) + 1],
				professions = profChoices[rnd(#profChoices) + 1],
			})
		end
		local rows = assert(voters.freeze(members))
		for _, row in ipairs(rows) do
			local vote = voteChoices[rnd(#voteChoices) + 1]
			if vote then
				voters.setVote(rows, row.name, vote)
			end
		end
		if rnd(3) == 0 then
			voters.markLeaver(rows, rows[1].name)
		end
		if rnd(3) == 0 then
			voters.markUnavailable(rows, rows[#rows].name)
		end
		for _, withVote in ipairs({ false, true }) do
			local encoded = voters.encodeRows(rows, withVote)
			local decoded = assert(voters.decodeRows(encoded, withVote))
			local reencoded = voters.encodeRows(decoded, withVote)
			check("codec round trip is byte-stable (trial " .. trial .. ")", deepEqual(reencoded, encoded))
			if withVote then
				for index, row in ipairs(rows) do
					if row.flag ~= "leaver" then
						check("decoded row equals original (trial " .. trial .. ")", deepEqual(decoded[index], row))
					end
				end
			end
		end
	end
end

-- Codec refusals: bad rows decode to nil plus a reason, never an error or a guess.
do
	local bad = {
		"~3~1~2~3~-",
		"Alice~9~1~2~3~-",
		"Alice~3~-1~2~3~-",
		"Alice~3~1~99~3~-",
		"Alice~3~1~2~3~Mining:1001",
		"Alice~3~1~2~3",
		"Alice~3~1~2~3~Mining:10~q",
		"Alice~3~1~2~3~Mining:10~n~Z",
	}
	for _, text in ipairs(bad) do
		local row, why = voters.decodeRow(text, true)
		check("bad row refused: " .. text, row == nil and type(why) == "string")
	end
	local dup, dupWhy = voters.freeze({ member("Alice-Realm", 0, 3), member("Alice-Realm", 1, 3) })
	check("duplicate names refused at freeze", dup == nil and dupWhy:find("duplicate", 1, true) ~= nil)
	local badRow, badWhy = voters.newRow({ name = "Alice-Realm", need = -1, available = 3 })
	check("negative counter refused", badRow == nil and badWhy ~= nil)
	local badFlag, badFlagWhy = voters.newRow({ name = "Alice-Realm", need = 0, available = 3, flag = "gone" })
	check("unknown flag refused", badFlag == nil and badFlagWhy ~= nil)
end

-- 40-row worst case (design D7 budget): 50-byte names, in-list specs and professions,
-- four-digit counters. The roster rows alone must stay well under the 6000-byte ceiling.
do
	local members = {}
	for i = 1, 40 do
		local name = string.rep("A", 40) .. "-" .. string.format("%09d", i)
		assert(#name == 50)
		members[i] = member(name, 9999, 3, {
			active = "Destruction",
			second = "Discipline",
			professions = {
				{ name = "Cooking", rank = 1000 },
				{ name = "First Aid", rank = 1000 },
				{ name = "Fishing", rank = 1000 },
			},
		})
	end
	local rows = assert(voters.freeze(members))
	for _, row in ipairs(rows) do
		voters.setVote(rows, row.name, "Need")
	end
	local encoded = voters.encodeRows(rows, true)
	local total = 0
	for _, text in ipairs(encoded) do
		total = total + #text + 1 -- one field separator per row on the wire
	end
	S.realPrint("voters worst-case 40 rows (design lists): " .. total .. " bytes")
	check("40-row worst case fits the design budget", total < 5000)
	check("40-row worst case decodes", voters.decodeRows(encoded, true) ~= nil)

	-- Hostile-text bound, reported not asserted: names outside the fixed lists travel as
	-- text (40-char specs, 32-char professions). Chunking carries it; the design budget
	-- above is the realistic ceiling because real spec/profession names are in the lists.
	local hostile = {}
	for i = 1, 40 do
		hostile[i] = member(string.rep("B", 40) .. "-" .. string.format("%09d", i), 999999, 3, {
			active = string.rep("S", 40),
			second = string.rep("T", 40),
			professions = {
				{ name = string.rep("P", 32), rank = 1000 },
				{ name = string.rep("Q", 32), rank = 1000 },
				{ name = string.rep("R", 32), rank = 1000 },
			},
		})
	end
	local hostileTotal = 0
	for _, text in ipairs(voters.encodeRows(assert(voters.freeze(hostile)), true)) do
		hostileTotal = hostileTotal + #text + 1
	end
	S.realPrint("voters worst-case 40 rows (all-text names): " .. hostileTotal .. " bytes")
end

-- Host/network scenarios (task 4.2): frozen roster and public votes over the wire.
local W = assert(loadfile("tests/world.lua"))()(S)
local CHEST = "|cffa335ee|Hitem:19019::::::::60:::::|h[Chestplate]|h|r"
S.items[19019] = { class = 4, subclass = 4, equipLoc = "INVTYPE_CHEST", ilvl = 150, req = 60, quality = 4 }
S.items[CHEST] = S.items[19019]

local function hostGroup(names, classes)
	local world = W.new(names, names[1])
	for name, class in pairs(classes or {}) do
		world.classes[name] = class
	end
	for _, name in ipairs(names) do
		world.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world.advance(2)
	return world
end

local function stageDraw(world, filter)
	local ns = world.as("Me")
	assert(ns.queue.add(assert(ns.lootintake.stage(CHEST, filter or { specs = {}, professions = {} }, ""))))
	local d = assert(ns.drawhost.startQueue())
	world.flush()
	world.advance(1)
	return world.as("Me"), d
end

-- Accepted votes are public at once and show on the voter's own row everywhere.
do
	local world = hostGroup({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	stageDraw(world)
	world.as("Bob").peerstate.declare("N")
	world.flush()
	world.advance(1)
	local cat = world.as("Cat")
	-- check: vote_visible_on_every_card_as_it_arrives
	check(
		"vote_visible_on_every_card_as_it_arrives: Cat's card shows Bob's vote while open",
		voters.voteOf(cat.draw.current.roster, "Bob-Realm") == "n" and cat.draw.current.tally["Bob-Realm"].tier == "N"
	)
	world.as("Me").peerstate.declare("R")
	world.flush()
	world.advance(2)
	local bob = world.as("Bob")
	-- check: accepted_vote_shows_on_own_row
	check(
		"accepted_vote_shows_on_own_row: Bob's own row shows Need from the public VOTE",
		bob.draw.current.myTier == "N" and voters.voteOf(bob.draw.current.roster, "Bob-Realm") == "n"
	)
	-- Stale or repeated vote lists change nothing (revision guard).
	local catNow = world.as("Cat")
	local catDraw, catRev = catNow.draw.current, catNow.draw.current.voteRevision
	local forgedChars = {}
	for index, row in ipairs(catDraw.roster) do
		forgedChars[index] = row.name == "Bob-Realm" and "g" or voters.voteChar(row)
	end
	catNow.peerstate.onVote("Me-Realm", { catDraw.id, catDraw.epoch, catRev, table.concat(forgedChars) })
	catNow.peerstate.onVote("Me-Realm", { catDraw.id, catDraw.epoch, catRev - 1, table.concat(forgedChars) })
	check(
		"equal/lower revision vote lists change nothing",
		catDraw.voteRevision == catRev and voters.voteOf(catDraw.roster, "Bob-Realm") == "n"
	)
end

-- Rejections stay private to the voter and free them to declare again.
do
	local world = hostGroup({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	stageDraw(world, { specs = {}, professions = { "Blacksmithing" } })
	local acksToBob, acksToCat = 0, 0
	world.drop = function(entry, to)
		if entry.channel == "WHISPER" and entry.text:find("HDM2|ACK|", 1, true) then
			if to == "Bob" then
				acksToBob = acksToBob + 1
			elseif to == "Cat" then
				acksToCat = acksToCat + 1
			end
		end
		return false
	end
	local bob = world.as("Bob")
	bob.draw.current.pendingTier = "N"
	bob.tx.enqueue(bob.tx.LANE_VOTE, assert(bob.encode("DECLARE", { bob.draw.current.id, "N" })), "Me-Realm")
	world.flush()
	world.advance(1)
	bob = world.as("Bob")
	world.drop = nil
	-- check: rejection_private_and_frees_redeclare
	check(
		"rejection_private_and_frees_redeclare: only Bob got the named reason, privately",
		acksToBob >= 1
			and acksToCat == 0
			and (bob.draw.current.ackError or ""):find("Blacksmithing", 1, true) ~= nil
			and bob.draw.current.pendingTier == nil
			and world.as("Me").draw.current.tally["Bob-Realm"] == nil
	)
	check("Bob may declare again while collecting", world.as("Bob").peerstate.declare("R") == true)
	world.flush()
	world.advance(3)
	check("Bob's re-declared Roll is accepted", world.as("Me").draw.current.tally["Bob-Realm"].tier == "R")
end

-- Later joiner: STATE carries no tally/roster rows, and a forged declaration
-- from them is refused for lack of a roster row (presence still recorded).
do
	local world = hostGroup(
		{ "Me", "Bob", "Cat", "Dan" },
		{ Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST", Dan = "MAGE" }
	)
	-- Dan joins after the draw opens: not a group member while it starts.
	for i, name in ipairs(world.names) do
		if name == "Dan" then
			table.remove(world.names, i)
			break
		end
	end
	S.resetFacts()
	world.advance(1)
	local _, d = stageDraw(world)
	world.as("Me").peerstate.declare("N")
	world.flush()
	world.advance(1)
	local dan = world.as("Dan")
	check(
		"joiner receiving the ROSTER/VOTE broadcasts holds no roster and no votes",
		dan.draw.current ~= nil and dan.draw.current.roster == nil and next(dan.draw.current.tally) == nil
	)
	local danKinds = {}
	world.drop = function(entry, to)
		if to == "Dan" then
			danKinds[#danKinds + 1] = entry.text:match("^HDM2|(%w+)")
		end
		return false
	end
	dan.draw.clear()
	dan.draw.respondents = {}
	world.names[#world.names + 1] = "Dan"
	world.fire("Dan", "GROUP_ROSTER_UPDATE")
	world.advance(4) -- HELLO + the host's coalesced STATE answer
	world.drop = nil
	local sawState, sawRosterOrVote = false, false
	for _, kind in ipairs(danKinds) do
		sawState = sawState or kind == "STATE"
		sawRosterOrVote = sawRosterOrVote or kind == "ROSTER" or kind == "VOTE"
	end
	check("later joiner's state request sends STATE but no ROSTER and no VOTE", sawState and not sawRosterOrVote)
	dan = world.as("Dan")
	-- check: later_joiner_snapshot_has_no_tally
	check(
		"later_joiner_snapshot_has_no_tally: snapshot carries no roster, no tally rows, no own row",
		dan.draw.current ~= nil
			and dan.draw.current.id == d.id
			and dan.draw.current.roster == nil
			and next(dan.draw.current.tally) == nil
	)
	dan.tx.enqueue(dan.tx.LANE_VOTE, assert(dan.encode("DECLARE", { d.id, "N" })), "Me-Realm")
	world.flush()
	world.advance(1)
	local host = world.as("Me")
	-- check: non_roster_declaration_grants_no_vote
	check(
		"non_roster_declaration_grants_no_vote: host refuses and the frozen roster is unchanged",
		host.draw.current.tally["Dan-Realm"] == nil
			and voters.rowFor(host.draw.current.roster, "Dan-Realm") == nil
			and #host.draw.current.roster == 3
			and host.draw.respondents["Dan-Realm"] == true
	)
end

-- Reconnecting roster member gets the current table with votes cast so far.
do
	local world = hostGroup({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	local _, d = stageDraw(world)
	world.as("Bob").peerstate.declare("N")
	world.flush()
	world.advance(2)
	world.as("Cat").peerstate.declare("R")
	world.flush()
	world.advance(2)
	local bob = world.as("Bob")
	bob.draw.clear()
	bob.draw.respondents = {}
	world.fire("Bob", "GROUP_ROSTER_UPDATE")
	world.advance(4)
	bob = world.as("Bob")
	-- check: reconnect_before_lock_gets_current_table
	check(
		"reconnect_before_lock_gets_current_table: roster and both cast votes restored, own tier kept",
		bob.draw.current ~= nil
			and bob.draw.current.id == d.id
			and bob.draw.current.roster ~= nil
			and voters.voteOf(bob.draw.current.roster, "Bob-Realm") == "n"
			and voters.voteOf(bob.draw.current.roster, "Cat-Realm") == "r"
			and bob.draw.current.myTier == "N"
	)
end

-- After lock no live card appears for the locked draw on reconnect.
do
	local world = hostGroup({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	local _, d = stageDraw(world)
	world.as("Bob").peerstate.declare("N")
	world.flush()
	world.as("Me").drawhost.lock()
	world.flush()
	world.advance(2)
	local bob = world.as("Bob")
	bob.draw.clear()
	bob.draw.respondents = {}
	world.fire("Bob", "GROUP_ROSTER_UPDATE")
	world.advance(3)
	bob = world.as("Bob")
	local cardShown = bob.cardView ~= nil
		and bob.cardView.frame ~= nil
		and bob.cardView.frame.IsShown ~= nil
		and bob.cardView.frame:IsShown() == true
	-- check: after_lock_no_live_card
	check(
		"after_lock_no_live_card: no live card for the locked id at all on reconnect",
		bob.draw.current == nil and not cardShown
	)
end

-- A reloaded host (respondents forgotten) still freezes every member's row and
-- waits for their votes instead of sealing alone.
do
	local world = hostGroup(
		{ "Me", "Bob", "Cat", "Dan" },
		{ Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST", Dan = "MAGE" }
	)
	local host = world.as("Me")
	assert(host.queue.add(assert(host.lootintake.stage(CHEST, { specs = {}, professions = {} }, ""))))
	host.draw.respondents = { [host.playerName()] = true }
	local d = assert(host.drawhost.startQueue())
	check("host votes at once after reload", host.peerstate.declare("N") == true)
	world.flush()
	world.advance(4) -- past the settle window
	host = world.as("Me")
	-- check: reloaded_host_waits_for_roster_votes
	check(
		"reloaded_host_waits_for_roster_votes: all three members are roster rows and the draw has not sealed",
		host.draw.current ~= nil
			and host.draw.current.id == d.id
			and host.draw.current.phase == "open"
			and voters.rowFor(host.draw.current.roster, "Bob-Realm") ~= nil
			and voters.rowFor(host.draw.current.roster, "Cat-Realm") ~= nil
			and voters.rowFor(host.draw.current.roster, "Dan-Realm") ~= nil
	)
end

-- Row professions trim (design D7): two primaries, plus the secondary the
-- item's recipe rule names; unknown stays unknown, known-none stays known-none.
do
	local nsP = S.fullLoad()
	S.setGroup({ "Me", "Bob" })
	S.setFacts("Bob", {
		class = "MAGE",
		level = 60,
		spec = { active = "Fire", second = false },
		professions = {
			{ name = "Alchemy", rank = 100 },
			{ name = "Mining", rank = 200 },
			{ name = "Cooking", rank = 50 },
			{ name = "First Aid", rank = 60 },
			{ name = "Fishing", rank = 70 },
		},
	})
	S.facts["Bob-Realm"] = S.facts["Bob"]
	local function bobRowProfessions(filter)
		local d = nsP.draw.open({
			id = "9:trim" .. tostring(math.random(100000, 999999)),
			epoch = 9,
			link = CHEST,
			itemId = 19019,
			filter = filter,
			host = true,
		})
		local row = nsP.voters.rowFor(d.roster, "Bob-Realm")
		local names = {}
		for index, prof in ipairs(row and row.professions or {}) do
			names[index] = prof.name .. ":" .. prof.rank
		end
		return names, row
	end
	local gearNames = bobRowProfessions({ specs = {}, professions = {} })
	check(
		"gear draw row lists exactly the two primaries with ranks",
		#gearNames == 2 and gearNames[1] == "Alchemy:100" and gearNames[2] == "Mining:200"
	)
	local recipeNames = bobRowProfessions({
		specs = {},
		professions = { "Cooking" },
		recipe = { profession = "Cooking", skill = 1 },
	})
	check(
		"Cooking recipe draw row lists two primaries plus Cooking",
		#recipeNames == 3
			and recipeNames[1] == "Alchemy:100"
			and recipeNames[2] == "Mining:200"
			and recipeNames[3] == "Cooking:50"
	)
	S.setFacts("Bob", { class = "MAGE", level = 60, spec = { active = "Fire", second = false } })
	S.facts["Bob-Realm"] = S.facts["Bob"]
	local _, unknownRow = bobRowProfessions({ specs = {}, professions = {} })
	check("unknown professions stay unknown (nil) on the row", unknownRow.professions == nil)
	S.setFacts("Bob", { class = "MAGE", level = 60, spec = { active = "Fire", second = false }, professions = {} })
	S.facts["Bob-Realm"] = S.facts["Bob"]
	local _, noneRow = bobRowProfessions({ specs = {}, professions = {} })
	check(
		"known-none professions stay known-none (empty) on the row",
		noneRow.professions ~= nil and #noneRow.professions == 0
	)
end

-- Raid roster freeze (sim live-card probe): in a raid the token list already
-- includes the host (raid1 is self), so freezing self + roster must still
-- yield exactly one row per member, and the draw must lock once all voted.
do
	local nsR = S.fullLoad()
	S.members = { player = "Me", raid1 = "Me", raid2 = "Bob", raid3 = "Cat" }
	S.lootMethod = { 2, nil, 1 } -- Me is raid Master Looter
	local d = nsR.draw.open({
		id = "9:raid" .. tostring(math.random(100000, 999999)),
		epoch = 9,
		link = CHEST,
		itemId = 19019,
		filter = { specs = {}, professions = {} },
		host = true,
	})
	local counts = {}
	for _, row in ipairs(d.roster or {}) do
		counts[row.name] = (counts[row.name] or 0) + 1
	end
	check(
		"raid roster freezes one row per member (host not duplicated)",
		#d.roster == 3 and counts["Me-Realm"] == 1 and counts["Bob-Realm"] == 1 and counts["Cat-Realm"] == 1
	)
	voters.setVote(d.roster, "Me-Realm", "R")
	voters.setVote(d.roster, "Bob-Realm", "R")
	voters.setVote(d.roster, "Cat-Realm", "R")
	check("all-voted raid roster passes the lock test", nsR.draw.allDeclared() == true)
	S.setGroup({})
end

-- Real Forever name forms (LibAddonComm identity.lua, measured):
-- UnitFullName yields (first, surname), never a realm. Hoardmark's fullName
-- therefore reads "First-Surname" (hyphen-joined), a bare first name takes
-- the local player's surname component, and the same player can arrive as
-- "Me Smith" / "Me-Smith" / "me-smith" depending on the source. The frozen
-- roster must still hold exactly one row per member in every form.
do
	local nsS = S.fullLoad()
	local saveRealm, saveRealms = S.realm, S.realms
	S.realm = nil
	S.realms = { player = "Smith", raid1 = "Smith", raid2 = "Jones" } -- raid3: no surname of its own
	S.members = { player = "Me", raid1 = "Me", raid2 = "Bob", raid3 = "Cat" }
	S.lootMethod = { 2, nil, 1 }
	local capturedMembers = nil
	local origBuild = nsS.drawseal.buildVoterRows
	nsS.drawseal.buildVoterRows = function(d, members)
		capturedMembers = members
		return origBuild(d, members)
	end
	local dS = nsS.draw.open({
		id = "9:surname" .. tostring(math.random(100000, 999999)),
		epoch = 9,
		link = CHEST,
		itemId = 19019,
		filter = { specs = {}, professions = {} },
		host = true,
	})
	check(
		"surnamed raid freeze holds one row per member in Forever name forms",
		deepEqual(namesOf(dS.roster or {}), { "Bob-Jones", "Cat-Smith", "Me-Smith" })
	)
	local selfForms = 0
	for _, entry in ipairs(capturedMembers or {}) do
		if nsS.sameCharacter(entry.name, "Me-Smith") then
			selfForms = selfForms + 1
		end
	end
	check("draw open hands the builder a member list with self exactly once", selfForms == 1)
	local built = nsS.drawseal.buildVoterRows(
		{ filter = { specs = {}, professions = {} }, itemId = 19019, facts = {} },
		{
			{ name = "Me-Smith" },
			{ name = "Me Smith" },
			{ name = "me-smith" },
			{ name = "Bob-Jones" },
			{ name = "Bob Jones" },
			{ name = "Cat" },
			{ name = "Cat-Smith" },
		}
	)
	local builtNames = {}
	for index, row in ipairs(built) do
		builtNames[index] = row.name
	end
	check(
		"built roster can never hold a duplicate name in any form (first wins)",
		deepEqual(builtNames, { "Me-Smith", "Bob-Jones", "Cat" })
	)
	local formDup, formWhy = voters.freeze({ member("Bob Jones", 0, 3), member("Bob-Jones", 1, 3) })
	check(
		"freeze refuses duplicate names across separator forms",
		formDup == nil and formWhy ~= nil and formWhy:find("duplicate", 1, true) ~= nil
	)
	S.realm, S.realms = saveRealm, saveRealms
	S.setGroup({})
end

S.realPrint("test_voters ok")
