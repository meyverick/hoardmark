-- test_gate.lua -- the start gate (design D3): people check at chain start, known-fact
-- verdict per queued item, question window and re-ask budget, named blockers, Refresh.
local S = assert(loadfile("tests/stub.lua"))()
local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end
local function fresh(others, ownVersion)
	S.resetFacts()
	S.factAskLog = {}
	S.offlineNames = {}
	S.combatNames = {}
	S.factAskDeferred = false
	S.addonVersion = ownVersion or "0.3.1"
	S.lootMethod = { 2, 0, nil }
	S.setGroup(others or {})
	local ns = S.fullLoad()
	ns.session.loadSaved({})
	S.sent, S.chat, S.announced = {}, {}, {}
	S.fire("PLAYER_LOGIN")
	S.sent = {}
	return ns
end
local function seedPlayer(name, classToken, spec, professions)
	S.setFacts(name, {
		class = classToken,
		level = 60,
		spec = spec,
		professions = professions or {},
	})
	S.facts[name .. "-Realm"] = S.facts[name]
end
local function seedAnswer(name, kind, itemId, value)
	S.setFactAnswer(name, kind, itemId, value)
	S.factAnswers[name .. "-Realm"] = S.factAnswers[name]
end
local function seedPair(itemId, kind, value)
	seedPlayer("Me", "WARRIOR", { active = false, second = false })
	seedPlayer("Bob", "WARRIOR", { active = false, second = false })
	seedAnswer("Me", kind, itemId, value)
	seedAnswer("Bob", kind, itemId, value)
end
local function hear(ns, name, version)
	local text = assert(ns.encode("VER", { version }))
	ns.onAddonMessage("Hoardmark", text, "PARTY", name .. "-Realm")
end
local function stage(ns, itemId, name, filter, requiredLevel)
	local entry = ns.queue.add({
		link = "|cffa335ee|Hitem:" .. itemId .. "::::::::60:::::|h[" .. name .. "]|h|r",
		itemId = itemId,
		name = name,
		quality = 4,
		requiredLevel = requiredLevel or 60,
		filter = filter or { specs = {}, professions = {} },
		note = "",
	})
	return assert(entry)
end
local function ready(ns, itemId, name, filter)
	seedPair(itemId, "canuse", true)
	hear(ns, "Bob", "0.3.1")
	stage(ns, itemId, name, filter)
end
local function reason(ns)
	local verdict = ns.gate.verdict()
	return verdict.ok, verdict.reason, verdict
end
local function asksFor(player, kind, itemId)
	local out = {}
	for _, entry in ipairs(S.factAskLog or {}) do
		if entry.player == player and entry.kind == kind and entry.itemId == itemId then
			out[#out + 1] = entry.at
		end
	end
	return out
end
local function tickSeconds(seconds)
	for _ = 1, seconds do
		S.advance(1)
	end
end
local EMPTY = { specs = {}, professions = {} }
local GEAR = { specs = { "Warrior:All" }, professions = {} }
local ARMS = { specs = { "Warrior:Arms" }, professions = {} }
local RECIPE = { specs = {}, professions = { "Alchemy" }, recipe = { skill = 100, profession = "Alchemy" } }
local MOUNT = { specs = {}, professions = {}, collect = "mount" }
-- check: start_opens_when_both_checks_pass
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", { active = "Arms", second = false })
	seedPlayer("Bob", "WARRIOR", { active = "Arms", second = false })
	seedAnswer("Me", "canuse", 1001, true)
	seedAnswer("Bob", "canuse", 1001, true)
	hear(ns, "Bob", "0.3.1")
	stage(ns, 1001, "Gate Sword", GEAR)
	local ok, why = reason(ns)
	check("verdict clear with no reason", ok == true and why == nil)
	local d, startWhy = ns.actions.start()
	check(
		"first draw opens at once",
		d ~= nil and ns.draw.current ~= nil and ns.draw.current.itemId == 1001,
		tostring(startWhy)
	)
end
-- check: outdated_member_blocks_start_named
do
	local ns = fresh({ "Bob" })
	seedPair(1002, "canuse", true)
	hear(ns, "Bob", "0.1.0")
	stage(ns, 1002, "Old Sword", GEAR)
	local ok, why = reason(ns)
	check(
		"reason names member and both versions",
		ok == false and why ~= nil and why:find("Outdated (0.1.0 < 0.3.1): Bob.", 1, true) ~= nil,
		tostring(why)
	)
	check("no draw opens", ns.actions.start() == nil and ns.draw.current == nil)
end
-- check: outdated_master_looter_blocks_start
do
	local ns = fresh({ "Bob" }, "0.1.0")
	ready(ns, 1003, "New Sword", GEAR)
	local ok, why = reason(ns)
	check(
		"ML named with both versions",
		ok == false and why ~= nil and why:find("Outdated (0.1.0 < 0.3.1): Me.", 1, true) ~= nil,
		tostring(why)
	)
end
-- check: offline_member_blocks_start_named
do
	local ns = fresh({ "Bob" })
	ready(ns, 1004, "Offline Sword", GEAR)
	S.offlineNames = { Bob = true }
	local ok, why = reason(ns)
	check(
		"offline member named",
		ok == false and why ~= nil and why:find("Offline: Bob.", 1, true) ~= nil,
		tostring(why)
	)
	check("button and slash both refused", ns.actions.start() == nil and ns.draw.current == nil)
	S.offlineNames = {}
end
-- check: non_addon_member_blocks_start
do
	local ns = fresh({ "Bob" })
	seedPair(1005, "canuse", true)
	stage(ns, 1005, "Quiet Sword", GEAR)
	local ok, why = reason(ns)
	check(
		"silent member reads as missing the addon",
		ok == false and why ~= nil and why:find("Missing addon: Bob.", 1, true) ~= nil,
		tostring(why)
	)
end
-- check: no_control_bypasses_gate
do
	local ns = fresh({ "Bob" })
	seedPair(1006, "canuse", true)
	stage(ns, 1006, "Blocked Sword", GEAR)
	reason(ns) -- settle gate ready-traffic (version pull, watches)
	S.sent = {}
	S.factAskLog = {}
	local _, whyA = ns.actions.start()
	local _, whyB = ns.drawhost.startQueue()
	local _, whyC = ns.createView.validateAndRoll()
	SlashCmdList.HOARDMARK("start")
	local printed = S.chat[#S.chat] or ""
	check(
		"every control refused with the same named reason",
		whyA ~= nil
			and whyA:find("Missing addon: Bob.", 1, true) ~= nil
			and whyB == whyA
			and whyC == whyA
			and printed:find("Missing addon: Bob.", 1, true) ~= nil,
		tostring(whyA) .. " / " .. tostring(whyB) .. " / " .. tostring(whyC) .. " / " .. printed
	)
	check("no draw opened and nothing sent", ns.draw.current == nil and #S.sent == 0 and #S.factAskLog == 0)
end
-- check: validate_and_roll_refused_when_gate_blocked
do
	local ns = fresh({ "Bob" })
	seedPair(1007, "canuse", true)
	stage(ns, 1007, "First Gate Item", GEAR)
	stage(ns, 1008, "Second Gate Item", GEAR)
	local label, live, why = ns.createView.validateState()
	local _, rollWhy = ns.createView.validateAndRoll()
	check(
		"disabled, reason visible",
		live == false
			and label == "Validate & Roll (2)"
			and why ~= nil
			and why:find("Bob", 1, true) ~= nil
			and rollWhy == why
			and ns.draw.current == nil
			and ns.queue.count() == 2,
		tostring(why)
	)
end
-- check: stale_presence_blocks_again
do
	local ns = fresh({ "Bob" })
	ready(ns, 1009, "Stale Sword", GEAR)
	local ok = reason(ns)
	check("fresh presence passes", ok == true)
	S.clock = S.clock + 121
	local ok2, why2 = reason(ns)
	check(
		"bare name in No answer yet group",
		ok2 == false and why2 ~= nil and why2:find("No answer yet: Bob.", 1, true) ~= nil,
		tostring(why2)
	)
	hear(ns, "Bob", "0.3.1")
	local ok3 = reason(ns)
	check("fresh answer clears it", ok3 == true)
end
-- check: staging_rechecks_presence_start_enabled_at_once
do
	local ns = fresh({ "Bob" })
	seedPair(1010, "canuse", true)
	hear(ns, "Bob", "0.3.1")
	S.clock = S.clock + 200 -- presence gone stale before anything is staged
	local okStale = reason(ns)
	check("stale before staging", okStale == false)
	S.sent = {}
	stage(ns, 1010, "Staged Sword", GEAR)
	reason(ns) -- staging re-check runs (version pull) without any Refresh press
	local pulled = false
	for _, entry in ipairs(S.sent) do
		if entry.text and entry.text:find("|REQVER|", 1, true) then
			pulled = true
		end
	end
	tickSeconds(2)
	for _, entry in ipairs(S.sent) do
		if entry.text and entry.text:find("|REQVER|", 1, true) then
			pulled = true
		end
	end
	check("staging pulled versions", pulled)
	hear(ns, "Bob", "0.3.1") -- the answer to that pull
	local ok, why = reason(ns)
	check("enabled at once, no Refresh", ok == true and ns.createView.validateState() ~= nil, tostring(why))
end
-- check: filter_edit_republishes_gate_verdict
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", { active = false, second = false })
	seedPlayer("Bob", "WARRIOR", { active = false, second = false })
	hear(ns, "Bob", "0.3.1")
	stage(ns, 1013, "Edit Sword", GEAR)
	ns.createView.select(1)
	tickSeconds(2)
	local page = ns.createView.page
	check("blocked before the edit", page.validate:IsEnabled() == false)
	-- Editing the tags to a professions-only filter removes the usable question entirely;
	-- the pane must republish the gate verdict instead of keeping the stale blocked one.
	page.tags:Set({ specs = {}, professions = { "Mining" } }, "", 1013)
	ns.createView.writeLive()
	tickSeconds(2)
	check(
		"edit republishes verdict, no Refresh press",
		page.validate:IsEnabled() == true and page.lock:GetText() == "",
		"lock=" .. tostring(page.lock:GetText())
	)
end
-- check: unparseable_version_never_newest
do
	local ns = fresh({ "Bob" })
	seedPair(1011, "canuse", true)
	hear(ns, "Bob", "banana")
	stage(ns, 1011, "Garbled Sword", GEAR)
	local ok, why = reason(ns)
	local best = ns.ilvl.groupMax()
	check("newest stays parseable", best ~= nil and best[1] == 0 and best[2] == 3 and best[3] == 1)
	check(
		"reporter named as unreadable cause",
		ok == false and why ~= nil and why:find("Unreadable version: Bob.", 1, true) ~= nil,
		tostring(why)
	)
	hear(ns, "Bob", "0.3.1")
	check("parseable answer clears it", reason(ns) == true)
end
-- check: old_fact_from_present_member_counts
do
	local ns = fresh({ "Bob" })
	seedPair(1012, "canuse", true)
	S.clock = S.clock + 3600 -- facts received long before the item is staged
	hear(ns, "Bob", "0.3.1") -- present now; no newer fact ever arrives
	stage(ns, 1012, "Old Fact Sword", GEAR)
	local ok, why = reason(ns)
	check("aged facts still count as known", ok == true, tostring(why))
end
-- check: unavailable_recipe_blocks_start_named
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedPlayer("Bob", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedAnswer("Me", "recipe", 1013, false)
	S.setFactAnswerReason("Bob", "recipe", 1013, "unavailable")
	S.factAnswers["Bob-Realm"] = S.factAnswers["Bob"]
	hear(ns, "Bob", "0.3.1")
	stage(ns, 1013, "Flask of Power", RECIPE, 40)
	local ok, why = reason(ns)
	check(
		"member, fact and item named",
		ok == false and why ~= nil and why:find("Bob (recipe, Flask of Power)", 1, true) ~= nil,
		tostring(why)
	)
	seedAnswer("Bob", "recipe", 1013, false)
	local ok2, why2 = reason(ns)
	check("enables once the answer arrives", ok2 == true, tostring(why2))
end
-- check: mount_does_not_wait_for_recipe_answer
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", { active = false, second = false })
	seedPlayer("Bob", "WARRIOR", { active = false, second = false })
	seedAnswer("Me", "mount", 1014, false)
	seedAnswer("Bob", "mount", 1014, false)
	seedAnswer("Me", "canuse", 1014, true)
	seedAnswer("Bob", "canuse", 1014, true)
	S.setFactAnswerReason("Bob", "recipe", 9999, "unavailable")
	S.factAnswers["Bob-Realm"] = S.factAnswers["Bob"]
	hear(ns, "Bob", "0.3.1")
	stage(ns, 1014, "Mountain Horse", MOUNT, 40)
	local ok, why = reason(ns)
	check("mount data check passes", ok == true, tostring(why))
end
-- check: missing_gear_or_level_blocks_nothing
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", { active = "Arms", second = false })
	seedPlayer("Bob", "WARRIOR", { active = "Arms", second = false })
	seedAnswer("Me", "canuse", 1015, true)
	seedAnswer("Bob", "canuse", 1015, true)
	check("library holds no ilvl for Bob", ns.facts.snapshot("Bob-Realm").ilvl == nil)
	hear(ns, "Bob", "0.3.1")
	stage(ns, 1015, "No Ilvl Sword", ARMS)
	local ok, why = reason(ns)
	check("data check passes", ok == true, tostring(why))
end
-- check: missing_level_blocks_nothing
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", { active = "Arms", second = false })
	seedPlayer("Bob", "WARRIOR", { active = "Arms", second = false })
	seedAnswer("Me", "canuse", 1016, true)
	seedAnswer("Bob", "canuse", 1016, true)
	hear(ns, "Bob", "0.3.1")
	stage(ns, 1016, "Plain Sword", GEAR)
	local ok, why = reason(ns)
	check(
		"unknown item level passes the gate",
		ok == true and ns.facts.snapshot("Bob-Realm").ilvl == nil,
		tostring(why)
	)
end
-- check: unreadable_spec_blocks_until_read
do
	local ns = fresh({ "Bob", "Cat" })
	seedPlayer("Me", "WARRIOR", { active = "Arms", second = false })
	seedPlayer("Bob", "WARRIOR", nil) -- spec unreadable
	seedPlayer("Cat", "WARRIOR", { active = false, second = false }) -- known no-spec
	seedAnswer("Me", "canuse", 1017, true)
	seedAnswer("Bob", "canuse", 1017, true)
	seedAnswer("Cat", "canuse", 1017, true)
	hear(ns, "Bob", "0.3.1")
	hear(ns, "Cat", "0.3.1")
	stage(ns, 1017, "Arms Sword", ARMS)
	local ok, why = reason(ns)
	check(
		"unreadable blocks, no-spec ok",
		ok == false and why ~= nil and why:find("Bob (spec)", 1, true) ~= nil and why:find("Cat (spec)", 1, true) == nil,
		tostring(why)
	)
	S.setFact("Bob", "spec", { active = "Arms", second = false })
	S.facts["Bob-Realm"] = S.facts["Bob"]
	local ok2, why2 = reason(ns)
	check("passes once the spec reads", ok2 == true, tostring(why2))
end
-- check: collectible_waits_for_ownership_and_usability
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", { active = false, second = false })
	seedPlayer("Bob", "WARRIOR", { active = false, second = false })
	seedAnswer("Me", "mount", 1018, false)
	seedAnswer("Me", "canuse", 1018, true)
	seedAnswer("Bob", "canuse", 1018, true) -- usable answered, ownership missing
	hear(ns, "Bob", "0.3.1")
	stage(ns, 1018, "Slow Horse", MOUNT, 40)
	local ok, why = reason(ns)
	check(
		"missing ownership named",
		ok == false and why ~= nil and why:find("Bob (mount, Slow Horse)", 1, true) ~= nil,
		tostring(why)
	)
	seedAnswer("Bob", "mount", 1018, false)
	S.clearFactAnswer("Bob", "canuse", 1018, "removed")
	S.factAnswers["Bob-Realm"] = S.factAnswers["Bob"]
	local ok2, why2 = reason(ns)
	check(
		"missing usability named",
		ok2 == false and why2 ~= nil and why2:find("Bob (usable, Slow Horse)", 1, true) ~= nil,
		tostring(why2)
	)
	seedAnswer("Bob", "canuse", 1018, true)
	check("both answers open the gate", reason(ns) == true)
end
-- check: duplicate_item_id_asked_once_per_member
do
	local ns = fresh({ "Bob" })
	ready(ns, 1019, "Twin Blade", EMPTY)
	stage(ns, 1019, "Twin Blade", EMPTY)
	reason(ns)
	check("one watch for two copies", S.liveFactQuestionWatches == 1, tostring(S.liveFactQuestionWatches))
	check(
		"no one-shot Ask for the pair",
		#asksFor("Bob-Realm", "canuse", 1019) == 0 and #asksFor("Bob", "canuse", 1019) == 0
	)
end
-- check: item_beyond_window_asked_at_head
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", { active = false, second = false })
	seedPlayer("Bob", "WARRIOR", { active = false, second = false })
	hear(ns, "Bob", "0.3.1")
	for itemId = 3001, 3030 do
		stage(ns, itemId, "Window Item " .. itemId, EMPTY)
	end
	for itemId = 3001, 3024 do
		seedAnswer("Me", "canuse", itemId, true)
		seedAnswer("Bob", "canuse", itemId, true)
	end
	local ok, why = reason(ns)
	check(
		"24 watches, deferred not blocking",
		ok == true and S.liveFactQuestionWatches == 24,
		tostring(why) .. " watches=" .. tostring(S.liveFactQuestionWatches)
	)
	check(
		"deferred item 3025 not asked yet",
		ns.facts.answer("Bob-Realm", "canuse", 3025) == nil and #asksFor("Bob-Realm", "canuse", 3025) == 0
	)
	local d = assert(ns.actions.start())
	check("first draw opens", d ~= nil and d.itemId == 3001)
	for _ = 1, 24 do
		ns.drawhost.lock()
	end
	check(
		"waits at deferred item",
		ns.draw.current == nil and ns.queue.list()[1] ~= nil and ns.queue.list()[1].itemId == 3025,
		tostring(ns.draw.current and ns.draw.current.itemId)
	)
	check(
		"peer question for 3025 is live once it reaches the head",
		S.liveFactQuestionWatches >= 1 and ns.facts.answer("Bob-Realm", "canuse", 3025) == nil
	)
	seedAnswer("Me", "canuse", 3025, true)
	seedAnswer("Bob", "canuse", 3025, true)
	S.fire("GET_ITEM_INFO_RECEIVED", 3025) -- own cold data landed: local re-read at once (re-asks are budgeted)
	tickSeconds(1) -- coalesced publish flushes on the tick and resumes the chain
	local head = ns.draw.current
	check("asked answer opens the head item's draw", head ~= nil and head.itemId == 3025)
	check(
		"peer was asked about 3025 at the head (answer known once head opens)",
		ns.facts.answer("Bob-Realm", "canuse", 3025) == true
	)
end
-- check: missing_fact_reasked_within_limits_then_stops
do
	local ns = fresh({ "Bob", "Cat" })
	seedPlayer("Me", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedPlayer("Bob", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedPlayer("Cat", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedAnswer("Me", "recipe", 1020, false) -- own answer available only through Ask (the group watch never reports it)
	hear(ns, "Bob", "0.3.1")
	hear(ns, "Cat", "0.3.1")
	local LCF = _G.LibCharacterFacts
	for index = 1, 24 do
		assert(LCF:WatchAsk("party", "canuse", 9000 + index, function() end))
	end
	S.factAskDeferred = true
	stage(ns, 1020, "Slow Flask", RECIPE, 40)
	local t0 = S.clock
	reason(ns) -- sync enqueues the one-shot asks; the first goes out at once
	S.pumpFactAnswers() -- deferred asks time out (no held answer)
	local function rel(player)
		local out = {}
		for _, at in ipairs(asksFor(player, "recipe", 1020)) do
			out[#out + 1] = at - t0
		end
		return out
	end
	local bobEarly = rel("Bob-Realm")
	check("first asks within 1/s", #bobEarly >= 1 and bobEarly[1] == 0, table.concat(bobEarly, ","))
	tickSeconds(9)
	S.pumpFactAnswers()
	local bobAt9 = rel("Bob-Realm")
	local catAt9 = rel("Cat-Realm")
	check("no re-ask in backoff", #bobAt9 == 1 and #catAt9 == 1 and catAt9[1] >= 1, table.concat(catAt9, ","))
	tickSeconds(1) -- t0+10: Bob's backoff lapses
	S.pumpFactAnswers()
	local bobAt10 = rel("Bob-Realm")
	check("Bob re-asked at +10s", bobAt10[2] == 10, table.concat(bobAt10, ","))
	tickSeconds(20) -- t0+30: Cat's second ask landed at +11; a third is capped until +60
	S.pumpFactAnswers()
	check("2/min cap at +30", #rel("Bob-Realm") == 2 and #rel("Cat-Realm") == 2, table.concat(rel("Cat-Realm"), ","))
	tickSeconds(30) -- t0+60: Bob's oldest ask leaves the minute window
	local bobAt60 = rel("Bob-Realm")
	check("third ask after minute", bobAt60[3] == 60, table.concat(bobAt60, ","))
	seedAnswer("Me", "recipe", 1020, false)
	seedAnswer("Bob", "recipe", 1020, false)
	seedAnswer("Cat", "recipe", 1020, false)
	S.factAskDeferred = false
	S.pumpFactAnswers()
	tickSeconds(2) -- Cat's third ask (due at +61) goes out and lands
	local before = #asksFor("Bob-Realm", "recipe", 1020) + #asksFor("Cat-Realm", "recipe", 1020)
	tickSeconds(30)
	S.pumpFactAnswers()
	local after = #asksFor("Bob-Realm", "recipe", 1020) + #asksFor("Cat-Realm", "recipe", 1020)
	check("stops once answered", after == before and reason(ns) == true, tostring(before) .. " -> " .. tostring(after))
	S.factAskDeferred = false
end
-- check: own_unanswered_reasked_within_budget
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", { active = false, second = false })
	seedPlayer("Bob", "WARRIOR", { active = false, second = false })
	seedAnswer("Bob", "canuse", 4101, true) -- the ML's own answer stays cold: no own answer held
	hear(ns, "Bob", "0.3.1")
	stage(ns, 4101, "Budget Blade", GEAR)
	local t0 = S.clock
	reason(ns) -- first own Ask goes out at once
	reason(ns)
	reason(ns) -- repeated verdicts must not re-ask at once
	local asks = asksFor("Me-Realm", "canuse", 4101)
	check(
		"own unanswered asked once immediately; verdicts do not re-ask",
		#asks == 1 and asks[1] == t0,
		table.concat(asks, ",")
	)
	tickSeconds(9)
	check("own re-ask waits out the first backoff", #asksFor("Me-Realm", "canuse", 4101) == 1)
	tickSeconds(1) -- t0+10: first backoff lapses
	asks = asksFor("Me-Realm", "canuse", 4101)
	check("own re-asked once the backoff lapses", #asks == 2 and asks[2] == t0 + 10, table.concat(asks, ","))
	tickSeconds(20) -- next backoff due at +30, but the 2/minute member cap holds it
	check("own re-asks capped at twice per minute", #asksFor("Me-Realm", "canuse", 4101) == 2)
	tickSeconds(30) -- t0+60: the oldest ask leaves the minute window
	asks = asksFor("Me-Realm", "canuse", 4101)
	check("own third ask after the minute window", #asks == 3 and asks[3] == t0 + 60, table.concat(asks, ","))
end
-- check: nothing_missing_sends_nothing
do
	local ns = fresh({ "Bob" })
	ready(ns, 1021, "Ready Sword", GEAR)
	check("gate passes", reason(ns) == true)
	tickSeconds(3) -- drain paced lanes
	hear(ns, "Bob", "0.3.1")
	S.sent = {}
	S.factAskLog = {}
	tickSeconds(70)
	local onlyVer = true
	for _, entry in ipairs(S.sent) do
		if not (entry.text and entry.text:find("|REQVER|", 1, true)) then
			onlyVer = false
		end
	end
	check(
		"no fact requests sent merely to stay ready",
		onlyVer and #S.factAskLog == 0,
		tostring(#S.sent) .. " sent, " .. tostring(#S.factAskLog) .. " asks"
	)
end
-- check: reason_names_every_blocker
do
	local ns = fresh({ "Bob", "Cat", "Dan" })
	seedPlayer("Me", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedPlayer("Bob", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedPlayer("Cat", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedPlayer("Dan", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedAnswer("Me", "recipe", 1022, false)
	seedAnswer("Cat", "recipe", 1022, false) -- Dan's recipe answer never arrives
	hear(ns, "Cat", "0.1.0") -- outdated
	hear(ns, "Dan", "0.3.1")
	stage(ns, 1022, "Flask of Power", RECIPE, 40)
	local ok, why = reason(ns)
	local iMissing = why and why:find("Missing addon: Bob.", 1, true) or 0
	local iOutdated = why and why:find("Outdated (0.1.0 < 0.3.1): Cat.", 1, true) or 0
	local iFact = why and why:find("Dan (recipe, Flask of Power)", 1, true) or 0
	check(
		"all three named in group order",
		ok == false and iMissing > 0 and iOutdated > iMissing and iFact > iOutdated,
		tostring(why)
	)
end
-- check: refresh_reruns_checks_and_clears_blocker
do
	local ns = fresh({ "Bob" })
	seedPair(1023, "canuse", true)
	stage(ns, 1023, "Refresh Sword", GEAR)
	check("blocked before refresh", reason(ns) == false)
	S.sent = {}
	local first = ns.gate.refresh()
	tickSeconds(2)
	local sentReqver = false
	for _, entry in ipairs(S.sent) do
		if entry.text and entry.text:find("|REQVER|", 1, true) then
			sentReqver = true
		end
	end
	local second = ns.gate.refresh() -- inside the 5s guard
	check(
		"first re-runs, second ignored",
		first == true and second == false and sentReqver,
		tostring(first) .. "/" .. tostring(second)
	)
	hear(ns, "Bob", "0.3.1") -- Bob came online and answered the pull
	local ok, why = reason(ns)
	check("blocker clears", ok == true, tostring(why))
	tickSeconds(6)
	check("press works after guard", ns.gate.refresh() == true)
end
-- check: blocker_clears_on_leave_or_removal
do
	local ns = fresh({ "Bob", "Cat" })
	seedPlayer("Me", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedPlayer("Bob", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedPlayer("Cat", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedAnswer("Me", "recipe", 1024, false)
	seedAnswer("Cat", "recipe", 1024, false) -- Bob's missing
	hear(ns, "Bob", "0.3.1")
	hear(ns, "Cat", "0.3.1")
	stage(ns, 1024, "Flask of Power", RECIPE, 40)
	local ok, why = reason(ns)
	check(
		"recipe blocker named first",
		ok == false and why ~= nil and why:find("Bob (recipe, Flask of Power)", 1, true) ~= nil,
		tostring(why)
	)
	ns.queue.remove(1)
	check("removing the item clears the reason", reason(ns) == true)
	stage(ns, 1024, "Flask of Power", RECIPE, 40)
	check("blocker returns with the item", reason(ns) == false)
	S.setGroup({ "Cat" }) -- Bob leaves the group
	S.fire("GROUP_ROSTER_UPDATE")
	local ok2, why2 = reason(ns)
	check("leaving clears the reason", ok2 == true, tostring(why2))
end
-- check: later_draw_waits_for_own_item_fact
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedPlayer("Bob", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedAnswer("Me", "recipe", 1025, false)
	seedAnswer("Bob", "recipe", 1025, false)
	seedAnswer("Me", "recipe", 1026, false)
	seedAnswer("Bob", "recipe", 1026, false)
	hear(ns, "Bob", "0.3.1")
	stage(ns, 1025, "First Flask", RECIPE, 40)
	stage(ns, 1026, "Second Flask", RECIPE, 40)
	local d = assert(ns.actions.start())
	check("chain starts on the first item", d.itemId == 1025)
	S.clearFactAnswer("Bob", "recipe", 1026, "unavailable") -- goes missing mid-chain
	S.factAnswers["Bob-Realm"] = S.factAnswers["Bob"]
	reason(ns) -- let the watched answer clear land
	ns.drawhost.lock()
	check("next draw waits", ns.draw.current == nil and ns.queue.list()[1].itemId == 1026)
	seedAnswer("Bob", "recipe", 1026, false)
	tickSeconds(1) -- coalesced publish flushes on the tick and resumes the chain
	local head = ns.draw.current
	check("draw opens when its fact arrives", head ~= nil and head.itemId == 1026)
end
-- check: mid_chain_unavailable_uses_lock_rule_not_gate
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedPlayer("Bob", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedAnswer("Me", "recipe", 1027, false)
	seedAnswer("Bob", "recipe", 1027, false)
	seedAnswer("Me", "recipe", 1028, false)
	seedAnswer("Bob", "recipe", 1028, false)
	hear(ns, "Bob", "0.3.1")
	stage(ns, 1027, "First Flask", RECIPE, 40)
	stage(ns, 1028, "Second Flask", RECIPE, 40)
	assert(ns.actions.start())
	S.offlineNames = { Bob = true } -- Bob is lost mid-chain
	S.clearFactAnswer("Bob", "recipe", 1028, "unavailable")
	S.factAnswers["Bob-Realm"] = S.factAnswers["Bob"]
	ns.drawhost.lock()
	local head = ns.draw.current
	check("chain continues", head ~= nil and head.itemId == 1028 and ns.queue.runState() == "RUNNING")
	S.offlineNames = {}
end
-- check: combat_auto_resume_skips_people_check
do
	local ns = fresh({ "Bob" })
	seedPair(1029, "canuse", true)
	hear(ns, "Bob", "0.3.1")
	stage(ns, 1029, "Combat Sword", GEAR)
	assert(ns.actions.start())
	ns.drawhost.cancelForCombat()
	check(
		"combat parked the item at the front",
		ns.queue.runState() == "WAITING_COMBAT" and ns.queue.list()[1].itemId == 1029
	)
	S.clock = S.clock + 200 -- Bob's presence is long stale now
	check("people check would block", reason(ns) == false)
	ns.combat.poll() -- combat cleared: auto-resume path
	local head = ns.draw.current
	check("restarts on data check", head ~= nil and head.itemId == 1029)
end
-- check: takeover_waits_for_gate_facts
do
	local ns = fresh({ "Bob" })
	seedPair(1030, "canuse", true)
	stage(ns, 1030, "Takeover Sword", GEAR)
	S.sent = {}
	S.fire("PARTY_LOOT_METHOD_CHANGED") -- Me just acquired Master Loot
	tickSeconds(2)
	local asked = false
	for _, entry in ipairs(S.sent) do
		if entry.text and entry.text:find("|REQVER|", 1, true) then
			asked = true
		end
	end
	local ok, why = reason(ns)
	check(
		"new host asks, no draw yet",
		asked and ok == false and ns.actions.start() == nil and ns.draw.current == nil,
		tostring(why)
	)
	hear(ns, "Bob", "0.3.1")
	seedPlayer("Bob", "WARRIOR", { active = false, second = false })
	local d = ns.actions.start()
	check("authorized once known", d ~= nil and ns.draw.current ~= nil)
end
do
	local ns = fresh({ "Bob" })
	seedPair(2001, "canuse", true)
	seedPair(2002, "canuse", true)
	seedAnswer("Me", "toy", 2002, false) -- own answer available only through Ask (the group watch never reports it)
	hear(ns, "Bob", "0.3.1")
	stage(ns, 2001, "First Blade", EMPTY)
	stage(ns, 2002, "Toy Kite", { specs = {}, professions = {}, collect = "toy" })
	S.factAskDeferred = true
	local t0 = S.clock
	reason(ns) -- watches register live; the toy re-ask waits out the watch grace
	local toyAsks = function()
		return asksFor("Bob-Realm", "toy", 2002)
	end
	check(
		"watched toy re-ask: grace after watch registration, no ask yet",
		S.liveFactQuestionWatches == 3 and #toyAsks() == 0,
		"watches=" .. tostring(S.liveFactQuestionWatches)
	)
	tickSeconds(10) -- grace lapses: first Ask goes out and stays in flight
	check("watched toy re-ask: first ask at +10s grace", toyAsks()[1] == t0 + 10, table.concat(toyAsks(), ","))
	tickSeconds(5) -- still deferred in flight: no duplicate Ask for the same fact
	check("watched toy re-ask: never two in flight for one member/kind/item", #toyAsks() == 1)
	S.pumpFactAnswers() -- first Ask times out; next backoff at +20
	tickSeconds(5) -- +20: second Ask goes out
	check("watched toy re-ask: second ask at +20s", toyAsks()[2] == t0 + 20, table.concat(toyAsks(), ","))
	S.pumpFactAnswers() -- second Ask times out; backoff +40, per-member cap until +70
	local refreshed = ns.gate.refresh() == true -- Refresh re-asks within budget: no early duplicate
	check("watched toy re-ask: Refresh respects the budget", refreshed and #toyAsks() == 2)
	tickSeconds(50) -- +70: minute cap frees, third Ask goes out
	check("watched toy re-ask: third ask at +70s", toyAsks()[3] == t0 + 70, table.concat(toyAsks(), ","))
	seedAnswer("Bob", "toy", 2002, false)
	S.factAskDeferred = false
	S.pumpFactAnswers() -- third Ask lands: definite false stored, re-asking stops
	tickSeconds(30)
	check(
		"watched toy re-ask: stops once answered and gate passes",
		#toyAsks() == 3 and ns.facts.answer("Bob-Realm", "toy", 2002) == false and reason(ns) == true,
		table.concat(toyAsks(), ",")
	)
	S.factAskDeferred = false
end
do
	local ns = fresh({ "Bob" })
	seedPair(2003, "canuse", true)
	hear(ns, "Bob", "0.3.1")
	stage(ns, 2003, "Idle Blade", GEAR)
	check("gate passes at staging", reason(ns) == true)
	tickSeconds(2)
	S.sent = {}
	S.factAskLog = {}
	for _ = 1, 5 do
		tickSeconds(60)
		hear(ns, "Bob", "0.3.1") -- Bob's reply to the periodic pull
	end
	local pulls = 0
	for _, entry in ipairs(S.sent) do
		if entry.text and entry.text:find("|REQVER|", 1, true) then
			pulls = pulls + 1
		end
	end
	check(
		"pulls on period, startable after 5m",
		pulls >= 5 and #S.factAskLog == 0 and reason(ns) == true,
		"pulls=" .. pulls .. " asks=" .. #S.factAskLog
	)
end
do
	local ns = fresh({ "Bob" })
	seedPair(2004, "canuse", true)
	hear(ns, "Bob", "0.3.1")
	stage(ns, 2004, "Burst Blade", GEAR)
	reason(ns) -- settle watches/verdict
	local computations = 0
	local original = ns.gate.verdict
	ns.gate.verdict = function(...)
		computations = computations + 1
		return original(...)
	end
	for _ = 1, 40 do
		hear(ns, "Bob", "0.3.1")
	end
	local duringBurst = computations
	S.advance(1) -- one tick: at most one coalesced verdict computation
	local afterTick = computations
	ns.gate.verdict = original
	check(
		"40 replies, one verdict per tick",
		duringBurst == 0 and afterTick <= 1,
		"during=" .. duringBurst .. " after=" .. afterTick
	)
end
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", { active = false, second = false })
	seedPlayer("Bob", "WARRIOR", { active = false, second = false })
	seedAnswer("Me", "canuse", 2005, true) -- Bob's canuse answer arrives late, via the watch
	hear(ns, "Bob", "0.3.1")
	stage(ns, 2005, "Grace Blade", GEAR)
	reason(ns) -- watch registers live; Bob unanswered inside the grace window
	tickSeconds(2)
	seedAnswer("Bob", "canuse", 2005, true) -- lands 2s after staging, within grace
	tickSeconds(15) -- past the 10s watch grace
	check(
		"watch grace: answer inside grace means zero one-shot asks",
		#asksFor("Bob-Realm", "canuse", 2005) == 0 and reason(ns) == true
	)
end
-- check: own_answer_asked_at_once_not_deferred
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", { active = false, second = false })
	seedPlayer("Bob", "WARRIOR", { active = false, second = false })
	seedAnswer("Me", "canuse", 4001, true) -- only Ask can provide the own answer; the group watch never reports it
	seedAnswer("Bob", "canuse", 4001, true)
	hear(ns, "Bob", "0.3.1")
	local t0 = S.clock
	stage(ns, 4001, "Own Blade", GEAR)
	local ok, why = reason(ns) -- no time has passed since staging
	local meAsks, bobAsks = asksFor("Me-Realm", "canuse", 4001), asksFor("Bob-Realm", "canuse", 4001)
	check(
		"own Ask at staging clock, gate open, others unbudgeted",
		ok == true and S.clock == t0 and #meAsks >= 1 and meAsks[1] == t0 and #bobAsks == 0,
		tostring(why) .. " meAsks=" .. table.concat(meAsks, ",")
	)
	local d = ns.actions.start()
	check("start opens without advancing time", d ~= nil and S.clock == t0, tostring(why))
end
-- check: own_cold_answer_rereads_on_item_data_received
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", { active = false, second = false })
	seedPlayer("Bob", "WARRIOR", { active = false, second = false })
	seedAnswer("Bob", "canuse", 4002, true) -- the ML's own answer is cold: nothing held
	hear(ns, "Bob", "0.3.1")
	stage(ns, 4002, "Cold Blade", GEAR)
	local ok, why = reason(ns)
	check(
		"cold own answer blocks, named",
		ok == false
			and why ~= nil
			and why:find("Me (usable, Cold Blade)", 1, true) ~= nil
			and #asksFor("Me-Realm", "canuse", 4002) >= 1,
		tostring(why)
	)
	tickSeconds(2)
	check(
		"still cold after ticks, no answer invented",
		reason(ns) == false and ns.facts.answer("Me-Realm", "canuse", 4002) == nil
	)
	seedAnswer("Me", "canuse", 4002, true) -- the item data has arrived; the collector can answer now
	S.fire("GET_ITEM_INFO_RECEIVED", 4002)
	check("item-data event re-reads locally at once", ns.facts.answer("Me-Realm", "canuse", 4002) == true)
	check("gate opens once read", reason(ns) == true)
end
-- check: forced_reread_once_per_question
-- The GET_ITEM_INFO_RECEIVED re-read bypasses backoff once per question;
-- a repeat event inside the backoff obeys the budget like any re-Ask.
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", { active = false, second = false })
	seedPlayer("Bob", "WARRIOR", { active = false, second = false })
	seedAnswer("Bob", "canuse", 4003, true) -- the ML's own answer stays cold
	hear(ns, "Bob", "0.3.1")
	stage(ns, 4003, "Cold Blade", GEAR)
	reason(ns) -- first own Ask goes out at once
	local base = #asksFor("Me-Realm", "canuse", 4003)
	S.fire("GET_ITEM_INFO_RECEIVED", 4003) -- first forced re-read: asks at once
	local afterForced = #asksFor("Me-Realm", "canuse", 4003)
	S.fire("GET_ITEM_INFO_RECEIVED", 4003) -- repeat event inside backoff: budgeted
	local afterRepeat = #asksFor("Me-Realm", "canuse", 4003)
	tickSeconds(65) -- backoff and the per-minute member budget both lapse
	reason(ns)
	check(
		"forced_reread_once_per_question: item-data re-read forces once, repeat obeys budget, then asks again after lapse",
		base >= 1
			and afterForced == base + 1
			and afterRepeat == afterForced
			and #asksFor("Me-Realm", "canuse", 4003) == afterForced + 1,
		"base="
			.. base
			.. " forced="
			.. afterForced
			.. " repeat="
			.. afterRepeat
			.. " final="
			.. #asksFor("Me-Realm", "canuse", 4003)
	)
end
-- check: own_spec_change_events_and_gate_republish
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", nil)
	seedPlayer("Bob", "WARRIOR", { active = false, second = false })
	seedAnswer("Me", "canuse", 4101, true)
	seedAnswer("Bob", "canuse", 4101, true)
	hear(ns, "Bob", "0.3.1")
	local seen, payloads = {}, {}
	ns.on("FACTS_CHANGED", function(k, f)
		seen[#seen + 1] = { "FACTS", k, f }
	end)
	ns.on("PROFILE_CHANGED", function(k)
		seen[#seen + 1] = { "PROFILE", k }
	end)
	ns.on("GATE_CHANGED", function(v)
		payloads[#payloads + 1] = v
	end)
	local function saw(kind, key, field)
		for _, e in ipairs(seen) do
			if e[1] == kind and e[2] == key and e[3] == field then
				return true
			end
		end
		return false
	end
	stage(ns, 4101, "Spec Blade", ARMS)
	local ok, why = reason(ns)
	check(
		"own unreadable spec blocks first",
		ok == false and why ~= nil and why:find("Me (spec)", 1, true) ~= nil,
		tostring(why)
	)
	tickSeconds(1) -- let the staging verdict publish settle
	seen, payloads = {}, {}
	S.setFact("Me", "spec", { active = "Arms", second = false })
	S.fire("PLAYER_SPECIALIZATION_CHANGED", "player")
	check(
		"own spec change fires FACTS_CHANGED(spec) and PROFILE_CHANGED",
		saw("FACTS", "Me-Realm", "spec") and saw("PROFILE", "Me-Realm", nil)
	)
	tickSeconds(1)
	check(
		"gate republishes open on the own spec change alone",
		#payloads >= 1 and payloads[#payloads].ok == true,
		#payloads .. " payloads"
	)
end
-- check: own_professions_change_events_and_gate_republish
do
	local ns = fresh({ "Bob" })
	S.setFacts("Me", { class = "MAGE", level = 60, spec = { active = false, second = false } })
	S.facts["Me-Realm"] = S.facts["Me"]
	seedPlayer("Bob", "MAGE", { active = false, second = false }, { { name = "Alchemy", rank = 200 } })
	seedAnswer("Me", "recipe", 4102, false)
	seedAnswer("Bob", "recipe", 4102, false)
	hear(ns, "Bob", "0.3.1")
	local seen, payloads = {}, {}
	ns.on("FACTS_CHANGED", function(k, f)
		seen[#seen + 1] = { "FACTS", k, f }
	end)
	ns.on("PROFILE_CHANGED", function(k)
		seen[#seen + 1] = { "PROFILE", k }
	end)
	ns.on("GATE_CHANGED", function(v)
		payloads[#payloads + 1] = v
	end)
	stage(ns, 4102, "Own Flask", RECIPE, 40)
	local ok, why = reason(ns)
	check(
		"own missing professions blocks first",
		ok == false and why ~= nil and why:find("Me (professions)", 1, true) ~= nil,
		tostring(why)
	)
	tickSeconds(1)
	seen, payloads = {}, {}
	S.setFact("Me", "professions", { { name = "Alchemy", rank = 100 } })
	S.fire("SKILL_LINES_CHANGED")
	local profSeen, profileSeen = false, false
	for _, e in ipairs(seen) do
		profSeen = profSeen or (e[1] == "FACTS" and e[2] == "Me-Realm" and e[3] == "prof")
		profileSeen = profileSeen or (e[1] == "PROFILE" and e[2] == "Me-Realm")
	end
	check("own professions change fires FACTS_CHANGED(prof) and PROFILE_CHANGED", profSeen and profileSeen)
	tickSeconds(1)
	check(
		"gate republishes open on the own professions change alone",
		#payloads >= 1 and payloads[#payloads].ok == true,
		#payloads .. " payloads"
	)
end
-- check: own_ilvl_change_events_coalesced
do
	local ns = fresh({ "Bob" })
	S.setFacts("Me", {
		class = "WARRIOR",
		level = 60,
		spec = { active = false, second = false },
		ilvl = 10,
	})
	S.facts["Me-Realm"] = S.facts["Me"]
	local ilvlKeys, factsIlvl = {}, 0
	ns.on("ILVL_CHANGED", function(k)
		ilvlKeys[#ilvlKeys + 1] = k
	end)
	ns.on("FACTS_CHANGED", function(_, f)
		if f == "ilvl" then
			factsIlvl = factsIlvl + 1
		end
	end)
	S.setFact("Me", "ilvl", 20)
	S.fire("PLAYER_AVG_ITEM_LEVEL_UPDATE")
	S.fire("PLAYER_AVG_ITEM_LEVEL_UPDATE")
	S.fire("PLAYER_AVG_ITEM_LEVEL_UPDATE")
	check(
		"own ilvl burst dispatches ILVL_CHANGED once with the own key",
		#ilvlKeys == 1 and ilvlKeys[1] == "Me-Realm" and factsIlvl == 1 and ns.facts.snapshot("Me-Realm").ilvl == 20,
		#ilvlKeys .. " ilvl events, " .. factsIlvl .. " facts events"
	)
end
-- check: own_level_up_event_rereads_facts
do
	local ns = fresh({ "Bob" })
	seedPlayer("Me", "WARRIOR", { active = false, second = false })
	S.fire("PLAYER_AVG_ITEM_LEVEL_UPDATE") -- prime the own baseline at level 60
	local idFacts = 0
	ns.on("FACTS_CHANGED", function(_, f)
		if f == "id" then
			idFacts = idFacts + 1
		end
	end)
	S.setFact("Me", "level", 61)
	S.fire("PLAYER_LEVEL_UP")
	check(
		"own level up fires FACTS_CHANGED(id) once and the snapshot reads 61",
		idFacts == 1 and ns.facts.snapshot("Me-Realm").level == 61,
		idFacts .. " id events"
	)
end
print = S.realPrint
io.write("test_gate ok\n")
