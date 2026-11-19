-- mutations.lua -- Master Looter ledger mutations: award, reason-gated adjust, bulk, resets and
-- import swap. Every path bumps seq, appends one log entry, and returns the wire fields the
-- sender broadcasts. Peers apply the same results in mutwire.lua.

local ns = _G.Hoardmark

local mut = {
	REASON_MAX = 80,
	AMOUNT_MAX = 50000,
	STEP_DEFAULT = 100,
	STEP_MAX = 10000,
	PRESETS = { "Correction", "Attendance", "Boss kill", "Loot received", "Import baseline" },
}
ns.mut = mut

local function wallClock()
	return _G.GetServerTime and GetServerTime() or 0
end

function mut.drawOpen()
	return ns.draw ~= nil and ns.draw.isOpen ~= nil and ns.draw.isOpen() == true
end

-- nil when the Master Looter may change standings now, else the refusal text.
local function refusal(allowOpenDraw)
	if not ns.canHost() then
		return "only the Master Looter can change standings"
	end
	if not allowOpenDraw and mut.drawOpen() then
		return "a draw is open"
	end
	return nil
end

function mut.validReason(text)
	if type(text) ~= "string" then
		return nil, "a reason is required"
	end
	text = text:match("^%s*(.-)%s*$")
	if text == "" then
		return nil, "a reason is required"
	end
	if #text > mut.REASON_MAX then
		return nil, "reason is longer than 80 characters"
	end
	return text
end

function mut.validAmount(value)
	value = tonumber(value)
	if not value or value ~= math.floor(value) or value < 1 or value > mut.AMOUNT_MAX then
		return nil, "amount must be a whole number from 1 to 50000"
	end
	return value
end

function mut.getStep()
	return ns.session.state.step or mut.STEP_DEFAULT
end

function mut.setStep(value)
	value = tonumber(value) or mut.STEP_DEFAULT
	value = math.max(1, math.min(mut.STEP_MAX, math.floor(value)))
	ns.session.state.step = value
	return value
end

local function signed(amount)
	return (amount >= 0 and "+" or "") .. amount
end

-- One immutable log entry for the mutation just sealed.
function mut.entry(epoch, seq, category, target, delta, reason, row)
	return {
		epoch = epoch,
		seq = seq,
		time = wallClock(),
		category = category,
		actor = ns.playerName() or "",
		target = target,
		delta = delta,
		reason = reason or "",
		epAfter = row and row.ep or 0,
		ipAfter = row and row.ip or 0,
	}
end

local function sealed(category, target, delta, reason, row)
	local epoch, seq = ns.session.state.epoch, ns.session.state.seq
	local entry = mut.entry(epoch, seq, category, target, delta, reason, row)
	ns.logs.append(entry)
	return entry
end

-- The log text of an award: "+40 IP" for a charge, "free greed" or "free roll" for a free win.
function mut.deltaText(tier, charged)
	if charged > 0 then
		return "+" .. charged .. " IP"
	end
	return tier == ns.TIER.GREED and "free greed" or "free roll"
end

-- Validate and award: charge the winner and log it. Allowed while the draw is still open.
function mut.award(winner, tier, cost, link)
	local why = refusal(true)
	if why then
		return nil, why
	end
	local epoch, seq, row, charged = ns.session.charge(winner, tier, cost)
	local delta = mut.deltaText(tier, charged)
	local entry = sealed("award", winner, delta, link, row)
	return { epoch = epoch, seq = seq, row = row, charged = charged, entry = entry, tier = tier, cost = cost }
end

-- Signed single-player adjustment; values floor at zero and the clamped result is what logs.
function mut.adjust(name, category, delta, reason)
	local why = refusal(false)
	if why then
		return nil, why
	end
	local text, bad = mut.validReason(reason)
	if not text then
		return nil, bad
	end
	local amount, badAmount = mut.validAmount(math.abs(tonumber(delta) or 0))
	if not amount then
		return nil, badAmount
	end
	if category ~= "EP" and category ~= "IP" then
		return nil, "category must be EP or IP"
	end
	local row = ns.session.row(name, true)
	local field = category == "EP" and "ep" or "ip"
	local before = row[field]
	row[field] = math.max(0, before + (delta < 0 and -amount or amount))
	local epoch, seq = ns.session.bump()
	row.seq = seq
	local entry = sealed("adjust", name, signed(row[field] - before) .. " " .. category, text, row)
	return {
		epoch = epoch,
		seq = seq,
		entry = entry,
		category = category,
		rows = { { name = name, ep = row.ep, ip = row.ip } },
	}
end

-- +EP All / +IP All for the present members, one sequence for every affected row.
function mut.bulk(category, amount, reason, names)
	local why = refusal(false)
	if why then
		return nil, why
	end
	local text, bad = mut.validReason(reason)
	if not text then
		return nil, bad
	end
	local value, badAmount = mut.validAmount(amount)
	if not value then
		return nil, badAmount
	end
	if category ~= "EP" and category ~= "IP" then
		return nil, "category must be EP or IP"
	end
	local field = category == "EP" and "ep" or "ip"
	local epoch, seq = ns.session.bump()
	local rows = {}
	table.sort(names)
	for _, name in ipairs(names) do
		local row = ns.session.row(name, true)
		row[field] = row[field] + value
		row.seq = seq
		rows[#rows + 1] = { name = name, ep = row.ep, ip = row.ip }
	end
	local entry = sealed("bulk", "All", signed(value) .. " " .. category, text, { ep = 0, ip = 0 })
	return { epoch = epoch, seq = seq, entry = entry, category = category, rows = rows }
end

-- Whole-database operations: "RESET" restores 500/0 everywhere, "SESSION" zeroes IP only.
function mut.wholeDb(op, reason)
	local why = refusal(false)
	if why then
		return nil, why
	end
	local text, bad = mut.validReason(reason)
	if not text then
		return nil, bad
	end
	local state = ns.session.state
	local epoch, seq = ns.session.bump()
	for _, row in pairs(state.rows) do
		if op == "RESET" then
			row.ep, row.ip = ns.session.DEFAULT_EP, ns.session.DEFAULT_IP
		else
			row.ip = 0
		end
		row.seq = seq
	end
	local category = op == "RESET" and "reset" or "session"
	local delta = op == "RESET" and "500/0" or "IP 0"
	state.watermarks = state.watermarks or {}
	state.watermarks[op] = { epoch = epoch, seq = seq }
	local entry = sealed(category, "All", delta, text, { ep = 0, ip = 0 })
	return { epoch = epoch, seq = seq, entry = entry, op = op, importEpoch = state.importEpoch }
end

function mut.resetAll(reason)
	return mut.wholeDb("RESET", reason)
end

function mut.sessionReset(reason)
	return mut.wholeDb("SESSION", reason)
end

-- Import swap onto a fresh chain: the new epoch passes the highest seen, seq restarts at 1 with
-- the import itself as the first live entry, and the log starts empty. Returns the follow-up
-- present-subset snapshot and the export prompt flag.
function mut.importSwap(rows, reason, present)
	local why = refusal(false)
	if why then
		return nil, why
	end
	local text = mut.validReason(reason or "Import baseline") or "Import baseline"
	local state = ns.session.state
	local fresh = {}
	for name, row in pairs(rows) do
		fresh[name] = { ep = row.ep, ip = row.ip, seq = 1 }
	end
	local epoch = math.max(state.epoch, ns.session.highestVerified) + 1
	state.rows, state.logs = fresh, {}
	state.epoch, state.seq, state.importEpoch, state.partial = epoch, 1, epoch, false
	state.watermarks = {}
	ns.session.highestVerified = epoch
	local entry = sealed("import", "All", tostring(ns.session.count()) .. " rows", text, { ep = 0, ip = 0 })
	return {
		epoch = epoch,
		seq = 1,
		entry = entry,
		op = "IMPORT",
		importEpoch = epoch,
		followup = ns.session.snapshot(present),
		exportPrompt = true,
	}
end
