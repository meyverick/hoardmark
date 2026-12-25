-- test_audit.lua -- peer-side CLOSE verification: replay the winner from counters before
-- the roll and the published draw number, compare those counters with local standings
-- adjusted for the charge, skip the comparison when standings are incomplete.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local CHEST = "|cffa335ee|Hitem:19019::::::::60:::::|h[Chestplate]|h|r"

local ns = S.load(
	"core.lua",
	"group.lua",
	"session.lua",
	"data/professions.lua",
	"voters.lua",
	"election.lua",
	"drawseal.lua",
	"audit.lua"
)
S.items[19019] = { equipLoc = "INVTYPE_CHEST", ilvl = 150, req = 60, quality = 4, class = 4, subclass = 4 }
S.items[CHEST] = S.items[19019]

-- Local standings after the charge has applied: Bob was charged (0 before -> 1 now).
ns.session.row("Bob-Realm", true).need = 1
ns.session.row("Me-Realm", true).need = 1
ns.session.row("Cat-Realm", true).need = 2

local function sampleDraw(overrides)
	local d = {
		id = "1:1",
		link = CHEST,
		itemId = 19019,
		winner = "Bob-Realm",
		winnerTier = "N",
		record = { u = 1, tiedN = 1, need = 2, greed = 0, roll = 1 },
		tally = {
			["Bob-Realm"] = { voter = "Bob-Realm", tier = "N", need = 0 },
			["Me-Realm"] = { voter = "Me-Realm", tier = "N", need = 1 },
			["Cat-Realm"] = { voter = "Cat-Realm", tier = "R", need = 2 },
		},
	}
	for k, v in pairs(overrides or {}) do
		d[k] = v
	end
	return d
end

-- 1. Matching record is silent: replay picks Bob (lowest counter before) and every
-- published counter matches local standings adjusted for Bob's charge.
do
	local diffs = ns.audit.check(sampleDraw(), true, true)
	-- check: matching_result_is_silent
	check("matching_result_is_silent: matching record produces zero differences", #diffs == 0)
	-- check: replay_derives_published_winner
	check("replay_derives_published_winner: replay from counters before derives Bob", ns.election.replay({
		{ voter = "Me-Realm", tier = "N", need = 1 },
		{ voter = "Bob-Realm", tier = "N", need = 0 },
		{ voter = "Cat-Realm", tier = "R", need = 2 },
	}, 1) == "Bob-Realm")
end

-- 2. Close rows are built with counters BEFORE the draw: build, then charge, and the
-- built rows keep the pre-charge values.
do
	ns.session.row("Bob-Realm", true).need = 2
	ns.session.row("Me-Realm", true).need = 5
	local d = { filter = nil, itemId = 19019, facts = {} }
	local rows = ns.drawseal.buildVoterRows(d, {
		{ voter = "Bob-Realm", tier = "N" },
		{ voter = "Me-Realm", tier = "N" },
	})
	ns.session.charge("Bob-Realm", "N")
	local bobRow = ns.voters.rowFor(rows, "Bob-Realm")
	local meRow = ns.voters.rowFor(rows, "Me-Realm")
	-- check: close_record_carries_counters_before
	check(
		"close_record_carries_counters_before: rows keep the counters from before the charge",
		bobRow ~= nil and bobRow.need == 2 and meRow ~= nil and meRow.need == 5
	)
	ns.session.row("Bob-Realm", true).need = 1
	ns.session.row("Me-Realm", true).need = 1
end

-- 3. Wrong winner is flagged with both published and replayed winner.
do
	local d = sampleDraw({ winner = "Me-Realm" })
	local diffs = ns.audit.check(d, true, true)
	-- check: wrong_winner_flagged
	check(
		"wrong_winner_flagged: diff names published and replayed winners",
		#diffs >= 1 and diffs[1]:find("Me-Realm", 1, true) ~= nil and diffs[1]:find("Bob-Realm", 1, true) ~= nil
	)
end

-- 4. A counter before the roll that disagrees with adjusted local standings is
-- flagged naming the voter (Cat's Roll vote leaves the replay untouched).
do
	local d = sampleDraw()
	d.tally["Cat-Realm"].need = 9
	local diffs = ns.audit.check(d, true, true)
	-- check: wrong_counter_before_flagged
	check(
		"wrong_counter_before_flagged: diff names the voter whose counter disagrees",
		#diffs == 1 and diffs[1]:find("Cat-Realm", 1, true) ~= nil
	)
end

-- 5. Incomplete standings skip the counter comparison but still replay the winner.
do
	local d = sampleDraw()
	d.tally["Cat-Realm"].need = 9
	-- check: incomplete_standings_skip_counter_comparison
	check(
		"incomplete_standings_skip_counter_comparison: partial standings skip counter diffs",
		#ns.audit.check(d, false) == 0
	)
	d.winner = "Me-Realm"
	check("incomplete standings still catch a wrong winner", #ns.audit.check(d, false) >= 1)
end

-- 6. Peer onClose prints one notice on mismatch and dispatches DRAW_AUDIT_MISMATCH,
-- still applies host values, and a close completing after validation still verifies.
do
	local world = W.new({ "Me", "Bob" }, "Me")
	world.classes = { Me = "WARRIOR", Bob = "MAGE" }
	for _, name in ipairs({ "Me", "Bob" }) do
		world.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world.advance(2)
	local host = world.as("Me")
	local staged = assert(host.lootintake.stage(CHEST, { specs = {}, professions = {} }, ""))
	assert(host.queue.add(staged))
	local hd = assert(host.drawhost.startQueue())
	world.flush()

	local bob = world.as("Bob")
	bob.session.row("Me-Realm", true).need = 1
	local events = {}
	bob.on("DRAW_AUDIT_MISMATCH", function(drawObj, list)
		events[#events + 1] = { id = drawObj.id, list = list }
	end)
	local function voterRow(name, need, vote)
		return bob.voters.encodeRow(
			assert(bob.voters.newRow({ name = name, available = 3, need = need, vote = vote })),
			true
		)
	end
	-- Rigged CLOSE: publishes Me-Realm as winner, but u=1 over counters before the
	-- roll (Bob 0, Me 1) replays Bob.
	local badClose = {
		hd.id,
		"Me-Realm",
		"N",
		"1",
		"1",
		"2",
		"0",
		"0",
		voterRow("Bob-Realm", 0, "N"),
		voterRow("Me-Realm", 1, "N"),
	}
	-- Validation lands first (charge applied, draw remembered), then the close
	-- completes late: verification must still run against the retained context.
	bob.session.state.epoch = bob.session.epoch()
	local validateFields = {
		hd.id,
		bob.session.epoch(),
		bob.session.seq() + 1,
		"Me-Realm",
		"N",
		"1",
		"2",
		"0",
		"Me-Realm",
		CHEST,
	}
	S.chat = {}
	bob.peerstate.onValidate("Me-Realm", validateFields)
	bob.peerstate.onClose("Me-Realm", badClose)
	local notices = 0
	local sawNotice = false
	for _, line in ipairs(S.chat) do
		if line:find("audit mismatch on", 1, true) then
			notices = notices + 1
			if line:find(CHEST, 1, true) and line:find("Bob-Realm", 1, true) then
				sawNotice = true
			end
		end
	end
	-- check: late_close_still_verifies
	check(
		"late_close_still_verifies: close after validation still flags the rigged winner",
		notices == 1 and sawNotice and #events == 1 and #events[1].list >= 1
	)
	-- Duplicate CLOSE does not repeat the notice.
	bob.peerstate.onClose("Me-Realm", badClose)
	check("duplicate CLOSE does not re-dispatch mismatch", #events == 1)
	check("late close diffs name only the winner (charge already applied)", #events[1].list == 1)

	-- Host never audits itself via peer.onClose.
	host = world.as("Me")
	local hostEvents = 0
	host.on("DRAW_AUDIT_MISMATCH", function()
		hostEvents = hostEvents + 1
	end)
	host.peerstate.onClose("Me-Realm", badClose)
	check("host never audits itself", hostEvents == 0)
end

-- 7. Timing and missing rows: a normal-order CLOSE audits before VALIDATE
-- applies the charge, so the winner's published counter compares unadjusted;
-- a voter with no local row is incomplete for that row and is skipped (the
-- comparison must never invent a 0 and print a negative counter).
do
	ns.session.row("Bob-Realm", true).need = 0
	ns.session.row("Me-Realm", true).need = 1
	ns.session.row("Cat-Realm", true).need = 2
	check(
		"pre-charge standings match published counters without adjustment",
		#ns.audit.check(sampleDraw(), true, false) == 0
	)
	ns.session.row("Bob-Realm", true).need = 1
	local sampleOne = sampleDraw()
	sampleOne.tally["Bob-Realm"].need = 1
	check("pre-charge winner at counter 1 matches without adjustment", #ns.audit.check(sampleOne, true, false) == 0)
	ns.session.row("Bob-Realm", true).need = 0
	local wrongPre = sampleDraw()
	wrongPre.tally["Cat-Realm"].need = 9
	check("pre-charge wrong counter still flagged", #ns.audit.check(wrongPre, true, false) == 1)
	ns.session.state.rows["Bob-Realm"] = nil
	check(
		"missing local row skips its counter comparison (no negative local counter)",
		#ns.audit.check(sampleDraw(), true, true) == 0
	)
	local sampleMissing = sampleDraw()
	sampleMissing.tally["Bob-Realm"].need = 5
	local bobCounterDiff = false
	for _, diff in ipairs(ns.audit.check(sampleMissing, true, false)) do
		if diff:find("counter for Bob-Realm", 1, true) then
			bobCounterDiff = true
		end
	end
	check("missing local row skips even a nonzero published counter", not bobCounterDiff)
	ns.session.row("Bob-Realm", true).need = 1
end

-- 8. Normal peer order (CLOSE before VALIDATE): a correct close is silent and
-- the charge lands only with VALIDATE.
do
	local world8 = W.new({ "Me", "Bob" }, "Me")
	world8.classes = { Me = "WARRIOR", Bob = "MAGE" }
	for _, name in ipairs({ "Me", "Bob" }) do
		world8.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world8.advance(2)
	local host8 = world8.as("Me")
	local staged8 = assert(host8.lootintake.stage(CHEST, { specs = {}, professions = {} }, ""))
	assert(host8.queue.add(staged8))
	local hd8 = assert(host8.drawhost.startQueue())
	world8.flush()
	local bob8 = world8.as("Bob")
	bob8.session.row("Bob-Realm", true).need = 1
	bob8.session.row("Me-Realm", true).need = 2
	local events8 = {}
	bob8.on("DRAW_AUDIT_MISMATCH", function(drawObj, list)
		events8[#events8 + 1] = { id = drawObj.id, list = list }
	end)
	local function closeRow8(name, need, vote)
		return bob8.voters.encodeRow(
			assert(bob8.voters.newRow({ name = name, available = 3, need = need, vote = vote })),
			true
		)
	end
	local goodClose = {
		hd8.id,
		"Bob-Realm",
		"N",
		"1",
		"1",
		"2",
		"0",
		"0",
		closeRow8("Bob-Realm", 1, "n"),
		closeRow8("Me-Realm", 2, "n"),
	}
	bob8.peerstate.onClose("Me-Realm", goodClose)
	check("close before validate audits as published (no mismatch)", #events8 == 0)
	bob8.session.state.epoch = bob8.session.epoch()
	bob8.peerstate.onValidate("Me-Realm", {
		hd8.id,
		bob8.session.epoch(),
		bob8.session.seq() + 1,
		"Bob-Realm",
		"N",
		"1",
		"2",
		"0",
		"Me-Realm",
		CHEST,
	})
	check("validate after close charges the Need winner", bob8.session.row("Bob-Realm").need == 2)
end

S.realPrint("test_audit ok")
