-- test_sync_tx.lua -- lanes, backoff, restriction pause, request limits, flood behaviour.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice" })
local tx = ns.tx

-- First message leaves immediately.
tx.enqueue(tx.LANE_CONTROL, "one")
check("first message immediate", #S.sent == 1 and S.sent[1].text == "one")
check("group channel", S.sent[1].channel == "PARTY")

-- Lanes: tally before control before logs once the burst is spent.
tx.reset()
S.sent = {}
for index = 1, ns.tx.BURST do
	tx.enqueue(tx.LANE_LOGS, "burst" .. index)
end
tx.enqueue(tx.LANE_LOGS, "log")
tx.enqueue(tx.LANE_CONTROL, "control")
tx.enqueue(tx.LANE_TALLY, "tally")
S.advance(5)
local order = {}
for index = ns.tx.BURST + 1, #S.sent do
	order[#order + 1] = S.sent[index].text
end
check("tally, control, logs order", order[1] == "tally" and order[2] == "control" and order[3] == "log")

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

-- Flood: 30 queued control-adjacent log answers still let CLOSE out inside the latency budget.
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

-- 40 queued tally rows keep cast order; first sends immediately.
tx.reset()
S.sent = {}
local rows = {}
for index = 1, 40 do
	rows[index] = { voter = "R" .. index, tier = "N", roll = index, order = index }
end
local messages = ns.tallyMessages("1:1", rows)
tx.enqueueAll(tx.LANE_TALLY, messages)
check("first tally message immediate", #S.sent >= 1 and S.sent[1].text == messages[1])
for _ = 1, 40 do
	S.advance(0.5)
end
check("all tally messages sent", #S.sent == #messages)
local last = 0
for _, entry in ipairs(S.sent) do
	for _, row in ipairs(ns.readTally(ns.decode(entry.text).fields).rows) do
		check("cast order preserved", row.order > last)
		last = row.order
	end
end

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

-- Reassembly convergence for a 40-member roster payload.
local roster = {}
for index = 1, 40 do
	roster[index] = "Raider" .. index .. "-Stormrage~" .. 12500 .. "~" .. 3400 .. "~" .. 123456
end
local chunks = assert(ns.chunk("STATEFULL", "r1", roster))
check("40-member roster in 7-14 chunks", #chunks >= 7 and #chunks <= 14)
local rebuilt
for index = #chunks, 1, -1 do -- out of order arrival
	rebuilt = ns.assemble("Alice-Realm", ns.decode(chunks[index])) or rebuilt
end
check("out-of-order reassembly converges", rebuilt and #rebuilt == 40)

print = S.realPrint
io.write("test_sync_tx ok\n")
