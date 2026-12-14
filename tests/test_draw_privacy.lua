-- test_draw_privacy.lua -- whisper fallback, rejected declarations, late-joiner privacy,
-- mid-draw cancels (leave/offline/combat), host class holds, secret reads, and unverified flags.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local CHEST = "|cffa335ee|Hitem:19019::::::::60:::::|h[Chestplate]|h|r"

local function group(names, classes)
	local world = W.new(names, names[1])
	for name, class in pairs(classes or {}) do
		world.classes[name] = class
	end
	for _, name in ipairs(names) do
		world.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world.advance(2)
	return world
end

local function stageAndStart(world, item, filter)
	local ns = world.as("Me")
	local staged = assert(ns.lootintake.stage(item or CHEST, filter or { specs = {}, professions = {} }, "note"))
	assert(ns.queue.add(staged))
	local d = assert(ns.drawhost.startQueue())
	world.flush()
	world.advance(1)
	return ns, d
end

S.items[19019] = { class = 4, subclass = 4, equipLoc = "INVTYPE_CHEST", ilvl = 150, req = 60, quality = 4 }
S.items[CHEST] = S.items[19019]

-- Whisper blocked -> single group-channel resend after 5s -> accepted once and acknowledged.
do
	local fw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	stageAndStart(fw, CHEST)
	local groupResends = 0
	-- Drop Bob's initial WHISPER DECLARE, allow group-channel resend and host ACK.
	fw.drop = function(entry, to)
		if entry.channel == "WHISPER" and entry.sender == "Bob-Realm" and entry.text:find("HDM1|DECLARE|", 1, true) then
			return true
		end
		if
			entry.channel == "PARTY"
			and entry.sender == "Bob-Realm"
			and entry.text:find("HDM1|DECLARE|", 1, true)
			and to == "Me"
		then
			groupResends = groupResends + 1
		end
		return false
	end
	local b = fw.as("Bob")
	check("Bob declares with whisper dropped", b.peerstate.declare("N") == true)
	fw.flush()
	fw.advance(4)
	check(
		"facts_whisper_group_fallback: no group resend before 5s",
		groupResends == 0 and fw.as("Me").draw.current.tally["Bob-Realm"] == nil
	)
	fw.advance(1.5)
	check(
		"facts_whisper_group_fallback: single group-channel resend after 5s accepted once",
		groupResends == 1 and fw.as("Me").draw.current.tally["Bob-Realm"] ~= nil
	)
	check("Bob confirmed via ACK after fallback", fw.as("Bob").draw.current.myTier == "N")
	fw.drop = nil
end

-- Rejected declaration returns private ACK naming the failed test and frees voter to declare again.
do
	local rw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	stageAndStart(rw, CHEST, { specs = {}, professions = { "Blacksmithing" } })
	-- Simulate Bob forging a Need declare with empty professions.
	local bobNs = rw.as("Bob")
	local bd = bobNs.draw.current
	local enc = assert(bobNs.factsWire.encode({ classToken = "MAGE", professions = {}, ownedLevel = 0 }))
	local f = { bd.id, "N" }
	for _, v in ipairs(enc) do
		f[#f + 1] = v
	end
	bd.pendingTier = "N"
	bobNs.tx.enqueue(bobNs.tx.LANE_VOTE, assert(bobNs.encode("DECLARE", f)), "Me-Realm")
	rw.flush()
	rw.advance(0.5)
	check(
		"declarations_validate_or_drop: host rejected forged Need",
		rw.as("Me").draw.current.tally["Bob-Realm"] == nil
	)
	check(
		"reported_facts_rechecked: Bob received rejection reason naming the failed test and is freed to declare again",
		bd.myTier == nil and bd.pendingTier == nil and (bd.ackError or ""):find("Blacksmithing", 1, true) ~= nil
	)
	check("Bob can now Roll", rw.as("Bob").peerstate.declare("R") == true)
	rw.flush()
	check("Bob's Roll accepted", rw.as("Bob").draw.current.myTier == "R")
end

-- Late joiner mid-draw receives open draw with ZERO tally rows (blind entry).
do
	local lw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	stageAndStart(lw, CHEST)
	lw.as("Me").peerstate.declare("N")
	lw.flush()
	lw.advance(4)
	local b = lw.as("Bob")
	b.draw.clear()
	b.draw.respondents = {}
	lw.fire("Bob", "GROUP_ROSTER_UPDATE")
	lw.advance(2)
	b = lw.as("Bob")
	check(
		"late joiner receives open draw with NO tally rows",
		b.draw.current and b.draw.current.phase == "open" and next(b.draw.current.tally) == nil
	)
end

-- Leaver mid-draw prunes like a disconnect: the draw stays open for the remaining
-- online respondents (only losing every online respondent keeps the cancel).
local world = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
S.combatNames, S.offlineNames = {}, {}
stageAndStart(world, CHEST)
world.as("Bob").peerstate.declare("N")
world.flush()
world.advance(1)
for i, name in ipairs(world.names) do
	if name == "Cat" then
		table.remove(world.names, i)
		break
	end
end
world.fire("Me", "GROUP_ROSTER_UPDATE")
world.flush()
world.advance(1)
local ns = world.as("Me")
check(
	"leaver pruned without cancelling the open draw",
	ns.draw.current ~= nil and ns.queue.count() == 0 and ns.queue.runState() == "RUNNING"
)
check("leaver leaves the respondent set", ns.draw.respondents["Cat-Realm"] == nil and not (function()
	for _, name in ipairs(ns.draw.respondentNames()) do
		if name == "Cat-Realm" then
			return true
		end
	end
	return false
end)())
check("remaining peer keeps the open draw", world.as("Bob").draw.current ~= nil)

-- Offline mid-draw prunes without cancelling; combat mid-draw cancels to WAITING_COMBAT.
world = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
S.combatNames, S.offlineNames = {}, {}
local _, offlineDraw = stageAndStart(world, CHEST)
world.as("Bob").peerstate.declare("N")
world.flush()
S.offlineNames = { Bob = true }
world.fire("Me", "GROUP_ROSTER_UPDATE")
world.flush()
world.advance(1)
ns = world.as("Me")
check(
	"offline pruned without cancelling open draw",
	ns.draw.current ~= nil and ns.draw.current.id == offlineDraw.id and ns.queue.count() == 0
)
check(
	"disconnected respondent and tally pruned",
	ns.draw.respondents["Bob-Realm"] == nil and ns.draw.current.tally["Bob-Realm"] == nil
)
check("no offline waiting message on start refusal", select(2, ns.drawhost.startQueue()) == "a draw is already open")
-- Expiry seals the pruned draw; a fresh start then ignores the still-offline member.
world.advance(61)
ns = world.as("Me")
check("pruned draw seals on expiry", ns.draw.current == nil)
ns.queue.add(assert(ns.lootintake.stage(CHEST, { specs = {}, professions = {} }, "")))
check("start ignores the offline member", ns.drawhost.startQueue() ~= nil and ns.draw.current ~= nil)
world.flush()
world.advance(1)
S.offlineNames = {}
S.combatNames = { Cat = true }
world.advance(1)
ns = world.as("Me")
check(
	"combat cancels open draw into waiting",
	ns.draw.current == nil and ns.queue.count() == 1 and ns.queue.runState() == "WAITING_COMBAT"
)
check("start locked while in combat", select(2, ns.drawhost.startQueue()):find("waiting on combat", 1, true) ~= nil)
S.combatNames = {}
world.advance(1)
ns = world.as("Me")
check("combat clear auto-restarts the draw", ns.draw.current ~= nil and ns.queue.runState() == "RUNNING")
world.flush()
S.combatNames = {}

-- Host hold: unreadable or sealed roster class is held until readable or dropped at lock.
do
	local hw = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "PRIEST" })
	local hns = stageAndStart(hw, CHEST, { specs = { "Priest:All" }, professions = {} })
	local hd = hns.draw.current
	local realUnitClass = UnitClass
	local function unreadable()
		UnitClass = function(unit)
			if unit == "player" then
				return realUnitClass(unit)
			end
			return nil
		end
	end
	local priestFacts = assert(hns.factsWire.encode({ classToken = "PRIEST", professions = {}, ownedLevel = 0 }))
	local declareFields = { hd.id, "N" }
	for _, v in ipairs(priestFacts) do
		declareFields[#declareFields + 1] = v
	end
	unreadable()
	hns.drawhost.onDeclare("Bob-Realm", declareFields)
	check("unplaceable voter is held, not accepted", hd.tally["Bob-Realm"] == nil)
	hns.drawhost.flushHeld()
	check("still unreadable keeps it held", hd.tally["Bob-Realm"] == nil)
	UnitClass = realUnitClass
	hns.drawhost.flushHeld()
	check("held declaration accepted once class is readable", hd.tally["Bob-Realm"] ~= nil)

	-- Readable class mismatch drops immediately.
	local hw2 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "PRIEST" })
	local ns2 = stageAndStart(hw2, CHEST, { specs = { "Warrior:All" }, professions = {} })
	local d2 = ns2.draw.current
	local df2 = { d2.id, "N" }
	for _, v in ipairs(priestFacts) do
		df2[#df2 + 1] = v
	end
	ns2.drawhost.onDeclare("Bob-Realm", df2)
	ns2.drawhost.flushHeld()
	check("readable class mismatch dropped immediately", d2.tally["Bob-Realm"] == nil)

	-- Still unreadable at lock: dropped without error.
	local hw3 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "PRIEST" })
	local ns3 = stageAndStart(hw3, CHEST, { specs = { "Priest:All" }, professions = {} })
	local d3 = ns3.draw.current
	local df3 = { d3.id, "N" }
	for _, v in ipairs(priestFacts) do
		df3[#df3 + 1] = v
	end
	unreadable()
	ns3.drawhost.onDeclare("Bob-Realm", df3)
	check("held while unreadable", d3.tally["Bob-Realm"] == nil)
	ns3.drawhost.lock()
	UnitClass = realUnitClass
	ns3.drawhost.flushHeld()
	check("held declaration dropped at lock", d3.tally["Bob-Realm"] == nil and d3.phase == "locked")
end

-- Secret-restricted reads fail closed without errors.
do
	local sw = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	local sealed = S.sealed()
	local sns = stageAndStart(sw, CHEST, { specs = { "Mage:Fire" }, professions = {} })
	local realName, realClass = UnitFullName, UnitClass
	UnitClass = function()
		return sealed, sealed
	end
	sns.drawhost.onDeclare("Bob-Realm", { sns.draw.current.id, "G" })
	check(
		"secret_gated_checks_fail_closed: sealed class read holds/drops declaration",
		sns.draw.current.tally["Bob-Realm"] == nil
	)
	UnitClass = realClass
	UnitFullName = function()
		return sealed, "Realm"
	end
	check(
		"sealed names fail closed",
		sns.fullName("party1") == nil and sns.drawhost.accept("Bob-Realm", "N", sns.draw.current.id) == false
	)
	UnitFullName = realName
end

-- Unknown non-roster fact accepted and flagged unverified in CLOSE record.
do
	local uw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	local uns = stageAndStart(uw, CHEST, { specs = {}, professions = { "Blacksmithing" } })
	local ud = uns.draw.current
	local unk = assert(uns.factsWire.encode({ classToken = "MAGE", professions = nil, ownedLevel = 0 }))
	local df = { ud.id, "N" }
	for _, v in ipairs(unk) do
		df[#df + 1] = v
	end
	uns.drawhost.onDeclare("Bob-Realm", df)
	check(
		"unknown_facts_mark_unverified: unknown profession fact accepted and flagged unverified",
		ud.tally["Bob-Realm"] ~= nil and ud.tally["Bob-Realm"].unverified == true
	)
	local encodedRow = uns.draw.encodeRow(ud.tally["Bob-Realm"])
	local decodedRow = uns.draw.decodeRow(encodedRow, 1)
	check("unverified flag round-trips through CLOSE row", decodedRow and decodedRow.unverified == true)
end

-- Host REQFACTS: one nudge per draw after 5s for a respondent whose FACTS whisper
-- dropped; the peer answers once with fresh FACTS and no second nudge follows.
do
	local nw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	local reqCount, droppedFacts = 0, false
	nw.drop = function(entry, to)
		if
			entry.channel == "WHISPER"
			and entry.sender == "Bob-Realm"
			and entry.text:find("HDM1|FACTS|", 1, true)
			and to == "Me"
			and not droppedFacts
		then
			droppedFacts = true
			return true
		end
		if to == "Bob" and entry.sender == "Me-Realm" and entry.text:find("HDM1|REQFACTS|", 1, true) then
			reqCount = reqCount + 1
		end
		return false
	end
	local _, nd = stageAndStart(nw, CHEST)
	nw.advance(6)
	nw.flush()
	local nns = nw.as("Me")
	check(
		"host_reqfacts_single_nudge: exactly one REQFACTS after 5s for dropped FACTS",
		reqCount == 1 and nns.draw.current ~= nil and nns.draw.current.facts["Bob-Realm"] ~= nil
	)
	local bobNs = nw.as("Bob")
	local bobSentBefore = #S.sent
	bobNs.peerstate.onReqFacts("Me-Realm", { nd.id })
	check(
		"host_reqfacts_single_nudge: peer answers REQFACTS only once",
		#S.sent == bobSentBefore and bobNs.draw.current.reqFactsAnswered == true
	)
	nw.advance(6)
	nw.flush()
	check("host_reqfacts_single_nudge: no further REQFACTS for the same draw", reqCount == 1)
	nw.drop = nil
end

-- The once-per-draw flag is load-bearing while the unknown persists: Bob's skill
-- lines never load, so his answered FACTS still report professions unknown and the
-- host must not nudge again.
do
	-- Bob's skill lines must be unloaded from creation: profile reads during the
	-- creation ticks would otherwise resolve his professions as known-empty.
	local nw2 = W.new({ "Me", "Bob", "Cat" }, "Me")
	nw2.classes = { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" }
	nw2.byName.Bob.numSkillLines = 0
	for _, name in ipairs({ "Me", "Bob", "Cat" }) do
		nw2.fire(name, "GROUP_ROSTER_UPDATE")
	end
	nw2.advance(2)
	local reqCount2, droppedFacts2 = 0, false
	nw2.drop = function(entry, to)
		if
			entry.channel == "WHISPER"
			and entry.sender == "Bob-Realm"
			and entry.text:find("HDM1|FACTS|", 1, true)
			and to == "Me"
			and not droppedFacts2
		then
			droppedFacts2 = true
			return true
		end
		if to == "Bob" and entry.sender == "Me-Realm" and entry.text:find("HDM1|REQFACTS|", 1, true) then
			reqCount2 = reqCount2 + 1
		end
		return false
	end
	stageAndStart(nw2, CHEST, { specs = {}, professions = { "Blacksmithing" } })
	nw2.advance(6)
	nw2.flush()
	local nns2 = nw2.as("Me")
	check(
		"host_reqfacts_single_nudge: answered-but-unknown professions do not re-nudge",
		reqCount2 == 1
			and nns2.draw.current.facts["Bob-Realm"] ~= nil
			and nns2.draw.current.facts["Bob-Realm"].latest.professions == nil
	)
	nw2.advance(6)
	nw2.flush()
	check("host_reqfacts_single_nudge: persistent unknown still gets no second nudge", reqCount2 == 1)
	nw2.drop = nil
end

S.realPrint("test_draw_privacy ok")
