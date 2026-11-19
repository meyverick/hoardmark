-- test_audit.lua -- pure and peer-side CLOSE audit verification: winner replay, price recompute,
-- local complete-standings Need ticket comparison, partial/stale-seq skips, unreadable item skips.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local CHEST = "|cffa335ee|Hitem:19019::::::::60:::::|h[Chestplate]|h|r"
local REAGENT = "|cffa335ee|Hitem:12345::::::::60:::::|h[Reagent]|h|r"

local ns = S.load(
	"core.lua",
	"group.lua",
	"cost.lua",
	"session.lua",
	"tickets.lua",
	"slotgroups.lua",
	"election.lua",
	"audit.lua"
)
S.items[19019] = { equipLoc = "INVTYPE_CHEST", ilvl = 150, req = 60, quality = 4, class = 4, subclass = 4 }
S.items[CHEST] = S.items[19019]
S.items[12345] = { equipLoc = "", ilvl = 1, req = 60, quality = 4, class = 15, subclass = 0 }
S.items[REAGENT] = S.items[12345]

-- Set local standings: Bob=0 IP (100 tickets), Me=100 IP (33 tickets).
ns.session.row("Bob-Realm", true).ip = 0
ns.session.row("Me-Realm", true).ip = 100

local function sampleDraw(overrides)
	local d = {
		id = "1:1",
		link = CHEST,
		itemId = 19019,
		winner = "Me-Realm",
		winnerTier = "N",
		startSeq = ns.session.seq(),
		record = { u = 101, S = 133, eligible = 3, claimants = 2, price = 25, itemLevel = 150 },
		tally = {
			["Bob-Realm"] = { voter = "Bob-Realm", tier = "N", tickets = 100, owned = 150, order = 1 },
			["Me-Realm"] = { voter = "Me-Realm", tier = "N", tickets = 33, owned = 75, order = 2 },
			["Cat-Realm"] = { voter = "Cat-Realm", tier = "R", tickets = 1, owned = 75, order = 3 },
		},
	}
	for k, v in pairs(overrides or {}) do
		d[k] = v
	end
	return d
end

-- 1. Matching record is silent.
do
	local diffs = ns.audit.check(sampleDraw(), true)
	check("matching record produces zero differences", #diffs == 0)
end

-- 2. Wrong winner is flagged with both published and replayed winner.
do
	local d = sampleDraw({ winner = "Bob-Realm" })
	local diffs = ns.audit.check(d, true)
	check(
		"wrong winner flagged naming published and replayed winners",
		#diffs >= 1 and diffs[1]:find("Bob-Realm", 1, true) ~= nil and diffs[1]:find("Me-Realm", 1, true) ~= nil
	)
end

-- 3. Wrong price is flagged naming both published and recomputed prices.
do
	local d = sampleDraw()
	d.record.price = 10
	local diffs = ns.audit.check(d, true)
	check(
		"wrong price flagged naming published and recomputed prices",
		#diffs == 1 and diffs[1]:find("10", 1, true) ~= nil and diffs[1]:find("25", 1, true) ~= nil
	)
end

-- 4. Ticket counts that disagree with local complete standings are flagged naming the voter.
do
	local d = sampleDraw()
	d.tally["Bob-Realm"].tickets = 50
	d.record.u = 51
	local diffs = ns.audit.check(d, true)
	check(
		"disagreeing Need ticket count flagged naming voter",
		#diffs == 1 and diffs[1]:find("Bob-Realm", 1, true) ~= nil
	)
end

-- 5. Partial standings skip ticket comparison while still checking winner and price.
do
	local d = sampleDraw()
	d.tally["Bob-Realm"].tickets = 50
	d.record.u = 51
	check("partial standings skips ticket mismatch", #ns.audit.check(d, false) == 0)
	d.record.price = 99
	local diffs = ns.audit.check(d, false)
	check("partial standings still catches price mismatch", #diffs == 1 and diffs[1]:find("price", 1, true) ~= nil)
end

-- 6. Changed seq since draw opened skips ticket comparison (e.g., resynced past VALIDATE).
do
	local d = sampleDraw({ startSeq = ns.session.seq() + 1 })
	d.tally["Bob-Realm"].tickets = 50
	d.record.u = 51
	check("seq mismatch since open skips ticket comparison", #ns.audit.check(d, true) == 0)
end

-- 7. Unreadable item skips price verification without error while still checking winner and tickets.
do
	local prev = S.items[19019]
	S.items[19019] = false
	S.items[CHEST] = false
	local d = sampleDraw()
	d.record.price = 99
	check("unreadable item skips price check", #ns.audit.check(d, true) == 0)
	d.winner = "Bob-Realm"
	check("unreadable item still checks winner", #ns.audit.check(d, true) == 1)
	S.items[19019] = prev
	S.items[CHEST] = prev
end

-- 8. Peer onClose prints one notice on mismatch, dispatches DRAW_AUDIT_MISMATCH, still applies host values,
-- and host never audits itself.
do
	local world = W.new({ "Me", "Bob" }, "Me")
	world.classes = { Me = "WARRIOR", Bob = "MAGE" }
	world.byName.Me.equipment = { [5] = { id = 19019, ilvl = 75 } }
	world.byName.Bob.equipment = { [5] = { id = 19019, ilvl = 150 } }
	local host = world.as("Me")
	local staged = assert(host.lootintake.stage(CHEST, { specs = {}, professions = {} }, ""))
	assert(host.queue.add(staged))
	local hd = assert(host.drawhost.startQueue())
	world.flush()

	local bob = world.as("Bob")
	local events = {}
	bob.on("DRAW_AUDIT_MISMATCH", function(drawObj, list)
		events[#events + 1] = { id = drawObj.id, list = list }
	end)
	S.chat = {}
	-- Craft a rigged CLOSE naming Bob-Realm with wrong price 99 when u=101 should pick Me-Realm at price 25.
	local badClose = {
		hd.id,
		"Bob-Realm",
		"N",
		"101",
		"200",
		"2",
		"2",
		"99",
		"150",
		"Bob-Realm~N~100~150~",
		"Me-Realm~N~100~75~",
	}
	bob.peerstate.onClose("Me-Realm", badClose)
	local notices = 0
	local sawNotice = false
	for _, line in ipairs(S.chat) do
		if line:find("audit mismatch on", 1, true) then
			notices = notices + 1
			if line:find(CHEST, 1, true) and line:find("Me-Realm", 1, true) then
				sawNotice = true
			end
		end
	end
	check("peer printed one audit mismatch notice naming item and difference", notices == 1 and sawNotice)
	check("peer dispatched DRAW_AUDIT_MISMATCH once", #events == 1 and #events[1].list >= 1)
	check(
		"host published values still apply on peer",
		bob.draw.current.winner == "Bob-Realm" and bob.draw.current.record.price == 99
	)
	-- Duplicate CLOSE does not repeat the notice.
	bob.peerstate.onClose("Me-Realm", badClose)
	check("duplicate CLOSE does not re-dispatch mismatch", #events == 1)

	-- Host never audits itself via peer.onClose.
	host = world.as("Me")
	local hostEvents = 0
	host.on("DRAW_AUDIT_MISMATCH", function()
		hostEvents = hostEvents + 1
	end)
	host.peerstate.onClose("Me-Realm", badClose)
	check("host never audits itself", hostEvents == 0)
end

S.realPrint("test_audit ok")
