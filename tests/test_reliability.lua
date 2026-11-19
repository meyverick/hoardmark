-- test_reliability.lua -- hoardmark-comms-reliability regressions: held declares,
-- assembly bounds, gap resync, roster-bound recovery. No new wire kinds.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local SWORD = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"

-- 1. Early DECLARE (before respondent presence is recorded) waits for HELLO, then lands; no silent loss, no double count.
local world = W.new({ "Me", "Bob" }, "Me")
world.classes = { Me = "WARRIOR", Bob = "WARRIOR" }
local hostNs = world.as("Me")
local staged = assert(hostNs.lootintake.stage(SWORD, { specs = {}, professions = {} }, ""))
assert(hostNs.queue.add(staged))
assert(hostNs.drawhost.startQueue())
world.flush()
local peerNs = world.as("Bob")
peerNs.draw.current.pendingTier = "N"
hostNs = world.as("Me")
hostNs.draw.respondents["Bob-Realm"] = nil
hostNs.drawhost.accept(
	"Bob-Realm",
	"N",
	hostNs.draw.current.id,
	{ classToken = "WARRIOR", professions = {}, ownedLevel = 0 }
)
world.flush()
local held = 0
for _ in pairs(hostNs.draw.current.tally) do
	held = held + 1
end
check("early declare held, not dropped or applied", held == 0 and peerNs.draw.current.pendingTier == "N")
world.fire("Bob", "GROUP_ROSTER_UPDATE")
world.advance(1.5)
world.flush()
local landed = 0
for _ in pairs(hostNs.draw.current.tally) do
	landed = landed + 1
end
check("held declare lands after HELLO", landed == 1 and peerNs.draw.current.myTier == "N")
peerNs = world.as("Bob")
check("no duplicate on redeclare", peerNs.peerstate.declare("N") == false)

-- 2. Missing row at lock clears the vote with a visible DECLINE.
local declined = 0
peerNs.on("DRAW_DECLINE", function()
	declined = declined + 1
end)
local d = hostNs.draw.current
local closeFields = { d.id, d.winner or "", d.winnerTier or "", "0", "0", "0", "0", "0" }
for _, text in ipairs(assert(hostNs.chunk("CLOSE", "c9", closeFields))) do
	peerNs.onAddonMessage("Hoardmark", text, "PARTY", "Me-Realm")
end
check("unconfirmed vote cleared at lock", peerNs.draw.current.myTier == nil and declined == 1)

-- 3. Assembly: per-sender overflow evicts oldest; stale partials expire.
local ns3 = S.fullLoad()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 1, nil }
ns3.resetAssembly()
for i = 1, 8 do
	local msgs = assert(ns3.chunk("STATEFULL", "pin" .. i, { string.rep("x", 500) }))
	ns3.assemble("Bob-Realm", ns3.decode(msgs[1]))
end
local ninth = assert(ns3.chunk("STATEFULL", "ninth", { "a" }))
check("ninth partial evicts oldest instead of dropping", ns3.assemble("Bob-Realm", ns3.decode(ninth[1])) ~= nil)
local two = assert(ns3.chunk("STATEFULL", "ttl", { string.rep("y", 500) }))
ns3.assemble("Bob-Realm", ns3.decode(two[1]))
S.clock = S.clock + (ns3.ASSEMBLY_TTL + 1)
local late = ns3.assemble("Bob-Realm", ns3.decode(two[2]))
check("expired partial never completes", late == nil)

-- 4. Gap resync already covered in test_mutations; convergence stays exactly-once here.
local world4 = W.new({ "Me", "Bob" }, "Me")
world4.classes = { Me = "WARRIOR", Bob = "WARRIOR" }
local h4 = world4.as("Me")
world4.fire("Me", "GROUP_ROSTER_UPDATE")
world4.fire("Bob", "GROUP_ROSTER_UPDATE")
world4.advance(1.5)
local before = h4.session.state.seq
h4.mutwire.onValidate(
	"Me-Realm",
	{ "9:9", tostring(before + 3), tostring(before + 3), "Bob-Realm", "N", "10", "10", "0", "Me-Realm", "" }
)
local kinds = {}
for _, entry in ipairs(S.sent) do
	kinds[#kinds + 1] = entry.text:match("^HDM1|(%w+)") or "?"
end
local sawState, sawLogs = false, false
for _, kind in ipairs(kinds) do
	if kind == "REQSTATE" then
		sawState = true
	elseif kind == "REQLOGS" then
		sawLogs = true
	end
end
check("gap asks for state and logs", sawState and sawLogs)

-- 5. Recovery: roster outranks stranger; concurrent nonces isolated; stale dropped.
local world5 = W.new({ "Me", "Bob" }, "Me")
world5.classes = { Me = "WARRIOR", Bob = "WARRIOR" }
local h5 = world5.as("Me")
local nonce5 = h5.recovery.begin("test")
local function snapFields(epoch, seq, nonce)
	local fields = h5.sync.stateFullFields(nonce)
	fields[2], fields[3] = tostring(epoch), tostring(seq)
	return fields
end
h5.recovery.collectStandings(h5.sync.readStateFull(snapFields(9, 9, nonce5)), "Mallory-Realm")
check("stranger replica buffered, not adopted", h5.session.state.epoch == 0)
h5.recovery.collectStandings(h5.sync.readStateFull(snapFields(3, 3, nonce5)), "Bob-Realm")
check("roster replica adopted at once", h5.session.state.epoch == 3)
h5.recovery.finish()
check("stranger epoch never wins after roster reply", h5.session.state.epoch == 4)
check("solicitation cleared on finish", h5.solicited[nonce5] == nil)
local other = h5.recovery.begin("test")
h5.recovery.finish()
h5.recovery.collectStandings(h5.sync.readStateFull(snapFields(7, 7, other)), "Bob-Realm")
check("finished nonce stays dropped", h5.session.state.epoch ~= 7)

print = S.realPrint
io.write("test_reliability ok\n")
