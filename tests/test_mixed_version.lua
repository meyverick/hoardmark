-- test_mixed_version.lua -- mixed Hoardmark + legacy LootRoll raid: every message the
-- addon sends carries the Hoardmark prefix / HDM1 tag, while legacy-tagged
-- duplicates of live traffic converge identically and never double-apply.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local SWORD = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"

local world = W.new({ "Me", "Bob" }, "Me")
world.classes = { Me = "WARRIOR", Bob = "MAGE" }
for _, name in ipairs({ "Me", "Bob" }) do
	world.fire(name, "GROUP_ROSTER_UPDATE")
end
world.advance(2)

-- Queue and open one draw; the peer converges over the new wire.
local hostNs, hostClient = world.as("Me")
local staged = assert(hostNs.lootintake.stage(SWORD, { specs = {}, professions = {} }, ""))
assert(hostNs.queue.add(staged))
local d = assert(hostNs.drawhost.startQueue())
world.flush()
world.advance(1)
local peerNs, peerClient = world.as("Bob")
check("peer holds the draw", peerNs.draw.current and peerNs.draw.current.id == d.id)

-- All traffic the addon sends uses the new identity.
for _, entry in ipairs(S.sent) do
	check("send prefix is Hoardmark", entry.prefix == "Hoardmark")
end

-- Declarations: host locally, peer over the wire; a legacy-tagged duplicate of the
-- peer's DECLARE reaches the host first and must not double-count.
hostNs = world.as("Me")
hostNs.peerstate.declare("N")
S.sent = {}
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
	hostNs.onAddonMessage("LootRoll", legacy, entry.channel, "Bob-Realm")
end
local tallyRows = 0
for _ in pairs(hostNs.draw.current.tally) do
	tallyRows = tallyRows + 1
end
check("legacy DECLARE duplicate never double-counts", tallyRows == 2)
-- Bob outranks on priority, so the unanimous seal charges him deterministically.
local ipBefore = hostNs.session.row("Bob-Realm", true).ip
hostNs.session.row("Bob-Realm", true).ep = 700
S.sent = {}
local validates = {}
world.drop = function(entry)
	if entry.text:find("|VALIDATE|", 1, true) then
		validates[#validates + 1] = entry
	end
	return false
end
world.flush()
world.advance(1)
world.drop = nil
-- Unanimity auto-seals at once: the charge lands once and legacy VALIDATE duplicates
-- never double-apply.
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
check("winner charged full cost", hostIp == ipBefore + d.cost)
check("legacy VALIDATE duplicate never double-charges", peerIp == hostIp)
check("peer logs the award once", peerNs.logs.count() == 1)
check("host logs the award once", hostNs.logs.count() == 1)
check("epochs converge", peerNs.session.state.epoch == hostNs.session.state.epoch)

-- Retired REROLL traffic is a tolerant drop: no draw reopens, nothing applies.
world.use(hostClient)
local rerolls = assert(hostNs.chunk("REROLL", "zz", { d.id, "0:99", 60 }))
for _, text in ipairs(rerolls) do
	peerNs.onAddonMessage("LootRoll", text:gsub("^HDM1|", "LRR1|"), "PARTY", "Me-Realm")
end
check("stale REROLL dropped", peerNs.draw.current == nil)

S.realPrint("test_mixed_version ok")
