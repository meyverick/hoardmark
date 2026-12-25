-- test_handoff_lootframe.lua -- plain Blizzard LootFrame self-loot (LOOT_SLOT_CLEARED with no
-- GiveMasterLoot snapshot): a corpse slot the Master Looter loots to self clears a matching
-- corpse-origin self-win handoff, never touches another winner's entry, records the drop as
-- self-bagged when no self handoff is pending yet (so a later seal still skips), and never
-- double-handles a slot that did carry a GiveMasterLoot snapshot.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ITEM = "|cffa335ee|Hitem:20001::::::::60:::::|h[Epic A]|h|r"
S.items[ITEM] = { name = "Epic A", quality = 4, equipLoc = "", ilvl = 80, req = 60, class = 15, subclass = 0 }
S.items[20001] = S.items[ITEM]

local function resetLoot()
	S.combat, S.sealedCombat = false, false
	S.combatNames, S.offlineNames = {}, {}
	S.tradeItems, S.tradeClicks, S.pickups = {}, {}, {}
	S.tradeCompleteType = nil
	S.bags, S.bagSlots, S.equipment = {}, {}, {}
	S.lootThreshold = 1
	_G.TradeFrameRecipientNameText = nil
	S.masterLootCandidates, S.giveMasterLootCalls = {}, {}
	S.isMasterLooter = true
	S.loot, S.lootSources = {}, {}
end

local function group(names)
	local world = W.new(names, names[1])
	for _, name in ipairs(names) do
		world.classes[name] = "WARRIOR"
		world.byName[name].equipment = {}
	end
	for _, name in ipairs(names) do
		world.fire(name, "GROUP_ROSTER_UPDATE")
	end
	world.advance(2)
	return world
end

local function recordSounds(host)
	local played = {}
	local play = host.sound and host.sound.play
	if play then
		host.sound.play = function(voice)
			played[#played + 1] = voice
			return play(voice)
		end
	end
	return played
end

local function chatText()
	return table.concat(S.chat, "\n")
end

-- Stage a live corpse on the host client and fire LOOT_OPENED. The high loot threshold
-- keeps lootintake automatic staging out of these blocks.
local function openLoot(world, slots)
	local loot, sources, candidates = {}, {}, {}
	for index, slot in ipairs(slots) do
		loot[index] = slot.link or ITEM
		sources[index] = slot.source
		candidates[index] = slot.candidates
	end
	world.byName.Me.loot = loot
	world.byName.Me.lootSources = sources
	world.byName.Me.lootThreshold = 99
	world.as("Me")
	S.masterLootCandidates = candidates
	world.fire("Me", "LOOT_OPENED")
	return world.as("Me")
end

local function sealOpenDraw(world)
	for _, name in ipairs(world.names) do
		world.as(name).peerstate.declare("N")
	end
	world.flush()
	world.advance(3)
	return world.as(world.host)
end

local lastClaimant = function(_, high)
	return high
end

-- Seal one corpse-origin draw the Master Looter wins outright.
local function sealCorpseSelfWin(world, sourceGuid)
	local host = world.as("Me")
	host.draw.random = lastClaimant
	local item = assert(host.lootintake.stage(ITEM, { specs = {}, professions = {} }, "", {
		origin = "loot",
		sourceGuid = sourceGuid,
	}))
	assert(host.queue.add(item))
	assert(host.drawhost.startQueue())
	world.flush()
	world.advance(1)
	sealOpenDraw(world)
	return world.as("Me")
end

-- Plain LootFrame self-loot (no GiveMasterLoot) clears the matching corpse self-win.
do
	resetLoot()
	local world = group({ "Me", "Bob", "Cat" })
	local host = sealCorpseSelfWin(world, "srcSelf")
	check(
		"corpse self-win pending before the lootframe clear",
		host.handoff.count() == 1 and host.handoff.pending()[1].winner == "Me-Realm"
	)
	host = openLoot(world, { { source = "srcSelf", candidates = { "Me", "Bob" } } })
	local played = recordSounds(host)
	S.chat = {}
	world.fire("Me", "LOOT_SLOT_CLEARED", 1)
	host = world.as("Me")
	check(
		"lootframe_self_loot_clears_corpse_self_win: slot clear with no GiveMasterLoot clears the self handoff",
		host.handoff.count() == 0
			and #S.giveMasterLootCalls == 0
			and chatText():find("Handoff delivered", 1, true) ~= nil
			and played[#played] == "complete"
	)
end

-- The same no-snapshot clear must never touch another winner's pending entry.
do
	resetLoot()
	local world = group({ "Me", "Bob" })
	local host = world.as("Me")
	local entry = assert(host.handoff.add({
		drawId = "lf2",
		link = ITEM,
		itemId = 20001,
		name = "Epic A",
		quality = 4,
		winner = "Bob-Realm",
		tier = "N",
		charged = 10,
	}))
	host = openLoot(world, { { source = "src1", candidates = { "Me", "Bob" } } })
	S.chat = {}
	world.fire("Me", "LOOT_SLOT_CLEARED", 1)
	host = world.as("Me")
	check(
		"lootframe_self_loot_never_clears_other_winner: no-snapshot clear keeps Bob's handoff pending",
		host.handoff.count() == 1
			and host.handoff.pending()[1] == entry
			and chatText():find("Handoff delivered", 1, true) == nil
	)
end

-- Self-looting before any draw seals records the drop bagged, so the later self-win skips.
do
	resetLoot()
	local world = group({ "Me", "Bob", "Cat" })
	local host = openLoot(world, { { source = "srcSelf", candidates = { "Me", "Bob" } } })
	world.fire("Me", "LOOT_SLOT_CLEARED", 1)
	host = sealCorpseSelfWin(world, "srcSelf")
	check(
		"lootframe_self_loot_before_seal_skips_handoff: pre-seal lootframe self-loot suppresses the self handoff",
		host.handoff.count() == 0 and host.session.row("Me-Realm").need > 0
	)
	host = sealCorpseSelfWin(world, "srcSelf")
	check(
		"lootframe_self_loot_before_seal_skips_handoff: the bagged record is consumed once, so a later corpse self-win enqueues",
		host.handoff.count() == 1 and host.handoff.pending()[1].sourceGuid == "srcSelf"
	)
end

-- A slot with a GiveMasterLoot snapshot is handled by the snapshot path alone: exactly one
-- of two identical self-win handoffs clears, with exactly one delivery notice.
do
	resetLoot()
	local world = group({ "Me", "Bob", "Cat" })
	local host = sealCorpseSelfWin(world, "srcSelf")
	local first = host.handoff.pending()[1]
	host = sealCorpseSelfWin(world, "srcSelf")
	local second = host.handoff.pending()[2]
	check("two identical corpse self-wins pending", host.handoff.count() == 2 and first ~= second)
	host = openLoot(world, { { source = "srcSelf", candidates = { "Me", "Bob" } } })
	S.chat = {}
	check("assign the first self-win", host.lootassign.assign(first) == true)
	world.fire("Me", "LOOT_SLOT_CLEARED", 1)
	host = world.as("Me")
	local text = chatText()
	local _, notices = text:gsub("Handoff delivered", "")
	check(
		"lootframe_clear_with_snapshot_not_double_handled: only the snapshot-verified entry clears, once",
		host.handoff.count() == 1 and host.handoff.pending()[1] == second and notices == 1
	)
end

-- An expired GiveMasterLoot snapshot is still proof an assignment was issued for the slot:
-- its late clear must not be read as the Master Looter looting to self.
do
	resetLoot()
	local world = group({ "Me", "Bob", "Cat" })
	local host = sealCorpseSelfWin(world, "srcSelf")
	local selfEntry = host.handoff.pending()[1]
	check("corpse self-win pending before the expired-snapshot clear", host.handoff.count() == 1)
	host = openLoot(world, { { source = "srcSelf", candidates = { "Me", "Bob", "Cat" } } })
	GiveMasterLoot(1, 2)
	S.clock = S.clock + 6
	world.fire("Me", "LOOT_SLOT_CLEARED", 1)
	host = world.as("Me")
	check(
		"lootframe_expired_snapshot_not_treated_as_self_loot: late clear for Bob keeps the self-win pending and records nothing bagged",
		host.handoff.count() == 1
			and host.handoff.pending()[1] == selfEntry
			and host.lootassign.consumeSelfBagged(20001, "srcSelf") == false
	)
end

print = S.realPrint
io.write("test_handoff_lootframe ok\n")
