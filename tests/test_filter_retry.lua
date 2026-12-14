-- test_filter_retry.lua -- pending filter and owned-gear retries, FACTS resend on resolve.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Host" })
S.lootMethod = { 2, 1, nil } -- Host-Realm is Master Looter
local retry = ns.filterRetry

-- Definite core facts by default (class, Arms spec, locked Dual Spec, ready skills)
-- so only the scenario under test keeps a check pending.
S.classes.player = "WARRIOR"
S.setTraits({
	trees = { "Arms", "Fury", "Protection" },
	spent = { { 31, 20, 0 } },
	activeGroup = 1,
	numGroups = 1,
	initialized = true,
	configIDs = { 101, 102 },
})

local answer = nil
local requested = {}
C_Item.RequestLoadItemDataByID = function(id)
	requested[#requested + 1] = id
end
C_PlayerInfo = {
	CanUseItem = function()
		return answer
	end,
}
local cached = false
local plainGetInfo = C_Item.GetItemInfo
C_Item.GetItemInfo = function(...)
	if cached then
		return plainGetInfo(...)
	end
	return nil
end

local d = {
	id = "9:1",
	phase = "open",
	host = false,
	itemId = 777,
	link = "|cffffffff|Hitem:777::::::::60:::::|h[Helm]|h|r",
	filter = { specs = {}, professions = {}, collect = "wear" },
	myTier = nil,
	tally = {},
}
ns.draw.current = d
ns.draw.frozen = false
S.items[777] = { equipLoc = "INVTYPE_HEAD", ilvl = 60, req = 55 }

local repaints = 0
retry.onChange = function()
	repaints = repaints + 1
end

-- begin asks the game for the item once per draw.
retry.begin(d)
retry.begin(d)
check("the item is requested once", #requested == 1 and requested[1] == 777)
check("an uncached item is pending", retry.pending(d))

-- Interval resolves pending wear check, repaints, and re-whispers FACTS to the host.
S.sent = {}
check("no re-read before the first interval", retry.step(0.1) == false)
cached, answer = true, true
check(
	"read_not_ready_resolves_on_interval: the answer is picked up on the interval and repaints",
	retry.step(0.2) == true and repaints == 1
)
check("an answered tier is no longer pending", not retry.pending(d))
check(
	"resolved_facts_resent_to_host: resolved check re-whispers FACTS to host",
	#S.sent == 1
		and S.sent[1].channel == "WHISPER"
		and S.sent[1].target == "Host-Realm"
		and S.sent[1].text:find("^HDM1|FACTS|9:1|") ~= nil
)
check("stops_on_answer_or_draw_end: nothing is re-read once answered", retry.step(5) == false and repaints == 1)

-- Unreadable owned level keeps Need on checking and blocks Need vote until readable, then re-sends FACTS.
cached, answer = true, true
S.equipment[1] = { id = 778, unknownIlvl = true }
S.items[778] = { equipLoc = "INVTYPE_HEAD" }
local dOwned = {
	id = "9:5",
	phase = "open",
	host = false,
	itemId = 777,
	link = d.link,
	filter = { specs = {}, professions = {} }, -- unrestricted filter!
	tally = {},
}
ns.draw.current = dOwned
retry.begin(dOwned)
local ownedState = ns.votecard.tierState(dOwned)
check(
	"unreadable_owned_level_holds_need: unreadable owned level keeps Need checking even on unrestricted item",
	not ownedState.N.enabled and ownedState.N.pending and ownedState.N.reason == ns.eligibility.CHECKING
)
check("Roll and Pass stay open while owned level is checking", ownedState.R.enabled and ownedState.X.enabled)
local ok, why = ns.peerstate.declare("N")
check("Need vote refused while owned level unreadable", ok == false and why == ns.eligibility.CHECKING)
S.sent = {}
S.equipment[1] = { id = 778, ilvl = 42 }
check("unreadable_owned_level_holds_need: retry resolves once owned level reads", retry.step(0.3) == true)
check(
	"resolved_facts_resent_to_host: re-sent FACTS carries owned level 42",
	#S.sent == 1 and S.sent[1].channel == "WHISPER" and S.sent[1].text:find("|42|", 1, true) ~= nil
)
ownedState = ns.votecard.tierState(dOwned)
check("Need opens after owned level resolves", ownedState.N.enabled and not ownedState.N.pending)
S.equipment = {}

-- The item event answers at once, without waiting for the timer.
cached, answer = false, nil
ns.draw.current =
	{ id = "9:2", phase = "open", host = false, itemId = 888, link = d.link, filter = d.filter, tally = {} }
retry.begin(ns.draw.current)
check("a new draw is requested", requested[3] == 888)
repaints = 0
cached, answer = true, true
retry.onItemInfo(888)
check("item_event_resolves_immediately: the item event repaints at once", repaints == 1)
retry.onItemInfo(999)
check("an unrelated item changes nothing", repaints == 1)

-- Backoff: 0.25, 0.375, 0.5625, 0.84375, then the 1.0 cap.
cached, answer = false, nil
ns.draw.current =
	{ id = "9:3", phase = "open", host = false, itemId = 889, link = d.link, filter = d.filter, tally = {} }
retry.begin(ns.draw.current)
local expected = { 0.375, 0.5625, 0.84375, 1.0, 1.0 }
check("the first interval is 0.25 s", math.abs(retry.interval() - 0.25) < 1e-9)
for index, want in ipairs(expected) do
	check("an unanswered read does not repaint", retry.step(retry.interval()) == false)
	check("interval " .. index .. " grows to " .. want, math.abs(retry.interval() - want) < 1e-9)
end

-- Hidden card: the spec read is unready when the draw opens and the vote strip was
-- never shown, yet skill/talent events resolve the facts and re-send FACTS.
cached, answer = true, true
S.traitFixture.initialized = false
local requestedBefore = #requested
local hiddenDraw = ns.draw.open({
	id = "9:6",
	epoch = 9,
	phase = "open",
	host = false,
	itemId = 777,
	link = d.link,
	filter = { specs = { "Warrior:Arms" }, professions = { "Mining" }, collect = "wear" },
})
check(
	"hidden_card_and_skill_talent_events_resolve: retry begins at draw open without the card showing",
	#requested == requestedBefore + 1 and requested[#requested] == 777 and ns.cardView.frame == nil
)
check(
	"hidden_card_and_skill_talent_events_resolve: unready spec is pending core facts",
	retry.pending(hiddenDraw) and retry.coreFactsUnknown(hiddenDraw) == true
)
check("hidden_card_and_skill_talent_events_resolve: card never shown", ns.cardView.frame == nil)
S.sent = {}
S.fire("SKILL_LINES_CHANGED")
check(
	"hidden_card_and_skill_talent_events_resolve: skill event while still unready sends nothing",
	#S.sent == 0 and retry.pending(hiddenDraw)
)
S.traitFixture.initialized = true
S.professions = { "Mining" }
S.professionRanks = { Mining = 200 }
repaints = 0
S.fire("PLAYER_TALENT_UPDATE")
check(
	"hidden_card_and_skill_talent_events_resolve: talent event resolves without the card",
	not retry.pending(hiddenDraw) and repaints == 1
)
check(
	"resolved_facts_resent_to_host: resolved facts re-sent after talent event",
	#S.sent >= 1 and S.sent[1].text:find("^HDM1|FACTS|9:6|") ~= nil
)
check(
	"hidden_card_and_skill_talent_events_resolve: tiers open after resolution",
	ns.votecard.tierState(hiddenDraw).N.enabled == true
)
S.professions = {}
S.professionRanks = nil
cached, answer = false, nil
ns.draw.open({
	id = "9:7",
	epoch = 9,
	phase = "open",
	host = false,
	itemId = 777,
	link = d.link,
	filter = { specs = {}, professions = {}, collect = "wear" },
})
ns.cardView.show()
check(
	"hidden_card_and_skill_talent_events_resolve: shown card does not re-begin or double-step",
	math.abs(retry.interval() - 0.25) < 1e-9 and ns.cardView.frame ~= nil and ns.cardView.frame:IsShown()
)
local cadenceFrame = ns.cardView.frame
retry.step(0.15)
ns.cardView.onUpdate(cadenceFrame, 0.15)
check(
	"hidden_card_and_skill_talent_events_resolve: card OnUpdate adds no second step",
	math.abs(retry.interval() - 0.25) < 1e-9
)
retry.step(0.15)
check(
	"hidden_card_and_skill_talent_events_resolve: draw ticker step advances cadence exactly once",
	math.abs(retry.interval() - 0.375) < 1e-9
)
cached, answer = true, true
check("hidden_card_and_skill_talent_events_resolve: cadence draw resolves on the ticker", retry.step(1) == true)
ns.cardView.hide()

-- A canUse that resolves definite false is re-sent as "0" on the wire, never "?":
-- the live card and the FACTS snapshot read the same canUse answer.
cached, answer = false, nil
ns.draw.open({
	id = "9:8",
	epoch = 9,
	phase = "open",
	host = false,
	itemId = 777,
	link = d.link,
	filter = { specs = {}, professions = {}, collect = "wear" },
})
S.sent = {}
cached, answer = true, false
check("resolved_facts_resent_to_host: definite-false resolution re-reads on the interval", retry.step(1) == true)
local sentFields = {}
for field in ((S.sent[1] and S.sent[1].text or "") .. "|"):gmatch("(.-)|") do
	sentFields[#sentFields + 1] = field
end
check(
	"resolved_facts_resent_to_host: re-sent FACTS carries definite canUse 0, not unknown",
	#S.sent == 1 and sentFields[10] == "0"
)

-- Stops when the draw locks or the player declares.
ns.draw.current = hiddenDraw
ns.draw.current.phase = "locked"
check(
	"stops_on_answer_or_draw_end: a locked draw is not retried",
	not retry.pending(ns.draw.current) and retry.step(5) == false
)
ns.draw.current.phase = "open"
ns.draw.current.myTier = "R"
check("stops_on_answer_or_draw_end: a declared player is not retried", not retry.pending(ns.draw.current))
ns.draw.current.myTier = nil

-- The card state and the declare guard follow the same pending answer.
cached, answer = false, nil
local live = { id = "9:4", phase = "open", itemId = 890, host = false, link = d.link, filter = d.filter, tally = {} }
ns.draw.current = live
local state = ns.votecard.tierState(live)
check("a pending tier is disabled and flagged pending", state.N.enabled == false and state.N.pending == true)
check("the pending reason is the checking text", state.N.reason == ns.eligibility.CHECKING)
check("Roll and Pass stay enabled while pending", state.R.enabled and state.X.enabled and not state.R.pending)
ok, why = ns.peerstate.declare("N")
check("declaring on a pending tier is refused with the checking reason", ok == false and why == ns.eligibility.CHECKING)
cached, answer = true, true
state = ns.votecard.tierState(live)
check("an answered usable tier opens and is no longer pending", state.N.enabled and not state.N.pending)
live.phase = "locked"
state = ns.votecard.tierState(live)
check("after the draw a pending check reads could-not-check", not state.N.pending)

-- Post-declare freeze: a spec swap after declaring sends no further draw
-- FACTS, while the session PROFILE still broadcasts the new spec.
cached, answer = true, true
S.traitFixture.spent[1] = { 31, 20, 0 }
S.professions = {}
S.professionRanks = nil
ns.draw.open({
	id = "9:9",
	epoch = 9,
	phase = "open",
	host = false,
	itemId = 777,
	link = d.link,
	filter = { specs = { "Warrior:Arms" }, professions = {}, collect = "wear" },
})
local freezeDraw = ns.draw.current
freezeDraw.pendingTier = "N"
S.sent = {}
local repaintsBeforeFreeze = repaints
S.traitFixture.spent[1] = { 0, 51, 0 }
S.fire("PLAYER_TALENT_UPDATE")
local function countWire(kind)
	local total = 0
	for _, entry in ipairs(S.sent) do
		if entry.text:find("^HDM1|" .. kind .. "|", 1) then
			total = total + 1
		end
	end
	return total
end
check(
	"post_declare_spec_swap_freezes_draw_facts: pending declare freezes FACTS on the talent event",
	countWire("FACTS") == 0 and repaints == repaintsBeforeFreeze
)
S.advance(0.8)
check("post_declare_spec_swap_freezes_draw_facts: FACTS still frozen after the ticker step", countWire("FACTS") == 0)
check(
	"post_declare_spec_swap_freezes_draw_facts: session PROFILE still broadcasts the new spec",
	countWire("PROFILE") >= 1 and (S.sent[#S.sent] or {}).text ~= nil
)
freezeDraw.pendingTier = nil
freezeDraw.myTier = "N"
S.traitFixture.spent[1] = { 31, 20, 0 }
S.sent = {}
S.fire("PLAYER_TALENT_UPDATE")
S.advance(0.8)
check(
	"post_declare_spec_swap_freezes_draw_facts: declared vote freezes FACTS while PROFILE follows",
	countWire("FACTS") == 0 and countWire("PROFILE") >= 1
)
S.traitFixture.spent[1] = { 31, 20, 0 }

-- Legacy fallback: with C_Traits absent secondSpec stays nil by design (D1) and
-- must not keep the retry ticker armed for the whole draw.
cached, answer = true, true
S.clearTraits()
_G.C_SpecializationInfo = {
	IsSpecSelectionEnabled = function()
		return true
	end,
	GetSpecialization = function()
		return 1
	end,
	GetSpecializationInfo = function(index)
		return 100 + index, "Arms"
	end,
}
S.professions = {}
S.equipment = {}
local legacyDraw = {
	id = "9:legacy",
	phase = "open",
	host = false,
	itemId = 777,
	link = d.link,
	filter = { specs = {}, professions = {}, collect = "wear" },
	tally = {},
}
ns.draw.current = legacyDraw
retry.begin(legacyDraw)
local legacyRaw = ns.eligibilityFacts.read(777)
check(
	"legacy_second_spec_not_unknown: sanity, legacy read gives Arms with a nil secondSpec",
	legacyRaw.specName == "Arms" and legacyRaw.secondSpec == nil and legacyRaw.professions ~= nil
)
check(
	"legacy_second_spec_not_unknown: nil secondSpec without C_Traits is not a pending core fact",
	retry.coreFactsUnknown(legacyDraw) == false and not retry.pending(legacyDraw)
)

S.realPrint("test_filter_retry ok")
