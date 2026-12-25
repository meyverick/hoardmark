-- test_draw.lua -- draw lifecycle with private whispers, ACK, 5s group fallback,
-- lowest-counter election, seal charging one Need point, audit close record, pruning and host holds.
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

-- Queue, blind entry, private ACK, audit record and seal-time pricing.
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

-- Move CHEST back to front for the equipment draw test.
assert(ns.queue.move(2, 1))
S.announced = {}
local d = assert(ns.drawhost.startQueue())
-- Open-draw chat line names no cost.
-- check: open_line_names_tiers_and_names_no_cost
check(
	"open_line_names_tiers_and_names_no_cost: open chat line names item and tiers, never a cost",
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

-- The host holds every member's library snapshot from START (no FACTS traffic).
check(
	"host holds library snapshots for Bob and Cat plus recorded own",
	d.facts["Me-Realm"] ~= nil
		and ns.facts.snapshot("Bob-Realm").class == "MAGE"
		and ns.facts.snapshot("Cat-Realm").class == "PRIEST"
)

-- Peers received START with no cost and no tally rows.
local bob = world.as("Bob")
check(
	"peer holds the draw with no cost",
	bob.draw.current and bob.draw.current.id == d.id and bob.draw.current.cost == nil
)
check("peer is not the host", bob.draw.current.host == false)
check("peer refuses to start", select(2, bob.drawhost.start(first)) == "only the Master Looter can run draws")

-- Host declares locally (no DECLARE message to itself; the vote goes public in VOTE).
ns = world.as("Me")
S.sent = {}
-- check: host_declares_locally
check("host_declares_locally: host declares locally through the same checks", ns.peerstate.declare("N") == true)
local sawDeclare = false
for _, entry in ipairs(S.sent) do
	if entry.text:find("|DECLARE|", 1, true) then
		sawDeclare = true
	end
end
check(
	"no DECLARE message to itself; acceptance recorded for the public VOTE broadcast",
	not sawDeclare and ns.draw.current.voteRevision >= 1 and ns.voters.voteOf(ns.draw.current.roster, "Me-Realm") == "n"
)
-- check: second_declaration_refused_first_stands
check("second_declaration_refused_first_stands: host cannot declare twice", ns.peerstate.declare("G") == false)
world.flush()
world.advance(1)
check(
	"peers see the frozen roster and the host vote while open",
	world.as("Bob").draw.current.roster ~= nil
		and world.as("Bob").voters.voteOf(world.as("Bob").draw.current.roster, "Me-Realm") == "n"
		and world.as("Bob").draw.current.tally["Me-Realm"] ~= nil
		and world.as("Cat").draw.current.tally["Me-Realm"] ~= nil
)

-- Bob declares Need by private whisper; the host broadcasts the accepted vote publicly
-- (VOTE on the group channel) and sends Bob no ACK.
local sawBobWhisper, sawAckToBob, sawVoteGroup = false, false, false
world.drop = function(entry, to)
	if entry.channel == "WHISPER" and entry.text:find("HDM2|DECLARE|", 1, true) and to == "Me" then
		sawBobWhisper = true
	end
	if entry.channel == "WHISPER" and entry.text:find("HDM2|ACK|", 1, true) and to == "Bob" then
		sawAckToBob = true
	end
	if entry.channel ~= "WHISPER" and entry.text:find("HDM2|VOTE|", 1, true) then
		sawVoteGroup = true
	end
	return false
end
bob = world.as("Bob")
check("Bob sends Need", bob.peerstate.declare("N") == true)
check(
	"Bob myTier stays nil until his vote appears in VOTE",
	bob.draw.current.myTier == nil and bob.draw.current.pendingTier == "N"
)
check("Bob cannot declare twice while awaiting the vote list", bob.peerstate.declare("R") == false)
world.flush()
world.advance(2) -- coalesced vote broadcast trails by at most one second
world.drop = nil
check(
	"Bob's DECLARE traveled by WHISPER to host; no ACK, acceptance broadcast on the group channel",
	sawBobWhisper and not sawAckToBob and sawVoteGroup
)
check(
	"Bob sets myTier from the public VOTE",
	world.as("Bob").draw.current.myTier == "N" and world.as("Bob").draw.current.pendingTier == nil
)
check(
	"host accepted Bob",
	world.as("Me").draw.current.tally["Bob-Realm"] and world.as("Me").draw.current.tally["Bob-Realm"].tier == "N"
)
check(
	"Cat sees Bob's public vote while open",
	world.as("Cat").draw.current.tally["Bob-Realm"] ~= nil
		and world.as("Cat").voters.voteOf(world.as("Cat").draw.current.roster, "Bob-Realm") == "n"
)

-- Forged, stale, ineligible and duplicate declarations drop (definite failures
-- get a private rejection ACK; forged/duplicate ones change nothing).
-- check: forged_duplicate_late_ineligible_dropped
ns = world.as("Me")
local before = ns.draw.current.order
ns.drawhost.onDeclare("Mallory-Realm", { d.id, "N" })
check("non-member dropped", ns.draw.current.tally["Mallory-Realm"] == nil)
ns.drawhost.onDeclare("Cat-Realm", { "99:99", "N" })
check("stale draw id dropped", ns.draw.current.tally["Cat-Realm"] == nil)
ns.drawhost.onDeclare("Cat-Realm", { d.id, "Z" })
check("unknown tier dropped", ns.draw.current.tally["Cat-Realm"] == nil)
ns.drawhost.onDeclare("Cat-Realm", { d.id, "G" })
check("untagged draw drops Greed declares", ns.draw.current.tally["Cat-Realm"] == nil)
ns.drawhost.onDeclare("Bob-Realm", { d.id, "R" })
-- check: double_declaration_dropped
check(
	"forged_duplicate_late_ineligible_dropped + double_declaration_dropped: duplicate keeps the first vote",
	ns.draw.current.tally["Bob-Realm"].tier == "N" and ns.draw.current.order == before
)

-- Last respondent (Cat) rolls -> unanimity auto-seals!
-- Need voters Me and Bob both hold counter 0 before the draw, so the tied pool is
-- [Bob-Realm, Me-Realm] in name order and the published pick u=2 elects Me-Realm.
local needBefore = ns.session.row("Me-Realm", true).need
local sealedId = d.id
local seenValidate, lastClose = {}, nil
world.drop = function(entry, to)
	if to == "Bob" and entry.text:find("HDM2|VALIDATE|", 1, true) ~= nil then
		seenValidate[#seenValidate + 1] = entry
	end
	if to == "Bob" and entry.text:find("HDM2|CLOSE|", 1, true) ~= nil then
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
ns.draw.random = function()
	return 2
end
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
-- check: lock_seals_and_advances
check(
	"lock_seals_and_advances: winner charged one Need point at seal and the next draw opens unpressed",
	ns.session.row("Me-Realm").need == needBefore + 1
)
check("queue advanced and still running", ns.queue.count() == 1 and ns.queue.runState() == "RUNNING")
check("seal broadcast one VALIDATE and CLOSE", #seenValidate == 1 and lastClose ~= nil)
-- check: peers_display_published_winner
check(
	"peers_display_published_winner: Cat received the CLOSE record and shows the published winner",
	catRecord
		and catRecord.winner == "Me-Realm"
		and catRecord.record.u == 2
		and catRecord.record.tiedN == 2
		and catRecord.record.need == 2
		and catRecord.record.greed == 0
		and catRecord.record.roll == 1
		and catRecord.record.price == nil
		and catRecord.tally["Me-Realm"].need == 0
		and catRecord.tally["Bob-Realm"].need == 0
		and catRecord.tally["Me-Realm"].owned == nil
)
-- check: close_record_carries_counters_before
local replayedWinner =
	ns.election.replay({ catRecord.tally["Bob-Realm"], catRecord.tally["Me-Realm"] }, catRecord.record.u)
check(
	"close_record_carries_counters_before: replay from the before-counters derives the published winner",
	replayedWinner == catRecord.winner
)

local lastAwardLine = S.announced[#S.announced - 1] and S.announced[#S.announced - 1].text or ""
-- check: award_lines_name_tier_and_point
check(
	"award_lines_name_tier_and_point: award line names the Need win and its one point",
	lastAwardLine:find("wins", 1, true) ~= nil and lastAwardLine:find("with Need (1 Need point)", 1, true) ~= nil
)
world.advance(3) -- paced lanes drain the CLOSE/START chunks to the peers
bob = world.as("Bob")
check("peers cleared to the next draw", bob.draw.current and bob.draw.current.id == ns.draw.current.id)
-- check: seal_applied_exactly_once_by_peers
check(
	"seal_applied_exactly_once_by_peers: peer applies the charge from row values",
	bob.session.row("Me-Realm").need == needBefore + 1
)
check("peer logs the award once", bob.logs.count() == 1)
bob.onAddonMessage(seenValidate[1].prefix, seenValidate[1].text, seenValidate[1].channel, seenValidate[1].sender)
check("duplicate VALIDATE ignored", bob.session.row("Me-Realm").need == needBefore + 1 and bob.logs.count() == 1)
local gapReqStates = 0
local previousDrop = world.drop
world.drop = function(entry, to)
	if to == "Bob" and entry.sender == "Bob-Realm" and entry.text:find("|REQSTATE|", 1, true) then
		gapReqStates = gapReqStates + 1
	end
	return previousDrop ~= nil and previousDrop(entry, to) or false
end
bob.mutwire.onValidate("Me-Realm", {
	"gap:d",
	tostring(bob.session.epoch()),
	tostring(bob.session.seq() + 5),
	"Ghost-Realm",
	"N",
	"1",
	"1",
	"0",
	"Me-Realm",
	"",
})
world.flush()
world.drop = previousDrop
check("sequence gap on VALIDATE sends exactly one REQSTATE", gapReqStates == 1)

-- Second draw (REAGENT): sole Need declarer -> uncontested -> still charges one point.
ns = world.as("Me")
local secondId = ns.draw.current.id
local bobBefore = ns.session.row("Bob-Realm", true).need
ns.draw.random = function()
	return 1
end
world.as("Bob").peerstate.declare("N")
world.flush()
world.advance(1)
check("still collecting with votes missing", world.as("Me").draw.current.id == secondId)
world.advance(61)
ns = world.as("Me")
check("expiry seals uncontested Need charging one point", ns.session.row("Bob-Realm").need == bobBefore + 1)
check("the one point logged", ns.logs.newestFirst()[1].delta == "+1 Need")

-- Empty draw: zero-vote expiry dismisses with no-award line and ends chain.
ns = world.as("Me")
check("last entry open", ns.draw.current ~= nil and ns.queue.count() == 0)
local emptyNeedBefore = ns.session.row("Me-Realm", true).need + ns.session.row("Bob-Realm", true).need
world.advance(61)
ns = world.as("Me")
-- check: winnerless_lock_charges_nothing
check(
	"winnerless_lock_charges_nothing: empty expiry dismisses everywhere and charges nothing",
	world.as("Me").draw.current == nil
		and world.as("Bob").draw.current == nil
		and ns.session.row("Me-Realm").need + ns.session.row("Bob-Realm").need == emptyNeedBefore
)
check("queue ended", world.as("Me").queue.runState() == "ENDED")
check("no-award announced", S.announced[#S.announced].text:find("No award", 1, true) ~= nil)
check("standings unlock after the chain", world.as("Me").mut.adjust("Bob-Realm", 5, "Correction") ~= nil)

-- No owned level gates or prices Need any more: equipment and non-equipment Need
-- declarations are accepted without one, and every Need win charges exactly one.
do
	-- 1. Unknown owned level no longer holds a Need declaration on equipment.
	local ow = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	local ons, od = stageAndStart(ow, CHEST)
	od.facts["Bob-Realm"] = nil
	local bobNs = ow.as("Bob")
	bobNs.draw.current.pendingTier = "N"
	ons = ow.as("Me")
	local ok = ons.drawhost.accept("Bob-Realm", "N", od.id)
	check(
		"unknown owned level no longer holds Need on equipment",
		ok == true and od.tally["Bob-Realm"] ~= nil and od.tally["Bob-Realm"].tier == "N"
	)
	check(
		"tally row carries the counter before the draw, no owned level",
		od.tally["Bob-Realm"].need == 0 and od.tally["Bob-Realm"].owned == nil
	)

	-- 2. A Need accepted without an owned level seals normally at lock, charged one.
	local ow2 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	local ons2, od2 = stageAndStart(ow2, CHEST)
	od2.facts["Bob-Realm"] = nil
	local ok2 = ons2.drawhost.accept("Bob-Realm", "N", od2.id)
	check("Need without owned level enters the tally at once", ok2 == true and od2.tally["Bob-Realm"] ~= nil)
	ons2.drawhost.lock()
	check(
		"Need without owned level seals charged one point",
		od2.winner == "Bob-Realm" and ons2.session.row("Bob-Realm").need == 1
	)

	-- 3. Contested Need on equipment charges one point however the slots compare.
	local ow3 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	ow3.byName.Me.equipment = { [5] = { id = 5002, ilvl = 150 } }
	ow3.byName.Bob.equipment = {}
	local ons3 = stageAndStart(ow3, CHEST)
	ons3.draw.random = function()
		return 1
	end -- Bob-Realm sorts before Me-Realm in the tied pool
	local bobNeedBefore = ons3.session.row("Bob-Realm", true).need
	ow3.as("Me").peerstate.declare("N")
	ow3.as("Bob").peerstate.declare("N")
	ow3.flush()
	ow3.advance(3)
	ons3 = ow3.as("Me")
	check(
		"contested equipment Need charges exactly one point",
		ons3.draw.current == nil
			and ons3.session.row("Bob-Realm").need == bobNeedBefore + 1
			and ons3.logs.newestFirst()[1].delta == "+1 Need"
	)

	-- 4. Non-equipment Need also charges one point.
	local ow4 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	local ons4, od4 = stageAndStart(ow4, REAGENT)
	ons4.draw.random = function()
		return 1
	end
	od4.facts["Bob-Realm"] = nil
	local ok4 = ons4.drawhost.accept("Bob-Realm", "N", od4.id)
	check("non-equipment Need accepted without owned level", ok4 == true and od4.tally["Bob-Realm"] ~= nil)
	ow4.as("Me").peerstate.declare("N")
	ow4.flush()
	ow4.advance(3)
	ons4 = ow4.as("Me")
	check(
		"contested non-equipment Need charges one point",
		ons4.draw.current == nil and ons4.session.row("Bob-Realm").need == 1
	)

	-- 5. The close record carries counters and counts, never a price.
	local ow5 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	local ons5, od5 = stageAndStart(ow5, CHEST)
	ons5.draw.random = function()
		return 1
	end
	ons5.draw.addRow({ voter = "Bob-Realm", tier = "N", need = 0, order = 1 })
	ons5.draw.addRow({ voter = "Me-Realm", tier = "N", need = 0, order = 2 })
	od5.facts["Bob-Realm"] = nil
	local res5, rec5 = ons5.drawseal.resolve(od5)
	check(
		"close record carries u, tied count and tier counts, no price",
		res5.winner == "Bob-Realm" and rec5.u == 1 and rec5.tiedN == 2 and rec5.need == 2 and rec5.price == nil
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

-- Duplicate DECLARE with a different tier keeps the first vote; the rebroadcast
-- vote list reconverges the peer (no ACK exists for acceptances any more).
do
	local dw = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	dw.byName.Me.equipment = { [5] = { id = 5001, ilvl = 75 } }
	dw.byName.Bob.equipment = { [5] = { id = 5002, ilvl = 150 } }
	local dns, dd = stageAndStart(dw, CHEST)
	dw.as("Bob").peerstate.declare("N")
	dw.flush()
	check("Bob initially recorded as Need", dns.draw.current.tally["Bob-Realm"].tier == "N")
	-- Simulate peer locally holding a stale/mismatched pendingTier (e.g. lost VOTE + retry).
	local bobNs = dw.as("Bob")
	bobNs.draw.current.myTier = nil
	bobNs.draw.current.pendingTier = "R"
	bobNs.draw.current.declaredAt = S.clock
	bobNs.tx.enqueue(bobNs.tx.LANE_VOTE, assert(bobNs.encode("DECLARE", { dd.id, "R" })), "Me-Realm")
	dw.flush()
	dw.advance(2)
	check(
		"host keeps Need and the rebroadcast vote list reconverges Bob",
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
	check(
		"gate refuses start while Cat is offline, naming her",
		od == nil and owhy ~= nil and owhy:find("Offline: Cat.", 1, true) ~= nil and ons.draw.current == nil,
		tostring(owhy)
	)
	S.offlineNames = {}
	od, owhy = ons.drawhost.startQueue()
	ow.flush()
	ow.advance(1)
	ons = ow.as("Me")
	check("start succeeds once Cat is back online", od ~= nil and owhy == nil and ons.draw.current ~= nil)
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
		"disconnect keeps the frozen row: draw stays open, Cat reads Unavailable with her vote kept",
		dns.draw.current ~= nil
			and dns.draw.current.id == dd.id
			and dns.voters.flagText(dns.voters.rowFor(dns.draw.current.roster, "Cat-Realm")) == "Unavailable"
			and dns.draw.current.tally["Cat-Realm"] ~= nil
			and #dns.draw.respondentNames() == 2
	)
	-- Layer 2: Cat already voted, so Me+Bob completing the roster seals it after settle.
	dw2.as("Me").peerstate.declare("R")
	dw2.as("Bob").peerstate.declare("R")
	dw2.flush()
	dw2.advance(3)
	check("completed roster seals over the unavailable voter", dw2.as("Me").draw.current == nil)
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
	-- check: validate_and_roll_runs_chain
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
	vw.advance(1) -- drain the second draw's START/ROSTER to Bob through the pacer
	vw.as("Me").peerstate.declare("R")
	vw.as("Bob").peerstate.declare("R")
	vw.flush()
	vw.advance(3)
	vns = vw.as("Me")
	-- check: duplicate_items_draw_independently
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

-- Peers hold in Locking until CLOSE, no manual seal control exists, and chat lines
-- never break escapes or name a price.
do
	local lw2 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	local _, ld = stageAndStart(lw2, CHEST)
	local bob = lw2.as("Bob")
	check("peer draw is open before expiry", bob.draw.current ~= nil and bob.draw.current.id == ld.id)
	lw2.advance(3) -- settle hello/state traffic so no resync resets the peer timer below
	bob = lw2.as("Bob")
	bob.draw.current.remaining = 0.5
	lw2.advance(1)
	bob = lw2.as("Bob")
	-- check: peers_hold_locking_until_close
	check(
		"peers_hold_locking_until_close: peer holds in Locking with no local winner",
		bob.draw.current ~= nil and bob.draw.current.phase == "locking" and bob.draw.current.winner == nil
	)
	local sawReqState = false
	lw2.drop = function(entry)
		if entry.text:find("HDM2|REQSTATE|", 1, true) then
			sawReqState = true
		end
		return false
	end
	lw2.advance(6)
	lw2.drop = nil
	bob = lw2.as("Bob")
	check(
		"peer still elects nothing locally and requests state to reconverge",
		sawReqState and bob.draw.current ~= nil and bob.draw.current.winner == nil
	)
	-- check: no_manual_seal_controls
	local lhost = lw2.as("Me")
	local function tierButtonKeys(client)
		local keys = {}
		local tiers = client.cardView and client.cardView.frame and client.cardView.frame.tiers or {}
		for key in pairs(tiers) do
			keys[#keys + 1] = key
		end
		table.sort(keys)
		return table.concat(keys, ",")
	end
	local function noSealButtons(client)
		local frame = client.cardView and client.cardView.frame or {}
		return frame.validate == nil
			and frame.validateBtn == nil
			and frame.reroll == nil
			and frame.rerollBtn == nil
			and frame.dismiss == nil
			and frame.dismissBtn == nil
			and frame.cancel == nil
			and frame.cancelBtn == nil
	end
	check(
		"no_manual_seal_controls: no validate, re-roll or dismiss control exists on either client",
		lhost.drawhost.validate == nil
			and lhost.drawhost.reroll == nil
			and lhost.drawhost.dismiss == nil
			and bob.peerstate.validate == nil
			and bob.peerstate.reroll == nil
			and bob.peerstate.dismiss == nil
			and tierButtonKeys(lhost) == "G,N,R,X"
			and tierButtonKeys(bob) == "G,N,R,X"
			and noSealButtons(lhost)
			and noSealButtons(bob)
	)
	-- check: winner_announced_in_chat_with_tier_result
	local awardLine = lhost.announcer.awardLine("Bob-Realm", CHEST, "Need", 1)
	check(
		"winner_announced_in_chat_with_tier_result: award line names winner, item, tier and the one point",
		awardLine:find("Bob-Realm wins", 1, true) ~= nil
			and awardLine:find(CHEST, 1, true) ~= nil
			and awardLine:find("with Need (1 Need point)", 1, true) ~= nil
	)
	S.announced = {}
	lhost.announcer.say("Note " .. lhost.announcer.escape("|pipe") .. " and " .. CHEST .. " won |cff112233red|r done")
	local joined = ""
	for _, entry in ipairs(S.announced) do
		joined = joined .. (entry.text or "") .. "\n"
	end
	local function stripPlain(text, needle)
		local at = text:find(needle, 1, true)
		while at do
			text = text:sub(1, at - 1) .. text:sub(at + #needle)
			at = text:find(needle, 1, true)
		end
		return text
	end
	local stripped = stripPlain(stripPlain(stripPlain(stripPlain(joined, "||"), CHEST), "|cff112233"), "|r")
	-- check: chat_lines_never_break_escapes
	check(
		"chat_lines_never_break_escapes: link and colour escapes stay atomic and raw pipes double",
		joined:find(CHEST, 1, true) ~= nil
			and joined:find("||pipe", 1, true) ~= nil
			and stripped:find("|", 1, true) == nil
	)
end

-- Moved from test_draw_privacy.lua (task 4.2): whisper fallback, private rejection,
-- mid-draw leaver/combat handling, class holds, secret reads, reconnect holds.

-- Whisper blocked -> single group-channel resend after 5s -> accepted once, vote public.
do
	local fw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	stageAndStart(fw, CHEST)
	local groupResends = 0
	local catGroupDeclares = 0
	fw.drop = function(entry, to)
		if entry.channel == "WHISPER" and entry.sender == "Bob-Realm" and entry.text:find("HDM2|DECLARE|", 1, true) then
			return true
		end
		if
			entry.channel == "PARTY"
			and entry.sender == "Bob-Realm"
			and entry.text:find("HDM2|DECLARE|", 1, true)
			and to == "Me"
		then
			groupResends = groupResends + 1
		end
		-- Cat receives the group DECLARE too, but no VOTE may reach Cat in this
		-- block: only the DECLARE could teach Cat about Bob's vote.
		if
			entry.channel == "PARTY"
			and entry.sender == "Bob-Realm"
			and entry.text:find("HDM2|DECLARE|", 1, true)
			and to == "Cat"
		then
			catGroupDeclares = catGroupDeclares + 1
		end
		if to == "Cat" and entry.text:find("HDM2|VOTE|", 1, true) then
			return true
		end
		return false
	end
	local b = fw.as("Bob")
	check("Bob declares with whisper dropped", b.peerstate.declare("N") == true)
	fw.flush()
	fw.advance(4)
	check(
		"whisper fallback: no group resend before 5s",
		groupResends == 0 and fw.as("Me").draw.current.tally["Bob-Realm"] == nil
	)
	fw.advance(1.5)
	fw.flush()
	-- check: declaration_falls_back_to_group
	check(
		"whisper fallback: single group-channel resend after 5s accepted once",
		groupResends == 1 and fw.as("Me").draw.current.tally["Bob-Realm"] ~= nil
	)
	check("Bob confirmed by the public VOTE after fallback", fw.as("Bob").draw.current.myTier == "N")
	check(
		"declaration_falls_back_to_group: third client Cat ignores the group DECLARE",
		catGroupDeclares == 1 and fw.as("Cat").draw.current.tally["Bob-Realm"] == nil
	)
	fw.drop = nil
end

-- Rejected declaration returns a private ACK naming the failed test and frees the voter.
do
	local rw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	stageAndStart(rw, CHEST, { specs = {}, professions = { "Blacksmithing" } })
	local bobNs = rw.as("Bob")
	local bd = bobNs.draw.current
	bd.pendingTier = "N"
	bobNs.tx.enqueue(bobNs.tx.LANE_VOTE, assert(bobNs.encode("DECLARE", { bd.id, "N" })), "Me-Realm")
	rw.flush()
	rw.advance(0.5)
	check(
		"host rejected Need against held facts (no Blacksmithing)",
		rw.as("Me").draw.current.tally["Bob-Realm"] == nil
	)
	-- check: host_fact_check_rejects_named_failure
	-- check: rejection_frees_voter_to_redeclare
	check(
		"host_fact_check_rejects_named_failure + rejection_frees_voter_to_redeclare: private reason names Blacksmithing and frees Bob",
		bd.myTier == nil and bd.pendingTier == nil and (bd.ackError or ""):find("Blacksmithing", 1, true) ~= nil
	)
	check("Bob can now Roll", rw.as("Bob").peerstate.declare("R") == true)
	rw.flush()
	rw.advance(1)
	check("Bob's Roll accepted and public", rw.as("Bob").draw.current.myTier == "R")
end

-- Leaver mid-draw: the row stays as a void Leaver row; the draw stays open for the rest.
do
	local lw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	S.offlineNames = {}
	stageAndStart(lw, CHEST)
	lw.as("Bob").peerstate.declare("N")
	lw.flush()
	lw.advance(1)
	for i, name in ipairs(lw.names) do
		if name == "Cat" then
			table.remove(lw.names, i)
			break
		end
	end
	lw.fire("Me", "GROUP_ROSTER_UPDATE")
	lw.flush()
	lw.advance(1)
	local lns = lw.as("Me")
	check(
		"leaver keeps a void row without cancelling the open draw",
		lns.draw.current ~= nil
			and lns.queue.count() == 0
			and lns.queue.runState() == "RUNNING"
			and lns.voters.flagText(lns.voters.rowFor(lns.draw.current.roster, "Cat-Realm")) == "Leaver"
			and lns.draw.respondents["Cat-Realm"] == nil
	)
	check("remaining peer keeps the open draw", lw.as("Bob").draw.current ~= nil)
end

-- Combat mid-draw cancels to WAITING_COMBAT and auto-restarts at a fresh timer.
do
	resetLootWorld()
	local cw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	stageAndStart(cw, CHEST)
	cw.as("Bob").peerstate.declare("N")
	cw.flush()
	S.combatNames = { Cat = true }
	cw.advance(1)
	local cns = cw.as("Me")
	check(
		"combat cancels the open draw into waiting with the item re-queued",
		cns.draw.current == nil and cns.queue.count() == 1 and cns.queue.runState() == "WAITING_COMBAT"
	)
	check(
		"start locked while in combat",
		select(2, cns.drawhost.startQueue()):find("waiting on combat", 1, true) ~= nil
	)
	S.combatNames = {}
	cw.advance(1)
	cns = cw.as("Me")
	check("combat clear auto-restarts the draw", cns.draw.current ~= nil and cns.queue.runState() == "RUNNING")
	cw.flush()
	S.combatNames = {}
end

-- Host hold: unreadable roster class holds until readable, mismatch drops at once,
-- and still-unreadable drops at lock without error.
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
	unreadable()
	hns.drawhost.onDeclare("Bob-Realm", { hd.id, "N" })
	check("unplaceable voter is held, not accepted", hd.tally["Bob-Realm"] == nil)
	hns.drawhost.flushHeld()
	check("still unreadable keeps it held", hd.tally["Bob-Realm"] == nil)
	UnitClass = realUnitClass
	hns.drawhost.flushHeld()
	-- check: held_declaration_accepted_when_class_readable
	check("held_declaration_accepted_when_class_readable", hd.tally["Bob-Realm"] ~= nil)
	hns.drawhost.lock() -- finish the draw so its gate watches free up for the next world
	hw.advance(1)

	local hw2 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "PRIEST" })
	local ns2 = stageAndStart(hw2, CHEST, { specs = { "Warrior:All" }, professions = {} })
	local d2 = ns2.draw.current
	ns2.drawhost.onDeclare("Bob-Realm", { d2.id, "N" })
	ns2.drawhost.flushHeld()
	-- check: class_mismatch_dropped_immediately
	check("class_mismatch_dropped_immediately", d2.tally["Bob-Realm"] == nil)
	ns2.drawhost.lock()
	hw2.advance(1)

	local hw3 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "PRIEST" })
	local ns3 = stageAndStart(hw3, CHEST, { specs = { "Priest:All" }, professions = {} })
	local d3 = ns3.draw.current
	unreadable()
	ns3.drawhost.onDeclare("Bob-Realm", { d3.id, "N" })
	check("held while unreadable", d3.tally["Bob-Realm"] == nil)
	ns3.drawhost.lock()
	UnitClass = realUnitClass
	ns3.drawhost.flushHeld()
	-- check: unreadable_class_declaration_dropped_at_lock
	check("unreadable_class_declaration_dropped_at_lock", d3.tally["Bob-Realm"] == nil and d3.phase == "locked")
end

-- Secret-restricted reads fail closed without errors.
do
	local sw = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	for _, client in ipairs(sw.clients) do -- readable active spec for the spec-narrowed gate
		client.traits = {
			trees = { "Arms", "Fury", "Protection" },
			spent = { { 31, 20, 0 } },
			activeGroup = 1,
			numGroups = 1,
			initialized = true,
			configIDs = { 101 },
			treeID = 1482,
			groupIDs = { 1101, 1102, 1103 },
		}
	end
	S.resetFacts() -- earlier worlds in this file leaked gate watches against the stub's global 24-handle counter
	sw.advance(1) -- re-seed library facts with the trait fixtures
	local sealed = S.sealed()
	local sns = stageAndStart(sw, CHEST, { specs = { "Mage:Fire" }, professions = {} })
	local realName, realClass = UnitFullName, UnitClass
	UnitClass = function()
		return sealed, sealed
	end
	sns.drawhost.onDeclare("Bob-Realm", { sns.draw.current.id, "G" })
	-- check: secret_gated_checks_fail_closed
	check(
		"secret_gated_checks_fail_closed: sealed class read holds the declaration",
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

-- Reconnecting roster member: declaration held until presence lands, then accepted once.
do
	local cw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	S.resetFacts()
	cw.advance(1)
	local cns, cd = stageAndStart(cw, CHEST)
	cns.draw.respondents["Bob-Realm"] = nil -- presence not yet re-recorded after reconnect
	local accepted, why = cns.drawhost.accept("Bob-Realm", "N", cd.id)
	check("reconnect declaration held, not applied", accepted == false and cd.tally["Bob-Realm"] == nil, tostring(why))
	cw.as("Bob").peerstate.sendHello()
	cw.flush()
	cw.advance(1)
	cns = cw.as("Me")
	-- check: reconnect_declaration_held_then_accepted
	check(
		"reconnect_declaration_held_then_accepted: presence lands, vote accepted once and public",
		cns.draw.current.tally["Bob-Realm"] ~= nil and cns.voters.voteOf(cns.draw.current.roster, "Bob-Realm") == "n"
	)
end

-- Repeated declaration keeps the original presence-hold deadline: a second
-- DECLARE inside the window does not extend it.
do
	local pw = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	S.resetFacts()
	pw.advance(1)
	local pns, pd = stageAndStart(pw, CHEST)
	pns.draw.respondents["Bob-Realm"] = nil -- presence not yet recorded
	pns.drawhost.accept("Bob-Realm", "N", pd.id)
	local held = pns.drawhost.heldFor("Bob-Realm")
	local firstAt = held and held.at or nil
	pw.advance(2)
	pns.drawhost.accept("Bob-Realm", "N", pd.id) -- repeat declaration at +2s
	held = pns.drawhost.heldFor("Bob-Realm")
	check(
		"repeated declaration keeps the original presence-hold deadline",
		held ~= nil and held.at == firstAt and pd.tally["Bob-Realm"] == nil
	)
	pw.advance(0.6) -- past the HOLD_WINDOW measured from the FIRST declaration
	check(
		"presence hold lapses on the original deadline and accepts once",
		pw.as("Me").draw.current.tally["Bob-Realm"] ~= nil
	)
	pw.as("Me").drawhost.lock()
	pw.advance(1)
end

-- check: late_facts_judge_vote_on_fresh_facts
-- Integrated half of late_facts_keep_cells_and_judge_vote: Bob's held facts
-- change after the roster was sent (Mage cells frozen closed); his Need
-- declaration is judged on the fresh Warrior facts and accepted.
do
	local fw = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
	fw.advance(1)
	local fns, fd = stageAndStart(fw, CHEST, { specs = { "Warrior:All" }, professions = {} })
	local frozenRow = fns.voters.rowFor(fd.roster, "Bob-Realm")
	local frozenAvail = frozenRow.available
	fw.classes.Bob = "WARRIOR"
	S.setFacts("Bob", { class = "WARRIOR", level = 60, spec = { active = false, second = false }, professions = {} })
	S.facts["Bob-Realm"] = S.facts["Bob"]
	fw.as("Bob").peerstate.declare("N")
	fw.flush()
	fw.advance(1)
	fns = fw.as("Me")
	check(
		"late_facts_judge_vote_on_fresh_facts: frozen Mage-era cells unchanged, Need accepted on fresh Warrior facts",
		frozenRow.available == frozenAvail
			and fns.draw.current ~= nil
			and fns.draw.current.tally["Bob-Realm"] ~= nil
			and fns.draw.current.tally["Bob-Realm"].tier == "N"
			and fw.as("Bob").draw.current.myTier == "N"
	)
	fns.drawhost.lock()
	fw.advance(1)
end

S.lootThreshold = 1
S.lootQualities, S.lootSources, S.lootTypes = {}, {}, {}
S.realPrint("test_draw ok")
