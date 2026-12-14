-- test_ilvl.lua -- session-ephemeral ilvl map: strict semver parse/compare,
-- max watermark monotonicity, report validation, sends, and host-gated pulls.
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

-- Record: max watermark never drops; garbage dropped.
check("max_watermark_never_drops: record ok", ilvl.record("Bob-Realm", 412.35, "0.1.0") == true)
check("max_watermark_never_drops: cur stored", ilvl.entries["Bob-Realm"].cur == 412.35)
ilvl.record("Bob-Realm", 409.0, "0.1.0")
check("max_watermark_never_drops: cur drops", ilvl.entries["Bob-Realm"].cur == 409.0)
check("max_watermark_never_drops: max sticks", ilvl.entries["Bob-Realm"].max == 412.35)
for _, bad in ipairs({ 0, -5, 100000, 1e12 }) do
	check("drops level " .. tostring(bad), ilvl.record("Bob-Realm", bad, "0.1.0") == false)
end
check("drops non-number", ilvl.record("Bob-Realm", "412", "0.1.0") == false)
check("drops bad name", ilvl.record("", 412.35, "0.1.0") == false)
check("garbage intact", ilvl.entries["Bob-Realm"].cur == 409.0)

-- Group max follows parsed versions only; unknowns never move it.
S.addonVersion = "0.1.0"
check("max is own", ilvl.groupMax()[2] == 1)
ilvl.record("Alice-Realm", 500.0, "0.2.0")
check("newer member moves max", ilvl.groupMax()[2] == 2)
ilvl.record("Zed-Realm", 1.0, "garbage!!")
check("garbage never moves max", ilvl.groupMax()[2] == 2)
check("outdated self", ilvl.isOutdated("Me-Realm") == false) -- own version counted, not entries
check("outdated member", ilvl.isOutdated("Bob-Realm") == true)
check("current member clean", ilvl.isOutdated("Alice-Realm") == false)
check("unknown never outdated", ilvl.isOutdated("Zed-Realm") == false)
check("absent never outdated", ilvl.isOutdated("Ghost-Realm") == false)
S.addonVersion = "0.0.1"
check("older self flags", ilvl.isOutdated("Bob-Realm") == true)

-- Own level: warmup zero and absurd values read as nil.
S.avgIlvl = 0
check("warmup nil", ilvl.ownLevel() == nil)
S.avgIlvl = 412.356
check("level reads", ilvl.ownLevel() == 412.356)
S.avgIlvl = 1e12
check("absurd nil", ilvl.ownLevel() == nil)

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
S.avgIlvl = 418.1

-- Sends: solo stays silent; grouped sends once per change; force resends.
S.setGroup({})
check("solo_records_own_level_silently: solo send stays silent", ilvl.sendIlvl(false) == false and #S.sent == 0)
check(
	"solo_records_own_level_silently: self recorded cur and max",
	ilvl.entries["Me-Realm"] ~= nil and ilvl.entries["Me-Realm"].cur == 418.1 and ilvl.entries["Me-Realm"].max == 418.1
)
check(
	"solo_records_own_level_silently: recordOwn alone sends nothing",
	ilvl.recordOwn() == true and #S.sent == 0 and ilvl.entries["Me-Realm"].cur == 418.1
)
S.setGroup({ "Alice", "Bob" })
check("join sends", ilvl.sendIlvl(false) == true)
check("one message queued", #S.sent == 1)
check("payload shape", S.sent[1].text == "HDM1|ILVL|418.10|0.2.0")
check("self recorded", ilvl.entries["Me-Realm"].cur == 418.1)
check("unchanged silent", ilvl.sendIlvl(false) == false and #S.sent == 1)
check("forced resends", ilvl.sendIlvl(true) == true and #S.sent == 2)
S.avgIlvl = 0
check("warmup never sends", ilvl.sendIlvl(true) == false)
S.avgIlvl = 418.1
check("ver sends", ilvl.sendVer() == true and S.sent[#S.sent].text == "HDM1|VER|0.2.0")

-- Pulls: host-only, windowed; duplicate nonces answered once.
check("host sync", ilvl.requestSync() == true and ilvl.syncUntil == S.clock + 5)
check("host verify", ilvl.requestVerify() == true and ilvl.verifyUntil == S.clock + 5)
S.lootMethod = { 2, 1, nil } -- Alice-Realm hosts now
S.setGroup({ "Alice", "Bob" })
check("non-host sync refused", ilvl.requestSync() == false)
check("non-host verify refused", ilvl.requestVerify() == false)
local before = #S.sent
ns.route(assert(ns.encode("REQILVL", { "dup1" })), "Alice-Realm")
ns.route(assert(ns.encode("REQILVL", { "dup1" })), "Alice-Realm")
check("duplicate pull answered once", #S.sent == before + 1)
ns.route(assert(ns.encode("REQVER", { "dup2" })), "Bob-Realm")
check("non-host pull dropped", #S.sent == before + 1)
S.lootMethod = { 2, 0, nil }

-- Member reports land through the router.
ns.route(assert(ns.encode("ILVL", { "377.50", "0.1.9" })), "Bob-Realm")
check("routed cur", ilvl.entries["Bob-Realm"].cur == 377.5)
check("routed max keeps best", ilvl.entries["Bob-Realm"].max == 412.35)
ns.route(assert(ns.encode("VER", { "0.3.0" })), "Zed-Realm")
check("ver keeps level data", ilvl.entries["Zed-Realm"].cur == 1.0 and ilvl.entries["Zed-Realm"].version == "0.3.0")

-- Leaving the group clears peers and resets the watermark, keeping live self.
ilvl.record("Me-Realm", 500, "0.2.0")
check("disband_clears_peers_and_resets_watermark: self watermark raised", ilvl.entries["Me-Realm"].max == 500)
local sentBeforeLeave = #S.sent
S.setGroup({})
S.fire("GROUP_ROSTER_UPDATE")
check(
	"disband_clears_peers_and_resets_watermark: peer entries cleared",
	ilvl.entries["Bob-Realm"] == nil and ilvl.entries["Alice-Realm"] == nil and ilvl.entries["Zed-Realm"] == nil
)
check(
	"disband_clears_peers_and_resets_watermark: only live self remains",
	ilvl.entries["Me-Realm"] ~= nil and next(ilvl.entries, "Me-Realm") == nil
)
check(
	"disband_clears_peers_and_resets_watermark: watermark resets to fresh live level",
	ilvl.entries["Me-Realm"].cur == 418.1 and ilvl.entries["Me-Realm"].max == 418.1
)
check(
	"disband_clears_peers_and_resets_watermark: send state cleared",
	ilvl.lastSent == nil and ilvl.syncUntil == nil and ilvl.verifyUntil == nil
)
check("disband_clears_peers_and_resets_watermark: solo disband sends nothing", #S.sent == sentBeforeLeave)

S.realPrint("test_ilvl ok\n")
