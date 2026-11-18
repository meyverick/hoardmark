-- draw.lua -- the shared draw record every client holds: one open draw at a time, its tally, the
-- handshake respondent set, the countdown and the wire layout used by START and STATE.

local ns = _G.Hoardmark

local draw = {
	DURATION = 60,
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

local function copyList(list)
	local out = {}
	for index, value in ipairs(list or {}) do
		out[index] = value
	end
	return out
end

function draw.open(fields)
	draw.current = {
		id = fields.id,
		epoch = fields.epoch,
		link = fields.link,
		itemId = fields.itemId,
		name = fields.name,
		quality = fields.quality,
		cost = fields.cost,
		tags = {
			specs = copyList(fields.tags and fields.tags.specs),
			professions = copyList(fields.tags and fields.tags.professions),
		},
		note = fields.note or "",
		phase = fields.phase or "open",
		duration = fields.duration or draw.DURATION,
		remaining = fields.remaining or fields.duration or draw.DURATION,
		tally = {},
		order = 0,
		host = fields.host == true,
		suppressed = {},
	}
	ns.activeDrawId = fields.id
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
			return a.order < b.order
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
	current.order = math.max(current.order, row.order)
	return true
end

-- Per-tier counts, plus the number of voters.
function draw.counts()
	local counts = { N = 0, S = 0, P = 0, R = 0, total = 0 }
	for _, row in ipairs(draw.tallyRows()) do
		counts[row.tier] = (counts[row.tier] or 0) + 1
		counts.total = counts.total + 1
	end
	return counts
end

-- Handshake respondents still in the group (leavers pruned). Unknown names count as absent.
function draw.respondentNames()
	local names = {}
	for name in pairs(draw.respondents) do
		if ns.isGroupMember(name) then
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

-- Drop declarations from voters who left the group.
function draw.pruneLeavers()
	local current = draw.current
	if not current then
		return
	end
	for voter in pairs(current.tally) do
		if not ns.isGroupMember(voter) then
			current.tally[voter] = nil
		end
	end
	for name in pairs(draw.respondents) do
		if not ns.isGroupMember(name) then
			draw.respondents[name] = nil
		end
	end
end

function draw.setFrozen(value)
	draw.frozen = value == true
end

-- The wire layout shared by START and STATE.
function draw.fields(replyNonce)
	local d = draw.current
	local fields = {
		replyNonce or "",
		d.id,
		d.epoch,
		d.link,
		d.itemId or 0,
		d.cost,
		table.concat(d.tags.specs, ","),
		table.concat(d.tags.professions, ","),
		d.note,
		d.phase,
		math.floor(d.remaining),
		table.concat(d.suppressed or {}, ","),
		d.winner or "",
		d.winnerTier or "",
	}
	for _, row in ipairs(draw.tallyRows()) do
		fields[#fields + 1] = ns.escapeField(row.voter) .. "~" .. row.tier .. "~" .. row.roll .. "~" .. row.order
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
	local epoch, cost = tonumber(fields[3]), tonumber(fields[6])
	if not epoch or not cost or (fields[2] or "") == "" then
		return nil
	end
	local parsed = {
		id = fields[2],
		epoch = epoch,
		link = fields[4],
		itemId = tonumber(fields[5]),
		cost = cost,
		tags = { specs = split(fields[7]), professions = split(fields[8]) },
		note = fields[9],
		phase = fields[10],
		remaining = tonumber(fields[11]) or 0,
		suppressed = split(fields[12]),
		winner = fields[13] ~= "" and fields[13] or nil,
		winnerTier = fields[14] ~= "" and fields[14] or nil,
		rows = {},
	}
	for index = 15, #fields do
		local voter, tier, roll, order = fields[index]:match("^(.-)~(%a)~(%d+)~(%d+)$")
		if voter and voter ~= "" then
			parsed.rows[#parsed.rows + 1] =
				{ voter = ns.unescapeField(voter), tier = tier, roll = tonumber(roll), order = tonumber(order) }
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
		if (d.remaining <= 0 and not draw.frozen) or draw.allDeclared() then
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
end)
