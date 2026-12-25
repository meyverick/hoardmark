-- drawhost.lua -- the Master Looter's draw lifecycle: start (START then the frozen
-- ROSTER once), accept whispered declarations (draw and tier only) checked against
-- held library facts, broadcast each accepted vote publicly in coalesced VOTE
-- updates, keep rejections private (ACK), lock via drawseal, validate, cancel,
-- and advance the queue. Only the host elects; peers display CLOSE.

local ns = _G.Hoardmark

local host = ns.drawhost or {}
ns.drawhost = host

local VALID_TIERS = { N = true, G = true, R = true, X = true }
local TIER_NAME = { N = "Need", G = "Greed", R = "Roll", X = "Pass" }
host.TIER_NAME = TIER_NAME

local flushWait = 0

function host.tick(elapsed)
	flushWait = flushWait + elapsed
	if flushWait >= 0.5 then
		flushWait = 0
		host.flushHeld()
	end
	host.flushVotes()
end

host.VOTE_INTERVAL = 1 -- accepted-vote broadcasts carry the whole list at most once a second

local function broadcast(kind, fields, lane)
	local messages = ns.chunk(kind, ns.newNonce(), fields)
	if messages then
		ns.tx.enqueueAll(lane or ns.tx.LANE_CONTROL, messages)
	end
end

local function say(text)
	if ns.announcer then
		ns.announcer.say(text)
	end
end

-- Rejections travel privately (ACK: draw, reason); acceptances are confirmed
-- by the public VOTE broadcast instead and never get an ACK.
local function sendAck(voter, drawId, reason)
	if ns.sameCharacter(voter, ns.playerName()) then
		return
	end
	local text = ns.encode("ACK", { drawId, reason or "declaration rejected" })
	if text then
		ns.tx.enqueue(ns.tx.LANE_VOTE, text, voter)
	end
end

-- The whole vote list as one VOTE message: draw, epoch, rising revision, then
-- one character per frozen roster row (- none, n/g/r/p, x leaver).
function host.voteFields()
	local d = ns.draw.current
	if not d or not d.roster then
		return nil
	end
	local chars = {}
	for index, row in ipairs(d.roster) do
		chars[index] = ns.voters.voteChar(row)
	end
	return { d.id, d.epoch, d.voteRevision, table.concat(chars) }
end

function host.broadcastVotes()
	local d = ns.draw.current
	if not d or not d.host or d.phase ~= "open" or not d.roster then
		return false
	end
	d.voteRevision = (d.voteRevision or 0) + 1
	d.voteLastAt = ns.now()
	d.votePending = false
	local text = ns.encode("VOTE", host.voteFields())
	if not text then
		return false
	end
	ns.tx.enqueue(ns.tx.LANE_VOTE, text)
	return true
end

-- Coalesce accepted votes: send at once when the last broadcast is at least a
-- second old, otherwise mark pending for the trailing send in host.tick.
function host.scheduleVote()
	local d = ns.draw.current
	if not d or not d.roster then
		return
	end
	d.votePending = true
	host.flushVotes()
end

function host.flushVotes()
	local d = ns.draw.current
	if not d or not d.votePending then
		return
	end
	if ns.now() - (d.voteLastAt or -1000) >= host.VOTE_INTERVAL then
		host.broadcastVotes()
	end
end

local function refusal()
	if ns.session and ns.session.loading then
		return "standings are loading"
	end
	if not ns.canHost() then
		return "only the Master Looter can run draws"
	end
	if ns.recovery and ns.recovery.canAuthorize and not ns.recovery.canAuthorize() then
		return "recover the session before starting a draw"
	end
	return nil
end

function host.clearUnits()
	local why = refusal()
	if why then
		return why
	end
	if ns.draw.current then
		return "a draw is already open"
	end
	local inCombat = ns.combat and ns.combat.scan() or {}
	if #inCombat > 0 then
		return "waiting on combat: " .. table.concat(inCombat, ", ")
	end
	-- Offline members are the start gate's people check (clearToStart), not this
	-- plain refusal: a draw that does open freezes its roster including anyone
	-- who disconnects afterwards (draw.pruneLeavers flags, never prunes).
	return nil
end

function host.clearToStart()
	local why = refusal()
	if why then
		return why
	end
	if ns.draw.current then
		return "a draw is already open"
	end
	if ns.queue.count() == 0 then
		return "the queue is empty"
	end
	why = host.clearUnits()
	if why then
		return why
	end
	-- The start gate (gate.lua): nothing overrides its verdict.
	if ns.gate then
		local verdict = ns.gate.verdict()
		if not verdict.ok then
			return verdict.reason
		end
	end
	return nil
end

-- Later draws and combat resumes skip the people check: only the head item's
-- own facts (for connected members) plus the plain refusals still apply.
-- Returns reason, kind ("gate" when the item data check waits).
function host.nextBlocker()
	local why = refusal()
	if why then
		return why
	end
	if ns.draw.current then
		return "a draw is already open"
	end
	if ns.queue.count() == 0 then
		return "the queue is empty"
	end
	local inCombat = ns.combat and ns.combat.scan() or {}
	if #inCombat > 0 then
		return "waiting on combat: " .. table.concat(inCombat, ", ")
	end
	if ns.gate then
		local verdict = ns.gate.itemVerdict(ns.queue.list()[1])
		if not verdict.ok then
			return verdict.reason, "gate"
		end
	end
	return nil
end

-- Record the host's own library snapshot for the open draw (no whisper).
function host.recordOwnFacts(d)
	d = d or ns.draw.current
	if not d or not d.host or d.phase ~= "open" then
		return
	end
	local me = ns.playerName()
	if not me or not ns.facts or not ns.facts.snapshot then
		return
	end
	ns.drawseal.recordFacts(d, me, ns.facts.snapshot(me))
end

function host.start(item)
	local why = host.clearUnits()
	if why then
		return nil, why
	end
	local d = ns.draw.open({
		id = ns.draw.newId(),
		epoch = ns.session.epoch(),
		link = item.link,
		itemId = item.itemId,
		name = item.name,
		quality = item.quality,
		itemLevel = item.itemLevel,
		requiredLevel = item.requiredLevel,
		filter = item.filter,
		note = item.note,
		origin = item.origin,
		sourceGuid = item.sourceGuid,
		host = true,
	})
	d.openedAt = ns.now()
	ns.draw.respondents[ns.playerName()] = true
	host.recordOwnFacts(d)
	broadcast("START", ns.draw.fields())
	-- The frozen roster goes out once, right after START (design D5/D7).
	if d.roster and #d.roster > 0 then
		local fields = { d.id, d.epoch }
		for _, text in ipairs(ns.voters.encodeRows(d.roster, false)) do
			fields[#fields + 1] = text
		end
		broadcast("ROSTER", fields)
	end
	if ns.announcer then
		say(ns.announcer.openLine(item.link, d.duration))
	end
	if ns.dispatch then
		ns.dispatch("DRAW_STARTED", d)
	end
	ns.queue.setRunState("RUNNING")
	return d
end

function host.startQueue(mode)
	local why
	if mode == "resume" then
		why = host.nextBlocker()
	else
		why = host.clearToStart()
	end
	if why then
		return nil, why
	end
	local entry = ns.queue.popFront()
	if not entry then
		return nil, "the queue is empty"
	end
	local d, reason = host.start(entry)
	if not d then
		ns.queue.pushFront(entry)
	elseif ns.sync and ns.sync.sendQueue then
		ns.sync.sendQueue(nil)
	end
	return d, reason
end

-- Queue a polite inspect for a spec-filtered draw when no fresh reading is held.
local function maybeInspect(voter)
	local d = ns.draw.current
	local insp = ns.inspect
	if not d or not d.host or #d.filter.specs == 0 or not insp or not insp.enqueue then
		return
	end
	local fresh = false
	if insp.freshActiveSpec then
		local _, isFresh = insp.freshActiveSpec(voter)
		fresh = isFresh == true
	end
	if not fresh then
		insp.enqueue(voter)
	end
end

-- Acceptance path shared by whispered/fallback DECLARE and host self-declare.
-- The declaration carries only draw and tier; eligibility is rebuilt from the
-- library facts the host holds for the voter (ns.facts snapshot + answers).
function host.accept(voter, tier, drawId)
	local d = ns.draw.current
	if not d or not d.host or d.phase ~= "open" then
		return false, "not collecting"
	end
	if drawId ~= d.id then
		return false, "stale draw id"
	end
	if not VALID_TIERS[tier] then
		return false, "unknown tier"
	end
	if not ns.isGroupMember(voter) then
		return false, "not a group member"
	end
	-- Frozen roster: a member who joined after the draw opened has no row and
	-- no vote; the refusal is private so their client frees the declaration.
	local rosterRow = d.roster and ns.voters.rowFor(d.roster, voter) or nil
	if d.roster ~= nil and rosterRow == nil then
		sendAck(voter, d.id, "not on the roster for this draw")
		return false, "not on the roster for this draw"
	end
	d.reinspected = d.reinspected or {}
	-- A repeat DECLARE while a re-inspect hold is live refreshes the stored
	-- declaration (client retry or group fallback) but keeps the ORIGINAL
	-- deadline: it is never evaluated against missing inspect data and the
	-- hold never extends.
	local existingHeld = host.heldFor(voter)
	if existingHeld and existingHeld.reinspect and existingHeld.drawId == drawId then
		host.holdDeclare(voter, {
			tier = tier,
			drawId = drawId,
			at = existingHeld.at,
			reinspect = true,
			deadline = existingHeld.deadline,
		})
		return false, "waiting for re-inspect"
	end
	-- Reconnect grace: a roster member whose presence the host has not recorded
	-- yet since they reconnected waits briefly; when the window lapses the
	-- declaration is accepted once anyway (flushHeld stamps forceAccept).
	local forced = host.forceAccept and host.forceAccept[voter] == drawId
	if forced then
		host.forceAccept[voter] = nil
	end
	if not forced and not ns.draw.respondents[voter] and not ns.sameCharacter(voter, ns.playerName()) then
		-- A repeat declaration keeps the ORIGINAL presence-hold deadline
		-- (mirroring the re-inspect branch above): it refreshes the tier but
		-- never extends the window.
		local at = ns.now()
		if
			existingHeld
			and existingHeld.drawId == drawId
			and not existingHeld.reinspect
			and not existingHeld.roster
			and existingHeld.at
		then
			at = existingHeld.at
		end
		host.holdDeclare(voter, { tier = tier, drawId = drawId, at = at })
		return false, "waiting for handshake"
	end
	-- Votes are final: a repeat declaration changes nothing; the current vote
	-- list is rebroadcast (coalesced) so a peer that missed its first vote heals.
	if d.tally[voter] or (rosterRow and rosterRow.vote ~= nil) then
		host.scheduleVote()
		return false, "already declared"
	end
	local snapshot = ns.facts and ns.facts.snapshot(voter) or nil
	local answers = ns.facts and ns.facts.answersFor(voter, d) or nil
	local insp = ns.inspect
	-- Anti-spoof closure (see drawhost_hold.shouldHoldReinspect): hold once on
	-- the bounded clock; only the deadline lapse or INSPECT_READY resolves it.
	if host.shouldHoldReinspect(d, voter, tier, snapshot) then
		d.reinspected[voter] = true
		host.holdDeclare(voter, host.reinspectHoldEntry(tier, drawId, snapshot))
		return false, "waiting for re-inspect"
	end
	-- Resolution pass after the one bounded re-inspect: a fresh reading that
	-- contradicts the claimed active spec supersedes it for this verdict, so a
	-- member who swapped while their library fact lagged is judged on the
	-- inspected spec (verified). The first pass never supersedes: a
	-- contradiction there holds for the re-inspect instead of failing outright.
	local hasCachedInspect = false
	local effectiveSnapshot = snapshot
	local supersededByInspect = false
	if insp and type(insp.freshActiveSpec) == "function" then
		local inspectedSpec, isFresh = insp.freshActiveSpec(voter)
		hasCachedInspect = isFresh == true
		local snapSpec = type(snapshot) == "table" and type(snapshot.spec) == "table" and snapshot.spec or nil
		local claimedActive = snapSpec and snapSpec.active or nil
		if
			hasCachedInspect
			and d.reinspected[voter]
			and type(snapshot) == "table"
			and snapSpec ~= nil
			and claimedActive ~= nil
			and ns.eligibility
			and type(ns.eligibility.specContradicts) == "function"
			and ns.eligibility.specContradicts(claimedActive, inspectedSpec)
		then
			local copy = {}
			for field, value in pairs(snapshot) do
				copy[field] = value
			end
			local spec = {}
			for field, value in pairs(snapSpec) do
				spec[field] = value
			end
			spec.active = inspectedSpec
			copy.spec = spec
			effectiveSnapshot = copy
			supersededByInspect = true
		end
	end
	local allowed, why, unverified, specOnly =
		ns.eligibility.hostAllows(d.filter, voter, tier, effectiveSnapshot, answers)
	if not allowed then
		if supersededByInspect and specOnly then
			-- The fresh reading refuted the claimed spec and matches no filter
			-- spec either: keep naming the contradiction, as a first-pass spoof.
			why = "reported spec contradicts inspect"
		end
		if why == "hold" then
			-- A needed fact (class, usable, recipe, spec, ...) is still unknown:
			-- hold until it lands, the tier definitely closes, or lock drops it.
			host.holdDeclare(voter, { tier = tier, drawId = drawId, at = ns.now(), roster = true })
			return false, "waiting for facts"
		end
		-- One bounded re-inspect at the front of the queue, then resolve on the
		-- fresh reading or the deadline -- never a second loop. Besides a
		-- claimed spec contradicting the cached reading, a failure on the spec
		-- rule alone also holds when a cached reading exists: the member may
		-- have swapped inside the TTL while their held fact still agrees with
		-- that reading (so nothing contradicts) and only the filter fails.
		-- With no cached reading there is nothing to re-check against, so a
		-- spec-only failure rejects at once like any other definite failure.
		if
			not d.reinspected[voter]
			and (why == "reported spec contradicts inspect" or (specOnly == true and hasCachedInspect))
		then
			d.reinspected[voter] = true
			host.holdDeclare(voter, host.reinspectHoldEntry(tier, drawId, snapshot))
			if insp and type(insp.invalidate) == "function" and type(insp.enqueueFront) == "function" then
				insp.invalidate(voter)
				insp.enqueueFront(voter)
			end
			return false, "waiting for re-inspect"
		end
		sendAck(voter, d.id, why or "ineligible tier")
		return false, why or "ineligible tier"
	end
	if effectiveSnapshot then
		ns.drawseal.recordFacts(d, voter, effectiveSnapshot)
	end
	host.dropHeld(voter)
	local stored = ns.session and ns.session.row(voter)
	local row = {
		voter = voter,
		tier = tier,
		need = rosterRow and rosterRow.need or (stored and stored.need or 0),
		unverified = unverified == true,
		order = d.order + 1,
	}
	ns.draw.addRow(row)
	if rosterRow and ns.voters then
		ns.voters.setVote(d.roster, voter, tier)
	end
	host.scheduleVote()
	ns.dispatch("DRAW_TALLY")
	return true, row
end

function host.onDeclare(sender, fields)
	if not ns.canHost() then
		return
	end
	local drawId, tier = fields[1], fields[2]
	maybeInspect(ns.canonical(sender))
	host.accept(ns.canonical(sender), tier, drawId)
end

function host.declareSelf(tier)
	local d = ns.draw.current
	if not d then
		return false, "no open draw"
	end
	return host.accept(ns.playerName(), tier, d.id)
end

local advance

-- Record the sealed roll in history BEFORE the close message goes out (design D6)
-- and stamp rollSeq/gen/time into the CLOSE record field. No-op without history.lua.
local function sealHistory(d, result, record, voterRows, closeFields)
	if not (ns.history and ns.history.recordSeal) then
		return nil
	end
	local hist = ns.history.recordSeal(d, result, record, voterRows)
	if hist then
		closeFields[4] = table.concat({
			hist.rollSeq,
			hist.gen,
			hist.time,
			record.u or 0,
			record.tiedN or 0,
			record.need or 0,
			record.greed or 0,
			record.roll or 0,
		}, "~")
	end
	return hist
end

function host.lock()
	local d = ns.draw.current
	if not d or d.phase ~= "open" then
		return false
	end
	host.clearHeld()
	host.forceAccept = {}
	d.votePending = false
	ns.draw.pruneLeavers()
	local result, record, closeFields, voterRows = ns.drawseal.resolve(d)
	if result.winner and ns.isGroupMember(result.winner) then
		local awarded, why = ns.mut.award(result.winner, result.tier, d.link)
		if not awarded then
			host.cancel("award refused: " .. tostring(why or "refused"))
			return false
		end
		d.phase, d.winner, d.winnerTier, d.ranked = "locked", result.winner, result.tier, result.ranked
		d.remaining = math.max(0, d.remaining)
		d.record = record
		sealHistory(d, result, record, voterRows, closeFields)
		broadcast("CLOSE", closeFields)
		-- The Need point (if any) already charged above; physical delivery tracking follows (handoff.add skips
		-- self-wins itself unless the drop is corpse-origin and not yet bagged to self).
		if ns.handoff and ns.handoff.add then
			ns.handoff.add({
				drawId = d.id,
				link = d.link,
				itemId = d.itemId,
				name = d.name,
				quality = d.quality,
				winner = result.winner,
				tier = result.tier,
				charged = awarded.charged,
				origin = d.origin,
				sourceGuid = d.sourceGuid,
			})
		end
		broadcast("VALIDATE", ns.mutwire.validateFields(awarded, d.id, d.link))
		if ns.announcer then
			say(ns.announcer.awardLine(d.winner, d.link, TIER_NAME[d.winnerTier], awarded.charged))
		end
		if ns.lootintake then
			ns.lootintake.drop(d.link)
		end
	else
		d.phase, d.winner, d.winnerTier, d.ranked = "locked", result.winner, result.tier, result.ranked
		d.remaining = math.max(0, d.remaining)
		d.record = record
		sealHistory(d, result, record, voterRows, closeFields)
		broadcast("CLOSE", closeFields)
		broadcast("DISMISS", { d.id })
		say("No award for " .. d.link)
	end
	if ns.dispatch then
		ns.dispatch("DRAW_LOCKED", d)
	end
	advance()
	return true
end

function advance()
	ns.draw.clear()
	-- Whether the chain had queued items at finish decides what follows: DRAW_FINISHED
	-- handlers (lootintake.flushBuffer) may fill the queue with preview drops, and those
	-- must wait for Validate & Roll instead of auto-opening as the next draw.
	local queuedBefore = ns.queue.count()
	if ns.dispatch then
		ns.dispatch("DRAW_FINISHED")
	end
	if queuedBefore == 0 then
		if ns.queue.count() == 0 then
			ns.queue.setRunState("ENDED")
		end
		return
	end
	local why, kind = host.nextBlocker()
	if why then
		if kind == "gate" then
			-- The next draw waits for its own item's facts; GATE_CHANGED
			-- resumes the chain when they land (see the listener below).
			host._waitingItem = true
			ns.queue.setRunState("RUNNING")
		else
			ns.queue.setRunState("STOPPED")
			say("Queue stopped: " .. why)
		end
		return
	end
	host.startQueue("resume")
end

local function cancelDraw(cause, nextRunState, message)
	local d = ns.draw.current
	if not d or not d.host then
		return nil, "no open draw to cancel"
	end
	host.clearHeld()
	ns.queue.pushFront({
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
	})
	broadcast("CANCEL", { d.id, cause or "interrupted" })
	if ns.sync and ns.sync.sendQueue then
		ns.sync.sendQueue(nil)
	end
	say(message or ("Draw cancelled (" .. (cause or "interrupted") .. "): " .. d.link .. " re-queued"))
	ns.draw.clear()
	ns.queue.setRunState(nextRunState)
	if ns.dispatch then
		ns.dispatch("DRAW_CANCELLED", d)
	end
	return true
end

function host.cancel(cause)
	return cancelDraw(cause, "STOPPED")
end

-- Combat interruption of an open host draw: cancel unsealed, return the item to the front
-- and arm auto-resume (WAITING_COMBAT) for a fresh 60s restart once combat clears.
function host.cancelForCombat()
	local d = ns.draw.current
	if not d or not d.host or d.phase ~= "open" then
		return nil, "no open draw to cancel"
	end
	return cancelDraw("combat", "WAITING_COMBAT", "Draw paused for combat; will restart at 60s when combat clears")
end

function host.cancelIfOpen()
	local d = ns.draw.current
	if not d or not d.host or d.phase ~= "open" then
		return false
	end
	return host.cancelForCombat() == true
end

-- Manual escape from combat auto-resume: WAITING_COMBAT drops to STOPPED so no draw
-- restarts automatically when combat clears. Returns true only on that transition.
function host.stopAutoResume()
	if not ns.canHost() then
		return false
	end
	if ns.queue.runState() ~= "WAITING_COMBAT" then
		return false
	end
	ns.queue.setRunState("STOPPED")
	return true
end

function host.checkRoster()
	local d = ns.draw.current
	if not d or not d.host or d.phase ~= "open" then
		return
	end
	-- Refresh frozen-roster flags without cancelling: leavers keep a void row,
	-- disconnected members keep theirs until the timer, and a flag change goes
	-- out with the next coalesced vote list. Only a roster with nobody left in
	-- the group (or a roster-less draw with no respondents) cancels. The
	-- roster-less branch is kept deliberately, mirroring draw.allDeclared:
	-- draw.open's freeze is pcall-guarded, so a freeze-failed host draw has
	-- no roster and this keeps its no-respondents cancel defined.
	if ns.draw.pruneLeavers() then
		host.scheduleVote()
	end
	if d.roster ~= nil then
		local anyLeft = false
		for _, row in ipairs(d.roster) do
			if row.flag ~= "leaver" then
				anyLeft = true
				break
			end
		end
		if not anyLeft and #d.roster > 0 then
			host.cancel("no voters remain")
		end
	elseif #ns.draw.respondentNames() == 0 then
		host.cancel("no respondents remain")
	end
end

ns.msgHandlers.DECLARE = host.onDeclare

ns.on("GROUP_ROSTER_UPDATE", function()
	host.flushHeld()
	host.checkRoster()
end)

-- A chain waiting on the next item's facts resumes itself when the gate
-- verdict moves and the data check now passes.
ns.on("GATE_CHANGED", function()
	if not host._waitingItem or ns.draw.current or ns.queue.count() == 0 then
		return
	end
	if ns.queue.runState() ~= "RUNNING" or not ns.canHost() then
		return
	end
	local why, kind = host.nextBlocker()
	if why then
		if kind ~= "gate" then
			host._waitingItem = false
			ns.queue.setRunState("STOPPED")
			say("Queue stopped: " .. why)
		end
		return
	end
	host._waitingItem = false
	host.startQueue("resume")
end)
