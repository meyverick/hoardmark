-- test_filter_retry.lua -- a pending filter check is retried: item request once, item event, interval backoff.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local retry = ns.filterRetry

-- A draw whose gear filter needs the wear check; the player's client answers per `answer`.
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
	itemId = 777,
	link = "|cffffffff|Hitem:777::::::::60:::::|h[Helm]|h|r",
	filter = { specs = {}, professions = {}, collect = "wear" },
	myTier = nil,
	tally = {},
	cost = 5,
}
ns.draw.current = d
ns.draw.frozen = false

local repaints = 0
retry.onChange = function()
	repaints = repaints + 1
end

-- begin asks the game for the item once per draw.
retry.begin(d)
retry.begin(d)
check("the item is requested once", #requested == 1 and requested[1] == 777)
check("an uncached item is pending", retry.pending(d))

-- The interval starts quick and grows to the cap.
check("no re-read before the first interval", retry.step(0.1) == false)
cached, answer = true, true
check("the answer is picked up on the interval and repaints", retry.step(0.2) == true and repaints == 1)
check("an answered tier is no longer pending", not retry.pending(d))
check("nothing is re-read once answered", retry.step(5) == false and repaints == 1)

-- The item event answers at once, without waiting for the timer.
cached, answer = false, nil
ns.draw.current = { id = "9:2", phase = "open", itemId = 888, link = d.link, filter = d.filter, tally = {}, cost = 5 }
retry.begin(ns.draw.current)
check("a new draw is requested", requested[2] == 888)
repaints = 0
cached, answer = true, true
retry.onItemInfo(888)
check("the item event repaints at once", repaints == 1)
retry.onItemInfo(999)
check("an unrelated item changes nothing", repaints == 1)

-- Backoff: 0.25, 0.375, 0.5625, 0.84375, then the 1.0 cap.
cached, answer = false, nil
ns.draw.current = { id = "9:3", phase = "open", itemId = 889, link = d.link, filter = d.filter, tally = {}, cost = 5 }
retry.begin(ns.draw.current)
local expected = { 0.375, 0.5625, 0.84375, 1.0, 1.0 }
check("the first interval is 0.25 s", math.abs(retry.interval() - 0.25) < 1e-9)
for index, want in ipairs(expected) do
	check("an unanswered read does not repaint", retry.step(retry.interval()) == false)
	check("interval " .. index .. " grows to " .. want, math.abs(retry.interval() - want) < 1e-9)
end

-- Stops when the draw locks or the player declares.
ns.draw.current.phase = "locked"
check("a locked draw is not retried", not retry.pending(ns.draw.current) and retry.step(5) == false)
ns.draw.current.phase = "open"
ns.draw.current.myTier = "R"
check("a declared player is not retried", not retry.pending(ns.draw.current))

-- The card state and the declare guard follow the same pending answer.
cached, answer = false, nil
local live =
	{ id = "9:4", phase = "open", itemId = 890, host = false, link = d.link, filter = d.filter, tally = {}, cost = 5 }
ns.draw.current = live
local state = ns.votecard.tierState(live)
check("a pending tier is disabled and flagged pending", state.N.enabled == false and state.N.pending == true)
check("the pending reason is the checking text", state.N.reason == ns.eligibility.CHECKING)
check("Roll and Pass stay enabled while pending", state.R.enabled and state.X.enabled and not state.R.pending)
local ok, why = ns.peerstate.declare("N")
check("declaring on a pending tier is refused with the checking reason", ok == false and why == ns.eligibility.CHECKING)
cached, answer = true, true
state = ns.votecard.tierState(live)
check("an answered usable tier opens and is no longer pending", state.N.enabled and not state.N.pending)
live.phase = "locked"
state = ns.votecard.tierState(live)
check("after the draw a pending check reads could-not-check", not state.N.pending)

S.realPrint("test_filter_retry ok")
