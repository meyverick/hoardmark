-- test_protocol.lua -- HDM1 round trips (legacy LRR1 accepted), byte-level chunking, tally coalescing, routing trust rules.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 1, nil } -- Alice-Realm is the host

-- Every single-message kind round-trips and fits one message.
for kind in pairs(ns.WIRE_KINDS.single) do
	local text = assert(ns.encode(kind, { "a|b", "c%d", "", "tail" }))
	check(kind .. " fits", #text <= 255)
	local message = ns.decode(text)
	check(kind .. " kind", message and message.kind == kind)
	check(kind .. " fields", message.fields[1] == "a|b" and message.fields[2] == "c%d" and message.fields[4] == "tail")
end

-- Every chunked kind round-trips, always chunked, even tiny payloads.
for kind in pairs(ns.WIRE_KINDS.chunked) do
	local messages = assert(ns.chunk(kind, "n1", { "x", "y|z" }))
	check(kind .. " chunked", #messages >= 1 and messages[1]:find("|1/", 1, true) ~= nil)
	local assembled
	for _, text in ipairs(messages) do
		check(kind .. " chunk size", #text <= 255)
		assembled = ns.assemble("Alice-Realm", assert(ns.decode(text)))
	end
	check(kind .. " reassembled", assembled and assembled[1] == "x" and assembled[2] == "y|z")
	check(kind .. " refuses single encode", ns.encode(kind, {}) == nil)
end
check("single kind refuses chunking", ns.chunk("HELLO", "n", {}) == nil)

-- A single 240-byte escaped field spans chunks at the byte level.
local long = string.rep("p|", 120) -- 240 raw bytes, 360 escaped
local messages = assert(ns.chunk("VALIDATE", "n2", { long, "tail" }))
check("long field spans chunks", #messages >= 2)
local fields
for _, text in ipairs(messages) do
	check("each slice <= 255", #text <= 255)
	fields = ns.assemble("Alice-Realm", assert(ns.decode(text))) or fields
end
check("long field intact", fields[1] == long and fields[2] == "tail")

-- CANCEL carries the draw id and cause through chunking intact.
local cancel = assert(ns.chunk("CANCEL", "n9", { "0:7", "Bob-Realm left" }))
local cfields
for _, text in ipairs(cancel) do
	cfields = ns.assemble("Alice-Realm", assert(ns.decode(text))) or cfields
end
check("cancel fields intact", cfields[1] == "0:7" and cfields[2] == "Bob-Realm left")

-- Bulk ADJUST: 40 clamped rows under one (epoch, seq).
local rows = { 3, 17, "+EP All", "Me-Realm", "All", "+100", "weekly" }
for index = 1, 40 do
	rows[#rows + 1] = "Raider"
		.. index
		.. "-Stormrage~"
		.. (12500 + index)
		.. "~"
		.. (3400 + index)
		.. "~"
		.. (123400 + index)
end
local adjust = assert(ns.chunk("ADJUST", "n3", rows))
check("bulk adjust stays within the 7-14 chunk budget", #adjust >= 7 and #adjust <= 14)
local got
for _, text in ipairs(adjust) do
	got = ns.assemble("Alice-Realm", assert(ns.decode(text))) or got
end
check("one epoch and seq", got[1] == "3" and got[2] == "17" and #got == #rows and got[47] == rows[47])

-- Interleaved second-sender chunks stay separate.
local a = assert(ns.chunk("STATEFULL", "same", { string.rep("a", 400) }))
local b = assert(ns.chunk("STATEFULL", "same", { string.rep("b", 400) }))
local doneA, doneB
for index = 1, math.max(#a, #b) do
	if a[index] then
		doneA = ns.assemble("Alice-Realm", ns.decode(a[index])) or doneA
	end
	if b[index] then
		doneB = ns.assemble("Bob-Realm", ns.decode(b[index])) or doneB
	end
end
check("interleaved senders", doneA[1] == string.rep("a", 400) and doneB[1] == string.rep("b", 400))

-- Malformed and over-budget payloads drop.
check("garbage", ns.decode("hello") == nil)
check("wrong protocol", ns.decode("LRR0|HELLO|1") == nil)
check("legacy tag decodes", (ns.decode("LRR1|HELLO|1") or {}).kind == "HELLO")
check("new tag decodes", (ns.decode("HDM1|HELLO|1") or {}).kind == "HELLO")
check("send tag is HDM1", ns.encode("HELLO", { "1" }):find("^HDM1|") ~= nil)
check("unknown kind", ns.decode("LRR1|NOPE|1") == nil)
check("bad part numbers", ns.decode("LRR1|START|n|3/2|x") == nil)
check("oversize payload", ns.decode(string.rep("x", 300)) == nil)
check("over-budget chunk plan", ns.chunk("LOGSYNC", "n", { string.rep("z", 7000) }) == nil)
check("oversize single", ns.encode("HELLO", { string.rep("z", 300) }) == nil)

-- TALLY: one message, coalesced rows, dropped on draw-id mismatch or non-host.
local tallyRows = {}
for index = 1, 40 do
	tallyRows[index] = { voter = "Raider" .. index .. "-Realm", tier = "N", roll = index, order = index }
end
local tally = ns.tallyMessages("1:1", tallyRows)
check("40 rows coalesce into few single messages", #tally >= 2 and #tally <= 8)
local total = 0
for _, text in ipairs(tally) do
	check("tally message <= 255", #text <= 255)
	total = total + #ns.readTally(ns.decode(text).fields).rows
end
check("every row travels once", total == 40)
check("first row of a lone tally is one message", #ns.tallyMessages("1:1", { tallyRows[1] }) == 1)

local seen = {}
ns.msgHandlers.TALLY = function(sender, f)
	seen[#seen + 1] = { sender = sender, drawId = f[1] }
end
ns.activeDrawId = "1:1"
ns.route(tally[1], "Alice-Realm")
check("host tally with matching draw id delivered", #seen == 1)
ns.route(tally[1], "Bob-Realm")
check("non-host tally dropped", #seen == 1)
ns.activeDrawId = "1:2"
ns.route(tally[1], "Alice-Realm")
check("draw id mismatch dropped", #seen == 1)

-- Control traffic: host only; recovery replies accept a solicited nonce from any member.
local control = {}
ns.msgHandlers.START = function(sender, f)
	control[#control + 1] = { sender = sender, first = f[1] }
end
ns.msgHandlers.STATE = ns.msgHandlers.START
for _, text in ipairs(assert(ns.chunk("START", "c1", { "", "draw" }))) do
	ns.route(text, "Bob-Realm")
end
check("forged START dropped", #control == 0)
for _, text in ipairs(assert(ns.chunk("START", "c2", { "", "draw" }))) do
	ns.route(text, "Alice-Realm")
end
check("host START delivered", #control == 1)
for _, text in ipairs(assert(ns.chunk("STATE", "c3", { "NONCE9", "snap" }))) do
	ns.route(text, "Bob-Realm")
end
check("unsolicited recovery reply dropped", #control == 1)
ns.solicited["NONCE9"] = true
for _, text in ipairs(assert(ns.chunk("STATE", "c4", { "NONCE9", "snap" }))) do
	ns.route(text, "Bob-Realm")
end
check("solicited recovery reply accepted", #control == 2 and control[2].first == "NONCE9")
for _, text in ipairs(assert(ns.chunk("STATE", "c5", { "WRONG", "snap" }))) do
	ns.route(text, "Bob-Realm")
end
check("wrong nonce dropped", #control == 2)
for _, text in ipairs(assert(ns.chunk("START", "c6", { "NONCE9", "snap" }))) do
	ns.route(text, "Bob-Realm")
end
check("a nonce never legitimises non-recovery kinds", #control == 2)

-- Open requests need no host.
local hello = 0
ns.msgHandlers.HELLO = function()
	hello = hello + 1
end
ns.route(assert(ns.encode("HELLO", { "1" })), "Bob-Realm")
check("HELLO from any member", hello == 1)

print = S.realPrint
io.write("test_protocol ok\n")
