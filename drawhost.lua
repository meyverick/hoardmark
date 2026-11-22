-- drawhost.lua -- the Master Looter's draw lifecycle: start, receive FACTS, accept whispered
-- declarations with private ACK, lock via drawseal, validate, cancel, and advance the queue.
-- Only the host elects; peers display CLOSE.

local ns = _G.Hoardmark

local host = {}
ns.drawhost = host

local VALID_TIERS = { N = true, G = true, R = true, X = true }
local TIER_NAME = { N = "Need", G = "Greed", R = "Roll", X = "Pass" }
host.TIER_NAME = TIER_NAME

-- Declarations that arrive before the voter's HELLO or while roster class is unreadable.
host.HOLD_WINDOW = 2.5
local heldDeclares = {}

function host.flushHeld()
	local d = ns.draw.current
	local now = ns.now()
	local due = {}
	for voter, held in pairs(heldDeclares) do
		local live = d ~= nil and d.host and d.phase == "open" and held.drawId == d.id
		local keepUntilLock = held.roster or held.lockHold
		local expired = not live or (not keepUntilLock and now - held.at >= host.HOLD_WINDOW)
		if expired then
			heldDeclares[voter] = nil
		elseif keepUntilLock or ns.draw.respondents[voter] then
			due[#due + 1] = voter
		end
	end
	for _, voter in ipairs(due) do
		local held = heldDeclares[voter]
		heldDeclares[voter] = nil
		host.accept(voter, held.tier, held.drawId, held.facts)
	end
end

local flushWait = 0
function host.tick(elapsed)
	flushWait = flushWait + elapsed
	if flushWait >= 0.5 then
		flushWait = 0
		host.flushHeld()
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
	local offline = {}
	local me = ns.playerName()
	if me and _G.UnitIsConnected and UnitIsConnected("player") == false then
		offline[#offline + 1] = me
	end
	for _, member in ipairs(ns.roster()) do
		if member.name ~= me and _G.UnitIsConnected and UnitIsConnected(member.token) == false then
			offline[#offline + 1] = member.name
		end
	end
	if #offline > 0 then
		return "waiting on offline: " .. table.concat(offline, ", ")
	end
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
	if not ns.draw.respondents[voter] then
		heldDeclares[voter] = { tier = tier, drawId = drawId, facts = factSet, at = ns.now() }
		return false, "waiting for handshake"
	end
	if d.tally[voter] then
		sendAck(voter, d.id, true, d.tally[voter].tier)
		return false, "already declared"
	end
	local effectiveFacts = factSet or (d.facts[voter] and d.facts[voter].latest) or nil
	local allowed, why, unverified = ns.eligibility.hostAllows(d.filter, voter, tier, effectiveFacts, d.itemId)
	if not allowed then
		if why == "hold" then
			heldDeclares[voter] = { tier = tier, drawId = drawId, facts = factSet, at = ns.now(), roster = true }
			return false, "waiting for roster"
		end
		sendAck(voter, d.id, false, why or "ineligible tier")
		return false, why or "ineligible tier"
	end
	if factSet then
		ns.drawseal.recordFacts(d, voter, factSet)
	end
	if tier == ns.TIER.NEED and ns.drawseal.itemHasSlot(d) and ns.drawseal.ownedFor(d, voter) == nil then
		heldDeclares[voter] = { tier = tier, drawId = drawId, at = ns.now(), lockHold = true }
		return false, "waiting for owned level"
	end
	heldDeclares[voter] = nil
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
	if #fields >= 2 + ns.factsWire.FIELD_COUNT then
		local decoded = ns.factsWire.decode(fields, 3)
		if not decoded then
			return
		end
		factSet = decoded
	end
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
	heldDeclares = {}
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
	if ns.dispatch then
		ns.dispatch("DRAW_FINISHED")
	end
	if ns.queue.count() == 0 then
		ns.queue.setRunState("ENDED")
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

function host.cancel(cause)
	local d = ns.draw.current
	if not d or not d.host then
		return nil, "no open draw to cancel"
	end
	heldDeclares = {}
	ns.queue.pushFront({
		link = d.link,
		itemId = d.itemId,
		name = d.name,
		quality = d.quality,
		itemLevel = d.itemLevel,
		requiredLevel = d.requiredLevel,
		filter = ns.filter.copy(d.filter),
		note = d.note,
	})
	broadcast("CANCEL", { d.id, cause or "interrupted" })
	if ns.sync and ns.sync.sendQueue then
		ns.sync.sendQueue(nil)
	end
	say("Draw cancelled (" .. (cause or "interrupted") .. "): " .. d.link .. " re-queued")
	ns.draw.clear()
	ns.queue.setRunState("STOPPED")
	if ns.dispatch then
		ns.dispatch("DRAW_CANCELLED", d)
	end
	return true
end

function host.cancelIfOpen()
	local d = ns.draw.current
	if not d or not d.host or d.phase ~= "open" then
		return false
	end
	local flagged = ns.combat and ns.combat.flagged or {}
	local cause = #flagged > 0 and ("combat: " .. table.concat(flagged, ", ")) or "combat"
	host.cancel(cause)
	return true
end

function host.checkRoster()
	local d = ns.draw.current
	if not d or not d.host or d.phase ~= "open" then
		return
	end
	local gone = {}
	for name in pairs(ns.draw.respondents) do
		local token = ns.senderToken(name)
		if not ns.isGroupMember(name) then
			gone[#gone + 1] = name .. " left"
		elseif token and _G.UnitIsConnected and UnitIsConnected(token) == false then
			gone[#gone + 1] = name .. " offline"
		end
	end
	if #gone > 0 then
		host.cancel(table.concat(gone, ", "))
	end
end

ns.msgHandlers.FACTS = host.onFacts
ns.msgHandlers.DECLARE = host.onDeclare

ns.on("GROUP_ROSTER_UPDATE", function()
	host.flushHeld()
	host.checkRoster()
end)
