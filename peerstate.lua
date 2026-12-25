-- peerstate.lua -- client side of a draw: presence handshake, whispered DECLARE
-- (draw and tier only; eligibility is judged from library facts), the frozen ROSTER
-- applied only when this client has a row, public VOTE lists applied by rising
-- revision (myTier confirms from the vote list, never an ACK), private rejection
-- ACKs freeing a re-declare, CLOSE audit parsing across recent draws,
-- VALIDATE/DISMISS/CANCEL handling, and Locking reconvergence. Peers never elect.
-- Live-card data (task 6.1): ns.draw.current.roster (nil while loading / no row),
-- roster row .vote/.flag, draw.voteRevision, events DRAW_ROSTER and DRAW_VOTES
-- (DRAW_TALLY fires alongside both for the strip).

local ns = _G.Hoardmark

local peer = { HELLO_DEBOUNCE = 1.0, ANSWER_WINDOW = 3, DECLARE_WAIT = 5, MAX_RECENT = 4 }
ns.peerstate = peer

local helloDue = nil
local lastRequest = -1000
local lastAnswer = -1000
local pendingStateDue = nil
local pendingStateNonce = nil
local pendingStateSender = nil
local pendingRoster = nil -- { id, epoch, rows } arrived before its START/STATE
local pendingVote = nil -- { id, epoch, revision, chars } arrived before roster/current
local recentDraws = {}
local recentOrder = {}

local function rememberDraw(d)
	if not d or d.host or d.audited or not d.id then
		return
	end
	if not recentDraws[d.id] then
		recentOrder[#recentOrder + 1] = d.id
		while #recentOrder > peer.MAX_RECENT do
			local evict = table.remove(recentOrder, 1)
			recentDraws[evict] = nil
		end
	end
	recentDraws[d.id] = {
		id = d.id,
		epoch = d.epoch,
		link = d.link,
		itemId = d.itemId,
		filter = d.filter,
		startSeq = d.startSeq,
		myTier = d.myTier,
		pendingTier = d.pendingTier,
		roster = d.roster,
		voteRevision = d.voteRevision,
		chargeApplied = d.chargeApplied == true,
		tally = {},
		order = 0,
		audited = false,
	}
end

-- A declaration carries only the draw id and the tier; the host rebuilds
-- eligibility from the library facts it holds for this player.
local function buildDeclareText(d, tier)
	return ns.encode("DECLARE", { d.id, tier })
end

local function fallbackDeclare(d)
	if not (d and d.phase == "open" and d.pendingTier and not d.myTier and not d.resentGroup) then
		return
	end
	d.resentGroup = true
	d.declaredAt = ns.now()
	local fresh = buildDeclareText(d, d.pendingTier) or d.pendingDeclareText
	d.pendingDeclareText = fresh
	if fresh then
		ns.tx.enqueue(ns.tx.LANE_VOTE, fresh)
	end
end

-- Any valid Hoardmark message from a current group member proves presence
-- (handshake respondent plus the start gate's timestamped presence).
function peer.markPresent(name)
	if type(name) == "string" and name ~= "" and ns.draw then
		ns.draw.respondents[name] = true
	end
	if ns.gate and ns.gate.notePresence then
		ns.gate.notePresence(name)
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

-- Host: broadcast the STATE snapshot once per coalescing window, scheduling a trailing reply if
-- another request arrives inside ANSWER_WINDOW. A requester with a frozen-roster row also
-- gets the ROSTER and the current VOTE list (reconnect); a later joiner gets neither, so
-- their snapshot carries no tally and no row of their own.
function peer.answerState(sender, nonce)
	if not ns.canHost() then
		return false
	end
	if sender and not ns.tx.allowRequest(sender) then
		return false
	end
	local now = ns.now()
	if now - lastAnswer < peer.ANSWER_WINDOW then
		pendingStateDue = lastAnswer + peer.ANSWER_WINDOW
		if nonce and nonce ~= "" then
			pendingStateNonce = nonce
		end
		if sender then
			pendingStateSender = sender
		end
		return true
	end
	lastAnswer = now
	pendingStateDue, pendingStateNonce, pendingStateSender = nil, nil, nil
	local d = ns.draw.current
	if d and d.host then
		local messages = ns.chunk("STATE", ns.newNonce(), ns.draw.fields(nonce))
		if messages then
			ns.tx.enqueueAll(ns.tx.LANE_LOGS, messages)
		end
		local isRosterMember = d.roster ~= nil
			and sender ~= nil
			and ns.voters ~= nil
			and ns.voters.rowFor(d.roster, sender) ~= nil
		if isRosterMember and d.phase == "open" then
			local fields = { d.id, d.epoch }
			for _, text in ipairs(ns.voters.encodeRows(d.roster, false)) do
				fields[#fields + 1] = text
			end
			local rosterMessages = ns.chunk("ROSTER", ns.newNonce(), fields)
			if rosterMessages then
				ns.tx.enqueueAll(ns.tx.LANE_CONTROL, rosterMessages)
			end
			if ns.drawhost and ns.drawhost.broadcastVotes then
				ns.drawhost.broadcastVotes()
			end
		end
	end
	ns.sync.sendStandings(nonce)
	return true
end

function peer.onReqState(sender, fields)
	peer.answerState(ns.canonical(sender), fields[1])
end

-- Peer: apply a host snapshot (START or STATE). Stale-host epochs are dropped.
local function applySnapshot(sender, fields, isStart)
	-- Never apply our own snapshot echo: a STATE queued before a cancel must
	-- not resurrect the draw on the host that sent it.
	if sender and ns.playerName and ns.sameCharacter(sender, ns.playerName()) then
		return
	end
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
	if current and not sameDraw then
		rememberDraw(current)
	end
	if isStart and not sameDraw and parsed.phase == "open" and ns.queue and ns.queue.popMatching then
		if ns.queue.popMatching(parsed.link, parsed.itemId) and ns.sync and ns.sync.notePeerQueueBump then
			ns.sync.notePeerQueueBump()
		end
	end
	local prevMyTier = sameDraw and current.myTier or nil
	local prevPending = sameDraw and current.pendingTier or nil
	local prevDeclaredAt = sameDraw and current.declaredAt or nil
	local prevResent = sameDraw and current.resentGroup or nil
	local prevDeclareText = sameDraw and current.pendingDeclareText or nil
	local prevStartSeq = sameDraw and current.startSeq or nil
	local prevRoster = sameDraw and current.roster or nil
	local prevVoteRevision = sameDraw and current.voteRevision or nil
	local prevAckError = sameDraw and current.ackError or nil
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
	d.startSeq = prevStartSeq ~= nil and prevStartSeq or (ns.session and ns.session.seq() or 0)
	d.roster = prevRoster
	d.ackError = prevAckError
	if prevVoteRevision ~= nil then
		d.voteRevision = prevVoteRevision
	end
	local me = ns.playerName()
	if me and d.tally[me] then
		d.myTier = d.tally[me].tier
	end
	if me and d.roster and ns.voters then
		local ownVote = ns.voters.voteOf(d.roster, me)
		if ownVote then
			d.myTier = ns.voters.tierName(ownVote) == "Pass" and "X" or ownVote:upper()
		end
	end
	-- A ROSTER or VOTE that overtook this snapshot on the lanes applies now.
	if pendingRoster and pendingRoster.id == d.id then
		local roster = pendingRoster
		pendingRoster = nil
		peer.applyRoster(roster)
	end
	if pendingVote and pendingVote.id == d.id and d.roster ~= nil then
		local vote = pendingVote
		pendingVote = nil
		peer.applyVote(vote)
	end
	d.winner, d.winnerTier = parsed.winner, parsed.winnerTier
	-- A START sighting is presence: announce HELLO so the host counts this
	-- client as a respondent for the draw (replaces the old FACTS reply).
	if isStart and d.phase == "open" then
		peer.sendHello()
	end
	if ns.dispatch then
		ns.dispatch("DRAW_SYNCED", d)
	end
end

local function matches(drawId)
	local d = ns.draw.current
	return d ~= nil and not d.host and d.id == drawId
end

local TIER_BY_CHAR = { n = "N", g = "G", r = "R", p = "X" }

-- Apply a frozen roster ({ id, epoch, rows }) to the matching open peer draw.
-- A client with no row in the roster applies nothing: d.roster stays nil (the
-- loading/no-table state) and any buffered votes for the draw are discarded.
function peer.applyRoster(roster)
	local d = ns.draw.current
	if not d or d.host or d.id ~= roster.id or d.phase ~= "open" then
		return false
	end
	local me = ns.playerName()
	if not me or not ns.voters.rowFor(roster.rows, me) then
		d.roster = nil
		if pendingVote and pendingVote.id == d.id then
			pendingVote = nil
		end
		return false
	end
	if d.roster == nil then
		d.roster = roster.rows
	else
		-- A repeat roster (STATE answer after START) never rewrites votes/flags.
		for _, fresh in ipairs(roster.rows) do
			local kept = ns.voters.rowFor(d.roster, fresh.name)
			if kept then
				fresh.vote, fresh.flag = kept.vote, kept.flag
			end
		end
		d.roster = roster.rows
	end
	if ns.dispatch then
		ns.dispatch("DRAW_ROSTER", d)
		ns.dispatch("DRAW_TALLY", d)
	end
	return true
end

function peer.onRoster(_, fields)
	local drawId, epoch = fields[1], tonumber(fields[2])
	if not drawId or not epoch then
		return
	end
	local textRows = {}
	for index = 3, #fields do
		textRows[#textRows + 1] = fields[index]
	end
	local rows = ns.voters and ns.voters.decodeRows(textRows, false)
	if not rows then
		return
	end
	local roster = { id = drawId, epoch = epoch, rows = rows }
	if matches(drawId) and ns.draw.current.phase == "open" then
		peer.applyRoster(roster)
	else
		pendingRoster = roster
	end
end

-- Apply a whole vote list ({ id, epoch, revision, chars }) by rising revision:
-- votes are final, so a later list never retracts an earlier recorded vote.
function peer.applyVote(vote)
	local d = ns.draw.current
	if not d or d.host or d.id ~= vote.id or d.phase ~= "open" or d.roster == nil then
		return false
	end
	if vote.revision <= (d.voteRevision or -1) or #vote.chars ~= #d.roster then
		return false
	end
	d.voteRevision = vote.revision
	local me = ns.playerName()
	for index, row in ipairs(d.roster) do
		local char = vote.chars:sub(index, index)
		if char == "x" then
			row.flag = "leaver"
		elseif char ~= "-" and TIER_BY_CHAR[char] then
			if row.vote == nil then
				row.vote = char
			end
			if row.flag ~= "leaver" and row.vote == char then
				d.tally[row.name] = {
					voter = row.name,
					tier = TIER_BY_CHAR[char],
					need = row.need,
					order = index,
					available = row.available,
					active = row.active,
					second = row.second,
					professions = row.professions,
				}
			end
			if row.name == me and row.vote == char and row.flag ~= "leaver" then
				d.myTier = TIER_BY_CHAR[char]
				d.pendingTier, d.declaredAt, d.resentGroup, d.pendingDeclareText = nil, nil, nil, nil
			end
		end
	end
	if ns.dispatch then
		ns.dispatch("DRAW_VOTES", d)
		ns.dispatch("DRAW_TALLY", d)
	end
	return true
end

function peer.onVote(_, fields)
	local drawId, epoch, revision = fields[1], tonumber(fields[2]), tonumber(fields[3])
	local chars = fields[4]
	if not drawId or not epoch or not revision or type(chars) ~= "string" then
		return
	end
	local vote = { id = drawId, epoch = epoch, revision = revision, chars = chars }
	if matches(drawId) and ns.draw.current.roster ~= nil then
		peer.applyVote(vote)
	else
		pendingVote = vote
	end
end

-- Private ACK: rejections only (draw, reason). Acceptance is the public VOTE.
function peer.onAck(_, fields)
	if not matches(fields[1]) then
		return
	end
	local d = ns.draw.current
	local detail = fields[2] or ""
	d.myTier, d.pendingTier, d.declaredAt, d.resentGroup, d.pendingDeclareText = nil, nil, nil, nil, nil
	d.ackError = detail ~= "" and detail or "declaration rejected"
	ns.print("declaration rejected: " .. d.ackError)
	if ns.dispatch then
		ns.dispatch("DRAW_DECLINE", d, d.ackError)
	end
end

function peer.onClose(_, fields)
	local drawId = fields[1]
	local d = matches(drawId) and ns.draw.current or recentDraws[drawId]
	if not d then
		return
	end
	local isCurrent = (d == ns.draw.current)
	d.tally, d.order = {}, 0
	d.roster = nil
	-- Close record field (design D7): rollSeq~gen~time~u~tiedN~need~greed~roll in
	-- fields[4], then the voters rows. The older numeric layout (fields 4-8, rows
	-- from 9) still parses so hand-built closes in tests keep working.
	local seq, gen, time, hu, htied, hneed, hgreed, hroll =
		tostring(fields[4] or ""):match("^(%d+)~(%d+)~(%d+)~(%d+)~(%d+)~(%d+)~(%d+)~(%d+)$")
	local rowStart = seq and 5 or 9
	-- Close rows travel in the voters.lua codec (vote + flags); fold each back
	-- into a tally row {voter, tier, need, ...} so every consumer keeps its shape.
	local tierByChar = { n = "N", g = "G", r = "R", p = "X" }
	local closeRows = {}
	for index = rowStart, #fields do
		local decoded = ns.voters and ns.voters.decodeRow(fields[index], true)
		if decoded then
			closeRows[#closeRows + 1] = decoded
			local row = {
				voter = decoded.name,
				tier = decoded.vote and tierByChar[decoded.vote] or nil,
				need = decoded.need,
				flag = decoded.flag,
				available = decoded.available,
				active = decoded.active,
				second = decoded.second,
				professions = decoded.professions,
				order = index - rowStart + 1,
			}
			if isCurrent then
				ns.draw.addRow(row)
			else
				d.tally[row.voter] = row
				d.order = math.max(d.order, row.order or 0)
			end
		end
	end
	d.phase = "locked"
	d.winner = fields[2] ~= "" and fields[2] or nil
	d.winnerTier = fields[3] ~= "" and fields[3] or nil
	if seq then
		d.record = {
			u = tonumber(hu) or 0,
			tiedN = tonumber(htied) or 0,
			need = tonumber(hneed) or 0,
			greed = tonumber(hgreed) or 0,
			roll = tonumber(hroll) or 0,
		}
	else
		d.record = {
			u = tonumber(fields[4]) or 0,
			tiedN = tonumber(fields[5]) or 0,
			need = tonumber(fields[6]) or 0,
			greed = tonumber(fields[7]) or 0,
			roll = tonumber(fields[8]) or 0,
		}
	end
	-- Peers build the same history record the host stored at seal (design D6). CLOSE
	-- is Master Looter traffic, so a newer generation it carries may move ours.
	if seq and tonumber(seq) > 0 and tonumber(gen) > 0 and ns.history and ns.history.storeRecord then
		if ns.history.gen and ns.history.noteHead and ns.history.gen() < tonumber(gen) then
			ns.history.noteHead(tonumber(gen), tonumber(seq), {})
		end
		ns.history.storeRecord({
			rollSeq = tonumber(seq),
			gen = tonumber(gen),
			time = tonumber(time),
			drawId = d.id,
			link = d.link,
			note = d.note,
			itemId = d.itemId,
			winner = d.winner,
			tier = d.winnerTier,
			u = d.record.u,
			tiedN = d.record.tiedN,
			voters = closeRows,
		})
	end
	if ns.audit and ns.audit.check and not d.audited then
		d.audited = true
		local complete = ns.session ~= nil and not ns.session.isPartial()
		local diffs = ns.audit.check(d, complete, d.chargeApplied == true)
		if #diffs > 0 then
			ns.print("audit mismatch on " .. tostring(d.link or d.id) .. ": " .. table.concat(diffs, "; "))
			if ns.dispatch then
				ns.dispatch("DRAW_AUDIT_MISMATCH", d, diffs)
			end
		end
	end
	if #closeRows > 0 then
		d.roster = closeRows
	end
	local ownClose = d.tally[ns.playerName() or ""]
	if ownClose and ownClose.tier then
		d.myTier = ownClose.tier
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
	if isCurrent and ns.dispatch then
		ns.dispatch("DRAW_LOCKED", d)
	end
end

function peer.onValidate(sender, fields)
	ns.mutwire.onValidate(sender, fields)
	if matches(fields[1]) then
		-- The charge is applied locally now: a CLOSE completing after this
		-- VALIDATE audits against post-charge standings (see audit.lua).
		ns.draw.current.chargeApplied = true
		rememberDraw(ns.draw.current)
		ns.draw.clear()
		if ns.dispatch then
			ns.dispatch("DRAW_FINISHED")
		end
	end
end

function peer.onDismiss(_, fields)
	if matches(fields[1]) then
		rememberDraw(ns.draw.current)
		ns.draw.clear()
		if ns.dispatch then
			ns.dispatch("DRAW_FINISHED")
		end
	end
end

-- CANCEL: the host aborted the open draw unsealed and re-queued its item at head.
function peer.onCancel(_, fields)
	if matches(fields[1]) then
		local d = ns.draw.current
		recentDraws[fields[1]] = nil
		if d and ns.queue and ns.queue.pushFront then
			ns.queue.pushFront({
				uid = ns.newNonce() .. ".c",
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
			if ns.sync and ns.sync.notePeerQueueBump then
				ns.sync.notePeerQueueBump()
			end
		end
		ns.draw.clear()
		if ns.dispatch then
			ns.dispatch("DRAW_CANCELLED")
		end
	end
end

ns.msgHandlers.CANCEL = peer.onCancel

-- Declare once per draw id. The host runs the acceptance path locally; peers whisper DECLARE
-- carrying only draw and tier and wait for their row in the public VOTE list to confirm.
function peer.declare(tier)
	local d = ns.draw.current
	if not d or d.phase ~= "open" then
		return false, "the draw is not collecting"
	end
	-- Trial accounts read standings, draws and logs but declare by no wire.
	if ns.isTrial and ns.isTrial() then
		return false, "trial accounts cannot declare"
	end
	if d.myTier or d.pendingTier then
		return false, "you already declared"
	end
	if d.roster ~= nil and ns.voters then
		local me = ns.playerName()
		if not me or not ns.voters.rowFor(d.roster, me) then
			return false, "not on the roster for this draw"
		end
	end
	local me = ns.playerName()
	local snapshot = me and ns.facts and ns.facts.snapshot(me) or {}
	local answers = me and ns.facts and ns.facts.answersFor(me, d) or nil
	local tiers, reasons = ns.eligibility.tiers(d.filter, snapshot, answers, d.phase ~= "open")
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
	local text, encodeErr = buildDeclareText(d, tier)
	if not text then
		return false, encodeErr or "declare over budget"
	end
	local hostName = ns.masterLooterName()
	d.pendingTier = tier
	d.declaredAt = ns.now()
	d.resentGroup = hostName == nil
	d.pendingDeclareText = text
	if not hostName then
		ns.tx.enqueue(ns.tx.LANE_VOTE, text)
		return true
	end
	ns.tx.enqueue(ns.tx.LANE_VOTE, text, hostName, function()
		if ns.draw.current == d then
			fallbackDeclare(d)
		end
	end)
	return true
end

-- Locking: a peer stuck past the wait asks for the state, rate-limited.
-- Unacknowledged declare: resend ONCE on the group channel after DECLARE_WAIT, then hold until
-- CLOSE or explicit rejection ACK so held votes never falsely self-expire.
function peer.tick()
	local now = ns.now()
	if helloDue and now >= helloDue then
		helloDue = nil
		peer.sendHello()
	end
	local d = ns.draw.current
	if d and not d.host and d.declaredAt and now - d.declaredAt >= peer.DECLARE_WAIT then
		fallbackDeclare(d)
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
	if pendingStateDue and now >= pendingStateDue then
		local replyNonce, replySender = pendingStateNonce, pendingStateSender
		pendingStateDue, pendingStateNonce, pendingStateSender = nil, nil, nil
		peer.answerState(replySender, replyNonce)
	end
	if ns.sync and ns.sync.tick then
		ns.sync.tick()
	end
end

function peer.reset()
	helloDue, lastRequest, lastAnswer = nil, -1000, -1000
	pendingStateDue, pendingStateNonce, pendingStateSender = nil, nil, nil
	pendingRoster, pendingVote = nil, nil
	recentDraws, recentOrder = {}, {}
	if ns.history and ns.history.reset then
		ns.history.reset()
	end
end

ns.msgHandlers.HELLO = peer.onHello
ns.msgHandlers.REQSTATE = peer.onReqState
ns.msgHandlers.START = function(sender, fields)
	applySnapshot(sender, fields, true)
end
ns.msgHandlers.STATE = function(sender, fields)
	applySnapshot(sender, fields, false)
end
ns.msgHandlers.ACK = peer.onAck
ns.msgHandlers.ROSTER = peer.onRoster
ns.msgHandlers.VOTE = peer.onVote
ns.msgHandlers.CLOSE = peer.onClose
ns.msgHandlers.VALIDATE = peer.onValidate
ns.msgHandlers.DISMISS = peer.onDismiss

ns.on("GROUP_ROSTER_UPDATE", peer.onRosterUpdate)
ns.on("PLAYER_ENTERING_WORLD", peer.onRosterUpdate)
