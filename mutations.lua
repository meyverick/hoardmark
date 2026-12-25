-- mutations.lua -- Master Looter ledger mutations: award, reason-gated Need adjust,
-- manual reset and restore-last-backup. Every path bumps seq, appends one log entry, and
-- returns the wire fields the sender broadcasts. Peers apply the same results in
-- mutwire.lua. Reset and restore share bulkRefusal (draw, pending handoff, combat).

local ns = _G.Hoardmark

local mut = {
	REASON_MAX = 80,
	AMOUNT_MAX = 100,
	STEP_DEFAULT = 1,
	STEP_MAX = 10,
	PRESETS = { "Correction", "Loot received" },
}
ns.mut = mut

local function wallClock()
	return _G.GetServerTime and GetServerTime() or 0
end

function mut.drawOpen()
	return ns.draw ~= nil and ns.draw.isOpen ~= nil and ns.draw.isOpen() == true
end

local function deepCopy(value, depth)
	if type(value) ~= "table" then
		return value
	end
	depth = depth or 1
	if depth > 16 then
		return nil
	end
	local out = {}
	for key, entry in pairs(value) do
		local copied = deepCopy(entry, depth + 1)
		if type(entry) == "table" and copied == nil then
			return nil
		end
		out[key] = copied
	end
	return out
end

local function combatLocked()
	if ns.UIStyle and ns.UIStyle.InCombat and ns.UIStyle.InCombat() then
		return true
	end
	return _G.InCombatLockdown ~= nil and InCombatLockdown() == true
end

local function handoffPending()
	if ns.handoff and ns.handoff.count then
		return ns.handoff.count() > 0
	end
	local pending = ns.session and ns.session.state and ns.session.state.pendingHandoffs
	return type(pending) == "table" and #pending > 0
end

-- nil when the Master Looter may reset or restore now, else the refusal text.
-- Order is fixed so the named reason is stable: loading, role, draw, handoff, combat.
function mut.bulkRefusal()
	if ns.session and ns.session.loading then
		return "standings are loading"
	end
	if not ns.canHost() then
		return "only the Master Looter can change standings"
	end
	if mut.drawOpen() then
		return "a draw is open"
	end
	if handoffPending() then
		return "a handoff is pending"
	end
	if combatLocked() then
		return "not available in combat"
	end
	return nil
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
	if not allowOpenDraw and combatLocked() then
		return "not available in combat"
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
		return nil, "amount must be a whole number from 1 to 100"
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
		needAfter = row and row.need or 0,
	}
end

local function sealed(category, target, delta, reason, row)
	local epoch, seq = ns.session.state.epoch, ns.session.state.seq
	local entry = mut.entry(epoch, seq, category, target, delta, reason, row)
	ns.logs.append(entry)
	return entry
end

-- The log text of an award: "+1 Need" for a Need win, else "free greed" or "free roll".
function mut.deltaText(tier, charged)
	if tier == ns.TIER.NEED then
		local amount = (type(charged) == "number" and charged > 0) and math.floor(charged) or 1
		return "+" .. amount .. " Need"
	end
	return tier == ns.TIER.GREED and "free greed" or "free roll"
end

-- Validate and award: charge the winner and log it. A Need win charges exactly one
-- point; Greed and Roll charge nothing. Allowed while the draw is still open.
function mut.award(winner, tier, link)
	local why = refusal(true)
	if why then
		return nil, why
	end
	local epoch, seq, row, charged = ns.session.charge(winner, tier)
	local delta = mut.deltaText(tier, charged)
	local entry = sealed("award", winner, delta, link, row)
	return { epoch = epoch, seq = seq, row = row, charged = charged, entry = entry, tier = tier }
end

-- Signed single-player Need adjustment; values floor at zero and the clamped result is what logs.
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
	local before = row.need
	row.need = math.max(0, before + (delta < 0 and -amount or amount))
	local epoch, seq = ns.session.bump()
	row.seq = seq
	local entry = sealed("adjust", name, signed(row.need - before) .. " Need", text, row)
	return {
		epoch = epoch,
		seq = seq,
		entry = entry,
		rows = { { name = name, need = row.need } },
	}
end

-- Whole-database operation: reset zeroes every tracked player's counter (absent
-- members included), stamps sessionStart, and clears roll history into a new
-- generation. A native backup is taken first; refused during a draw, with a
-- pending handoff, or in combat (bulkRefusal).
function mut.wholeDb(reason)
	local why = mut.bulkRefusal()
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
		row.need = 0
		row.ip = nil
		row.seq = seq
	end
	local started = ns.session.stampSessionStart()
	state.partial = false
	state.watermarks = state.watermarks or {}
	state.watermarks.SESSION = { epoch = epoch, seq = seq }
	local gen = 1
	if ns.history and ns.history.applyReset then
		gen = ns.history.applyReset()
	end
	local entry = sealed("session", "All", "Need 0", text, { need = 0 })
	return {
		epoch = epoch,
		seq = seq,
		entry = entry,
		op = "SESSION",
		sessionStart = started,
		gen = gen,
	}
end

function mut.newSession(reason)
	return mut.wholeDb(reason)
end

function mut.reset(reason)
	return mut.wholeDb(reason)
end

-- Restore the newest native backup: counters, templates, live logs and roll
-- history return, with the history rewritten into a new generation so peers
-- accept it and later rolls. The state being replaced is backed up first, so
-- restoring again undoes this restore. Local only; actions replicates it.
function mut.restoreLastBackup()
	local why = mut.bulkRefusal()
	if why then
		return nil, why
	end
	if not (ns.backups and ns.backups.newest) then
		return nil, "No backup yet"
	end
	local head = ns.backups.newest()
	if not head or type(head.snapshot) ~= "table" then
		return nil, "No backup yet"
	end
	local snapshot = head.snapshot
	if ns.backups.save then
		ns.backups.save("restore", head.reason or "")
	end
	local state = ns.session.state
	local epoch, seq = ns.session.bump()
	local rows, wireRows = {}, {}
	for _, row in ipairs(snapshot.standings or {}) do
		if type(row) == "table" and type(row.name) == "string" and row.name ~= "" then
			local need = ns.session.normalizeRow({ need = row.need }).need
			rows[row.name] = { need = need, seq = seq }
			wireRows[#wireRows + 1] = { name = row.name, need = need }
		end
	end
	state.rows = rows
	state.templates = deepCopy(snapshot.templates or {}) or {}
	state.logs = deepCopy(snapshot.logs or {}) or {}
	state.sessionStart = snapshot.sessionStart or 0
	state.partial = snapshot.partial == true
	local backupHistory = type(snapshot.history) == "table" and snapshot.history or {}
	local gen = 1
	if ns.history and ns.history.replaceRing then
		gen = ns.history.replaceRing(backupHistory.records or {}, backupHistory.voided or {})
	end
	local historyHead = (ns.history and ns.history.head and ns.history.head()) or { gen = gen, newest = 0, voided = {} }
	local reasonText = "Restore last backup"
	if type(head.reason) == "string" and head.reason ~= "" then
		reasonText = reasonText .. ": " .. head.reason
	end
	reasonText = ns.UIStyle.Utf8Prefix(reasonText, mut.REASON_MAX)
	local entry = sealed("restore", "All", "restored", reasonText, { need = 0 })
	return {
		epoch = epoch,
		seq = seq,
		entry = entry,
		op = "RESTORE",
		sessionStart = state.sessionStart,
		gen = historyHead.gen,
		newest = historyHead.newest,
		voided = historyHead.voided,
		rows = wireRows,
		backupReason = head.reason or "",
	}
end
