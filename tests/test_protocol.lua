-- test_protocol.lua -- HDM1 round trips, byte-level chunking, private whisper kinds, routing trust rules.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 1, nil } -- Alice-Realm is the host

-- TALLY is removed; FACTS and ACK are single-message kinds.
check("TALLY removed", ns.WIRE_KINDS.single.TALLY == nil and ns.tallyMessages == nil and ns.readTally == nil)
check("FACTS and ACK present", ns.WIRE_KINDS.single.FACTS == true and ns.WIRE_KINDS.single.ACK == true)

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

-- Large STATEFULL: 40 IP-only rows chunk within budget.
local rows = { "", 3, 17, 0, 1, "", 1700000000 }
for index = 1, 40 do
	rows[#rows + 1] = "Raider" .. index .. "-Stormrage~" .. (index * 5)
end
local snapChunks = assert(ns.chunk("STATEFULL", "n3", rows))
check("40-member IP-only snapshot chunks within cap", #snapChunks >= 3 and #snapChunks <= 14)
local got
for _, text in ipairs(snapChunks) do
	got = ns.assemble("Alice-Realm", assert(ns.decode(text))) or got
end
check("one epoch and seq", got[2] == "3" and got[3] == "17" and #got == #rows and got[#rows] == rows[#rows])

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

-- Malformed, legacy LRR1, and over-budget payloads drop.
check("garbage", ns.decode("hello") == nil)
check("wrong protocol", ns.decode("LRR0|HELLO|1") == nil)
check("legacy LRR1 tag rejected", ns.decode("LRR1|HELLO|1") == nil)
check("new tag decodes", (ns.decode("HDM1|HELLO|1") or {}).kind == "HELLO")
check("send tag is HDM1", ns.encode("HELLO", { "1" }):find("^HDM1|") ~= nil)
check("unknown kind", ns.decode("HDM1|NOPE|1") == nil)
check("removed TALLY rejected", ns.decode("HDM1|TALLY|1:1|a") == nil)
check("bad part numbers", ns.decode("HDM1|START|n|3/2|x") == nil)
check("oversize payload", ns.decode(string.rep("x", 300)) == nil)
check("over-budget chunk plan", ns.chunk("LOGSYNC", "n", { string.rep("z", 7000) }) == nil)
check("oversize single", ns.encode("HELLO", { string.rep("z", 300) }) == nil)

-- ACK is host-only; FACTS and DECLARE arrive from any member.
local acks, factsSeen = 0, 0
ns.msgHandlers.ACK = function()
	acks = acks + 1
end
ns.msgHandlers.FACTS = function()
	factsSeen = factsSeen + 1
end
local ackMsg = assert(ns.encode("ACK", { "1:1", "1", "" }))
ns.route(ackMsg, "Bob-Realm", "WHISPER")
check("non-host ACK dropped", acks == 0)
ns.route(ackMsg, "Alice-Realm", "WHISPER")
check("host ACK delivered", acks == 1)
ns.route(assert(ns.encode("FACTS", { "1:1", "MAGE" })), "Bob-Realm", "WHISPER")
check("member FACTS delivered", factsSeen == 1)

-- REQFACTS is a single-message kind routed to the host only.
local reqSeen = 0
ns.msgHandlers.REQFACTS = function()
	reqSeen = reqSeen + 1
end
check("reqfacts_host_only: REQFACTS is single-message", ns.WIRE_KINDS.single.REQFACTS == true)
local reqMsg = assert(ns.encode("REQFACTS", { "1:1" }))
ns.route(reqMsg, "Bob-Realm", "PARTY")
check("reqfacts_host_only: non-host REQFACTS ignored", reqSeen == 0)
ns.route(reqMsg, "Alice-Realm", "PARTY")
check("reqfacts_host_only: host REQFACTS delivered", reqSeen == 1)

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

-- GROUP_ROSTER_UPDATE prunes only departed senders while preserving in-flight chunks from current members.
ns.resetAssembly()
S.setGroup({ "Alice", "Bob" })
local aliceSnap = assert(ns.chunk("STATEFULL", "keep", { string.rep("k", 400) }))
local bobSnap = assert(ns.chunk("STATEFULL", "drop", { string.rep("d", 400) }))
check("multi-chunk test payloads", #aliceSnap >= 2 and #bobSnap >= 2)
ns.assemble("Alice-Realm", assert(ns.decode(aliceSnap[1])))
ns.assemble("Bob-Realm", assert(ns.decode(bobSnap[1])))
S.setGroup({ "Alice" }) -- Bob left the group while Alice stays
S.fire("GROUP_ROSTER_UPDATE")
local aliceDone
for index = 2, #aliceSnap do
	aliceDone = ns.assemble("Alice-Realm", assert(ns.decode(aliceSnap[index]))) or aliceDone
end
check("in-flight chunks from current member survive roster update", aliceDone and aliceDone[1] == string.rep("k", 400))
local bobDone
for index = 2, #bobSnap do
	bobDone = ns.assemble("Bob-Realm", assert(ns.decode(bobSnap[index]))) or bobDone
end
check("departed sender partial assembly was pruned on roster update", bobDone == nil)
-- Leaving group completely resets assembly.
ns.assemble("Alice-Realm", assert(ns.decode(aliceSnap[1])))
S.setGroup({})
S.fire("GROUP_ROSTER_UPDATE")
local afterLeave
for index = 2, #aliceSnap do
	afterLeave = ns.assemble("Alice-Realm", assert(ns.decode(aliceSnap[index]))) or afterLeave
end
check("leaving group resets assembly", afterLeave == nil)

-- PROFILE is a member-origin single; REQPROFILE stays host-only. ILVL shape is unchanged.
S.setGroup({ "Alice", "Bob" })
check("profile_and_reqprofile_routing: PROFILE is single-message", ns.WIRE_KINDS.single.PROFILE == true)
check("profile_and_reqprofile_routing: REQPROFILE is single-message", ns.WIRE_KINDS.single.REQPROFILE == true)
check(
	"profile_and_reqprofile_routing: ILVL wire shape is byte-identical",
	ns.encode("ILVL", { "418.10", "0.2.0" }) == "HDM1|ILVL|418.10|0.2.0"
)
check(
	"profile_and_reqprofile_routing: oversize PROFILE refuses to encode",
	ns.encode("PROFILE", { string.rep("A", 300), "?", "?" }) == nil
)
local profileSeen, reqProfileSeen = {}, 0
ns.msgHandlers.PROFILE = function(sender, fields)
	profileSeen[#profileSeen + 1] = { sender = sender, spec = fields[1], second = fields[2], profs = fields[3] }
end
ns.msgHandlers.REQPROFILE = function()
	reqProfileSeen = reqProfileSeen + 1
end
local profileMsg = assert(ns.encode("PROFILE", { "Fury", "-", "Mining:200" }))
check("profile_and_reqprofile_routing: PROFILE fits one message", #profileMsg <= 255)
ns.route(profileMsg, "Bob-Realm")
check(
	"profile_and_reqprofile_routing: member PROFILE delivered",
	#profileSeen == 1 and profileSeen[1].sender == "Bob-Realm" and profileSeen[1].spec == "Fury"
)
ns.route(profileMsg, "Alice-Realm")
check("profile_and_reqprofile_routing: host PROFILE also delivered as member traffic", #profileSeen == 2)
local reqProfileMsg = assert(ns.encode("REQPROFILE", { "nonce1" }))
ns.route(reqProfileMsg, "Bob-Realm")
check("profile_and_reqprofile_routing: non-host REQPROFILE ignored", reqProfileSeen == 0)
ns.route(reqProfileMsg, "Alice-Realm")
check("profile_and_reqprofile_routing: host REQPROFILE delivered", reqProfileSeen == 1)

print = S.realPrint
io.write("test_protocol ok\n")
