-- test_profilebind.lua -- sticky per-character profile binding, settled guild readings,
-- loading refusals and 30s notice, deferred switches during draws, non-destructive switches.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local CHEST = "|cffa335ee|Hitem:19019::::::::60:::::|h[Chestplate]|h|r"
S.items[19019] = { equipLoc = "INVTYPE_CHEST", ilvl = 150, req = 60, quality = 4, class = 4, subclass = 4 }
S.items[CHEST] = S.items[19019]

local function freshClient(db, char)
	local ns = S.fullLoad()
	if db then
		_G.HoardmarkDB = db
	end
	if char then
		_G.HoardmarkChar = char
	end
	S.setGroup({ "Alice" })
	S.lootMethod = { 2, 0, nil }
	return ns
end

-- 0. Pure reading() and plan() truth table.
do
	local ns = S.load("core.lua", "profilebind.lua")
	local pb = ns.profilebind
	local rLocal = pb.reading({ inGuild = false, guildName = nil, guildKey = nil, localKey = "local:Me-Alliance" })
	local rGuild =
		pb.reading({ inGuild = true, guildName = "Watch", guildKey = "guild:Watch-R-Alliance", localKey = "local:Me" })
	local rUnsettled = pb.reading({ inGuild = true, guildName = nil, guildKey = nil, localKey = "local:Me" })
	check("reading settled local when not in guild", rLocal.settled == true and rLocal.key == "local:Me-Alliance")
	check("reading settled guild when name present", rGuild.settled == true and rGuild.key == "guild:Watch-R-Alliance")
	check("reading unsettled when in guild without name", rUnsettled.settled == false)

	check("plan nil + unsettled -> loading", pb.plan(nil, rUnsettled, false) == "loading")
	check("plan nil + settled -> bind", pb.plan(nil, rGuild, false) == "bind")
	check("plan key + unsettled -> keep", pb.plan("guild:Watch-R-Alliance", rUnsettled, false) == "keep")
	check("plan key + matching settled -> keep", pb.plan("guild:Watch-R-Alliance", rGuild, false) == "keep")
	check(
		"plan guild key + not-in-guild before stable -> hold",
		pb.plan("guild:Watch-R-Alliance", rLocal, false, false) == "hold"
	)
	check(
		"plan guild key + stable not-in-guild + no draw -> switch",
		pb.plan("guild:Watch-R-Alliance", rLocal, false, true) == "switch"
	)
	check(
		"plan guild key + stable not-in-guild + open draw -> defer",
		pb.plan("guild:Watch-R-Alliance", rLocal, true, true) == "defer"
	)
	check(
		"plan guild key + other guild name -> switch without a hold",
		pb.plan("guild:Old-R-Alliance", rGuild, false, false) == "switch"
	)
	check(
		"plan local key + guild name -> switch without a hold",
		pb.plan("local:Me-Alliance", rGuild, false, false) == "switch"
	)
end

-- 1. Remembered key binds before the guild name is ready; nothing writes to a local profile.
-- 2. Late guild name matching the remembered key changes nothing and prints no notice.
do
	local db = {}
	local char = {}
	S.inGuild = true
	S.guild = "Night Watch"
	S.faction = "Alliance"
	local ns1 = freshClient(db, char)
	S.login()
	ns1.session.row("Alice-Realm", true).need = 85
	local guildKey = ns1.session.key
	check("initial guild key remembered", char.lastKey == guildKey and guildKey:find("^guild:Night Watch") ~= nil)

	-- Reload while IsInGuild() is true but GetGuildInfo("player") is still nil.
	S.inGuild = true
	S.guild = function()
		return nil
	end
	local ns2 = freshClient(db, char)
	S.chat = {}
	S.login()
	check(
		"remembered key binds at once before guild name is ready",
		ns2.session.loading == false and ns2.session.key == guildKey and ns2.session.row("Alice-Realm").need == 85
	)
	local localCount = 0
	for k in pairs(db.profiles) do
		if k:find("^local:") then
			localCount = localCount + 1
		end
	end
	check("nothing written to a local profile while unsettled", localCount == 0)

	-- Guild name arrives matching the remembered key: nothing changes and no notice appears.
	S.guild = "Night Watch"
	S.fire("PLAYER_GUILD_UPDATE", "player")
	local notices = 0
	for _, line in ipairs(S.chat) do
		if line:find("profile changed", 1, true) then
			notices = notices + 1
		end
	end
	check(
		"late guild name matching remembered key changes nothing and stays silent",
		ns2.session.key == guildKey and ns2.session.row("Alice-Realm").need == 85 and notices == 0
	)
end

-- 3. First load waits for a settled reading: loading state, refusals, loading line in Standings,
-- 30s unavailable notice once, then binds when guild name arrives and refreshes views.
do
	local db = {}
	local char = {}
	S.inGuild = true
	S.guild = nil
	S.faction = "Alliance"
	local ns = freshClient(db, char)
	S.chat = {}
	S.login()
	check("first unsettled load stays in loading state", ns.session.loading == true and ns.session.key == nil)
	check("no profile created in db while loading", next(db.profiles) == nil)
	check(
		"ledger adjust refused while loading",
		select(2, ns.mut.adjust("Alice-Realm", 10, "Correction")) == "standings are loading"
	)
	check("new session refused while loading", select(2, ns.mut.newSession("Correction")) == "standings are loading")
	check("draw start refused while loading", ns.drawhost.clearUnits() == "standings are loading")
	ns.tool.open("standings")
	check(
		"Standings tab displays loading line",
		ns.standingsView.page.lock.text:find("loading", 1, true) ~= nil
			and ns.standingsInspector.lock.text:find("loading", 1, true) ~= nil
	)

	-- After 30 seconds without settling, one notice tells the player guild data is unavailable and to reload.
	for _ = 1, 32 do
		S.advance(1)
	end
	local unavail = 0
	for _, line in ipairs(S.chat) do
		if line:find("guild data is unavailable", 1, true) and line:find("reload", 1, true) then
			unavail = unavail + 1
		end
	end
	check("30s unsettled loading prints one unavailable notice", unavail == 1)
	for _ = 1, 35 do
		S.advance(1)
	end
	local unavailAfter = 0
	for _, line in ipairs(S.chat) do
		if line:find("guild data is unavailable", 1, true) then
			unavailAfter = unavailAfter + 1
		end
	end
	check("unavailable notice is not repeated", unavailAfter == 1)

	-- Guild name arrives: binds profile, clears loading, remembers key, refreshes Standings view.
	local boundEvents = 0
	ns.on("PROFILE_BOUND", function()
		boundEvents = boundEvents + 1
	end)
	S.guild = "Iron Guard"
	S.fire("PLAYER_GUILD_UPDATE", "player")
	check(
		"profile binds when guild name arrives",
		ns.session.loading == false
			and ns.session.key == "guild:Iron Guard-Cluster9Realm-Alliance"
			and char.lastKey == ns.session.key
			and boundEvents == 1
	)
	check("Standings view refreshed on PROFILE_BOUND", ns.standingsView.page.lock.text == "")
	check("mutations succeed after profile binds", ns.mut.adjust("Alice-Realm", 20, "Correction") ~= nil)
end

-- 4. First load without a guild binds local profile at once.
do
	local db = {}
	local char = {}
	S.inGuild = false
	S.guild = nil
	S.faction = "Alliance"
	local ns = freshClient(db, char)
	S.chat = {}
	S.login()
	check(
		"first load without guild binds local profile immediately",
		ns.session.loading == false
			and ns.session.key == "local:Me-Realm-Alliance"
			and char.lastKey == "local:Me-Realm-Alliance"
	)
end

-- 5. Leaving a guild is a settled reading: binds local, announces once naming both profiles,
-- and both profiles survive (returning to guild binds it again with standings intact).
do
	local db = {}
	local char = {}
	S.inGuild = true
	S.guild = "Night Watch"
	S.faction = "Alliance"
	local ns1 = freshClient(db, char)
	S.login()
	ns1.session.row("Alice-Realm", true).need = 140
	local guildKey = ns1.session.key

	-- Character leaves guild and reloads: the guild key holds until the reading is stable.
	S.inGuild = false
	S.guild = nil
	local ns2 = freshClient(db, char)
	S.chat = {}
	S.login()
	local localKey = "local:Me-Realm-Alliance"
	check(
		"guild key holds at load while the not-in-guild reading is new",
		ns2.session.key == guildKey and char.lastKey == guildKey and ns2.session.row("Alice-Realm").need == 140
	)
	for _ = 1, 20 do
		S.advance(1)
	end
	local changeNotices = 0
	local namedBoth = false
	for _, line in ipairs(S.chat) do
		if line:find("Standings profile changed", 1, true) then
			changeNotices = changeNotices + 1
			if line:find(guildKey, 1, true) and line:find(localKey, 1, true) then
				namedBoth = true
			end
		end
	end
	check(
		"leaving a guild binds local profile and announces once naming both profiles",
		ns2.session.key == localKey and char.lastKey == localKey and changeNotices == 1 and namedBoth
	)
	check("local profile starts fresh", ns2.session.row("Alice-Realm") == nil)
	check("old guild profile survives intact in saved storage", db.profiles[guildKey].rows["Alice-Realm"].need == 140)

	-- Returning to the guild re-binds it with its original standings intact.
	S.inGuild = true
	S.guild = "Night Watch"
	S.fire("PLAYER_GUILD_UPDATE", "player")
	check(
		"returning to guild binds saved guild standings again",
		ns2.session.key == guildKey and ns2.session.row("Alice-Realm").need == 140
	)
end

-- 6. Key change waits for an open draw, then applies and announces when the draw finishes.
do
	local db = {}
	local char = {}
	S.inGuild = true
	S.guild = "Night Watch"
	S.faction = "Alliance"
	local ns = freshClient(db, char)
	S.login()
	-- Gate-ready fixtures for the draw below (Alice's version, facts, canuse).
	for _, name in ipairs({ "Me", "Alice" }) do
		S.setFacts(name, {
			class = name == "Me" and "WARRIOR" or "MAGE",
			level = 60,
			spec = { active = false, second = false },
			professions = {},
		})
		S.facts[name .. "-Realm"] = S.facts[name]
		S.setFactAnswer(name, "canuse", 19019, true)
		S.factAnswers[name .. "-Realm"] = S.factAnswers[name]
	end
	ns.onAddonMessage("Hoardmark", assert(ns.encode("VER", { "0.1.0" })), "PARTY", "Alice-Realm")
	ns.session.row("Alice-Realm", true).need = 55
	local guildKey = ns.session.key

	-- Open a draw.
	local staged = assert(ns.lootintake.stage(CHEST, { specs = {}, professions = {} }, ""))
	assert(ns.queue.add(staged))
	assert(ns.drawhost.startQueue())
	check("draw is open", ns.draw.isOpen() == true)

	-- A stable not-in-guild reading occurs mid-draw: deferred, guild profile stays in use, no announcement yet.
	S.chat = {}
	S.inGuild = false
	S.guild = nil
	S.fire("PLAYER_GUILD_UPDATE", "player")
	for _ = 1, 20 do
		S.advance(1)
	end
	check("draw still open after the leave window", ns.draw.isOpen() == true)
	check("profile switch deferred while draw is open", ns.session.key == guildKey and char.lastKey == guildKey)
	local earlyNotices = 0
	for _, line in ipairs(S.chat) do
		if line:find("Standings profile changed", 1, true) then
			earlyNotices = earlyNotices + 1
		end
	end
	check("no profile switch announcement during open draw", earlyNotices == 0)

	-- Draw ends: switch applies immediately and announces once.
	ns.draw.clear()
	ns.dispatch("DRAW_FINISHED")
	local localKey = "local:Me-Realm-Alliance"
	local afterNotices = 0
	for _, line in ipairs(S.chat) do
		if
			line:find("Standings profile changed", 1, true)
			and line:find(guildKey, 1, true)
			and line:find(localKey, 1, true)
		then
			afterNotices = afterNotices + 1
		end
	end
	check(
		"deferred switch applies and announces once after draw finishes",
		ns.session.key == localKey and char.lastKey == localKey and afterNotices == 1
	)
	check("guild profile remains saved after deferred switch", db.profiles[guildKey].rows["Alice-Realm"].need == 55)
end

-- 7. A brief not-in-guild reading at load never moves a guild character off its remembered key.
do
	local db = {}
	local char = {}
	S.inGuild = true
	S.guild = "Night Watch"
	S.faction = "Alliance"
	local ns1 = freshClient(db, char)
	S.login()
	ns1.session.row("Alice-Realm", true).need = 90
	local guildKey = ns1.session.key

	-- Reload: the guild flag reads false for a few seconds, then the guild data arrives.
	S.inGuild = false
	S.guild = nil
	local ns2 = freshClient(db, char)
	S.chat = {}
	S.login()
	for _ = 1, 6 do
		S.advance(1)
	end
	S.inGuild = true
	S.guild = "Night Watch"
	S.fire("PLAYER_GUILD_UPDATE", "player")
	for _ = 1, 30 do
		S.advance(1)
	end
	local localCount, notices = 0, 0
	for k in pairs(db.profiles) do
		if k:find("^local:") then
			localCount = localCount + 1
		end
	end
	for _, line in ipairs(S.chat) do
		if line:find("Standings profile changed", 1, true) then
			notices = notices + 1
		end
	end
	check(
		"brief not-in-guild reading keeps the guild profile, silent and with no local profile",
		ns2.session.key == guildKey
			and char.lastKey == guildKey
			and ns2.session.row("Alice-Realm").need == 90
			and localCount == 0
			and notices == 0
	)
end

-- 8. Missing or placeholder identity at early ADDON_LOADED never binds synthetic keys and settles later.
do
	local origFaction = _G.UnitFactionGroup
	local cases = {
		{ label = "nil realm", realm = nil, faction = "Alliance", player = "Me" },
		{ label = "empty realm", realm = "", faction = "Alliance", player = "Me" },
		{ label = "nil faction", realm = "Cluster9Realm", faction = nil, player = "Me" },
		{ label = "empty faction", realm = "Cluster9Realm", faction = "", player = "Me" },
		{ label = "Neutral faction", realm = "Cluster9Realm", faction = "Neutral", player = "Me" },
		{ label = "nil player", realm = "Cluster9Realm", faction = "Alliance", player = nil },
		{ label = "empty player", realm = "Cluster9Realm", faction = "Alliance", player = "" },
		{ label = "Unknown player", realm = "Cluster9Realm", faction = "Alliance", player = "Unknown" },
	}
	for _, case in ipairs(cases) do
		local db = {}
		local char = {}
		local nsCase = freshClient(db, char)
		S.inGuild = false
		S.guild = nil
		S.normalizedRealm = case.realm
		S.members.player = case.player
		_G.UnitFactionGroup = function()
			return case.faction
		end
		S.fire("ADDON_LOADED", "Hoardmark")
		check(
			case.label .. " holds in loading with zero synthetic profiles",
			nsCase.session.loading == true
				and nsCase.session.key == nil
				and char.lastKey == nil
				and next(db.profiles) == nil
		)
	end

	-- Once identity globals populate, binding settles cleanly onto the real key.
	local db = {}
	local char = {}
	local nsSettle = freshClient(db, char)
	S.inGuild = true
	S.guild = "Night Watch"
	S.normalizedRealm = nil
	S.members.player = "Unknown"
	_G.UnitFactionGroup = function()
		return "Neutral"
	end
	S.fire("ADDON_LOADED", "Hoardmark")
	check("unsettled early load creates no profiles", next(db.profiles) == nil and nsSettle.session.loading == true)

	S.normalizedRealm = "Cluster9Realm"
	S.members.player = "Me"
	S.faction = "Alliance"
	_G.UnitFactionGroup = origFaction
	S.fire("PLAYER_LOGIN")
	local expectedGuild = "guild:Night Watch-Cluster9Realm-Alliance"
	check(
		"populated identity settles cleanly onto guild key",
		nsSettle.session.loading == false and nsSettle.session.key == expectedGuild and char.lastKey == expectedGuild
	)
end

S.normalizedRealm = "Cluster9Realm"
S.members.player = "Me"
S.faction = "Alliance"
S.inGuild = nil
S.guild = nil
S.realPrint("test_profilebind ok")
