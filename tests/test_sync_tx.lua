-- test_sync_tx.lua -- lanes (vote > control > logs), whispers, backoff, restriction pause, limits.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice" })
local tx = ns.tx

check("LANE_TALLY removed in favor of LANE_VOTE", tx.LANE_TALLY == nil and tx.LANE_VOTE == 1)

-- First message leaves immediately on the group channel.
tx.enqueue(tx.LANE_CONTROL, "one")
check("first message immediate", #S.sent == 1 and S.sent[1].text == "one")
check("group channel", S.sent[1].channel == "PARTY" and S.sent[1].target == nil)

-- Targeted message sends as WHISPER through the same pacer.
tx.reset()
S.sent = {}
tx.enqueue(tx.LANE_VOTE, "HDM1|DECLARE|1:1|N", "Alice-Realm")
check(
	"targeted item sends as WHISPER",
	#S.sent == 1 and S.sent[1].channel == "WHISPER" and S.sent[1].target == "Alice-Realm"
)

-- Lanes: vote before control before logs once the burst is spent (whispers share the same bucket).
tx.reset()
S.sent = {}
for index = 1, ns.tx.BURST do
	tx.enqueue(tx.LANE_LOGS, "burst" .. index)
end
tx.enqueue(tx.LANE_LOGS, "log")
tx.enqueue(tx.LANE_CONTROL, "control")
tx.enqueue(tx.LANE_VOTE, "vote", "Alice-Realm")
S.advance(5)
local order = {}
for index = ns.tx.BURST + 1, #S.sent do
	order[#order + 1] = S.sent[index]
end
check(
	"vote, control, logs order",
	order[1].text == "vote"
		and order[1].channel == "WHISPER"
		and order[1].target == "Alice-Realm"
		and order[2].text == "control"
		and order[3].text == "log"
)

-- Backoff on throttle, then recovery.
tx.reset()
S.sent = {}
S.sendResult = Enum.SendAddonMessageResult.AddonMessageThrottle
tx.enqueue(tx.LANE_CONTROL, "held")
check("throttled send not delivered", #S.sent == 0 and tx.pending() == 1)
check("pacer blocked", tx.isBlocked())
S.sendResult = 0
S.advance(0.25)
check("still backing off", #S.sent == 0)
S.advance(0.5)
check("retried after backoff", #S.sent == 1 and S.sent[1].text == "held")

-- Lockdown result backs off too and doubles.
tx.reset()
S.sent = {}
S.sendResult = Enum.SendAddonMessageResult.AddOnMessageLockdown
tx.enqueue(tx.LANE_CONTROL, "locked")
S.advance(0.6)
S.advance(0.1)
check("second failure doubles the wait", tx.isBlocked() and #S.sent == 0)
S.sendResult = 0
S.advance(2)
check("lockdown cleared", #S.sent == 1)

-- Restriction state pauses and resumes.
tx.reset()
S.sent = {}
S.fire("ADDON_RESTRICTION_STATE_CHANGED", 1, 2)
tx.enqueue(tx.LANE_CONTROL, "paused")
check("paused while restricted", #S.sent == 0)
S.fire("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
check("resumed when inactive", #S.sent == 1)

-- Flood: 30 queued log answers still let CLOSE out inside the latency budget.
tx.reset()
S.sent = {}
for index = 1, 30 do
	tx.enqueue(tx.LANE_LOGS, "answer" .. index)
end
tx.enqueue(tx.LANE_CONTROL, "CLOSE")
local closeAt
for step = 1, 40 do
	S.advance(0.25)
	for index, entry in ipairs(S.sent) do
		if entry.text == "CLOSE" then
			closeAt = closeAt or step
			check("CLOSE overtook queued answers", index <= ns.tx.BURST + 2)
		end
	end
end
check("CLOSE inside the latency budget", closeAt ~= nil and closeAt <= 2)

-- Coalesced requester answers replace a queued duplicate.
tx.reset()
S.sent = {}
S.sendResult = Enum.SendAddonMessageResult.AddonMessageThrottle
tx.coalesce(tx.LANE_LOGS, "answer", "v1")
tx.coalesce(tx.LANE_LOGS, "answer", "v2")
check("coalesced to one", tx.pending() == 1)
S.sendResult = 0
S.advance(1)
check("latest text sent", #S.sent == 1 and S.sent[1].text == "v2")

-- Per-sender request limits hold under flood.
tx.reset()
local allowed = 0
for _ = 1, 30 do
	if tx.allowRequest("Mallory-Realm") then
		allowed = allowed + 1
	end
end
check("flood limited to the allowance", allowed == tx.REQ_LIMIT)
check("another sender unaffected", tx.allowRequest("Alice-Realm"))
S.advance(tx.REQ_WINDOW + 0.1)
check("window reopens", tx.allowRequest("Mallory-Realm"))

-- Reassembly convergence for a 40-member IP-only roster payload.
local roster = {}
for index = 1, 40 do
	roster[index] = "Raider" .. index .. "-Stormrage~" .. (index * 10)
end
local chunks = assert(ns.chunk("STATEFULL", "r1", roster))
check("40-member roster chunks fit budget", #chunks >= 3 and #chunks <= 14)
local rebuilt
for index = #chunks, 1, -1 do -- out of order arrival
	rebuilt = ns.assemble("Alice-Realm", ns.decode(chunks[index])) or rebuilt
end
check("out-of-order reassembly converges", rebuilt and #rebuilt == 40)

print = S.realPrint
io.write("test_sync_tx ok\n")
