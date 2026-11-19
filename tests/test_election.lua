-- test_election.lua -- tier order, per-tier keys, exact ties, replay stability.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local session, election = ns.session, ns.election

local function seat(name, ep, ip)
	local row = session.row(name, true)
	row.ep, row.ip = ep, ip
end
local function vote(name, tier, roll, order)
	return { voter = name, tier = tier, roll = roll, order = order or 1 }
end

-- Empty draw: no winner.
check("empty draw has no winner", election.run("1:1", {}).winner == nil)

-- Tier order ignores ratios.
seat("Rich", 9000, 0)
seat("Poor", 100, 5000)
local result = election.run("1:1", { vote("Rich", "R", 99), vote("Poor", "N", 1), vote("Rich2", "G", 50) })
check("Need outranks everything", result.winner == "Poor" and result.tier == "N")
result = election.run("1:1", { vote("Rich", "R", 99), vote("Rich2", "G", 1) })
check("Greed outranks Roll", result.winner == "Rich2" and result.tier == "G")
check(
	"rank table holds three tiers",
	election.TIER_RANK.N == 3 and election.TIER_RANK.G == 2 and election.TIER_RANK.R == 1
)

-- Within Need: ratio first, then roll.
seat("High", 600, 0) -- 6.00
seat("Low", 500, 0) -- 5.00
result = election.run("1:1", { vote("Low", "N", 100), vote("High", "N", 1) })
check("Need ratio beats roll", result.winner == "High")
seat("EqualA", 500, 0)
seat("EqualB", 1000, 100)
result = election.run("1:1", { vote("EqualA", "N", 10), vote("EqualB", "N", 90) })
check("equal ratios fall to the roll", result.winner == "EqualB")

-- Greed and Roll are pure rolls: the ratio plays no part, ties go to the hash.
for _, tier in ipairs({ "G", "R" }) do
	result = election.run("1:1", { vote("High", tier, 10), vote("Low", tier, 90) })
	check(tier .. " roll beats ratio", result.winner == "Low")
	result = election.run("1:1", { vote("High", tier, 50), vote("Low", tier, 50) })
	check(tier .. " equal rolls tie and ignore ratio", result.tied == 2)
	local again = election.run("1:1", { vote("Low", tier, 50), vote("High", tier, 50) })
	check(tier .. " tie is replay-stable", again.winner == result.winner)
end

-- Unknown voters rank as the 500/0 default.
result = election.run("1:1", { vote("Stranger", "N", 10), vote("Low", "N", 10) })
check("unknown voter ties with default row", result.tied == 2)

-- Exact ties: hash over draw id plus tied names, identical on replay, differs across draw ids.
seat("Tie1", 500, 0)
seat("Tie2", 500, 0)
seat("Tie3", 500, 0)
local rows = { vote("Tie3", "N", 42), vote("Tie1", "N", 42), vote("Tie2", "N", 42) }
local first = election.run("7:3", rows)
check("three-way tie reports all tied", first.tied == 3)
for _ = 1, 5 do
	check("replay elects the same winner", election.run("7:3", rows).winner == first.winner)
end
local reversed = { rows[3], rows[2], rows[1] }
check("input order never changes the winner", election.run("7:3", reversed).winner == first.winner)
local winners = {}
for drawNumber = 1, 40 do
	winners[election.run("1:" .. drawNumber, rows).winner] = true
end
check("different draw ids spread across candidates", winners.Tie1 and winners.Tie2 and winners.Tie3)
check("hash is stable", election.hash("abc") == election.hash("abc") and election.hash("abc") ~= election.hash("abd"))

-- Ranked list is best first and carries every voter.
result = election.run("1:1", { vote("Low", "R", 5), vote("High", "N", 1), vote("Rich", "G", 1) })
check(
	"ranked order",
	result.ranked[1].voter == "High" and result.ranked[2].voter == "Rich" and result.ranked[3].voter == "Low"
)

-- Pass rows never win, even uncontested or unanimous.
result = election.run("1:2", { vote("A", "X", 10), vote("B", "X", 90) })
check("all-pass elects nobody", result.winner == nil and result.tier == nil)
result = election.run("1:3", { vote("A", "X", 99), vote("B", "R", 1) })
check("a lone roller beats unanimous passing", result.winner == "B" and result.tier == "R")
result = election.run("1:4", { vote("A", "X", 99), vote("B", "N", 1) })
check("pass does not disturb tier priority", result.winner == "B" and result.tier == "N")

print = S.realPrint
io.write("test_election ok\n")
