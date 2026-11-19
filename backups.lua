-- backups.lua -- local pre-mutation backup ring on the active profile (keeps the 3 newest).
-- Backups snapshot standings, templates and live logs via importexport.build("A") before
-- destructive ledger operations (New session, Import swap). Local only; never replicated.

local ns = _G.Hoardmark

local backups = { MAX = 3 }
ns.backups = backups

local function wallClock()
	return _G.GetServerTime and GetServerTime() or 0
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

-- Snapshot current profile state at the head of state.backups, keeping at most backups.MAX.
function backups.save(kind, reason)
	local ring = list()
	if not ring or not (ns.importexport and ns.importexport.build) then
		return nil
	end
	local entry = {
		time = wallClock(),
		kind = kind == "session" and "session" or "import",
		reason = type(reason) == "string" and reason or "",
		envelope = ns.importexport.build("A"),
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

-- Encode the newest backup as an importable LVR1: archive string.
function backups.string()
	local head = backups.newest()
	if not head or type(head.envelope) ~= "table" then
		return nil, "No backup yet"
	end
	if not (ns.importexport and ns.importexport.encode) then
		return nil, "the client codec is unavailable"
	end
	return ns.importexport.encode(head.envelope)
end
