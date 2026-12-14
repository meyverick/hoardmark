-- draw.lua -- the shared draw record every client holds: one open draw at a time, its tally,
-- host-side voter facts, audit record, handshake respondents, countdown and START/STATE wire layout.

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
		suppressed = {},
	}
	ns.activeDrawId = fields.id
	-- Fact retries begin with the draw itself, never waiting on the vote card.
	if ns.filterRetry and ns.filterRetry.begin then
		ns.filterRetry.begin(draw.current)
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
-- from the count). Unknown names count as absent.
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

-- Group members without the addon: listed as non-voters, never counted toward quorum.
function draw.nonVoters()
	local out = {}
	for _, member in ipairs(ns.roster()) do
		if not draw.respondents[member.name] then
			out[#out + 1] = member.name
		end
	end
	return out
end

-- Quorum recounts over current respondents, so a leaver never blocks the lock.
function draw.allDeclared()
	local current = draw.current
	if not current then
		return false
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

-- Drop declarations and facts from voters who left the group or went offline. Offline
-- respondents prune exactly like leavers, so quorum recounts over whoever remains online.
function draw.pruneLeavers()
	local current = draw.current
	if not current then
		return
	end
	local function gone(voter)
		return not ns.isGroupMember(voter) or not connected(voter)
	end
	for voter in pairs(current.tally) do
		if gone(voter) then
			current.tally[voter] = nil
		end
	end
	for voter in pairs(current.facts or {}) do
		if gone(voter) then
			current.facts[voter] = nil
		end
	end
	for name in pairs(draw.respondents) do
		if gone(name) then
			draw.respondents[name] = nil
		end
	end
end

function draw.setFrozen(value)
	draw.frozen = value == true
end

-- Encode one audit row: voter~tier~tickets~owned~flags
function draw.encodeRow(row)
	local ownedField = "?"
	if row.owned == false then
		ownedField = "-"
	elseif type(row.owned) == "number" then
		ownedField = tostring(math.floor(row.owned))
	end
	local flags = row.unverified and "u" or ""
	return ns.escapeField(row.voter)
		.. "~"
		.. row.tier
		.. "~"
		.. tostring(row.tickets or 0)
		.. "~"
		.. ownedField
		.. "~"
		.. flags
end

function draw.decodeRow(text, order)
	local voter, tier, tickets, ownedText, flags = text:match("^(.-)~(%a)~(%d+)~([%d%?%-]+)~([^~]*)$")
	if not voter or voter == "" then
		return nil
	end
	local owned
	if ownedText == "-" then
		owned = false
	elseif ownedText ~= "?" then
		owned = tonumber(ownedText)
	end
	return {
		voter = ns.unescapeField(voter),
		tier = tier,
		tickets = tonumber(tickets) or 0,
		owned = owned,
		unverified = flags:find("u", 1, true) ~= nil,
		order = order or 0,
	}
end

local function encodeRecord(rec)
	if type(rec) ~= "table" then
		return ""
	end
	return table.concat({
		rec.u or 0,
		rec.S or 0,
		rec.eligible or 0,
		rec.claimants or 0,
		rec.price or 0,
		rec.itemLevel or 0,
	}, "~")
end

local function decodeRecord(text)
	if type(text) ~= "string" or text == "" then
		return nil
	end
	local u, S, eligible, claimants, price, itemLevel = text:match("^(%d+)~(%d+)~(%d+)~(%d+)~(%d+)~(%d+)$")
	if not u then
		return nil
	end
	return {
		u = tonumber(u),
		S = tonumber(S),
		eligible = tonumber(eligible),
		claimants = tonumber(claimants),
		price = tonumber(price),
		itemLevel = tonumber(itemLevel),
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
	if parsed.phase ~= "open" then
		for index = 17, #fields do
			local row = draw.decodeRow(fields[index], index - 16)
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
	-- Fact retries run even while the vote strip stays hidden.
	if ns.filterRetry then
		ns.filterRetry.step(elapsed)
	end
	if ns.profile and ns.profile.tick then
		ns.profile.tick(elapsed)
	end
	if ns.inspect then
		ns.inspect.tick(elapsed)
	end
end)
