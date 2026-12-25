-- backups.lua -- local pre-mutation backup ring on the active profile (keeps the 3 newest).
-- Each entry is a native snapshot of the state it replaced: standings rows, templates,
-- the live log window and the roll history, deep-copied so later edits never reach back
-- into it. The ring itself is local only and never turned into a string; restoring is a
-- ledger operation (mutations.restoreLastBackup: refusals, new history generation, seq
-- bump and log entry) and actions.restoreLastBackup replicates the restored counters.
-- Restoring first saves the state it replaces, so a restore is itself undoable.

local ns = _G.Hoardmark

local backups = { MAX = 3 }
ns.backups = backups

local function wallClock()
	return _G.GetServerTime and GetServerTime() or 0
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

local function list()
	local state = ns.session and ns.session.state
	if not state then
		return nil
	end
	if type(state.backups) ~= "table" then
		state.backups = {}
	end
	return state.backups
end

-- A detached copy of the profile's standings, templates and live logs, right now.
local function snapshotState()
	local state = ns.session.state
	local standings = {}
	for name, row in pairs(state.rows or {}) do
		standings[#standings + 1] = { name = name, need = row.need or 0, seq = row.seq }
	end
	table.sort(standings, function(a, b)
		return a.name < b.name
	end)
	local templates = {}
	for id, template in pairs(state.templates or {}) do
		templates[id] = deepCopy(template)
	end
	local logs = {}
	if ns.logs and ns.logs.recent then
		logs = deepCopy(ns.logs.recent(ns.logs.WINDOW)) or {}
	end
	-- Roll history rides along so a restore can put the rolls back (task 5.2);
	-- the snapshot stores the detached ring plus its generation and voided set.
	local history = {
		gen = state.historyGen or 1,
		seq = state.historySeq or 0,
		records = deepCopy(state.historyRecords or {}) or {},
		voided = deepCopy(state.historyVoided or {}) or {},
	}
	return {
		standings = standings,
		templates = templates,
		logs = logs,
		history = history,
		sessionStart = state.sessionStart or 0,
		partial = state.partial == true,
	}
end
backups.snapshot = snapshotState

-- Snapshot current profile state at the head of state.backups, keeping at most backups.MAX.
function backups.save(kind, reason)
	local ring = list()
	if not ring or not (ns.session and ns.session.state) then
		return nil
	end
	local entry = {
		time = wallClock(),
		kind = type(kind) == "string" and kind or "session",
		reason = type(reason) == "string" and reason or "",
		snapshot = snapshotState(),
	}
	table.insert(ring, 1, entry)
	while #ring > backups.MAX do
		table.remove(ring)
	end
	return entry
end

function backups.newest()
	local ring = list()
	return ring and ring[1] or nil
end

function backups.count()
	local ring = list()
	return ring and #ring or 0
end

-- Apply the newest snapshot through the ledger operation (mutations owns the
-- refusals, the seq bump, the log entry and the new history generation). This
-- entry point stays local-only for compatibility; interface code calls
-- actions.restoreLastBackup, which also replicates the restored counters.
function backups.restoreNewest()
	if ns.mut and ns.mut.restoreLastBackup then
		local result, why = ns.mut.restoreLastBackup()
		if not result then
			return nil, why
		end
		return true
	end
	return nil, "No backup yet"
end
