-- session.lua -- session-scoped IP ledger: integer rows { ip, seq }, sessionStart stamp,
-- (epoch, seq) versioning, merge-never-replace adoption. State lives on the saved profile table
-- itself, so every in-memory write already mutates what the client flushes on logout or reload.

local ns = _G.Hoardmark

local session = {
	DEFAULT_IP = 0,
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
		importEpoch = 0,
		partial = false,
		sessionStart = 0,
		rows = {},
		templates = {},
		logs = {},
	}
end

session.state = freshState()
session.highestVerified = 0
session.anomalies = 0

-- Storage key: guild, realm and faction keep alts and guilds apart; a guildless host gets a
-- named local profile.
function session.profileKey()
	local guild = _G.GetGuildInfo and GetGuildInfo("player")
	local realm = (_G.GetNormalizedRealmName and GetNormalizedRealmName()) or "Realm"
	local faction = (_G.UnitFactionGroup and UnitFactionGroup("player")) or "Neutral"
	if type(guild) == "string" and guild ~= "" then
		return "guild:" .. guild .. "-" .. realm .. "-" .. faction
	end
	return "local:" .. tostring(ns.playerName() or UnitName("player") or "unknown") .. "-" .. faction
end

-- Bind the live state to the saved profile for this guild or local character.
function session.loadSaved(db)
	db.profiles = db.profiles or {}
	local key = session.profileKey()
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
	session.state = profile
	session.key = key
	session.highestVerified = math.max(session.highestVerified, profile.epoch)
	-- A fresh bind never resumes mid-chain: the queue starts STOPPED and the ML restarts.
	if ns.queue and ns.queue.setRunState then
		ns.queue.setRunState("STOPPED")
	end
	return profile
end
ns.on("ADDON_LOADED", session.loadSaved)

-- The row for a player; a first-seen player starts at 0 IP. Creating the first row stamps sessionStart.
function session.row(name, create)
	local state = session.state
	local rows = state.rows
	local row = rows[name]
	if not row and create then
		if (state.sessionStart or 0) <= 0 and next(rows) == nil then
			state.sessionStart = wallClock()
		end
		row = { ip = session.DEFAULT_IP, seq = 0 }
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
	-- seq stays monotonic across claims so row stamps remain comparable within a chain; only an
	-- import restarts it (mutations.importSwap), after clearing every older row.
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
		rows[index] = { name = name, ip = row.ip }
	end
	return {
		epoch = state.epoch,
		seq = state.seq,
		importEpoch = state.importEpoch,
		partial = true,
		sessionStart = state.sessionStart or 0,
		rows = rows,
		watermarks = state.watermarks or {},
	}
end

-- Merge a snapshot. Present rows are stamped with snapshot.seq; absent rows are kept unless the
-- snapshot carries a newer importEpoch, which clears them (and marks the database partial).
-- opts.recovery marks the result partial when adopting a present-subset replica.
function session.adopt(snapshot, opts)
	if not session.isNewer(snapshot.epoch, snapshot.seq) then
		return "stale"
	end
	local state = session.state
	if snapshot.importEpoch > state.importEpoch then
		local keep = {}
		for _, entry in ipairs(snapshot.rows) do
			keep[entry.name] = true
		end
		for name in pairs(state.rows) do
			if not keep[name] then
				state.rows[name] = nil
			end
		end
		state.importEpoch = snapshot.importEpoch
		state.partial = true
	end
	for _, entry in ipairs(snapshot.rows) do
		local row = session.row(entry.name, true)
		row.ip, row.seq = entry.ip, snapshot.seq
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
	session.highestVerified = math.max(session.highestVerified, snapshot.epoch)
	return "applied"
end

function session.isPartial()
	return session.state.partial == true
end

function session.clearPartial()
	session.state.partial = false
end

-- Sealed win: Need adds the priced charge to IP; Greed and Roll add zero. Returns the
-- (epoch, seq) of the mutation, the winner's row and the IP actually charged.
function session.charge(name, tier, price)
	local row = session.row(name, true)
	local amount = (type(price) == "number" and price > 0) and math.floor(price) or 0
	local charged = (tier == ns.TIER.NEED) and amount or 0
	local epoch, seq = session.bump()
	row.ip = row.ip + charged
	row.seq = seq
	return epoch, seq, row, charged
end

-- Peer side of VALIDATE: apply the winner's resulting IP exactly once. Returns "stale"
-- for a duplicate or old message, "gap" when the sequence jumped (the caller requests state),
-- else "applied". A matching log entry is inserted atomically by id.
function session.applyValidate(epoch, seq, name, ip, entry)
	if not session.isNewer(epoch, seq) then
		return "stale"
	end
	local gap = session.advance(epoch, seq) == "gap"
	local row = session.row(name, true)
	row.ip, row.seq = ip, seq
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
