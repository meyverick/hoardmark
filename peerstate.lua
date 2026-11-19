-- peerstate.lua -- the client side of a draw: presence handshake, the host's START/STATE/CLOSE/
-- VALIDATE/DISMISS/REROLL traffic, declare-once, and Locking reconvergence. Peers never elect.

local ns = _G.Hoardmark

local peer = { HELLO_DEBOUNCE = 1.0, ANSWER_WINDOW = 3, DECLARE_WAIT = 5 }
ns.peerstate = peer

local helloDue = nil
local lastRequest = -1000
local lastAnswer = -1000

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
	local d = ns.draw.open(parsed)
	d.host = false
	d.suppressed = parsed.suppressed
	d.suppressedList = parsed.suppressed
	for _, row in ipairs(parsed.rows) do
		ns.draw.addRow(row)
	end
	local me = ns.playerName()
	if me and d.tally[me] then
		d.myTier = d.tally[me].tier
	end
	d.winner, d.winnerTier = parsed.winner, parsed.winnerTier
	if ns.dispatch then
		ns.dispatch("DRAW_SYNCED", d)
	end
end

local function matches(drawId)
	local d = ns.draw.current
	return d ~= nil and not d.host and d.id == drawId
end

function peer.onTally(_, fields)
	local d = ns.draw.current
	if not d or d.id ~= fields[1] then
		return
	end
	for _, row in ipairs(ns.readTally(fields).rows) do
		ns.draw.addRow(row)
	end
	ns.dispatch("DRAW_TALLY")
end

function peer.onClose(_, fields)
	if not matches(fields[1]) then
		return
	end
	local d = ns.draw.current
	d.tally, d.order = {}, 0
	for index = 4, #fields do
		local voter, tier, roll, order = fields[index]:match("^(.-)~(%a)~(%d+)~(%d+)$")
		if voter then
			ns.draw.addRow({
				voter = ns.unescapeField(voter),
				tier = tier,
				roll = tonumber(roll),
				order = tonumber(order),
			})
		end
	end
	d.phase = "locked"
	d.winner = fields[2] ~= "" and fields[2] or nil
	d.winnerTier = fields[3] ~= "" and fields[3] or nil
	if d.myTier and not d.tally[ns.playerName() or ""] then
		d.myTier, d.declaredAt = nil, nil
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
-- Peers clear and stay stopped; the ML restarts via Start once all clear.
function peer.onCancel(_, fields)
	if matches(fields[1]) then
		ns.draw.clear()
		if ns.dispatch then
			ns.dispatch("DRAW_CANCELLED")
		end
	end
end

ns.msgHandlers.CANCEL = peer.onCancel

-- REROLL retired: no host sends it. Kept as a tolerant drop so mixed-version groups
-- never break on a stale sender; the draw simply stays as it is.
function peer.onReroll(_, _)
	return
end

-- Declare once per tier and draw id. The host runs the acceptance path locally; peers send DECLARE.
function peer.declare(tier)
	local d = ns.draw.current
	if not d or d.phase ~= "open" then
		return false, "the draw is not collecting"
	end
	if d.myTier then
		return false, "you already declared"
	end
	-- The filter is checked against this client's own facts, host included. Roll and Pass are
	-- always open; Pass counts toward unanimity but never wins.
	local tiers, reasons = ns.eligibility.tiers(d.filter, ns.eligibilityFacts.read(), d.itemId, d.phase ~= "open")
	if tier ~= "X" and not tiers[tier] then
		return false, reasons[tier] or "that tier is unavailable"
	end
	if d.host then
		local ok, why = ns.drawhost.declareSelf(tier)
		if ok then
			d.myTier = tier
		end
		return ok, why
	end
	d.myTier = tier
	d.declaredAt = ns.now()
	local text = ns.encode("DECLARE", { d.id, tier })
	if text then
		ns.tx.enqueue(ns.tx.LANE_CONTROL, text)
	end
	return true
end

-- Locking: a peer stuck past the wait asks for the state, rate-limited.
-- Unconfirmed declare: no tally row past DECLARE_WAIT frees the voter to retry.
function peer.tick()
	local now = ns.now()
	if helloDue and now >= helloDue then
		helloDue = nil
		peer.sendHello()
	end
	local d = ns.draw.current
	if d and d.myTier and not d.host and d.phase == "open" and d.declaredAt then
		if now - d.declaredAt >= peer.DECLARE_WAIT and not d.tally[ns.playerName() or ""] then
			d.myTier, d.declaredAt = nil, nil
			ns.print("your declaration was not confirmed; declare again")
			if ns.dispatch then
				ns.dispatch("DRAW_DECLINE", d)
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
ns.msgHandlers.TALLY = peer.onTally
ns.msgHandlers.CLOSE = peer.onClose
ns.msgHandlers.VALIDATE = peer.onValidate
ns.msgHandlers.DISMISS = peer.onDismiss
ns.msgHandlers.REROLL = peer.onReroll

ns.on("GROUP_ROSTER_UPDATE", peer.onRosterUpdate)
ns.on("PLAYER_ENTERING_WORLD", peer.onRosterUpdate)
