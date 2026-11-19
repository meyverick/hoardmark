-- mutwire.lua -- wire side of the ledger mutations: field builders, host broadcast, peer apply for
-- VALIDATE / ADJUST / OP, and gap replay of whole-database operations.

local ns = _G.Hoardmark
local session, mut = ns.session, ns.mut

local wire = {}
ns.mutwire = wire

-- A whole-database op replayed from history or a watermark: only rows older than the op change,
-- so present rows already current at the snapshot sequence are never rolled back.
function session.applyHistoricalOp(op, seq)
	local touched = 0
	for _, row in pairs(session.state.rows) do
		if row.seq < seq then
			if op == "RESET" then
				row.ep, row.ip = session.DEFAULT_EP, session.DEFAULT_IP
			elseif op == "SESSION" then
				row.ip = 0
			end
			row.seq = seq
			touched = touched + 1
		end
	end
	return touched
end

-- Apply snapshot watermarks in sequence order (covers ops that aged out of the log window).
function session.applyWatermarks(watermarks)
	local list = {}
	for op, mark in pairs(watermarks or {}) do
		list[#list + 1] = { op = op, seq = mark.seq, epoch = mark.epoch }
	end
	table.sort(list, function(a, b)
		return a.seq < b.seq
	end)
	for _, mark in ipairs(list) do
		session.applyHistoricalOp(mark.op, mark.seq)
	end
	local stored = session.state.watermarks or {}
	for op, mark in pairs(watermarks or {}) do
		if not stored[op] or stored[op].seq < mark.seq then
			stored[op] = { epoch = mark.epoch, seq = mark.seq }
		end
	end
	session.state.watermarks = stored
end

local CATEGORY_OP = { reset = "RESET", session = "SESSION" }

-- Replay missed operation log entries after a sequence jump; entries before the import epoch
-- belong to the replaced database and never replay.
function wire.replayLogs(entries)
	local importEpoch = session.state.importEpoch
	local ops = {}
	for _, entry in ipairs(entries) do
		if CATEGORY_OP[entry.category] and entry.epoch >= importEpoch then
			ops[#ops + 1] = entry
		end
	end
	table.sort(ops, function(a, b)
		return a.epoch < b.epoch or (a.epoch == b.epoch and a.seq < b.seq)
	end)
	for _, entry in ipairs(ops) do
		session.applyHistoricalOp(CATEGORY_OP[entry.category], entry.seq)
	end
	return #ops
end

local function rowFields(rows)
	local out = {}
	for _, row in ipairs(rows) do
		out[#out + 1] = ns.escapeField(row.name) .. "~" .. row.ep .. "~" .. row.ip
	end
	return out
end

function wire.adjustFields(result)
	local entry = result.entry
	local fields = { result.epoch, result.seq, result.category, entry.actor, entry.target, entry.delta, entry.reason }
	for _, text in ipairs(rowFields(result.rows)) do
		fields[#fields + 1] = text
	end
	return fields
end

function wire.opFields(result)
	local entry = result.entry
	return { result.epoch, result.seq, result.op, result.importEpoch, entry.actor, entry.reason, entry.delta }
end

function wire.validateFields(result, drawId, link)
	local entry = result.entry
	return {
		drawId,
		result.epoch,
		result.seq,
		entry.target,
		result.tier,
		result.cost,
		result.row.ep,
		result.row.ip,
		entry.time,
		entry.actor,
		link or "",
	}
end

-- Queue a mutation on the wire: standings changes on the control lane, whole-database ops below.
function wire.broadcast(kind, fields)
	local messages = ns.chunk(kind, ns.newNonce(), fields)
	if messages then
		local lane = kind == "OP" and ns.tx.LANE_LOGS or ns.tx.LANE_CONTROL
		ns.tx.enqueueAll(lane, messages)
	end
	return messages
end

local function gapHook(status)
	if status == "gap" and ns.sync and ns.sync.requestResync then
		ns.sync.requestResync()
	end
end

local function parseRows(fields, first)
	local rows = {}
	for index = first, #fields do
		local name, ep, ip = fields[index]:match("^(.-)~(%d+)~(%d+)$")
		if name then
			rows[#rows + 1] = { name = ns.unescapeField(name), ep = tonumber(ep), ip = tonumber(ip) }
		end
	end
	return rows
end

function wire.onValidate(_, fields)
	local epoch, seq = tonumber(fields[2]), tonumber(fields[3])
	if not epoch or not seq then
		return
	end
	local cost, tier = tonumber(fields[6]), fields[5]
	local charged = (tier == ns.TIER.NEED and cost and cost > 0) and cost or 0
	local delta = ns.mut.deltaText(tier, charged)
	local entry = {
		epoch = epoch,
		seq = seq,
		time = tonumber(fields[9]) or 0,
		category = "award",
		actor = fields[10] or "",
		target = fields[4],
		delta = delta,
		reason = fields[11] or "",
		epAfter = tonumber(fields[7]) or 0,
		ipAfter = tonumber(fields[8]) or 0,
	}
	gapHook(session.applyValidate(epoch, seq, fields[4], entry.epAfter, entry.ipAfter, entry))
end

function wire.onAdjust(_, fields)
	local epoch, seq = tonumber(fields[1]), tonumber(fields[2])
	if not epoch or not seq then
		return
	end
	local status = session.advance(epoch, seq)
	if status == "stale" then
		return
	end
	local rows = parseRows(fields, 8)
	for _, entry in ipairs(rows) do
		local row = session.row(entry.name, true)
		row.ep, row.ip, row.seq = entry.ep, entry.ip, seq
	end
	local single = rows[1] and fields[5] ~= "All" and rows[1] or { ep = 0, ip = 0 }
	ns.logs.append({
		epoch = epoch,
		seq = seq,
		time = 0,
		category = fields[5] == "All" and "bulk" or "adjust",
		actor = fields[4],
		target = fields[5],
		delta = fields[6],
		reason = fields[7],
		epAfter = single.ep,
		ipAfter = single.ip,
	})
	gapHook(status)
end

local function presentNames()
	local present = { [ns.playerName() or ""] = true }
	for _, member in ipairs(ns.roster()) do
		present[member.name] = true
	end
	return present
end

function wire.onOp(_, fields)
	local epoch, seq, op = tonumber(fields[1]), tonumber(fields[2]), fields[3]
	if not epoch or not seq then
		return
	end
	local status = session.advance(epoch, seq)
	if status == "stale" then
		return
	end
	local state = session.state
	local category = "session"
	if op == "IMPORT" then
		category = "import"
		state.importEpoch = tonumber(fields[4]) or epoch
		state.logs, state.watermarks = {}, {}
		local present = presentNames()
		for name in pairs(state.rows) do
			if not present[name] then
				state.rows[name] = nil
			end
		end
		state.partial = true
		status = "ok" -- a fresh chain has no gap to replay
	elseif op == "RESET" or op == "SESSION" then
		category = op == "RESET" and "reset" or "session"
		for _, row in pairs(state.rows) do
			if op == "RESET" then
				row.ep, row.ip = session.DEFAULT_EP, session.DEFAULT_IP
			else
				row.ip = 0
			end
			row.seq = seq
		end
		state.watermarks = state.watermarks or {}
		state.watermarks[op] = { epoch = epoch, seq = seq }
	else
		return
	end
	ns.logs.append({
		epoch = epoch,
		seq = seq,
		time = 0,
		category = category,
		actor = fields[5] or "",
		target = "All",
		delta = fields[7] or "",
		reason = fields[6] or "",
		epAfter = 0,
		ipAfter = 0,
	})
	gapHook(status)
end

ns.msgHandlers.VALIDATE = wire.onValidate
ns.msgHandlers.ADJUST = wire.onAdjust
ns.msgHandlers.OP = wire.onOp
wire.mut = mut
