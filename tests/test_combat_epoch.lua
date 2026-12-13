-- test_combat_epoch.lua -- combat freeze and hide, forced resume, mastership rollover, recovery.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local SWORD = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"

local function group(names, classes)
	local world = W.new(names, names[1])
	for name, class in pairs(classes or {}) do
		world.classes[name] = class
	end
	for _, name in ipairs(names) do
		world.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world.advance(4)
	return world
end

local function startDraw(world, item)
	local ns = world.as("Me")
	local staged = assert(
		ns.lootintake.stage(item or SWORD, { specs = { "Warrior:Arms" }, professions = { "Mining" } }, "tank first")
	)
	assert(ns.queue.add(staged))
	local d = assert(ns.drawhost.startQueue())
	world.flush()
	world.advance(1)
	return d
end

local world = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
local frozen, unfrozen = { Me = 0, Bob = 0 }, { Me = 0, Bob = 0 }
for _, name in ipairs({ "Me", "Bob" }) do
	local ns = world.as(name)
	ns.on("COMBAT_FREEZE", function()
		frozen[name] = frozen[name] + 1
	end)
	ns.on("COMBAT_UNFREEZE", function()
		unfrozen[name] = unfrozen[name] + 1
	end)
end

-- Combat with an open host draw cancels it unsealed instead of freezing: the item re-queues
-- at head, the queue stops, and the ML restarts via Start once all clear.
local d = startDraw(world)
S.combatNames = { Cat = true }
world.advance(1)
local ns = world.as("Me")
check("combat cancels the open draw", ns.draw.current == nil and ns.queue.count() == 1)
check("queue stopped", ns.queue.runState() == "STOPPED")
check("cancel names combat", S.announced[#S.announced].text:find("combat", 1, true) ~= nil)
check("peers cleared on CANCEL", world.as("Bob").draw.current == nil)
ns = world.as("Me")
check("start locked while in combat", select(2, ns.drawhost.startQueue()):find("waiting on combat", 1, true) ~= nil)
S.combatNames = {}
ns = world.as("Me")
check("restart works once clear", ns.drawhost.startQueue() ~= nil)
world.flush()
world.advance(1)
check("restart reopens for peers", world.as("Bob").draw.current ~= nil)

-- Sealed combat reads neither freeze nor error.
S.sealedCombat = true
world.advance(1)
check("sealed reads fail closed without freezing", world.as("Me").combat.frozen == false)
S.sealedCombat = false

-- Hints only prompt a poll; truth stays unit state.
world.as("Me").combat.onLocal(true)
check("local combat hint does not freeze by itself", world.as("Me").combat.frozen == false)
world.as("Me").combat.onLocal(false)

-- No frozen draw ever resumes: combat always cancels instead of freezing, and the restart
-- gate names whoever is still fighting.
check("force-resume is retired", world.as("Me").combat.forceResume == nil)
check("gate names the flagged member", world.as("Me").combat.scan() ~= nil)
world.advance(1)

-- Non-host COMBAT_RESUME dropped by the router.
local before = world.as("Bob").logs.count()
local fakes = assert(world.as("Cat").chunk("COMBAT_RESUME", "zz", { 99, 99, "x", 5, "forged", "" }))
for _, text in ipairs(fakes) do
	world.as("Bob").route(text, "Cat-Realm")
end
check("forged COMBAT_RESUME dropped", world.as("Bob").logs.count() == before)

-- Mastership change with a draw open: abort unsealed everywhere, item requeued at the front.
world = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
d = startDraw(world)
world.as("Me").mut.award("Cat-Realm", "N", 40, "seed")
world.advance(1)
world.as("Bob").session.row("Cat-Realm", true).ep = 700
local epochBefore = world.as("Bob").session.epoch()
check("draw open before the change", world.as("Me").draw.current ~= nil and world.as("Bob").draw.current ~= nil)
world.host = "Bob"
for _, name in ipairs({ "Me", "Bob", "Cat" }) do
	world.fire(name, "PARTY_LOOT_METHOD_CHANGED")
end
world.flush()
for _, name in ipairs({ "Me", "Bob", "Cat" }) do
	check(name .. " aborted the draw unsealed", world.as(name).draw.current == nil)
	local front = world.as(name).queue.list()[1]
	check(
		name .. " requeued the item at the front with frozen cost, filter and note",
		front
			and front.cost == d.cost
			and front.note == "tank first"
			and front.filter.specs[1] == "Warrior:Arms"
			and front.filter.professions[1] == "Mining"
	)
end
check(
	"recovery has not finished: the new host cannot start a draw yet",
	select(2, world.as("Bob").drawhost.startQueue()) == "recover the session before starting a draw"
)
check("the old host is no longer the host", not world.as("Me").canHost())
check("the new host is offered recovery, not forced into it", world.as("Bob").recovery.state == "needed")
check("non-hosts have no recovery to accept", world.as("Cat").recovery.accept() == false)
local announcedBeforeTakeover = #S.announced
check("one click starts the recovery", world.as("Bob").recovery.accept() == true)
world.advance(4)
local bob = world.as("Bob")
check("the new host claimed past everything seen", bob.recovery.state == "ready" and bob.session.epoch() > epochBefore)
check("newest replica merged, standings persist", bob.session.row("Cat-Realm") ~= nil)
check(
	"announcement on takeover",
	(function()
		for index = announcedBeforeTakeover + 1, #S.announced do
			if S.announced[index].text:find("took over", 1, true) then
				return true
			end
		end
		return false
	end)()
)
check(
	"peers adopt the host epoch exactly",
	world.as("Cat").session.epoch() == bob.session.epoch() and world.as("Me").session.epoch() == bob.session.epoch()
)
check("the queue replica reaches peers", world.as("Cat").queue.count() >= 1)
-- The new host may now run the requeued item.
bob = world.as("Bob")
check("new host starts the requeued item", bob.drawhost.startQueue() ~= nil)
world.flush()
world.advance(1)
check(
	"peers follow the new host's draw",
	world.as("Cat").draw.current
		and world.as("Cat").draw.current.host == false
		and world.as("Cat").draw.current.epoch == bob.session.epoch()
)

-- Stale traffic from the previous host is dropped.
local old = world.as("Me")
local stale = assert(old.chunk("START", "old", { "", "0:1", 0, SWORD, 19019, 99, "", "", "", "open", 60, "", "", "" }))
local cat = world.as("Cat")
local drawId = cat.draw.current.id
for _, text in ipairs(stale) do
	cat.route(text, "Me-Realm")
end
check("previous host traffic dropped by the router", cat.draw.current.id == drawId)
-- Even a direct stale snapshot is dropped by epoch.
cat.msgHandlers.START("Me-Realm", { "", "0:1", "0", SWORD, "19019", "99", "", "", "", "open", "60", "", "", "" })
check("epoch check drops a stale snapshot", cat.draw.current.id == drawId)

-- Recovery is restricted to the resolved Master Looter.
check(
	"non-host clients never claimed",
	world.as("Cat").recovery.state == "idle" and world.as("Me").recovery.state == "idle"
)

-- Zone-in re-claim (reason "reload"): the notice is local only, never group chat.
do
	world = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
	local chatBeforeZoneIn = #S.chat
	local announcedBeforeZoneIn = #S.announced
	world.fire("Me", "PLAYER_ENTERING_WORLD", false, true)
	world.advance(4)
	local zoneInPrinted, zoneInAnnounced = false, false
	for index = chatBeforeZoneIn + 1, #S.chat do
		if S.chat[index]:find("took over", 1, true) then
			zoneInPrinted = true
		end
	end
	for index = announcedBeforeZoneIn + 1, #S.announced do
		if S.announced[index].text:find("took over", 1, true) then
			zoneInAnnounced = true
		end
	end
	check("zone-in re-claim prints locally", zoneInPrinted)
	check("zone-in re-claim sends no group announcement", not zoneInAnnounced)
end

-- Returning host reloads with a draw open: peers abort on the new epoch; newest replica merged first.
world = group({ "Me", "Bob", "Cat" }, { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" })
d = startDraw(world)
local ml = world.as("Me")
assert(ml.mut.award("Bob-Realm", "R", 0, "seed"))
world.flush()
world.advance(1)
local peerSeq = world.as("Bob").session.seq()
local peerEpoch = world.as("Bob").session.epoch()
-- The host loses its in-memory state (reload without a flush): stale seq, no draw.
ml = world.as("Me")
ml.session.state.seq = 0
ml.draw.clear()
world.fire("Me", "PLAYER_ENTERING_WORLD", false, true)
check(
	"returning host cannot start before re-claiming",
	select(2, ml.drawhost.startQueue()) == "recover the session before starting a draw"
)
world.advance(4)
ml = world.as("Me")
check("returning host merged the newest replica", ml.session.seq() >= peerSeq)
check("returning host claims max(local, verified)+1", ml.recovery.state == "ready" and ml.session.epoch() > peerEpoch)
check(
	"peers aborted the stale draw on the new epoch",
	world.as("Bob").draw.current == nil and world.as("Cat").draw.current == nil
)
check(
	"the aborted item is first in the queue on the host or its replicas",
	(world.as("Bob").queue.list()[1] or {}).itemId == 19019
)

-- Partial replica warns.
world = group({ "Me", "Bob" }, {})
S.chat = {}
world.as("Bob").session.row("Ghost-Realm", true)
world.host = "Bob"
for _, name in ipairs({ "Me", "Bob" }) do
	world.fire(name, "PARTY_LOOT_METHOD_CHANGED")
end
world.as("Bob").recovery.accept()
world.advance(4)
local warned = false
for _, line in ipairs(S.chat) do
	if line:find("partial", 1, true) then
		warned = true
	end
end
check("partial recovery warns and marks the database", warned and world.as("Bob").session.isPartial() == true)

-- Remote combat with no open draw mutes nothing: windows stay usable and the Start
-- gate names the fighter instead of locking generically.
local uiWorld = group({ "Me", "Bob" }, { Me = "WARRIOR", Bob = "MAGE" })
local peer = uiWorld.as("Bob")
peer.tool.open("standings")
peer.UIStyle.reduceMotion = true
S.combatNames = { Me = true }
uiWorld.advance(2)
peer = uiWorld.as("Bob")
check(
	"remote combat leaves the peer window usable",
	peer.tool.window:IsShown() and math.abs(peer.tool.window:GetAlpha() - 0.25) > 0.05
)
check("remote combat keeps UIStyle unlocked for the peer", peer.UIStyle.Locked() == false)
local meHost = uiWorld.as("Me")
meHost.queue.add(assert(meHost.lootintake.stage(SWORD, { specs = {}, professions = {} }, "")))
check(
	"start gate names the fighting member",
	select(2, meHost.drawhost.startQueue()):find("waiting on combat", 1, true) ~= nil
)
S.combatNames = {}
uiWorld.advance(2)
peer = uiWorld.as("Bob")
check(
	"clearing remote combat keeps the peer window usable",
	math.abs(peer.tool.window:GetAlpha() - 0.25) > 0.05 and peer.UIStyle.Locked() == false
)
peer.UIStyle.reduceMotion = false

print = S.realPrint
io.write("test_combat_epoch ok\n")
