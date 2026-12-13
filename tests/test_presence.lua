-- test_presence.lua -- presence from any valid group message and the 3s early-lock settle window.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local CHEST = "|cffa335ee|Hitem:19019::::::::60:::::|h[Chestplate]|h|r"
S.items[19019] = { equipLoc = "INVTYPE_CHEST", ilvl = 150, req = 60, quality = 4, class = 4, subclass = 4 }
S.items[CHEST] = S.items[19019]
S.items[5001] = { equipLoc = "INVTYPE_CHEST", ilvl = 75, req = 50, quality = 3, class = 4, subclass = 4 }

local function makeWorld(names, hostName)
	local world = W.new(names, hostName or names[1])
	for _, name in ipairs(names) do
		world.classes[name] = "WARRIOR"
		world.byName[name].equipment = { [5] = { id = 5001, ilvl = 75 } }
	end
	return world
end

local function startDraw(world, hostName)
	local ns = world.as(hostName or world.host)
	local staged = assert(ns.lootintake.stage(CHEST, { specs = {}, professions = {} }, ""))
	assert(ns.queue.add(staged))
	local d = assert(ns.drawhost.startQueue())
	return ns, d
end

-- 1. Facts reply restores presence: reloaded host learns respondent from FACTS and accepts declare at once.
do
	local world = makeWorld({ "Me", "Bob", "Cat" })
	local host = world.as("Me")
	host.draw.respondents = { [host.playerName()] = true }
	startDraw(world, "Me")
	world.flush()
	host = world.as("Me")
	check(
		"facts reply restores presence",
		host.draw.respondents["Bob-Realm"] == true and host.draw.respondents["Cat-Realm"] == true
	)
	local bob = world.as("Bob")
	check("Bob declares without waiting after FACTS", bob.peerstate.declare("N") == true)
	world.flush()
	host = world.as("Me")
	check("host accepted Bob immediately from FACTS presence", host.draw.current.tally["Bob-Realm"] ~= nil)
end

-- 2. A declaration proves its sender: Bob's first message to host is DECLARE -> respondent + accepted on same pass.
do
	local world = makeWorld({ "Me", "Bob", "Cat" })
	local host = world.as("Me")
	host.draw.respondents = { [host.playerName()] = true }
	world.drop = function(entry, to)
		if to == "Me" and entry.text:find("|FACTS|", 1, true) then
			return true
		end
		return false
	end
	startDraw(world, "Me")
	world.flush()
	host = world.as("Me")
	check("Bob not yet a respondent when FACTS dropped", host.draw.respondents["Bob-Realm"] == nil)
	world.drop = nil
	local bob = world.as("Bob")
	check("Bob sends first message as DECLARE", bob.peerstate.declare("N") == true)
	world.flush()
	host = world.as("Me")
	check(
		"a declaration proves its sender on the same pass",
		host.draw.respondents["Bob-Realm"] == true and host.draw.current.tally["Bob-Realm"] ~= nil
	)
end

-- 3. Version reply restores presence after takeover: new Master Looter pulls REQVER and learns respondents before draw.
do
	local world = makeWorld({ "Me", "Bob", "Cat" }, "Me")
	world.host = "Bob"
	local newHost = world.as("Bob")
	newHost.draw.respondents = { [newHost.playerName()] = true }
	world.fire("Bob", "PARTY_LOOT_METHOD_CHANGED")
	world.flush()
	newHost = world.as("Bob")
	check(
		"version reply restores presence after takeover",
		newHost.draw.respondents["Me-Realm"] == true and newHost.draw.respondents["Cat-Realm"] == true
	)
end

-- 4. Sender outside the group proves nothing.
do
	local world = makeWorld({ "Me", "Bob", "Cat" })
	local host = world.as("Me")
	host.draw.respondents = { [host.playerName()] = true }
	host.onAddonMessage("Hoardmark", "HDM1|HELLO|1", "PARTY", "Mallory-Realm")
	host.onAddonMessage("Hoardmark", "HDM1|VER|0.3.1", "PARTY", "Mallory-Realm")
	host.onAddonMessage("Hoardmark", "HDM1|FACTS|1:1|?", "WHISPER", "Mallory-Realm")
	check("sender outside the group proves nothing", host.draw.respondents["Mallory-Realm"] == nil)
end

-- 5. Early lock waits for the settle window: all known respondents declare < 3s after start; stays open until 3s,
-- and late replies arriving during settle join the voting set before early lock can fire.
do
	local world = makeWorld({ "Me", "Bob", "Cat" })
	local host = world.as("Me")
	-- Drop Cat's START initially so Cat hasn't sent FACTS yet; only Me and Bob are respondents.
	host.draw.respondents = { ["Me-Realm"] = true, ["Bob-Realm"] = true }
	world.drop = function(entry, to)
		if to == "Me" and entry.sender == "Cat-Realm" then
			return true
		end
		return false
	end
	local _, d = startDraw(world, "Me")
	world.flush()
	world.as("Me").peerstate.declare("N")
	world.as("Bob").peerstate.declare("R")
	world.flush()
	world.advance(2)
	host = world.as("Me")
	check(
		"early lock waits for the settle window even when all known respondents declared",
		host.draw.current ~= nil and host.draw.current.id == d.id and host.draw.current.phase == "open"
	)
	-- Cat replies during the settle window (at t=2s < 3s) and joins the voting set.
	world.drop = nil
	world.as("Cat").peerstate.sendFacts(world.as("Cat").draw.current, true)
	world.flush()
	world.advance(2)
	host = world.as("Me")
	check(
		"reply arriving during settle joins respondents and prevents premature lock",
		host.draw.respondents["Cat-Realm"] == true and host.draw.current ~= nil and host.draw.current.phase == "open"
	)
	-- Once Cat also declares (after settle has passed), unanimity seals cleanly.
	world.as("Cat").peerstate.declare("X")
	world.flush()
	world.advance(0.5)
	host = world.as("Me")
	check("draw seals once all respondents declare after settle", host.draw.current == nil)
end

-- 6. A reloaded host never seals alone: empty respondents except host, start draw, host votes at once
-- while three other members run the addon; draw stays open after 1s and after settle, host did not win.
do
	local world = makeWorld({ "Me", "Bob", "Cat", "Dan" })
	local host = world.as("Me")
	host.draw.respondents = { [host.playerName()] = true }
	local _, d = startDraw(world, "Me")
	check("host votes at once after reload", host.peerstate.declare("N") == true)
	world.flush()
	world.advance(1)
	host = world.as("Me")
	check(
		"reloaded host draw stays open after 1s and host did not win",
		host.draw.current ~= nil
			and host.draw.current.id == d.id
			and host.draw.current.phase == "open"
			and host.draw.current.winner == nil
	)
	check(
		"other three members became respondents before early lock",
		host.draw.respondents["Bob-Realm"] == true
			and host.draw.respondents["Cat-Realm"] == true
			and host.draw.respondents["Dan-Realm"] == true
	)
	world.advance(3)
	host = world.as("Me")
	check(
		"reloaded host draw still waits past settle for other declarations",
		host.draw.current ~= nil and host.draw.current.id == d.id and host.draw.current.winner == nil
	)
end

-- 7. Leaver and offline pruned: a disconnect prunes the respondent and tally, a leaver
-- prunes the respondent, and neither cancels the draw while online respondents remain;
-- quorum recounts over the current online respondents.
do
	S.combatNames, S.offlineNames = {}, {}
	local world = makeWorld({ "Me", "Bob", "Cat" })
	local host, d = startDraw(world, "Me")
	world.flush()
	world.as("Bob").peerstate.declare("N")
	world.flush()
	host = world.as("Me")
	check("disconnect setup tally recorded", host.draw.current.tally["Bob-Realm"] ~= nil)
	S.offlineNames = { Bob = true }
	world.fire("Me", "GROUP_ROSTER_UPDATE")
	world.flush()
	host = world.as("Me")
	check(
		"offline respondent pruned, draw stays open",
		host.draw.current ~= nil
			and host.draw.current.id == d.id
			and host.draw.respondents["Bob-Realm"] == nil
			and host.draw.current.tally["Bob-Realm"] == nil
	)
	local names = host.draw.respondentNames()
	check(
		"quorum recounts over online respondents only",
		#names == 2 and names[1] == "Cat-Realm" and names[2] == "Me-Realm"
	)
	S.offlineNames = {}
	local world2 = makeWorld({ "Me", "Bob", "Cat" })
	local host2, d2 = startDraw(world2, "Me")
	world2.flush()
	for index, name in ipairs(world2.names) do
		if name == "Bob" then
			table.remove(world2.names, index)
			break
		end
	end
	world2.fire("Me", "GROUP_ROSTER_UPDATE")
	world2.flush()
	host2 = world2.as("Me")
	check(
		"leaver_and_offline_pruned: leaver pruned, draw stays open for remaining respondents",
		host2.draw.current ~= nil
			and host2.draw.current.id == d2.id
			and host2.draw.respondents["Bob-Realm"] == nil
			and #host2.draw.respondentNames() == 2
	)
end

-- 8. Unknown names wait: a respondent name that resolves as unknown counts as absent
-- from respondentNames/quorum until a roster update names that player.
do
	S.offlineNames = {}
	local world = makeWorld({ "Me", "Bob" })
	local host = world.as("Me")
	host.draw.respondents = { [host.playerName()] = true }
	local _, d = startDraw(world, "Me")
	world.flush()
	host = world.as("Me")
	-- A presence entry for a name the roster cannot resolve (Cat is not in the group yet).
	host.draw.respondents["Cat-Realm"] = true
	local names = host.draw.respondentNames()
	check(
		"unknown_names_wait: unknown name treated as absent from respondents",
		host.draw.current ~= nil and #names == 2 and names[1] == "Bob-Realm" and names[2] == "Me-Realm"
	)
	check("unknown name does not count toward quorum", host.draw.allDeclared() == false)
	-- The roster update naming Cat makes the same respondent entry count.
	world.names[#world.names + 1] = "Cat"
	world.fire("Me", "GROUP_ROSTER_UPDATE")
	world.flush()
	host = world.as("Me")
	local named = host.draw.respondentNames()
	check(
		"unknown_names_wait: roster update naming the player admits the respondent",
		host.draw.current ~= nil
			and host.draw.current.id == d.id
			and #named == 3
			and named[1] == "Bob-Realm"
			and named[2] == "Cat-Realm"
			and named[3] == "Me-Realm"
	)
end

-- 9. Non-addon member excluded: a group member who never handshakes does not block the
-- lock, and is listed as a non-voter rather than a respondent.
do
	S.offlineNames = {}
	local world = makeWorld({ "Me", "Bob", "Cat" })
	local host = world.as("Me")
	host.draw.respondents = { [host.playerName()] = true }
	-- Cat presents as a member without the addon: nothing Cat sends ever reaches the host.
	world.drop = function(entry, to)
		return to == "Me" and entry.sender == "Cat-Realm"
	end
	startDraw(world, "Me")
	world.flush()
	world.drop = nil
	host = world.as("Me")
	local nonVoters = host.draw.nonVoters()
	check(
		"non_addon_excluded: member without the addon is not a respondent and listed as non-voter",
		host.draw.respondents["Cat-Realm"] == nil
			and #nonVoters == 1
			and nonVoters[1] == "Cat-Realm"
			and host.draw.respondents["Bob-Realm"] == true
	)
	-- The draw does not wait for Cat: Me+Bob declaring seals it past the settle window.
	world.as("Me").peerstate.declare("R")
	world.as("Bob").peerstate.declare("R")
	world.flush()
	world.advance(4)
	host = world.as("Me")
	check("non_addon_excluded: quorum seals over addon respondents without the non-voter", host.draw.current == nil)
end

-- 10. Late joiner mid-draw: a player with the addon joining (or rejoining) while a draw
-- collects receives the open draw with its tags and may declare on it.
do
	S.offlineNames = {}
	local world = makeWorld({ "Me", "Bob", "Cat" })
	local host = world.as("Me")
	local staged =
		assert(host.lootintake.stage(CHEST, { specs = { "Warrior:All" }, professions = { "Mining" } }, "tank first"))
	assert(host.queue.add(staged))
	local d = assert(host.drawhost.startQueue())
	world.flush()
	world.advance(1)
	-- Bob loses his local draw state (fresh join), then a roster update re-syncs him.
	local bob = world.as("Bob")
	bob.draw.clear()
	bob.draw.respondents = {}
	world.fire("Bob", "GROUP_ROSTER_UPDATE")
	world.advance(2)
	bob = world.as("Bob")
	check(
		"late_joiner_receives_draw: open draw arrives with its filter tags and note intact",
		bob.draw.current ~= nil
			and bob.draw.current.id == d.id
			and bob.draw.current.phase == "open"
			and bob.draw.current.filter.specs[1] == "Warrior:All"
			and bob.draw.current.filter.professions[1] == "Mining"
			and bob.draw.current.note == "tank first"
			and next(bob.draw.current.tally) == nil
	)
	check("late joiner declares while collecting", bob.peerstate.declare("N") == true)
	world.flush()
	host = world.as("Me")
	check(
		"late_joiner_receives_draw: host accepts the late declaration",
		host.draw.current ~= nil
			and host.draw.current.tally["Bob-Realm"] ~= nil
			and host.draw.current.tally["Bob-Realm"].tier == "N"
	)
end

S.realPrint("test_presence ok")
