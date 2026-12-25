-- test_mixed_version.lua -- Hoardmark uses only the Hoardmark prefix / HDM2 tag; legacy
-- LootRoll / LRR1 traffic is dropped while live HDM2 draws converge once.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local SWORD = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"
local OWNED = "|cffa335ee|Hitem:20001::::::::60:::::|h[Old Sword]|h|r"

local world = W.new({ "Me", "Bob" }, "Me")
world.classes = { Me = "WARRIOR", Bob = "MAGE" }
S.items[19019] = { name = "Thunderfury", quality = 4, ilvl = 80, req = 60, equipLoc = "INVTYPE_WEAPONMAINHAND" }
S.items[SWORD] = S.items[19019]
S.items[20001] = { name = "Old Sword", quality = 4, ilvl = 80, req = 60, equipLoc = "INVTYPE_WEAPONMAINHAND" }
S.items[OWNED] = S.items[20001]
world.byName.Me.equipment = { [16] = { link = OWNED, ilvl = 80 } }
world.byName.Bob.equipment = { [16] = { link = OWNED, ilvl = 80 } }
for _, name in ipairs({ "Me", "Bob" }) do
	world.fire(name, "GROUP_ROSTER_UPDATE")
end
world.advance(2)

-- Queue and open one draw; the peer converges over the HDM2 wire.
local hostNs, hostClient = world.as("Me")
hostNs.draw.random = function()
	return 1
end -- elects Bob (sorted before Me)
local staged = assert(hostNs.lootintake.stage(SWORD, { specs = {}, professions = {} }, ""))
assert(hostNs.queue.add(staged))
local d = assert(hostNs.drawhost.startQueue())
world.flush()
world.advance(1)
local peerNs, peerClient = world.as("Bob")
check("peer holds the draw", peerNs.draw.current and peerNs.draw.current.id == d.id)

-- All traffic the addon sends uses the Hoardmark prefix.
for _, entry in ipairs(S.sent) do
	check("send prefix is Hoardmark", entry.prefix == "Hoardmark")
end

-- Legacy LootRoll / LRR1 DECLARE is ignored; canonical Hoardmark / HDM2 DECLARE lands once.
hostNs = world.as("Me")
hostNs.peerstate.declare("N")
S.sent = {}
peerNs, peerClient = world.as("Bob")
peerNs.peerstate.declare("N")
local declares = {}
for _, entry in ipairs(S.sent) do
	if entry.text:find("|DECLARE|", 1, true) then
		declares[#declares + 1] = entry
	end
end
check("peer DECLARE captured", #declares >= 1)
world.use(hostClient)
for _, entry in ipairs(declares) do
	local legacy = entry.text:gsub("^HDM2|", "LRR1|")
	hostNs.onAddonMessage("LootRoll", legacy, "WHISPER", "Bob-Realm")
end
local tallyRows = 0
for _ in pairs(hostNs.draw.current.tally) do
	tallyRows = tallyRows + 1
end
check("legacy DECLARE is ignored (only host row present)", tallyRows == 1)

local needBefore = hostNs.session.row("Bob-Realm", true).need
local validates = {}
world.drop = function(entry)
	if entry.text:find("|VALIDATE|", 1, true) then
		validates[#validates + 1] = entry
	end
	return false
end
world.flush()
world.advance(2)
world.drop = nil
-- Unanimity auto-seals after the settle window: the charge lands once and legacy VALIDATE duplicates are ignored.
check("unanimity auto-seals", hostNs.draw.current == nil)
check("VALIDATE captured", #validates >= 1)
world.use(peerClient)
for _, entry in ipairs(validates) do
	local legacy = entry.text:gsub("^HDM2|", "LRR1|")
	peerNs.onAddonMessage("LootRoll", legacy, entry.channel, "Me-Realm")
end
world.flush()
world.advance(1)
local hostNeed = hostNs.session.row("Bob-Realm").need
local peerNeed = peerNs.session.row("Bob-Realm").need
check("winner charged one Need point", hostNeed == needBefore + 1)
check("peer converges to the same counter", peerNeed == hostNeed)
check("peer logs the award once", peerNs.logs.count() == 1)
check("host logs the award once", hostNs.logs.count() == 1)
check("epochs converge", peerNs.session.state.epoch == hostNs.session.state.epoch)

-- The REROLL kind is gone: it cannot be encoded and no draw reopens.
world.use(hostClient)
check("REROLL kind removed", hostNs.chunk("REROLL", "zz", { d.id, "0:99", 60 }) == nil and peerNs.draw.current == nil)

-- An HDM1 client is refused by name at the start gate (task 4.1): its traffic is
-- dropped before presence/version recording, so the member reads "Missing addon".
do
	local oldWorld = W.new({ "Me", "Bob" }, "Me")
	oldWorld.classes = { Me = "WARRIOR", Bob = "MAGE" }
	oldWorld.drop = function(entry, to)
		return to == "Me" and entry.sender == "Bob-Realm"
	end
	for _, name in ipairs({ "Me", "Bob" }) do
		oldWorld.fire(name, "GROUP_ROSTER_UPDATE")
	end
	oldWorld.advance(2)
	local oldHost = oldWorld.as("Me")
	-- Bob speaks only HDM1: his HDM2 traffic never reaches the host in this world,
	-- and the injected HDM1 frames below are dropped on the protocol tag alone.
	oldHost.onAddonMessage("Hoardmark", "HDM1|VER|0.3.1", "PARTY", "Bob-Realm")
	oldHost.onAddonMessage("Hoardmark", "HDM1|HELLO|1", "PARTY", "Bob-Realm")
	assert(oldHost.queue.add(assert(oldHost.lootintake.stage(SWORD, { specs = {}, professions = {} }, ""))))
	oldWorld.drop = nil
	local verdict = oldHost.gate.verdict()
	check(
		"HDM1 member blocks the gate by name as Missing addon",
		verdict.ok == false and verdict.reason ~= nil and verdict.reason:find("Missing addon: Bob.", 1, true) ~= nil,
		tostring(verdict.reason)
	)
	check(
		"HDM1 traffic recorded no presence, version or respondent",
		oldHost.ilvl.entries["Bob-Realm"] == nil and oldHost.draw.respondents["Bob-Realm"] == nil
	)
end

S.realPrint("test_mixed_version ok")
