-- test_ilvl_triggers.lua -- live engine triggers: gear-change pushes, join
-- pushes, host login/takeover pulls, Sync/Verify windows, and leave resets.
-- PLAYER_AVG_ITEM_LEVEL_UPDATE must be registered by core.lua for pushes to fire.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.load("core.lua", "group.lua", "protocol.lua", "sync_tx.lua", "ilvl.lua")
local ilvl = ns.ilvl
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 0, nil } -- player hosts
S.avgIlvl = 400.0
S.addonVersion = "0.1.0"

local function sentKinds()
	local kinds = {}
	for _, message in ipairs(S.sent) do
		kinds[#kinds + 1] = message.text:match("^HDM1|([A-Z]+)|")
	end
	return kinds
end

-- Gear change pushes once; repeats stay silent.
S.fire("PLAYER_AVG_ITEM_LEVEL_UPDATE")
check("gear_change_pushes_immediately: gear change pushes", #S.sent == 1 and sentKinds()[1] == "ILVL")
S.fire("PLAYER_AVG_ITEM_LEVEL_UPDATE")
check("gear_change_pushes_immediately: repeat silent", #S.sent == 1)
S.avgIlvl = 401.25
S.fire("PLAYER_AVG_ITEM_LEVEL_UPDATE")
check("gear_change_pushes_immediately: new value pushes", #S.sent == 2 and S.sent[2].text == "HDM1|ILVL|401.25|0.1.0")

-- Warmup zero never pushes, even forced through the event.
S.avgIlvl = 0
S.fire("PLAYER_AVG_ITEM_LEVEL_UPDATE")
check("warmup silent", #S.sent == 2)
S.avgIlvl = 401.25

-- A fresh joiner (nothing sent yet) announces unasked; repeats stay silent.
ilvl.reset()
S.sent = {}
S.fire("GROUP_ROSTER_UPDATE")
check("joiner_announces_unasked: join pushes", #S.sent == 1 and sentKinds()[1] == "ILVL")
S.fire("GROUP_ROSTER_UPDATE")
S.fire("PLAYER_ENTERING_WORLD")
check("joiner_announces_unasked: roster repeats quiet when unchanged", #S.sent == 1)

-- Host login and takeover pull both kinds.
S.sent = {}
S.fire("PLAYER_LOGIN")
check(
	"takeover_pulls_all_presence: login pulls",
	#S.sent == 2 and sentKinds()[1] == "REQILVL" and sentKinds()[2] == "REQVER"
)
check(
	"silent_members_resolve_window: windows open for five seconds",
	ilvl.syncUntil == S.clock + 5 and ilvl.verifyUntil == S.clock + 5
)
S.sent = {}
S.advance(2)
S.fire("PARTY_LOOT_METHOD_CHANGED")
check("takeover_pulls_all_presence: takeover pulls", #S.sent == 2)

-- Non-host stays quiet on method change.
S.sent = {}
S.lootMethod = { 2, 1, nil } -- Alice-Realm hosts now
S.fire("PARTY_LOOT_METHOD_CHANGED")
check("non-host pulls nothing", #S.sent == 0)
S.fire("PLAYER_LOGIN")
check("non-host login quiet", #S.sent == 0)
S.lootMethod = { 2, 0, nil }

-- Version-only entries dispatch once; repeats stay quiet.
local ilvlChanged = 0
ns.on("ILVL_CHANGED", function()
	ilvlChanged = ilvlChanged + 1
end)
ilvl.onVer("Zed-Realm", { "0.4.0" })
check("ver dispatches on new entry", ilvlChanged == 1)
ilvl.onVer("Zed-Realm", { "0.4.0" })
check("same version quiet", ilvlChanged == 1)
ilvl.record("Bob-Realm", 400, "0.0.1")
check("verify_refreshes_badges: older version flags outdated", ilvl.isOutdated("Bob-Realm") == true)
local changedBeforeUpgrade = ilvlChanged
ilvl.onVer("Bob-Realm", { "0.4.0" })
check(
	"verify_refreshes_badges: VER upgrade dispatches and clears outdated",
	ilvlChanged == changedBeforeUpgrade + 1 and ilvl.isOutdated("Bob-Realm") == false
)
ilvl.reset()
check("reset dispatches", ilvlChanged == changedBeforeUpgrade + 2)
check("reset clears entries", next(ilvl.entries) == nil)

-- A full round trip records the member and clears pending silence.
S.sent = {}
ns.route(assert(ns.encode("ILVL", { "377.50", "0.1.0" })), "Bob-Realm")
check("member_report_accepted: ML records member ILVL", ilvl.entries["Bob-Realm"].cur == 377.5)
check("member_report_accepted: ML records member version", ilvl.entries["Bob-Realm"].version == "0.1.0")

-- A version-only report from a non-host member is likewise recorded by the ML client (player hosts).
ns.route(assert(ns.encode("VER", { "0.2.0" })), "Alice-Realm")
check(
	"member_report_accepted: ML records non-host VER report",
	ilvl.entries["Alice-Realm"] ~= nil and ilvl.entries["Alice-Realm"].version == "0.2.0"
)

-- A non-host member's pull requests are dropped by this host peer: nobody replies.
S.sent = {}
ns.route(assert(ns.encode("REQILVL", { "pull1" })), "Alice-Realm")
ns.route(assert(ns.encode("REQVER", { "pull2" })), "Alice-Realm")
check("non_host_pull_dropped: non-host REQILVL/REQVER get no reply", #S.sent == 0)
-- Positive control: the host's own pull request is honoured with a reply.
ns.route(assert(ns.encode("REQILVL", { "pull3" })), "Me-Realm")
check("non_host_pull_dropped: host REQILVL is honoured with a reply", #S.sent == 1 and sentKinds()[1] == "ILVL")
S.sent = {}

-- Leaving the group clears entries, windows, and dedupe state.
S.setGroup({})
S.fire("GROUP_ROSTER_UPDATE")
check(
	"leave clears peers and keeps live self",
	ilvl.entries["Bob-Realm"] == nil
		and ilvl.entries["Me-Realm"] ~= nil
		and ilvl.entries["Me-Realm"].cur == 401.25
		and ilvl.entries["Me-Realm"].max == 401.25
)
check("leave clears windows", ilvl.syncUntil == nil and ilvl.verifyUntil == nil)
S.fire("PLAYER_ENTERING_WORLD")
check("solo world quiet", #S.sent == 0)

-- Rejoin rebuilds from scratch.
S.setGroup({ "Alice", "Bob" })
S.fire("GROUP_ROSTER_UPDATE")
check("rejoin pushes", #S.sent == 1 and sentKinds()[1] == "ILVL")

S.realPrint("test_ilvl_triggers ok\n")
