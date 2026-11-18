-- sync.lua -- replica traffic: present-subset standings (STATEFULL), the staged queue
-- (QUEUESTATE) and paged logs (LOGSYNC / REQLOGS). The host answers routine joins; any client may
-- answer a nonce-scoped recovery solicitation. Every reply leads with its nonce field.

local ns = _G.Hoardmark

local sync = { LOG_PAGES = 5, ENTRY_FIELDS = 10, QUEUE_FIELDS = 8 }
ns.sync = sync

local lastLogAnswer = -1000
local logsRequested = false
local lastResyncKey, lastResyncAt = nil, -1000
sync.RESYNC_INTERVAL = 5

local function presentSet()
	local set = { [ns.playerName() or ""] = true }
	for _, member in ipairs(ns.roster()) do
		set[member.name] = true
	end
	return set
end

local function watermarkText(marks)
	local parts = {}
	for op, mark in pairs(marks or {}) do
		parts[#parts + 1] = op .. ":" .. mark.epoch .. ":" .. mark.seq
	end
	table.sort(parts)
	return table.concat(parts, ",")
end

local function readWatermarks(text)
	local marks = {}
	for op, epoch, seq in (text or ""):gmatch("(%a+):(%d+):(%d+)") do
		marks[op] = { epoch = tonumber(epoch), seq = tonumber(seq) }
	end
	return marks
end

-- Present-subset standings with the scope marker, importEpoch baseline and watermarks.
function sync.stateFullFields(nonce)
	local snap = ns.session.snapshot(presentSet())
	local fields = {
		nonce or "",
		snap.epoch,
		snap.seq,
		snap.importEpoch,
		snap.partial and 1 or 0,
		watermarkText(snap.watermarks),
	}
	for _, row in ipairs(snap.rows) do
		fields[#fields + 1] = ns.escapeField(row.name) .. "~" .. row.ep .. "~" .. row.ip
	end
	return fields
end

function sync.readStateFull(fields)
	local epoch, seq = tonumber(fields[2]), tonumber(fields[3])
	if not epoch or not seq then
		return nil
	end
	local rows = {}
	for index = 7, #fields do
		local name, ep, ip = fields[index]:match("^(.-)~(%d+)~(%d+)$")
		if name then
			rows[#rows + 1] = { name = ns.unescapeField(name), ep = tonumber(ep), ip = tonumber(ip) }
		end
	end
	return {
		nonce = fields[1],
		epoch = epoch,
		seq = seq,
		importEpoch = tonumber(fields[4]) or 0,
		partial = fields[5] == "1",
		watermarks = readWatermarks(fields[6]),
		rows = rows,
	}
end

function sync.queueFields(nonce)
	local fields = { nonce or "", ns.session.epoch(), ns.session.seq() }
	for _, item in ipairs(ns.queue.list()) do
		fields[#fields + 1] = item.link
		fields[#fields + 1] = item.itemId or 0
		fields[#fields + 1] = item.cost
		fields[#fields + 1] = table.concat(item.tags.specs, ",")
		fields[#fields + 1] = table.concat(item.tags.professions, ",")
		fields[#fields + 1] = item.note
		fields[#fields + 1] = item.name or ""
		fields[#fields + 1] = item.quality or 0
	end
	return fields
end

local function split(text)
	local out = {}
	for part in (text or ""):gmatch("[^,]+") do
		out[#out + 1] = part
	end
	return out
end

function sync.readQueue(fields)
	local epoch, seq = tonumber(fields[2]), tonumber(fields[3])
	if not epoch or not seq then
		return nil
	end
	local items = {}
	for index = 4, #fields - sync.QUEUE_FIELDS + 1, sync.QUEUE_FIELDS do
		items[#items + 1] = {
			uid = ns.newNonce() .. "." .. #items,
			link = fields[index],
			itemId = tonumber(fields[index + 1]),
			cost = tonumber(fields[index + 2]) or 0,
			tags = { specs = split(fields[index + 3]), professions = split(fields[index + 4]) },
			note = fields[index + 5],
			name = fields[index + 6],
			quality = tonumber(fields[index + 7]),
		}
	end
	return { nonce = fields[1], epoch = epoch, seq = seq, items = items }
end

-- One page of up to 10 log entries; page 1 is the newest.
function sync.logFields(nonce, page)
	local entries = ns.logs.page(page)
	local fields = { nonce or "", page, sync.LOG_PAGES }
	for _, entry in ipairs(entries) do
		for _, value in ipairs(ns.logs.toFields(entry)) do
			fields[#fields + 1] = value
		end
	end
	return fields, #entries
end

function sync.readLogs(fields)
	local entries = {}
	for index = 4, #fields - sync.ENTRY_FIELDS + 1, sync.ENTRY_FIELDS do
		local chunk = {}
		for offset = 0, sync.ENTRY_FIELDS - 1 do
			chunk[offset + 1] = fields[index + offset]
		end
		local entry = ns.logs.fromFields(chunk)
		if entry then
			entries[#entries + 1] = entry
		end
	end
	return { nonce = fields[1], page = tonumber(fields[2]) or 1, pages = tonumber(fields[3]) or 1, entries = entries }
end

local function send(kind, fields, lane)
	local messages = ns.chunk(kind, ns.newNonce(), fields)
	if messages then
		ns.tx.enqueueAll(lane or ns.tx.LANE_LOGS, messages)
	end
end

-- Standings, queue and (for recovery replies) logs, queued below control traffic.
function sync.sendStandings(nonce)
	send("STATEFULL", sync.stateFullFields(nonce))
	send("QUEUESTATE", sync.queueFields(nonce))
end

function sync.sendLogs(nonce, firstPage, lastPage)
	for page = firstPage, lastPage do
		local fields, count = sync.logFields(nonce, page)
		if count == 0 then
			break
		end
		send("LOGSYNC", fields)
	end
end

function sync.requestLogs(page)
	local text = ns.encode("REQLOGS", { ns.newNonce(), page or 1 })
	if text then
		ns.tx.enqueue(ns.tx.LANE_CONTROL, text)
	end
end

-- Gap recovery: a jumped sequence asks for the live view, rate-limited per view.
function sync.requestResync()
	local now = ns.now()
	local key = ns.session.epoch() .. ":" .. ns.session.seq()
	if key == lastResyncKey and now - lastResyncAt < sync.RESYNC_INTERVAL then
		return
	end
	lastResyncKey, lastResyncAt = key, now
	local text = ns.encode("REQSTATE", { ns.newNonce() })
	if text then
		ns.tx.enqueue(ns.tx.LANE_CONTROL, text)
	end
	sync.requestLogs(1)
end

-- Host: answer a log request with one page, within the per-sender and coalescing limits.
function sync.onReqLogs(sender, fields)
	if not ns.canHost() or not ns.tx.allowRequest(ns.canonical(sender)) then
		return
	end
	local page = math.max(1, math.min(sync.LOG_PAGES, tonumber(fields[2]) or 1))
	local now = ns.now()
	if page == 1 and now - lastLogAnswer < 3 then
		return
	end
	if page == 1 then
		lastLogAnswer = now
	end
	sync.sendLogs(fields[1], page, page)
end

local function onStateFull(sender, fields)
	local snap = sync.readStateFull(fields)
	if not snap then
		return
	end
	ns.recovery.onHeard(snap)
	if ns.recovery and ns.recovery.collectStandings(snap, sender) then
		return
	end
	local d = ns.draw.current
	if d and snap.epoch > d.epoch and not d.host then
		ns.recovery.abortDraw()
	end
	if ns.session.adopt(snap) == "applied" and not logsRequested then
		logsRequested = true
		sync.requestLogs(1)
	end
end

local function onQueueState(sender, fields)
	local queue = sync.readQueue(fields)
	if not queue then
		return
	end
	if ns.recovery and ns.recovery.collectQueue(queue, sender) then
		return
	end
	if not ns.canHost() then
		ns.queue.replace(queue.items)
	end
end

local function onLogSync(_, fields)
	local page = sync.readLogs(fields)
	for _, entry in ipairs(page.entries) do
		ns.logs.append(entry)
	end
	-- A joiner keeps paging until the newest-50 slice is complete.
	if logsRequested and page.page < page.pages and #page.entries >= ns.logs.PAGE and not ns.canHost() then
		sync.requestLogs(page.page + 1)
	end
end

function sync.reset()
	lastLogAnswer, logsRequested = -1000, false
	lastResyncKey, lastResyncAt = nil, -1000
end

ns.msgHandlers.STATEFULL = onStateFull
ns.msgHandlers.QUEUESTATE = onQueueState
ns.msgHandlers.LOGSYNC = onLogSync
ns.msgHandlers.REQLOGS = sync.onReqLogs
