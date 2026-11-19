-- mutations.lua -- Master Looter ledger mutations: award, reason-gated IP adjust, new session and
-- import swap. Every path bumps seq, appends one log entry, and returns the wire fields the
-- sender broadcasts. Peers apply the same results in mutwire.lua.

local ns = _G.Hoardmark

local mut = {
	REASON_MAX = 80,
	AMOUNT_MAX = 50000,
	STEP_DEFAULT = 100,
	STEP_MAX = 10000,
	PRESETS = { "Correction", "Loot received", "Import baseline" },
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
	if ns.session and ns.session.loading then
		return "standings are loading"
	end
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
		ipAfter = row and row.ip or 0,
	}
end

local function sealed(category, target, delta, reason, row)
	local epoch, seq = ns.session.state.epoch, ns.session.state.seq
	local entry = mut.entry(epoch, seq, category, target, delta, reason, row)
	ns.logs.append(entry)
	return entry
end

-- The log text of an award: "+N IP" for a charge, else "free need", "free greed" or "free roll".
function mut.deltaText(tier, charged)
	if type(charged) == "number" and charged > 0 then
		return "+" .. math.floor(charged) .. " IP"
	end
	if tier == ns.TIER.NEED then
		return "free need"
	end
	return tier == ns.TIER.GREED and "free greed" or "free roll"
end

-- Validate and award: charge the winner and log it. Allowed while the draw is still open.
function mut.award(winner, tier, price, link)
	local why = refusal(true)
	if why then
		return nil, why
	end
	local epoch, seq, row, charged = ns.session.charge(winner, tier, price)
	local delta = mut.deltaText(tier, charged)
	local entry = sealed("award", winner, delta, link, row)
	return { epoch = epoch, seq = seq, row = row, charged = charged, entry = entry, tier = tier, price = charged }
end

-- Signed single-player IP adjustment; values floor at zero and the clamped result is what logs.
function mut.adjust(name, delta, reason)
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
	local row = ns.session.row(name, true)
	local before = row.ip
	row.ip = math.max(0, before + (delta < 0 and -amount or amount))
	local epoch, seq = ns.session.bump()
	row.seq = seq
	local entry = sealed("adjust", name, signed(row.ip - before) .. " IP", text, row)
	return {
		epoch = epoch,
		seq = seq,
		entry = entry,
		rows = { { name = name, ip = row.ip } },
	}
end

-- Whole-database operation: New session zeroes every tracked player's IP and stamps sessionStart.
function mut.wholeDb(reason)
	local why = refusal(false)
	if why then
		return nil, why
	end
	local text, bad = mut.validReason(reason)
	if not text then
		return nil, bad
	end
	if ns.backups and ns.backups.save then
		ns.backups.save("session", text)
	end
	local state = ns.session.state
	local epoch, seq = ns.session.bump()
	for _, row in pairs(state.rows) do
		row.ip = 0
		row.seq = seq
	end
	local started = ns.session.stampSessionStart()
	state.watermarks = state.watermarks or {}
	state.watermarks.SESSION = { epoch = epoch, seq = seq }
	local entry = sealed("session", "All", "IP 0", text, { ip = 0 })
	return {
		epoch = epoch,
		seq = seq,
		entry = entry,
		op = "SESSION",
		importEpoch = state.importEpoch,
		sessionStart = started,
	}
end

function mut.newSession(reason)
	return mut.wholeDb(reason)
end

-- Import swap onto a fresh chain: the new epoch passes the highest seen, seq restarts at 1 with
-- the import itself as the first live entry, and the log starts empty. Returns the follow-up
-- present-subset snapshot and the export prompt flag.
function mut.importSwap(rows, reason, present, sessionStart)
	local why = refusal(false)
	if why then
		return nil, why
	end
	local text = mut.validReason(reason or "Import baseline") or "Import baseline"
	if ns.backups and ns.backups.save then
		ns.backups.save("import", text)
	end
	local state = ns.session.state
	local fresh = {}
	for name, row in pairs(rows) do
		fresh[name] = { ip = row.ip, seq = 1 }
	end
	local epoch = math.max(state.epoch, ns.session.highestVerified) + 1
	state.rows, state.logs = fresh, {}
	state.epoch, state.seq, state.importEpoch, state.partial = epoch, 1, epoch, false
	state.watermarks = {}
	state.sessionStart = (type(sessionStart) == "number" and sessionStart > 0) and sessionStart or wallClock()
	ns.session.highestVerified = epoch
	local entry = sealed("import", "All", tostring(ns.session.count()) .. " rows", text, { ip = 0 })
	return {
		epoch = epoch,
		seq = 1,
		entry = entry,
		op = "IMPORT",
		importEpoch = epoch,
		sessionStart = state.sessionStart,
		followup = ns.session.snapshot(present),
		exportPrompt = true,
	}
end
