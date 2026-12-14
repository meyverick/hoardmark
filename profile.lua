-- profile.lua -- session-ephemeral spec and profession presence.
-- Every group member broadcasts its active spec, Dual Spec second spec, and
-- primary professions with ranks in one MEMBER-origin PROFILE message; the
-- host pulls with REQPROFILE on login, takeover, and Standings Sync. Entries
-- are tri-state exactly like draw facts: a spec is a string ("/"-joined tied
-- trees) or false (known none) or nil (unknown/pending); professions is a
-- name-to-rank map, {} (known none), or nil (unknown). Merging never
-- downgrades a known field to nil, and nothing here persists anywhere. The
-- entry source stays "inspect" only while no reporting source has contributed
-- a second spec or professions: an inspect reading overrides a differing
-- active spec but never relabels a reporting entry, and a later real report
-- upgrades an inspect-only entry to its reporting source.

local ns = _G.Hoardmark

local profile = {
	DEBOUNCE = 0.75,
	WINDOW = 5, -- parity with the ilvl Sync/Verify completion window
}
ns.profile = profile

profile.entries = {} -- [canonical Name-Realm] = { specName, secondSpec, professions, at, source }
profile.lastSentSig = nil -- signature of the last PROFILE we broadcast
profile.dirty = false -- local profile unsent, deferred, or incomplete
profile.seenReq = {} -- recent REQPROFILE nonces, duplicate suppression
profile.syncUntil = nil -- last host pull deadline, mirrors ilvl.syncUntil

local debounceWait = nil

local function inCombat()
	local call = _G.InCombatLockdown
	if type(call) ~= "function" then
		return false
	end
	local ok, value = pcall(call)
	return ok and ns.readable(value) == true
end

local function professionsEqual(left, right)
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

local function copyProfs(professions)
	if type(professions) ~= "table" then
		return nil
	end
	local copy = {}
	for name, rank in pairs(professions) do
		if type(name) == "string" and name ~= "" then
			copy[name] = rank
		end
	end
	return copy
end

-- Merge one reported field set into an entry. Nil fields (unknown) never
-- downgrade a known value; false and {} are known answers and do overwrite.
local function mergeEntry(name, specName, secondSpec, professions, source)
	name = ns.canonical and ns.canonical(name) or nil
	if type(name) ~= "string" or name == "" then
		return false
	end
	if type(specName) == "string" and ns.readable then
		specName = ns.readable(specName)
	end
	if type(secondSpec) == "string" and ns.readable then
		secondSpec = ns.readable(secondSpec)
	end
	local entry = profile.entries[name]
	local isNew = entry == nil
	if isNew then
		entry = {}
		profile.entries[name] = entry
	end
	local changed = isNew
	if specName ~= nil and entry.specName ~= specName then
		entry.specName = specName
		changed = true
	end
	if secondSpec ~= nil and entry.secondSpec ~= secondSpec then
		entry.secondSpec = secondSpec
		changed = true
	end
	local profs = copyProfs(professions)
	if profs ~= nil and not professionsEqual(entry.professions, profs) then
		entry.professions = profs
		changed = true
	end
	if changed then
		entry.at = ns.now()
		local suppliesSecondOrProfs = secondSpec ~= nil or profs ~= nil
		if source == "inspect" then
			if isNew or entry.source == "inspect" then
				entry.source = "inspect"
			end
		elseif not (entry.source == "inspect" and not suppliesSecondOrProfs) then
			entry.source = source
		end
		if ns.dispatch then
			ns.dispatch("PROFILE_CHANGED", name)
		end
	end
	return changed
end

local function ownEntry()
	local me = ns.playerName and ns.playerName() or nil
	if type(me) ~= "string" or me == "" then
		return nil
	end
	return profile.entries[ns.canonical(me) or me]
end

-- True when any field is still unknown. The second spec only counts on the
-- C_Traits path: legacy spec reads leave it nil by design, a known answer.
function profile.hasUnknown(entry)
	if entry == nil then
		entry = ownEntry()
	end
	if type(entry) ~= "table" then
		return true
	end
	if entry.specName == nil then
		return true
	end
	if entry.secondSpec == nil and type(_G.C_Traits) == "table" then
		return true
	end
	return entry.professions == nil
end

local function signatureOf(entry)
	entry = entry or {}
	local wire = ns.factsWire
	if not wire then
		return nil
	end
	return wire.encodeSpec(entry.specName)
		.. "|"
		.. wire.encodeSpec(entry.secondSpec)
		.. "|"
		.. wire.encodeProfs(entry.professions)
end

-- Record our own live specs and professions locally, solo included. Reads go
-- through eligibility_facts, which fails closed on sealed values.
function profile.recordOwn()
	local facts = ns.eligibilityFacts
	if not facts or type(facts.read) ~= "function" then
		return false
	end
	local me = ns.playerName and ns.playerName() or nil
	if type(me) ~= "string" or me == "" then
		return false
	end
	local raw = facts.read()
	if type(raw) ~= "table" then
		return false
	end
	mergeEntry(me, raw.specName, raw.secondSpec, raw.professions, "self")
	return ownEntry() ~= nil
end

-- Broadcast our own profile when grouped. Skips unchanged signatures unless
-- forced; in combat the broadcast defers (dirty) until PLAYER_REGEN_ENABLED.
function profile.sendProfile(force)
	profile.recordOwn()
	if not ns.channel() then
		return false
	end
	if inCombat() then
		profile.dirty = true
		return false
	end
	local entry = ownEntry()
	local wire = ns.factsWire
	if not entry or not wire or not ns.tx or not ns.encode then
		profile.dirty = true
		return false
	end
	local sig = signatureOf(entry)
	if not force and sig == profile.lastSentSig then
		profile.dirty = profile.hasUnknown(entry)
		return false
	end
	local text = ns.encode("PROFILE", {
		wire.encodeSpec(entry.specName),
		wire.encodeSpec(entry.secondSpec),
		wire.encodeProfs(entry.professions),
	})
	if not text then
		profile.dirty = true
		return false
	end
	ns.tx.coalesce(ns.tx.LANE_CONTROL, "PROFILE", text)
	profile.lastSentSig = sig
	profile.dirty = profile.hasUnknown(entry)
	return true
end

local function rememberNonce(nonce)
	if type(nonce) ~= "string" or nonce == "" then
		return true
	end
	for _, seen in ipairs(profile.seenReq) do
		if seen == nonce then
			return false
		end
	end
	profile.seenReq[#profile.seenReq + 1] = nonce
	while #profile.seenReq > 8 do
		table.remove(profile.seenReq, 1)
	end
	return true
end

-- Host-only pull, fired alongside the ilvl pull on login and takeover.
function profile.requestSync()
	if not ns.canHost or not ns.canHost() then
		return false
	end
	if not ns.channel() or not ns.encode or not ns.tx then
		return false
	end
	local text = ns.encode("REQPROFILE", { ns.newNonce() })
	if not text then
		return false
	end
	ns.tx.enqueue(ns.tx.LANE_CONTROL, text)
	profile.syncUntil = ns.now() + profile.WINDOW
	return true
end

function profile.reset()
	profile.entries, profile.lastSentSig, profile.dirty = {}, nil, false
	profile.seenReq, profile.syncUntil, debounceWait = {}, nil, nil
	if ns.dispatch then
		ns.dispatch("PROFILE_CHANGED")
	end
end

-- Opportunistic backfill from a draw fact set (FACTS/DECLARE replies).
function profile.recordFromFacts(name, set)
	if type(set) ~= "table" then
		return false
	end
	return mergeEntry(name, set.specName, set.secondSpec, set.professions, "facts")
end

-- Opportunistic backfill from a host inspect reading: sets the active spec
-- when absent or differing, leaving second spec and professions untouched.
function profile.recordFromInspect(name, spec)
	if spec == nil then
		return false
	end
	local canonical = ns.canonical and ns.canonical(name) or nil
	if type(canonical) ~= "string" then
		return false
	end
	local entry = profile.entries[canonical]
	if entry and entry.specName == spec then
		return false
	end
	return mergeEntry(canonical, spec, nil, nil, "inspect")
end

-- A reported active spec that contradicts a fresh host inspect reading makes
-- that reading stale: drop it and queue exactly one fresh inspect.
local function invalidateIfContradicts(name, claimed)
	local insp = ns.inspect
	if not insp or type(insp.freshActiveSpec) ~= "function" then
		return
	end
	if type(insp.claimInvalidate) ~= "function" or type(insp.enqueue) ~= "function" then
		return
	end
	if claimed == nil then
		return
	end
	local inspected, fresh = insp.freshActiveSpec(name)
	if fresh ~= true then
		return
	end
	local elig = ns.eligibility
	if not elig or type(elig.specContradicts) ~= "function" then
		return
	end
	if elig.specContradicts(claimed, inspected) and insp.claimInvalidate(name) then
		insp.enqueue(name)
	end
end

-- MEMBER-origin profile report. Malformed or oversized fields drop silently
-- with zero errors; identity comes from the authenticated sender only.
function profile.onProfile(sender, fields)
	if type(fields) ~= "table" then
		return
	end
	local name = ns.canonical and ns.canonical(sender) or nil
	if type(name) ~= "string" or name == "" then
		return
	end
	local me = ns.playerName and ns.playerName() or nil
	if me and ns.sameCharacter and ns.sameCharacter(name, me) then
		return
	end
	if ns.isGroupMember and not ns.isGroupMember(name) then
		return
	end
	local wire = ns.factsWire
	if not wire then
		return
	end
	if type(fields[1]) ~= "string" or type(fields[2]) ~= "string" or type(fields[3]) ~= "string" then
		return
	end
	local specName, specOk = wire.decodeSpec(fields[1])
	local secondSpec, secondOk = wire.decodeSpec(fields[2])
	local professions, profsOk = wire.decodeProfs(fields[3])
	if not specOk or not secondOk or not profsOk then
		return
	end
	mergeEntry(name, specName, secondSpec, professions, "profile")
	if ns.canHost and ns.canHost() then
		invalidateIfContradicts(name, specName)
	end
end

function profile.onReqProfile(_, fields)
	if type(fields) == "table" and rememberNonce(fields[1]) then
		profile.sendProfile(true)
	end
end

ns.msgHandlers.PROFILE = profile.onProfile
ns.msgHandlers.REQPROFILE = profile.onReqProfile

-- Stepped from the draw ticker: a burst of talent/skill events coalesces into
-- one broadcast once DEBOUNCE seconds pass without another event.
function profile.tick(elapsed)
	if debounceWait == nil then
		return false
	end
	debounceWait = debounceWait + (type(elapsed) == "number" and elapsed or 0)
	if debounceWait < profile.DEBOUNCE then
		return false
	end
	debounceWait = nil
	return profile.sendProfile(false)
end

local function onFactsEvent()
	profile.recordOwn()
	if not ns.channel() then
		return
	end
	if inCombat() then
		profile.dirty = true
		debounceWait = nil
		return
	end
	debounceWait = 0
end

ns.on("ACTIVE_TALENT_GROUP_CHANGED", onFactsEvent)
ns.on("PLAYER_TALENT_UPDATE", onFactsEvent)
ns.on("TRAIT_CONFIG_UPDATED", onFactsEvent)
ns.on("TRAIT_TREE_CURRENCY_INFO_UPDATED", onFactsEvent)
ns.on("SKILL_LINES_CHANGED", onFactsEvent)

local function onPresence()
	if not ns.channel() then
		profile.reset()
		profile.recordOwn()
		return
	end
	profile.sendProfile(false)
end

ns.on("GROUP_ROSTER_UPDATE", onPresence)
ns.on("PLAYER_ENTERING_WORLD", onPresence)

ns.on("PLAYER_LOGIN", function()
	profile.recordOwn()
	if ns.canHost and ns.canHost() then
		profile.requestSync()
	end
end)

ns.on("PARTY_LOOT_METHOD_CHANGED", function()
	if ns.canHost and ns.canHost() then
		profile.requestSync()
	end
end)

-- Combat end: re-read locally and push only when dirty, incomplete, or the
-- signature moved since the last broadcast. Clean clients send nothing.
ns.on("PLAYER_REGEN_ENABLED", function()
	profile.recordOwn()
	if not ns.channel() then
		return
	end
	local entry = ownEntry()
	if profile.dirty or profile.hasUnknown(entry) or signatureOf(entry) ~= profile.lastSentSig then
		profile.sendProfile(false)
	end
end)
