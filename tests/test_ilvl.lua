-- test_ilvl.lua -- version presence (ilvl.lua) plus library-sourced current
-- item levels (facts.lua): one current level, no session maximum, no Hoardmark
-- item-level traffic, invalid reports dropped (task 3.1).
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.load("core.lua", "group.lua", "protocol.lua", "sync_tx.lua", "facts.lua", "ilvl.lua")
local ilvl = ns.ilvl
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 0, nil } -- player hosts

-- Strict semver parse matrix.
check("plain parses", ilvl.parseVersion("0.1.0")[2] == 1)
check("multi-digit parses", ilvl.parseVersion("10.20.30")[3] == 30)
for _, bad in ipairs({ nil, "", "0.1", "0.1.0.0", "v0.1.0", "0.1.0-beta", "a.b.c", " 0.1.0", "0.1.0 " }) do
	check("rejects " .. tostring(bad), ilvl.parseVersion(bad) == nil)
end

-- Tuple compare.
check("equal", ilvl.compareVersions({ 0, 1, 0 }, { 0, 1, 0 }) == 0)
check("minor wins", ilvl.compareVersions({ 0, 1, 0 }, { 0, 2, 0 }) < 0)
check("major beats minor", ilvl.compareVersions({ 1, 0, 0 }, { 0, 99, 99 }) > 0)
check("patch decides", ilvl.compareVersions({ 0, 1, 1 }, { 0, 1, 2 }) < 0)

-- Version entries: recorded from VER reports, group max over parsed versions only.
S.addonVersion = "0.1.0"
ilvl.onVer("Alice-Realm", { "0.2.0" })
-- check: member_version_report_recorded
check(
	"member_version_report_recorded: VER report records the member version",
	ilvl.entries["Alice-Realm"].version == "0.2.0"
)
check("max is own when newer member heard", ilvl.groupMax()[2] == 2)
ilvl.onVer("Bob-Realm", { "garbage!!" })
check("garbage never moves max", ilvl.groupMax()[2] == 2)
check("outdated member", ilvl.isOutdated("Bob-Realm") == false) -- unparseable is never outdated
ilvl.onVer("Bob-Realm", { "0.1.0" })
check("outdated member", ilvl.isOutdated("Bob-Realm") == true)
check("current member clean", ilvl.isOutdated("Alice-Realm") == false)
check("absent never outdated", ilvl.isOutdated("Ghost-Realm") == false)

-- Own version: driven by the stub, "" when unreadable.
S.addonVersion = "1.2.3"
check("version reads", ilvl.ownVersion() == "1.2.3")
S.addonVersion = false
check("non-string blank", ilvl.ownVersion() == "")
local savedAddons = _G.C_AddOns
_G.C_AddOns = nil
check("missing api blank", ilvl.ownVersion() == "")
_G.C_AddOns = savedAddons
S.addonVersion = "0.2.0"

-- DISPATCH: version changes still notify the views.
local ilvlChanges = 0
ns.on("ILVL_CHANGED", function()
	ilvlChanges = ilvlChanges + 1
end)
ilvl.onVer("Bob-Realm", { "0.2.0" })
check("version change dispatches ILVL_CHANGED", ilvlChanges >= 1 and ilvl.isOutdated("Bob-Realm") == false)

-- VER sends only with a group channel; REQVER pull is host-gated.
S.setGroup({})
check("solo sendVer stays silent", ilvl.sendVer() == false and #S.sent == 0)
S.setGroup({ "Alice", "Bob" })
check("ver sends grouped", ilvl.sendVer() == true and S.sent[#S.sent].text == "HDM2|VER|0.2.0")
local sentBeforePull = #S.sent
check("host verify", ilvl.requestVerify() == true and ilvl.verifyUntil == nil)
check("host verify sent REQVER", S.sent[#S.sent].text:find("^HDM2|REQVER|", 1) ~= nil and #S.sent == sentBeforePull + 1)
S.lootMethod = { 2, 1, nil } -- Alice-Realm hosts now, player does not
-- check: non_host_version_pull_dropped
check("non_host_version_pull_dropped: non-host verify refused", ilvl.requestVerify() == false)
S.lootMethod = { 2, 0, nil }

-- reset clears version entries and windows.
ilvl.reset()
check("reset clears entries", next(ilvl.entries) == nil)

-- Library item levels through the read layer.
ns.facts.ensureWatch()
check("group watch held while grouped", ns.facts.watchActive() == true and S.liveFactWatches == 1)
local function seedIlvl(player, value)
	S.setFact(player, "ilvl", value)
	S.facts[player .. "-Realm"] = S.facts[player]
end
seedIlvl("Bob", 412.35)
-- check: current_level_updates_both_ways
check(
	"current_level_updates_both_ways: held current level reads from the library",
	ns.facts.snapshot("Bob-Realm").ilvl == 412.35
)
seedIlvl("Bob", 409.0)
check("current_level_updates_both_ways: level follows the member down", ns.facts.snapshot("Bob-Realm").ilvl == 409.0)
-- check: no_session_maximum_anywhere
ilvl.onVer("Bob-Realm", { "0.2.0" })
check(
	"no_session_maximum_anywhere: no max stored in version entries or snapshots",
	ilvl.entries["Bob-Realm"].cur == nil
		and ilvl.entries["Bob-Realm"].max == nil
		and ns.facts.snapshot("Bob-Realm").ilvl == 409.0
)
-- Out-of-range reports are dropped, held value unchanged.
local heldBefore = ns.facts.snapshot("Bob-Realm").ilvl
for _, bad in ipairs({ 0, -5, 100000, 1e12 }) do
	seedIlvl("Bob", bad)
end
seedIlvl("Bob", "not a number")
-- check: out_of_range_level_dropped
check(
	"out_of_range_level_dropped: invalid reports leave the held level unchanged",
	ns.facts.snapshot("Bob-Realm").ilvl == heldBefore
)
-- A gear change updates silently: no Hoardmark ILVL traffic exists to send.
local sentBeforeGear = #S.sent
seedIlvl("Bob", 418.5)
-- check: gear_change_without_hoardmark_traffic
check(
	"gear_change_without_hoardmark_traffic: held level updates with zero Hoardmark sends",
	ns.facts.snapshot("Bob-Realm").ilvl == 418.5 and #S.sent == sentBeforeGear
)
-- A new host needs no pull: levels arrive from the watch alone.
check("REQILVL kind is gone", ns.encode("REQILVL", { "n" }) == nil and ns.encode("ILVL", { "1.0", "0.2.0" }) == nil)
seedIlvl("Alice", 377.5)
-- check: new_host_levels_without_pull
check(
	"new_host_levels_without_pull: member level fills from the watch with no pull round trip",
	ns.facts.snapshot("Alice-Realm").ilvl == 377.5 and #S.sent == sentBeforeGear
)

-- Solo: own level reads locally, silently, with no missing-addon conceit.
S.setGroup({})
S.fire("GROUP_ROSTER_UPDATE")
seedIlvl("Me", 401.25)
local sentSolo = #S.sent
-- check: solo_records_own_level_silently
check(
	"solo_records_own_level_silently: own live level reads locally with no wire traffic",
	ns.facts.snapshot("Me-Realm").ilvl == 401.25 and #S.sent == sentSolo
)
check("solo watch released", ns.facts.watchActive() == false and S.liveFactWatches == 0)

-- Disband clears peer levels and version entries; only own fresh level remains.
S.setGroup({ "Alice", "Bob" })
S.fire("GROUP_ROSTER_UPDATE")
seedIlvl("Bob", 420.0)
ilvl.onVer("Bob-Realm", { "0.2.0" })
check(
	"setup: peer level and version held",
	ns.facts.snapshot("Bob-Realm").ilvl == 420.0 and ilvl.entries["Bob-Realm"] ~= nil
)
S.setGroup({})
S.fire("GROUP_ROSTER_UPDATE")
-- check: disband_clears_peer_levels
check(
	"disband_clears_peer_levels: peer levels and version entries cleared, watch cancelled",
	ns.facts.snapshot("Bob-Realm").ilvl == nil and next(ilvl.entries) == nil and ns.facts.watchActive() == false
)
check("disband: own level still reads locally", ns.facts.snapshot("Me-Realm").ilvl == 401.25)

-- Exactly one WatchGroup while grouped: many peer reads and roster events
-- with no lane change must not re-subscribe (count registrations, not handles).
do
	S.setGroup({ "Alice", "Bob" })
	S.lootMethod = { 2, 0, nil }
	local lcf = _G.LibCharacterFacts
	local origWatchGroup = lcf.WatchGroup
	local registrations = 0
	lcf.WatchGroup = function(...)
		registrations = registrations + 1
		return origWatchGroup(...)
	end
	for _ = 1, 5 do
		ns.facts.snapshot("Bob-Realm")
	end
	S.fire("GROUP_ROSTER_UPDATE")
	S.fire("GROUP_ROSTER_UPDATE")
	ns.facts.ensureWatch()
	ns.facts.ensureWatch()
	check(
		"exactly_one_watch_group: many reads and roster events register exactly once",
		registrations == 1 and S.liveFactWatches == 1 and ns.facts.watchActive() == true
	)
	lcf.WatchGroup = origWatchGroup
	ns.facts.releaseWatch()
	check("exactly_one_watch_group: release cancels the single watch", S.liveFactWatches == 0)
end

S.realPrint("test_ilvl ok\n")
