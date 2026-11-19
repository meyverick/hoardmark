-- peerstate.lua -- client side of a draw: presence handshake, private FACTS replies, whispered
-- DECLARE with ACK confirmation and one group-channel fallback after DECLARE_WAIT, CLOSE audit
-- parsing, VALIDATE/DISMISS/CANCEL handling, and Locking reconvergence. Peers never elect.

local ns = _G.Hoardmark

local peer = { HELLO_DEBOUNCE = 1.0, ANSWER_WINDOW = 3, DECLARE_WAIT = 5 }
ns.peerstate = peer

local helloDue = nil
local lastRequest = -1000
local lastAnswer = -1000

-- Any valid Hoardmark message from a current group member proves presence.
function peer.markPresent(name)
	if type(name) == "string" and name ~= "" and ns.draw then
		ns.draw.respondents[name] = true
	end
end

-- HELLO: presence plus the highest epoch seen, debounced and coalesced per roster burst.
function peer.onRosterUpdate()
	if helloDue == nil then
		helloDue = ns.now() + peer.HELLO_DEBOUNCE
	end
end

function peer.sendHello()
	local text = ns.encode("HELLO", { ns.session.epoch() })
	if text then
		ns.tx.enqueue(ns.tx.LANE_CONTROL, text)
	end
	ns.draw.respondents[ns.playerName() or ""] = true
end

function peer.onHello(sender, fields)
	sender = ns.canonical(sender)
	ns.draw.respondents[sender] = true
	ns.session.noteClaim(tonumber(fields[1]), ns.isHostSender(sender))
	if ns.drawhost and ns.drawhost.flushHeld then
		ns.drawhost.flushHeld()
	end
	-- A late joiner mid-draw gets the open draw from the host, coalesced per window.
	if ns.canHost() then
		peer.answerState(sender, nil)
	end
end

-- Host: broadcast the STATE snapshot once per coalescing window.
function peer.answerState(sender, nonce)
	if not ns.canHost() then
		return false
	end
	if sender and not ns.tx.allowRequest(sender) then
		return false
	end
	local now = ns.now()
	if now - lastAnswer < peer.ANSWER_WINDOW then
		return false
	end
	lastAnswer = now
	local d = ns.draw.current
	if d and d.host then
		local messages = ns.chunk("STATE", ns.newNonce(), ns.draw.fields(nonce))
		if messages then
			ns.tx.enqueueAll(ns.tx.LANE_LOGS, messages)
		end
	end
	ns.sync.sendStandings(nonce)
	return true
end

function peer.onReqState(sender, fields)
	peer.answerState(ns.canonical(sender), fields[1])
end

-- Build and whisper FACTS to the host (or record locally when host). Deduplicates identical sends.
function peer.sendFacts(d, force)
	d = d or ns.draw.current
	if not d or d.phase ~= "open" then
		return false
	end
	if not ns.eligibilityFacts or not ns.eligibilityFacts.snapshot then
		return false
	end
	local set = ns.eligibilityFacts.snapshot(d.filter, d.itemId)
	local encoded = ns.factsWire and ns.factsWire.encode(set)
	if not encoded then
		return false
	end
	local sig = table.concat(encoded, "|")
	if not force and d.lastFactsSig == sig then
		return false
	end
	d.lastFactsSig = sig
	if d.host then
		if ns.drawhost and ns.drawhost.recordOwnFacts then
			ns.drawhost.recordOwnFacts(d)
		end
		return true
	end
	local hostName = ns.hostTarget and ns.hostTarget() or ns.masterLooterName()
	if not hostName then
		return false
	end
	local fields = { d.id }
	for _, value in ipairs(encoded) do
		fields[#fields + 1] = value
	end
	local text = ns.encode("FACTS", fields)
	if not text then
		return false
	end
	ns.tx.enqueue(ns.tx.LANE_VOTE, text, hostName)
	return true
end

-- Peer: apply a host snapshot (START or STATE). Stale-host epochs are dropped.
local function applySnapshot(_, fields)
	local parsed = ns.draw.fromFields(fields)
	if not parsed then
		return
	end
	-- A STATE answering our own recovery solicitation is a replica of the old host's draw.
	if ns.recovery and (fields[1] or "") ~= "" and ns.solicitedValid(fields[1]) then
		ns.recovery.collectDraw(parsed)
		return
	end
	if parsed.epoch < ns.session.epoch() then
		return
	end
	ns.session.adoptEpoch(parsed.epoch)
	local current = ns.draw.current
	if current and current.host then
		return
	end
	local sameDraw = current and current.id == parsed.id
	local prevMyTier = sameDraw and current.myTier or nil
	local prevPending = sameDraw and current.pendingTier or nil
	local prevDeclaredAt = sameDraw and current.declaredAt or nil
	local prevResent = sameDraw and current.resentGroup or nil
	local prevDeclareText = sameDraw and current.pendingDeclareText or nil
	local prevFactsSig = sameDraw and current.lastFactsSig or nil
	local prevStartSeq = sameDraw and current.startSeq or nil
	local d = ns.draw.open(parsed)
	d.host = false
	d.suppressed = parsed.suppressed
	d.suppressedList = parsed.suppressed
	for _, row in ipairs(parsed.rows) do
		ns.draw.addRow(row)
	end
	d.myTier = prevMyTier
	d.pendingTier = prevPending
	d.declaredAt = prevDeclaredAt
	d.resentGroup = prevResent
	d.pendingDeclareText = prevDeclareText
	d.lastFactsSig = prevFactsSig
	d.startSeq = prevStartSeq ~= nil and prevStartSeq or (ns.session and ns.session.seq() or 0)
	local me = ns.playerName()
	if me and d.tally[me] then
		d.myTier = d.tally[me].tier
	end
	d.winner, d.winnerTier = parsed.winner, parsed.winnerTier
	if d.phase == "open" then
		peer.sendFacts(d)
	end
	if ns.dispatch then
		ns.dispatch("DRAW_SYNCED", d)
	end
end

local function matches(drawId)
	local d = ns.draw.current
	return d ~= nil and not d.host and d.id == drawId
end

-- Private ACK from the host confirming acceptance or naming the rejection reason.
function peer.onAck(_, fields)
	if not matches(fields[1]) then
		return
	end
	local d = ns.draw.current
	local accepted = fields[2] == "1"
	local reason = fields[3] or ""
	if accepted then
		d.myTier = d.pendingTier or d.myTier
		d.pendingTier, d.declaredAt, d.resentGroup, d.pendingDeclareText, d.ackError = nil, nil, nil, nil, nil
		if ns.dispatch then
			ns.dispatch("DRAW_ACK", d)
			ns.dispatch("VOTE_CAST", d.myTier)
		end
	else
		d.myTier, d.pendingTier, d.declaredAt, d.resentGroup, d.pendingDeclareText = nil, nil, nil, nil, nil
		d.ackError = reason ~= "" and reason or "declaration rejected"
		ns.print("declaration rejected: " .. d.ackError)
		if ns.dispatch then
			ns.dispatch("DRAW_DECLINE", d, d.ackError)
		end
	end
end

function peer.onClose(_, fields)
	if not matches(fields[1]) then
		return
	end
	local d = ns.draw.current
	d.tally, d.order = {}, 0
	for index = 10, #fields do
		local row = ns.draw.decodeRow(fields[index], index - 9)
		if row then
			ns.draw.addRow(row)
		end
	end
	d.phase = "locked"
	d.winner = fields[2] ~= "" and fields[2] or nil
	d.winnerTier = fields[3] ~= "" and fields[3] or nil
	d.record = {
		u = tonumber(fields[4]) or 0,
		S = tonumber(fields[5]) or 0,
		eligible = tonumber(fields[6]) or 0,
		claimants = tonumber(fields[7]) or 0,
		price = tonumber(fields[8]) or 0,
		itemLevel = tonumber(fields[9]) or 0,
	}
	if ns.audit and ns.audit.check and not d.audited then
		d.audited = true
		local complete = ns.session ~= nil and not ns.session.isPartial()
		local diffs = ns.audit.check(d, complete)
		if #diffs > 0 then
			ns.print("audit mismatch on " .. tostring(d.link or d.id) .. ": " .. table.concat(diffs, "; "))
			if ns.dispatch then
				ns.dispatch("DRAW_AUDIT_MISMATCH", d, diffs)
			end
		end
	end
	local hadVote = d.myTier ~= nil or d.pendingTier ~= nil
	d.pendingTier, d.declaredAt, d.resentGroup, d.pendingDeclareText = nil, nil, nil, nil
	if hadVote and not d.tally[ns.playerName() or ""] then
		d.myTier = nil
		ns.print("your declaration was not accepted; declare again on the next draw")
		if ns.dispatch then
			ns.dispatch("DRAW_DECLINE", d)
		end
	end
	if ns.dispatch then
		ns.dispatch("DRAW_LOCKED", d)
	end
end

function peer.onValidate(sender, fields)
	ns.mutwire.onValidate(sender, fields)
	if matches(fields[1]) then
		ns.draw.clear()
		if ns.dispatch then
			ns.dispatch("DRAW_FINISHED")
		end
	end
end

function peer.onDismiss(_, fields)
	if matches(fields[1]) then
		ns.draw.clear()
		if ns.dispatch then
			ns.dispatch("DRAW_FINISHED")
		end
	end
end

-- CANCEL: the host aborted the open draw unsealed and re-queued its item at head.
function peer.onCancel(_, fields)
	if matches(fields[1]) then
		ns.draw.clear()
		if ns.dispatch then
			ns.dispatch("DRAW_CANCELLED")
		end
	end
end

ns.msgHandlers.CANCEL = peer.onCancel

-- REROLL retired: kept as a tolerant drop.
function peer.onReroll(_, _)
	return
end

-- Declare once per draw id. The host runs the acceptance path locally; peers whisper DECLARE
-- carrying the fresh fact set and wait for ACK to confirm myTier.
function peer.declare(tier)
	local d = ns.draw.current
	if not d or d.phase ~= "open" then
		return false, "the draw is not collecting"
	end
	if d.myTier or d.pendingTier then
		return false, "you already declared"
	end
	local raw = ns.eligibilityFacts.read(d.itemId)
	local tiers, reasons = ns.eligibility.tiers(d.filter, raw, d.itemId, d.phase ~= "open")
	if tier ~= "X" and not tiers[tier] then
		return false, reasons[tier] or "that tier is unavailable"
	end
	local set = ns.eligibilityFacts.snapshot(d.filter, d.itemId, raw)
	if d.host then
		local ok, why = ns.drawhost.declareSelf(tier, set)
		if ok then
			d.myTier = tier
		end
		return ok, why
	end
	local encoded, why = ns.factsWire.encode(set)
	if not encoded then
		return false, why or "facts over budget"
	end
	local fields = { d.id, tier }
	for _, value in ipairs(encoded) do
		fields[#fields + 1] = value
	end
	local text, encodeErr = ns.encode("DECLARE", fields)
	if not text then
		return false, encodeErr or "declare over budget"
	end
	local hostName = ns.hostTarget and ns.hostTarget() or ns.masterLooterName()
	d.pendingTier = tier
	d.declaredAt = ns.now()
	d.resentGroup = hostName == nil
	d.pendingDeclareText = text
	ns.tx.enqueue(ns.tx.LANE_VOTE, text, hostName)
	return true
end

-- Locking: a peer stuck past the wait asks for the state, rate-limited.
-- Unacknowledged declare: resend ONCE on the group channel after DECLARE_WAIT, then free if still unconfirmed.
function peer.tick()
	local now = ns.now()
	if helloDue and now >= helloDue then
		helloDue = nil
		peer.sendHello()
	end
	local d = ns.draw.current
	if d and not d.host and d.phase == "open" and d.pendingTier and not d.myTier and d.declaredAt then
		if now - d.declaredAt >= peer.DECLARE_WAIT then
			if not d.resentGroup and d.pendingDeclareText then
				d.resentGroup = true
				d.declaredAt = now
				ns.tx.enqueue(ns.tx.LANE_VOTE, d.pendingDeclareText)
			else
				d.pendingTier, d.declaredAt, d.resentGroup, d.pendingDeclareText = nil, nil, nil, nil
				ns.print("your declaration was not confirmed; declare again")
				if ns.dispatch then
					ns.dispatch("DRAW_DECLINE", d)
				end
			end
		end
	end
	if d and not d.host and d.phase == "locking" and now - (d.lockingSince or now) >= ns.draw.LOCKING_WAIT then
		if now - lastRequest >= ns.draw.REQSTATE_INTERVAL then
			lastRequest = now
			local text = ns.encode("REQSTATE", { ns.newNonce() })
			if text then
				ns.tx.enqueue(ns.tx.LANE_CONTROL, text)
			end
		end
	end
end

function peer.reset()
	helloDue, lastRequest, lastAnswer = nil, -1000, -1000
end

ns.msgHandlers.HELLO = peer.onHello
ns.msgHandlers.REQSTATE = peer.onReqState
ns.msgHandlers.START = applySnapshot
ns.msgHandlers.STATE = applySnapshot
ns.msgHandlers.ACK = peer.onAck
ns.msgHandlers.CLOSE = peer.onClose
ns.msgHandlers.VALIDATE = peer.onValidate
ns.msgHandlers.DISMISS = peer.onDismiss
ns.msgHandlers.REROLL = peer.onReroll

ns.on("GROUP_ROSTER_UPDATE", peer.onRosterUpdate)
ns.on("PLAYER_ENTERING_WORLD", peer.onRosterUpdate)
