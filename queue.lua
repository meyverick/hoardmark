-- queue.lua -- the roll queue: list operations only. Items carry their filter and note.
-- The queue freezes while a draw is open, and it persists on the saved profile.

local ns = _G.Hoardmark

local queue = {}
ns.queue = queue

local FROZEN = "a draw is open"

-- Entries saved by 0.1.x carry class and profession `tags`; the first access of a profile turns
-- each into an equal `filter`, once.
local function items()
	local state = ns.session.state
	state.queue = state.queue or {}
	if state.queueSchema ~= 2 then
		for _, entry in ipairs(state.queue) do
			if entry.filter == nil then
				entry.filter = ns.filter.normalize(entry.tags or {}) or ns.filter.empty()
			end
			entry.tags = nil
		end
		state.queueSchema = 2
	end
	return state.queue
end

local function frozen()
	return ns.draw ~= nil and ns.draw.isOpen() == true
end

-- Run state: the queue is STOPPED (editable) until the ML starts, RUNNING while a draw is
-- open or the chain auto-advances, ENDED when the last draw seals with nothing left. The state
-- is transient: every fresh load starts STOPPED and the ML restarts by pressing Start.
local RUN_STATES = { STOPPED = true, RUNNING = true, ENDED = true }
local runState = "STOPPED"

function queue.runState()
	return runState
end

function queue.setRunState(state)
	if RUN_STATES[state] then
		runState = state
	end
	return runState
end

ns.on("ADDON_LOADED", function()
	queue.setRunState("STOPPED")
end)

function queue.count()
	return #items()
end

function queue.list()
	return items()
end

local counter = 0

-- Append a staged item; duplicates of the same item queue separately under unique uids.
function queue.add(item)
	if frozen() then
		return nil, FROZEN
	end
	counter = counter + 1
	local entry = {
		uid = ns.newNonce() .. "." .. counter,
		link = item.link,
		itemId = item.itemId,
		name = item.name,
		quality = item.quality,
		itemLevel = item.itemLevel,
		requiredLevel = item.requiredLevel,
		filter = ns.filter.copy(item.filter or ns.filter.normalize(item.tags or {})),
		note = item.note or "",
	}
	local list = items()
	list[#list + 1] = entry
	return entry
end

function queue.remove(index)
	if frozen() then
		return nil, FROZEN
	end
	local list = items()
	if type(index) ~= "number" or not list[index] then
		return nil, "no such queue position"
	end
	return table.remove(list, index)
end

function queue.clear()
	if frozen() then
		return nil, FROZEN
	end
	ns.session.state.queue = {}
	return true
end

-- Move an entry (reorder), refused while a draw is open.
function queue.move(from, to)
	if frozen() then
		return nil, FROZEN
	end
	local list = items()
	if not list[from] or not list[to] then
		return nil, "no such queue position"
	end
	table.insert(list, to, table.remove(list, from))
	return true
end

-- The draw opening takes the first entry out of the queue.
function queue.popFront()
	return table.remove(items(), 1)
end

-- An aborted draw's item returns to the front with its frozen cost, filter and note.
function queue.pushFront(entry)
	table.insert(items(), 1, entry)
end

function queue.replace(list)
	ns.session.state.queue = list or {}
end
