-- test_election.lua -- tier order, lowest Need counter, replayable tie/Greed/Roll pick, replay.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local session, election = ns.session, ns.election

local function seat(name, need)
	local row = session.row(name, true)
	row.need = need
	row.ip = nil
end
local function vote(name, tier, need)
	return { voter = name, tier = tier, need = need }
end
local function fixed(value)
	return function(low, high)
		check("rng range valid", low == 1 and high >= 1)
		return value
	end
end

-- Removed ticket surface stays gone.
check("hash removed", election.hash == nil)
check("ticketsFor removed", election.ticketsFor == nil)

-- Empty draw: no winner.
-- check: empty_draw_locks_winnerless
local empty = election.run({}, fixed(1))
check(
	"empty_draw_locks_winnerless: empty draw has no winner and no tied pool",
	empty.winner == nil and empty.tier == nil and empty.tiedN == 0 and empty.u == 0
)

-- Tier order ignores counters: Need outranks Greed outranks Roll.
seat("Rich", 0)
seat("Poor", 5000)
local result = election.run({ vote("Rich", "R"), vote("Poor", "N"), vote("Rich2", "G") }, fixed(1))
-- check: tier_order_need_first
check("tier_order_need_first: Need outranks everything", result.winner == "Poor" and result.tier == "N")
result = election.run({ vote("Rich", "R"), vote("Rich2", "G") }, fixed(1))
check("Greed outranks Roll", result.winner == "Rich2" and result.tier == "G")
check(
	"rank table holds three tiers",
	election.TIER_RANK.N == 3 and election.TIER_RANK.G == 2 and election.TIER_RANK.R == 1
)

-- Lowest Need counter before the draw wins, whatever u the tie pool would give.
seat("Alice-Realm", 3)
seat("Bob-Realm", 0)
local rows = { vote("Bob-Realm", "N"), vote("Alice-Realm", "N") }
local lowest = election.run(rows, fixed(1))
-- check: lowest_need_counter_wins
check(
	"lowest_need_counter_wins: counter 0 beats counter 3",
	lowest.winner == "Bob-Realm" and lowest.tiedN == 1 and lowest.u == 1
)
-- Counters ride on the row when present (the close-record form), session untouched.
check(
	"row need beats session need",
	election.run({ vote("Alice-Realm", "N", 9), vote("Bob-Realm", "N", 2) }, fixed(1)).winner == "Bob-Realm"
)

-- Equal counters: u picks over tied voters in name order.
seat("Alice", 1)
seat("Bob", 1)
seat("Cara", 4)
local tiedRows = { vote("Cara", "N"), vote("Bob", "N"), vote("Alice", "N") }
local t1 = election.run(tiedRows, fixed(1))
-- check: equal_counters_replayable_tie_pick
check("equal_counters_replayable_tie_pick: u=1 picks first tied in name order", t1.winner == "Alice" and t1.tiedN == 2)
local t2 = election.run(tiedRows, fixed(2))
check("equal_counters_replayable_tie_pick: u=2 picks second tied in name order", t2.winner == "Bob")

-- Greed and Roll draw uniformly over claimants regardless of counters.
for _, tier in ipairs({ "G", "R" }) do
	seat("Poor", 9)
	seat("Rich", 0)
	local g1 = election.run({ vote("Poor", tier), vote("Rich", tier) }, fixed(1))
	local g2 = election.run({ vote("Poor", tier), vote("Rich", tier) }, fixed(2))
	-- check: greed_roll_uniform_random_pick
	check("greed_roll_uniform_random_pick: " .. tier .. " pool is every claimant", g1.tiedN == 2 and g1.tier == tier)
	check(
		"greed_roll_uniform_random_pick: " .. tier .. " u picks in name order ignoring counters",
		g1.winner == "Poor" and g2.winner == "Rich"
	)
end

-- Replay from the close record rows reproduces the winner for the published u.
-- check: winner_replayable_from_record
local replayWinner = election.replay(tiedRows, t2.u)
check("winner_replayable_from_record: replay derives the published winner", replayWinner == "Bob")

-- Property: for arbitrary rows and every u in range, run and replay agree, and a
-- voters.lua row form ({name, vote, need, flag}) elects identically to legacy rows.
local seed = 1234567
local function rnd(limit)
	seed = (seed * 1103515245 + 12345) % 2147483648
	return (seed % limit) + 1
end
local names = { "Ann-Realm", "Bob-Realm", "Cat-Realm", "Dan-Realm", "Eve-Realm", "Fin-Realm" }
for trial = 1, 300 do
	local propRows, voterRows = {}, {}
	for index, name in ipairs(names) do
		local tier = ({ "N", "G", "R", "X" })[rnd(4)]
		local need = rnd(4) - 1
		local leaver = rnd(5) == 1
		propRows[index] = { voter = name, tier = tier, need = need, flag = leaver and "leaver" or nil }
		voterRows[index] = {
			name = name,
			vote = tier:lower(),
			need = need,
			flag = leaver and "leaver" or nil,
		}
		if tier == "X" then
			voterRows[index].vote = "p"
		end
	end
	local captured, chosen
	local function capturingRng(low, high)
		captured = high
		return chosen
	end
	chosen = 1
	local first = election.run(propRows, capturingRng)
	if first.winner ~= nil then
		for u = 1, captured do
			chosen = u
			local played = election.run(propRows, capturingRng)
			check(
				"replay property trial " .. trial .. " u=" .. u,
				played.winner == election.replay(propRows, u) and election.replay(voterRows, u) == played.winner
			)
			check(
				"run/replay voters-form property trial " .. trial,
				election.run(voterRows, capturingRng).winner == played.winner
			)
		end
	else
		check("replay property trial " .. trial .. " empty pool replays nil", election.replay(propRows, 1) == nil)
	end
end

-- A leaver's vote is void even at the lowest counter.
local leaverResult = election.run({
	{ voter = "Able-Realm", tier = "N", need = 0, flag = "leaver" },
	vote("Baker-Realm", "N", 5),
}, fixed(1))
check("leaver cannot win even holding the lowest counter", leaverResult.winner == "Baker-Realm")

-- Unavailable (disconnected) rows still contest; only leavers are void.
check("unavailable row can win", election.run({
	{ voter = "Able-Realm", tier = "N", need = 0, flag = "unavailable" },
	vote("Baker-Realm", "N", 5),
}, fixed(1)).winner == "Able-Realm")

-- Unknown voter defaults to a 0 counter (sole claimant wins).
local unknownRes = election.run({ vote("Stranger", "N") }, fixed(1))
check("unknown voter treated as counter 0", unknownRes.tiedN == 1 and unknownRes.winner == "Stranger")

-- Item level (or any level field) rides along but never moves the outcome.
seat("Alice", 1)
seat("Bob", 1)
local withLevels = election.run({
	{ voter = "Bob", tier = "N", level = 999 },
	{ voter = "Alice", tier = "N", ilvl = 1 },
}, fixed(2))
-- check: level_change_moves_no_outcome
check(
	"level_change_moves_no_outcome: levels on rows change no winner",
	withLevels.winner == "Bob" and election.run(tiedRows, fixed(2)).winner == "Bob"
)

-- Uses ns.draw.random when rng argument is omitted.
ns.draw.random = fixed(2)
check("falls back to ns.draw.random", election.run(tiedRows).winner == "Bob")

-- Pass rows never win, even uncontested or unanimous.
result = election.run({ vote("A", "X"), vote("B", "X") }, fixed(1))
check("all-pass elects nobody", result.winner == nil and result.tier == nil and result.tiedN == 0)
result = election.run({ vote("A", "X"), vote("B", "R") }, fixed(1))
check("lone roller beats unanimous passing", result.winner == "B" and result.tier == "R" and result.tiedN == 1)
result = election.run({ vote("A", "X"), vote("B", "N") }, fixed(1))
check("pass does not disturb tier priority", result.winner == "B" and result.tier == "N")

-- Early lock waits for the settle window: the host tick must not lock before 3s
-- even when every respondent has declared.
do
	local ns2 = S.fullLoad()
	S.setGroup({ "Alice" })
	S.lootMethod = { 2, 0, nil }
	ns2.session.row("Alice-Realm", true)
	local d = ns2.draw.open({
		id = "99:1",
		epoch = ns2.session.epoch(),
		link = "[Sword]",
		itemId = 1,
		filter = ns2.filter.empty(),
		host = true,
		duration = 60,
	})
	d.openedAt = ns2.now()
	ns2.draw.respondents["Alice-Realm"] = true
	ns2.draw.addRow({ voter = "Alice-Realm", tier = "N", need = 0, order = 1 })
	for _, row in ipairs(d.roster) do -- every frozen roster member has declared
		ns2.voters.setVote(d.roster, row.name, "Need")
	end
	local locks = 0
	local realLock = ns2.drawhost.lock
	ns2.drawhost.lock = function()
		locks = locks + 1
		return true
	end
	ns2.draw.tick(0.5)
	check("early lock does not fire before the settle window", locks == 0 and ns2.draw.current ~= nil)
	S.clock = S.clock + 3
	ns2.draw.tick(0.5)
	-- check: early_lock_waits_settle_window
	check("early_lock_waits_settle_window: unanimous draw locks at 3s", locks == 1)
	ns2.drawhost.lock = realLock
	ns2.draw.clear()
end

print = S.realPrint
io.write("test_election ok\n")
