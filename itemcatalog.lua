-- itemcatalog.lua -- read-only Rare+ item catalog fed by the generated data/items_*.lua shards.
-- Each shard calls `feed` once with record strings "<id>:<quality>:<name>;" (name escapes `\` as
-- `\\` and `;` as `\;`; colons inside the name are literal). Decoding is lazy: it runs on the
-- first get/search/first/itemEntry, then the store seals (a later feed is refused: no-op, false).
-- Backwards compatible with the retired data/items.lua: ns.ATTRIBUTION_URL, ns.items (decoded
-- {id, name, quality} entries sorted by id) and ns.itemEntry(id) keep their shapes.

local ns = _G.Hoardmark

local catalog = {}
ns.itemCatalog = catalog

ns.ATTRIBUTION_URL = "https://foreverdb.net"
ns.items = {}

local raw = {}
local store = nil

local function copyEntry(entry)
	return { id = entry.id, name = entry.name, quality = entry.quality }
end

-- Encode one record: "<id>:<quality>:<escapedName>;" with `\` then `;` escaped in the name.
function catalog.encodeRecord(id, quality, name)
	if type(id) ~= "number" or type(quality) ~= "number" or type(name) ~= "string" then
		return nil
	end
	local escaped = name:gsub("\\", "\\\\"):gsub(";", "\\;")
	return tostring(math.floor(id)) .. ":" .. tostring(math.floor(quality)) .. ":" .. escaped .. ";"
end

-- Inverse of encodeRecord; nil for a malformed record. Only the first two colons delimit.
function catalog.decodeRecord(record)
	if type(record) ~= "string" then
		return nil
	end
	local first = record:find(":", 1, true)
	if not first then
		return nil
	end
	local second = record:find(":", first + 1, true)
	if not second then
		return nil
	end
	local id = tonumber(record:sub(1, first - 1))
	local quality = tonumber(record:sub(first + 1, second - 1))
	if not id or not quality then
		return nil
	end
	local body = record:sub(second + 1)
	if body:sub(-1) == ";" then
		body = body:sub(1, -2)
	end
	local name = body:gsub("\\(.)", "%1")
	return { id = id, name = name, quality = quality }
end

-- Called once per generated shard: buffer raw records. Refused (false, no-op) once decoded.
function catalog.feed(records)
	if store then
		return false
	end
	if type(records) == "string" then
		records = { records }
	end
	if type(records) ~= "table" then
		return false
	end
	for _, record in ipairs(records) do
		if type(record) == "string" then
			raw[#raw + 1] = record
		end
	end
	return true
end

local function decode()
	if store then
		return store
	end
	local byId, entries = {}, {}
	for _, record in ipairs(raw) do
		local entry = catalog.decodeRecord(record)
		if entry and not byId[entry.id] then
			byId[entry.id] = entry
			entries[#entries + 1] = entry
		end
	end
	table.sort(entries, function(a, b)
		return a.id < b.id
	end)
	store = { byId = byId, entries = entries }
	for _, entry in ipairs(entries) do
		-- Backwards-compatible list holds copies: mutating ns.items cannot reach the store.
		ns.items[#ns.items + 1] = copyEntry(entry)
	end
	return store
end

-- True once the first get/search/first/itemEntry has decoded (and sealed) the store.
function catalog.decoded()
	return store ~= nil
end

-- One catalog entry by id (a copy, so callers can never mutate the store), or nil.
function catalog.get(id)
	id = tonumber(id)
	if not id then
		return nil
	end
	local entry = decode().byId[id]
	return entry and copyEntry(entry) or nil
end

-- Case-insensitive name substring or numeric-id prefix match, ascending by id. `limit`
-- (default 100) caps the result; an empty query matches nothing. Entries are copies.
function catalog.search(query, limit)
	if type(query) ~= "string" or query == "" then
		return {}
	end
	if type(limit) ~= "number" or limit < 1 then
		limit = 100
	end
	limit = math.floor(limit)
	local needle = query:lower()
	local numeric = query:match("^%d+$") ~= nil
	local out = {}
	for _, entry in ipairs(decode().entries) do
		local byName = entry.name:lower():find(needle, 1, true) ~= nil
		local byId = numeric and tostring(entry.id):sub(1, #query) == query
		if byName or byId then
			out[#out + 1] = copyEntry(entry)
			if #out >= limit then
				break
			end
		end
	end
	return out
end

-- Copies of the first `limit` entries by ascending id. `limit` clamps like search's (default
-- 100; non-number or <1 falls back to 100) and forces the lazy decode on first call; the loop
-- never runs past the returned prefix. Deterministic before and after any search.
function catalog.first(limit)
	if type(limit) ~= "number" or limit < 1 then
		limit = 100
	end
	limit = math.floor(limit)
	local entries = decode().entries
	local out = {}
	for index = 1, math.min(limit, #entries) do
		out[#out + 1] = copyEntry(entries[index])
	end
	return out
end

-- Backwards-compatible lookup over the decoded catalog (replaces data/items.lua).
function ns.itemEntry(id)
	return catalog.get(id)
end
