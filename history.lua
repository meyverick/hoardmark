-- history.lua -- per-client roll history (design D6): the host records every sealed roll
-- before CLOSE, peers build the same record from CLOSE, and a member who missed rolls
-- pulls them in pages (HISTREQ/HISTPAGE), Master Looter first. One generation-scoped ring
-- of the newest 100 records lives on the bound profile (state.history*); snapshots carry
-- only the head {gen, newest, voided among newest 100}. Later facts never rewrite a record.
--
-- Record: {rollSeq, gen, time, drawId, link, itemId, note, winner, tier, counterBefore,
-- u, tiedN, voided, resultLine, voters[]} with voters rows in the voters.lua codec (vote
-- and flags included). Read API for the History view (task 6.2): records() (newest
-- first, live array -- treat as read-only), count(), get(rollSeq), byDraw(drawId),
-- head(), gen(), missingRolls(), resultLine(record). Events: HISTORY_CHANGED(action,
-- payload) with action "stored" (payload record), "voided" (payload record or nil),
-- "head" (payload head table) and "reset" (payload nil). Mutations: storeRecord,
-- markVoided, voidByDraw (marks + broadcasts HISTVOID), noteHead, applyReset (the
-- reset operation task 5.2 triggers), applyGen (peer adopts an authoritative
-- generation), replaceRing (restore: backup records rewritten into a new
-- generation), fetchMissing. Nothing here is exported.

local ns = _G.Hoardmark

local history = {
	MAX_RECORDS = 100, -- ring size (design D6)
	PAGE_ROLLS = 5, -- rolls asked for per HISTREQ
	REASK_SECONDS = 10, -- requester re-ask cadence (matches the holder allowance)
	ALLOWANCE_SECONDS = 10, -- one honoured request per requester per holder
	MAX_UNANSWERED = 3, -- unanswered re-asks at one head before giving up
	REPLY_SLOT = 0.25, -- hash-slot delay step for non-Master-Looter holders
	PULL_SECONDS = 0.25, -- pull-logic cadence cap inside tick (holder flush stays per-frame)
}
ns.history = history

local TIER_NAME = { N = "Need", G = "Greed", R = "Roll" }

local pullNonce, pullLastAt, pullUnanswered, stoppedNewest = nil, -1000, 0, nil
local lastPageAt, lastPullRun = -1000, -1000
local lastServed = {}
local pendingReplies = {}
-- Page suppression (one sender per roll): a page heard (first chunk) or sent within
-- the allowance window is never sent again, so one holder answers one roll once.
local pageHeardAt, pageSentAt = {}, {}

local function wallClock()
	return math.floor((_G.GetServerTime and GetServerTime()) or (ns.now and ns.now()) or 0)
end

local function state()
	return ns.session and ns.session.state or nil
end

local function ensureState()
	local st = state()
	if not st then
		return nil
	end
	if type(st.historyRecords) ~= "table" then
		st.historyRecords = {}
	end
	if type(st.historyVoided) ~= "table" then
		st.historyVoided = {}
	end
	if type(st.historySeq) ~= "number" then
		st.historySeq = 0
	end
	if type(st.historyGen) ~= "number" then
		st.historyGen = 1
	end
	return st
end

local function currentGen()
	local st = ensureState()
	return st and st.historyGen or 1
end

local function isInteger(value)
	return type(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
		and math.floor(value) == value
end

local function dispatch(action, payload)
	if ns.dispatch then
		ns.dispatch("HISTORY_CHANGED", action, payload)
	end
end

local function drawOpen()
	return ns.draw ~= nil and ns.draw.isOpen ~= nil and ns.draw.isOpen() == true
end

-- One result line per sealed roll (design D6 record): why the winner won.
function history.resultLine(record)
	if type(record) ~= "table" or not record.winner or not record.tier then
		return "No winner: no votes to win."
	end
	local tierName = TIER_NAME[record.tier] or tostring(record.tier)
	if record.tier == "N" then
		local line = record.winner .. " won Need (lowest counter " .. tostring(record.counterBefore or 0) .. ")"
		if (tonumber(record.tiedN) or 0) > 1 then
			line = line .. "; tie broken by the draw"
		end
		return line
	end
	return record.winner
		.. " won "
		.. tierName
		.. " (random pick among "
		.. tostring(record.tiedN or 0)
		.. " "
		.. tierName
		.. " voters)"
end

-- Validate and detach one record; nil plus reason for anything malformed. Voter rows are
-- copied through voters.newRow so later edits to the caller's tables never reach the record.
local function normalizeRecord(input)
	if type(input) ~= "table" then
		return nil, "record is not a table"
	end
	local rollSeq = tonumber(input.rollSeq)
	local gen = tonumber(input.gen)
	if not isInteger(rollSeq) or rollSeq < 1 then
		return nil, "record rollSeq must be a positive integer"
	end
	if not isInteger(gen) or gen < 1 then
		return nil, "record gen must be a positive integer"
	end
	local time = tonumber(input.time) or 0
	if not isInteger(time) or time < 0 then
		return nil, "record time must be a non-negative integer"
	end
	local itemId = tonumber(input.itemId) or 0
	if not isInteger(itemId) or itemId < 0 then
		return nil, "record itemId is bad"
	end
	local winner = input.winner
	if winner ~= nil and winner ~= "" and type(winner) ~= "string" then
		return nil, "record winner is bad"
	end
	if winner == "" then
		winner = nil
	end
	local tier = input.tier
	if tier ~= nil and tier ~= "" then
		local char = ns.voters and ns.voters.tierChar(tier)
		local letter = char and char:upper() or nil
		if letter == nil or letter == "X" then
			return nil, "record tier is bad"
		end
		tier = letter
	else
		tier = nil
	end
	local u = tonumber(input.u) or 0
	local tiedN = tonumber(input.tiedN) or 0
	local counterBefore = tonumber(input.counterBefore)
	if counterBefore == nil and winner and ns.voters then
		local row = ns.voters.rowFor(input.voters or {}, winner)
		counterBefore = row and row.need or 0
	end
	counterBefore = counterBefore or 0
	if
		not isInteger(u)
		or u < 0
		or not isInteger(tiedN)
		or tiedN < 0
		or not isInteger(counterBefore)
		or counterBefore < 0
	then
		return nil, "record numbers are bad"
	end
	if type(input.drawId) ~= "string" and input.drawId ~= nil then
		return nil, "record drawId is bad"
	end
	if type(input.link) ~= "string" and input.link ~= nil then
		return nil, "record link is bad"
	end
	if type(input.note) ~= "string" and input.note ~= nil then
		return nil, "record note is bad"
	end
	local voters = {}
	for index, row in ipairs(input.voters or {}) do
		local copy = ns.voters and ns.voters.newRow(row)
		if not copy then
			return nil, "record voter " .. index .. " is bad"
		end
		voters[index] = copy
	end
	local record = {
		rollSeq = math.floor(rollSeq),
		gen = math.floor(gen),
		time = math.floor(time),
		drawId = input.drawId or "",
		link = input.link or "",
		note = type(input.note) == "string" and ns.UIStyle.Utf8Prefix(input.note, 42) or "",
		itemId = math.floor(itemId),
		winner = winner,
		tier = tier,
		u = math.floor(u),
		tiedN = math.floor(tiedN),
		counterBefore = math.floor(counterBefore),
		voided = input.voided == true,
		resultLine = type(input.resultLine) == "string" and input.resultLine or nil,
		voters = voters,
	}
	if record.resultLine == nil then
		record.resultLine = history.resultLine(record)
	end
	return record
end

local function adoptGen(newGen)
	local st = ensureState()
	st.historyGen = newGen
	st.historyRecords = {}
	st.historyVoided = {}
	st.historySeq = 0
	pullNonce, pullUnanswered, stoppedNewest = nil, 0, nil
	pageHeardAt, pageSentAt = {}, {}
end

function history.records()
	local st = ensureState()
	return st and st.historyRecords or {}
end

function history.count()
	return #history.records()
end

function history.get(rollSeq)
	for _, record in ipairs(history.records()) do
		if record.rollSeq == rollSeq then
			return record
		end
	end
	return nil
end

function history.byDraw(drawId)
	if type(drawId) ~= "string" or drawId == "" then
		return nil
	end
	for _, record in ipairs(history.records()) do
		if record.drawId == drawId then
			return record
		end
	end
	return nil
end

function history.gen()
	return currentGen()
end

-- Head for the full state snapshot: gen, newest rollSeq, voided numbers among the newest 100.
function history.head()
	local st = ensureState()
	if not st then
		return { gen = 1, newest = 0, voided = {} }
	end
	local newest = st.historySeq or 0
	local low = math.max(1, newest - history.MAX_RECORDS + 1)
	local voided = {}
	for roll in pairs(st.historyVoided) do
		if roll >= low then
			voided[#voided + 1] = roll
		end
	end
	table.sort(voided)
	return { gen = st.historyGen, newest = newest, voided = voided }
end

-- Store one record (host seal, peer CLOSE build, or a fetched page). Returns the stored
-- record, or nil plus a reason: the record's generation must equal ours -- a stale one
-- (sealed before a reset) and a future one are both refused here. Generation moves happen
-- only in noteHead, called by Master Looter traffic (CLOSE, snapshot head, its own pages)
-- and the host-driven recovery merge, never by a page a member merely carries a nonce for.
function history.storeRecord(input)
	local record, why = normalizeRecord(input)
	if not record then
		return nil, why
	end
	local st = ensureState()
	if record.gen ~= st.historyGen then
		return nil, "generation mismatch"
	end
	for _, existing in ipairs(st.historyRecords) do
		if existing.rollSeq == record.rollSeq then
			-- A duplicate may still carry news: a void update for the held
			-- record (the one change a duplicate page is allowed to make).
			if record.voided and not existing.voided then
				history.markVoided(record.gen, record.rollSeq)
			end
			return nil, "duplicate"
		end
	end
	if st.historyVoided[record.rollSeq] then
		record.voided = true
	end
	-- Keep the array rollSeq-descending (newest first, the records() contract):
	-- fetched pages can complete out of order, so a blind front insert would
	-- mis-order the list after a fetch.
	local pos = 1
	while pos <= #st.historyRecords and st.historyRecords[pos].rollSeq > record.rollSeq do
		pos = pos + 1
	end
	table.insert(st.historyRecords, pos, record)
	while #st.historyRecords > history.MAX_RECORDS do
		table.remove(st.historyRecords)
	end
	if record.rollSeq > st.historySeq then
		st.historySeq = record.rollSeq
	end
	dispatch("stored", record)
	return record
end

-- Merge a snapshot head: adopt a newer generation, raise the known newest rollSeq (a new
-- Master Looter continues from the highest it hears), and merge the voided list, marking
-- held rolls. Returns true when anything changed.
function history.noteHead(gen, newest, voidedList)
	gen = tonumber(gen)
	if not isInteger(gen) or gen < 1 then
		return false
	end
	local st = ensureState()
	if gen < st.historyGen then
		return false
	end
	local changed = false
	if gen > st.historyGen then
		adoptGen(gen)
		changed = true
	end
	newest = tonumber(newest)
	if isInteger(newest) and newest > st.historySeq then
		st.historySeq = math.floor(newest)
		changed = true
	end
	if type(voidedList) == "table" then
		for _, roll in ipairs(voidedList) do
			roll = tonumber(roll)
			if isInteger(roll) and roll >= 1 and not st.historyVoided[roll] then
				st.historyVoided[roll] = true
				changed = true
			end
		end
	end
	for _, record in ipairs(st.historyRecords) do
		if st.historyVoided[record.rollSeq] and not record.voided then
			record.voided = true
			changed = true
		end
	end
	if changed then
		dispatch("head", history.head())
	end
	return changed
end

-- Mark one roll voided in this generation (held record and the head list together).
-- Returns true when the mark is newly applied, the record when it already stood voided,
-- and false for a stale generation.
function history.markVoided(gen, roll)
	gen, roll = tonumber(gen), tonumber(roll)
	if not isInteger(gen) or not isInteger(roll) or roll < 1 then
		return false
	end
	local st = ensureState()
	if gen > st.historyGen then
		history.noteHead(gen, roll, {})
	end
	if gen ~= st.historyGen then
		return false
	end
	local changed = not st.historyVoided[roll]
	st.historyVoided[roll] = true
	local record = history.get(roll)
	if record and not record.voided then
		record.voided = true
		changed = true
	end
	if changed then
		dispatch("voided", record)
		return true
	end
	return record
end

-- Void the sealed roll of one draw (handoff Void): mark locally and tell the group.
function history.voidByDraw(drawId)
	local record = history.byDraw(drawId)
	if not record then
		return nil
	end
	history.markVoided(record.gen, record.rollSeq)
	if ns.canHost and ns.canHost() and ns.encode and ns.histVoidFields and ns.tx then
		local text = ns.encode("HISTVOID", ns.histVoidFields(record.gen, record.rollSeq))
		if text then
			ns.tx.enqueue(ns.tx.LANE_CONTROL, text)
		end
	end
	return record
end

-- The reset operation (task 5.2 triggers it): the generation rises, the ring and the
-- voided list clear, and every pre-reset record a stale holder offers later is refused.
function history.applyReset()
	local st = ensureState()
	adoptGen(st.historyGen + 1)
	dispatch("reset", nil)
	return st.historyGen
end

-- Peer side of a reset/restore operation: adopt the Master Looter's generation
-- exactly (the ring clears even when our generation somehow ran ahead), so the
-- restored rolls can be pulled under that generation. Returns true on a move.
function history.applyGen(gen)
	gen = tonumber(gen)
	if not isInteger(gen) or gen < 1 then
		return false
	end
	local st = ensureState()
	if gen == st.historyGen then
		return false
	end
	adoptGen(math.floor(gen))
	dispatch("reset", nil)
	return true
end

-- Restore (task 5.2): install backup records rewritten into a NEW generation
-- (current + 1, never the backup's own generation: peers already on a newer
-- generation would refuse every later roll). Roll numbers and the voided set
-- are preserved; malformed or duplicate records are skipped, never fatal.
-- `voidedRolls` may be a roll->true map (backup snapshots) or an array.
function history.replaceRing(records, voidedRolls)
	local st = ensureState()
	local newGen = (st and st.historyGen or 1) + 1
	local voidedSet = {}
	if type(voidedRolls) == "table" then
		for key, value in pairs(voidedRolls) do
			local roll = type(key) == "number" and key or tonumber(value)
			if isInteger(roll) and roll >= 1 then
				voidedSet[math.floor(roll)] = true
			end
		end
	end
	adoptGen(newGen)
	st = ensureState()
	local seen, newest = {}, 0
	for _, input in ipairs(records or {}) do
		if #st.historyRecords >= history.MAX_RECORDS then
			break
		end
		if type(input) == "table" then
			local copy = {}
			for field, value in pairs(input) do
				copy[field] = value
			end
			copy.gen = newGen
			local roll = tonumber(copy.rollSeq)
			if isInteger(roll) and voidedSet[math.floor(roll)] then
				copy.voided = true
			end
			local record = normalizeRecord(copy)
			if record and not seen[record.rollSeq] then
				seen[record.rollSeq] = true
				st.historyRecords[#st.historyRecords + 1] = record
				if record.rollSeq > newest then
					newest = record.rollSeq
				end
			end
		end
	end
	st.historySeq = newest
	st.historyVoided = voidedSet
	dispatch("reset", nil)
	return newGen
end

-- Host seal: assign the next rollSeq in this generation and store the record.
-- Called in drawhost.lock before the CLOSE broadcast, so peers build the same record.
function history.recordSeal(d, result, electionRecord, voterRows)
	local st = ensureState()
	local winnerRow = result.winner and ns.voters and ns.voters.rowFor(voterRows or {}, result.winner) or nil
	local record = {
		rollSeq = (st.historySeq or 0) + 1,
		gen = st.historyGen,
		time = wallClock(),
		drawId = d and d.id or "",
		link = d and d.link or "",
		note = d and d.note or "",
		itemId = d and d.itemId or 0,
		winner = result.winner,
		tier = result.tier,
		u = electionRecord and electionRecord.u or result.u or 0,
		tiedN = electionRecord and electionRecord.tiedN or result.tiedN or 0,
		counterBefore = winnerRow and winnerRow.need or 0,
		voided = false,
		voters = voterRows or {},
	}
	return history.storeRecord(record)
end

-- Record codec (design D7): fields after the HISTPAGE nonce/gen header are
-- rollSeq, time, drawId, link, itemId, winner, tier, u, tiedN, counterBefore,
-- voided (0/1), resultLine, note (the draw's 42-char Master Looter note),
-- then one voters-codec field per voter row.
function history.encodeRecordFields(record)
	local fields = {
		record.rollSeq,
		record.time or 0,
		record.drawId or "",
		record.link or "",
		record.itemId or 0,
		record.winner or "",
		record.tier or "",
		record.u or 0,
		record.tiedN or 0,
		record.counterBefore or 0,
		record.voided and 1 or 0,
		record.resultLine or history.resultLine(record),
		record.note or "",
	}
	for _, text in ipairs(ns.voters.encodeRows(record.voters or {}, true)) do
		fields[#fields + 1] = text
	end
	return fields
end

local function intField(value)
	local text = tostring(value)
	if not text:match("^%d+$") then
		return nil
	end
	return tonumber(text)
end

-- Parse record fields (after nonce/gen). gen is the page header's generation.
function history.decodeRecordFields(fields, gen)
	if type(fields) ~= "table" or #fields < 13 then
		return nil
	end
	local rollSeq, time, itemId = intField(fields[1]), intField(fields[2]), intField(fields[5])
	local u, tiedN, counterBefore = intField(fields[8]), intField(fields[9]), intField(fields[10])
	if
		not rollSeq
		or not time
		or not itemId
		or not u
		or not tiedN
		or not counterBefore
		or (fields[11] ~= "0" and fields[11] ~= "1" and fields[11] ~= 0 and fields[11] ~= 1)
	then
		return nil
	end
	local rowTexts = {}
	for index = 14, #fields do
		rowTexts[#rowTexts + 1] = tostring(fields[index])
	end
	local rows = ns.voters and ns.voters.decodeRows(rowTexts, true)
	if not rows then
		return nil
	end
	local record = normalizeRecord({
		rollSeq = rollSeq,
		gen = gen or 1,
		time = time,
		drawId = fields[3],
		link = fields[4],
		itemId = itemId,
		winner = fields[6] ~= "" and fields[6] or nil,
		tier = fields[7] ~= "" and fields[7] or nil,
		u = u,
		tiedN = tiedN,
		counterBefore = counterBefore,
		voided = tostring(fields[11]) == "1",
		resultLine = fields[12],
		note = fields[13],
		voters = rows,
	})
	return record
end

function history.pageFields(nonce, record)
	local fields = { nonce or "", record.gen }
	for _, field in ipairs(history.encodeRecordFields(record)) do
		fields[#fields + 1] = field
	end
	return fields
end

function history.decodePageFields(fields)
	local header = ns.readHistPageHeader and ns.readHistPageHeader(fields) or nil
	if not header then
		return nil
	end
	local recordFields = {}
	for index = 3, #fields do
		recordFields[#recordFields + 1] = fields[index]
	end
	local record = history.decodeRecordFields(recordFields, header.gen)
	if not record then
		return nil
	end
	return record, header
end

-- Rolls among the newest 100 (head newest minus held), newest first.
function history.missingRolls()
	local st = ensureState()
	local newest = st and st.historySeq or 0
	if newest < 1 then
		return {}
	end
	local held = {}
	for _, record in ipairs(history.records()) do
		held[record.rollSeq] = true
	end
	local low = math.max(1, newest - history.MAX_RECORDS + 1)
	local missing = {}
	for seq = newest, low, -1 do
		if not held[seq] then
			missing[#missing + 1] = seq
		end
	end
	return missing
end

-- Send one HISTREQ for the five newest missing rolls. Nothing while a draw is open.
function history.kick(force)
	if drawOpen() or not ns.encode or not ns.histReqFields or not ns.tx then
		return false
	end
	local st = ensureState()
	if #history.missingRolls() == 0 then
		pullNonce = nil
		return false
	end
	if stoppedNewest ~= nil and stoppedNewest == (st.historySeq or 0) and not force then
		return false
	end
	local now = ns.now()
	if pullNonce ~= nil and not force and now - pullLastAt < history.REASK_SECONDS then
		return false
	end
	local rolls = {}
	for index, seq in ipairs(history.missingRolls()) do
		if index > history.PAGE_ROLLS then
			break
		end
		rolls[index] = seq
	end
	pullNonce = ns.newNonce()
	if ns.solicited then
		ns.solicited[pullNonce] = now + 30
	end
	pullLastAt = now
	local text = ns.encode("HISTREQ", ns.histReqFields(pullNonce, st.historyGen, rolls))
	if text then
		ns.tx.enqueue(ns.tx.LANE_CONTROL, text)
		return true
	end
	return false
end

-- Ask again from scratch (History tab open, a fresh head, a test): clears the give-up.
function history.fetchMissing()
	stoppedNewest, pullUnanswered = nil, 0
	return history.kick(true)
end

local function pageKey(record)
	return record.gen .. ":" .. record.rollSeq
end

local function recentlySent(key)
	local now = ns.now()
	local heard = pageHeardAt[key]
	if heard and now - heard < history.ALLOWANCE_SECONDS then
		return true
	end
	local sent = pageSentAt[key]
	return sent ~= nil and now - sent < history.ALLOWANCE_SECONDS
end
-- One HISTPAGE per record on the lowest send lane, suppressed per roll (the stamped
-- send time covers the seconds the paced lane still needs to drain its chunks).
function history.sendPages(nonce, records)
	for _, record in ipairs(records or {}) do
		local key = pageKey(record)
		if not recentlySent(key) and ns.chunk and ns.tx then
			local messages = ns.chunk("HISTPAGE", ns.newNonce(), history.pageFields(nonce, record))
			if messages then
				pageSentAt[key] = ns.now()
				ns.tx.enqueueAll(ns.tx.LANE_LOGS, messages)
			end
		end
	end
end

-- Chunk observer (protocol.lua): the first HISTPAGE chunk already carries nonce/gen/rollSeq,
-- so holders cancel a pending send of that roll as soon as another holder starts sending it.
local function onHistChunk(kind, _, message)
	if kind ~= "HISTPAGE" or message.part ~= 1 then
		return
	end
	local nonce, gen, roll = tostring(message.body):match("^([^|]*)|([^|]*)|([^|]*)")
	gen, roll = tonumber(gen), tonumber(roll)
	if not nonce or nonce == "" or not gen or not roll then
		return
	end
	pageHeardAt[gen .. ":" .. roll] = ns.now()
	for _, pending in ipairs(pendingReplies) do
		if pending.nonce == nonce then
			for index = #pending.records, 1, -1 do
				local record = pending.records[index]
				if record.gen == gen and record.rollSeq == roll then
					table.remove(pending.records, index)
				end
			end
		end
	end
end

local function hashSlot(text)
	local h = 7
	for index = 1, #text do
		h = (h * 31 + text:byte(index)) % 2147483647
	end
	return h % 8
end

-- Holder side: honour one request per requester per allowance window, send nothing
-- while a draw is open, Master Looter first and other holders after the hash-slot delay.
function history.onHistReq(sender, fields)
	local req = ns.readHistReq and ns.readHistReq(fields)
	if not req then
		return
	end
	if ns.isGroupMember and sender and not ns.isGroupMember(sender) then
		return
	end
	if req.gen ~= currentGen() then
		return
	end
	if drawOpen() then
		return
	end
	local requester = (ns.canonical and ns.canonical(sender)) or sender
	local now = ns.now()
	local last = lastServed[requester]
	if last and now - last < history.ALLOWANCE_SECONDS then
		return
	end
	lastServed[requester] = now
	local records = {}
	for _, seq in ipairs(req.rolls) do
		local record = history.get(seq)
		if record and not recentlySent(pageKey(record)) then
			records[#records + 1] = record
		end
	end
	if #records == 0 then
		return
	end
	-- The Master Looter answers at once; other holders wait at least one slot so the
	-- Master Looter's first chunks land (and cancel their pendings) before they flush.
	local delay = 0
	if not (ns.canHost and ns.canHost()) then
		delay = (hashSlot((ns.playerName() or "") .. req.nonce) + 1) * history.REPLY_SLOT
	end
	pendingReplies[#pendingReplies + 1] = { when = now + delay, nonce = req.nonce, records = records }
	if delay == 0 then
		history.tick()
	end
end

-- Solicited pages only (the router also enforces host-or-solicited for HISTPAGE).
-- A page from anyone but the Master Looter may only carry our own generation: a
-- forged future generation never clears the ring (the request nonce is public).
function history.onHistPage(sender, fields)
	local record, header = history.decodePageFields(fields)
	if not record then
		return
	end
	local solicited = ns.solicitedValid and ns.solicitedValid(header.nonce)
	local fromHost = ns.isHostSender and ns.isHostSender(sender)
	if not solicited and not fromHost then
		return
	end
	if record.gen ~= currentGen() then
		if not fromHost then
			return
		end
		history.noteHead(record.gen, record.rollSeq, {})
	end
	if header.nonce == pullNonce then
		lastPageAt = ns.now()
		pullUnanswered = 0
	end
	history.storeRecord(record)
end

function history.onHistVoid(sender, fields)
	local void = ns.readHistVoid and ns.readHistVoid(fields)
	if not void then
		return
	end
	if void.gen ~= currentGen() and not (ns.isHostSender and ns.isHostSender(sender)) then
		return
	end
	history.markVoided(void.gen, void.roll)
end

function history.tick()
	local now = ns.now()
	if #pendingReplies > 0 and not drawOpen() then
		local remaining = {}
		for _, pending in ipairs(pendingReplies) do
			if now >= pending.when then
				history.sendPages(pending.nonce, pending.records)
			else
				remaining[#remaining + 1] = pending
			end
		end
		pendingReplies = remaining
	end
	if drawOpen() then
		return
	end
	-- Pull logic at most a few times a second (holder flushes above stay per-frame).
	if now - lastPullRun < history.PULL_SECONDS then
		return
	end
	lastPullRun = now
	local st = ensureState()
	if #history.missingRolls() == 0 then
		pullNonce, pullUnanswered, stoppedNewest = nil, 0, nil
		return
	end
	local newest = st.historySeq or 0
	if stoppedNewest ~= nil then
		if stoppedNewest == newest then
			return
		end
		stoppedNewest, pullUnanswered, pullNonce = nil, 0, nil
	end
	if pullNonce == nil then
		history.kick(false)
		return
	end
	if now - pullLastAt >= history.REASK_SECONDS then
		if lastPageAt < pullLastAt then
			pullUnanswered = pullUnanswered + 1
			if pullUnanswered >= history.MAX_UNANSWERED then
				stoppedNewest = newest
				pullNonce = nil
				return
			end
		else
			pullUnanswered = 0
		end
		history.kick(false)
	end
end

function history.reset()
	pullNonce, pullLastAt, pullUnanswered, stoppedNewest, lastPageAt = nil, -1000, 0, nil, -1000
	lastPullRun = -1000
	lastServed, pendingReplies = {}, {}
	pageHeardAt, pageSentAt = {}, {}
end

ns.msgHandlers = ns.msgHandlers or {}
ns.msgHandlers.HISTREQ = history.onHistReq
ns.msgHandlers.HISTPAGE = history.onHistPage
ns.msgHandlers.HISTVOID = history.onHistVoid
ns.chunkObservers = ns.chunkObservers or {}
ns.chunkObservers[#ns.chunkObservers + 1] = onHistChunk

local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function()
	history.tick()
end)
