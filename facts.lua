-- facts.lua -- the one read layer over LibCharacterFacts (design D1/D2).
-- `snapshot(player)` returns the library Get shape for one player: the local
-- player is read fresh from the library every call; peers come from the single
-- WatchGroup mirror (or the library cache while grouped), never from Hoardmark
-- wire traffic. A missing fact is a nil field and an unanswered item question
-- is nil -- unanswered is never false. `answersFor(player, draw)` returns the
-- stored item answers for a draw plus the item's required level.
-- `askOne(player, kind, itemId, callback)` sends one library Ask (never twice
-- in flight for the same player/kind/item); the start gate (gate.lua) owns
-- when questions are asked and stores/clears answers through the primitives
-- below (`storeAnswer`/`clearAnswer`/`dropPlayerAnswers`).
-- Every client holds exactly one WatchGroup on its group lane while grouped;
-- it is cancelled when the group ends and peer mirror entries are discarded.

local ns = _G.Hoardmark

local facts = {}
ns.facts = facts

local library = nil
local watchHandle, watchLane = nil, nil
local mirror = {} -- [canonical] = { class, level, spec, professions, ilvl }
local answers = {} -- [canonical][kind_itemId] = true|false
local inFlight = {} -- "player|kind|itemId" -> true
local ownSeen = nil -- last own snapshot signatures (see refreshOwnFacts below)

local function lib()
	if type(library) == "table" then
		return library
	end
	local candidate = _G.LibCharacterFacts
	if type(candidate) == "table" then
		library = candidate
	end
	return library
end

local function ownName()
	return ns.playerName and ns.playerName() or nil
end

local function isOwn(player)
	local me = ownName()
	return me ~= nil and type(player) == "string" and ns.sameCharacter(player, me) == true
end

local function keyOf(player)
	if type(player) ~= "string" or player == "" then
		return nil
	end
	return (ns.canonical and ns.canonical(player)) or player
end

-- The group lane from the same evidence ns.channel uses: instance, raid, party.
local function groupLane()
	local channel = ns.channel and ns.channel() or nil
	if channel == "INSTANCE_CHAT" then
		return "instance"
	end
	if channel == "RAID" then
		return "raid"
	end
	if channel == "PARTY" then
		return "party"
	end
	return nil
end
facts.groupLane = groupLane

local function copyProfessions(list)
	if type(list) ~= "table" then
		return nil
	end
	local out = {}
	for index, entry in ipairs(list) do
		if type(entry) == "table" and type(entry.name) == "string" then
			out[index] = { name = entry.name, rank = tonumber(entry.rank) or 0 }
		end
	end
	return out
end

-- Professions snapshot array -> name-to-rank map (standings/drawseal shape).
function facts.professionsMap(list)
	if type(list) ~= "table" then
		return nil
	end
	local map = {}
	for _, entry in ipairs(list) do
		if type(entry) == "table" and type(entry.name) == "string" then
			map[entry.name] = tonumber(entry.rank) or 0
		elseif type(entry) == "string" then
			map[entry] = 0
		end
	end
	return map
end

-- The library already guarantees the range: LibCharacterFacts' CharFacts.ilvl
-- validator (read.lua validate.ilvl) accepts only a non-NaN number with
-- 0 < value < 100000, and both Get snapshots and watch deliveries pass it, so
-- Hoardmark only needs the type check before holding a delivered value.
local function validIlvl(value)
	return type(value) == "number"
end

local function snapshotFromEntry(entry)
	local snap = { age = {} }
	if type(entry) ~= "table" then
		return snap
	end
	snap.class, snap.level = entry.class, entry.level
	if type(entry.spec) == "table" then
		-- Explicit branches: a known-none `false` active must survive as false.
		local spec = {}
		if entry.spec.active ~= nil then
			spec.active = entry.spec.active
		end
		if entry.spec.second ~= nil then
			spec.second = entry.spec.second
		end
		snap.spec = spec
	end
	if entry.professions ~= nil then
		snap.professions = copyProfessions(entry.professions)
	end
	if validIlvl(entry.ilvl) then
		snap.ilvl = entry.ilvl
	end
	return snap
end

local function emptySnapshot()
	return { age = {} }
end

-- A spec report that contradicts a fresh host inspect reading makes that
-- reading stale: claim-driven invalidation (cooldown in inspect.lua), then a
-- fresh queued inspect. Peers only; the local player's own report never does.
local function invalidateInspect(key, active)
	local insp = ns.inspect
	if not insp or active == nil then
		return
	end
	if type(insp.freshActiveSpec) ~= "function" or type(insp.claimInvalidate) ~= "function" then
		return
	end
	if type(insp.enqueue) ~= "function" then
		return
	end
	local elig = ns.eligibility
	if not elig or type(elig.specContradicts) ~= "function" then
		return
	end
	local inspected, fresh = insp.freshActiveSpec(key)
	if fresh == true and elig.specContradicts(active, inspected) then
		if insp.claimInvalidate(key) then
			insp.enqueue(key)
		end
	end
end

local function onWatchEvent(event, player, field, value, _info)
	local key = keyOf(player)
	if not key or isOwn(player) then
		return
	end
	local entry = mirror[key]
	local changed = false
	if event == "value" then
		if field == "id" and type(value) == "table" then
			entry = entry or {}
			entry.class, entry.level = value.class, value.level
			changed = true
		elseif field == "spec" and type(value) == "table" then
			entry = entry or {}
			local spec = {}
			if value.active ~= nil then
				spec.active = value.active
			end
			if value.second ~= nil then
				spec.second = value.second
			end
			entry.spec = spec
			changed = true
		elseif field == "prof" then
			local profs = copyProfessions(value)
			if profs ~= nil then
				entry = entry or {}
				entry.professions = profs
				changed = true
			end
		elseif field == "ilvl" then
			-- Out-of-range reports are dropped, leaving any held value unchanged.
			if validIlvl(value) then
				entry = entry or {}
				entry.ilvl = value
				changed = true
			end
		end
		-- gear is deliberately ignored: nothing in Hoardmark reads it.
	elseif event == "gone" then
		-- An invalid item-level report leaves the held level unchanged; only a
		-- departure clears it (hoardmark-ilvl: out-of-range values are dropped).
		if field == "ilvl" and not (type(_info) == "table" and _info.reason == "left") then
			return
		end
		if entry then
			if field == "id" then
				entry.class, entry.level = nil, nil
			elseif field == "spec" then
				entry.spec = nil
			elseif field == "prof" then
				entry.professions = nil
			elseif field == "ilvl" then
				entry.ilvl = nil
			else
				return
			end
			changed = true
		end
	end
	if not entry or not changed then
		return
	end
	if
		entry.class == nil
		and entry.level == nil
		and entry.spec == nil
		and entry.professions == nil
		and entry.ilvl == nil
	then
		mirror[key] = nil
	else
		mirror[key] = entry
	end
	if field == "spec" and event == "value" and type(value) == "table" then
		invalidateInspect(key, value.active)
	end
	if ns.dispatch then
		ns.dispatch("FACTS_CHANGED", key, field)
		if field == "ilvl" then
			ns.dispatch("ILVL_CHANGED", key)
		elseif field == "spec" or field == "prof" then
			ns.dispatch("PROFILE_CHANGED", key)
		end
	end
end

local function cancelWatch()
	if watchHandle and type(watchHandle.Cancel) == "function" then
		watchHandle:Cancel()
	end
	watchHandle, watchLane = nil, nil
end

local function pruneMirror()
	for key in pairs(mirror) do
		if not isOwn(key) and not (ns.isGroupMember and ns.isGroupMember(key)) then
			mirror[key] = nil
		end
	end
end

-- Hold exactly one WatchGroup while grouped (re-registering on a lane change),
-- none while solo. Returns the live handle or nil.
function facts.ensureWatch()
	local lane = groupLane()
	if lane == watchLane and (lane == nil or watchHandle ~= nil) then
		return watchHandle
	end
	cancelWatch()
	if lane == nil then
		mirror = {}
		return nil
	end
	local handle = nil
	local candidate = lib()
	if candidate and type(candidate.WatchGroup) == "function" then
		local ok, result = pcall(candidate.WatchGroup, candidate, lane, onWatchEvent)
		if ok then
			handle = result
		end
	end
	watchHandle, watchLane = handle, lane
	pruneMirror()
	return watchHandle
end

-- Cancel the group watch and discard every peer entry (group end, Refresh).
function facts.releaseWatch()
	cancelWatch()
	mirror = {}
end

-- Re-register the group watch (Standings Sync interim: asking again).
function facts.refreshWatch()
	facts.releaseWatch()
	return facts.ensureWatch()
end

function facts.watchActive()
	return watchHandle ~= nil
end

-- The library snapshot for one player, or an empty snapshot when nothing is
-- held. Own player: a fresh local library read. Peer: the watch mirror while
-- grouped (library cache as fallback), empty once outside the group.
function facts.snapshot(player)
	local key = keyOf(player)
	if not key then
		return emptySnapshot()
	end
	if isOwn(player) then
		local candidate = lib()
		if candidate and type(candidate.Get) == "function" then
			local ok, snap = pcall(candidate.Get, candidate, key)
			if ok and type(snap) == "table" then
				if validIlvl(snap.ilvl) then
					return snap
				end
				local clean = {}
				for field, value in pairs(snap) do
					clean[field] = value
				end
				clean.ilvl = nil
				return clean
			end
		end
		return emptySnapshot()
	end
	facts.ensureWatch()
	if not (ns.isGroupMember and ns.isGroupMember(key)) then
		return emptySnapshot()
	end
	-- Cache first, then overlay whatever the watch mirror holds: a mirror entry
	-- holding only some fields must not hide facts the cache already has.
	local merged = {}
	local candidate = lib()
	if candidate and type(candidate.Get) == "function" then
		local ok, snap = pcall(candidate.Get, candidate, key)
		if ok and type(snap) == "table" then
			merged.class = snap.class
			merged.level = snap.level
			merged.spec = snap.spec
			merged.professions = snap.professions
			merged.ilvl = snap.ilvl
		end
	end
	local entry = mirror[key]
	if entry then
		if entry.class ~= nil then
			merged.class = entry.class
		end
		if entry.level ~= nil then
			merged.level = entry.level
		end
		if entry.spec ~= nil then
			merged.spec = entry.spec
		end
		if entry.professions ~= nil then
			merged.professions = entry.professions
		end
		if entry.ilvl ~= nil then
			merged.ilvl = entry.ilvl
		end
	end
	return snapshotFromEntry(merged)
end

-- Profile-shaped entry for standings/tooltips/inspector, or nil: library facts
-- (source "member"), with a fresh host inspect reading filling an unreadable
-- spec; a purely inspected member keeps source "inspect".
function facts.entry(player)
	local snap = facts.snapshot(player)
	local entry = nil
	if snap.class ~= nil or snap.level ~= nil or snap.spec ~= nil or snap.professions ~= nil or snap.ilvl ~= nil then
		entry = { professions = facts.professionsMap(snap.professions), source = "member" }
		-- Explicit branches: known-none `false` specs must survive as false.
		if type(snap.spec) == "table" then
			if snap.spec.active ~= nil then
				entry.specName = snap.spec.active
			end
			if snap.spec.second ~= nil then
				entry.secondSpec = snap.spec.second
			end
		end
	end
	local insp = ns.inspect
	if insp and type(insp.freshActiveSpec) == "function" then
		local key = keyOf(player)
		local inspected, fresh = insp.freshActiveSpec(key)
		if fresh then
			if entry == nil then
				entry = { specName = inspected, source = "inspect" }
			elseif entry.specName == nil then
				entry.specName = inspected
			end
		end
	end
	return entry
end

-- The item's required level from the local cache, nil when unreadable. The
-- required level is a property of the item, so any voter can be answered
-- from this local read when the draw record lacks it.
function facts.requiredLevel(itemId)
	local space = _G.C_Item
	if type(space) ~= "table" or type(space.GetItemInfo) ~= "function" then
		return nil
	end
	local ok, _, _, _, _, minLevel = pcall(space.GetItemInfo, itemId)
	if ok and type(minLevel) == "number" then
		return minLevel
	end
	return nil
end

-- Store one definite answer (true/false); any other value clears the entry
-- (an unanswered or unavailable question is never held as false).
function facts.storeAnswer(player, kind, itemId, value)
	local key = keyOf(player)
	if not key or itemId == nil or (value ~= true and value ~= false) then
		return
	end
	answers[key] = answers[key] or {}
	answers[key][kind .. "_" .. tostring(itemId)] = value
end

function facts.clearAnswer(player, kind, itemId)
	local key = keyOf(player)
	local byPlayer = key and answers[key]
	if byPlayer and itemId ~= nil then
		byPlayer[kind .. "_" .. tostring(itemId)] = nil
	end
end

-- Drop every stored answer for one player (left the group or the gate's
-- question for them is no longer live).
function facts.dropPlayerAnswers(player)
	local key = keyOf(player)
	if key then
		answers[key] = nil
	end
end

-- Stored answers for one player (every asked item so far), keyed by kind.
function facts.answer(player, kind, itemId)
	local key = keyOf(player)
	local byPlayer = key and answers[key]
	if not byPlayer then
		return nil
	end
	return byPlayer[kind .. "_" .. tostring(itemId)]
end

-- Answers for one draw: { canuse, recipe, mount, toy, heirloom, requiredLevel }.
-- Unanswered kinds stay nil. requiredLevel comes from the draw record when
-- it carries one, else a local read of the item for any voter: the required
-- level is a property of the item, not of the player answering.
function facts.answersFor(player, draw)
	local itemId = draw and draw.itemId or nil
	local out = { requiredLevel = draw and draw.requiredLevel or nil }
	for _, kind in ipairs({ "canuse", "recipe", "mount", "toy", "heirloom" }) do
		-- Explicit branch: a definite `false` answer must survive as false.
		if itemId ~= nil then
			out[kind] = facts.answer(player, kind, itemId)
		end
	end
	if out.requiredLevel == nil and itemId ~= nil then
		out.requiredLevel = facts.requiredLevel(itemId)
	end
	return out
end

-- The item questions a filter needs answered (the start gate asks exactly
-- these): usable-now where Need combines with it, recipe knowledge for recipe
-- rules, and the collectible kind for collect rules.
function facts.neededKinds(filter)
	local kinds, seen = {}, {}
	local function add(kind)
		if kind and not seen[kind] then
			seen[kind] = true
			kinds[#kinds + 1] = kind
		end
	end
	if filter and filter.recipe then
		add("recipe")
	end
	if
		filter and filter.collect == "mount"
		or filter and filter.collect == "toy"
		or filter and filter.collect == "heirloom"
	then
		add(filter.collect)
	end
	local needsCanUse = false
	if filter then
		needsCanUse = (ns.filter and ns.filter.isEmpty(filter) == true)
			or #(filter.specs or {}) > 0
			or filter.collect ~= nil
	end
	if needsCanUse then
		add("canuse")
	end
	return kinds
end

-- Send one library Ask for (player, kind, itemId). Returns true when an Ask
-- went out, false when one is already in flight for the same question (the
-- same fact is never requested twice at once). A definite answer lands in the
-- store and FACTS_CHANGED fires; callback(answer, reason) then runs with
-- answer true/false, or nil plus the library's reason (timeout/unavailable).
function facts.askOne(player, kind, itemId, callback)
	local key = keyOf(player)
	if not key or itemId == nil then
		return false
	end
	local candidate = lib()
	if not candidate or type(candidate.Ask) ~= "function" then
		return false
	end
	local flightKey = table.concat({ key, kind, tostring(itemId) }, "|")
	if inFlight[flightKey] then
		return false
	end
	inFlight[flightKey] = true
	local finished = false
	local ok = pcall(candidate.Ask, candidate, player, kind, itemId, function(answer, why)
		if finished then
			return
		end
		finished = true
		inFlight[flightKey] = nil
		if answer == true or answer == false then
			facts.storeAnswer(player, kind, itemId, answer)
		end
		if ns.dispatch then
			ns.dispatch("FACTS_CHANGED", key, kind)
		end
		if type(callback) == "function" then
			local definite = nil
			if answer == true or answer == false then
				definite = answer
			end
			callback(definite, why)
		end
	end)
	if not ok then
		inFlight[flightKey] = nil
		return false
	end
	return true
end

-- True while an Ask for this question is in flight (gate budget bookkeeping).
function facts.askInFlight(player, kind, itemId)
	local key = keyOf(player)
	if not key or itemId == nil then
		return false
	end
	return inFlight[table.concat({ key, kind, tostring(itemId) }, "|")] == true
end

local function dropDepartedAnswers()
	for key in pairs(answers) do
		if not isOwn(key) and not (ns.isGroupMember and ns.isGroupMember(key)) then
			answers[key] = nil
		end
	end
end

-- Own facts never arrive through the group watch (it reports only other
-- members), and a named library Watch on the own player replays only the
-- initial evaluation: later own changes are never delivered on it. The game
-- events registered below are the triggers the library itself announces on;
-- re-reading the own snapshot (a fresh local evaluation) and diffing it
-- against the last seen signatures turns them into the same dispatches peers
-- get from onWatchEvent, coalesced: a burst of events for one change diffs
-- empty after the first.
local OWN_FIELDS = { "id", "spec", "prof", "ilvl" }
local function ownFieldText(snap, field)
	if field == "id" then
		return tostring(snap.class) .. "/" .. tostring(snap.level)
	end
	if field == "spec" then
		local spec = snap.spec
		return spec and (tostring(spec.active) .. "/" .. tostring(spec.second)) or ""
	end
	if field == "prof" then
		local parts = {}
		for _, entry in ipairs(snap.professions or {}) do
			parts[#parts + 1] = tostring(entry.name) .. "=" .. tostring(entry.rank)
		end
		return table.concat(parts, ",")
	end
	return snap.ilvl == nil and "" or tostring(snap.ilvl)
end
local function ownSignatures(snap)
	local sigs = {}
	for _, field in ipairs(OWN_FIELDS) do
		sigs[field] = ownFieldText(snap, field)
	end
	return sigs
end
local function refreshOwnFacts()
	local me = ownName()
	local key = me and keyOf(me)
	if not key then
		return
	end
	local sigs = ownSignatures(facts.snapshot(me))
	if ownSeen == nil then
		ownSeen = sigs
		return
	end
	local profileChanged, ilvlChanged = false, false
	for _, field in ipairs(OWN_FIELDS) do
		if sigs[field] ~= ownSeen[field] then
			if ns.dispatch then
				ns.dispatch("FACTS_CHANGED", key, field)
			end
			if field == "ilvl" then
				ilvlChanged = true
			elseif field == "spec" or field == "prof" then
				profileChanged = true
			end
		end
	end
	ownSeen = sigs
	if ns.dispatch then
		if ilvlChanged then
			ns.dispatch("ILVL_CHANGED", key)
		end
		if profileChanged then
			ns.dispatch("PROFILE_CHANGED", key)
		end
	end
end
local function onOwnSpecEvent(unitTarget)
	if unitTarget ~= nil then
		local token = ns.readable and ns.readable(unitTarget) or nil
		if token ~= "player" then
			return
		end
	end
	refreshOwnFacts()
end

local function onGroupEvent()
	facts.ensureWatch()
	pruneMirror()
	dropDepartedAnswers()
	if ownSeen == nil then
		local me = ownName()
		if me then
			ownSeen = ownSignatures(facts.snapshot(me))
		end
	end
	if ns.dispatch then
		ns.dispatch("FACTS_CHANGED")
	end
end

ns.on("GROUP_ROSTER_UPDATE", onGroupEvent)
ns.on("PLAYER_ENTERING_WORLD", onGroupEvent)
ns.on("PLAYER_LOGIN", onGroupEvent)
ns.on("PLAYER_SPECIALIZATION_CHANGED", onOwnSpecEvent)
for _, event in ipairs({
	"ACTIVE_TALENT_GROUP_CHANGED",
	"PLAYER_TALENT_UPDATE",
	"TRAIT_CONFIG_UPDATED",
	"TRAIT_TREE_CURRENCY_INFO_UPDATED",
	"SKILL_LINES_CHANGED",
	"PLAYER_AVG_ITEM_LEVEL_UPDATE",
}) do
	ns.on(event, refreshOwnFacts)
end
-- Level and equipment changes reach the same re-read; core.lua does not
-- register these two, so facts owns a small frame for them (both are valid
-- Forever events, registered under pcall like core's optionals).
local ownFrame = CreateFrame("Frame")
ownFrame:SetScript("OnEvent", function()
	refreshOwnFacts()
end)
for _, event in ipairs({ "PLAYER_LEVEL_UP", "PLAYER_EQUIPMENT_CHANGED" }) do
	pcall(ownFrame.RegisterEvent, ownFrame, event)
end
