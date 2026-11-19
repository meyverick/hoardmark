-- test_election.lua -- tier order, weighted Need ticket draw, uniform Greed/Roll, replay.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local session, election = ns.session, ns.election

local function seat(name, ip)
	local row = session.row(name, true)
	row.ip = ip
end
local function vote(name, tier)
	return { voter = name, tier = tier }
end
local function fixed(value)
	return function(low, high)
		check("rng range valid", low == 1 and high >= 1)
		return value
	end
end

-- Removed hash tiebreak stays gone.
check("hash removed", election.hash == nil)

-- Empty draw: no winner.
local empty = election.run({}, fixed(1))
check("empty draw has no winner", empty.winner == nil and empty.tier == nil and empty.S == 0 and empty.u == 0)

-- Tier order ignores IP.
seat("Rich", 0)
seat("Poor", 5000)
local result = election.run({ vote("Rich", "R"), vote("Poor", "N"), vote("Rich2", "G") }, fixed(1))
check("Need outranks everything", result.winner == "Poor" and result.tier == "N" and result.S == 1 and result.u == 1)
result = election.run({ vote("Rich", "R"), vote("Rich2", "G") }, fixed(1))
check("Greed outranks Roll", result.winner == "Rich2" and result.tier == "G")
check(
	"rank table holds three tiers",
	election.TIER_RANK.N == 3 and election.TIER_RANK.G == 2 and election.TIER_RANK.R == 1
)

-- Need ticket intervals: Alice (0 IP -> 100 tickets) and Bob (100 IP -> 33 tickets); u = 101 elects Bob.
seat("Alice-Realm", 0)
seat("Bob-Realm", 100)
local rows = { vote("Bob-Realm", "N"), vote("Alice-Realm", "N") }
local r1 = election.run(rows, fixed(1))
check("u=1 elects Alice (1..100)", r1.winner == "Alice-Realm" and r1.S == 133 and r1.u == 1)
local r100 = election.run(rows, fixed(100))
check("u=100 still elects Alice", r100.winner == "Alice-Realm")
local r101 = election.run(rows, fixed(101))
check("u=101 elects Bob (101..133)", r101.winner == "Bob-Realm" and r101.S == 133 and r101.u == 101)
local r133 = election.run(rows, fixed(133))
check("u=133 elects Bob at top boundary", r133.winner == "Bob-Realm")
check(
	"tickets table records per-claimant weights",
	r101.tickets["Alice-Realm"] == 100 and r101.tickets["Bob-Realm"] == 33
)

-- Input order never changes intervals or winner for a given u.
local reversed = { vote("Alice-Realm", "N"), vote("Bob-Realm", "N") }
check("input order invariant", election.run(reversed, fixed(101)).winner == r101.winner)

-- Whitepaper 4-claimant example: Alice(0)=100, Bob(50)=50, Cara(0)=100, Dan(100)=33; S=283, u=142 -> Bob.
seat("Alice", 0)
seat("Bob", 50)
seat("Cara", 0)
seat("Dan", 100)
local wp = election.run({ vote("Dan", "N"), vote("Cara", "N"), vote("Bob", "N"), vote("Alice", "N") }, fixed(142))
check("whitepaper 4-claimant example elects Bob at u=142", wp.winner == "Bob" and wp.S == 283 and wp.u == 142)

-- Replay from the close record yields the exact same winner.
local replayWinner, replayS = election.replay(wp.claimants, wp.u)
check("replay matches winner and S", replayWinner == wp.winner and replayS == wp.S)
local replayAll = 0
for ticket = 1, wp.S do
	local w = election.replay(wp.claimants, ticket)
	check("every ticket in [1, S] maps to a winner", w ~= nil)
	replayAll = replayAll + 1
end
check("partition covers [1, S] completely", replayAll == wp.S)

-- Greed and Roll draw uniformly (1 ticket each regardless of IP).
for _, tier in ipairs({ "G", "R" }) do
	local g1 = election.run({ vote("Poor", tier), vote("Rich", tier) }, fixed(1))
	local g2 = election.run({ vote("Poor", tier), vote("Rich", tier) }, fixed(2))
	check(tier .. " S equals claimant count", g1.S == 2 and g1.tickets.Poor == 1 and g1.tickets.Rich == 1)
	check(tier .. " u=1 picks Poor (byte order) and u=2 picks Rich", g1.winner == "Poor" and g2.winner == "Rich")
end

-- Unknown voter defaults to 0 IP (100 Need tickets).
local unknownRes = election.run({ vote("Stranger", "N") }, fixed(100))
check("unknown voter gets 100 tickets", unknownRes.S == 100 and unknownRes.winner == "Stranger")

-- Uses ns.draw.random when rng argument is omitted.
ns.draw.random = fixed(101)
check("falls back to ns.draw.random", election.run(rows).winner == "Bob-Realm")

-- Pass rows never win, even uncontested or unanimous.
result = election.run({ vote("A", "X"), vote("B", "X") }, fixed(1))
check("all-pass elects nobody", result.winner == nil and result.tier == nil and result.S == 0)
result = election.run({ vote("A", "X"), vote("B", "R") }, fixed(1))
check("lone roller beats unanimous passing", result.winner == "B" and result.tier == "R" and result.S == 1)
result = election.run({ vote("A", "X"), vote("B", "N") }, fixed(1))
check("pass does not disturb tier priority", result.winner == "B" and result.tier == "N")

print = S.realPrint
io.write("test_election ok\n")
