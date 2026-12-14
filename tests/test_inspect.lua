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
check("inspect_contradiction_rejects_spoofed_spec: Fury cached fresh", fresh == true and spec == "Fury")
local ok, why, unv = elig.hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms",
	secondSpec = false,
})
check(
	"inspect_contradiction_rejects_spoofed_spec: spoofed Arms rejected naming the contradiction",
	not ok and why == "reported spec contradicts inspect"
)
ok, why, unv = elig.hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Fury",
	secondSpec = false,
})
check(
	"inspect_contradiction_rejects_spoofed_spec: honest Fury passes the Arms filter? no - definite spec fail",
	not ok and why ~= "reported spec contradicts inspect"
)
ok, why, unv = elig.hostAllows(
	{ specs = { "Warrior:Fury" }, professions = {} },
	"Warrior-Realm",
	"N",
	{ classToken = "WARRIOR", level = 60, specName = "Fury", secondSpec = false }
)
check("inspect_contradiction_rejects_spoofed_spec: matching inspected spec accepted verified", ok and unv ~= true)

-- Tied inspect spec containing the reported spec is not a contradiction.
reset()
S.traitFixture.inspect = { trees = { "Arms", "Fury", "Protection" }, spent = { { 25, 25, 1 } } }
inspectOne("Warrior-Realm", "party1")
spec, fresh = inspect.freshActiveSpec("Warrior-Realm")
check("tied inspect: Arms/Fury cached", fresh == true and spec == "Arms/Fury")
ok = elig.hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms",
	secondSpec = false,
})
check("tied inspect: reported Arms inside the tie is not a contradiction", ok == true)
ok, why = elig.hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Protection",
	secondSpec = false,
})
check(
	"tied inspect: reported Protection outside the tie contradicts",
	not ok and why == "reported spec contradicts inspect"
)
-- Honest tied claims: every claimed token must be present in the inspected tokens.
ok, why, unv = elig.hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms/Fury",
	secondSpec = false,
})
check("tied claim: reported Arms/Fury against inspected Arms/Fury is accepted verified", ok == true and unv ~= true)
ok, why, unv = elig.hostAllows(
	{ specs = { "Warrior:Fury" }, professions = {} },
	"Warrior-Realm",
	"N",
	{ classToken = "WARRIOR", level = 60, specName = "Arms/Fury", secondSpec = false }
)
check(
	"tied claim: peer-reported Arms/Fury still matches the Fury filter key on host re-evaluation",
	ok == true and unv ~= true
)
ok, why, unv = elig.hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Fury/Arms",
	secondSpec = false,
})
check("tied claim: reported Fury/Arms in reverse order is accepted verified", ok == true and unv ~= true)
ok, why = elig.hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms/Protection",
	secondSpec = false,
})
check(
	"tied claim: reported Arms/Protection against inspected Arms/Fury contradicts",
	not ok and why == "reported spec contradicts inspect"
)

-- Inspected Feral Combat matches a reported Feral.
reset()
S.traitFixture.inspect = { trees = { "Feral Combat", "Balance", "Restoration" }, spent = { { 31, 0, 0 } } }
inspectOne("Warrior-Realm", "party1")
ok = elig.hostAllows(
	{ specs = { "Warrior:Feral" }, professions = {} },
	"Warrior-Realm",
	"N",
	{ classToken = "WARRIOR", level = 60, specName = "Feral", secondSpec = false }
)
check("feral inspect: reported Feral matches inspected Feral Combat", ok == true)

-- Feral/Feral Combat normalisation inside a tie.
reset()
S.traitFixture.inspect = { trees = { "Feral Combat", "Balance", "Restoration" }, spent = { { 25, 25, 0 } } }
inspectOne("Warrior-Realm", "party1")
spec, fresh = inspect.freshActiveSpec("Warrior-Realm")
check("tied feral inspect: Feral Combat/Balance cached", fresh == true and spec == "Feral Combat/Balance")
ok, why, unv = elig.hostAllows(
	{ specs = { "Warrior:Feral" }, professions = {} },
	"Warrior-Realm",
	"N",
	{ classToken = "WARRIOR", level = 60, specName = "Feral/Balance", secondSpec = false }
)
check("tied claim: reported Feral/Balance matches inspected Feral Combat/Balance verified", ok == true and unv ~= true)

-- A tied claim against a single-token inspect contradicts: Fury is not inspected.
reset()
S.traitFixture.inspect = { trees = { "Arms", "Fury", "Protection" }, spent = { { 31, 0, 0 } } }
inspectOne("Warrior-Realm", "party1")
spec, fresh = inspect.freshActiveSpec("Warrior-Realm")
check("single inspect: Arms cached alone", fresh == true and spec == "Arms")
ok, why = elig.hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms/Fury",
	secondSpec = false,
})
check(
	"tied claim: reported Arms/Fury against inspected single Arms contradicts",
	not ok and why == "reported spec contradicts inspect"
)

-- maybeInspect skips enqueue when a fresh reading exists (drawhost multi-return fix).
reset()
inspectOne("Warrior-Realm", "party1")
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
local freshFacts = { ns.draw.current.id }
for _, field in
	ipairs(assert(ns.factsWire.encode({
		classToken = "WARRIOR",
		level = 60,
		specName = "Arms/Fury",
		secondSpec = false,
		professions = {},
	})))
do
	freshFacts[#freshFacts + 1] = field
end
ns.drawhost.onFacts("Warrior-Realm", freshFacts)
check("maybe_inspect_fresh_skip: enqueue is not called when a fresh reading exists", enqueueCalls == 0)
inspect.reset()
ns.drawhost.onFacts("Warrior-Realm", freshFacts)
check("maybe_inspect_fresh_skip: enqueue is called when no fresh reading exists (control)", enqueueCalls == 1)
inspect.enqueue = origEnqueue
ns.draw.current = nil

-- Inspected 0/0/0 (false): a claimed real spec contradicts; a claimed none agrees.
reset()
S.traitFixture.inspect = { trees = { "Arms", "Fury", "Protection" }, spent = { { 0, 0, 0 } } }
inspectOne("Warrior-Realm", "party1")
spec, fresh = inspect.freshActiveSpec("Warrior-Realm")
check("inspect false: 0/0/0 cached as known false", fresh == true and spec == false)
ok, why = elig.hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms",
	secondSpec = false,
})
check("inspect false: claimed Arms contradicts inspected none", not ok and why == "reported spec contradicts inspect")
ok, why = elig.hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = false,
	secondSpec = false,
})
check(
	"inspect false: claimed none fails the spec rule, not the inspect check",
	not ok and why ~= "reported spec contradicts inspect"
)

-- Missing/unavailable inspect falls back to the reported spec, flagged unverified.
reset()
S.noInspect = { party2 = true }
inspect.enqueue("Mage-Realm")
S.advance(0)
check(
	"missing_inspect_falls_back_unverified: out-of-range member is never notified",
	callsFor("party2") == 0 and select(2, inspect.freshActiveSpec("Mage-Realm")) ~= true
)
ok, why, unv = elig.hostAllows(
	{ specs = { "Mage:Fire" }, professions = {} },
	"Mage-Realm",
	"N",
	{ classToken = "MAGE", level = 60, specName = "Fire", secondSpec = false }
)
check("missing_inspect_falls_back_unverified: reported spec accepted unverified", ok == true and unv == true)
ok, why, unv = elig.hostAllows(
	{ specs = { "Priest:Discipline" }, professions = {} },
	"Priest-Realm",
	"N",
	{ classToken = "PRIEST", level = 60, specName = "Discipline", secondSpec = false }
)
check("missing_inspect_falls_back_unverified: never-inspected member accepted unverified", ok == true and unv == true)

-- Reported nil spec is supplied from fresh inspect.
reset()
inspectOne("Warrior-Realm", "party1")
ok, why, unv = elig.hostAllows(
	{ specs = { "Warrior:Fury" }, professions = {} },
	"Warrior-Realm",
	"N",
	{ classToken = "WARRIOR", level = 60, secondSpec = false }
)
check("inspect supplies a nil reported spec and verifies it", ok == true and unv ~= true)

-- Sealed GUID and combat fail closed without errors.
reset()
S.guids = { party1 = S.sealed() }
inspect.enqueue("Warrior-Realm")
S.advance(0)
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
ok, why, unv = elig.hostAllows(armsFilter, "Warrior-Realm", "N", {
	classToken = "WARRIOR",
	level = 60,
	specName = "Arms",
	secondSpec = false,
})
check(
	"missing_inspect_falls_back_unverified: stale inspect never rejects, falls back unverified",
	ok == true and unv == true
)

S.realPrint("test_inspect ok")
