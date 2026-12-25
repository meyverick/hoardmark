-- test_stub_facts.lua -- stub self-check for the LibCharacterFacts doubles:
-- Get, Watch, WatchGroup, Ask and WatchAsk mirror the real library's return
-- shapes, nil-plus-reason refusals, detached values, the 24-handle limit and
-- Settled/Cancel semantics (modules/LibCharacterFacts/read.lua).
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local LCF = _G.LibCharacterFacts
check("LibCharacterFacts double installed", type(LCF) == "table" and LCF.interface == 3)

local function record()
	local events = {}
	return events, function(...)
		events[#events + 1] = { ... }
	end
end

-- Get on a player with nothing held returns an empty snapshot, not nil.
local empty = LCF:Get("Alice-Realm")
check(
	"Get empty snapshot shape",
	type(empty) == "table"
		and empty.class == nil
		and empty.level == nil
		and empty.spec == nil
		and empty.professions == nil
		and empty.ilvl == nil
		and empty.gear == nil
		and type(empty.age) == "table"
)

-- Get returns held facts detached: mutating the snapshot or the input table
-- afterwards never reaches the store.
S.setGroup({ "Alice", "Bob" })
local input = {
	class = "WARRIOR",
	level = 60,
	spec = { active = "Arms", second = "Fury" },
	professions = { { name = "Mining", rank = 300 } },
	ilvl = 55.5,
	gear = { [1] = "item:1" },
	age = { id = 4, spec = 9 },
}
S.setFacts("Alice-Realm", input)
input.spec.active = "Protection"
input.professions[1].rank = 1
local snap = LCF:Get("Alice-Realm")
check(
	"Get returns held facts",
	snap.class == "WARRIOR"
		and snap.level == 60
		and snap.spec.active == "Arms"
		and snap.spec.second == "Fury"
		and snap.professions[1].name == "Mining"
		and snap.professions[1].rank == 300
		and snap.ilvl == 55.5
		and snap.gear[1] == "item:1"
		and snap.age.id == 4
		and snap.age.spec == 9
		and snap.age.prof == nil
)
snap.spec.active = "Fury"
snap.professions[1].rank = 2
local snap2 = LCF:Get("Alice-Realm")
check("Get snapshot is detached", snap2.spec.active == "Arms" and snap2.professions[1].rank == 300)

-- Invalid facts read as not held, field by field, like the real validators.
S.setFacts("Bob-Realm", {
	class = "MAGE",
	level = 0,
	spec = { active = "Fire9x", second = false },
	professions = { { name = "Tailoring", rank = 1001 } },
	ilvl = 0,
})
local bad = LCF:Get("Bob-Realm")
check(
	"Get drops invalid id, spec, professions and ilvl",
	bad.class == nil and bad.level == nil and bad.spec == nil and bad.professions == nil and bad.ilvl == nil
)
S.setFact("Bob-Realm", "level", 40)
S.setFact("Bob-Realm", "class", "MAGE")
check("valid id reads back", LCF:Get("Bob-Realm").level == 40 and LCF:Get("Bob-Realm").class == "MAGE")
S.setFact("Bob-Realm", "spec", { active = false, second = "Frost" })
local noSpec = LCF:Get("Bob-Realm")
check(
	"known-none spec stays known-none",
	noSpec.spec ~= nil and noSpec.spec.active == false and noSpec.spec.second == "Frost"
)

-- Bad player arguments refuse with a reason, never a snapshot.
local got, why = LCF:Get(nil)
check("Get bad name refused", got == nil and why == "bad-name")
got, why = LCF:Get(S.sealed())
check("Get secret player refused", got == nil and why == "secret-value")
got, why = LCF:Get(string.rep("x", 97))
check("Get over-long name refused", got == nil and why == "bad-name")

-- Inert: every call refuses with no-peer-data and no callback ever runs.
S.lcfInert = true
local inertEvents, inertCb = record()
local inertGot, inertWhy = LCF:Get("Alice-Realm")
local inertWatch, inertWatchWhy = LCF:Watch("Alice-Realm", inertCb)
local inertGroup, inertGroupWhy = LCF:WatchGroup("party", inertCb)
local inertAsk, inertAskWhy = LCF:Ask("Alice-Realm", "canuse", 1, inertCb)
local inertQ, inertQWhy = LCF:WatchAsk("party", "canuse", 1, inertCb)
S.lcfInert = false
check(
	"inert refuses every call with no-peer-data",
	inertGot == nil
		and inertWhy == "no-peer-data"
		and inertWatch == nil
		and inertWatchWhy == "no-peer-data"
		and inertGroup == nil
		and inertGroupWhy == "no-peer-data"
		and inertAsk == nil
		and inertAskWhy == "no-peer-data"
		and inertQ == nil
		and inertQWhy == "no-peer-data"
		and #inertEvents == 0
)

-- Watch: initial delivery, later changes, gone with its reason, dot style.
S.resetFacts()
S.setFacts("Alice-Realm", {
	class = "PRIEST",
	level = 60,
	spec = { active = "Holy", second = false },
	professions = { { name = "Tailoring", rank = 250 } },
	ilvl = 50,
})
local events, cb = record()
local handle = LCF.Watch("Alice-Realm", cb)
check("Watch returns a handle", type(handle) == "table" and type(handle.Cancel) == "function")
local fields = {}
for _, event in ipairs(events) do
	fields[event[3]] = event
end
check(
	"Watch initial delivery carries each held field",
	events[1][1] == "value"
		and fields.id ~= nil
		and fields.id[4].class == "PRIEST"
		and fields.spec ~= nil
		and fields.spec[4].active == "Holy"
		and fields.prof[4][1].rank == 250
		and fields.ilvl[4] == 50
		and fields.gear == nil
)
-- A callback mutating its copy never reaches the store or Get.
events[1][4].level = 1
check("Watch values are detached", LCF:Get("Alice-Realm").level == 60)
S.setFact("Alice-Realm", "ilvl", 51.25)
check("Watch delivers later changes", events[#events][3] == "ilvl" and events[#events][4] == 51.25)
S.clearFact("Alice-Realm", "gear", "removed")
S.setFact("Alice-Realm", "spec", { active = "Shadow", second = false })
S.clearFact("Alice-Realm", "spec", "left")
local last = events[#events]
check(
	"Watch gone carries nil value and its reason",
	last[1] == "gone" and last[2] == "Alice-Realm" and last[3] == "spec" and last[4] == nil and last[5].reason == "left"
)

-- Bad Watch arguments refuse and never call back.
local badEvents, badCb = record()
local badHandle, badWhy = LCF:Watch("Alice-Realm", "notafunction")
local laneHandle, laneWhy = LCF:WatchGroup("arena", badCb)
check(
	"Watch bad callback and lane refused",
	badHandle == nil and badWhy == "bad-argument" and laneHandle == nil and laneWhy == "bad-lane" and #badEvents == 0
)

-- A raising callback is counted and never stops other watchers.
local boomHandle = LCF:Watch("Alice-Realm", function()
	error("boom")
end)
local goodEvents, goodCb = record()
local goodHandle = LCF:Watch("Alice-Realm", goodCb)
local errorsBefore = S.factCallbackErrors
S.setFact("Alice-Realm", "level", 61)
check(
	"raising callback counted, other watcher still served",
	S.factCallbackErrors > errorsBefore and goodEvents[#goodEvents][3] == "id"
)
boomHandle:Cancel()
goodHandle:Cancel()

-- WatchGroup deliveries are bound to the current members; a named Watch follows its player anywhere.
S.setGroup({ "Alice-Realm", "Bob-Realm" })
local groupEvents, groupCb = record()
local groupHandle = LCF:WatchGroup("raid", groupCb)
local namedEvents, namedCb = record()
local namedHandle = LCF:Watch("Outsider-Realm", namedCb)
local groupCount = #groupEvents
S.setFacts("Outsider-Realm", { class = "ROGUE", level = 20 })
check(
	"group watch bound to members, named watch follows the player",
	groupCount > 0 and #groupEvents == groupCount and #namedEvents > 0 and namedEvents[1][4].class == "ROGUE"
)
namedHandle:Cancel()
groupHandle:Cancel()

-- Handles: Settled is false until settled, nil after Cancel; Cancel is true once.
check("handle starts unsettled", handle:Settled() == false)
S.settleFactWatches()
check("settleFactWatches settles live handles", handle:Settled() == true)
S.setFact("Alice-Realm", "ilvl", 52)
check("settled events still deliver", events[#events][4] == 52)
check("Cancel returns true once, then false", handle:Cancel() == true and handle:Cancel() == false)
check("Settled is nil after Cancel", handle:Settled() == nil)
local afterCancel = #events
S.setFact("Alice-Realm", "ilvl", 53)
check("no delivery after Cancel", #events == afterCancel)

-- Ask: answered, unavailable, timeout, bad arguments, exactly one callback.
S.setFactAnswer("Alice-Realm", "canuse", 19019, true)
S.setFactAnswer("Alice-Realm", "recipe", 19019, false)
S.setFactAnswerReason("Alice-Realm", "mount", 19019, "unavailable")
local answers = {}
local function ask(player, kind, itemId)
	return LCF:Ask(player, kind, itemId, function(answer, reason, info)
		answers[#answers + 1] = { answer = answer, reason = reason, info = info }
	end)
end
local askHandle = ask("Alice-Realm", "canuse", 19019)
check(
	"Ask answered true once",
	type(askHandle) == "table" and #answers == 1 and answers[1].answer == true and answers[1].reason == nil
)
check("Ask handle already delivered: Cancel is false", askHandle.Cancel(askHandle) == false)
ask("Alice-Realm", "recipe", 19019)
ask("Alice-Realm", "mount", 19019)
ask("Alice-Realm", "toy", 19019)
check(
	"Ask false and unavailable answers arrive at once; unheld stays pending",
	answers[2].answer == false and answers[3].answer == nil and answers[3].reason == "unavailable" and #answers == 3
)
S.pumpFactAnswers()
check("pumped unheld Ask times out", #answers == 4 and answers[4].answer == nil and answers[4].reason == "timeout")
local never = 0
local function neverCb()
	never = never + 1
end
local badAsk, badAskWhy = LCF:Ask("Alice-Realm", "dance", 1, neverCb)
local badAsk2, badAskWhy2 = LCF:Ask("Alice-Realm", "canuse", 0, neverCb)
local badAsk3, badAskWhy3 = LCF:Ask("Alice-Realm", "canuse", 1.5, neverCb)
local badAsk4, badAskWhy4 = LCF:Ask(S.sealed(), "canuse", 1, neverCb)
check(
	"Ask bad arguments refuse without callbacks",
	badAsk == nil
		and badAskWhy == "bad-argument"
		and badAsk2 == nil
		and badAskWhy2 == "bad-argument"
		and badAsk3 == nil
		and badAskWhy3 == "bad-argument"
		and badAsk4 == nil
		and badAskWhy4 == "secret-value"
		and never == 0
)
for _, kind in ipairs({ "recipe", "mount", "toy", "heirloom", "canuse" }) do
	S.setFactAnswer("Bob-Realm", kind, 7, true)
	local seen
	LCF:Ask("Bob-Realm", kind, 7, {}, function(answer)
		seen = answer
	end)
	check("Ask accepts kind " .. kind .. " with opts", seen == true)
end

-- Deferred Ask: nothing until pumped; cancelling reports cancelled exactly once.
S.factAskDeferred = true
local deferred = {}
LCF:Ask("Alice-Realm", "canuse", 19019, function(answer, reason)
	deferred[#deferred + 1] = { answer = answer, reason = reason }
end)
check("deferred Ask stays pending", #deferred == 0)
S.pumpFactAnswers()
check("pumped Ask delivers once", #deferred == 1 and deferred[1].answer == true)
local cancelled = {}
local cancelHandle = LCF:Ask("Alice-Realm", "canuse", 19019, function(answer, reason)
	cancelled[#cancelled + 1] = { answer = answer, reason = reason }
end)
check("deferred Cancel reports true once", cancelHandle:Cancel() == true and cancelHandle:Cancel() == false)
check(
	"cancelled Ask reports cancelled once",
	#cancelled == 1 and cancelled[1].answer == nil and cancelled[1].reason == "cancelled"
)
S.pumpFactAnswers()
check("pump never redelivers a cancelled Ask", #cancelled == 1)
S.factAskDeferred = false

-- WatchAsk: value and gone delivery, unavailable is never false, 24-handle limit.
S.resetFacts()
S.setGroup({ "Alice-Realm", "Bob-Realm" })
S.setFacts("Alice-Realm", { class = "MAGE", level = 60 })
S.setFactAnswer("Alice-Realm", "recipe", 55, false)
S.setFactAnswerReason("Bob-Realm", "recipe", 55, "busy")
local qEvents, qCb = record()
local qHandle = LCF:WatchAsk("party", "recipe", 55, qCb)
check("WatchAsk returns a handle", type(qHandle) == "table" and qHandle:Settled() == false)
local byPlayer = {}
for _, event in ipairs(qEvents) do
	byPlayer[event[2]] = event
end
check(
	"WatchAsk initial value and gone",
	byPlayer["Alice-Realm"][1] == "value"
		and byPlayer["Alice-Realm"][5] == false
		and byPlayer["Alice-Realm"][3] == "recipe"
		and byPlayer["Alice-Realm"][4] == 55
		and byPlayer["Bob-Realm"][1] == "gone"
		and byPlayer["Bob-Realm"][5] == nil
		and byPlayer["Bob-Realm"][6].reason == "busy"
)
S.setFactAnswer("Bob-Realm", "recipe", 55, true)
local lastQ = qEvents[#qEvents]
check(
	"WatchAsk later answer arrives as value",
	lastQ[1] == "value" and lastQ[2] == "Bob-Realm" and lastQ[3] == "recipe" and lastQ[4] == 55 and lastQ[5] == true
)
S.settleFactWatches()
check("WatchAsk settles like a watch", qHandle:Settled() == true)
local badQ, badQWhy = LCF:WatchAsk("party", "dance", 55, qCb)
check("WatchAsk bad kind refused", badQ == nil and badQWhy == "bad-argument")

local handles = { qHandle }
for i = 1, 23 do
	handles[#handles + 1] = LCF:WatchAsk("party", "toy", 1000 + i, function() end)
end
local ambientCount, questionCount = LCF._watchCounts()
local overflow, overflowWhy = LCF:WatchAsk("party", "toy", 9999, function() end)
check(
	"24 question watches fit, the 25th is the limit",
	questionCount == 24 and overflow == nil and overflowWhy == "limit"
)
handles[1]:Cancel()
local refill = LCF:WatchAsk("party", "toy", 9999, function() end)
check("cancelling a question watch frees its place", type(refill) == "table")
refill:Cancel()
for _, h in ipairs(handles) do
	h:Cancel()
end
check("all question watches cancelled", select(2, LCF._watchCounts()) == 0)
check("ambient count tracks live watches", ambientCount >= 0)

-- Roster changes: group watches get gone/left for a leaver and replayed values for a joiner;
-- a named (direct-scope) watch never sees "left" for a departure.
do
	S.resetFacts()
	S.setGroup({ "Alice-Realm", "Bob-Realm" })
	S.setFacts("Bob-Realm", { class = "MAGE", level = 40, ilvl = 30 })
	S.setFactAnswer("Bob-Realm", "recipe", 55, true)
	local groupEvents, groupCb = record()
	local groupHandle = LCF:WatchGroup("party", groupCb)
	local qEvents, qCb = record()
	local qHandle = LCF:WatchAsk("party", "recipe", 55, qCb)
	local namedEvents, namedCb = record()
	local namedHandle = LCF:Watch("Bob-Realm", namedCb)
	local namedBefore = #namedEvents
	S.setGroup({ "Alice-Realm" })
	local leftByField = {}
	for _, event in ipairs(groupEvents) do
		if event[2] == "Bob-Realm" and event[1] == "gone" then
			leftByField[event[3]] = event
		end
	end
	check(
		"group watch gets gone/left per held field when a member leaves",
		leftByField.id ~= nil
			and leftByField.id[5].reason == "left"
			and leftByField.ilvl ~= nil
			and leftByField.ilvl[5].reason == "left"
	)
	local lastQ = qEvents[#qEvents]
	check(
		"question watch gets gone/left when its member leaves",
		lastQ[1] == "gone"
			and lastQ[2] == "Bob-Realm"
			and lastQ[3] == "recipe"
			and lastQ[5] == nil
			and lastQ[6].reason == "left"
	)
	check("named watch sees no left for a departure", #namedEvents == namedBefore)
	S.setFacts("Carol-Realm", { class = "ROGUE", level = 22 })
	S.setFactAnswer("Carol-Realm", "recipe", 55, false)
	local groupBefore, qBefore = #groupEvents, #qEvents
	S.setGroup({ "Alice-Realm", "Carol-Realm" })
	local joined
	for i = groupBefore + 1, #groupEvents do
		if groupEvents[i][2] == "Carol-Realm" and groupEvents[i][3] == "id" then
			joined = groupEvents[i]
		end
	end
	local joinedQ = qEvents[#qEvents]
	check(
		"joiner held values replay to the group watch",
		joined ~= nil and joined[1] == "value" and joined[4].class == "ROGUE" and joined[4].level == 22
	)
	check(
		"joiner held answer replays to the question watch",
		#qEvents > qBefore and joinedQ[1] == "value" and joinedQ[2] == "Carol-Realm" and joinedQ[5] == false
	)
	groupHandle:Cancel()
	qHandle:Cancel()
	namedHandle:Cancel()
end

-- Ask with nothing held stays pending (never a synchronous timeout); an answer set
-- meanwhile is the one the pump delivers.
do
	S.resetFacts()
	local seen = {}
	LCF:Ask("Alice-Realm", "toy", 777, function(answer, reason)
		seen[#seen + 1] = { answer = answer, reason = reason }
	end)
	check("unheld Ask does not call back synchronously", #seen == 0)
	S.setFactAnswer("Alice-Realm", "toy", 777, true)
	check("meanwhile answer does not deliver early", #seen == 0)
	S.pumpFactAnswers()
	check("pumped Ask delivers the meanwhile answer", #seen == 1 and seen[1].answer == true)
end

-- Group watches (ambient and question) never report the local player's own
-- values, at registration or later; a named Watch on the own player evaluates
-- locally, and an own Ask answers at once (held answer, or unavailable when cold).
do
	S.resetFacts()
	S.setGroup({ "Bob" })
	S.setFacts("Me", { class = "WARRIOR", level = 60 })
	S.facts["Me-Realm"] = S.facts["Me"] -- own facts under both name forms, like the fixtures alias them
	S.setFacts("Bob", { class = "MAGE", level = 60 })
	S.setFactAnswer("Me", "canuse", 4242, true)
	S.setFactAnswer("Bob", "canuse", 4242, false)
	local gEvents, gCb = record()
	local gHandle = LCF:WatchGroup("party", gCb)
	local qEvents, qCb = record()
	local qHandle = LCF:WatchAsk("party", "canuse", 4242, qCb)
	local function sawOwn(events, fieldIndex)
		for _, event in ipairs(events) do
			if event[2] == "Me" or event[2] == "Me-Realm" then
				return true, event[fieldIndex]
			end
		end
		return false, nil
	end
	local bobAmbient, bobQuestion = false, false
	for _, event in ipairs(gEvents) do
		bobAmbient = bobAmbient or event[2] == "Bob"
	end
	for _, event in ipairs(qEvents) do
		bobQuestion = bobQuestion or (event[2] == "Bob" and event[5] == false)
	end
	check(
		"group watches deliver others but never own at registration",
		not (sawOwn(gEvents, 3)) and not (sawOwn(qEvents, 3)) and bobAmbient and bobQuestion
	)
	local gCount, qCount = #gEvents, #qEvents
	S.setFactAnswer("Me", "canuse", 4242, false)
	S.setFact("Me", "level", 61)
	check("later own changes stay silent on group watches", #gEvents == gCount and #qEvents == qCount)
	local nEvents, nCb = record()
	local nHandle = LCF:Watch("Me-Realm", nCb)
	local namedOwn = false
	for _, event in ipairs(nEvents) do
		if event[1] == "value" and event[3] == "id" and event[4].level == 61 then
			namedOwn = true
		end
	end
	check("named watch on own player evaluates locally", namedOwn)
	S.factAskDeferred = true
	local ownSeen, coldSeen = {}, {}
	LCF:Ask("Me-Realm", "canuse", 4242, function(answer, reason)
		ownSeen[#ownSeen + 1] = { answer = answer, reason = reason }
	end)
	LCF:Ask("Me", "toy", 4243, function(answer, reason)
		coldSeen[#coldSeen + 1] = { answer = answer, reason = reason }
	end)
	S.factAskDeferred = false
	check(
		"own Ask answers at once despite the deferred flag; cold own is unavailable",
		#ownSeen == 1
			and ownSeen[1].answer == false
			and #coldSeen == 1
			and coldSeen[1].answer == nil
			and coldSeen[1].reason == "unavailable"
	)
	gHandle:Cancel()
	qHandle:Cancel()
	nHandle:Cancel()
end

S.realPrint("test_stub_facts ok")
