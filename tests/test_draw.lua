-- test_draw.lua -- draw lifecycle with private whispers, FACTS/ACK, 5s group fallback,
-- weighted ticket election, seal-time pricing, audit close record, pruning and host holds.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local CHEST = "|cffa335ee|Hitem:19019::::::::60:::::|h[Chestplate]|h|r"
local REAGENT = "|cffa335ee|Hitem:12345::::::::60:::::|h[Reagent]|h|r"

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

-- Open Loot snapshot, cursor and cache-miss staging (no cost field on staged items).
local ns = S.fullLoad()
S.setGroup({ "Alice" })
S.loot = { CHEST, false, CHEST, REAGENT }
ns.lootintake.onLootOpened()
check("coin slot skipped, entries kept", #ns.lootintake.list == 3 and ns.lootintake.list[2].slot == 3)
check("awarded item drops", ns.lootintake.drop(REAGENT) and #ns.lootintake.list == 2)
ns.lootintake.onLootClosed()
check("list clears on close", #ns.lootintake.list == 0)
S.cursor = { kind = "item", id = 19019, link = CHEST }
check("cursor item read", ns.lootintake.cursorItem() == CHEST)
S.cursor = { kind = "spell" }
check("cursor spell ignored", ns.lootintake.cursorItem() == nil)
S.items[REAGENT] = false
local staged, why = ns.lootintake.stage(REAGENT, nil, nil)
check(
	"cache miss never stages blind",
	staged == nil and why:find("not cached", 1, true) and ns.lootintake.unreadable[REAGENT]
)
local ready
ns.lootintake.onReady = function(item)
	ready = item
end
S.items[REAGENT] = { class = 15, subclass = 0, equipLoc = "", ilvl = 1, req = 60 }
S.items[12345] = S.items[REAGENT]
S.fire("GET_ITEM_INFO_RECEIVED", 12345, true)
check(
	"data arrival retries and stages with no cost field",
	ready and ready.itemId == 12345 and ready.cost == nil and ns.lootintake.unreadable[REAGENT] == nil
)

-- Equipment drop fixture: ilvl 150 Chest.
S.items[CHEST] = { equipLoc = "INVTYPE_CHEST", ilvl = 150, req = 60, quality = 4, class = 4, subclass = 4 }
S.items[19019] = S.items[CHEST]
S.items[5001] = { equipLoc = "INVTYPE_CHEST", ilvl = 75, req = 50, quality = 3, class = 4, subclass = 4 }
S.items[5002] = { equipLoc = "INVTYPE_CHEST", ilvl = 150, req = 60, quality = 4, class = 4, subclass = 4 }

-- Queue, blind entry, FACTS replies, private ACK, audit record and seal-time pricing.
local world = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
world.byName.Me.equipment = { [5] = { id = 5001, ilvl = 75 } }
world.byName.Bob.equipment = { [5] = { id = 5002, ilvl = 150 } }
world.byName.Cat.equipment = { [5] = { id = 5001, ilvl = 75 } }

ns = world.as("Me")
-- Pin RNG so u = 101 picks second claimant in byte order (Me-Realm) when S >= 101, else 1.
ns.draw.random = function(_, high)
	return high >= 101 and 101 or 1
end
local first = assert(ns.lootintake.stage(CHEST, { specs = {}, professions = {} }, ""))
assert(ns.queue.add(first))
assert(ns.queue.add(first))
check("duplicates queue separately", ns.queue.count() == 2 and ns.queue.list()[1].uid ~= ns.queue.list()[2].uid)
assert(ns.queue.add(assert(ns.lootintake.stage(REAGENT, nil, ""))))
check("move reorders", ns.queue.move(3, 1) and ns.queue.list()[1].itemId == 12345)
check("bad index refused", select(2, ns.queue.remove(9)) == "no such queue position")

-- Move CHEST back to front for the priced equipment draw test.
assert(ns.queue.move(2, 1))
S.announced = {}
local d = assert(ns.drawhost.startQueue())
-- Open-draw chat line names no cost.
check(
	"open chat line names item and tiers, never a cost",
	S.announced[#S.announced]
		and S.announced[#S.announced].text:find("Need, Greed or Roll", 1, true) ~= nil
		and S.announced[#S.announced].text:find("IP", 1, true) == nil
)
world.flush()
world.advance(1)

ns = world.as("Me")
check("entry leaves the queue as its draw opens", ns.queue.count() == 2 and d.itemId == 19019)
check("start refused while a draw is open", select(2, ns.drawhost.startQueue()) == "a draw is already open")
check("remove refused during an open draw", select(2, ns.queue.remove(1)) == "a draw is open")
check("clear refused during an open draw", select(2, ns.queue.clear()) == "a draw is open")
check("move refused during an open draw", select(2, ns.queue.move(1, 2)) == "a draw is open")
check("add refused during an open draw", select(2, ns.queue.add(first)) == "a draw is open")
check(
	"standings locked during an open draw",
	select(2, ns.mut.adjust("Bob-Realm", 5, "Correction")) == "a draw is open"
)

-- Every peer whispered FACTS automatically on START.
check(
	"host received start FACTS from Bob and Cat plus recorded own",
	d.facts["Me-Realm"] ~= nil
		and d.facts["Bob-Realm"] ~= nil
		and d.facts["Cat-Realm"] ~= nil
		and d.facts["Me-Realm"].start.ownedLevel == 75
		and d.facts["Bob-Realm"].start.ownedLevel == 150
)

-- Peers received START with no cost and no tally rows.
local bob = world.as("Bob")
check(
	"peer holds the draw with no cost",
	bob.draw.current and bob.draw.current.id == d.id and bob.draw.current.cost == nil
)
check("peer is not the host", bob.draw.current.host == false)
check("peer refuses to start", select(2, bob.drawhost.start(first)) == "only the Master Looter can run draws")

-- Host declares locally (no DECLARE message, no tally leaked to peers).
ns = world.as("Me")
S.sent = {}
check("host_declares_locally: host declares locally", ns.peerstate.declare("N") == true)
local sawDeclare, sawTally = false, false
for _, entry in ipairs(S.sent) do
	if entry.text:find("|DECLARE|", 1, true) then
		sawDeclare = true
	end
	if entry.text:find("|TALLY|", 1, true) then
		sawTally = true
	end
end
check("no DECLARE message to itself and no TALLY streamed", not sawDeclare and not sawTally)
check("host cannot declare twice", ns.peerstate.declare("G") == false)
world.flush()
world.advance(1)
check("Bob sees NO tally rows while open", next(world.as("Bob").draw.current.tally) == nil)
check("Cat sees NO tally rows while open", next(world.as("Cat").draw.current.tally) == nil)

-- Bob declares Need by private whisper; Cat never sees Bob's vote; host sends private ACK to Bob.
local sawBobWhisper, sawAckToBob = false, false
world.drop = function(entry, to)
	if entry.channel == "WHISPER" and entry.text:find("HDM1|DECLARE|", 1, true) and to == "Me" then
		sawBobWhisper = true
	end
	if entry.channel == "WHISPER" and entry.text:find("HDM1|ACK|", 1, true) and to == "Bob" then
		sawAckToBob = true
	end
	return false
end
bob = world.as("Bob")
check("Bob sends Need", bob.peerstate.declare("N") == true)
check("Bob myTier stays nil until ACK arrives", bob.draw.current.myTier == nil and bob.draw.current.pendingTier == "N")
check("Bob cannot declare twice while awaiting ACK", bob.peerstate.declare("R") == false)
world.flush()
world.advance(1)
world.drop = nil
check("Bob's DECLARE traveled by WHISPER to host and host answered with WHISPER ACK", sawBobWhisper and sawAckToBob)
check(
	"Bob sets myTier from ACK",
	world.as("Bob").draw.current.myTier == "N" and world.as("Bob").draw.current.pendingTier == nil
)
check(
	"host accepted Bob",
	world.as("Me").draw.current.tally["Bob-Realm"] and world.as("Me").draw.current.tally["Bob-Realm"].tier == "N"
)
check("Cat STILL sees no other votes while open", next(world.as("Cat").draw.current.tally) == nil)

-- Forged, stale, ineligible and duplicate declarations drop (with rejection ACK for ineligible).
ns = world.as("Me")
local before = ns.draw.current.order
ns.drawhost.onDeclare("Mallory-Realm", { d.id, "N" })
check("non-respondent dropped", ns.draw.current.tally["Mallory-Realm"] == nil)
ns.drawhost.onDeclare("Cat-Realm", { "99:99", "N" })
check("stale draw id dropped", ns.draw.current.tally["Cat-Realm"] == nil)
ns.drawhost.onDeclare("Cat-Realm", { d.id, "Z" })
check("unknown tier dropped", ns.draw.current.tally["Cat-Realm"] == nil)
ns.drawhost.onDeclare("Cat-Realm", { d.id, "G" })
check("untagged draw drops Greed declares", ns.draw.current.tally["Cat-Realm"] == nil)
ns.drawhost.onDeclare("Bob-Realm", { d.id, "R" })
check(
	"double_declaration_dropped: duplicate declare keeps the first",
	ns.draw.current.tally["Bob-Realm"].tier == "N" and ns.draw.current.order == before
)

-- Last respondent (Cat) rolls -> unanimity auto-seals!
-- Eligible = 3 (Me, Bob, Cat all have Need open on unrestricted item), Need claimants = 2 (Bob, Me).
-- Winner = Me-Realm (owned 75 vs 150): C = 100*(2-1)/(3-1) = 50, R = 75/150 = 0.5 -> price = 25 IP!
local ipBefore = ns.session.row("Me-Realm", true).ip
local sealedId = d.id
local seenValidate, lastClose = {}, nil
world.drop = function(entry, to)
	if to == "Bob" and entry.text:find("HDM1|VALIDATE|", 1, true) ~= nil then
		seenValidate[#seenValidate + 1] = entry
	end
	if to == "Bob" and entry.text:find("HDM1|CLOSE|", 1, true) ~= nil then
		lastClose = entry
	end
	return false
end
local catRecord
world.as("Cat").on("DRAW_LOCKED", function(locked)
	catRecord = {
		winner = locked.winner,
		tier = locked.winnerTier,
		record = locked.record,
		tally = locked.tally,
	}
end)
local cat = world.as("Cat")
check("Cat rolls", cat.peerstate.declare("R") == true)
world.flush()
world.advance(1)
world.drop = nil
ns = world.as("Me")
check(
	"unanimity auto-seals and opens the next draw",
	ns.draw.current and ns.draw.current.id ~= sealedId and ns.draw.current.phase == "open"
)
check("winner Me charged priced 25 IP at seal", ns.session.row("Me-Realm").ip == ipBefore + 25)
check("queue advanced and still running", ns.queue.count() == 1 and ns.queue.runState() == "RUNNING")
check("seal broadcast one VALIDATE and CLOSE", #seenValidate == 1 and lastClose ~= nil)
check(
	"Cat received CLOSE audit record and can replay winner and price",
	catRecord
		and catRecord.winner == "Me-Realm"
		and catRecord.record.u == 101
		and catRecord.record.S == 200
		and catRecord.record.eligible == 3
		and catRecord.record.claimants == 2
		and catRecord.record.price == 25
		and catRecord.tally["Me-Realm"].owned == 75
		and catRecord.tally["Bob-Realm"].owned == 150
)
local replayedWinner =
	ns.election.replay({ catRecord.tally["Bob-Realm"], catRecord.tally["Me-Realm"] }, catRecord.record.u)
local replayedPrice = ns.cost.price(
	catRecord.record.claimants,
	catRecord.record.eligible,
	catRecord.tally[replayedWinner].owned,
	catRecord.record.itemLevel
)
check(
	"client replay derives identical winner and price",
	replayedWinner == catRecord.winner and replayedPrice == catRecord.record.price
)

local lastAwardLine = S.announced[#S.announced - 1] and S.announced[#S.announced - 1].text or ""
check(
	"award line names Need and 25 IP",
	lastAwardLine:find("wins", 1, true) ~= nil and lastAwardLine:find("with Need (25 IP)", 1, true) ~= nil
)
bob = world.as("Bob")
check("peers cleared to the next draw", bob.draw.current and bob.draw.current.id == ns.draw.current.id)
check("peer applies the charge from row values", bob.session.row("Me-Realm").ip == ipBefore + 25)
check("peer logs the award once", bob.logs.count() == 1)
bob.onAddonMessage(seenValidate[1].prefix, seenValidate[1].text, seenValidate[1].channel, seenValidate[1].sender)
check("duplicate VALIDATE ignored", bob.session.row("Me-Realm").ip == ipBefore + 25 and bob.logs.count() == 1)

-- Second draw (REAGENT): sole Need declarer -> uncontested -> 0 IP -> free need!
ns = world.as("Me")
local secondId = ns.draw.current.id
local bobBefore = ns.session.row("Bob-Realm", true).ip
world.as("Bob").peerstate.declare("N")
world.flush()
world.advance(1)
check("still collecting with votes missing", world.as("Me").draw.current.id == secondId)
world.advance(61)
ns = world.as("Me")
check("expiry seals uncontested Need as free (0 IP)", ns.session.row("Bob-Realm").ip == bobBefore)
check("free need logged", ns.logs.newestFirst()[1].delta == "free need")

-- Empty draw: zero-vote expiry dismisses with no-award line and ends chain.
ns = world.as("Me")
check("last entry open", ns.draw.current ~= nil and ns.queue.count() == 0)
world.advance(61)
check("empty expiry dismisses everywhere", world.as("Me").draw.current == nil and world.as("Bob").draw.current == nil)
check("queue ended", world.as("Me").queue.runState() == "ENDED")
check("no-award announced", S.announced[#S.announced].text:find("No award", 1, true) ~= nil)
check("standings unlock after the chain", world.as("Me").mut.adjust("Bob-Realm", 5, "Correction") ~= nil)

-- Owned-level rules for Need on equipment and non-equipment items.
do
	-- 1. Unknown owned level is held then accepted on a later FACTS reply (and acknowledged privately).
	local ow = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	ow.byName.Me.equipment = { [5] = { id = 5002, ilvl = 150 } }
	ow.byName.Cat.equipment = { [5] = { id = 5001, ilvl = 75 } }
	local ons, od = stageAndStart(ow, CHEST)
	od.facts["Bob-Realm"] = nil
	local unk = assert(ons.factsWire.encode({ classToken = "MAGE", professions = {}, ownedLevel = nil }))
	local declFields = { od.id, "N" }
	for _, v in ipairs(unk) do
		declFields[#declFields + 1] = v
	end
	local bobNs = ow.as("Bob")
	bobNs.draw.current.pendingTier = "N"
	ons = ow.as("Me")
	local ok, why =
		ons.drawhost.accept("Bob-Realm", "N", od.id, { classToken = "MAGE", professions = {}, ownedLevel = nil })
	check("unknown owned level on equipment is held", ok == false and why == "waiting for owned level")
	check("held Need is not in tally yet", od.tally["Bob-Realm"] == nil)
	ow.advance(1)
	check("still held while level remains unknown", od.tally["Bob-Realm"] == nil)
	local known = assert(ons.factsWire.encode({ classToken = "MAGE", professions = {}, ownedLevel = 75 }))
	local factsFields = { od.id }
	for _, v in ipairs(known) do
		factsFields[#factsFields + 1] = v
	end
	ons = ow.as("Me")
	ons.drawhost.onFacts("Bob-Realm", factsFields)
	ow.flush()
	check(
		"later FACTS with owned level releases held Need and sends ACK",
		od.tally["Bob-Realm"] ~= nil and od.tally["Bob-Realm"].owned == 75 and ow.as("Bob").draw.current.myTier == "N"
	)

	-- 2. Owned level that never arrives drops at lock without error.
	local ow2 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	local ons2, od2 = stageAndStart(ow2, CHEST)
	od2.facts["Bob-Realm"] = nil
	local ok2 =
		ons2.drawhost.accept("Bob-Realm", "N", od2.id, { classToken = "MAGE", professions = {}, ownedLevel = nil })
	check("unknown Need held before lock", ok2 == false and od2.tally["Bob-Realm"] == nil)
	ons2.drawhost.lock()
	check("unsettled owned-level Need drops at lock without entering draw", od2.tally["Bob-Realm"] == nil)

	-- 3. Empty slot (owned level 0) is accepted immediately and priced as an empty slot (0 IP).
	local ow3 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	ow3.byName.Me.equipment = { [5] = { id = 5002, ilvl = 150 } }
	ow3.byName.Bob.equipment = {}
	local ons3 = stageAndStart(ow3, CHEST)
	ons3.draw.random = function()
		return 1
	end -- Bob-Realm sorts before Me-Realm
	local bobIpBefore = ons3.session.row("Bob-Realm", true).ip
	ow3.as("Me").peerstate.declare("N")
	ow3.as("Bob").peerstate.declare("N")
	ow3.flush()
	ow3.advance(3)
	ons3 = ow3.as("Me")
	check(
		"empty slot (0) Need accepted and priced at 0 IP (free need)",
		ons3.draw.current == nil
			and ons3.session.row("Bob-Realm").ip == bobIpBefore
			and ons3.logs.newestFirst()[1].delta == "free need"
	)

	-- 4. Non-equipment item needs no owned level and prices as full replacement.
	local ow4 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	local ons4, od4 = stageAndStart(ow4, REAGENT)
	ons4.draw.random = function()
		return 1
	end
	od4.facts["Bob-Realm"] = nil
	local ok4 =
		ons4.drawhost.accept("Bob-Realm", "N", od4.id, { classToken = "MAGE", professions = {}, ownedLevel = nil })
	check("non-equipment Need accepted without owned level", ok4 == true and od4.tally["Bob-Realm"] ~= nil)
	ow4.as("Me").peerstate.declare("N")
	ow4.flush()
	ow4.advance(3)
	ons4 = ow4.as("Me")
	check(
		"contested non-equipment Need prices as full replacement (100 IP)",
		ons4.draw.current == nil and ons4.session.row("Bob-Realm").ip == 100
	)

	-- 5. Unknown winner level at seal is priced as an equal item (100 IP), never free.
	local ow5 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	ow5.byName.Me.equipment = { [5] = { id = 5002, ilvl = 150 } }
	local ons5, od5 = stageAndStart(ow5, CHEST)
	ons5.draw.random = function()
		return 1
	end
	ons5.draw.addRow({ voter = "Bob-Realm", tier = "N", tickets = 100, order = 1 })
	ons5.draw.addRow({ voter = "Me-Realm", tier = "N", tickets = 100, order = 2 })
	od5.facts["Bob-Realm"] = nil
	local res5, rec5 = ons5.drawseal.resolve(od5)
	check(
		"unknown winner level at seal prices as equal item (100 IP), never 0",
		res5.winner == "Bob-Realm" and rec5.price == 100
	)
end

-- Award-before-close ordering and refused-award cancellation.
do
	-- 1. Close follows a recorded award: ledger holds the award entry before CLOSE and VALIDATE leave host.
	local aw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	aw.byName.Me.equipment = { [5] = { id = 5001, ilvl = 75 } }
	aw.byName.Bob.equipment = { [5] = { id = 5002, ilvl = 150 } }
	aw.byName.Cat.equipment = { [5] = { id = 5001, ilvl = 75 } }
	local ans = stageAndStart(aw, CHEST)
	ans.draw.random = function()
		return 1
	end -- elects Bob-Realm
	aw.as("Me").peerstate.declare("N")
	aw.as("Bob").peerstate.declare("N")
	aw.as("Cat").peerstate.declare("X")
	aw.flush()
	ans = aw.as("Me")
	local steps, logsAtClose = {}, nil
	local origAward = ans.mut.award
	ans.mut.award = function(...)
		local res, why = origAward(...)
		steps[#steps + 1] = "award"
		return res, why
	end
	local origEnqueue = ans.tx.enqueueAll
	ans.tx.enqueueAll = function(lane, msgs)
		for _, text in ipairs(msgs or {}) do
			if text:find("|CLOSE|", 1, true) then
				steps[#steps + 1] = "close"
				logsAtClose = ans.logs.count()
			elseif text:find("|VALIDATE|", 1, true) then
				steps[#steps + 1] = "validate"
			end
		end
		return origEnqueue(lane, msgs)
	end
	aw.advance(3)
	ans.mut.award = origAward
	ans.tx.enqueueAll = origEnqueue
	check(
		"award recorded before CLOSE and VALIDATE broadcast",
		steps[1] == "award" and steps[2] == "close" and steps[3] == "validate" and logsAtClose == 1
	)

	-- 2. Refused award cancels draw before any CLOSE, re-queues item at front, and stops queue.
	local rw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	rw.byName.Me.equipment = { [5] = { id = 5001, ilvl = 75 } }
	rw.byName.Bob.equipment = { [5] = { id = 5002, ilvl = 150 } }
	rw.byName.Cat.equipment = { [5] = { id = 5001, ilvl = 75 } }
	local rns = stageAndStart(rw, CHEST)
	rw.as("Bob").peerstate.declare("N")
	rw.flush()
	local peerSawClose = false
	rw.drop = function(entry, to)
		if to ~= "Me" and entry.text:find("|CLOSE|", 1, true) then
			peerSawClose = true
		end
		return false
	end
	rns = rw.as("Me")
	-- Drop ML authority right before lock so ns.mut.award refuses cleanly.
	S.lootMethod = { 0, 0, nil }
	S.announced = {}
	local locked = rns.drawhost.lock()
	rw.flush()
	rw.drop = nil
	check("refused award returns false and sends no CLOSE to peers", locked == false and not peerSawClose)
	check(
		"refused award re-queues item at front and stops queue",
		rns.draw.current == nil
			and rns.queue.count() == 1
			and rns.queue.list()[1].itemId == 19019
			and rns.queue.runState() == "STOPPED"
	)
	check(
		"refused award cancel announces the refusal reason",
		S.announced[#S.announced] and S.announced[#S.announced].text:find("award refused", 1, true) ~= nil
	)
end

-- Duplicate DECLARE with a different tier re-ACKs the recorded tier and reconverges peer UI.
do
	local dw = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	dw.byName.Me.equipment = { [5] = { id = 5001, ilvl = 75 } }
	dw.byName.Bob.equipment = { [5] = { id = 5002, ilvl = 150 } }
	local dns, dd = stageAndStart(dw, CHEST)
	dw.as("Bob").peerstate.declare("N")
	dw.flush()
	check("Bob initially recorded as Need", dns.draw.current.tally["Bob-Realm"].tier == "N")
	-- Simulate peer locally holding a stale/mismatched pendingTier (e.g. lost ACK + retry).
	local bobNs = dw.as("Bob")
	bobNs.draw.current.myTier = nil
	bobNs.draw.current.pendingTier = "R"
	bobNs.draw.current.declaredAt = S.clock
	local enc = assert(bobNs.factsWire.encode({ classToken = "MAGE", professions = {}, ownedLevel = 150 }))
	local df = { dd.id, "R" }
	for _, v in ipairs(enc) do
		df[#df + 1] = v
	end
	bobNs.tx.enqueue(bobNs.tx.LANE_VOTE, assert(bobNs.encode("DECLARE", df)), "Me-Realm")
	dw.flush()
	check(
		"host keeps Need and re-ACKs recorded tier N to reconverge Bob",
		dw.as("Me").draw.current.tally["Bob-Realm"].tier == "N"
			and dw.as("Bob").draw.current.myTier == "N"
			and dw.as("Bob").draw.current.pendingTier == nil
	)
end

-- Automatic LOOT_OPENED intake: threshold filter, corpse dedup, cache-miss retry and
-- mid-draw buffering (engine side; the revamped Create surface consumes this in wave 2).
local EPIC_A = "|cffa335ee|Hitem:20001::::::::60:::::|h[Epic A]|h|r"
local EPIC_B = "|cffa335ee|Hitem:20002::::::::60:::::|h[Epic B]|h|r"
local COMMON_C = "|cff9d9d9d|Hitem:20003::::::::60:::::|h[Common C]|h|r"
local RARE_MISS = "|cff0070dd|Hitem:20004::::::::60:::::|h[Rare Miss]|h|r"
local EPIC_C = "|cffa335ee|Hitem:20005::::::::60:::::|h[Epic C]|h|r"
S.items[EPIC_A] = { name = "Epic A", quality = 4, equipLoc = "", ilvl = 80, req = 60, class = 15, subclass = 0 }
S.items[20001] = S.items[EPIC_A]
S.items[EPIC_B] = { name = "Epic B", quality = 5, equipLoc = "", ilvl = 80, req = 60, class = 15, subclass = 0 }
S.items[20002] = S.items[EPIC_B]
S.items[COMMON_C] = { name = "Common C", quality = 1, equipLoc = "", ilvl = 10, req = 60, class = 15, subclass = 0 }
S.items[20003] = S.items[COMMON_C]
S.items[EPIC_C] = { name = "Epic C", quality = 4, equipLoc = "", ilvl = 80, req = 60, class = 15, subclass = 0 }
S.items[20005] = S.items[EPIC_C]
local function resetLootWorld()
	S.combat, S.sealedCombat = false, false
	S.combatNames, S.offlineNames = {}, {}
	S.lootThreshold, S.lootQualities, S.lootSources, S.lootTypes = 3, {}, {}, {}
	S.lootSourceAvailable = nil
end

do
	resetLootWorld()
	local lw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	S.loot = { EPIC_A, false, EPIC_B, COMMON_C }
	S.lootQualities = { 4, 0, 5, 1 }
	S.lootSources = { "corpse-1", "coin", "corpse-1", "corpse-1" }
	local lns = lw.as("Me")
	lns.lootintake.onLootOpened()
	check(
		"loot_opened_threshold_opens_preview: only at-threshold item drops populate the roll list and open Create",
		lns.queue.count() == 2
			and lns.queue.list()[1].itemId == 20001
			and lns.queue.list()[2].itemId == 20002
			and lns.queue.list()[1].filter ~= nil
			and lns.tool.window ~= nil
			and lns.tool.window:IsShown()
			and lns.tool.active == "create"
	)
	-- Layer 2: queue.move preserves the queued multiset.
	assert(lns.queue.move(2, 1))
	check("queue move preserves the multiset", lns.queue.list()[1].itemId == 20002 and lns.queue.count() == 2)
	assert(lns.queue.move(2, 1))
	-- Re-opening the same corpse dedups by source fingerprint and never re-opens the preview.
	lns.tool.window:Hide()
	lns.lootintake.onLootOpened()
	lns.lootintake.onLootOpened()
	check(
		"corpse_reopen_deduped: reopening the same corpse adds nothing and does not re-pop the preview",
		lns.queue.count() == 2 and not lns.tool.window:IsShown()
	)
end

do
	resetLootWorld()
	S.items[RARE_MISS] = false
	S.items[20004] = false
	local mw = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	S.loot = { RARE_MISS, EPIC_A }
	S.lootQualities = { 3, 4 }
	S.lootSources = { "corpse-miss", "corpse-miss" }
	local mns = mw.as("Me")
	mns.lootintake.onLootOpened()
	check(
		"cache miss never stages blind",
		mns.queue.count() == 1 and mns.queue.list()[1].itemId == 20001 and mns.lootintake.pending[20004] ~= nil
	)
	S.items[RARE_MISS] =
		{ name = "Rare Miss", quality = 3, equipLoc = "", ilvl = 60, req = 60, class = 15, subclass = 0 }
	S.items[20004] = S.items[RARE_MISS]
	mns.lootintake.onItemInfo(20004, true)
	check(
		"cache_miss_retries_into_preview: item data arrival resolves the filter and appends without staging blind",
		mns.queue.count() == 2 and mns.queue.list()[2].itemId == 20004 and mns.queue.list()[2].filter ~= nil
	)
end

do
	resetLootWorld()
	local bw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	local bns = bw.as("Me")
	assert(bns.queue.add(assert(bns.lootintake.stage(CHEST, { specs = {}, professions = {} }, ""))))
	assert(bns.queue.add(assert(bns.lootintake.stage(EPIC_A, { specs = {}, professions = {} }, ""))))
	local firstDraw = assert(bns.drawhost.startQueue())
	bw.flush()
	bw.advance(1)
	S.loot = { EPIC_B, EPIC_C }
	S.lootQualities = { 5, 4 }
	S.lootSources = { "corpse-2", "corpse-2" }
	bns = bw.as("Me")
	bns.lootintake.onLootOpened()
	check(
		"mid-draw loot buffers unseen drops without mutating the frozen queue",
		#bns.lootintake.buffered == 2 and bns.queue.count() == 1 and bns.draw.current.id == firstDraw.id
	)
	bw.advance(61)
	bns = bw.as("Me")
	check(
		"buffered drops stay buffered while the chain still has queued items",
		#bns.lootintake.buffered == 2 and bns.draw.current ~= nil and bns.draw.current.id ~= firstDraw.id
	)
	bw.advance(61)
	bns = bw.as("Me")
	check(
		"mid_draw_loot_buffers_then_previews: chain end flushes buffered drops into the roll list and opens Create",
		bns.draw.current == nil
			and #bns.lootintake.buffered == 0
			and bns.queue.count() == 2
			and bns.queue.list()[1].itemId == 20002
			and bns.queue.list()[2].itemId == 20005
			and bns.queue.runState() == "STOPPED"
			and bns.tool.window:IsShown()
			and bns.tool.active == "create"
	)
	-- Layer 2: flushed drops equal the unseen eligible set, and flushing again is a no-op.
	check(
		"flushBuffer is idempotent on an empty buffer",
		bns.lootintake.flushBuffer() == false and bns.queue.count() == 2
	)
end

do
	resetLootWorld()
	local ow = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	S.offlineNames = { Cat = true }
	local ons = ow.as("Me")
	assert(ons.queue.add(assert(ons.lootintake.stage(EPIC_A, { specs = {}, professions = {} }, ""))))
	local od, owhy = ons.drawhost.startQueue()
	ow.flush()
	ow.advance(1)
	ons = ow.as("Me")
	local catListed = false
	for _, name in ipairs(ons.draw.respondentNames()) do
		if name == "Cat-Realm" then
			catListed = true
		end
	end
	check(
		"start_ignores_offline_member: start succeeds with an offline member excluded from respondents",
		od ~= nil and owhy == nil and ons.draw.current ~= nil and not catListed
	)
	S.offlineNames = {}
end

do
	resetLootWorld()
	local dw2 = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	local dns, dd = stageAndStart(dw2, CHEST)
	dw2.as("Cat").peerstate.declare("R")
	dw2.flush()
	check("Cat tally recorded before disconnect", dw2.as("Me").draw.current.tally["Cat-Realm"] ~= nil)
	S.offlineNames = { Cat = true }
	dw2.fire("Me", "GROUP_ROSTER_UPDATE")
	dw2.flush()
	dns = dw2.as("Me")
	check(
		"disconnect_prunes_without_cancel: draw stays open, offline respondent and tally pruned",
		dns.draw.current ~= nil
			and dns.draw.current.id == dd.id
			and dns.draw.respondents["Cat-Realm"] == nil
			and dns.draw.current.tally["Cat-Realm"] == nil
			and #dns.draw.respondentNames() == 2
	)
	-- Layer 2: quorum recounts over the remaining online respondents only, so Me+Bob seal it.
	dw2.as("Me").peerstate.declare("R")
	dw2.as("Bob").peerstate.declare("R")
	dw2.flush()
	dw2.advance(3)
	check("quorum recount seals over remaining respondents", dw2.as("Me").draw.current == nil)
	S.offlineNames = {}
end

do
	resetLootWorld()
	local vw = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	local vns = vw.as("Me")
	local dup = assert(vns.lootintake.stage(EPIC_A, { specs = {}, professions = {} }, ""))
	assert(vns.queue.add(dup))
	assert(vns.queue.add(dup))
	local first = assert(vns.actions.start())
	check(
		"validate_and_roll_runs_chain: first entry opens a 60s draw immediately and leaves the queue",
		first.duration == 60 and vns.draw.current.id == first.id and vns.queue.count() == 1
	)
	vw.flush()
	vw.as("Me").peerstate.declare("R")
	vw.as("Bob").peerstate.declare("R")
	vw.flush()
	vw.advance(3)
	vns = vw.as("Me")
	local secondId = vns.draw.current and vns.draw.current.id or nil
	check(
		"chain auto-advances to the second entry after the first seals",
		secondId ~= nil and secondId ~= first.id and vns.queue.count() == 0
	)
	vw.as("Me").peerstate.declare("R")
	vw.as("Bob").peerstate.declare("R")
	vw.flush()
	vw.advance(3)
	vns = vw.as("Me")
	check(
		"duplicate_items_draw_independently: both copies run as independent sequential draws",
		vns.draw.current == nil and vns.queue.count() == 0 and vns.queue.runState() == "ENDED"
	)
end

-- Duplicate uncached drops in ONE corpse: pending holds one waiting occurrence per drop
-- slot (same itemId), and the single GET_ITEM_INFO_RECEIVED drains ALL of them in order.
local DUP_MISS = "|cffa335ee|Hitem:20006::::::::60:::::|h[Dup Miss]|h|r"
local MIX_A = "|cff0070dd|Hitem:20007::::::::60:::::|h[Mix A]|h|r"
local MIX_B = "|cff0070dd|Hitem:20008::::::::60:::::|h[Mix B]|h|r"
S.items[DUP_MISS], S.items[20006] = false, false
S.items[MIX_A], S.items[20007] = false, false
S.items[MIX_B], S.items[20008] = false, false

do
	resetLootWorld()
	local dw3 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	S.loot = { DUP_MISS, DUP_MISS }
	S.lootQualities = { 4, 4 }
	S.lootSources = { "corpse-dup", "corpse-dup" }
	local dns3 = dw3.as("Me")
	dns3.lootintake.onLootOpened()
	local waiting = dns3.lootintake.pending[20006]
	check(
		"duplicate uncached drops each wait: pending holds one occurrence per drop slot and nothing stages blind",
		dns3.queue.count() == 0 and waiting ~= nil and #waiting == 2
	)
	-- Re-opening the same corpse while still pending must not multiply occurrences.
	dns3.lootintake.onLootOpened()
	check(
		"corpse_reopen_deduped_pending: reopen while pending adds no occurrence",
		dns3.queue.count() == 0 and #dns3.lootintake.pending[20006] == 2
	)
	S.items[DUP_MISS] = { name = "Dup Miss", quality = 4, equipLoc = "", ilvl = 60, req = 60, class = 15, subclass = 0 }
	S.items[20006] = S.items[DUP_MISS]
	dns3.lootintake.onItemInfo(20006, true)
	local queued = dns3.queue.list()
	check(
		"duplicate_uncached_drops_both_stage: both copies enter the roll list in order after one info arrival",
		dns3.queue.count() == 2
			and queued[1].itemId == 20006
			and queued[2].itemId == 20006
			and queued[1].uid ~= queued[2].uid
			and dns3.lootintake.pending[20006] == nil
	)
	-- Layer 2: staged count equals eligible unseen count, and a repeat arrival is a no-op.
	dns3.lootintake.onItemInfo(20006, true)
	check("staged count equals eligible unseen count regardless of repeat arrival", dns3.queue.count() == 2)
	dns3.lootintake.onLootOpened()
	check("reopen_after_drain_deduped: reopen after drain adds nothing", dns3.queue.count() == 2)
end

do
	resetLootWorld()
	local mw2 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	S.loot = { MIX_A, EPIC_A, MIX_B }
	S.lootQualities = { 3, 4, 3 }
	S.lootSources = { "corpse-mix", "corpse-mix", "corpse-mix" }
	local mns2 = mw2.as("Me")
	mns2.lootintake.onLootOpened()
	check(
		"one cached + one uncached mix: cached stages now, uncached copies wait per id",
		mns2.queue.count() == 1
			and mns2.queue.list()[1].itemId == 20001
			and #mns2.lootintake.pending[20007] == 1
			and #mns2.lootintake.pending[20008] == 1
	)
	S.items[MIX_A] = { name = "Mix A", quality = 3, equipLoc = "", ilvl = 60, req = 60, class = 15, subclass = 0 }
	S.items[20007] = S.items[MIX_A]
	S.items[MIX_B] = { name = "Mix B", quality = 3, equipLoc = "", ilvl = 60, req = 60, class = 15, subclass = 0 }
	S.items[20008] = S.items[MIX_B]
	-- Arrival order reversed (B before A): staged count still equals the eligible unseen set.
	mns2.lootintake.onItemInfo(20008, true)
	mns2.lootintake.onItemInfo(20007, true)
	local stagedIds = {}
	for _, entry in ipairs(mns2.queue.list()) do
		stagedIds[entry.itemId] = (stagedIds[entry.itemId] or 0) + 1
	end
	check(
		"staged_count_eq_eligible_unseen_regardless_of_arrival_order: reversed cache arrivals stage every eligible drop once",
		mns2.queue.count() == 3
			and mns2.queue.list()[1].itemId == 20001
			and stagedIds[20007] == 1
			and stagedIds[20008] == 1
			and mns2.lootintake.pending[20007] == nil
			and mns2.lootintake.pending[20008] == nil
	)
end

do
	resetLootWorld()
	S.items[DUP_MISS], S.items[20006] = false, false
	local bw2 = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	local bns2 = bw2.as("Me")
	assert(bns2.queue.add(assert(bns2.lootintake.stage(CHEST, { specs = {}, professions = {} }, ""))))
	assert(bns2.queue.add(assert(bns2.lootintake.stage(EPIC_A, { specs = {}, professions = {} }, ""))))
	local firstDraw2 = assert(bns2.drawhost.startQueue())
	bw2.flush()
	bw2.advance(1)
	S.loot = { DUP_MISS, DUP_MISS }
	S.lootQualities = { 4, 4 }
	S.lootSources = { "corpse-buffered-dup", "corpse-buffered-dup" }
	bns2 = bw2.as("Me")
	bns2.lootintake.onLootOpened()
	check(
		"mid-draw duplicate uncached drops wait as two occurrences without touching the frozen queue",
		bns2.queue.count() == 1 and #bns2.lootintake.buffered == 0 and #bns2.lootintake.pending[20006] == 2
	)
	S.items[DUP_MISS] = { name = "Dup Miss", quality = 4, equipLoc = "", ilvl = 60, req = 60, class = 15, subclass = 0 }
	S.items[20006] = S.items[DUP_MISS]
	bns2.lootintake.onItemInfo(20006, true)
	check(
		"drained duplicates route to the buffer while a draw is open",
		#bns2.lootintake.buffered == 2 and bns2.lootintake.buffered[1].itemId == 20006 and bns2.queue.count() == 1
	)
	bw2.advance(61)
	bw2.advance(61)
	bns2 = bw2.as("Me")
	check(
		"buffered duplicates flush as two independent roll entries at chain end",
		bns2.draw.current == nil
			and firstDraw2.id ~= nil
			and #bns2.lootintake.buffered == 0
			and bns2.queue.count() == 2
			and bns2.queue.list()[1].itemId == 20006
			and bns2.queue.list()[2].itemId == 20006
			and bns2.queue.list()[1].uid ~= bns2.queue.list()[2].uid
	)
end

S.lootThreshold = 1
S.lootQualities, S.lootSources, S.lootTypes = {}, {}, {}
S.realPrint("test_draw ok")
