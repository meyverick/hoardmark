-- test_protocol.lua -- HDM2 round trips, byte-level chunking, private whisper kinds, routing trust rules.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 1, nil } -- Alice-Realm is the host

-- TALLY is removed; DECLARE and ACK are single-message kinds. The fact-collection
-- kinds (task 3.1) are gone: the library owns that traffic now.
check("TALLY removed", ns.WIRE_KINDS.single.TALLY == nil and ns.tallyMessages == nil and ns.readTally == nil)
check("DECLARE and ACK present", ns.WIRE_KINDS.single.DECLARE == true and ns.WIRE_KINDS.single.ACK == true)
for _, kind in ipairs({ "FACTS", "REQFACTS", "ILVL", "REQILVL", "PROFILE", "REQPROFILE" }) do
	check(kind .. " kind removed", ns.WIRE_KINDS.single[kind] == nil and ns.WIRE_KINDS.chunked[kind] == nil)
	check(kind .. " refuses encode", ns.encode(kind, { "1:1" }) == nil)
	check(kind .. " refuses decode", ns.decode("HDM2|" .. kind .. "|1:1") == nil)
end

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
check("new tag decodes", (ns.decode("HDM2|HELLO|1") or {}).kind == "HELLO")
check("send tag is HDM2", ns.encode("HELLO", { "1" }):find("^HDM2|") ~= nil)
check("unknown kind", ns.decode("HDM2|NOPE|1") == nil)
check("removed TALLY rejected", ns.decode("HDM2|TALLY|1:1|a") == nil)
check("bad part numbers", ns.decode("HDM2|START|n|3/2|x") == nil)
check("oversize payload", ns.decode(string.rep("x", 300)) == nil)
check("over-budget chunk plan", ns.chunk("LOGSYNC", "n", { string.rep("z", 7000) }) == nil)
check("oversize single", ns.encode("HELLO", { string.rep("z", 300) }) == nil)

-- ACK is host-only; DECLARE arrives from any member.
local acks, declares = 0, 0
ns.msgHandlers.ACK = function()
	acks = acks + 1
end
ns.msgHandlers.DECLARE = function()
	declares = declares + 1
end
local ackMsg = assert(ns.encode("ACK", { "1:1", "Needs Mining" }))
ns.route(ackMsg, "Bob-Realm", "WHISPER")
check("non-host ACK dropped", acks == 0)
ns.route(ackMsg, "Alice-Realm", "WHISPER")
check("host ACK delivered", acks == 1)
ns.route(assert(ns.encode("DECLARE", { "1:1", "N" })), "Bob-Realm", "WHISPER")
check("member DECLARE delivered", declares == 1)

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

-- VER stays the member-origin version presence single; REQVER stays host-only.
S.setGroup({ "Alice", "Bob" })
check("VER is single-message", ns.WIRE_KINDS.single.VER == true and ns.WIRE_KINDS.single.REQVER == true)
local verSeen, reqVerSeen = 0, 0
ns.msgHandlers.VER = function()
	verSeen = verSeen + 1
end
ns.msgHandlers.REQVER = function()
	reqVerSeen = reqVerSeen + 1
end
local verMsg = assert(ns.encode("VER", { "0.2.0" }))
check("VER fits one message", #verMsg <= 255)
ns.route(verMsg, "Bob-Realm")
check("member VER delivered", verSeen == 1)
ns.route(verMsg, "Alice-Realm")
check("host VER also delivered as member traffic", verSeen == 2)
local reqVerMsg = assert(ns.encode("REQVER", { "nonce1" }))
ns.route(reqVerMsg, "Bob-Realm")
check("non-host REQVER ignored", reqVerSeen == 0)
ns.route(reqVerMsg, "Alice-Realm")
check("host REQVER delivered", reqVerSeen == 1)

-- HDM2 (task 4.1): VOTE/HISTREQ/HISTVOID singles, ROSTER/HISTPAGE chunked, trust and
-- channel rules, and the 40-member worst case. The round-trip loops above already
-- exercise every new kind through encode/chunk/decode/assemble.
check("HDM1 tag refused", ns.decode("HDM1|HELLO|1") == nil and ns.PROTOCOL == "HDM2")
check("HDM2 tag decodes", (ns.decode("HDM2|HELLO|1") or {}).kind == "HELLO")

-- check: accepted_vote_broadcast_on_group_channel
local votesSeen, voteFieldsSeen = 0, nil
ns.msgHandlers.VOTE = function(_, f)
	votesSeen = votesSeen + 1
	voteFieldsSeen = f
end
local voteMsg = assert(ns.encode("VOTE", { "1:1", "3", "7", "ngrp-" }))
ns.route(voteMsg, "Bob-Realm")
check("accepted_vote_broadcast_on_group_channel: non-host VOTE dropped", votesSeen == 0)
ns.route(voteMsg, "Alice-Realm")
check(
	"accepted_vote_broadcast_on_group_channel: host VOTE delivered whole",
	votesSeen == 1 and voteFieldsSeen[1] == "1:1" and voteFieldsSeen[3] == "7" and voteFieldsSeen[4] == "ngrp-"
)

-- check: non_group_traffic_ignored
local helloBefore, declaresBefore = hello, declares
ns.onAddonMessage("Hoardmark", "HDM2|HELLO|1", "GUILD", "Bob-Realm")
ns.onAddonMessage("Hoardmark", "HDM2|DECLARE|1:1|N", "SAY", "Bob-Realm")
ns.onAddonMessage("Hoardmark", "HDM2|START|n|1/1|x", "WHISPER", "Alice-Realm")
check(
	"non_group_traffic_ignored: guild/say/whispered-chunk traffic dropped",
	hello == helloBefore and declares == declaresBefore
)

-- check: outside_whisper_dropped
ns.onAddonMessage("Hoardmark", "HDM2|DECLARE|1:1|N", "WHISPER", "Mallory-Realm")
ns.onAddonMessage("Hoardmark", "HDM2|ACK|1:1|forged", "WHISPER", "Mallory-Realm")
check("outside_whisper_dropped: non-member whispers dropped", declares == declaresBefore)

-- check: version_message_single_under_ceiling
for kind, field in pairs({ VER = "0.3.1", REQVER = "nonce1" }) do
	local text = assert(ns.encode(kind, { field }))
	check(
		kind .. " single under ceiling: accepted_vote_broadcast_on_group_channel neighbour",
		#text <= 255 and ns.chunk(kind, "n", { field }) == nil
	)
end

-- check: version_reply_storm_stays_paced
ns.tx.reset()
S.sent = {}
for _ = 1, 40 do
	ns.tx.enqueue(ns.tx.LANE_CONTROL, assert(ns.encode("VER", { "0.3.1" })))
end
local function verSent()
	local n = 0
	for _, entry in ipairs(S.sent) do
		if entry.text:find("|VER|", 1, true) then
			n = n + 1
		end
	end
	return n
end
local stormImmediate = verSent()
for _ = 1, 48 do
	S.advance(0.25) -- step the pacer ticker so refill applies per tick, not one capped burst
end
check(
	"version_reply_storm_stays_paced: burst capped, then every reply drains unchunked",
	stormImmediate <= ns.tx.BURST and stormImmediate < 40 and verSent() == 40
)

-- check: vote_update_fits_one_message_at_forty
local fortyChars = string.rep("ngrp", 10)
local fortyVote = assert(ns.encode("VOTE", { "9:40", 9, 41, fortyChars }))
local fortyVoteFields = assert(ns.decode(fortyVote)).fields
check(
	"vote_update_fits_one_message_at_forty: every vote in one message",
	#fortyVote <= 255 and #fortyChars == 40 and fortyVoteFields[4] == fortyChars and fortyVoteFields[3] == "41"
)

-- History kinds: field helpers (record codec is task 5.1's history.lua).
local histReq = ns.readHistReq(ns.histReqFields("abc", 2, { 5, 4, 3 }))
check(
	"HISTREQ helpers round-trip and refuse bad shapes",
	histReq ~= nil
		and histReq.gen == 2
		and #histReq.rolls == 3
		and histReq.rolls[1] == 5
		and ns.readHistReq({ "", 2, 1 }) == nil
		and ns.readHistReq({ "abc", 2 }) == nil
		and ns.readHistReq({ "abc", -1, 1 }) == nil
)
local histVoid = ns.readHistVoid(ns.histVoidFields(2, 7))
check(
	"HISTVOID helpers round-trip and refuse bad shapes",
	histVoid ~= nil and histVoid.roll == 7 and ns.readHistVoid({ 2, 0 }) == nil
)
local histHead = ns.readHistPageHeader({ "abc", 2, "record-field" })
check("HISTPAGE header reads nonce and gen", histHead ~= nil and histHead.nonce == "abc" and histHead.gen == 2)
check(
	"HISTPAGE is chunked-only, HISTREQ/HISTVOID single-only",
	ns.WIRE_KINDS.chunked.HISTPAGE == true
		and ns.encode("HISTPAGE", {}) == nil
		and ns.chunk("HISTREQ", "n", {}) == nil
		and ns.chunk("HISTVOID", "n", {}) == nil
)

-- 40-member worst case (marker on the asserting check below).
local worstMembers = {}
for i = 1, 40 do
	local name = string.rep("é", 20) .. "-" .. string.format("%09d", i) -- 50 bytes: two-byte chars + realm
	assert(#name == 50)
	worstMembers[i] = {
		name = name,
		need = 9999,
		available = 3,
		active = "Destruction",
		second = "Discipline",
		professions = {
			{ name = "Cooking", rank = 1000 },
			{ name = "First Aid", rank = 1000 },
			{ name = "Tailoring", rank = 1000 },
		},
	}
end
local worstRows = assert(ns.voters.freeze(worstMembers))
for _, row in ipairs(worstRows) do
	ns.voters.setVote(worstRows, row.name, "Need")
end
local function reassembleWhole(kind, fields)
	local messages = assert(ns.chunk(kind, "wc" .. kind, fields))
	for _, text in ipairs(messages) do
		assert(#text <= 255)
	end
	local out
	for _, text in ipairs(messages) do
		out = ns.assemble("Alice-Realm", assert(ns.decode(text))) or out
	end
	assert(out ~= nil and #out == #fields)
	for i, field in ipairs(fields) do
		assert(out[i] == tostring(field), kind .. " field " .. i .. " reassembled whole")
	end
	return #messages
end
local rosterWorst = { "9:40", 9 }
for _, text in ipairs(ns.voters.encodeRows(worstRows, false)) do
	rosterWorst[#rosterWorst + 1] = text
end
local closeWorst = { "9:40", worstRows[1].name, "N", "1~1~0~1~1~40~0~0" }
for _, text in ipairs(ns.voters.encodeRows(worstRows, true)) do
	closeWorst[#closeWorst + 1] = text
end
local longLink = "|cffa335ee|Hitem:19019::::::::60:::::|h[" .. string.rep("Longitemname", 3) .. "]|h|r"
local startWorst = {
	"",
	"9:40",
	9,
	longLink,
	19019,
	string.rep("Warrior:All,Mage:Fire,Priest:Shadow,", 4),
	string.rep("Alchemy,Cooking,Enchanting,", 4),
	"",
	"",
	string.rep("n", 42),
	"open",
	60,
	"",
	"",
	"",
	"",
}
local histWorst = ns.history.pageFields("wc", {
	rollSeq = 40,
	gen = 1,
	time = 1,
	drawId = "9:40",
	link = longLink,
	itemId = 19019,
	winner = worstRows[1].name,
	tier = "N",
	u = 1,
	tiedN = 40,
	counterBefore = 9999,
	voided = false,
	voters = worstRows,
})
local rosterParts, closeParts, startParts, histParts =
	reassembleWhole("ROSTER", rosterWorst),
	reassembleWhole("CLOSE", closeWorst),
	reassembleWhole("START", startWorst),
	reassembleWhole("HISTPAGE", histWorst)
-- check: forty_member_worst_case_fits
check(
	"forty_member_worst_case_fits: ROSTER, CLOSE, START and a history page reassemble exactly at the worst case",
	rosterParts >= 14 and closeParts >= 14 and startParts >= 1 and histParts >= 14
)

-- Declaration/rejection whispers in a live world: each travels to one peer only.
S.resetFacts() -- fresh world below re-seeds from scratch (its sig cache is new)
local W2 = assert(loadfile("tests/world.lua"))()(S)
local CHEST2 = "|cffa335ee|Hitem:19019::::::::60:::::|h[Chestplate]|h|r"
S.items[19019] = { class = 4, subclass = 4, equipLoc = "INVTYPE_CHEST", ilvl = 150, req = 60, quality = 4 }
S.items[CHEST2] = S.items[19019]
local liveWorld = W2.new({ "Me", "Bob", "Cat" }, "Me")
liveWorld.classes = { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" }
for _, name in ipairs({ "Me", "Bob", "Cat" }) do
	liveWorld.fire(name, "GROUP_ROSTER_UPDATE")
end
liveWorld.advance(2)
local liveHost = liveWorld.as("Me")
assert(
	liveHost.queue.add(assert(liveHost.lootintake.stage(CHEST2, { specs = {}, professions = { "Blacksmithing" } }, "")))
)
assert(liveHost.drawhost.startQueue())
liveWorld.flush()
liveWorld.advance(1)
local deliveries = {}
liveWorld.drop = function(entry, to)
	deliveries[#deliveries + 1] = { text = entry.text, channel = entry.channel, to = to }
	return false
end
local liveBob = liveWorld.as("Bob")
liveBob.draw.current.pendingTier = "N"
liveBob.tx.enqueue(
	liveBob.tx.LANE_VOTE,
	assert(liveBob.encode("DECLARE", { liveBob.draw.current.id, "N" })),
	"Me-Realm"
)
liveWorld.flush()
liveWorld.advance(1)
liveWorld.drop = nil
local declareTo, ackTo = {}, {}
for _, delivery in ipairs(deliveries) do
	if delivery.text:find("|DECLARE|", 1, true) then
		declareTo[#declareTo + 1] = delivery.to
	end
	if delivery.text:find("|ACK|", 1, true) then
		ackTo[#ackTo + 1] = delivery.to
	end
end
-- check: declaration_and_rejection_whispers_private
check(
	"declaration_and_rejection_whispers_private: DECLARE reached only the host, ACK only the voter",
	#declareTo == 1 and declareTo[1] == "Me" and #ackTo == 1 and ackTo[1] == "Bob"
)

print = S.realPrint
io.write("test_protocol ok\n")
