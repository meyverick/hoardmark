-- test_inspect.lua -- polite host NotifyInspect queue and active-spec anti-spoof checks.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local inspect = ns.inspect
check("inspect module loaded", inspect ~= nil)

S.setGroup({ "Warrior", "Mage", "Priest" })
S.lootMethod = { 2, 0, nil } -- player is Master Looter
S.classes = { player = "WARRIOR", party1 = "WARRIOR", party2 = "MAGE", party3 = "PRIEST" }
local levels = { player = 60, party1 = 60, party2 = 60, party3 = 60 }
UnitLevel = function(unit)
	return levels[unit]
end
S.setTraits({
	trees = { "Arms", "Fury", "Protection" },
	spent = { { 31, 20, 0 } },
	activeGroup = 1,
	numGroups = 2,
	initialized = true,
	configIDs = { 101, 102 },
	inspect = { trees = { "Arms", "Fury", "Protection" }, spent = { { 0, 51, 0 } } },
})
S.inspectOnNotify = function()
	S.inspectValid = true
end

local elig = ns.eligibility
local armsFilter = { specs = { "Warrior:Arms" }, professions = {} }
ns.facts.ensureWatch()

-- hostAllows over a legacy-shaped reported table, translated to the library
-- snapshot + answers the shipped check now takes (task 3.1).
local function hostAllows(filter, voter, tier, legacy)
	legacy = legacy or {}
	local snap = { class = legacy.classToken, level = legacy.level, professions = {} }
	if legacy.specName ~= nil or legacy.secondSpec ~= nil then
		snap.spec = { active = legacy.specName, second = legacy.secondSpec }
	end
	if type(legacy.professions) == "table" then
		local list = {}
		for name, rank in pairs(legacy.professions) do
			list[#list + 1] = { name = name, rank = rank }
		end
		snap.professions = list
	end
	local answers = {}
	if type(legacy.canUse) == "boolean" then
		answers.canuse = legacy.canUse
	end
	return elig.hostAllows(filter, voter, tier, snap, answers)
end

-- Seed the Warrior member's library facts (bare member name plus canonical
-- alias) and the canuse answer for item 777, as the publisher would report.
local function seedWarrior(specName)
	S.setFacts("Warrior", {
		class = "WARRIOR",
		level = 60,
		spec = { active = specName, second = false },
		professions = {},
	})
	S.facts["Warrior-Realm"] = S.facts["Warrior"]
	S.setFactAnswer("Warrior", "canuse", 777, true)
	S.factAnswers["Warrior-Realm"] = S.factAnswers["Warrior"]
end

local function callsFor(token)
	local count = 0
	for _, call in ipairs(S.notifyInspectCalls) do
		if call.token == token then
			count = count + 1
		end
	end
	return count
end

local function readyFor(token)
	ns.dispatch("INSPECT_READY", UnitGUID(token))
end

local function reset()
	inspect.reset()
	S.notifyInspectCalls = {}
	S.clearInspectCalls = 0
	S.inspectValid = false
	S.noInspect = nil
	S.guids = nil
	S.combat = false
	S.frameShown, S.spellsInspecting = false, false
	_G.InspectFrame, _G.PlayerSpellsFrame = nil, nil
	S.traitFixture.inspect = { trees = { "Arms", "Fury", "Protection" }, spent = { { 0, 51, 0 } } }
end

local function inspectOne(name, token)
	inspect.enqueue(name)
	S.advance(0)
	readyFor(token)
end

-- Fresh inspect (Fury) contradicts a reported active Arms spec.
reset()
inspectOne("Warrior-Realm", "party1")
local spec, fresh = inspect.freshActiveSpec("Warrior-Realm")
-- check: inspect_contradiction_rejects_spoofed_spec
check("inspect_contradiction_rejects_spoofed_spec: Fury cached fresh", fresh == true and spec == "Fury")
local ok, why, unv = hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms",
	secondSpec = false,
	canUse = true,
})
check(
	"inspect_contradiction_rejects_spoofed_spec: spoofed Arms rejected naming the contradiction",
	not ok and why == "reported spec contradicts inspect"
)
ok, why, unv = hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Fury",
	secondSpec = false,
	canUse = true,
})
check(
	"inspect_contradiction_rejects_spoofed_spec: honest Fury passes the Arms filter? no - definite spec fail",
	not ok and why ~= "reported spec contradicts inspect"
)
ok, why, unv = hostAllows(
	{ specs = { "Warrior:Fury" }, professions = {} },
	"Warrior-Realm",
	"N",
	{ classToken = "WARRIOR", level = 60, specName = "Fury", secondSpec = false, canUse = true }
)
check("inspect_contradiction_rejects_spoofed_spec: matching inspected spec accepted verified", ok and unv ~= true)

-- Tied inspect spec containing the reported spec is not a contradiction.
reset()
S.traitFixture.inspect = { trees = { "Arms", "Fury", "Protection" }, spent = { { 25, 25, 1 } } }
inspectOne("Warrior-Realm", "party1")
spec, fresh = inspect.freshActiveSpec("Warrior-Realm")
check("tied inspect: Arms/Fury cached", fresh == true and spec == "Arms/Fury")
ok = hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms",
	secondSpec = false,
	canUse = true,
})
check("tied inspect: reported Arms inside the tie is not a contradiction", ok == true)
ok, why = hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Protection",
	secondSpec = false,
	canUse = true,
})
check(
	"tied inspect: reported Protection outside the tie contradicts",
	not ok and why == "reported spec contradicts inspect"
)
-- Honest tied claims: every claimed token must be present in the inspected tokens.
ok, why, unv = hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms/Fury",
	secondSpec = false,
	canUse = true,
})
check("tied claim: reported Arms/Fury against inspected Arms/Fury is accepted verified", ok == true and unv ~= true)
ok, why, unv = hostAllows(
	{ specs = { "Warrior:Fury" }, professions = {} },
	"Warrior-Realm",
	"N",
	{ classToken = "WARRIOR", level = 60, specName = "Arms/Fury", secondSpec = false, canUse = true }
)
check(
	"tied claim: peer-reported Arms/Fury still matches the Fury filter key on host re-evaluation",
	ok == true and unv ~= true
)
ok, why, unv = hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Fury/Arms",
	secondSpec = false,
	canUse = true,
})
check("tied claim: reported Fury/Arms in reverse order is accepted verified", ok == true and unv ~= true)
ok, why = hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms/Protection",
	secondSpec = false,
	canUse = true,
})
check(
	"tied claim: reported Arms/Protection against inspected Arms/Fury contradicts",
	not ok and why == "reported spec contradicts inspect"
)

-- Inspected Feral Combat matches a reported Feral.
reset()
S.traitFixture.inspect = { trees = { "Feral Combat", "Balance", "Restoration" }, spent = { { 31, 0, 0 } } }
inspectOne("Warrior-Realm", "party1")
ok = hostAllows(
	{ specs = { "Warrior:Feral" }, professions = {} },
	"Warrior-Realm",
	"N",
	{ classToken = "WARRIOR", level = 60, specName = "Feral", secondSpec = false, canUse = true }
)
check("feral inspect: reported Feral matches inspected Feral Combat", ok == true)

-- Feral/Feral Combat normalisation inside a tie.
reset()
S.traitFixture.inspect = { trees = { "Feral Combat", "Balance", "Restoration" }, spent = { { 25, 25, 0 } } }
inspectOne("Warrior-Realm", "party1")
spec, fresh = inspect.freshActiveSpec("Warrior-Realm")
check("tied feral inspect: Feral Combat/Balance cached", fresh == true and spec == "Feral Combat/Balance")
ok, why, unv = hostAllows(
	{ specs = { "Warrior:Feral" }, professions = {} },
	"Warrior-Realm",
	"N",
	{ classToken = "WARRIOR", level = 60, specName = "Feral/Balance", secondSpec = false, canUse = true }
)
check("tied claim: reported Feral/Balance matches inspected Feral Combat/Balance verified", ok == true and unv ~= true)

-- A tied claim against a single-token inspect contradicts: Fury is not inspected.
reset()
S.traitFixture.inspect = { trees = { "Arms", "Fury", "Protection" }, spent = { { 31, 0, 0 } } }
inspectOne("Warrior-Realm", "party1")
spec, fresh = inspect.freshActiveSpec("Warrior-Realm")
check("single inspect: Arms cached alone", fresh == true and spec == "Arms")
ok, why = hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms/Fury",
	secondSpec = false,
	canUse = true,
})
check(
	"tied claim: reported Arms/Fury against inspected single Arms contradicts",
	not ok and why == "reported spec contradicts inspect"
)

-- maybeInspect skips enqueue when a fresh reading exists (drawhost multi-return fix).
reset()
inspectOne("Warrior-Realm", "party1")
seedWarrior("Fury")
ns.draw.current = {
	id = "9:inspect-fresh",
	phase = "open",
	host = true,
	filter = armsFilter,
	facts = {},
}
local enqueueCalls = 0
local origEnqueue = inspect.enqueue
inspect.enqueue = function(name)
	enqueueCalls = enqueueCalls + 1
	return origEnqueue(name)
end
ns.drawhost.onDeclare("Warrior-Realm", { ns.draw.current.id, "N" })
check("maybe_inspect_fresh_skip: enqueue is not called when a fresh reading exists", enqueueCalls == 0)
inspect.reset()
ns.drawhost.onDeclare("Warrior-Realm", { ns.draw.current.id, "N" })
check("maybe_inspect_fresh_skip: enqueue is called when no fresh reading exists (control)", enqueueCalls == 1)
inspect.enqueue = origEnqueue
ns.draw.current = nil

-- A mismatched library-reported spec (Arms against a fresh Fury reading)
-- invalidates the stale cache from the spec watch and re-enqueues.
reset()
inspectOne("Warrior-Realm", "party1")
local mismatchEnqueues = 0
local origEnqueueAgain = inspect.enqueue
inspect.enqueue = function(name)
	mismatchEnqueues = mismatchEnqueues + 1
	return origEnqueueAgain(name)
end
seedWarrior("Arms")
check("maybe_inspect_fresh_skip: mismatched spec against fresh inspect enqueues a re-inspect", mismatchEnqueues >= 1)
check(
	"maybe_inspect_fresh_skip: mismatched claim drops the stale cache entry",
	select(2, inspect.freshActiveSpec("Warrior-Realm")) ~= true
)
inspect.enqueue = origEnqueueAgain
ns.draw.current = nil

-- Inspected 0/0/0 (false): a claimed real spec contradicts; a claimed none agrees.
reset()
S.traitFixture.inspect = { trees = { "Arms", "Fury", "Protection" }, spent = { { 0, 0, 0 } } }
inspectOne("Warrior-Realm", "party1")
spec, fresh = inspect.freshActiveSpec("Warrior-Realm")
check("inspect false: 0/0/0 cached as known false", fresh == true and spec == false)
ok, why = hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms",
	secondSpec = false,
	canUse = true,
})
check("inspect false: claimed Arms contradicts inspected none", not ok and why == "reported spec contradicts inspect")
ok, why = hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = false,
	secondSpec = false,
	canUse = true,
})
check(
	"inspect false: claimed none passes spec keys on class alone, not the inspect check",
	ok == true and why ~= "reported spec contradicts inspect"
)

-- Missing/unavailable inspect falls back to the reported spec, flagged unverified.
reset()
S.noInspect = { party2 = true }
inspect.enqueue("Mage-Realm")
S.advance(0)
check(
	-- check: missing_inspect_falls_back_unverified
	"missing_inspect_falls_back_unverified: out-of-range member is never notified",
	callsFor("party2") == 0 and select(2, inspect.freshActiveSpec("Mage-Realm")) ~= true
)
ok, why, unv = hostAllows(
	{ specs = { "Mage:Fire" }, professions = {} },
	"Mage-Realm",
	"N",
	{ classToken = "MAGE", level = 60, specName = "Fire", secondSpec = false, canUse = true }
)
check("missing_inspect_falls_back_unverified: reported spec accepted unverified", ok == true and unv == true)
ok, why, unv = hostAllows(
	{ specs = { "Priest:Discipline" }, professions = {} },
	"Priest-Realm",
	"N",
	{ classToken = "PRIEST", level = 60, specName = "Discipline", secondSpec = false, canUse = true }
)
check("missing_inspect_falls_back_unverified: never-inspected member accepted unverified", ok == true and unv == true)

-- Reported nil spec is supplied from fresh inspect.
reset()
inspectOne("Warrior-Realm", "party1")
ok, why, unv = hostAllows(
	{ specs = { "Warrior:Fury" }, professions = {} },
	"Warrior-Realm",
	"N",
	{ classToken = "WARRIOR", level = 60, secondSpec = false, canUse = true }
)
check("inspect supplies a nil reported spec and verifies it", ok == true and unv ~= true)

-- Sealed GUID and combat fail closed without errors.
reset()
S.guids = { party1 = S.sealed() }
inspect.enqueue("Warrior-Realm")
S.advance(0)
-- check: sealed_guid_fails_closed
check(
	"sealed_guid_fails_closed: sealed GUID skips the notify with no error",
	callsFor("party1") == 0 and select(2, inspect.freshActiveSpec("Warrior-Realm")) ~= true
)
S.guids = nil
S.combat = true
inspect.enqueue("Warrior-Realm")
S.advance(0)
check("sealed_guid_fails_closed: combat blocks the queue", callsFor("party1") == 0)
S.combat = false
S.advance(0)
check("sealed_guid_fails_closed: notify starts out of combat", callsFor("party1") == 1)
S.combat = true
readyFor("party1")
check(
	"sealed_guid_fails_closed: INSPECT_READY in combat caches nothing",
	select(2, inspect.freshActiveSpec("Warrior-Realm")) ~= true
)
S.combat = false
inspect.enqueue("Warrior-Realm")
S.advance(inspect.PACE + 0.1)
readyFor("party1")
check(
	"sealed_guid_fails_closed: retry after combat caches Fury",
	select(2, inspect.freshActiveSpec("Warrior-Realm")) == true
)

-- External NotifyInspect (user/third-party addon) cancels pending and yields.
reset()
inspect.enqueue("Warrior-Realm")
S.advance(0)
check(
	"external inspect yield: own notify in flight",
	callsFor("party1") == 1 and inspect.pendingName() == "Warrior-Realm"
)
NotifyInspect("party2")
check("external inspect yield: pending cancelled by the external call", inspect.pendingName() == nil)
inspect.enqueue("Mage-Realm")
S.advance(0)
check("external inspect yield: queue pauses during the yield window", callsFor("party2") == 1)
S.advance(inspect.EXTERNAL_YIELD + 0.1)
check(
	"external inspect yield: interrupted member retried after the yield",
	callsFor("party1") == 2 and inspect.pendingName() == "Warrior-Realm"
)

-- User inspect frames pause the queue and block ClearInspectPlayer.
reset()
_G.InspectFrame = {
	IsShown = function()
		return S.frameShown == true
	end,
}
S.frameShown = true
inspect.enqueue("Warrior-Realm")
S.advance(0)
check("user InspectFrame yield: no notify while the frame is open", callsFor("party1") == 0)
S.frameShown = false
S.advance(0)
check("user InspectFrame yield: notify resumes once closed", callsFor("party1") == 1)
S.frameShown = true
local clearsBefore = S.clearInspectCalls
readyFor("party1")
check(
	"user InspectFrame yield: ready caches but never clears under the open frame",
	select(2, inspect.freshActiveSpec("Warrior-Realm")) == true and S.clearInspectCalls == clearsBefore
)
S.frameShown = false
_G.PlayerSpellsFrame = {
	IsInspecting = function()
		return S.spellsInspecting == true
	end,
}
S.spellsInspecting = true
inspect.enqueue("Mage-Realm")
S.advance(inspect.PACE + 0.1)
check("user InspectFrame yield: PlayerSpellsFrame inspecting also pauses", callsFor("party2") == 0)
S.spellsInspecting = false
S.advance(0)
check("user InspectFrame yield: resumes after PlayerSpellsFrame closes", callsFor("party2") == 1)
_G.InspectFrame, _G.PlayerSpellsFrame = nil, nil

-- Polite pacing, timeouts and the 3-attempt cap per member.
reset()
inspect.enqueue("Priest-Realm")
S.advance(0)
readyFor("party3")
inspect.enqueue("Mage-Realm")
S.advance(0)
-- check: polite_queue_pacing_yield_and_retry_cap
check("polite_queue_pacing_yield_and_retry_cap: next member waits a full PACE after a ready", callsFor("party2") == 0)
S.advance(inspect.PACE)
check("polite_queue_pacing_yield_and_retry_cap: next member notified once PACE elapsed", callsFor("party2") == 1)
reset()
inspect.enqueue("Priest-Realm")
inspect.enqueue("Mage-Realm")
S.advance(0)
check(
	"polite_queue_pacing_yield_and_retry_cap: first notify starts immediately",
	callsFor("party3") == 1 and inspect.pendingName() == "Priest-Realm"
)
S.advance(1.0)
check("polite_queue_pacing_yield_and_retry_cap: pending waits for ready/timeout", #S.notifyInspectCalls == 1)
for _ = 1, 8 do
	S.advance(inspect.TIMEOUT + 0.1)
end
check(
	"polite_queue_pacing_yield_and_retry_cap: three attempts each then stops",
	callsFor("party3") == inspect.MAX_ATTEMPTS
		and callsFor("party2") == inspect.MAX_ATTEMPTS
		and inspect.pendingName() == nil
)
local paced = true
for index = 2, #S.notifyInspectCalls do
	if S.notifyInspectCalls[index].at - S.notifyInspectCalls[index - 1].at < inspect.PACE then
		paced = false
	end
end
check("polite_queue_pacing_yield_and_retry_cap: notifies paced at least PACE apart", paced)
inspect.enqueue("Priest-Realm")
inspect.enqueue("Mage-Realm")
S.advance(inspect.PACE + inspect.TIMEOUT + 1)
check(
	"polite_queue_pacing_yield_and_retry_cap: exhausted members are not retried this cycle",
	callsFor("party3") == inspect.MAX_ATTEMPTS and callsFor("party2") == inspect.MAX_ATTEMPTS
)

-- CACHE_TTL expiry: stale inspect no longer contradicts, falls back unverified.
reset()
S.traitFixture.inspect = { trees = { "Arms", "Fury", "Protection" }, spent = { { 0, 51, 0 } } }
inspectOne("Warrior-Realm", "party1")
check("CACHE_TTL expiry: fresh right after inspect", select(2, inspect.freshActiveSpec("Warrior-Realm")) == true)
S.advance(inspect.CACHE_TTL + 1)
check("CACHE_TTL expiry: stale after the TTL", select(2, inspect.freshActiveSpec("Warrior-Realm")) ~= true)
ok, why, unv = hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms",
	secondSpec = false,
	canUse = true,
})
check(
	"missing_inspect_falls_back_unverified: stale inspect never rejects, falls back unverified",
	ok == true and unv == true
)

-- Spec-change invalidation, bounded one-shot re-inspect holds, and the
-- anti-spoof closure for declares that arrive during a pending re-inspect.
local function openHostDraw(id, filter)
	S.items[777] = { name = "Helm", equipLoc = "INVTYPE_HEAD", ilvl = 60, req = 55 }
	local opened = ns.draw.open({
		id = id,
		epoch = 9,
		link = "|cffffffff|Hitem:777::::::::60:::::|h[Helm]|h|r",
		itemId = 777,
		filter = filter,
		host = true,
	})
	opened.openedAt = ns.now()
	ns.draw.respondents = { ["Warrior-Realm"] = true }
	return opened
end
local function ackTexts()
	local out = {}
	for _, entry in ipairs(S.sent) do
		if entry.text:find("^HDM2|ACK|", 1) then
			out[#out + 1] = entry.text
		end
	end
	return out
end
local function isQueuedOrPending(name)
	return inspect.queueLength() >= 1 or inspect.pendingName() == name
end
-- check: spec_change_invalidates_and_reenqueues
-- specContradicts is the exact inverse of the tied-claim containment check.
check(
	"spec_change_invalidates_and_reenqueues",
	ns.eligibility.specContradicts("Arms", "Fury") == true
		and ns.eligibility.specContradicts("Fury", "Fury") == false
		and ns.eligibility.specContradicts("Arms/Fury", "Fury/Arms") == false
		and ns.eligibility.specContradicts(false, "Fury") == true
		and ns.eligibility.specContradicts("Arms", false) == true
		and ns.eligibility.specContradicts(nil, "Fury") == false
)
-- Library spec claims and PLAYER_SPECIALIZATION_CHANGED each invalidate + enqueue.
reset()
inspectOne("Warrior-Realm", "party1")
local cachedSpec, cachedFresh = inspect.freshActiveSpec("Warrior-Realm")
check("spec_change_invalidates_and_reenqueues", cachedFresh == true and cachedSpec == "Fury")
local drawA = openHostDraw("9:inv-a", armsFilter)
seedWarrior("Arms")
check("spec_change_invalidates_and_reenqueues", select(2, inspect.freshActiveSpec("Warrior-Realm")) ~= true)
check("spec_change_invalidates_and_reenqueues", isQueuedOrPending("Warrior-Realm"))
check("spec_change_invalidates_and_reenqueues", inspect.attemptsFor("Warrior-Realm") == 0)
S.advance(inspect.PACE + 0.1)
check("spec_change_invalidates_and_reenqueues", inspect.pendingName() == "Warrior-Realm")
readyFor("party1")
check("spec_change_invalidates_and_reenqueues", select(2, inspect.freshActiveSpec("Warrior-Realm")) == true)
S.advance(10.1) -- past the claim-invalidation cooldown
seedWarrior("Protection")
check("spec_change_invalidates_and_reenqueues", select(2, inspect.freshActiveSpec("Warrior-Realm")) ~= true)
check("spec_change_invalidates_and_reenqueues", isQueuedOrPending("Warrior-Realm"))
S.advance(inspect.PACE + 0.1)
readyFor("party1")
check("spec_change_invalidates_and_reenqueues", select(2, inspect.freshActiveSpec("Warrior-Realm")) == true)
local specEventRegistered = false
for _, eventName in ipairs(ns.OPTIONAL_EVENTS) do
	if eventName == "PLAYER_SPECIALIZATION_CHANGED" then
		specEventRegistered = true
	end
end
check("spec_change_invalidates_and_reenqueues", specEventRegistered)
S.advance(10.1) -- past the claim-invalidation cooldown
S.fire("PLAYER_SPECIALIZATION_CHANGED", "party1")
check("spec_change_invalidates_and_reenqueues", select(2, inspect.freshActiveSpec("Warrior-Realm")) ~= true)
check("spec_change_invalidates_and_reenqueues", isQueuedOrPending("Warrior-Realm"))
S.advance(inspect.PACE + 0.1)
readyFor("party1")
check("spec_change_invalidates_and_reenqueues", select(2, inspect.freshActiveSpec("Warrior-Realm")) == true)
S.fire("PLAYER_SPECIALIZATION_CHANGED", "player")
check("spec_change_invalidates_and_reenqueues", select(2, inspect.freshActiveSpec("Warrior-Realm")) == true)
S.fire("PLAYER_SPECIALIZATION_CHANGED", S.sealed())
check("spec_change_invalidates_and_reenqueues", select(2, inspect.freshActiveSpec("Warrior-Realm")) == true)
S.fire("PLAYER_SPECIALIZATION_CHANGED", "party9")
check("spec_change_invalidates_and_reenqueues", select(2, inspect.freshActiveSpec("Warrior-Realm")) == true)
ns.draw.clear()
-- Honest Dual Spec swap inside the TTL: held once, then accepted verified.
reset()
S.traitFixture.inspect = { trees = { "Arms", "Fury", "Protection" }, spent = { { 0, 0, 51 } } }
inspectOne("Warrior-Realm", "party1")
cachedSpec, cachedFresh = inspect.freshActiveSpec("Warrior-Realm")
-- check: honest_spec_swap_accepted_verified
check("honest_spec_swap_inside_ttl_accepted_verified", cachedFresh == true and cachedSpec == "Protection")
S.advance(60)
local furyFilter = { specs = { "Warrior:Fury" }, professions = {} }
local drawB = openHostDraw("9:honest-b", furyFilter)
S.sent = {}
seedWarrior("Fury")
local honestAccepted, honestWhy = ns.drawhost.accept("Warrior-Realm", "N", drawB.id)
check(
	"honest_spec_swap_inside_ttl_accepted_verified",
	honestAccepted == false and honestWhy ~= nil and drawB.tally["Warrior-Realm"] == nil
)
check("honest_spec_swap_inside_ttl_accepted_verified", #ackTexts() == 0)
S.traitFixture.inspect.spent = { { 0, 51, 0 } }
S.advance(0)
check("honest_spec_swap_inside_ttl_accepted_verified", inspect.pendingName() == "Warrior-Realm")
readyFor("party1")
local honestRow = drawB.tally["Warrior-Realm"]
check("honest_spec_swap_inside_ttl_accepted_verified", honestRow ~= nil and honestRow.tier == "N")
check("honest_spec_swap_inside_ttl_accepted_verified", honestRow ~= nil and honestRow.unverified ~= true)
local honestAcks = ackTexts()
local honestVotes = 0
for _, entry in ipairs(S.sent) do
	if entry.text:find("^HDM2|VOTE|", 1) then
		honestVotes = honestVotes + 1
	end
end
check(
	"honest_spec_swap_inside_ttl_accepted_verified: accepted verified, confirmed by public VOTE, no ACK",
	#honestAcks == 0 and honestVotes >= 1 and ns.voters.voteOf(drawB.roster, "Warrior-Realm") == "n"
)
check("honest_spec_swap_inside_ttl_accepted_verified", callsFor("party1") == 2)
ns.draw.clear()
-- Stale member facts: the held fact still says Protection (library propagation
-- lags the swap) and agrees with the cached Protection reading, so nothing
-- contradicts -- only the spec rule fails. The host must still hold once,
-- re-inspect at the front, and accept verified on the fresh Fury reading.
reset()
S.traitFixture.inspect = { trees = { "Arms", "Fury", "Protection" }, spent = { { 0, 0, 51 } } }
inspectOne("Warrior-Realm", "party1")
cachedSpec, cachedFresh = inspect.freshActiveSpec("Warrior-Realm")
-- check: honest_spec_swap_stale_facts_accepted_verified
check("honest_spec_swap_stale_facts_accepted_verified", cachedFresh == true and cachedSpec == "Protection")
S.advance(60)
local staleDraw = openHostDraw("9:stale-h", furyFilter)
S.sent = {}
seedWarrior("Protection")
S.traitFixture.inspect.spent = { { 0, 51, 0 } }
local staleAccepted, staleWhy = ns.drawhost.accept("Warrior-Realm", "N", staleDraw.id)
check(
	"honest_spec_swap_stale_facts_accepted_verified",
	staleAccepted == false and staleWhy == "waiting for re-inspect" and staleDraw.tally["Warrior-Realm"] == nil
)
check("honest_spec_swap_stale_facts_accepted_verified", #ackTexts() == 0)
S.advance(0)
check("honest_spec_swap_stale_facts_accepted_verified", inspect.pendingName() == "Warrior-Realm")
readyFor("party1")
local staleRow = staleDraw.tally["Warrior-Realm"]
check("honest_spec_swap_stale_facts_accepted_verified", staleRow ~= nil and staleRow.tier == "N")
check("honest_spec_swap_stale_facts_accepted_verified", staleRow ~= nil and staleRow.unverified ~= true)
local staleVotes = 0
for _, entry in ipairs(S.sent) do
	if entry.text:find("^HDM2|VOTE|", 1) then
		staleVotes = staleVotes + 1
	end
end
check(
	"honest_spec_swap_stale_facts_accepted_verified: accepted verified, confirmed by public VOTE, no ACK",
	#ackTexts() == 0 and staleVotes >= 1 and ns.voters.voteOf(staleDraw.roster, "Warrior-Realm") == "n"
)
check("honest_spec_swap_stale_facts_accepted_verified", callsFor("party1") == 2)
ns.drawhost.accept("Warrior-Realm", "N", staleDraw.id)
S.advance(inspect.PACE + 0.1)
check("honest_spec_swap_stale_facts_accepted_verified", callsFor("party1") == 2)
ns.draw.clear()
-- Stale facts with an unreachable re-inspect: the hold lapses on the held facts,
-- which are ineligible, so the declaration is rejected (never accepted unverified
-- on a spec the held facts do not support).
reset()
S.traitFixture.inspect = { trees = { "Arms", "Fury", "Protection" }, spent = { { 0, 0, 51 } } }
inspectOne("Warrior-Realm", "party1")
S.advance(60)
local staleUnreachDraw = openHostDraw("9:stale-unreach", furyFilter)
S.noInspect = { party1 = true }
S.sent = {}
seedWarrior("Protection")
S.traitFixture.inspect.spent = { { 0, 51, 0 } }
local staleUnreachAccepted, staleUnreachWhy = ns.drawhost.accept("Warrior-Realm", "N", staleUnreachDraw.id)
-- check: stale_facts_unreachable_reinspect_falls_back_to_held_facts
check(
	"stale_facts_unreachable_reinspect_falls_back_to_held_facts",
	staleUnreachAccepted == false
		and staleUnreachWhy == "waiting for re-inspect"
		and staleUnreachDraw.tally["Warrior-Realm"] == nil
)
check("stale_facts_unreachable_reinspect_falls_back_to_held_facts", #ackTexts() == 0)
S.advance(inspect.PACE + 0.1)
local staleUnreachAcks = ackTexts()
check(
	"stale_facts_unreachable_reinspect_falls_back_to_held_facts",
	staleUnreachDraw.tally["Warrior-Realm"] == nil
		and #staleUnreachAcks >= 1
		and staleUnreachAcks[#staleUnreachAcks]:find("Needs Warrior:Fury", 1, true) ~= nil
)
check("stale_facts_unreachable_reinspect_falls_back_to_held_facts", callsFor("party1") == 1)
S.noInspect = nil
ns.draw.clear()
-- No cached inspect reading and stale facts: the spec requirement does not
-- trigger (no contradicting cached reading, no queued re-inspect), so the
-- declaration is rejected at once with no hold and no front re-inspect.
reset()
local noCacheDraw = openHostDraw("9:nocache-n", furyFilter)
S.sent = {}
seedWarrior("Protection")
S.traitFixture.inspect.spent = { { 0, 51, 0 } }
local noCacheAccepted, noCacheWhy = ns.drawhost.accept("Warrior-Realm", "N", noCacheDraw.id)
-- check: spec_failure_without_cached_inspect_rejected_without_hold
check(
	"spec_failure_without_cached_inspect_rejected_without_hold",
	noCacheAccepted == false and noCacheWhy == "Needs Warrior:Fury" and noCacheDraw.tally["Warrior-Realm"] == nil
)
local noCacheAcks = ackTexts()
check(
	"spec_failure_without_cached_inspect_rejected_without_hold",
	#noCacheAcks >= 1 and noCacheAcks[#noCacheAcks]:find("Needs Warrior:Fury", 1, true) ~= nil
)
check(
	"spec_failure_without_cached_inspect_rejected_without_hold",
	inspect.queueLength() == 0 and inspect.pendingName() == nil and callsFor("party1") == 0
)
ns.draw.clear()
-- Spoofed spec: held for one re-inspect, then rejected with no loop.
reset()
inspectOne("Warrior-Realm", "party1")
local drawC = openHostDraw("9:spoof-c", armsFilter)
S.sent = {}
seedWarrior("Arms")
local spoofAccepted = ns.drawhost.accept("Warrior-Realm", "N", drawC.id)
-- check: spoofed_spec_rejected_after_single_reinspect
check(
	"spoofed_spec_rejected_after_single_reinspect",
	spoofAccepted == false and drawC.tally["Warrior-Realm"] == nil and #ackTexts() == 0
)
S.advance(inspect.PACE + 0.1)
check("spoofed_spec_rejected_after_single_reinspect", inspect.pendingName() == "Warrior-Realm")
readyFor("party1")
local spoofAcks = ackTexts()
check("spoofed_spec_rejected_after_single_reinspect", drawC.tally["Warrior-Realm"] == nil)
check(
	"spoofed_spec_rejected_after_single_reinspect",
	#spoofAcks >= 1 and spoofAcks[#spoofAcks]:find("reported spec contradicts inspect", 1, true) ~= nil
)
check("spoofed_spec_rejected_after_single_reinspect", callsFor("party1") == 2)
seedWarrior("Arms")
local spoofAgain = ns.drawhost.accept("Warrior-Realm", "N", drawC.id)
S.advance(inspect.PACE + 0.1)
check(
	"spoofed_spec_rejected_after_single_reinspect",
	spoofAgain == false
		and drawC.tally["Warrior-Realm"] == nil
		and callsFor("party1") == 2
		and inspect.queueLength() == 0
		and inspect.pendingName() == nil
)
ns.draw.clear()
-- A repeat DECLARE during the hold refreshes the declaration but never the deadline.
reset()
inspectOne("Warrior-Realm", "party1")
local repeatT0 = S.clock
local drawD = openHostDraw("9:repeat-d", armsFilter)
S.sent = {}
seedWarrior("Arms")
local repeatFirst = ns.drawhost.accept("Warrior-Realm", "N", drawD.id)
-- check: repeat_declare_during_reinspect_hold_stays_held
check("repeat_declare_during_reinspect_hold_stays_held", repeatFirst == false and drawD.tally["Warrior-Realm"] == nil)
S.advance(3.5)
check("repeat_declare_during_reinspect_hold_stays_held", inspect.pendingName() == "Warrior-Realm")
local acksBeforeRepeat = #ackTexts()
seedWarrior("Arms")
local repeatSecond = ns.drawhost.accept("Warrior-Realm", "N", drawD.id)
check(
	"repeat_declare_during_reinspect_hold_stays_held",
	repeatSecond == false and drawD.tally["Warrior-Realm"] == nil and #ackTexts() == acksBeforeRepeat
)
S.advance(0.6)
ns.drawhost.flushHeld()
local repeatRow = drawD.tally["Warrior-Realm"]
check(
	"repeat_declare_during_reinspect_hold_stays_held",
	repeatRow ~= nil and repeatRow.tier == "N" and repeatRow.unverified == true
)
check("repeat_declare_during_reinspect_hold_stays_held", S.clock < repeatT0 + 7.5)
ns.draw.clear()
-- A forged library spec claim that drops the cached contradiction cannot bypass the hold.
reset()
inspectOne("Warrior-Realm", "party1")
local drawE = openHostDraw("9:forged-e", armsFilter)
S.sent = {}
seedWarrior("Arms")
-- check: forged_fact_claim_still_rejected_after_reinspect
check("forged_fact_claim_still_rejected_after_reinspect", select(2, inspect.freshActiveSpec("Warrior-Realm")) ~= true)
check("forged_fact_claim_still_rejected_after_reinspect", isQueuedOrPending("Warrior-Realm"))
seedWarrior("Arms")
local forgedAccepted = ns.drawhost.accept("Warrior-Realm", "N", drawE.id)
check(
	"forged_fact_claim_still_rejected_after_reinspect",
	forgedAccepted == false and drawE.tally["Warrior-Realm"] == nil and #ackTexts() == 0
)
S.advance(inspect.PACE + 0.1)
check("forged_fact_claim_still_rejected_after_reinspect", inspect.pendingName() == "Warrior-Realm")
readyFor("party1")
local forgedAcks = ackTexts()
check(
	"forged_fact_claim_still_rejected_after_reinspect",
	drawE.tally["Warrior-Realm"] == nil
		and #forgedAcks >= 1
		and forgedAcks[#forgedAcks]:find("reported spec contradicts inspect", 1, true) ~= nil
)
check("forged_fact_claim_still_rejected_after_reinspect", callsFor("party1") == 2)
ns.draw.clear()
-- Unreachable re-inspect: prompt unverified fallback, never a false rejection.
reset()
S.traitFixture.inspect = { trees = { "Arms", "Fury", "Protection" }, spent = { { 0, 0, 51 } } }
inspectOne("Warrior-Realm", "party1")
local drawF = openHostDraw("9:unreach-f", furyFilter)
S.noInspect = { party1 = true }
S.sent = {}
local holdStart = S.clock
seedWarrior("Fury")
local unreachableAccepted = ns.drawhost.accept("Warrior-Realm", "N", drawF.id)
-- check: unreachable_reinspect_falls_back_unverified
check(
	"unreachable_reinspect_falls_back_unverified",
	unreachableAccepted == false and drawF.tally["Warrior-Realm"] == nil
)
S.advance(inspect.PACE + 0.1)
S.advance(0.6)
ns.drawhost.flushHeld()
local unreachableRow = drawF.tally["Warrior-Realm"]
check("unreachable_reinspect_falls_back_unverified", unreachableRow ~= nil and unreachableRow.unverified == true)
check("unreachable_reinspect_falls_back_unverified", S.clock - holdStart < ns.drawhost.REINSPECT_HOLD)
check("unreachable_reinspect_falls_back_unverified", callsFor("party1") == 1)
S.noInspect = nil
ns.draw.clear()
-- Claim-driven invalidation cooldown: burst spec claims inside the window cost
-- exactly one re-inspect; the reactive DECLARE path is exempt.
reset()
inspectOne("Warrior-Realm", "party1")
-- check: claim_invalidation_cooldown
check("claim_invalidation_cooldown: constant is ten seconds", inspect.INVALIDATE_COOLDOWN == 10)
seedWarrior("Arms")
check(
	"claim_invalidation_cooldown: first contradicting claim invalidates",
	select(2, inspect.freshActiveSpec("Warrior-Realm")) ~= true
)
S.advance(inspect.PACE + 0.1)
readyFor("party1")
check(
	"claim_invalidation_cooldown: one extra notify for the first claim",
	callsFor("party1") == 2 and select(2, inspect.freshActiveSpec("Warrior-Realm")) == true
)
for _ = 1, 3 do
	seedWarrior("Arms")
end
check(
	"claim_invalidation_cooldown: burst inside window does not invalidate again",
	select(2, inspect.freshActiveSpec("Warrior-Realm")) == true and inspect.queueLength() == 0
)
S.advance(inspect.PACE + 0.1)
check(
	"claim_invalidation_cooldown: burst costs no extra NotifyInspect",
	callsFor("party1") == 2 and inspect.pendingName() == nil
)
local drawG = openHostDraw("9:cooldown-g", armsFilter)
S.sent = {}
seedWarrior("Arms")
local reactiveAccepted = ns.drawhost.accept("Warrior-Realm", "N", drawG.id)
check(
	"claim_invalidation_cooldown: reactive declare still held inside window",
	reactiveAccepted == false and drawG.tally["Warrior-Realm"] == nil
)
S.advance(inspect.PACE + 0.1)
check(
	"claim_invalidation_cooldown: reactive re-inspect notifies inside window",
	inspect.pendingName() == "Warrior-Realm" and callsFor("party1") == 3
)
readyFor("party1")
local reactiveAcks = ackTexts()
check(
	"claim_invalidation_cooldown: reactive path rejects on fresh contradiction inside window",
	drawG.tally["Warrior-Realm"] == nil
		and #reactiveAcks >= 1
		and reactiveAcks[#reactiveAcks]:find("reported spec contradicts inspect", 1, true) ~= nil
)
ns.draw.clear()
S.advance(inspect.INVALIDATE_COOLDOWN + 0.1)
seedWarrior("Arms")
check(
	"claim_invalidation_cooldown: contradiction after window invalidates again",
	select(2, inspect.freshActiveSpec("Warrior-Realm")) ~= true
)
S.advance(inspect.PACE + 0.1)
check(
	"claim_invalidation_cooldown: post-window re-inspect notifies",
	inspect.pendingName() == "Warrior-Realm" and callsFor("party1") == 4
)
readyFor("party1")
check(
	"claim_invalidation_cooldown: fresh reading restored after window re-inspect",
	select(2, inspect.freshActiveSpec("Warrior-Realm")) == true
)

-- Trait-config reader consumption (moved from test_eligibility_facts.lua in
-- task 3.1): the library publishes a member's own specs, but the HOST inspect
-- reader (config -1 and per-config) is Hoardmark's own; keep its cases here.
do
	local readTraitSpec = inspect.readTraitSpec
	S.traitFixture.spent = { { 31, 20, 0 }, { 0, 5, 46 } }
	S.traitFixture.currencyOverride = nil
	S.traitFixture.initialized = true
	check("trait reader: both configs resolve", readTraitSpec(101) == "Arms" and readTraitSpec(102) == "Protection")
	S.traitFixture.spent = { { 0, 0, 0 }, { 0, 0, 0 } }
	check("trait reader: 0/0/0 is known false", readTraitSpec(101) == false)
	S.traitFixture.spent = { { 25, 25, 1 }, { 0, 0, 0 } }
	check("trait reader: exact top tie joins both trees", readTraitSpec(101) == "Arms/Fury")
	S.traitFixture.spent = { { 31, 20, 0 }, { 0, 5, 46 } }
	S.traitFixture.currencyOverride = {
		{ traitNodeGroupID = 1101, currencyInfos = { { spent = 31 } } },
		{ traitNodeGroupID = 1102, currencyInfos = { { spent = 20 } } },
	}
	check("trait reader: sparse currency (omitted 0-point tree) resolves Arms", readTraitSpec(101) == "Arms")
	S.traitFixture.currencyOverride = { { traitNodeGroupID = 1101, currencyInfos = { { spent = S.sealed() } } } }
	check("trait reader: sealed spent fails closed to nil", readTraitSpec(101) == nil)
	S.traitFixture.currencyOverride = nil
	S.traitFixture.inspect = { trees = { "Balance", "Feral Combat", "Restoration" }, spent = { { 31, 20, 0 } } }
	S.inspectValid = true
	check("trait reader: inspect config -1 resolves Balance", readTraitSpec(-1) == "Balance")
	S.traitFixture.inspect.spent = { { 0, 0, 0 } }
	check("trait reader: inspected 0/0/0 is known false", readTraitSpec(-1) == false)
	S.inspectValid = false
	S.traitFixture.inspect = nil
	S.traitFixture.initialized = false
	check("trait reader: uninitialized traits read nil", readTraitSpec(101) == nil)
	S.traitFixture.initialized = true
end

S.realPrint("test_inspect ok")
