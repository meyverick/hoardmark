-- test_draw.lua -- the draw lifecycle across a host and raiders: staging, queue freeze, handshake,
-- declarations, lock and election, validate, re-roll, dismiss, pruning, reconvergence, secrets.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local SWORD = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"
local AXE = "|cffa335ee|Hitem:12345::::::::60:::::|h[Axe]|h|r"

local function group(names, classes)
	local world = W.new(names, names[1])
	for name, class in pairs(classes or {}) do
		world.classes[name] = class
	end
	-- Everyone announces; the host learns the respondents.
	for _, name in ipairs(names) do
		world.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world.advance(2)
	return world
end

local function stageAndStart(world, item)
	local ns = world.as("Me")
	local staged = assert(ns.lootintake.stage(item or SWORD, { specs = {}, professions = {} }, "note"))
	assert(ns.queue.add(staged))
	local d = assert(ns.drawhost.startQueue())
	world.flush()
	world.advance(1)
	return ns, d
end

-- Open Loot snapshot, cursor and cache-miss staging.
local ns = S.fullLoad()
S.setGroup({ "Alice" })
S.loot = { SWORD, false, SWORD, AXE }
ns.lootintake.onLootOpened()
check("coin slot skipped, entries kept", #ns.lootintake.list == 3 and ns.lootintake.list[2].slot == 3)
check("awarded item drops", ns.lootintake.drop(AXE) and #ns.lootintake.list == 2)
ns.lootintake.onLootClosed()
check("list clears on close", #ns.lootintake.list == 0)
S.cursor = { kind = "item", id = 19019, link = SWORD }
check("cursor item read", ns.lootintake.cursorItem() == SWORD)
S.cursor = { kind = "spell" }
check("cursor spell ignored", ns.lootintake.cursorItem() == nil)
S.items[AXE] = false
local staged, why = ns.lootintake.stage(AXE, nil, nil)
check(
	"cache miss never stages blind",
	staged == nil and why:find("not cached", 1, true) and ns.lootintake.unreadable[AXE]
)
local ready
ns.lootintake.onReady = function(item)
	ready = item
end
S.items[AXE] = { class = 15, subclass = 0 } -- not gear: no wear rule
S.fire("GET_ITEM_INFO_RECEIVED", 12345, true)
check(
	"data arrival retries and stages",
	ready and ready.itemId == 12345 and ready.cost >= 5 and ns.lootintake.unreadable[AXE] == nil
)
check("cost is frozen at stage time", ready.cost == ns.cost.resolve({
	itemLevel = 81,
	requiredLevel = 60,
	quality = 4,
	inventoryType = 17,
	classId = 4,
	subclassId = 0,
	sellPrice = 0,
}))

-- Queue: duplicates queue separately; moves; frozen controls while a draw is open.
local world = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
ns = world.as("Me")
local first = assert(ns.lootintake.stage(SWORD, { specs = {}, professions = {} }, ""))
assert(ns.queue.add(first))
assert(ns.queue.add(first))
check("duplicates queue separately", ns.queue.count() == 2 and ns.queue.list()[1].uid ~= ns.queue.list()[2].uid)
assert(ns.queue.add(assert(ns.lootintake.stage(AXE, nil, ""))))
check("move reorders", ns.queue.move(3, 1) and ns.queue.list()[1].itemId == 12345)
check("bad index refused", select(2, ns.queue.remove(9)) == "no such queue position")
local d = assert(ns.drawhost.startQueue())
world.flush()
check("entry leaves the queue as its draw opens", ns.queue.count() == 2 and d.itemId == 12345)
check("start refused while a draw is open", select(2, ns.drawhost.startQueue()) == "a draw is already open")
check("remove refused during an open draw", select(2, ns.queue.remove(1)) == "a draw is open")
check("clear refused during an open draw", select(2, ns.queue.clear()) == "a draw is open")
check("move refused during an open draw", select(2, ns.queue.move(1, 2)) == "a draw is open")
check("add refused during an open draw", select(2, ns.queue.add(first)) == "a draw is open")
check(
	"standings locked during an open draw",
	select(2, ns.mut.adjust("Bob-Realm", "EP", 5, "Correction")) == "a draw is open"
)

-- Peers received START with the filter, cost and the same draw id.
local bob = world.as("Bob")
check("peer holds the draw", bob.draw.current and bob.draw.current.id == d.id and bob.draw.current.cost == d.cost)
check("peer is not the host", bob.draw.current.host == false)
check("peer refuses to start", select(2, bob.drawhost.start(first)) == "only the Master Looter can run draws")

-- Declarations: host self-declare (no DECLARE on the wire), peer declare, once only.
ns = world.as("Me")
S.sent = {}
check("host declares locally", ns.peerstate.declare("N") == true)
local sawDeclare = false
for _, entry in ipairs(S.sent) do
	if entry.text:find("|DECLARE|", 1, true) or entry.text:find("^HDM1|DECLARE") then
		sawDeclare = true
	end
end
check("no DECLARE message to itself", not sawDeclare)
check("host cannot declare twice", ns.peerstate.declare("G") == false)
world.flush()
world.advance(1)
bob = world.as("Bob")
check(
	"peer sees the host's tally row without waiting for lock",
	bob.draw.current.tally["Me-Realm"] and bob.draw.current.tally["Me-Realm"].tier == "N"
)
check(
	"tally row carries a host roll",
	bob.draw.current.tally["Me-Realm"].roll >= 1 and bob.draw.current.tally["Me-Realm"].roll <= 100
)

bob = world.as("Bob")
check("peer declares Need", bob.peerstate.declare("N") == true)
check("peer cannot declare twice", bob.peerstate.declare("R") == false)
world.flush()
world.advance(1)
ns = world.as("Me")
check("host accepted Bob", ns.draw.current.tally["Bob-Realm"] and ns.draw.current.tally["Bob-Realm"].tier == "N")
check("voter row visible to every peer", world.as("Cat").draw.current.tally["Bob-Realm"] ~= nil)

-- Forged, late, ineligible and duplicate declarations drop without effect.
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

-- Last respondent declares: unanimity auto-seals at once. The winner is charged at seal,
-- VALIDATE replicates the charge exactly once, and the next queued draw opens everywhere.
local ipBefore = ns.session.row("Me-Realm", true).ip
local sealedId, sealedCost = d.id, d.cost
local seenValidate = {}
world.drop = function(entry, to)
	if to == "Bob" and entry.text:find("HDM1|VALIDATE|", 1, true) ~= nil then
		seenValidate[#seenValidate + 1] = entry
	end
	return false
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
check("winner charged full cost at seal", ns.session.row("Me-Realm").ip == ipBefore + sealedCost)
check("queue advanced and still running", ns.queue.count() == 1 and ns.queue.runState() == "RUNNING")
check("seal broadcast one VALIDATE", #seenValidate == 1)
local lastTwo = (S.announced[#S.announced - 1] and S.announced[#S.announced - 1].text or "")
	.. (S.announced[#S.announced] and S.announced[#S.announced].text or "")
check("winner announced in chat", lastTwo:find("wins", 1, true) ~= nil)
bob = world.as("Bob")
check("peers cleared to the next draw", bob.draw.current and bob.draw.current.id == ns.draw.current.id)
check("peer applies the charge from row values", bob.session.row("Me-Realm").ip == ipBefore + sealedCost)
check("peer logs the award once", bob.logs.count() == 1)
bob.onAddonMessage(seenValidate[1].prefix, seenValidate[1].text, seenValidate[1].channel, seenValidate[1].sender)
check("duplicate VALIDATE ignored", bob.session.row("Me-Realm").ip == ipBefore + sealedCost and bob.logs.count() == 1)

-- Late declares for the sealed id drop.

-- Second draw: partial declares, timer expiry seals among the declared and advances.
ns = world.as("Me")
local secondId, secondCost = ns.draw.current.id, ns.draw.current.cost
local bobBefore = ns.session.row("Bob-Realm", true).ip
world.as("Bob").peerstate.declare("N")
world.flush()
world.advance(1)
check("still collecting with votes missing", world.as("Me").draw.current.id == secondId)
world.advance(61)
ns = world.as("Me")
check(
	"expiry seals among the declared and advances",
	ns.draw.current and ns.draw.current.id ~= secondId and ns.draw.current.phase == "open"
)
check("sole declarer wins", ns.session.row("Bob-Realm").ip == bobBefore + secondCost)

-- Empty draw: zero-vote expiry dismisses with a no-award line and ends the chain.
ns = world.as("Me")
check("last entry open", ns.draw.current ~= nil and ns.queue.count() == 0)
world.advance(61)
check("empty expiry dismisses everywhere", world.as("Me").draw.current == nil and world.as("Bob").draw.current == nil)
check("queue ended", world.as("Me").queue.runState() == "ENDED")
check("no-award announced", S.announced[#S.announced].text:find("No award", 1, true) ~= nil)
check("standings unlock after the chain", world.as("Me").mut.adjust("Bob-Realm", "EP", 5, "Correction") ~= nil)

-- Leaver mid-draw cancels unsealed, re-queues head, and stops: the ML edits then restarts.
world = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
S.combatNames, S.offlineNames = {}, {}
stageAndStart(world)
world.as("Bob").peerstate.declare("N")
world.flush()
world.advance(1)
ns = world.as("Me")
check("two of three declared, still collecting", ns.draw.current.phase == "open")
for i, name in ipairs(world.names) do
	if name == "Cat" then
		table.remove(world.names, i)
		break
	end
end
world.fire("Me", "GROUP_ROSTER_UPDATE")
world.flush()
world.advance(1)
ns = world.as("Me")
check("leave cancels the open draw", ns.draw.current == nil)
check("item re-queued at head", ns.queue.count() == 1)
check("queue stopped", ns.queue.runState() == "STOPPED")
check("cancel announced with cause", S.announced[#S.announced].text:find("re-queued", 1, true) ~= nil)
check("peers cleared on CANCEL", world.as("Bob").draw.current == nil)
ns = world.as("Me")
check(
	"queue editable while stopped",
	ns.queue.add({ link = SWORD, itemId = 19019, cost = 60, tags = {}, note = "" }) ~= nil and ns.queue.count() == 2
)
ns.queue.remove(2)
check("ML restarts once all clear", ns.drawhost.startQueue() ~= nil)
world.flush()
world.advance(1)
check("restart opens the requeued head", world.as("Me").draw.current ~= nil)

-- Offline mid-draw cancels the same way; Start stays locked until all are connected.
world = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
S.combatNames, S.offlineNames = {}, {}
stageAndStart(world)
S.offlineNames = { Bob = true }
world.fire("Me", "GROUP_ROSTER_UPDATE")
world.flush()
world.advance(1)
ns = world.as("Me")
check("offline cancels the open draw", ns.draw.current == nil and ns.queue.count() == 1)
check("start locked while offline", select(2, ns.drawhost.startQueue()):find("waiting on offline", 1, true) ~= nil)
S.offlineNames = {}
check("restart works once all connected", ns.drawhost.startQueue() ~= nil)
world.flush()
world.advance(1)

-- Combat mid-draw cancels the same way; Start stays locked until all clear.
world = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
S.combatNames, S.offlineNames = {}, {}
stageAndStart(world)
S.combatNames = { Cat = true }
world.advance(1)
ns = world.as("Me")
check("combat cancels the open draw", ns.draw.current == nil and ns.queue.count() == 1)
check("combat peers cleared", world.as("Bob").draw.current == nil)
ns = world.as("Me")
check("start locked while in combat", select(2, ns.drawhost.startQueue()):find("waiting on combat", 1, true) ~= nil)
S.combatNames = {}
check("restart works once clear", ns.drawhost.startQueue() ~= nil)
world.flush()
world.advance(1)
check("restart reopens the head for peers", world.as("Bob").draw.current ~= nil)

-- Start gate: an empty queue blocks with its own reason.
world = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
S.combatNames, S.offlineNames = {}, {}
ns = world.as("Me")
check("empty queue blocks start", select(2, ns.drawhost.startQueue()) == "the queue is empty")
local label, live, reason = ns.createView.startState()
check("empty start shows no reason", label == "Start" and live == false and reason == nil)
ns.queue.add(assert(ns.lootintake.stage(SWORD, { specs = {}, professions = {} }, "")))
S.combatNames = { Bob = true }
label, live, reason = ns.createView.startState()
check(
	"combat names the fighter on Start",
	live == false and reason:find("waiting on combat: Bob-Realm", 1, true) ~= nil
)
S.combatNames = {}
label, live, reason = ns.createView.startState()
check("clear gate arms Start", live == true and reason == nil and label == "Start Queue (1)")
ns.queue.clear()
ns.createView.socketed = { link = SWORD }
label, live, reason = ns.createView.startState()
check(
	"empty queue with staged socket blocks Start",
	live == false and label == "Start" and (reason or ""):find("Queue or clear", 1, true) ~= nil
)
ns.createView.socketed = nil
ns.queue.add(assert(ns.lootintake.stage(SWORD, { specs = {}, professions = {} }, "")))
ns.createView.socketed = { link = SWORD }
label, live, reason = ns.createView.startState()
check(
	"staged socket blocks Start with its reason",
	live == false and label == "Start Queue (1)" and (reason or ""):find("Queue or clear", 1, true) ~= nil
)
check(
	"startNow refuses a staged socket",
	(select(2, ns.createView.startNow()) or ""):find("queue or clear", 1, true) ~= nil
)
ns.createView.socketed = nil
label, live, reason = ns.createView.startState()
check("clearing the socket re-arms Start", live == true and reason == nil)

-- CANCEL dropped: the peer holds the stale open draw until the restarted START replaces it.
world = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
S.combatNames, S.offlineNames = {}, {}
stageAndStart(world)
local staleId = world.as("Me").draw.current.id
S.offlineNames = { Bob = true }
world.drop = function(entry, to)
	return to == "Bob" and entry.text:find("HDM1|CANCEL|", 1, true) ~= nil
end
world.fire("Me", "GROUP_ROSTER_UPDATE")
world.flush()
world.advance(1)
world.drop = nil
ns = world.as("Me")
check("host cancelled", ns.draw.current == nil and ns.queue.count() == 1)
local bobStale = world.as("Bob").draw.current
check("peer holds the stale draw", bobStale and bobStale.id == staleId and bobStale.phase == "open")
S.offlineNames = {}
ns = world.as("Me")
check("ML restarts", ns.drawhost.startQueue() ~= nil)
world.flush()
world.advance(1)
check(
	"restarted START replaces the stale draw",
	world.as("Bob").draw.current and world.as("Bob").draw.current.id ~= staleId
)

-- Late joiner mid-draw receives the open draw on HELLO.
world = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
stageAndStart(world)
world.as("Me").peerstate.declare("N")
world.flush()
world.advance(4)
bob = world.as("Bob")
bob.draw.clear()
bob.draw.respondents = {}
world.fire("Bob", "GROUP_ROSTER_UPDATE")
world.advance(2)
bob = world.as("Bob")
check(
	"late joiner receives the open draw with its tally",
	bob.draw.current and bob.draw.current.tally["Me-Realm"] ~= nil and bob.draw.current.phase == "open"
)

-- Roster burst: 40 events emit one coalesced HELLO within about a second.
world = group({ "Me", "Bob" }, {})
local hellos = 0
world.drop = function(entry, to)
	if to == "Me" and entry.text:find("HDM1|HELLO", 1, true) then
		hellos = hellos + 1
	end
	return false
end
for _ = 1, 40 do
	world.fire("Bob", "GROUP_ROSTER_UPDATE")
end
world.advance(0.5)
check("no HELLO inside the debounce", hellos == 0)
world.advance(1)
check("one coalesced HELLO", hellos == 1)
world.drop = nil

-- Secret-restricted reads fail closed without errors.
world = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
local sealed = S.sealed()
stageAndStart(world)
ns = world.as("Me")
ns.draw.current.filter = { specs = { "Mage:Fire" }, professions = {} }
local realName, realClass = UnitFullName, UnitClass
UnitClass = function()
	return sealed, sealed
end
ns.drawhost.onDeclare("Bob-Realm", { ns.draw.current.id, "G" })
check("sealed class read drops the declaration", ns.draw.current.tally["Bob-Realm"] == nil)
UnitClass = realClass
UnitFullName = function()
	return sealed, "Realm"
end
check(
	"sealed names fail closed",
	ns.fullName("party1") == nil and ns.drawhost.accept("Bob-Realm", "N", ns.draw.current.id) == false
)
UnitFullName = realName

print = S.realPrint

-- Host hold: a voter the roster cannot place yet is held, then accepted or dropped at lock.
do
	local hw = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "PRIEST" })
	local hns = stageAndStart(hw)
	local hd = hns.draw.current
	local priest = assert(hns.filter.normalize({ specs = { "Priest:All" }, professions = {} }))
	hd.filter = priest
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
	check("an unplaceable voter is held, not accepted", hd.tally["Bob-Realm"] == nil)
	hns.drawhost.flushHeld()
	check("still unreadable keeps it held", hd.tally["Bob-Realm"] == nil)
	UnitClass = realUnitClass
	hns.drawhost.flushHeld()
	check("the held declaration is accepted once the class is readable", hd.tally["Bob-Realm"] ~= nil)

	-- A readable mismatch is dropped at once and never held.
	local hw2 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "PRIEST" })
	local ns2 = stageAndStart(hw2)
	local d2 = ns2.draw.current
	d2.filter = assert(ns2.filter.normalize({ specs = { "Warrior:All" }, professions = {} }))
	ns2.drawhost.onDeclare("Bob-Realm", { d2.id, "N" })
	ns2.drawhost.flushHeld()
	check("a readable class mismatch is dropped and not held", d2.tally["Bob-Realm"] == nil)

	-- Still unreadable at lock: dropped without error.
	local hw3 = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "PRIEST" })
	local ns3 = stageAndStart(hw3)
	local d3 = ns3.draw.current
	d3.filter = priest
	unreadable()
	ns3.drawhost.onDeclare("Bob-Realm", { d3.id, "N" })
	check("held while unreadable", d3.tally["Bob-Realm"] == nil)
	ns3.drawhost.lock()
	UnitClass = realUnitClass
	ns3.drawhost.flushHeld()
	check("a held declaration is dropped at lock", d3.tally["Bob-Realm"] == nil and d3.phase == "locked")
end

S.realPrint("test_draw ok")
