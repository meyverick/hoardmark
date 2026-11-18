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
local result =
	election.run("1:1", { vote("Rich", "R", 99), vote("Poor", "N", 1), vote("Rich2", "S", 50), vote("Rich3", "P", 50) })
check("Need outranks everything", result.winner == "Poor" and result.tier == "N")
result = election.run("1:1", { vote("Rich", "R", 99), vote("Rich2", "S", 1), vote("Rich3", "P", 99) })
check("Specs outranks Profession and Roll", result.winner == "Rich2")
result = election.run("1:1", { vote("Rich", "R", 99), vote("Rich3", "P", 1) })
check("Profession outranks Roll", result.winner == "Rich3")

-- Within Need/Specs/Profession: ratio first, then roll.
seat("High", 600, 0) -- 6.00
seat("Low", 500, 0) -- 5.00
for _, tier in ipairs({ "N", "S", "P" }) do
	result = election.run("1:1", { vote("Low", tier, 100), vote("High", tier, 1) })
	check(tier .. " ratio beats roll", result.winner == "High")
end
seat("EqualA", 500, 0)
seat("EqualB", 1000, 100)
result = election.run("1:1", { vote("EqualA", "N", 10), vote("EqualB", "N", 90) })
check("equal ratios fall to the roll", result.winner == "EqualB")

-- Roll tier: roll first, then ratio.
result = election.run("1:1", { vote("High", "R", 10), vote("Low", "R", 90) })
check("Roll tier roll beats ratio", result.winner == "Low")
result = election.run("1:1", { vote("High", "R", 50), vote("Low", "R", 50) })
check("Roll tier equal rolls fall to ratio", result.winner == "High")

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
result = election.run("1:1", { vote("Low", "R", 5), vote("High", "N", 1), vote("Rich", "S", 1) })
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
