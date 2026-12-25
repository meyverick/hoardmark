-- mutwire.lua -- wire side of the ledger mutations: field builders, host broadcast, peer apply for
-- VALIDATE / ADJUST / OP, and gap replay of whole-database SESSION operations.

local ns = _G.Hoardmark
local session, mut = ns.session, ns.mut

local wire = {}
ns.mutwire = wire

-- A whole-database op replayed from history or a watermark: only rows older than the op change,
-- so present rows already current at the snapshot sequence are never rolled back.
function session.applyHistoricalOp(op, seq)
	if op ~= "SESSION" then
		return 0
	end
	local touched = 0
	for _, row in pairs(session.state.rows) do
		if row.seq < seq then
			row.need = 0
			row.ip = nil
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
		if op == "SESSION" then
			list[#list + 1] = { op = op, seq = mark.seq, epoch = mark.epoch }
		end
	end
	table.sort(list, function(a, b)
		return a.seq < b.seq
	end)
	for _, mark in ipairs(list) do
		session.applyHistoricalOp(mark.op, mark.seq)
	end
	local stored = session.state.watermarks or {}
	for _, mark in ipairs(list) do
		if not stored[mark.op] or stored[mark.op].seq < mark.seq then
			stored[mark.op] = { epoch = mark.epoch, seq = mark.seq }
		end
	end
	session.state.watermarks = stored
end

local function rowFields(rows)
	local out = {}
	for _, row in ipairs(rows) do
		out[#out + 1] = ns.escapeField(row.name) .. "~" .. (row.need or 0)
	end
	return out
end

function wire.adjustFields(result)
	local entry = result.entry
	local fields = { result.epoch, result.seq, entry.actor, entry.target, entry.delta, entry.reason }
	for _, text in ipairs(rowFields(result.rows)) do
		fields[#fields + 1] = text
	end
	-- Trailing host log time, so peer entries converge identically.
	fields[#fields + 1] = entry.time or 0
	return fields
end

function wire.opFields(result)
	local entry = result.entry
	local fields = {
		result.epoch,
		result.seq,
		result.op,
		entry.actor,
		entry.reason,
		entry.delta,
		result.sessionStart or 0,
		result.gen or 0,
	}
	if result.op == "RESTORE" then
		fields[#fields + 1] = result.newest or 0
		fields[#fields + 1] = table.concat(result.voided or {}, ",")
		for _, row in ipairs(result.rows or {}) do
			fields[#fields + 1] = ns.escapeField(row.name) .. "~" .. (row.need or 0)
		end
	end
	-- Trailing host log time (field 9 on SESSION, after the rows on RESTORE),
	-- so peer entries converge identically with the host's.
	fields[#fields + 1] = entry.time or 0
	return fields
end

function wire.validateFields(result, drawId, link)
	local entry = result.entry
	return {
		drawId,
		result.epoch,
		result.seq,
		entry.target,
		result.tier,
		result.charged,
		result.row.need,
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

local function parseRows(fields, first, last)
	local rows = {}
	for index = first, last or #fields do
		local name, need = fields[index]:match("^(.-)~(%d+)$")
		if name then
			rows[#rows + 1] = { name = ns.unescapeField(name), need = tonumber(need) }
		end
	end
	return rows
end

function wire.onValidate(_, fields)
	local epoch, seq = tonumber(fields[2]), tonumber(fields[3])
	if not epoch or not seq then
		return
	end
	local charged, tier = tonumber(fields[6]), fields[5]
	local delta = ns.mut.deltaText(tier, charged)
	local entry = {
		epoch = epoch,
		seq = seq,
		time = tonumber(fields[8]) or 0,
		category = "award",
		actor = fields[9] or "",
		target = fields[4],
		delta = delta,
		reason = fields[10] or "",
		needAfter = tonumber(fields[7]) or 0,
	}
	gapHook(session.applyValidate(epoch, seq, fields[4], entry.needAfter, entry))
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
	-- The last field is always the trailing host log time; rows sit before it.
	local time = tonumber(fields[#fields]) or 0
	local rows = parseRows(fields, 7, #fields - 1)
	for _, entry in ipairs(rows) do
		local row = session.row(entry.name, true)
		row.need, row.seq = entry.need, seq
	end
	local single = rows[1] or { need = 0 }
	ns.logs.append({
		epoch = epoch,
		seq = seq,
		time = time,
		category = "adjust",
		actor = fields[3],
		target = fields[4],
		delta = fields[5],
		reason = fields[6],
		needAfter = single.need,
	})
	gapHook(status)
end

function wire.onOp(_, fields)
	local epoch, seq, op = tonumber(fields[1]), tonumber(fields[2]), fields[3]
	if not epoch or not seq or (op ~= "SESSION" and op ~= "RESTORE") then
		return
	end
	local status = session.advance(epoch, seq)
	if status == "stale" then
		return
	end
	local state = session.state
	local stamped = tonumber(fields[7]) or 0
	local time = op == "SESSION" and (tonumber(fields[9]) or 0) or 0
	if op == "SESSION" then
		state.partial = false
		for _, row in pairs(state.rows) do
			row.need = 0
			row.ip = nil
			row.seq = seq
		end
		session.stampSessionStart(stamped > 0 and stamped or nil)
		state.watermarks = state.watermarks or {}
		state.watermarks.SESSION = { epoch = epoch, seq = seq }
		-- History cleared everywhere into the host's new generation (field 8,
		-- always carried by the host's OP wire).
		if ns.history and ns.history.applyGen then
			local gen = tonumber(fields[8])
			if gen and gen >= 1 then
				ns.history.applyGen(gen)
			end
		end
		ns.logs.append({
			epoch = epoch,
			seq = seq,
			time = time,
			category = "session",
			actor = fields[4] or "",
			target = "All",
			delta = fields[6] or "",
			reason = fields[5] or "",
			needAfter = 0,
		})
	else
		-- RESTORE: the wire rows are the authoritative counters (replace, never
		-- merge); templates and logs stay local to each client. The history
		-- generation moves to the host's restored generation and the restored
		-- rolls are then pulled from the Master Looter through the normal pull.
		-- The last field is always the trailing host log time; rows sit before it.
		time = tonumber(fields[#fields]) or 0
		local rows = parseRows(fields, 11, #fields - 1)
		local restored = {}
		for _, row in ipairs(rows) do
			restored[row.name] = { need = row.need, seq = seq }
		end
		state.rows = restored
		session.stampSessionStart(stamped > 0 and stamped or nil)
		if ns.history then
			local gen = tonumber(fields[8])
			if gen and gen >= 1 then
				if ns.history.applyGen then
					ns.history.applyGen(gen)
				end
				local voided = {}
				for roll in tostring(fields[10] or ""):gmatch("%d+") do
					voided[#voided + 1] = tonumber(roll)
				end
				if ns.history.noteHead then
					ns.history.noteHead(gen, tonumber(fields[9]) or 0, voided)
				end
				if ns.history.fetchMissing then
					ns.history.fetchMissing()
				end
			end
		end
		ns.logs.append({
			epoch = epoch,
			seq = seq,
			time = time,
			category = "restore",
			actor = fields[4] or "",
			target = "All",
			delta = fields[6] or "",
			reason = fields[5] or "",
			needAfter = 0,
		})
	end
	gapHook(status)
end

ns.msgHandlers.VALIDATE = wire.onValidate
ns.msgHandlers.ADJUST = wire.onAdjust
ns.msgHandlers.OP = wire.onOp
wire.mut = mut
