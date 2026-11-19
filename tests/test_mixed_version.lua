-- test_mixed_version.lua -- Hoardmark uses only the Hoardmark prefix / HDM1 tag; legacy
-- LootRoll / LRR1 traffic and retired REROLL frames are dropped while live HDM1 draws converge once.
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

-- Queue and open one draw; the peer converges over the HDM1 wire.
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

-- Legacy LootRoll / LRR1 DECLARE is ignored; canonical Hoardmark / HDM1 DECLARE lands once.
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
	local legacy = entry.text:gsub("^HDM1|", "LRR1|")
	hostNs.onAddonMessage("LootRoll", legacy, "WHISPER", "Bob-Realm")
end
local tallyRows = 0
for _ in pairs(hostNs.draw.current.tally) do
	tallyRows = tallyRows + 1
end
check("legacy DECLARE is ignored (only host row present)", tallyRows == 1)

local ipBefore = hostNs.session.row("Bob-Realm", true).ip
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
	local legacy = entry.text:gsub("^HDM1|", "LRR1|")
	peerNs.onAddonMessage("LootRoll", legacy, entry.channel, "Me-Realm")
end
world.flush()
world.advance(1)
local hostIp = hostNs.session.row("Bob-Realm").ip
local peerIp = peerNs.session.row("Bob-Realm").ip
check("winner charged contested Need price", hostIp == ipBefore + 100)
check("peer converges to the same IP", peerIp == hostIp)
check("peer logs the award once", peerNs.logs.count() == 1)
check("host logs the award once", hostNs.logs.count() == 1)
check("epochs converge", peerNs.session.state.epoch == hostNs.session.state.epoch)

-- Retired REROLL traffic is dropped: no draw reopens, nothing applies.
world.use(hostClient)
local rerolls = assert(hostNs.chunk("REROLL", "zz", { d.id, "0:99", 60 }))
for _, text in ipairs(rerolls) do
	peerNs.onAddonMessage("LootRoll", text:gsub("^HDM1|", "LRR1|"), "PARTY", "Me-Realm")
end
check("stale REROLL dropped", peerNs.draw.current == nil)

S.realPrint("test_mixed_version ok")
