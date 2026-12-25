-- session.lua -- Need-counter ledger: integer rows { need, seq }, sessionStart stamp,
-- (epoch, seq) versioning, merge-never-replace adoption. State lives on the saved profile table
-- itself, so every in-memory write already mutates what the client flushes on logout or reload.
-- Balances saved before the counter (rows carrying ip) are ignored: they load as need 0.

local ns = _G.Hoardmark

local session = {
	DEFAULT_NEED = 0,
	ANOMALY_SPAN = 50,
}
ns.session = session

local function wallClock()
	return _G.GetServerTime and GetServerTime() or 0
end

local function freshState()
	return {
		epoch = 0,
		seq = 0,
		queueSeq = 0,
		partial = false,
		sessionStart = 0,
		rows = {},
		templates = {},
		logs = {},
		backups = {},
		historyRecords = {},
		historyGen = 1,
		historySeq = 0,
		historyVoided = {},
	}
end

session.state = freshState()
session.highestVerified = 0
session.anomalies = 0
session.loading = false
session.db = nil

-- Bind live state directly to db.profiles[key], filling any fields added since older saves.
function session.bind(db, key)
	db.profiles = db.profiles or {}
	local profile = db.profiles[key]
	if type(profile) ~= "table" then
		profile = freshState()
		db.profiles[key] = profile
	end
	for field, value in pairs(freshState()) do
		if profile[field] == nil then
			profile[field] = value
		end
	end
	-- Pre-counter saved rows carry ip instead of need: ignore the old balance.
	for _, stored in pairs(profile.rows) do
		if type(stored) == "table" then
			session.normalizeRow(stored)
		end
	end
	session.db = db
	session.state = profile
	session.key = key
	session.loading = false
	session.highestVerified = math.max(session.highestVerified, profile.epoch)
	if ns.queue and ns.queue.setRunState then
		ns.queue.setRunState("STOPPED")
	end
	return profile
end

function session.setLoading(db)
	session.db = db
	session.state = freshState()
	session.key = nil
	session.loading = true
	return session.state
end

-- Bind using the per-character remembered key and settled guild reading; stay loading if unsettled with no key.
-- profilebind.lua owns the key formats and loads before this file.
function session.loadSaved(db)
	return ns.profilebind.loadSaved(db)
end
ns.on("ADDON_LOADED", session.loadSaved)

-- A stored row loads as { need, seq }: a non-integer or negative need becomes 0 and
-- any pre-counter ip balance is dropped, never carried over.
function session.normalizeRow(row)
	row.ip = nil
	local need = row.need
	if type(need) ~= "number" or need ~= need or need < 0 then
		row.need = session.DEFAULT_NEED
	else
		row.need = math.floor(need)
	end
	if type(row.seq) ~= "number" then
		row.seq = 0
	end
	return row
end

-- The row for a player; a first-seen player starts at a 0 Need counter. Creating the first row stamps sessionStart.
function session.row(name, create)
	local state = session.state
	local rows = state.rows
	local row = rows[name]
	if row then
		return session.normalizeRow(row)
	end
	if create then
		if (state.sessionStart or 0) <= 0 and next(rows) == nil then
			state.sessionStart = wallClock()
		end
		row = { need = session.DEFAULT_NEED, seq = 0 }
		rows[name] = row
	end
	return row
end

function session.sessionStart()
	return session.state.sessionStart or 0
end

function session.stampSessionStart(stamp)
	local value = type(stamp) == "number" and stamp > 0 and stamp or wallClock()
	session.state.sessionStart = value
	return value
end

function session.epoch()
	return session.state.epoch
end

function session.seq()
	return session.state.seq
end

-- Next mutation id under the current epoch.
function session.bump()
	local state = session.state
	state.seq = state.seq + 1
	return state.epoch, state.seq
end

-- True when (epoch, seq) is strictly newer than the local view.
function session.isNewer(epoch, seq)
	local state = session.state
	return epoch > state.epoch or (epoch == state.epoch and seq > state.seq)
end

local function setEpoch(epoch)
	local state = session.state
	-- seq stays monotonic across claims so row stamps remain comparable within a chain.
	state.epoch = epoch
end

-- Handshake claim: only the resolved host raises the verified epoch; claims from anyone else
-- never move the live epoch, and claims far past local are logged as anomalies.
function session.noteClaim(epoch, fromHost)
	if type(epoch) ~= "number" then
		return false
	end
	if epoch > session.state.epoch + session.ANOMALY_SPAN then
		session.anomalies = session.anomalies + 1
		return false
	end
	if fromHost then
		session.highestVerified = math.max(session.highestVerified, epoch)
	end
	return fromHost == true
end

-- A claiming host or verified recovery: max(local, highest verified) + 1.
function session.claim(highestVerified)
	local base = math.max(session.state.epoch, session.highestVerified, highestVerified or 0)
	setEpoch(base + 1)
	session.highestVerified = session.state.epoch
	return session.state.epoch
end

-- Every other client adopts the resolved host's epoch exactly, never plus one.
function session.adoptEpoch(epoch)
	if type(epoch) ~= "number" or epoch < session.state.epoch then
		return false
	end
	setEpoch(epoch)
	session.highestVerified = math.max(session.highestVerified, epoch)
	return true
end

-- Sorted present-subset snapshot, with the scope marker and session start timestamp.
function session.snapshot(present)
	local state = session.state
	local names = {}
	for name in pairs(present or state.rows) do
		if state.rows[name] then
			names[#names + 1] = name
		end
	end
	table.sort(names)
	local rows = {}
	for index, name in ipairs(names) do
		local row = state.rows[name]
		rows[index] = { name = name, need = session.normalizeRow(row).need }
	end
	return {
		epoch = state.epoch,
		seq = state.seq,
		partial = true,
		sessionStart = state.sessionStart or 0,
		rows = rows,
		watermarks = state.watermarks or {},
		-- Roll-history head only (gen, newest rollSeq, voided among the newest 100);
		-- never any history records themselves (design D6).
		historyHead = (ns.history and ns.history.head and ns.history.head()) or nil,
	}
end

-- Merge a snapshot. Present rows are stamped with snapshot.seq; absent rows are always kept --
-- a present-subset snapshot never clears rows it does not carry.
-- opts.recovery marks the result partial when adopting a present-subset replica.
-- A plain adoption does not touch state.partial: the wire marker is a scope
-- marker (STATEFULL only ever carries present members), not the sender's flag.
function session.adopt(snapshot, opts)
	if not session.isNewer(snapshot.epoch, snapshot.seq) then
		return "stale"
	end
	local state = session.state
	for _, entry in ipairs(snapshot.rows) do
		local row = session.row(entry.name, true)
		row.need, row.seq = session.normalizeRow({ need = entry.need }).need, snapshot.seq
	end
	if type(snapshot.sessionStart) == "number" and snapshot.sessionStart > 0 then
		state.sessionStart = snapshot.sessionStart
	end
	if opts and opts.recovery and snapshot.partial then
		state.partial = true
	end
	state.epoch, state.seq = snapshot.epoch, snapshot.seq
	if snapshot.watermarks then
		session.applyWatermarks(snapshot.watermarks)
	end
	if snapshot.historyHead and ns.history and ns.history.noteHead then
		local head = snapshot.historyHead
		ns.history.noteHead(head.gen, head.newest, head.voided)
	end
	session.highestVerified = math.max(session.highestVerified, snapshot.epoch)
	return "applied"
end

function session.isPartial()
	return session.state.partial == true
end

function session.clearPartial()
	session.state.partial = false
end

-- Sealed win: a Need win charges exactly one Need point; Greed and Roll charge nothing.
-- Returns the (epoch, seq) of the mutation, the winner's row and the amount charged.
function session.charge(name, tier)
	local row = session.row(name, true)
	local charged = (tier == ns.TIER.NEED) and 1 or 0
	local epoch, seq = session.bump()
	row.need = row.need + charged
	row.seq = seq
	return epoch, seq, row, charged
end

-- Peer side of VALIDATE: apply the winner's resulting counter exactly once. Returns "stale"
-- for a duplicate or old message, "gap" when the sequence jumped (the caller requests state),
-- else "applied". A matching log entry is inserted atomically by id.
function session.applyValidate(epoch, seq, name, need, entry)
	if not session.isNewer(epoch, seq) then
		return "stale"
	end
	local gap = session.advance(epoch, seq) == "gap"
	local row = session.row(name, true)
	row.need, row.seq = session.normalizeRow({ need = need }).need, seq
	if entry then
		ns.logs.append(entry)
	end
	return gap and "gap" or "applied"
end

function session.count()
	local total = 0
	for _ in pairs(session.state.rows) do
		total = total + 1
	end
	return total
end

-- Move the local view to a newer (epoch, seq). Returns "stale" when it is not newer, "gap" when
-- the sequence jumped by more than one (the caller requests state), else "ok".
function session.advance(epoch, seq)
	if not session.isNewer(epoch, seq) then
		return "stale"
	end
	local state = session.state
	local gap = seq > state.seq + 1
	setEpoch(epoch)
	state.seq = seq
	session.highestVerified = math.max(session.highestVerified, epoch)
	return gap and "gap" or "ok"
end
