-- sync.lua -- replica traffic: present-subset standings (STATEFULL), the staged queue
-- (QUEUESTATE) and paged logs (LOGSYNC / REQLOGS). The host answers routine joins; any client may
-- answer a nonce-scoped recovery solicitation. Every reply leads with its nonce field.

local ns = _G.Hoardmark

local sync = { LOG_PAGES = 5, ENTRY_FIELDS = 9, QUEUE_FIELDS = 9 }
ns.sync = sync

local lastLogAnswer = -1000
local logsRequested = false
local requestedLogPage = 0
local lastResyncKey, lastResyncAt = nil, -1000
local gapOpen = false
local pendingLogDue, pendingLogNonce = nil, nil
local peerQueueHost, peerQueueRank = nil, nil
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

-- Present-subset standings with the scope marker, watermarks and sessionStart.
function sync.stateFullFields(nonce)
	local snap = ns.session.snapshot(presentSet())
	local fields = {
		nonce or "",
		snap.epoch,
		snap.seq,
		snap.partial and 1 or 0,
		watermarkText(snap.watermarks),
		snap.sessionStart or 0,
	}
	for _, row in ipairs(snap.rows) do
		fields[#fields + 1] = ns.escapeField(row.name) .. "~" .. row.need
	end
	-- Roll-history head after the rows: gen, newest rollSeq, voided csv (design D6).
	local head = snap.historyHead
	fields[#fields + 1] = head and head.gen or 0
	fields[#fields + 1] = head and head.newest or 0
	fields[#fields + 1] = head and table.concat(head.voided or {}, ",") or ""
	return fields
end

function sync.readStateFull(fields)
	local epoch, seq = tonumber(fields[2]), tonumber(fields[3])
	if not epoch or not seq then
		return nil
	end
	local rows, tail = {}, {}
	for index = 7, #fields do
		local name, need = tostring(fields[index]):match("^(.-)~(%d+)$")
		if name and #tail == 0 then
			rows[#rows + 1] = { name = ns.unescapeField(name), need = tonumber(need) }
		else
			tail[#tail + 1] = fields[index]
		end
	end
	-- The head travels as exactly three trailing fields (gen, newest, voided csv),
	-- always appended by stateFullFields. Anything else is a truncated or
	-- malformed wire and is refused whole, never adopted headless.
	if #tail ~= 3 or not tostring(tail[1]):match("^%d+$") or not tostring(tail[2]):match("^%d+$") then
		return nil
	end
	local voided = {}
	for roll in tostring(tail[3] or ""):gmatch("%d+") do
		voided[#voided + 1] = tonumber(roll)
	end
	local historyHead = { gen = tonumber(tail[1]), newest = tonumber(tail[2]), voided = voided }
	return {
		nonce = fields[1],
		epoch = epoch,
		seq = seq,
		partial = fields[4] == "1",
		watermarks = readWatermarks(fields[5]),
		sessionStart = tonumber(fields[6]) or 0,
		rows = rows,
		historyHead = historyHead,
	}
end

function sync.queueFields(nonce)
	local seqText = tostring(ns.session.seq()) .. ":" .. tostring(ns.queue.seq())
	local fields = { nonce or "", ns.session.epoch(), seqText }
	local origins = {}
	for _, item in ipairs(ns.queue.list()) do
		-- Drop origin per item (internal comma-free token from lootintake, empty
		-- when none), carried as one trailing csv field after the item fields.
		origins[#origins + 1] = item.origin or ""
		fields[#fields + 1] = item.link
		fields[#fields + 1] = item.itemId or 0
		for _, text in ipairs({ ns.filter.toWire(item.filter) }) do
			fields[#fields + 1] = text
		end
		fields[#fields + 1] = item.note
		fields[#fields + 1] = item.name or ""
		fields[#fields + 1] = item.quality or 0
	end
	fields[#fields + 1] = table.concat(origins, ",")
	return fields
end

function sync.readQueue(fields)
	local epoch = tonumber(fields[2])
	local seqText, qseqText = tostring(fields[3] or ""):match("^(%d+):(%d+)$")
	local seq, queueSeq = tonumber(seqText), tonumber(qseqText)
	if not epoch or not seq or not queueSeq then
		return nil
	end
	-- Item fields come in QUEUE_FIELDS strides, then the trailing origins csv
	-- field the sender always appends (one origin per item, empty when none).
	local itemFieldCount = #fields - 4
	if itemFieldCount < 0 or itemFieldCount % sync.QUEUE_FIELDS ~= 0 then
		return nil
	end
	-- Split the csv by hand at an explicit index: gmatch("[^,]*") yields a
	-- spurious extra empty at each comma, and assigning nil at [#origins + 1]
	-- would not advance the count either — both shift origins onto earlier items.
	local origins = {}
	local originsText = tostring(fields[#fields] or "")
	local originPos = 1
	local originIndex = 0
	while true do
		local comma = originsText:find(",", originPos, true)
		local origin = comma and originsText:sub(originPos, comma - 1) or originsText:sub(originPos)
		originIndex = originIndex + 1
		origins[originIndex] = origin ~= "" and origin or nil
		if not comma then
			break
		end
		originPos = comma + 1
	end
	local items = {}
	for index = 4, 3 + itemFieldCount - sync.QUEUE_FIELDS + 1, sync.QUEUE_FIELDS do
		items[#items + 1] = {
			uid = ns.newNonce() .. "." .. #items,
			link = fields[index],
			itemId = tonumber(fields[index + 1]),
			filter = ns.filter.fromWire(fields[index + 2], fields[index + 3], fields[index + 4], fields[index + 5]),
			note = fields[index + 6],
			name = fields[index + 7],
			quality = tonumber(fields[index + 8]),
			origin = origins[#items + 1],
		}
	end
	return { nonce = fields[1], epoch = epoch, seq = seq, queueSeq = queueSeq, items = items }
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

-- Broadcast the staged queue. Unsolicited edits coalesce on LANE_LOGS so rapid changes collapse.
function sync.sendQueue(nonce)
	local messages = ns.chunk("QUEUESTATE", ns.newNonce(), sync.queueFields(nonce))
	if not messages then
		return
	end
	if nonce == nil or nonce == "" then
		ns.tx.coalesceAll(ns.tx.LANE_LOGS, "queuestate", messages)
	else
		ns.tx.enqueueAll(ns.tx.LANE_LOGS, messages)
	end
end

-- Standings, queue and (for recovery replies) logs, queued below control traffic.
function sync.sendStandings(nonce)
	send("STATEFULL", sync.stateFullFields(nonce))
	sync.sendQueue(nonce)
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

-- Gap recovery: a jumped sequence asks for the live view, rate-limited per view, and retries on
-- tick while the gap remains open.
function sync.requestResync()
	local now = ns.now()
	gapOpen = true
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

-- Host: answer a log request with one page, scheduling a trailing answer if inside cooldown.
function sync.onReqLogs(sender, fields)
	if not ns.canHost() or not ns.tx.allowRequest(ns.canonical(sender)) then
		return
	end
	local page = math.max(1, math.min(sync.LOG_PAGES, tonumber(fields[2]) or 1))
	local now = ns.now()
	if page == 1 and now - lastLogAnswer < 3 then
		pendingLogDue = lastLogAnswer + 3
		pendingLogNonce = (fields[1] and fields[1] ~= "") and fields[1] or pendingLogNonce
		return
	end
	if page == 1 then
		lastLogAnswer = now
		pendingLogDue, pendingLogNonce = nil, nil
	end
	sync.sendLogs(fields[1], page, page)
end

local function queueNewer(queue)
	if peerQueueRank == nil then
		return true
	end
	if queue.epoch ~= peerQueueRank.epoch then
		return queue.epoch > peerQueueRank.epoch
	end
	local qNew = queue.queueSeq or 0
	local qCur = peerQueueRank.queueSeq or 0
	if qNew ~= qCur then
		return qNew > qCur
	end
	return queue.seq > peerQueueRank.seq
end

function sync.notePeerQueueBump()
	if peerQueueRank then
		peerQueueRank.queueSeq = ns.queue.seq()
	end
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
	-- The head applies even when the counters themselves are already current (a void
	-- missed while away still reaches the held record, design D6).
	if snap.historyHead and ns.history and ns.history.noteHead then
		local head = snap.historyHead
		ns.history.noteHead(head.gen, head.newest, head.voided)
	end
	local d = ns.draw.current
	if d and snap.epoch > d.epoch and not d.host then
		ns.recovery.abortDraw()
	end
	local curEpoch, curSeq = ns.session.epoch(), ns.session.seq()
	if snap.epoch > curEpoch or (snap.epoch == curEpoch and snap.seq >= curSeq) then
		gapOpen = false
	end
	if ns.session.adopt(snap) == "applied" and not logsRequested then
		logsRequested = true
		requestedLogPage = 1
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
		local host = ns.canonical(sender)
		if host ~= peerQueueHost then
			peerQueueHost, peerQueueRank = host, nil
		end
		if queueNewer(queue) then
			peerQueueRank = { epoch = queue.epoch, queueSeq = queue.queueSeq, seq = queue.seq }
			ns.queue.replace(queue.items, queue.queueSeq)
		end
	end
end

local function onLogSync(_, fields)
	local page = sync.readLogs(fields)
	for _, entry in ipairs(page.entries) do
		ns.logs.append(entry)
	end
	-- A joiner keeps paging monotonically until the newest-50 slice is complete.
	if
		logsRequested
		and page.page >= requestedLogPage
		and page.page < page.pages
		and #page.entries >= ns.logs.PAGE
		and not ns.canHost()
	then
		local nextPage = page.page + 1
		requestedLogPage = nextPage
		sync.requestLogs(nextPage)
	elseif logsRequested and (page.page >= page.pages or #page.entries < ns.logs.PAGE) then
		logsRequested = false
		requestedLogPage = 0
	end
end

function sync.tick()
	local now = ns.now()
	if pendingLogDue and now >= pendingLogDue then
		local nonce = pendingLogNonce
		pendingLogDue, pendingLogNonce = nil, nil
		if ns.canHost() then
			lastLogAnswer = now
			sync.sendLogs(nonce, 1, 1)
		end
	end
	if gapOpen and not ns.canHost() and now - lastResyncAt >= sync.RESYNC_INTERVAL then
		sync.requestResync()
	end
end

function sync.reset()
	lastLogAnswer, logsRequested, requestedLogPage = -1000, false, 0
	lastResyncKey, lastResyncAt = nil, -1000
	gapOpen = false
	pendingLogDue, pendingLogNonce = nil, nil
	peerQueueHost, peerQueueRank = nil, nil
end

ns.on("GROUP_ROSTER_UPDATE", function()
	if not (ns.inGroup and ns.inGroup()) then
		peerQueueHost, peerQueueRank = nil, nil
	end
end)

ns.msgHandlers.STATEFULL = onStateFull
ns.msgHandlers.QUEUESTATE = onQueueState
ns.msgHandlers.LOGSYNC = onLogSync
ns.msgHandlers.REQLOGS = sync.onReqLogs
