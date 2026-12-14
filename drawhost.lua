-- drawhost.lua -- the Master Looter's draw lifecycle: start, receive FACTS, accept whispered
-- declarations with private ACK, lock via drawseal, validate, cancel, and advance the queue.
-- Only the host elects; peers display CLOSE.

local ns = _G.Hoardmark

local host = ns.drawhost or {}
ns.drawhost = host

local VALID_TIERS = { N = true, G = true, R = true, X = true }
local TIER_NAME = { N = "Need", G = "Greed", R = "Roll", X = "Pass" }
host.TIER_NAME = TIER_NAME

local flushWait = 0

-- True when a respondent's latest facts still carry an unknown the filter needs:
-- spec/second spec, professions, recipe knowledge, collectible/can-use, or the
-- equipment owned level. Roster class/level are host-readable, so they never nudge.
local function factsNeedNudge(d, set)
	if type(set) ~= "table" then
		return true
	end
	local filter = d.filter
	if #filter.specs > 0 and (set.specName == nil or set.secondSpec == nil) then
		return true
	end
	if #filter.professions > 0 and set.professions == nil then
		return true
	end
	if filter.recipe and set.knowsRecipe == nil then
		return true
	end
	if filter.collect == "wear" and set.canUse == nil then
		return true
	end
	if filter.collect and filter.collect ~= "wear" and set.ownsCollectible == nil then
		return true
	end
	if set.ownedLevel == nil and ns.drawseal.itemHasSlot(d) then
		return true
	end
	return false
end

-- At most one host REQFACTS nudge per open draw, after DECLARE_WAIT (5s), when an
-- online respondent still lacks facts or carries a needed unknown.
local function maybeReqFacts(d)
	if d.factsNudged or d.openedAt == nil then
		return
	end
	local wait = ns.peerstate and ns.peerstate.DECLARE_WAIT or 5
	if ns.now() - d.openedAt < wait then
		return
	end
	for _, name in ipairs(ns.draw.respondentNames()) do
		if not ns.sameCharacter(name, ns.playerName()) then
			local slot = d.facts[name]
			if not slot or factsNeedNudge(d, slot.latest) then
				local text = ns.encode("REQFACTS", { d.id })
				if text then
					d.factsNudged = true
					ns.tx.enqueue(ns.tx.LANE_CONTROL, text)
				end
				return
			end
		end
	end
end

function host.tick(elapsed)
	flushWait = flushWait + elapsed
	if flushWait >= 0.5 then
		flushWait = 0
		host.flushHeld()
		local d = ns.draw.current
		if d and d.host and d.phase == "open" then
			maybeReqFacts(d)
		end
	end
end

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

local function sendAck(voter, drawId, accepted, reason)
	if ns.sameCharacter(voter, ns.playerName()) then
		return
	end
	local text = ns.encode("ACK", { drawId, accepted and "1" or "0", reason or "" })
	if text then
		ns.tx.enqueue(ns.tx.LANE_VOTE, text, voter)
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
	-- Offline members never block starting: they are excluded from respondent
	-- counts and quorum instead (draw.respondentNames).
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
	return host.clearUnits()
end

-- Record the host's own local facts for the open draw without sending a whisper.
function host.recordOwnFacts(d)
	d = d or ns.draw.current
	if not d or not d.host or d.phase ~= "open" then
		return
	end
	local me = ns.playerName()
	if not me or not ns.eligibilityFacts or not ns.eligibilityFacts.snapshot then
		return
	end
	ns.drawseal.recordFacts(d, me, ns.eligibilityFacts.snapshot(d.filter, d.itemId))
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
	if ns.announcer then
		say(ns.announcer.openLine(item.link, d.duration))
	end
	if ns.dispatch then
		ns.dispatch("DRAW_STARTED", d)
	end
	ns.queue.setRunState("RUNNING")
	return d
end

function host.startQueue()
	local why = host.clearToStart()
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

-- FACTS reply from a peer: store latest facts (freezing the first known ownedLevel).
function host.onFacts(sender, fields)
	if not ns.canHost() then
		return
	end
	local d = ns.draw.current
	if not d or not d.host or d.phase ~= "open" or fields[1] ~= d.id then
		return
	end
	local voter = ns.canonical(sender)
	if not voter or not ns.isGroupMember(voter) then
		return
	end
	local set = ns.factsWire.decode(fields, 2)
	if not set then
		return
	end
	ns.drawseal.recordFacts(d, voter, set)
	if ns.profile and ns.profile.recordFromFacts then
		ns.profile.recordFromFacts(voter, set)
	end
	host.invalidateIfContradicts(voter, set.specName)
	maybeInspect(voter)
	host.flushHeld()
end

-- Acceptance path shared by whispered/fallback DECLARE and host self-declare.
function host.accept(voter, tier, drawId, factSet)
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
		return false, "not a handshake respondent"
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
			facts = factSet or existingHeld.facts,
			at = existingHeld.at,
			reinspect = true,
			deadline = existingHeld.deadline,
		})
		return false, "waiting for re-inspect"
	end
	if not ns.draw.respondents[voter] then
		host.holdDeclare(voter, { tier = tier, drawId = drawId, facts = factSet, at = ns.now() })
		return false, "waiting for handshake"
	end
	if d.tally[voter] then
		sendAck(voter, d.id, true, d.tally[voter].tier)
		return false, "already declared"
	end
	local effectiveFacts = factSet or (d.facts[voter] and d.facts[voter].latest) or nil
	local insp = ns.inspect
	-- Anti-spoof closure (see drawhost_hold.shouldHoldReinspect): hold once on
	-- the bounded clock; only the deadline lapse or INSPECT_READY resolves it.
	if host.shouldHoldReinspect(d, voter, tier, effectiveFacts) then
		d.reinspected[voter] = true
		host.holdDeclare(voter, host.reinspectHoldEntry(tier, drawId, factSet))
		return false, "waiting for re-inspect"
	end
	local allowed, why, unverified = ns.eligibility.hostAllows(d.filter, voter, tier, effectiveFacts, d.itemId)
	if not allowed then
		if why == "hold" then
			host.holdDeclare(voter, { tier = tier, drawId = drawId, facts = factSet, at = ns.now(), roster = true })
			return false, "waiting for roster"
		end
		if why == "reported spec contradicts inspect" and not d.reinspected[voter] then
			-- One bounded re-inspect at the front of the queue, then resolve on
			-- the fresh reading or the deadline -- never a second loop.
			d.reinspected[voter] = true
			host.holdDeclare(voter, host.reinspectHoldEntry(tier, drawId, factSet))
			if insp and type(insp.invalidate) == "function" and type(insp.enqueueFront) == "function" then
				insp.invalidate(voter)
				insp.enqueueFront(voter)
			end
			return false, "waiting for re-inspect"
		end
		sendAck(voter, d.id, false, why or "ineligible tier")
		return false, why or "ineligible tier"
	end
	if factSet then
		ns.drawseal.recordFacts(d, voter, factSet)
		if ns.profile and ns.profile.recordFromFacts then
			ns.profile.recordFromFacts(voter, factSet)
		end
	end
	if tier == ns.TIER.NEED and ns.drawseal.itemHasSlot(d) and ns.drawseal.ownedFor(d, voter) == nil then
		host.holdDeclare(voter, { tier = tier, drawId = drawId, at = ns.now(), lockHold = true })
		return false, "waiting for owned level"
	end
	host.dropHeld(voter)
	local row = {
		voter = voter,
		tier = tier,
		tickets = ns.election.ticketsFor(voter, tier),
		owned = ns.drawseal.ownedFor(d, voter),
		unverified = unverified == true,
		order = d.order + 1,
	}
	ns.draw.addRow(row)
	sendAck(voter, d.id, true, row.tier)
	ns.dispatch("DRAW_TALLY")
	return true, row
end

function host.onDeclare(sender, fields)
	if not ns.canHost() then
		return
	end
	local drawId, tier = fields[1], fields[2]
	local factSet = nil
	if #fields >= 2 + ns.factsWire.MIN_FIELD_COUNT then
		local decoded = ns.factsWire.decode(fields, 3)
		if not decoded then
			return
		end
		factSet = decoded
	end
	maybeInspect(ns.canonical(sender))
	host.accept(ns.canonical(sender), tier, drawId, factSet)
end

function host.declareSelf(tier, factSet)
	local d = ns.draw.current
	if not d then
		return false, "no open draw"
	end
	local set = factSet or (ns.eligibilityFacts and ns.eligibilityFacts.snapshot(d.filter, d.itemId))
	return host.accept(ns.playerName(), tier, d.id, set)
end

local advance

function host.lock()
	local d = ns.draw.current
	if not d or d.phase ~= "open" then
		return false
	end
	host.clearHeld()
	ns.draw.pruneLeavers()
	local result, record, closeFields = ns.drawseal.resolve(d)
	if result.winner and ns.isGroupMember(result.winner) then
		local awarded, why = ns.mut.award(result.winner, result.tier, record.price, d.link)
		if not awarded then
			host.cancel("award refused: " .. tostring(why or "refused"))
			return false
		end
		d.phase, d.winner, d.winnerTier, d.ranked = "locked", result.winner, result.tier, result.ranked
		d.remaining = math.max(0, d.remaining)
		d.record = record
		broadcast("CLOSE", closeFields)
		-- IP already charged above; physical delivery tracking follows (handoff.add skips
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
	local why = host.clearToStart()
	if why then
		ns.queue.setRunState("STOPPED")
		say("Queue stopped: " .. why)
		return
	end
	host.startQueue()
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
	-- Leavers and offline respondents prune without cancelling; remaining online
	-- respondents finish the draw and quorum recounts over them. Only losing every
	-- online respondent keeps today's cancel semantics (requeue + DRAW_CANCELLED).
	ns.draw.pruneLeavers()
	if #ns.draw.respondentNames() == 0 then
		host.cancel("no respondents remain")
	end
end

ns.msgHandlers.FACTS = host.onFacts
ns.msgHandlers.DECLARE = host.onDeclare

ns.on("GROUP_ROSTER_UPDATE", function()
	host.flushHeld()
	host.checkRoster()
end)
