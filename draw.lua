-- draw.lua -- the shared draw record every client holds: one open draw at a time, its tally,
-- host-side voter facts, audit record, handshake respondents, countdown and START/STATE wire layout.
-- The frozen roster (d.roster, voters.lua rows) is built by the host at draw open and sent
-- once after START; peers hold nil there while the roster is still loading and never apply
-- a roster they have no row in. d.voteRevision is the last applied VOTE revision (-1 peer
-- initial, 0 host initial before the first broadcast).

local ns = _G.Hoardmark

local draw = {
	DURATION = 60,
	SETTLE = 3,
	LOCKING_WAIT = 5,
	REQSTATE_INTERVAL = 5,
	current = nil,
	respondents = {},
	frozen = false,
	random = math.random,
}
ns.draw = draw

-- A draw stays open from START until it is validated, dismissed or aborted.
function draw.isOpen()
	return draw.current ~= nil
end

function draw.phase()
	return draw.current and draw.current.phase or "idle"
end

-- Draw ids combine the epoch and a per-epoch counter, so re-rolls and new draws never collide.
function draw.newId()
	local state = ns.session.state
	if state.drawEpoch ~= state.epoch then
		state.drawEpoch, state.drawCounter = state.epoch, 0
	end
	state.drawCounter = state.drawCounter + 1
	return state.epoch .. ":" .. state.drawCounter
end

function draw.open(fields)
	draw.current = {
		id = fields.id,
		epoch = fields.epoch,
		link = fields.link,
		itemId = fields.itemId,
		name = fields.name,
		quality = fields.quality,
		itemLevel = fields.itemLevel,
		requiredLevel = fields.requiredLevel,
		filter = ns.filter.copy(fields.filter),
		note = fields.note or "",
		origin = type(fields.origin) == "string" and fields.origin or nil,
		sourceGuid = (type(fields.sourceGuid) == "string" or type(fields.sourceGuid) == "number") and fields.sourceGuid
			or nil,
		phase = fields.phase or "open",
		duration = fields.duration or draw.DURATION,
		remaining = fields.remaining or fields.duration or draw.DURATION,
		tally = {},
		facts = {},
		reinspected = {}, -- voters already granted their one bounded re-inspect on this draw
		record = fields.record,
		order = 0,
		host = fields.host == true,
		roster = nil,
		voteRevision = fields.host == true and 0 or -1,
		votePending = false,
		voteLastAt = -1000,
		suppressed = {},
	}
	ns.activeDrawId = fields.id
	-- Host draws freeze the roster now, from the one builder (drawseal.buildVoterRows)
	-- over the current group members; row cells never change after this moment.
	if draw.current.host and ns.drawseal and ns.drawseal.buildVoterRows and ns.voters and ns.roster then
		local members = {}
		local seen = {}
		local me = ns.playerName and ns.playerName()
		if me then
			members[#members + 1] = { name = me }
			seen[me] = true
		end
		for _, member in ipairs(ns.roster()) do
			-- A raid token list already includes the local player (raid1 is
			-- self), so self must not be frozen twice: one row per member.
			local isMe = me and ns.sameCharacter and ns.sameCharacter(member.name, me)
			if not isMe and not seen[member.name] then
				members[#members + 1] = { name = member.name }
				seen[member.name] = true
			end
		end
		local ok, rows = pcall(ns.drawseal.buildVoterRows, draw.current, members)
		if ok and type(rows) == "table" then
			draw.current.roster = ns.voters.sortRows(rows)
		end
	end
	-- Local fact re-reads begin with the draw itself, never waiting on the vote card.
	if ns.eligibility and ns.eligibility.recheckBegin then
		ns.eligibility.recheckBegin(draw.current)
	end
	-- Item questions for this draw: the start gate owns them (host window and
	-- head one-shots; a peer asks only itself, for this draw alone).
	if ns.gate and ns.gate.ensureDrawQuestions then
		ns.gate.ensureDrawQuestions(draw.current)
	end
	return draw.current
end

function draw.clear()
	draw.current = nil
	ns.activeDrawId = nil
end

-- Tally rows in acceptance order.
function draw.tallyRows()
	local rows = {}
	if draw.current then
		for _, row in pairs(draw.current.tally) do
			rows[#rows + 1] = row
		end
		table.sort(rows, function(a, b)
			return (a.order or 0) < (b.order or 0)
		end)
	end
	return rows
end

function draw.addRow(row)
	local current = draw.current
	if not current then
		return false
	end
	current.tally[row.voter] = row
	current.order = math.max(current.order, row.order or 0)
	return true
end

-- Per-tier counts, plus the number of voters.
function draw.counts()
	local counts = { N = 0, G = 0, R = 0, total = 0 }
	for _, row in ipairs(draw.tallyRows()) do
		counts[row.tier] = (counts[row.tier] or 0) + 1
		counts.total = counts.total + 1
	end
	return counts
end

-- True when this respondent's live unit token reads connected. A missing API or an
-- unreadable (secret) read fails closed as connected: only an explicit `false` excludes,
-- so a sealed read never prunes or errors.
local function connected(name)
	if not _G.UnitIsConnected then
		return true
	end
	local token = ns.senderToken and ns.senderToken(name)
	if not token then
		return true
	end
	local value = ns.readable and ns.readable(UnitIsConnected(token)) or UnitIsConnected(token)
	return value ~= false
end
draw.connected = connected

-- Handshake respondents still in the group and online (leavers and offline members pruned
-- from the count). Unknown names count as absent. Kept deliberately: it is also the
-- roster-less fallback list for allDeclared/checkRoster below.
function draw.respondentNames()
	local names = {}
	for name in pairs(draw.respondents) do
		if ns.isGroupMember(name) and connected(name) then
			names[#names + 1] = name
		end
	end
	table.sort(names)
	return names
end

-- Early-lock test over the frozen roster: every member who can still vote has
-- voted. Leavers are skipped (their vote is void and they can never vote again);
-- an unavailable (disconnected) member with no vote still blocks the early lock
-- and is waited for until the timer. Draws without a roster (manually built
-- records) fall back to the respondent tally. Kept deliberately: draw.open's
-- roster freeze is guarded (pcall over buildVoterRows), so a host draw whose
-- freeze failed stays roster-less, and this fallback keeps its early-lock
-- semantics defined (timer lock still applies) instead of never locking early.
function draw.allDeclared()
	local current = draw.current
	if not current then
		return false
	end
	if current.roster ~= nil then
		if #current.roster == 0 then
			return false
		end
		for _, row in ipairs(current.roster) do
			if row.flag ~= "leaver" and row.vote == nil then
				return false
			end
		end
		return true
	end
	local names = draw.respondentNames()
	if #names == 0 then
		return false
	end
	for _, name in ipairs(names) do
		if not current.tally[name] then
			return false
		end
	end
	return true
end

-- Refresh roster flags after a roster change: a member who left keeps the row
-- reading Leaver with the vote void, a disconnected member keeps the row reading
-- Unavailable until they reconnect, and neither loses their tally or facts.
-- Returns true when any flag changed (the host rebroadcasts the vote list then).
-- Draws without a roster keep the old prune behaviour for their tally/facts.
function draw.pruneLeavers()
	local current = draw.current
	if not current then
		return false
	end
	local changed = false
	for name in pairs(draw.respondents) do
		if not ns.isGroupMember(name) then
			draw.respondents[name] = nil
		end
	end
	if current.roster ~= nil then
		for _, row in ipairs(current.roster) do
			local before = row.flag
			if not ns.isGroupMember(row.name) then
				if ns.voters then
					ns.voters.markLeaver(current.roster, row.name)
				end
			elseif not connected(row.name) then
				if ns.voters then
					ns.voters.markUnavailable(current.roster, row.name)
				end
			elseif ns.voters then
				ns.voters.markAvailable(current.roster, row.name)
			end
			if row.flag ~= before then
				changed = true
			end
		end
		return changed
	end
	local function gone(voter)
		return not ns.isGroupMember(voter) or not connected(voter)
	end
	for voter in pairs(current.tally) do
		if gone(voter) then
			current.tally[voter] = nil
			changed = true
		end
	end
	for voter in pairs(current.facts or {}) do
		if gone(voter) then
			current.facts[voter] = nil
		end
	end
	return changed
end

function draw.setFrozen(value)
	draw.frozen = value == true
end

-- Encode one tally row for a locked STATE snapshot: voter~tier~need~flags (u = unverified).
-- CLOSE rows travel in the voters.lua codec instead (drawseal.encodeRows).
function draw.encodeRow(row)
	local flags = row.unverified and "u" or ""
	return ns.escapeField(row.voter) .. "~" .. (row.tier or "") .. "~" .. tostring(row.need or 0) .. "~" .. flags
end

function draw.decodeRow(text, order)
	local voter, tier, need, flags = text:match("^(.-)~(%a?)~(%d+)~([^~]*)$")
	if not voter or voter == "" then
		return nil
	end
	return {
		voter = ns.unescapeField(voter),
		tier = tier ~= "" and tier or nil,
		need = tonumber(need) or 0,
		unverified = flags:find("u", 1, true) ~= nil,
		order = order or 0,
	}
end

-- The published draw number, tied pool size, and per-tier vote counts: u~tiedN~need~greed~roll.
local function encodeRecord(rec)
	if type(rec) ~= "table" then
		return ""
	end
	return table.concat({
		rec.u or 0,
		rec.tiedN or rec.S or 0,
		rec.need or 0,
		rec.greed or 0,
		rec.roll or 0,
	}, "~")
end

local function decodeRecord(text)
	if type(text) ~= "string" or text == "" then
		return nil
	end
	local u, tiedN, need, greed, roll = text:match("^(%d+)~(%d+)~(%d+)~(%d+)~(%d+)$")
	if not u then
		return nil
	end
	return {
		u = tonumber(u),
		tiedN = tonumber(tiedN),
		need = tonumber(need),
		greed = tonumber(greed),
		roll = tonumber(roll),
	}
end

-- The wire layout shared by START and STATE. Tally rows are omitted while phase == "open"
-- so late joiners never see private votes before the draw locks.
function draw.fields(replyNonce)
	local d = draw.current
	local specsText, professionsText, recipeText, collectText = ns.filter.toWire(d.filter)
	local fields = {
		replyNonce or "",
		d.id,
		d.epoch,
		d.link,
		d.itemId or 0,
		specsText,
		professionsText,
		recipeText,
		collectText,
		d.note,
		d.phase,
		math.floor(d.remaining),
		table.concat(d.suppressed or {}, ","),
		d.winner or "",
		d.winnerTier or "",
		d.phase ~= "open" and encodeRecord(d.record) or "",
	}
	-- Field 17 is always the drop origin (internal token, empty when none), so
	-- a peer that takes over keeps corpse-origin handoff semantics. Tally
	-- rows (non-open phases) follow it from field 18.
	fields[#fields + 1] = ns.escapeField(d.origin or "")
	if d.phase ~= "open" then
		for _, row in ipairs(draw.tallyRows()) do
			fields[#fields + 1] = draw.encodeRow(row)
		end
	end
	return fields
end

local function split(text)
	local out = {}
	for part in (text or ""):gmatch("[^,]+") do
		out[#out + 1] = part
	end
	return out
end

function draw.fromFields(fields)
	-- Field 17 is the origin; fewer fields is a truncated wire, refused whole.
	if type(fields) ~= "table" or #fields < 17 then
		return nil
	end
	local epoch = tonumber(fields[3])
	if not epoch or (fields[2] or "") == "" then
		return nil
	end
	local parsed = {
		id = fields[2],
		epoch = epoch,
		link = fields[4],
		itemId = tonumber(fields[5]),
		filter = ns.filter.fromWire(fields[6], fields[7], fields[8], fields[9]),
		note = fields[10] or "",
		phase = fields[11],
		remaining = tonumber(fields[12]) or 0,
		suppressed = split(fields[13]),
		winner = fields[14] ~= "" and fields[14] or nil,
		winnerTier = fields[15] ~= "" and fields[15] or nil,
		record = decodeRecord(fields[16]),
		rows = {},
	}
	-- Field 17 is always the escaped drop origin (empty when none); tally
	-- rows follow from field 18 on non-open phases.
	local origin = ns.unescapeField(fields[17] or "")
	parsed.origin = origin ~= "" and origin or nil
	if parsed.phase ~= "open" then
		for index = 18, #fields do
			local row = draw.decodeRow(fields[index], index - 17)
			if row then
				parsed.rows[#parsed.rows + 1] = row
			end
		end
	end
	return parsed
end

-- Countdown. The host locks at zero or when every respondent has declared; peers hold in Locking
-- until the host's CLOSE arrives and never elect.
function draw.tick(elapsed)
	local d = draw.current
	if not d or d.phase ~= "open" then
		return
	end
	if not draw.frozen then
		d.remaining = math.max(0, d.remaining - elapsed)
	end
	if d.host then
		ns.drawhost.tick(elapsed)
		local expired = d.remaining <= 0 and not draw.frozen
		local settled = d.openedAt == nil or (ns.now() - d.openedAt >= draw.SETTLE)
		if expired or (settled and draw.allDeclared()) then
			ns.drawhost.lock()
		end
	elseif d.remaining <= 0 and not draw.frozen then
		d.phase = "locking"
		d.lockingSince = ns.now()
	end
end

local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function(_, elapsed)
	draw.tick(elapsed)
	if ns.peerstate then
		ns.peerstate.tick()
	end
	-- Local fact re-reads run even while the vote card stays hidden.
	if ns.eligibility and ns.eligibility.recheckStep then
		ns.eligibility.recheckStep(elapsed)
	end
	if ns.inspect then
		ns.inspect.tick(elapsed)
	end
end)
