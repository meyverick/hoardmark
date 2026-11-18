-- test_eligibility.lua -- tier gating, professions, host class validation, announcer chat lines.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local elig = ns.eligibility

-- Untagged enables all Specs; Need and Roll always on; Profession needs a tag.
local tiers, reasons = elig.tiers({ specs = {}, professions = {} }, "MAGE", {})
check("untagged enables Specs for every class", tiers.S and tiers.N and tiers.R and not tiers.P)
check("profession reason without tags", reasons.P:find("no profession tag", 1, true) ~= nil)
tiers = elig.tiers(nil, nil, nil)
check("nil tags behave as untagged", tiers.S and tiers.N and tiers.R)

-- Class tags gate Specs; the reason names the classes.
tiers, reasons = elig.tiers({ specs = { "Warrior:Arms", "Warrior:Fury" } }, "MAGE", {})
check("excluded class loses Specs", tiers.S == false and reasons.S:find("Warrior:Arms", 1, true) ~= nil)
tiers = elig.tiers({ specs = { "Warrior:Arms" } }, "WARRIOR", {})
check("tagged class keeps Specs", tiers.S == true)
tiers = elig.tiers({ specs = { "Death Knight:Blood" } }, "DEATHKNIGHT", {})
check("class names normalise spaces", tiers.S == true)
tiers = elig.tiers({ specs = { "Warrior:Arms" } }, nil, {})
check("unknown class fails closed", tiers.S == false)

-- Profession tier: held primary profession required.
tiers, reasons = elig.tiers({ professions = { "Mining" } }, "MAGE", { Skinning = true })
check("missing profession disables the tier", tiers.P == false and reasons.P:find("Mining", 1, true) ~= nil)
tiers = elig.tiers({ professions = { "Mining" } }, "MAGE", { Mining = true })
check("held profession enables the tier", tiers.P == true)
tiers = elig.tiers({ professions = { "Mining" } }, "MAGE", nil)
check("host trusts self-attested profession tags", tiers.P == true)

-- Self-attested scan: primary names only, secondary skills and headers never match.
S.professions = { "Mining", "Cooking" }
local held = elig.heldProfessions()
check("primary profession held", held.Mining == true)
check("secondary skill never matches", held.Cooking == nil)
S.professions = { "Professions", "Blacksmithing" } -- a collapsed header name in slot one
held = elig.heldProfessions()
check("skill headers never match", held.Professions == nil and held.Blacksmithing == true)
S.professions = {}
check("no professions", next(elig.heldProfessions()) == nil)
local original = GetProfessions
GetProfessions = nil
check("missing API yields an empty set", next(elig.heldProfessions()) == nil)
check("missing API yields no profession icon", elig.professionIcon({ professions = { "Mining" } }) == nil)
GetProfessions = original

-- Profession icon: the held profession the item's tags name, nothing otherwise.
S.professions = { "Mining", "Skinning" }
S.professionIcons = { Mining = 136248, Skinning = 134366 }
check("matching held profession gives its icon", elig.professionIcon({ professions = { "Mining" } }) == 136248)
check("second slot matches too", elig.professionIcon({ professions = { "Alchemy", "Skinning" } }) == 134366)
check("untagged item has no profession icon", elig.professionIcon({ professions = {} }) == nil)
check("nil tags have no profession icon", elig.professionIcon(nil) == nil)
check("held but untagged profession has no icon", elig.professionIcon({ professions = { "Tailoring" } }) == nil)
S.professions, S.professionIcons = {}, nil

-- Host validation uses the roster's class, fails closed when sealed.
S.setGroup({ "Warrior", "Mage" }, {})
S.classes = { party1 = "WARRIOR", party2 = "MAGE" }
local tags = { specs = { "Warrior:Arms" }, professions = { "Mining" } }
check("host allows tagged class Specs", elig.hostAllows(tags, "Warrior-Realm", "S"))
check("host drops other class Specs", not elig.hostAllows(tags, "Mage-Realm", "S"))
check(
	"host always allows Need and Roll",
	elig.hostAllows(tags, "Mage-Realm", "N") and elig.hostAllows(tags, "Mage-Realm", "R")
)
check("host allows profession with a tag", elig.hostAllows(tags, "Mage-Realm", "P"))
check("untagged draw drops Profession", not elig.hostAllows({ specs = {}, professions = {} }, "Mage-Realm", "P"))
check("untagged draw allows Specs without a class read", elig.hostAllows({}, "Nobody-Realm", "S"))
check("unknown voter class fails closed on tagged Specs", not elig.hostAllows(tags, "Nobody-Realm", "S"))
local sealed = S.sealed()
UnitClass = function()
	return sealed, sealed
end
check("sealed class read fails closed", not elig.hostAllows(tags, "Warrior-Realm", "S"))

-- Announcer: byte ceiling, atomic links, doubled pipes, paced bursts.
local announcer = ns.announcer
local link = "|cff0070dd|Hitem:19019::::::::60:::::|h[Thunderfury, Blessed Blade of the Windseeker]|h|r"
local function balanced(line)
	local function count(pattern)
		local _, n = line:gsub(pattern, "")
		return n
	end
	local stripped = line:gsub("||", "")
	local function c(pattern)
		local _, n = stripped:gsub(pattern, "")
		return n
	end
	return c("|H") == c("|h") / 2 and c("|c") == c("|r")
end
local lines = announcer.lines("Winner " .. link .. " goes to Meyverick with Need for 140 IP")
check("short announcement is one line", #lines == 1 and lines[1]:sub(1, 12) == "[Hoardmark] ")
check("short line balanced", balanced(lines[1]))
local words = {}
for index = 1, 40 do
	words[index] = link .. " note" .. index
end
lines = announcer.lines(table.concat(words, " "))
check("long text splits into several lines", #lines > 3)
for _, line in ipairs(lines) do
	check("line within 255 bytes", #line <= 255)
	check("line keeps links atomic", balanced(line))
end
check(
	"no link is cut across lines",
	(function()
		local total = 0
		for _, line in ipairs(lines) do
			local _, n = line:gsub("|Hitem:", "")
			total = total + n
		end
		return total == 40
	end)()
)
check("pipes double", announcer.escape("a|b|cff") == "a||b||cff")
lines = announcer.lines("Reason: " .. announcer.escape("raw | pipe |cffzzz"))
check("escaped pipes survive as doubles and stay one atom", lines[1]:find("raw || pipe ||cffzzz", 1, true) ~= nil)
local hostile = announcer.lines(string.rep("|", 300))
for _, line in ipairs(hostile) do
	check("pipe wall within ceiling", #line <= 255)
end

-- Paced burst: 30 lines flush without exceeding the rate; first burst immediate.
announcer.reset()
S.setGroup({ "Alice" })
S.announced = {}
for index = 1, 30 do
	announcer.say("line " .. index)
end
check("burst sends immediately up to the bucket", #S.announced == announcer.BURST)
local perSecond = {}
for _ = 1, 40 do
	local before = #S.announced
	S.advance(0.25)
	perSecond[#perSecond + 1] = #S.announced - before
end
check("all 30 lines flushed", #S.announced == 30 and announcer.pending() == 0)
local maxPerTick = 0
for _, n in ipairs(perSecond) do
	maxPerTick = math.max(maxPerTick, n)
end
check("refill rate never exceeds the pacer", maxPerTick <= 1)
check("order preserved", S.announced[1].text:find("line 1", 1, true) and S.announced[30].text:find("line 30", 1, true))
check("group channel", S.announced[1].channel == "PARTY")

print = S.realPrint
io.write("test_eligibility ok\n")
