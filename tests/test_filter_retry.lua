-- test_filter_retry.lua -- local re-read duty in eligibility (elig.recheck*):
-- unanswered local checks keep resolving on item/skill/talent events and the
-- capped interval through the library read layer (ns.facts), with no Hoardmark
-- wire traffic (task 3.1 replaced the FACTS resend).
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Host" })
S.lootMethod = { 2, 1, nil } -- Host-Realm is Master Looter
local elig = ns.eligibility
local retry = {
	begin = function(d)
		return elig.recheckBegin(d)
	end,
	step = function(e)
		return elig.recheckStep(e)
	end,
	pending = function(d)
		return elig.recheckPending(d)
	end,
	interval = function()
		return elig.recheckInterval()
	end,
	onItemInfo = function(id)
		return elig.recheckOnItemInfo(id)
	end,
	coreFactsUnknown = function(d)
		return elig.recheckCoreUnknown(d)
	end,
}

-- Own facts and item answers come from the library double (task 3.1). Seeding
-- uses the bare member name plus the canonical alias the addon asks for.
local savedRequestLoad = C_Item.RequestLoadItemDataByID
local requested = {}
C_Item.RequestLoadItemDataByID = function(id)
	requested[#requested + 1] = id
end
local function seedOwn(snap)
	S.setFacts("Me", snap)
	S.facts["Me-Realm"] = S.facts["Me"]
end
local function seedAnswer(kind, itemId, answer)
	S.setFactAnswer("Me", kind, itemId, answer)
	S.factAnswers["Me-Realm"] = S.factAnswers["Me"]
end
local function completeOwn()
	seedOwn({
		class = "WARRIOR",
		level = 60,
		spec = { active = "Arms", second = false },
		professions = {},
	})
end
completeOwn()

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
elig.onRecheckChange = function()
	repaints = repaints + 1
end

-- begin asks the game for the item once per draw.
retry.begin(d)
retry.begin(d)
check("the item is requested once", #requested == 1 and requested[1] == 777)
check("an unanswered canuse is pending", retry.pending(d))

-- Interval resolves the pending check and repaints, sending no wire traffic.
S.sent = {}
check("no re-read before the first interval", retry.step(0.1) == false)
seedAnswer("canuse", 777, true)
check(
	"read_not_ready_resolves_on_interval: the answer is picked up on the interval and repaints",
	retry.step(0.2) == true and repaints == 1
)
check("an answered tier is no longer pending", not retry.pending(d))
check("resolution sends no Hoardmark wire traffic", #S.sent == 0)
check("stops_on_answer_or_draw_end: nothing is re-read once answered", retry.step(5) == false and repaints == 1)

-- No owned-gear level gates Need (removed requirement): an unrestricted usable
-- item's Need is open with no owned reading anywhere.
local dOwned = {
	id = "9:5",
	phase = "open",
	host = false,
	itemId = 777,
	link = d.link,
	filter = { specs = {}, professions = {} },
	tally = {},
}
ns.draw.current = dOwned
retry.begin(dOwned)
local ownedState = ns.votecard.tierState(dOwned)
check(
	"owned level no longer holds Need: usable unrestricted Need open",
	ownedState.N.enabled and not ownedState.N.pending and ownedState.N.reason == nil
)
check("Roll and Pass stay open", ownedState.R.enabled and ownedState.X.enabled)

-- The item event answers at once, without waiting for the timer.
ns.draw.current =
	{ id = "9:2", phase = "open", host = false, itemId = 888, link = d.link, filter = d.filter, tally = {} }
retry.begin(ns.draw.current)
check("a new draw is requested", requested[3] == 888)
repaints = 0
seedAnswer("canuse", 888, true)
retry.onItemInfo(888)
check("item_event_resolves_immediately: the item event repaints at once", repaints == 1)
retry.onItemInfo(999)
check("an unrelated item changes nothing", repaints == 1)

-- Backoff: 0.25, 0.375, 0.5625, 0.84375, then the 1.0 cap.
ns.draw.current =
	{ id = "9:3", phase = "open", host = false, itemId = 889, link = d.link, filter = d.filter, tally = {} }
retry.begin(ns.draw.current)
local expected = { 0.375, 0.5625, 0.84375, 1.0, 1.0 }
check("the first interval is 0.25 s", math.abs(retry.interval() - 0.25) < 1e-9)
for index, want in ipairs(expected) do
	check("an unanswered read does not repaint", retry.step(retry.interval()) == false)
	check("interval " .. index .. " grows to " .. want, math.abs(retry.interval() - want) < 1e-9)
end

-- Hidden card: core facts are unreadable when the draw opens and the vote card
-- was never shown, yet skill/talent events resolve them locally.
seedOwn({ class = "WARRIOR", level = 60 })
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
seedOwn({
	class = "WARRIOR",
	level = 60,
	spec = { active = "Arms", second = false },
	professions = { { name = "Mining", rank = 200 } },
})
repaints = 0
S.fire("PLAYER_TALENT_UPDATE")
check(
	"hidden_card_and_skill_talent_events_resolve: talent event resolves without the card",
	not retry.pending(hiddenDraw) and repaints == 1
)
check(
	"hidden_card_and_skill_talent_events_resolve: tiers open after resolution",
	ns.votecard.tierState(hiddenDraw).N.enabled == true
)
completeOwn()
ns.draw.open({
	id = "9:7",
	epoch = 9,
	phase = "open",
	host = false,
	itemId = 892,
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
seedAnswer("canuse", 892, true)
S.pumpFactAnswers()
check("hidden_card_and_skill_talent_events_resolve: cadence draw resolves on the ticker", retry.step(1) == true)
ns.cardView.hide()

-- A canuse that resolves definite false closes tiers with a definite reason,
-- never a pending unknown: the card and the evaluator read the same answer.
ns.draw.open({
	id = "9:8",
	epoch = 9,
	phase = "open",
	host = false,
	itemId = 891,
	link = d.link,
	filter = { specs = {}, professions = {}, collect = "wear" },
})
seedAnswer("canuse", 891, false)
S.pumpFactAnswers()
check("definite-false resolution re-reads on the interval", retry.step(1) == true)
local falseState = ns.votecard.tierState(ns.draw.current)
check(
	"definite false closes Need naming the usable check, not pending",
	falseState.N.enabled == false and falseState.N.pending == false and falseState.N.reason ~= nil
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
local live = { id = "9:4", phase = "open", itemId = 890, host = false, link = d.link, filter = d.filter, tally = {} }
ns.draw.current = live
local state = ns.votecard.tierState(live)
check("a pending tier is disabled and flagged pending", state.N.enabled == false and state.N.pending == true)
check("the pending reason is the checking text", state.N.reason == ns.eligibility.CHECKING)
check("Roll and Pass stay enabled while pending", state.R.enabled and state.X.enabled and not state.R.pending)
local ok, why = ns.peerstate.declare("N")
check("declaring on a pending tier is refused with the checking reason", ok == false and why == ns.eligibility.CHECKING)
seedAnswer("canuse", 890, true)
ns.gate.ensureDrawQuestions(live)
state = ns.votecard.tierState(live)
check("an answered usable tier opens and is no longer pending", state.N.enabled and not state.N.pending)
live.phase = "locked"
state = ns.votecard.tierState(live)
check("after the draw a pending check reads could-not-check", not state.N.pending)

-- Post-declare freeze: a spec swap after declaring re-reads nothing for the
-- draw (the publisher's own announcements are the library's business).
completeOwn()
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
seedOwn({
	class = "WARRIOR",
	level = 60,
	spec = { active = "Fury", second = false },
	professions = {},
})
S.fire("PLAYER_TALENT_UPDATE")
check(
	"post_declare_spec_swap_freezes_draw_facts: pending declare freezes local re-reads on the talent event",
	repaints == repaintsBeforeFreeze and #S.sent == 0
)
S.advance(0.8)
check("post_declare_spec_swap_freezes_draw_facts: still frozen after the ticker step", repaints == repaintsBeforeFreeze)
freezeDraw.pendingTier = nil
freezeDraw.myTier = "N"
completeOwn()
S.sent = {}
S.fire("PLAYER_TALENT_UPDATE")
S.advance(0.8)
check(
	"post_declare_spec_swap_freezes_draw_facts: declared vote freezes local re-reads",
	repaints == repaintsBeforeFreeze and #S.sent == 0
)

-- An unreadable second spec is an unknown core fact (the library states it
-- plainly); usable-now tiers still resolve from the canuse answer alone.
seedOwn({ class = "WARRIOR", level = 60, spec = { active = "Arms" }, professions = {} })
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
local snap = ns.facts.snapshot("Me-Realm")
check(
	"library_second_spec_unreadable_is_unknown: snapshot spec active Arms, second unknown",
	snap.spec ~= nil and snap.spec.active == "Arms" and snap.spec.second == nil and snap.professions ~= nil
)
check(
	"library_second_spec_unreadable_is_unknown: unknown second spec is a pending core fact",
	retry.coreFactsUnknown(legacyDraw) == true
)
check(
	"library_second_spec_unreadable_is_unknown: wear tiers still resolve from canuse",
	ns.votecard.tierState(legacyDraw).N.enabled == true
)

C_Item.RequestLoadItemDataByID = savedRequestLoad
S.resetFacts()
elig.onRecheckChange = nil

S.realPrint("test_filter_retry ok")
