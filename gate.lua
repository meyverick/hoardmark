-- gate.lua -- the start gate (design D3): when a roll chain may start.
-- People: every member (ML included) online, presence answered within 120s,
-- addon present, newest group version. Data: every fact the queued items'
-- rules need is known for every member. Nothing overrides the verdict;
-- actions.start, slash and the button disabled state all read it (via
-- drawhost.clearToStart). Questions: at most 24 live WatchAsk watches over
-- the next queued items, one-shot Ask at the head beyond that (or when a
-- watch cannot register); one-shot answers never outlive their draw.
-- Re-asks: 1/s overall, 2/member/minute, backoff 10/20/40/120s, only while
-- a needed fact is missing (watched questions retry in the library).
-- Refresh = gate.refresh() (5s guard); changes dispatch GATE_CHANGED.
local ns = _G.Hoardmark
local gate = { PRESENCE_TTL = 120, WINDOW = 24, REFRESH_GUARD = 5, VERSION_PERIOD = 60 }
ns.gate = gate
local BACKOFF = { 10, 20, 40, 120 }
local FACT_LABEL = { canuse = "usable" }
local presence, watches, pending, oneShotAnswers, memberAskTimes, ownPending = {}, {}, {}, {}, {}, {}
local lastAskAt, lastVerReqAt, lastRefreshAt, syncSig, publishSig = nil, nil, nil, nil, nil
local syncing, publishing, publishAgain, publishDirty, orderCounter = false, false, false, false, 0
local peerDraw, lastDrawItemId = nil, nil
local now, lib =
	function()
		return ns.now()
	end, function()
		local candidate = _G.LibCharacterFacts
		return type(candidate) == "table" and candidate or nil
	end
local canonical = function(name)
	return type(name) == "string" and ns.canonical(name) or nil
end
local isOwn = function(name)
	local me = ns.playerName()
	return me ~= nil and type(name) == "string" and ns.sameCharacter(name, me) == true
end
local bare = function(name)
	return (ns.bareName and ns.bareName(name)) or name
end
local qkeyOf = function(memberKey, kind, itemId)
	return memberKey .. "|" .. kind .. "|" .. tostring(itemId)
end
local function members()
	local out, seen = {}, {}
	local me = ns.playerName()
	if me then
		out[#out + 1] = me
		seen[canonical(me) or me] = true
	end
	for _, member in ipairs(ns.roster()) do
		local key = canonical(member.name)
		if key and not seen[key] then
			seen[key] = true
			out[#out + 1] = member.name
		end
	end
	return out
end
local function connected(name)
	if type(_G.UnitIsConnected) ~= "function" then
		return true
	end
	local token = ns.senderToken and ns.senderToken(name)
	if not token then
		return true
	end
	return ns.readable(UnitIsConnected(token)) ~= false
end
local function versionOf(name)
	if isOwn(name) then
		return ns.ilvl.ownVersion()
	end
	local entry = ns.ilvl.entries[canonical(name) or ""]
	return entry and entry.version or nil
end
local function groupMax(memberList)
	local best = nil
	for _, name in ipairs(memberList) do
		local parsed = ns.ilvl.parseVersion(versionOf(name))
		if parsed and (not best or ns.ilvl.compareVersions(best, parsed) < 0) then
			best = parsed
		end
	end
	return best
end
local function presenceFresh(name)
	if isOwn(name) then
		return true
	end
	local at = presence[canonical(name) or ""]
	return at ~= nil and (now() - at) <= gate.PRESENCE_TTL
end
-- Any inbound group message counts as presence (peerstate.markPresent hook).
function gate.notePresence(name)
	local key = canonical(name)
	if not key then
		return
	end
	presence[key] = now()
	gate._publish()
end
local function prunePresence()
	local alive = {}
	for _, name in ipairs(members()) do
		alive[canonical(name) or name] = true
	end
	for key in pairs(presence) do
		if not alive[key] then
			presence[key] = nil
		end
	end
end
local function scopeEntries()
	local entries = {}
	local d = ns.draw and ns.draw.current
	if d and d.host then
		entries[#entries + 1] = { itemId = d.itemId, filter = d.filter, name = d.name, link = d.link }
	end
	for _, entry in ipairs(ns.queue.list()) do
		entries[#entries + 1] = entry
	end
	return entries
end
local pairKey = function(kind, itemId)
	return kind .. "|" .. tostring(itemId)
end
local function entryPairs(entry)
	local pairs = {}
	for _, kind in ipairs(ns.facts.neededKinds(entry.filter)) do
		pairs[#pairs + 1] = { kind = kind, itemId = entry.itemId }
	end
	return pairs
end
-- First WINDOW distinct pairs in queue order; entries fully inside it are the
-- chain data-check scope (later entries wait their own turn).
local function windowPlan(entries)
	local seen, plan, included = {}, {}, {}
	for index, entry in ipairs(entries) do
		local pairs, fresh = entryPairs(entry), 0
		for _, pair in ipairs(pairs) do
			if not seen[pairKey(pair.kind, pair.itemId)] then
				fresh = fresh + 1
			end
		end
		local inside = (#plan + fresh) <= gate.WINDOW
		for _, pair in ipairs(pairs) do
			local key = pairKey(pair.kind, pair.itemId)
			if not seen[key] then
				seen[key] = true
				plan[#plan + 1] = { kind = pair.kind, itemId = pair.itemId }
			end
		end
		if inside then
			included[index] = true
		end
	end
	for position = gate.WINDOW + 1, #plan do
		plan[position] = nil
	end
	return plan, included
end
local function onWatchAnswer(event, player, kind, itemId, value)
	if event == "value" and (value == true or value == false) then
		ns.facts.storeAnswer(player, kind, itemId, value)
		pending[qkeyOf(canonical(player) or "", kind, itemId)] = nil
	elseif event == "gone" then
		ns.facts.clearAnswer(player, kind, itemId)
	end
	if ns.dispatch then
		ns.dispatch("FACTS_CHANGED", canonical(player), kind)
	end
	gate._publish()
end
local function watchesPair(kind, itemId)
	return watches[pairKey(kind, itemId)] ~= nil
end
local function cancelWatch(key)
	local record = watches[key]
	if not record then
		return
	end
	watches[key] = nil
	if record.handle and type(record.handle.Cancel) == "function" then
		pcall(function()
			record.handle:Cancel()
		end)
	end
	for _, name in ipairs(members()) do
		ns.facts.clearAnswer(name, record.kind, record.itemId)
	end
end
local function syncWindow()
	local wanted = {}
	for _, pair in ipairs(windowPlan(scopeEntries())) do
		wanted[pairKey(pair.kind, pair.itemId)] = pair
	end
	for key in pairs(watches) do
		if not wanted[key] then
			cancelWatch(key)
		end
	end
	local lane, candidate = ns.facts.groupLane(), lib()
	if not lane or not candidate or type(candidate.WatchAsk) ~= "function" then
		return
	end
	for key, pair in pairs(wanted) do
		if not watches[key] then
			local ok, handle = pcall(candidate.WatchAsk, candidate, lane, pair.kind, pair.itemId, onWatchAnswer)
			if ok and type(handle) == "table" then
				watches[key] = { handle = handle, kind = pair.kind, itemId = pair.itemId, at = now() }
			end
		end
	end
end
local function queueSignature()
	local parts = {}
	for _, name in ipairs(members()) do
		parts[#parts + 1] = name
	end
	parts[#parts + 1] = "#"
	local d = ns.draw and ns.draw.current
	if d and d.host then
		parts[#parts + 1] = "open:" .. tostring(d.itemId)
	end
	for _, entry in ipairs(ns.queue.list()) do
		parts[#parts + 1] = tostring(entry.uid or entry.itemId)
			.. ":"
			.. table.concat(ns.facts.neededKinds(entry.filter), ",")
	end
	return table.concat(parts, "|")
end
local function requestVersions()
	if ns.canHost() and ns.channel() and ns.ilvl.requestVerify() then
		lastVerReqAt = now()
		return true
	end
	return false
end
local function memberBudgetFree(memberKey)
	local kept, cutoff = {}, now() - 60
	for _, at in ipairs(memberAskTimes[memberKey] or {}) do
		if at > cutoff then
			kept[#kept + 1] = at
		end
	end
	memberAskTimes[memberKey] = kept
	return #kept < 2
end
local function questionStillNeeded(record)
	if not isOwn(record.player) and not ns.isGroupMember(record.player) then
		return false
	end
	for _, entry in ipairs(scopeEntries()) do
		if entry.itemId == record.itemId then
			for _, kind in ipairs(ns.facts.neededKinds(entry.filter)) do
				if kind == record.kind then
					return true
				end
			end
		end
	end
	if peerDraw and peerDraw.itemId == record.itemId and isOwn(record.player) then
		for _, kind in ipairs(peerDraw.kinds) do
			if kind == record.kind then
				return true
			end
		end
	end
	return false
end
-- The local player's own questions are answered by a local Ask evaluation,
-- never by the group watch (which reports only other members): the first ask
-- goes out at once when first needed, never deferred by watch grace.
-- Re-asks then honour the peer budget (the shared 1/s gate via lastAskAt,
-- 2/member/minute via memberAskTimes, backoff 10/20/40/120s): an unanswered
-- own question stays in ownPending and is re-asked from ensureEntryQuestions
-- only when its budget slot is due. The GET_ITEM_INFO_RECEIVED re-read passes
-- force (the item data just landed) to bypass the backoff/budget gates once
-- per question while still recording the attempt; later forced calls obey
-- the budget like any re-Ask.
local function askOwnQuestion(player, kind, itemId, force)
	local key, qkey = canonical(player), nil
	if not key or itemId == nil then
		return false
	end
	qkey = qkeyOf(key, kind, itemId)
	if ns.facts.answer(player, kind, itemId) ~= nil then
		ownPending[qkey] = nil
		return false
	end
	local record = ownPending[qkey]
	if not record then
		orderCounter = orderCounter + 1
		record = {
			player = player,
			memberKey = key,
			kind = kind,
			itemId = itemId,
			attempts = 0,
			nextAt = now(),
			order = orderCounter,
		}
		ownPending[qkey] = record
	end
	if ns.facts.askInFlight(player, kind, itemId) then
		return true
	end
	local forced = force == true and not record.forceUsed
	if not forced and record.attempts > 0 then
		if record.nextAt > now() then
			return true
		end
		if lastAskAt ~= nil and (now() - lastAskAt) < 1 then
			return true
		end
		if not memberBudgetFree(key) then
			return true
		end
	end
	record.attempts = record.attempts + 1
	if forced then
		record.forceUsed = true
	end
	local backoff = BACKOFF[math.min(record.attempts, #BACKOFF)]
	record.nextAt = now() + backoff
	-- Own sends record their member-budget times but do not take the shared
	-- 1/s slot: a first own ask must never delay a peer ask in the same second.
	memberAskTimes[key] = memberAskTimes[key] or {}
	local times = memberAskTimes[key]
	times[#times + 1] = now()
	return ns.facts.askOne(player, kind, itemId, function(answer)
		if answer == true or answer == false then
			ownPending[qkey] = nil
			oneShotAnswers[qkey] = { player = player, kind = kind, itemId = itemId }
			gate._publish()
		end
	end)
end
local function enqueueOneShot(player, kind, itemId)
	if isOwn(player) then
		return askOwnQuestion(player, kind, itemId)
	end
	local key = canonical(player)
	if not key or itemId == nil or pending[qkeyOf(key, kind, itemId)] then
		return false
	end
	orderCounter = orderCounter + 1
	-- A pair with a live watch gets its first re-ask only after the first
	-- backoff from watch registration: the watch may still deliver the
	-- answer, and asking alongside it would request the same fact twice.
	local nextAt = now()
	local watch = watches[pairKey(kind, itemId)]
	if watch then
		nextAt = math.max(nextAt, (watch.at or now()) + BACKOFF[1])
	end
	pending[qkeyOf(key, kind, itemId)] = {
		player = player,
		memberKey = key,
		kind = kind,
		itemId = itemId,
		attempts = 0,
		nextAt = nextAt,
		order = orderCounter,
	}
	return true
end
local function sendOneShot(record)
	local qkey = qkeyOf(record.memberKey, record.kind, record.itemId)
	record.attempts = record.attempts + 1
	local backoff = BACKOFF[math.min(record.attempts, #BACKOFF)]
	record.nextAt, lastAskAt = now() + backoff, now()
	memberAskTimes[record.memberKey] = memberAskTimes[record.memberKey] or {}
	local times = memberAskTimes[record.memberKey]
	times[#times + 1] = now()
	local sent = ns.facts.askOne(record.player, record.kind, record.itemId, function(answer)
		if answer == true or answer == false then
			pending[qkey] = nil
			oneShotAnswers[qkey] = { player = record.player, kind = record.kind, itemId = record.itemId }
			gate._publish()
		elseif not questionStillNeeded(record) then
			pending[qkey] = nil
		end
	end)
	if not sent then
		record.nextAt = now() + backoff
	end
	return sent
end
local function processPending()
	for qkey, record in pairs(ownPending) do
		if not questionStillNeeded(record) then
			ownPending[qkey] = nil
		end
	end
	local due = {}
	for qkey, record in pairs(pending) do
		if not questionStillNeeded(record) then
			pending[qkey] = nil
		elseif record.nextAt <= now() then
			due[#due + 1] = record
		end
	end
	table.sort(due, function(a, b)
		if a.nextAt ~= b.nextAt then
			return a.nextAt < b.nextAt
		end
		return a.order < b.order
	end)
	for _, record in ipairs(due) do
		local qkey = qkeyOf(record.memberKey, record.kind, record.itemId)
		if pending[qkey] then
			if lastAskAt ~= nil and (now() - lastAskAt) < 1 then
				break -- 1 ask/second overall
			end
			if memberBudgetFree(record.memberKey) then
				if ns.facts.answer(record.player, record.kind, record.itemId) ~= nil then
					pending[qkey] = nil
				elseif ns.facts.askInFlight(record.player, record.kind, record.itemId) then
					record.nextAt = math.max(record.nextAt, now() + 1)
				else
					sendOneShot(record)
				end
			end
		end
	end
end
-- One-shot (budgeted) every still-unanswered needed question of `entry`,
-- watched or not: library watches do not retry often enough (toy/heirloom
-- never), so the gate's budget covers watched facts too. Never two Asks in
-- flight for one (member, kind, item): pending + askInFlight dedupe.
local function ensureEntryQuestions(entry, players)
	if not entry or entry.itemId == nil then
		return 0
	end
	local enqueued = 0
	for _, kind in ipairs(ns.facts.neededKinds(entry.filter)) do
		for _, player in ipairs(players) do
			if ns.facts.answer(player, kind, entry.itemId) == nil and enqueueOneShot(player, kind, entry.itemId) then
				enqueued = enqueued + 1
			end
		end
	end
	if enqueued > 0 then
		processPending()
	end
	return enqueued
end
-- Budgeted asks for every missing fact of the in-window staged entries (and
-- the open host draw), not only the head.
local function ensureScopedQuestions()
	local entries = scopeEntries()
	local _, included = windowPlan(entries)
	local memberList = members()
	for index, entry in ipairs(entries) do
		if included[index] then
			ensureEntryQuestions(entry, memberList)
		end
	end
end
local function normalizeToken(text)
	return type(text) == "string" and (text:lower():gsub("[%s_]", "")) or nil
end
local function specNameMatches(held, wanted)
	if type(held) ~= "string" or type(wanted) ~= "string" then
		return false
	end
	local function norm(value)
		local token = value:lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
		return token == "feral" and "feral combat" or token
	end
	local want = norm(wanted)
	for token in (held .. "/"):gmatch("(.-)/") do
		if norm(token) == want then
			return true
		end
	end
	return false
end
local function missingAmbient(snapshot, filter)
	local missing, specs, narrowed = {}, filter.specs or {}, {}
	for _, key in ipairs(specs) do
		local spec = key:match("^[^:]+:(.+)$")
		if spec and spec ~= "All" then
			narrowed[#narrowed + 1] = key
		end
	end
	if #specs > 0 and snapshot.class == nil then
		missing[#missing + 1] = "class"
	end
	if #narrowed > 0 then
		local spec = type(snapshot.spec) == "table" and snapshot.spec or nil
		local known = false
		if spec and spec.active ~= nil then
			if spec.active == false or spec.second ~= nil then
				known = true
			elseif type(spec.active) == "string" then
				local mine = normalizeToken(snapshot.class)
				for _, key in ipairs(narrowed) do
					local class, wanted = key:match("^([^:]+):(.+)$")
					if specNameMatches(spec.active, wanted) and (not mine or normalizeToken(class) == mine) then
						known = true
					end
				end
			end
		end
		if not known then
			missing[#missing + 1] = "spec"
		end
	end
	if (#(filter.professions or {}) > 0 or filter.recipe ~= nil) and snapshot.professions == nil then
		missing[#missing + 1] = "professions"
	end
	if filter.recipe ~= nil and type(snapshot.level) ~= "number" then
		missing[#missing + 1] = "level"
	end
	return missing
end
local function itemLabel(entry)
	if type(entry.name) == "string" and entry.name ~= "" then
		return entry.name
	end
	local name = type(entry.link) == "string" and entry.link:match("%[(.-)%]") or nil
	return name or "item " .. tostring(entry.itemId)
end
local function missingItemFacts(name, entries)
	local out, seenAmbient, seenItem = {}, {}, {}
	local snapshot = ns.facts.snapshot(name)
	for _, entry in ipairs(entries) do
		for _, fact in ipairs(missingAmbient(snapshot, entry.filter)) do
			if not seenAmbient[fact] then
				seenAmbient[fact] = true
				out[#out + 1] = { fact = fact }
			end
		end
		for _, kind in ipairs(ns.facts.neededKinds(entry.filter)) do
			local key = kind .. "|" .. tostring(entry.itemId)
			if not seenItem[key] and ns.facts.answer(name, kind, entry.itemId) == nil then
				seenItem[key] = true
				out[#out + 1] = { fact = FACT_LABEL[kind] or kind, item = itemLabel(entry) }
			end
		end
	end
	return out
end
local function buildReason(blockers)
	local groups, outdatedByVersion = { offline = {}, missing = {}, unreadable = {}, noanswer = {} }, {}
	for _, blocker in ipairs(blockers) do
		if blocker.kind == "outdated" then
			local key = blocker.own .. "|" .. blocker.max
			outdatedByVersion[key] = outdatedByVersion[key] or { own = blocker.own, max = blocker.max, names = {} }
			table.insert(outdatedByVersion[key].names, bare(blocker.name))
		elseif blocker.kind == "fact" or blocker.kind == "noanswer" then
			groups.noanswer[#groups.noanswer + 1] = blocker
		else
			groups[blocker.kind][#groups[blocker.kind] + 1] = blocker
		end
	end
	local function names(list)
		table.sort(list, function(a, b)
			if bare(a.name) ~= bare(b.name) then
				return bare(a.name) < bare(b.name)
			end
			if (a.fact or "") ~= (b.fact or "") then
				return (a.fact or "") < (b.fact or "")
			end
			return (a.item or "") < (b.item or "")
		end)
		local out = {}
		for index, blocker in ipairs(list) do
			if blocker.kind == "fact" then
				out[index] = bare(blocker.name)
					.. " ("
					.. blocker.fact
					.. (blocker.item and ", " .. blocker.item or "")
					.. ")"
			else
				out[index] = bare(blocker.name)
			end
		end
		return table.concat(out, ", ")
	end
	local sentences = {}
	if #groups.offline > 0 then
		sentences[#sentences + 1] = "Offline: " .. names(groups.offline) .. "."
	end
	if #groups.missing > 0 then
		sentences[#sentences + 1] = "Missing addon: " .. names(groups.missing) .. "."
	end
	local outdatedKeys = {}
	for key in pairs(outdatedByVersion) do
		outdatedKeys[#outdatedKeys + 1] = key
	end
	table.sort(outdatedKeys)
	for _, key in ipairs(outdatedKeys) do
		local group = outdatedByVersion[key]
		table.sort(group.names)
		sentences[#sentences + 1] = "Outdated ("
			.. group.own
			.. " < "
			.. group.max
			.. "): "
			.. table.concat(group.names, ", ")
			.. "."
	end
	if #groups.unreadable > 0 then
		sentences[#sentences + 1] = "Unreadable version: " .. names(groups.unreadable) .. "."
	end
	if #groups.noanswer > 0 then
		sentences[#sentences + 1] = "No answer yet: " .. names(groups.noanswer) .. "."
	end
	return #sentences > 0 and table.concat(sentences, " ") or nil
end
local function peopleBlocker(name, best)
	if not isOwn(name) and not connected(name) then
		return { kind = "offline", name = name }
	end
	local text, parsed = versionOf(name), nil
	if type(text) == "string" then
		parsed = ns.ilvl.parseVersion(text)
	end
	if isOwn(name) then
		if not parsed then
			return { kind = "unreadable", name = name }
		end
	elseif text == nil or text == "" then
		return presenceFresh(name) and { kind = "noanswer", name = name } or { kind = "missing", name = name }
	elseif not parsed then
		return { kind = "unreadable", name = name }
	end
	if parsed and best and ns.ilvl.compareVersions(parsed, best) < 0 then
		return { kind = "outdated", name = name, own = table.concat(parsed, "."), max = table.concat(best, ".") }
	end
	if not isOwn(name) and not presenceFresh(name) then
		return { kind = "noanswer", name = name }
	end
	return nil
end
local function addFactBlockers(blockers, name, entries)
	for _, fact in ipairs(missingItemFacts(name, entries)) do
		blockers[#blockers + 1] = { kind = "fact", name = name, fact = fact.fact, item = fact.item }
	end
end
-- Chain verdict: people check, then facts for in-window items.
function gate.verdict()
	gate.sync()
	local memberList, entries = members(), scopeEntries()
	local _, included = windowPlan(entries)
	local scoped = {}
	for index, entry in ipairs(entries) do
		if included[index] then
			scoped[#scoped + 1] = entry
		end
	end
	local best, blockers = groupMax(memberList), {}
	for _, name in ipairs(memberList) do
		local blocker = peopleBlocker(name, best)
		if blocker then
			blockers[#blockers + 1] = blocker
		else
			addFactBlockers(blockers, name, scoped)
		end
	end
	return { ok = #blockers == 0, reason = buildReason(blockers), blockers = blockers }
end
-- One entry's data check (later draws, combat resume): facts for connected
-- members only, people check not re-run.
function gate.itemVerdict(entry)
	gate.sync()
	if not entry then
		return { ok = false, reason = "the queue is empty", blockers = {} }
	end
	ensureEntryQuestions(entry, members())
	local blockers = {}
	for _, name in ipairs(members()) do
		local eligible = isOwn(name) or versionOf(name) ~= nil or presenceFresh(name)
		if connected(name) and eligible then
			addFactBlockers(blockers, name, { entry })
		end
	end
	return { ok = #blockers == 0, reason = buildReason(blockers), blockers = blockers }
end
-- Keep watches, staging re-checks and the budget current; sends nothing when
-- nothing changed.
function gate.sync()
	if syncing or not ns.canHost() then
		return
	end
	syncing = true
	ns.facts.ensureWatch()
	local signature = queueSignature()
	if signature ~= syncSig then
		syncSig = signature
		prunePresence()
		local scopedIds = {}
		for _, entry in ipairs(scopeEntries()) do
			scopedIds[entry.itemId] = true
		end
		for qkey, record in pairs(oneShotAnswers) do
			if not scopedIds[record.itemId] or (not isOwn(record.player) and not ns.isGroupMember(record.player)) then
				oneShotAnswers[qkey] = nil
				ns.facts.clearAnswer(record.player, record.kind, record.itemId)
			end
		end
		syncWindow()
		if ns.queue.count() > 0 then
			requestVersions()
		end
		ensureScopedQuestions()
	else
		ensureScopedQuestions()
		processPending()
	end
	syncing = false
end
-- Event-driven publishes are coalesced: handlers only mark dirty, and the
-- ticker flushes at most one verdict per tick. No verdict work at all while
-- the queue is empty and no draw is open; actions.start and the button call
-- verdict() directly and always evaluate fresh.
function gate._publish()
	if publishing then
		publishAgain = true
	else
		publishDirty = true
	end
end
function gate._flush()
	if publishing then
		publishAgain = true
		return
	end
	if not publishDirty then
		return
	end
	if #scopeEntries() == 0 then
		publishDirty = false
		return
	end
	publishing = true
	repeat
		publishAgain = false
		publishDirty = false
		local verdict = gate.verdict()
		local signature = verdict.ok and "ok" or verdict.reason or "blocked"
		if signature ~= publishSig then
			publishSig = signature
			if ns.dispatch then
				ns.dispatch("GATE_CHANGED", verdict)
			end
		end
	until not publishAgain
	publishing = false
end
-- Refresh: re-request versions, re-register the group watch, re-ask missing
-- facts within budget. Presses inside 5s are ignored.
function gate.refresh()
	if lastRefreshAt ~= nil and (now() - lastRefreshAt) < gate.REFRESH_GUARD then
		return false
	end
	lastRefreshAt = now()
	if ns.canHost() then
		ns.facts.refreshWatch()
		requestVersions()
		syncWindow()
		ensureScopedQuestions()
		processPending()
	end
	gate._flush()
	return true
end
-- Opening-draw questions: host uses the gate window/one-shot path; a peer asks
-- only itself, for this draw alone.
function gate.ensureDrawQuestions(d)
	if not d or d.itemId == nil then
		return 0
	end
	lastDrawItemId = d.itemId
	local kinds = ns.facts.neededKinds(d.filter)
	if d.host or ns.canHost() then
		gate.sync()
		return ensureEntryQuestions(d, members())
	end
	peerDraw = { itemId = d.itemId, kinds = kinds }
	local me, sent = ns.playerName(), 0
	if not me then
		return 0
	end
	for _, kind in ipairs(kinds) do
		if ns.facts.answer(me, kind, d.itemId) == nil and not ns.facts.askInFlight(me, kind, d.itemId) then
			if ns.facts.askOne(me, kind, d.itemId, nil) then
				sent = sent + 1
				oneShotAnswers[qkeyOf(canonical(me) or me, kind, d.itemId)] =
					{ player = me, kind = kind, itemId = d.itemId }
			end
		end
	end
	return sent
end
local function clearDrawOneShots(itemId)
	if itemId == nil then
		return
	end
	for qkey, record in pairs(oneShotAnswers) do
		if record.itemId == itemId then
			oneShotAnswers[qkey] = nil
			if not watchesPair(record.kind, record.itemId) then
				ns.facts.clearAnswer(record.player, record.kind, record.itemId)
			end
		end
	end
	if peerDraw and peerDraw.itemId == itemId then
		local me = ns.playerName()
		if me then
			for _, kind in ipairs(peerDraw.kinds) do
				ns.facts.clearAnswer(me, kind, itemId)
			end
		end
		peerDraw = nil
	end
end
local function onDrawEnd(_, d)
	clearDrawOneShots((d and d.itemId) or lastDrawItemId)
	lastDrawItemId = nil
end
local accum = 0
local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function(_, elapsed)
	accum = accum + (tonumber(elapsed) or 0)
	if accum < 1 then
		return
	end
	accum = 0
	if not ns.canHost() then
		return
	end
	gate.sync()
	local due = lastVerReqAt == nil or (now() - lastVerReqAt) >= gate.VERSION_PERIOD
	if ns.queue.count() > 0 and due then
		requestVersions()
	end
	gate._flush()
end)
ns.on("GROUP_ROSTER_UPDATE", function()
	prunePresence()
	syncSig = nil
	gate.sync()
	gate._publish()
end)
ns.on("PLAYER_ENTERING_WORLD", function()
	gate.sync()
	gate._publish()
end)
ns.on("PARTY_LOOT_METHOD_CHANGED", function()
	-- Takeover: a new ML asks versions and watches facts; the verdict keeps
	-- draws refused until presence and facts are known.
	syncSig = nil
	if ns.canHost() then
		ns.facts.ensureWatch()
		requestVersions()
	end
	gate.sync()
	gate._publish()
end)
ns.on("PARTY_MEMBER_ENABLE", function()
	gate._publish()
end)
ns.on("PARTY_MEMBER_DISABLE", function()
	gate._publish()
end)
ns.on("ILVL_CHANGED", function()
	gate._publish()
end)
-- Any fact landing (a peer watch value, an item answer, or the local
-- player's own re-read in facts.lua) can change the verdict: mark dirty
-- and let the ticker flush at most one verdict per tick. While a flush is
-- computing, do not mark again: a cold own Ask dispatches FACTS_CHANGED
-- with no new data on every pass, which would loop the flush forever
-- (definite answers still republish through their own _publish calls).
ns.on("FACTS_CHANGED", function()
	if not publishing then
		gate._publish()
	end
end)
ns.on("DRAW_FINISHED", onDrawEnd)
ns.on("DRAW_CANCELLED", onDrawEnd)
-- Cold own item data: re-read the local player's unanswered questions for
-- this item at once (a local evaluation, no traffic and no budget).
ns.on("GET_ITEM_INFO_RECEIVED", function(itemId)
	if itemId == nil then
		return
	end
	local due = {}
	for qkey, record in pairs(ownPending) do
		if not questionStillNeeded(record) then
			ownPending[qkey] = nil
		elseif record.itemId == itemId then
			due[#due + 1] = record
		end
	end
	table.sort(due, function(a, b)
		return a.order < b.order
	end)
	for _, record in ipairs(due) do
		askOwnQuestion(record.player, record.kind, record.itemId, true)
	end
	gate._publish()
end)
