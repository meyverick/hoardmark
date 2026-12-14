-- test_profile.lua -- session-ephemeral spec/profession presence: solo self
-- recording, group broadcast and host-only pulls, FACTS/inspect backfill,
-- disband clearing, debounced coalesced pushes, dirty-only combat-end
-- catch-up, sealed-read fail-closed behaviour, and malformed wire drops.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local profile = ns.profile
local ilvl = ns.ilvl
check("profile module loaded", profile ~= nil and ilvl ~= nil)

local PLAYER = "Me-Realm"

local function textsOfKind(kind)
	local texts = {}
	local pattern = "^HDM1|" .. kind .. "|"
	for _, entry in ipairs(S.sent) do
		if entry.text:find(pattern, 1) then
			texts[#texts + 1] = entry.text
		end
	end
	return texts
end

local function countKind(kind)
	return #textsOfKind(kind)
end

local function setSelf(activeSpent, secondSpent, opts)
	opts = opts or {}
	S.setTraits({
		trees = { "Arms", "Fury", "Protection" },
		spent = { activeSpent, secondSpent or { 0, 5, 46 } },
		activeGroup = 1,
		numGroups = opts.numGroups or 2,
		initialized = opts.initialized ~= false,
		configIDs = { 101, 102 },
		inspect = { trees = { "Arms", "Fury", "Protection" }, spent = opts.inspectSpent or { { 0, 51, 0 } } },
	})
end

local function setProfs(map)
	S.professions, S.professionRanks = {}, {}
	for name, rank in pairs(map or {}) do
		S.professions[#S.professions + 1] = name
		S.professionRanks[name] = rank
	end
end

local function resetWorld()
	if ns.profile and ns.profile.reset then
		ns.profile.reset()
	end
	if ns.ilvl and ns.ilvl.reset then
		ns.ilvl.reset()
	end
	if ns.inspect and ns.inspect.reset then
		ns.inspect.reset()
	end
	if ns.tx and ns.tx.reset then
		ns.tx.reset()
	end
	if ns.draw then
		ns.draw.clear()
		ns.draw.respondents = {}
	end
	S.sent = {}
	S.combat = false
	S.noInspect = nil
	S.inspectValid = false
	S.inspectOnNotify = function()
		S.inspectValid = true
	end
	S.avgIlvl = 400
	setProfs({ Mining = 200, Skinning = 150 })
end

local function sameProfs(left, right)
	if type(left) ~= "table" or type(right) ~= "table" then
		return left == right
	end
	for name, rank in pairs(left) do
		if right[name] ~= rank then
			return false
		end
	end
	for name in pairs(right) do
		if left[name] == nil then
			return false
		end
	end
	return true
end

-- Solo: own specs/professions record locally with zero wire traffic.
resetWorld()
S.setGroup({})
S.lootMethod = { 2, 0, nil }
setSelf({ 31, 20, 0 })
check("solo_records_own_profile_silently: recordOwn succeeds solo", profile.recordOwn() == true)
local own = profile.entries[PLAYER]
check(
	"solo_records_own_profile_silently: active and second spec recorded",
	own ~= nil and own.specName == "Arms" and own.secondSpec == "Protection"
)
check(
	"solo_records_own_profile_silently: professions with ranks recorded",
	own ~= nil and sameProfs(own.professions, { Mining = 200, Skinning = 150 })
)
check("solo_records_own_profile_silently: source is self", own ~= nil and own.source == "self")
check("solo_records_own_profile_silently: nothing transmitted solo", countKind("PROFILE") == 0 and #S.sent == 0)
S.fire("PLAYER_ENTERING_WORLD")
check(
	"solo_records_own_profile_silently: world entry keeps silent self entry",
	countKind("PROFILE") == 0 and profile.entries[PLAYER] ~= nil and profile.entries[PLAYER].specName == "Arms"
)

-- Group: broadcast reaches the group in one message; pulls are host-only.
resetWorld()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 1, nil } -- Alice-Realm hosts; Me is a plain member
setSelf({ 31, 20, 0 })
check(
	"group_profile_broadcast_and_host_only_pull: sendProfile broadcasts once",
	profile.sendProfile(true) == true and countKind("PROFILE") == 1
)
local sentProfile = textsOfKind("PROFILE")[1] or ""
check(
	"group_profile_broadcast_and_host_only_pull: payload carries spec, second spec, professions",
	sentProfile == "HDM1|PROFILE|Arms|Protection|Mining:200,Skinning:150"
)
check("group_profile_broadcast_and_host_only_pull: payload within 255 bytes", #sentProfile <= 255)
check(
	"group_profile_broadcast_and_host_only_pull: oversize PROFILE encode refused",
	ns.encode("PROFILE", { string.rep("A", 300), "?", "?" }) == nil
)
-- A peer PROFILE lands through the router, including known-none second spec.
ns.route(assert(ns.encode("PROFILE", { "Fury", "-", "Mining:275" })), "Bob-Realm")
local bob = profile.entries["Bob-Realm"]
check(
	"group_profile_broadcast_and_host_only_pull: peer profile recorded",
	bob ~= nil and bob.specName == "Fury" and bob.secondSpec == false and bob.source == "profile"
)
check(
	"group_profile_broadcast_and_host_only_pull: peer professions recorded",
	bob ~= nil and sameProfs(bob.professions, { Mining = 275 })
)
-- Malformed payloads drop with zero errors and leave entries untouched.
local sealedOk = pcall(function()
	profile.onProfile("Bob-Realm", {})
	profile.onProfile("Bob-Realm", { "Arms" })
	profile.onProfile("Bob-Realm", { "Bad Spec!!", "?", "?" })
	profile.onProfile("Bob-Realm", { "Arms", "?", "Mining:99999" })
	profile.onProfile("Bob-Realm", { "Arms", "?", "A:1,B:2,C:3" })
	profile.onProfile("Bob-Realm", { 123, true, {} })
	profile.onProfile(nil, { "Arms", "?", "?" })
end)
check("group_profile_broadcast_and_host_only_pull: malformed PROFILE drops without error", sealedOk == true)
bob = profile.entries["Bob-Realm"]
check(
	"group_profile_broadcast_and_host_only_pull: malformed PROFILE leaves entry untouched",
	bob ~= nil and bob.specName == "Fury" and bob.secondSpec == false and sameProfs(bob.professions, { Mining = 275 })
)
-- Host-only pull: a non-host REQPROFILE is ignored, the host's is answered once per nonce.
local beforePull = countKind("PROFILE")
ns.route(assert(ns.encode("REQPROFILE", { "prof-nonce-1" })), "Bob-Realm")
check("group_profile_broadcast_and_host_only_pull: non-host REQPROFILE ignored", countKind("PROFILE") == beforePull)
ns.route(assert(ns.encode("REQPROFILE", { "prof-nonce-1" })), "Alice-Realm")
check("group_profile_broadcast_and_host_only_pull: host REQPROFILE answered", countKind("PROFILE") == beforePull + 1)
ns.route(assert(ns.encode("REQPROFILE", { "prof-nonce-1" })), "Alice-Realm")
check(
	"group_profile_broadcast_and_host_only_pull: duplicate REQPROFILE nonce answered once",
	countKind("PROFILE") == beforePull + 1
)
check(
	"group_profile_broadcast_and_host_only_pull: non-host requestSync refused",
	profile.requestSync() == false and countKind("REQPROFILE") == 0
)
S.lootMethod = { 2, 0, nil }
check(
	"group_profile_broadcast_and_host_only_pull: host requestSync sends REQPROFILE",
	profile.requestSync() == true and countKind("REQPROFILE") == 1
)

-- Backfill: draw FACTS and host inspect populate session profiles.
resetWorld()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 0, nil }
S.classes = { player = "WARRIOR", party1 = "MAGE", party2 = "WARRIOR" }
setSelf({ 31, 20, 0 })
profile.recordFromFacts("Bob-Realm", { specName = "Fury", secondSpec = false, professions = { Mining = 10 } })
bob = profile.entries["Bob-Realm"]
check(
	"draw_facts_and_inspect_backfill_profile: facts recorded",
	bob ~= nil and bob.specName == "Fury" and bob.secondSpec == false and bob.source == "facts"
)
profile.recordFromFacts("Bob-Realm", {})
bob = profile.entries["Bob-Realm"]
check(
	"draw_facts_and_inspect_backfill_profile: unknown facts never downgrade known fields",
	bob.specName == "Fury" and bob.secondSpec == false and sameProfs(bob.professions, { Mining = 10 })
)
profile.recordFromFacts("Bob-Realm", { specName = false })
check(
	"draw_facts_and_inspect_backfill_profile: known-none facts overwrite as known false",
	profile.entries["Bob-Realm"].specName == false
)
-- Host inspect backfills an addon-less member's active spec.
S.inspectOnNotify = function()
	S.inspectValid = true
end
ns.inspect.enqueue("Alice-Realm")
S.advance(0)
ns.dispatch("INSPECT_READY", UnitGUID("party1"))
local alice = profile.entries["Alice-Realm"]
check(
	"draw_facts_and_inspect_backfill_profile: inspected active spec recorded",
	alice ~= nil and alice.specName == "Fury" and alice.source == "inspect"
)
check(
	"draw_facts_and_inspect_backfill_profile: inspect leaves other fields unknown",
	alice.secondSpec == nil and alice.professions == nil
)
-- The real drawhost FACTS path backfills too.
S.items[777] = { name = "Helm", equipLoc = "INVTYPE_HEAD", ilvl = 60, req = 55 }
local backfillDraw = ns.draw.open({
	id = "9:prof1",
	epoch = 9,
	link = "|cffffffff|Hitem:777::::::::60:::::|h[Helm]|h|r",
	itemId = 777,
	filter = { specs = {}, professions = {} },
	host = true,
})
backfillDraw.openedAt = ns.now()
ns.draw.respondents["Bob-Realm"] = true
local factsFields = { backfillDraw.id }
for _, field in
	ipairs(assert(ns.factsWire.encode({
		classToken = "WARRIOR",
		level = 60,
		specName = "Arms",
		secondSpec = false,
		professions = { Skinning = 100 },
	})))
do
	factsFields[#factsFields + 1] = field
end
ns.drawhost.onFacts("Bob-Realm", factsFields)
bob = profile.entries["Bob-Realm"]
check(
	"draw_facts_and_inspect_backfill_profile: drawhost FACTS backfills session profile",
	bob.specName == "Arms" and bob.source == "facts" and sameProfs(bob.professions, { Skinning = 100 })
)
ns.draw.clear()

-- Disband: peer profiles clear, live self remains, nothing sent solo.
resetWorld()
S.setGroup({ "Alice", "Bob" })
setSelf({ 31, 20, 0 })
ns.route(assert(ns.encode("PROFILE", { "Fury", "-", "Mining:275" })), "Bob-Realm")
ns.route(assert(ns.encode("PROFILE", { "Fire", "?", "?" })), "Alice-Realm")
local beforeDisband = countKind("PROFILE")
S.setGroup({})
S.fire("GROUP_ROSTER_UPDATE")
check(
	"disband_clears_peer_profiles: peer entries discarded",
	profile.entries["Bob-Realm"] == nil and profile.entries["Alice-Realm"] == nil
)
check(
	"disband_clears_peer_profiles: only live self remains",
	profile.entries[PLAYER] ~= nil and profile.entries[PLAYER].specName == "Arms"
)
check("disband_clears_peer_profiles: send signature reset", profile.lastSentSig == nil)
check("disband_clears_peer_profiles: solo disband sends nothing", countKind("PROFILE") == beforeDisband)

-- Debounce: a talent burst coalesces into one broadcast once settled.
resetWorld()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 1, nil }
setSelf({ 31, 20, 0 })
setProfs({ Mining = 200 })
profile.sendProfile(true)
check("debounced_coalesced_spec_change_push: baseline broadcast", countKind("PROFILE") == 1)
S.traitFixture.spent[1] = { 0, 51, 0 }
S.fire("PLAYER_TALENT_UPDATE")
S.fire("PLAYER_TALENT_UPDATE")
S.fire("PLAYER_TALENT_UPDATE")
check(
	"debounced_coalesced_spec_change_push: burst sends nothing immediately",
	countKind("PROFILE") == 1 and profile.entries[PLAYER].specName == "Fury"
)
S.advance(0.4)
check("debounced_coalesced_spec_change_push: still settling inside the window", countKind("PROFILE") == 1)
S.advance(0.4)
local debounced = textsOfKind("PROFILE")
check(
	"debounced_coalesced_spec_change_push: one coalesced broadcast after settle",
	#debounced == 2 and debounced[2]:find("|Fury|", 1, true) ~= nil
)
S.fire("PLAYER_TALENT_UPDATE")
S.advance(0.8)
check("debounced_coalesced_spec_change_push: unchanged signature sends nothing further", countKind("PROFILE") == 2)

-- Combat end, clean: zero ilvl/profile traffic.
resetWorld()
S.setGroup({ "Alice", "Bob" })
setSelf({ 31, 20, 0 })
setProfs({})
profile.sendProfile(true)
ilvl.sendIlvl(true)
check("combat_end_silent_when_clean: baseline sent", countKind("PROFILE") == 1 and countKind("ILVL") == 1)
S.sent = {}
S.combat = true
S.combat = false
S.fire("PLAYER_REGEN_ENABLED")
check(
	"combat_end_silent_when_clean: unchanged combat end sends nothing",
	countKind("PROFILE") == 0 and countKind("ILVL") == 0
)

-- Combat end, dirty: changes deferred in combat catch up exactly once.
resetWorld()
S.setGroup({ "Alice", "Bob" })
setSelf({ 31, 20, 0 })
setProfs({ Mining = 200 })
S.avgIlvl = 400
profile.sendProfile(true)
ilvl.sendIlvl(true)
S.sent = {}
S.combat = true
S.traitFixture.spent[1] = { 0, 51, 0 }
S.avgIlvl = 401.5
S.fire("PLAYER_TALENT_UPDATE")
S.fire("PLAYER_AVG_ITEM_LEVEL_UPDATE")
S.advance(1.0)
check(
	"combat_end_pushes_dirty_or_incomplete: combat defers both broadcasts",
	countKind("PROFILE") == 0 and countKind("ILVL") == 0
)
S.combat = false
S.fire("PLAYER_REGEN_ENABLED")
local caughtUp = textsOfKind("PROFILE")
local ilvlCaughtUp = textsOfKind("ILVL")
check(
	"combat_end_pushes_dirty_or_incomplete: dirty profile catches up once",
	#caughtUp == 1 and caughtUp[1]:find("|Fury|", 1, true) ~= nil
)
check(
	"combat_end_pushes_dirty_or_incomplete: dirty ilvl catches up once",
	#ilvlCaughtUp == 1 and ilvlCaughtUp[1] == "HDM1|ILVL|401.50|0.1.0"
)
S.fire("PLAYER_REGEN_ENABLED")
check(
	"combat_end_pushes_dirty_or_incomplete: second combat end is silent",
	countKind("PROFILE") == 1 and countKind("ILVL") == 1
)
-- Incomplete reads catch up on combat end once they resolve.
resetWorld()
S.setGroup({ "Alice", "Bob" })
setSelf({ 31, 20, 0 }, nil, { initialized = false })
setProfs({ Mining = 200 })
S.avgIlvl = 0
check("combat_end_pushes_dirty_or_incomplete: uninitialized profile is unknown", profile.hasUnknown() == true)
check("combat_end_pushes_dirty_or_incomplete: warmup ilvl is dirty", ilvl.recordOwn() == false and ilvl.dirty == true)
S.traitFixture.initialized = true
S.avgIlvl = 402
S.sent = {}
S.fire("PLAYER_REGEN_ENABLED")
check(
	"combat_end_pushes_dirty_or_incomplete: resolved profile catches up once",
	countKind("PROFILE") == 1 and (textsOfKind("PROFILE")[1] or ""):find("|Arms|", 1, true) ~= nil
)
check(
	"combat_end_pushes_dirty_or_incomplete: resolved ilvl catches up once",
	countKind("ILVL") == 1 and textsOfKind("ILVL")[1] == "HDM1|ILVL|402.00|0.1.0"
)

-- Sealed reads fail closed: no errors, known fields never downgrade.
resetWorld()
S.setGroup({ "Alice", "Bob" })
setSelf({ 31, 20, 0 })
setProfs({ Mining = 200 })
profile.recordOwn()
local originalGetConfig = _G.C_Traits.GetConfigInfo
local originalGetProfessions = _G.GetProfessions
local originalInCombat = _G.InCombatLockdown
_G.C_Traits.GetConfigInfo = function()
	return S.sealed()
end
_G.GetProfessions = function()
	return S.sealed()
end
_G.InCombatLockdown = function()
	return S.sealed()
end
local sealedCallOk = pcall(function()
	profile.recordOwn()
	profile.sendProfile(true)
	S.fire("PLAYER_REGEN_ENABLED")
end)
_G.C_Traits.GetConfigInfo = originalGetConfig
_G.GetProfessions = originalGetProfessions
_G.InCombatLockdown = originalInCombat
check("sealed_reads_fail_closed: sealed reads raise no error", sealedCallOk == true)
own = profile.entries[PLAYER]
check(
	"sealed_reads_fail_closed: known spec survives sealed reads",
	own ~= nil and own.specName == "Arms" and own.secondSpec == "Protection"
)
check(
	"sealed_reads_fail_closed: known professions survive sealed reads",
	own ~= nil and sameProfs(own.professions, { Mining = 200 })
)
profile.recordOwn()
check(
	"sealed_reads_fail_closed: reads resolve again after combat",
	profile.entries[PLAYER].specName == "Arms" and profile.hasUnknown() == false
)

-- Source labelling: inspect-only entries stay "inspect"; reporting entries
-- keep their reporting source even when inspect overrides the active spec.
resetWorld()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 0, nil }
S.classes = { player = "WARRIOR", party1 = "MAGE", party2 = "WARRIOR" }
setSelf({ 31, 20, 0 })
S.inspectOnNotify = function()
	S.inspectValid = true
end
ns.inspect.enqueue("Alice-Realm")
S.advance(0)
ns.dispatch("INSPECT_READY", UnitGUID("party1"))
local aliceSrc = profile.entries["Alice-Realm"]
check(
	"inspect_source_label: inspect-only entry source is inspect",
	aliceSrc ~= nil and aliceSrc.source == "inspect" and aliceSrc.specName == "Fury"
)
profile.recordFromInspect("Alice-Realm", "Arms")
check(
	"inspect_source_label: inspect-only entry stays inspect on re-read",
	profile.entries["Alice-Realm"].source == "inspect" and profile.entries["Alice-Realm"].specName == "Arms"
)
ns.route(assert(ns.encode("PROFILE", { "Fury", "?", "?" })), "Alice-Realm")
check(
	"inspect_source_label: spec-only report keeps inspect source",
	profile.entries["Alice-Realm"].source == "inspect" and profile.entries["Alice-Realm"].specName == "Fury"
)
ns.route(assert(ns.encode("PROFILE", { "Fury", "Arms", "Mining:120" })), "Alice-Realm")
aliceSrc = profile.entries["Alice-Realm"]
check(
	"inspect_source_label: first real report upgrades source to profile",
	aliceSrc.source == "profile" and aliceSrc.secondSpec == "Arms" and sameProfs(aliceSrc.professions, { Mining = 120 })
)
ns.route(assert(ns.encode("PROFILE", { "Arms", "Protection", "Skinning:90" })), "Bob-Realm")
profile.recordFromInspect("Bob-Realm", "Fury")
local bobSrc = profile.entries["Bob-Realm"]
check(
	"inspect_source_label: reporting entry keeps profile source after inspect",
	bobSrc.source == "profile"
		and bobSrc.specName == "Fury"
		and bobSrc.secondSpec == "Protection"
		and sameProfs(bobSrc.professions, { Skinning = 90 })
)

-- Standings Sync pulls both presence kinds through the real toolbar handler.
resetWorld()
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 0, nil }
setSelf({ 31, 20, 0 })
setProfs({})
local refreshCount = 0
local originalRefresh = ns.standingsView.refresh
ns.standingsView.refresh = function()
	refreshCount = refreshCount + 1
end
local originalClasses = S.classes
S.classes = { player = "WARRIOR", party1 = "MAGE", party2 = "WARRIOR" }
local page = { tableWrap = CreateFrame("Frame") }
ns.standingsToolbar.build(page, page.tableWrap, { key = "tickets", dir = "desc" })
check(
	"sync_pulls_both: toolbar builds clickable Sync and Verify",
	page.syncBtn ~= nil and page.syncBtn.scripts.OnClick ~= nil and page.verifyBtn.scripts.OnClick ~= nil
)
S.sent = {}
page.syncBtn.scripts.OnClick(page.syncBtn)
check(
	"sync_pulls_both: Sync sends REQILVL and REQPROFILE",
	countKind("REQILVL") == 1 and countKind("REQPROFILE") == 1 and refreshCount >= 1
)
S.sent = {}
page.verifyBtn.scripts.OnClick(page.verifyBtn)
check("sync_pulls_both: Verify sends only REQVER", countKind("REQVER") == 1 and countKind("REQPROFILE") == 0)
ns.standingsView.refresh = originalRefresh
S.classes = originalClasses

S.realPrint("test_profile ok\n")
