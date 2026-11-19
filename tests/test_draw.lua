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
check("host declares locally", ns.peerstate.declare("N") == true)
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
	"duplicate declare keeps the first",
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

S.realPrint("test_draw ok")
