-- sync_tx.lua -- paced send queue: vote first, control second, logs last. Supports group-channel
-- and targeted WHISPER messages through one token bucket. Backs off when the client reports
-- throttle or lockdown, pauses while the client restricts addon traffic, and limits requests.

local ns = _G.Hoardmark

local tx = {
	LANE_VOTE = 1,
	LANE_CONTROL = 2,
	LANE_LOGS = 3,
	BURST = 6, -- messages that may leave back to back
	REFILL = 4, -- messages regained per second
	BACKOFF_START = 0.5,
	BACKOFF_MAX = 8,
	REQ_LIMIT = 3, -- requests answered per sender per window
	REQ_WINDOW = 3,
}
ns.tx = tx

local lanes = { {}, {}, {} }
local heads = { 1, 1, 1 }
local tokens = tx.BURST
local lastPump = nil
local blockedUntil = 0
local backoff = tx.BACKOFF_START
local paused = false
local requests = {}

local function pop()
	for lane = 1, 3 do
		local queue = lanes[lane]
		if heads[lane] <= #queue then
			return lane
		end
	end
	return nil
end

function tx.pending()
	local total = 0
	for lane = 1, 3 do
		total = total + (#lanes[lane] - heads[lane] + 1)
	end
	return total
end

-- Enqueue a payload on a priority lane; pass target for a private WHISPER.
function tx.enqueue(lane, payload, target)
	local queue = lanes[lane]
	if type(target) == "string" and target ~= "" then
		queue[#queue + 1] = { text = payload, target = target }
	else
		queue[#queue + 1] = payload
	end
	tx.pump()
end

function tx.enqueueAll(lane, payloads, target)
	local queue = lanes[lane]
	for _, payload in ipairs(payloads) do
		if type(target) == "string" and target ~= "" then
			queue[#queue + 1] = { text = payload, target = target }
		else
			queue[#queue + 1] = payload
		end
	end
	tx.pump()
end

-- Replace an already queued message with the same key (coalescing); append when absent.
function tx.coalesce(lane, key, payload, target)
	local queue = lanes[lane]
	for index = heads[lane], #queue do
		if type(queue[index]) == "table" and queue[index].key == key then
			queue[index].text = payload
			queue[index].target = target
			return
		end
	end
	queue[#queue + 1] = { key = key, text = payload, target = target }
	tx.pump()
end

local function textOf(item)
	if type(item) == "table" then
		return item.text
	end
	return item
end

local function targetOf(item)
	if type(item) == "table" then
		return item.target
	end
	return nil
end

local function isFailure(result)
	return result ~= nil and result ~= ns.RESULT_SUCCESS and result ~= true
end

-- Send what the pacer allows now. Called on enqueue and from the 0.25s tick.
function tx.pump()
	local now = ns.now()
	if lastPump ~= nil then
		tokens = math.min(tx.BURST, tokens + (now - lastPump) * tx.REFILL)
	end
	lastPump = now
	if paused or now < blockedUntil then
		return
	end
	local channel = ns.channel()
	if not channel then
		return
	end
	while tokens >= 1 do
		local lane = pop()
		if not lane then
			return
		end
		local item = lanes[lane][heads[lane]]
		local target = targetOf(item)
		local result
		if target then
			result = C_ChatInfo.SendAddonMessage(ns.PREFIX, textOf(item), "WHISPER", target)
		else
			result = C_ChatInfo.SendAddonMessage(ns.PREFIX, textOf(item), channel)
		end
		if isFailure(result) then
			blockedUntil = now + backoff
			backoff = math.min(tx.BACKOFF_MAX, backoff * 2)
			return
		end
		backoff = tx.BACKOFF_START
		lanes[lane][heads[lane]] = false
		heads[lane] = heads[lane] + 1
		tokens = tokens - 1
		if heads[lane] > #lanes[lane] then
			lanes[lane], heads[lane] = {}, 1
		end
	end
end

function tx.setPaused(value)
	paused = value == true
	if not paused then
		tx.pump()
	end
end

-- ADDON_RESTRICTION_STATE_CHANGED(type, state): any non-Inactive state holds the queue.
function tx.onRestriction(_, state)
	tx.setPaused(type(state) == "number" and state > 0)
end

-- True while this sender is within its request allowance for the current window.
function tx.allowRequest(sender)
	local now = ns.now()
	local entry = requests[sender]
	if not entry or now - entry.start >= tx.REQ_WINDOW then
		entry = { start = now, count = 0 }
		requests[sender] = entry
	end
	entry.count = entry.count + 1
	return entry.count <= tx.REQ_LIMIT
end

function tx.reset()
	lanes = { {}, {}, {} }
	heads = { 1, 1, 1 }
	tokens, lastPump, blockedUntil, backoff, paused = tx.BURST, nil, 0, tx.BACKOFF_START, false
	requests = {}
end

function tx.isBlocked()
	return paused or ns.now() < blockedUntil
end

ns.on("ADDON_RESTRICTION_STATE_CHANGED", tx.onRestriction)

local ticker = CreateFrame("Frame")
ticker.accum = 0
ticker:SetScript("OnUpdate", function(self, elapsed)
	self.accum = self.accum + elapsed
	if self.accum >= 0.25 then
		self.accum = 0
		tx.pump()
	end
end)
