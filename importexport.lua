-- importexport.lua -- the `LVR1:` envelope codec (no widgets). Session strings carry standings
-- only; archive strings add templates and the live log window. Import parses into a scratch
-- table, validates every row, and only then swaps the live database; any failure names its cause
-- and leaves live state untouched.

local ns = _G.Hoardmark

local ie = {
	HEADER = "LVR1:",
	FOREIGN_HEADER = "FVR1:",
	VERSION = 2,
	NAME_MAX = 64,
	VALUE_MAX = 99999999,
}
ns.importexport = ie

local function codec()
	return _G.C_EncodingUtil
end

local function compressionMethod()
	local enum = _G.Enum and Enum.CompressionMethod
	return enum and enum.Deflate or 0
end

-- Run one codec step; nil and empty results both count as failure.
local function step(fn, ...)
	local ok, result = pcall(fn, ...)
	if not ok or result == nil or result == "" then
		return nil
	end
	return result
end

local function sortedRows(rows)
	local names = {}
	for name in pairs(rows) do
		names[#names + 1] = name
	end
	table.sort(names)
	local list = {}
	for index, name in ipairs(names) do
		list[index] = { n = name, i = rows[name].ip }
	end
	return list
end

-- kind "S" (session) or "A" (archive). Every tracked player is included, absent ones too.
function ie.build(kind)
	local state = ns.session.state
	local envelope = {
		v = ie.VERSION,
		k = kind,
		epoch = state.epoch,
		partial = state.partial == true,
		sessionStart = state.sessionStart or 0,
		standings = sortedRows(state.rows),
	}
	if kind == "A" then
		local copy = {}
		for id, template in pairs(state.templates or {}) do
			copy[id] = template
		end
		envelope.templates = copy
		envelope.logs = ns.logs.recent(ns.logs.WINDOW)
	end
	return envelope
end

function ie.encode(envelope)
	local util = codec()
	if not util then
		return nil, "the client codec is unavailable"
	end
	local serialized = step(util.SerializeCBOR, envelope)
	if not serialized then
		return nil, "serialization failed"
	end
	local compressed = step(util.CompressString, serialized, compressionMethod())
	if not compressed then
		return nil, "compression failed"
	end
	local encoded = step(util.EncodeBase64, compressed)
	if not encoded then
		return nil, "base64 encoding failed"
	end
	return ie.HEADER .. encoded
end

function ie.export(kind)
	return ie.encode(ie.build(kind))
end

local function validInteger(value)
	return type(value) == "number" and value == math.floor(value) and value >= 0 and value <= ie.VALUE_MAX
end

local function validateStandings(list)
	if type(list) ~= "table" then
		return nil, "standings are missing"
	end
	local rows, seen = {}, {}
	for index, row in ipairs(list) do
		if type(row) ~= "table" or type(row.n) ~= "string" or row.n == "" or #row.n > ie.NAME_MAX then
			return nil, "row " .. index .. " has an invalid name"
		end
		if seen[row.n] then
			return nil, "row " .. index .. " repeats " .. row.n
		end
		if not validInteger(row.i) then
			return nil, "row " .. index .. " (" .. row.n .. ") has an invalid IP"
		end
		seen[row.n] = true
		rows[row.n] = { ip = row.i }
	end
	return rows
end

local LOG_STRINGS = { "category", "actor", "target", "delta", "reason" }

local function validateLogs(list)
	if type(list) ~= "table" then
		return nil, "logs are not a list"
	end
	for index, entry in ipairs(list) do
		if type(entry) ~= "table" or type(entry.epoch) ~= "number" or type(entry.seq) ~= "number" then
			return nil, "log entry " .. index .. " has no epoch and seq"
		end
		for _, field in ipairs(LOG_STRINGS) do
			if entry[field] ~= nil and type(entry[field]) ~= "string" then
				return nil, "log entry " .. index .. " has a bad " .. field
			end
		end
	end
	return list
end

-- Parse and validate into a scratch envelope. Never touches live state.
function ie.decode(text)
	if type(text) ~= "string" then
		return nil, "nothing to import"
	end
	text = text:match("^%s*(.-)%s*$")
	if text:sub(1, #ie.FOREIGN_HEADER) == ie.FOREIGN_HEADER then
		return nil, "FVR1 strings are not supported; export from Hoardmark instead"
	end
	if text:sub(1, #ie.HEADER) ~= ie.HEADER then
		return nil, "missing the LVR1: header"
	end
	local body = text:sub(#ie.HEADER + 1)
	if body == "" then
		return nil, "the string has no data after the header"
	end
	local util = codec()
	if not util then
		return nil, "the client codec is unavailable"
	end
	local compressed = step(util.DecodeBase64, body)
	if not compressed then
		return nil, "base64 decoding failed"
	end
	local serialized = step(util.DecompressString, compressed, compressionMethod())
	if not serialized then
		return nil, "decompression failed"
	end
	local envelope = step(util.DeserializeCBOR, serialized)
	if type(envelope) ~= "table" then
		return nil, "the data is corrupt"
	end
	if envelope.v ~= ie.VERSION then
		return nil, "unsupported version " .. tostring(envelope.v)
	end
	if envelope.k ~= "S" and envelope.k ~= "A" then
		return nil, "unknown string kind"
	end
	local rows, reason = validateStandings(envelope.standings)
	if not rows then
		return nil, reason
	end
	local scratch = {
		v = envelope.v,
		k = envelope.k,
		epoch = envelope.epoch,
		partial = envelope.partial == true,
		sessionStart = type(envelope.sessionStart) == "number" and envelope.sessionStart or 0,
		rows = rows,
	}
	if envelope.k == "A" then
		for id, template in pairs(envelope.templates or {}) do
			local clean, bad = ns.templates.validate(template)
			if type(id) ~= "number" or not clean then
				return nil, "template " .. tostring(id) .. ": " .. (bad or "item id must be a number")
			end
		end
		scratch.templates = envelope.templates or {}
		local logs, badLogs = validateLogs(envelope.logs or {})
		if not logs then
			return nil, badLogs
		end
		scratch.logs = logs
	end
	return scratch
end

-- Swap the database onto a fresh chain. Session strings keep local templates; archive strings
-- restore theirs and show the archived logs as read-only history. Returns the swap result for
-- the caller to broadcast (OP=IMPORT plus the present-subset follow-up).
function ie.import(text, present)
	local scratch, reason = ie.decode(text)
	if not scratch then
		return nil, reason
	end
	local result, refused = ns.mut.importSwap(scratch.rows, "Import baseline", present, scratch.sessionStart)
	if not result then
		return nil, refused
	end
	ns.session.state.partial = scratch.partial
	if scratch.k == "A" then
		ns.templates.replaceAll(scratch.templates)
		ns.logs.setHistory(scratch.logs)
	else
		ns.logs.setHistory({})
	end
	result.kind = scratch.k
	return result
end
