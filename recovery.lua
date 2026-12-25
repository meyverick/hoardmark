-- recovery.lua -- mastership change and crash recovery. A new or returning Master Looter
-- solicits replicas under a nonce, merges the newest, requeues the aborted draw's item, claims a
-- new epoch past everything seen, warns when the database is partial, and announces. Nobody
-- but the resolved Master Looter may claim, and no draw is authorized before the claim.

local ns = _G.Hoardmark

local recovery = { WINDOW = 3.5, MAX_SLIDE = 0.75, state = "idle", REPLY_SLOT = 0.25 }
ns.recovery = recovery

local nonce, deadline, startedAt = nil, nil, nil
local lastHost = nil
local queueBest = nil
local queueStranger = nil
local strangerStandings = nil
local seenRosterStandings = false
local rosterSnapshot = nil
local requeued = {}
local replyAt = nil

function recovery.isWaitingNonce(value)
	return recovery.state == "waiting" and nonce ~= nil and value == nonce
end

function recovery.noteActivity()
	if recovery.state ~= "waiting" or not deadline then
		return
	end
	local now = ns.now()
	local cap = (startedAt or now) + (ns.SOLICIT_TTL or 10)
	local extended = math.min(cap, now + recovery.MAX_SLIDE)
	if extended > deadline then
		deadline = extended
	end
end

function recovery.canAuthorize()
	return recovery.state ~= "waiting" and recovery.state ~= "needed"
end

-- One click: the resolved Master Looter solicits replicas and claims the session.
function recovery.accept()
	if recovery.state == "needed" then
		recovery.begin("acquired")
		return true
	end
	return false
end

local function entryFromDraw(d)
	return {
		uid = ns.newNonce() .. ".r",
		link = d.link,
		itemId = d.itemId,
		name = d.name,
		quality = d.quality,
		itemLevel = d.itemLevel,
		requiredLevel = d.requiredLevel,
		filter = ns.filter.copy(d.filter),
		note = d.note,
		origin = d.origin,
		sourceGuid = d.sourceGuid,
	}
end

-- Abort the open draw unsealed: the item returns to the front with its frozen filter and note.
function recovery.abortDraw()
	local d = ns.draw.current
	if not d then
		return false
	end
	if not requeued[d.id] then
		requeued[d.id] = true
		ns.queue.pushFront(entryFromDraw(d))
	end
	ns.draw.clear()
	ns.dispatch("DRAW_ABORTED", d)
	return true
end

-- The same abort for a draw learned through a STATE reply (a replica of the old host's draw).
local pendingRequeue = {}

local function requeueFromReply(parsed)
	if requeued[parsed.id] or pendingRequeue[parsed.id] then
		return
	end
	pendingRequeue[parsed.id] = {
		uid = ns.newNonce() .. ".s",
		link = parsed.link,
		itemId = parsed.itemId,
		filter = parsed.filter,
		note = parsed.note,
		origin = parsed.origin,
	}
end

function recovery.begin(reason)
	recovery.state, recovery.reason = "waiting", reason
	nonce = ns.newNonce()
	startedAt = ns.now()
	ns.solicited[nonce] = startedAt + (ns.SOLICIT_TTL or 10)
	deadline = startedAt + recovery.WINDOW
	queueBest, queueStranger, strangerStandings = nil, nil, nil
	seenRosterStandings = false
	rosterSnapshot = { [ns.canonical(ns.playerName() or "")] = true }
	for _, member in ipairs(ns.roster()) do
		rosterSnapshot[member.name] = true
	end
	local text = ns.encode("REQSTATE", { nonce, "R" })
	if text then
		ns.tx.enqueue(ns.tx.LANE_CONTROL, text)
	end
	return nonce
end

-- Replies carrying our nonce: roster members merge at once (newest wins); other group
-- members buffer as fallback and apply at finish only when no roster reply arrived.
function recovery.collectStandings(snap, sender)
	if recovery.state ~= "waiting" then
		-- Recovery is over. A trailing snapshot from the recovery roster (or
		-- the current host) takes the normal adopt path in sync.onStateFull
		-- (which the protocol router still gates to the host or a solicited
		-- nonce), matching collectQueue. A solicited sender outside that
		-- roster must not move standings once the merge has settled: note
		-- only its history head (a void may still ride along) and consume it.
		local inRoster = rosterSnapshot and rosterSnapshot[ns.canonical(sender or "")] or false
		local isHost = ns.isHostSender and ns.isHostSender(sender) or false
		if not inRoster and not isHost then
			local head = snap.historyHead
			if head and ns.history and ns.history.noteHead then
				ns.history.noteHead(head.gen, head.newest, head.voided)
			end
			return true
		end
		return false
	end
	if snap.nonce ~= nonce then
		return snap.nonce ~= "" and ns.solicitedValid(snap.nonce)
	end
	if rosterSnapshot and rosterSnapshot[ns.canonical(sender or "")] then
		seenRosterStandings = true
		ns.session.adopt(snap, { recovery = true })
		return true
	end
	if
		strangerStandings == nil
		or snap.epoch > strangerStandings.epoch
		or (snap.epoch == strangerStandings.epoch and snap.seq > strangerStandings.seq)
	then
		strangerStandings = snap
	end
	return true
end

function recovery.collectQueue(queue, sender)
	if recovery.state ~= "waiting" or queue.nonce ~= nonce then
		return false
	end
	local function newer(best)
		if best == nil then
			return true
		end
		if queue.epoch ~= best.epoch then
			return queue.epoch > best.epoch
		end
		local qNew = queue.queueSeq or 0
		local qBest = best.queueSeq or 0
		if qNew ~= qBest then
			return qNew > qBest
		end
		return queue.seq > best.seq
	end
	if rosterSnapshot and rosterSnapshot[ns.canonical(sender or "")] then
		if newer(queueBest) then
			queueBest = queue
		end
		return true
	end
	if newer(queueStranger) then
		queueStranger = queue
	end
	return true
end

function recovery.collectDraw(parsed)
	-- Only a reply inside the waiting window requeues: after finish the merge
	-- is settled and the draw may already be resolved, so a late replica is
	-- dropped outright instead of being held for the next recovery.
	if recovery.state == "waiting" then
		requeueFromReply(parsed)
	end
end

function recovery.finish()
	if recovery.state ~= "waiting" then
		return
	end
	if not seenRosterStandings and strangerStandings then
		ns.session.adopt(strangerStandings, { recovery = true })
	end
	if queueBest then
		ns.queue.replace(queueBest.items, queueBest.queueSeq)
	elseif queueStranger then
		ns.queue.replace(queueStranger.items, queueStranger.queueSeq)
	end
	-- Draws learned from replicas were aborted unsealed: their items return to the front.
	for id, entry in pairs(pendingRequeue) do
		if not requeued[id] then
			requeued[id] = true
			ns.queue.pushFront(entry)
		end
	end
	pendingRequeue = {}
	-- Keep ns.solicited[nonce] alive until SOLICIT_TTL expires so trailing LOGSYNC pages still append.
	nonce, deadline, startedAt = nil, nil, nil
	-- A client that took the role holds only present-subset replicas, never the full database.
	if recovery.reason == "acquired" then
		ns.session.state.partial = true
	end
	local epoch = ns.session.claim()
	recovery.state = "ready"
	if ns.session.isPartial() then
		ns.print("recovered from a partial replica; absent members may be missing.")
	end
	local text = (ns.playerName() or "the Master Looter") .. " took over the standings (epoch " .. epoch .. ")"
	if recovery.reason == "acquired" then
		if ns.announcer then
			ns.announcer.say("Hoardmark: " .. text)
		end
	else
		ns.print(text)
	end
	ns.sync.sendStandings(nil)
	ns.dispatch("RECOVERY_DONE", epoch)
end

local function hashSlot(text)
	local h = 7
	for index = 1, #text do
		h = (h * 31 + text:byte(index)) % 2147483647
	end
	return h % 8
end

-- Any client answers a recovery solicitation, ranked by a deterministic name hash; it stays quiet
-- when it hears an equal or newer replica first.
function recovery.onSolicit(sender, fields)
	local from = ns.canonical(sender)
	if ns.sameCharacter(from, ns.playerName()) or fields[2] ~= "R" then
		return
	end
	local slot = hashSlot((ns.playerName() or "") .. fields[1])
	replyAt = {
		when = ns.now() + slot * recovery.REPLY_SLOT,
		nonce = fields[1],
		epoch = ns.session.epoch(),
		seq = ns.session.seq(),
	}
end

local function sendReply()
	local pending = replyAt
	replyAt = nil
	if ns.draw.current then
		local messages = ns.chunk("STATE", ns.newNonce(), ns.draw.fields(pending.nonce))
		if messages then
			ns.tx.enqueueAll(ns.tx.LANE_CONTROL, messages)
		end
	end
	ns.sync.sendStandings(pending.nonce)
	ns.sync.sendLogs(pending.nonce, 1, ns.sync.LOG_PAGES)
end

-- Hearing an equal or newer replica for the same nonce cancels our own reply.
function recovery.onHeard(snap)
	if replyAt and snap.nonce == replyAt.nonce then
		if snap.epoch > replyAt.epoch or (snap.epoch == replyAt.epoch and snap.seq >= replyAt.seq) then
			replyAt = nil
		end
	end
end

function recovery.tick()
	local now = ns.now()
	if recovery.state == "waiting" and now >= deadline then
		recovery.finish()
	end
	if replyAt and now >= replyAt.when then
		sendReply()
	end
end

local function currentHost()
	return ns.masterLooterName()
end

-- Loot method or roster change: a new resolved host aborts the open draw everywhere; the new
-- host recovers before it may authorize anything.
function recovery.onRoleChange()
	local host = currentHost()
	if lastHost == nil then
		lastHost = host -- first sighting at login: the entering-world path handles a returning host
		return
	end
	if host == lastHost then
		return
	end
	lastHost = host
	recovery.abortDraw()
	if ns.canHost() then
		recovery.state = "needed"
		ns.dispatch("RECOVERY_NEEDED")
	else
		recovery.state = "idle"
	end
	ns.dispatch("ROLE_CHANGED")
end

-- Relog or reload while holding the loot method: re-claim before any draw.
function recovery.onEnteringWorld()
	lastHost = currentHost()
	if ns.canHost() then
		recovery.begin("reload")
	end
end

function recovery.reset()
	if nonce then
		ns.solicited[nonce] = nil
	end
	nonce, deadline, startedAt, lastHost, queueBest, queueStranger, strangerStandings =
		nil, nil, nil, nil, nil, nil, nil
	seenRosterStandings, rosterSnapshot, requeued, replyAt = false, nil, {}, nil
	pendingRequeue = {}
	recovery.state = "idle"
end

ns.msgHandlers.REQSTATE = (function()
	local routine = ns.msgHandlers.REQSTATE
	return function(sender, fields)
		if fields[2] == "R" then
			recovery.onSolicit(sender, fields)
		elseif routine then
			routine(sender, fields)
		end
	end
end)()

ns.on("PARTY_LOOT_METHOD_CHANGED", recovery.onRoleChange)
ns.on("GROUP_ROSTER_UPDATE", recovery.onRoleChange)
ns.on("PLAYER_ENTERING_WORLD", recovery.onEnteringWorld)

local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function()
	recovery.tick()
end)
