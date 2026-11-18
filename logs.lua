-- logs.lua -- immutable ledger log: ids are `epoch:seq`, inserted idempotently in (epoch, seq)
-- order, bounded to the newest 200. Log delivery never shares the ledger's stale-drop, so a
-- LOGENTRY following a VALIDATE at the same (epoch, seq) inserts once or dedups, never drops.

local ns = _G.Hoardmark

local logs = { WINDOW = 200, JOINER_SLICE = 50, PAGE = 10 }
ns.logs = logs

local FIELDS = { "epoch", "seq", "time", "category", "actor", "target", "delta", "reason", "epAfter", "ipAfter" }

local function list()
	local state = ns.session.state
	state.logs = state.logs or {}
	return state.logs
end

local function before(a, b)
	return a.epoch < b.epoch or (a.epoch == b.epoch and a.seq < b.seq)
end

function logs.id(entry)
	return entry.epoch .. ":" .. entry.seq
end

-- Returns true when the entry was new, false for a duplicate id.
function logs.append(entry)
	local entries = list()
	for index = #entries, 1, -1 do
		local existing = entries[index]
		if existing.epoch == entry.epoch and existing.seq == entry.seq then
			return false
		end
		if before(existing, entry) then
			table.insert(entries, index + 1, entry)
			if #entries > logs.WINDOW then
				table.remove(entries, 1)
			end
			return true
		end
	end
	table.insert(entries, 1, entry)
	if #entries > logs.WINDOW then
		table.remove(entries, 1)
	end
	return true
end

function logs.count()
	return #list()
end

-- Newest-first view for the Logs tab.
function logs.newestFirst()
	local entries, out = list(), {}
	for index = #entries, 1, -1 do
		out[#out + 1] = entries[index]
	end
	return out
end

-- The newest `count` entries, oldest-first (so a joiner appends them in order).
function logs.recent(count)
	local entries = list()
	local first = math.max(1, #entries - (count or logs.JOINER_SLICE) + 1)
	local out = {}
	for index = first, #entries do
		out[#out + 1] = entries[index]
	end
	return out
end

-- One page of up to 10 entries, newest page first; page 1 holds the newest entries.
function logs.page(number)
	local entries = list()
	local last = #entries - (number - 1) * logs.PAGE
	local first = math.max(1, last - logs.PAGE + 1)
	local out = {}
	for index = first, last do
		out[#out + 1] = entries[index]
	end
	return out
end

function logs.clear()
	ns.session.state.logs = {}
end

-- Read-only archive history imported from a string; never merged into live order.
function logs.setHistory(entries)
	ns.session.history = entries or {}
end

function logs.history()
	return ns.session.history or {}
end

function logs.toFields(entry)
	local fields = {}
	for index, name in ipairs(FIELDS) do
		fields[index] = entry[name]
	end
	return fields
end

function logs.fromFields(fields)
	local entry = {}
	for index, name in ipairs(FIELDS) do
		entry[name] = fields[index]
	end
	for _, name in ipairs({ "epoch", "seq", "time", "epAfter", "ipAfter" }) do
		entry[name] = tonumber(entry[name])
	end
	if not entry.epoch or not entry.seq or (entry.category or "") == "" then
		return nil
	end
	return entry
end

-- LOGENTRY wire message: host-authenticated by the router, inserted by id.
ns.msgHandlers = ns.msgHandlers or {}
ns.msgHandlers.LOGENTRY = function(_, fields)
	local entry = logs.fromFields(fields)
	if entry then
		logs.append(entry)
	end
end
