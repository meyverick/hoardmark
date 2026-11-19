-- filter_retry.lua -- keeps asking while a vote card has an unanswered filter check. A pending tier
-- stays closed but is not a final no: the item's data is requested once, the answer is re-read as
-- soon as the game delivers the item, and any other unanswered check is re-read on a short
-- interval that starts quick and slows down. One definite answer ends the wait for that tier;
-- nothing is re-asked once every tier is answered, and the retry stops when the draw ends.

local ns = _G.Hoardmark

local retry = { FIRST = 0.25, GROWTH = 1.5, CAP = 1.0 }
ns.filterRetry = retry

-- The draw the retry is tracking, the wait since the last read, the next interval, and the
-- tier state last painted (so a repaint happens only when something changed).
local tracked = { key = nil, wait = 0, interval = retry.FIRST, signature = "" }

-- One string naming whether Need and Greed are open or pending, to detect a change.
local function signature(d)
	local state = ns.votecard.tierState(d)
	local parts = {}
	for _, key in ipairs({ "N", "G" }) do
		local tier = state[key]
		parts[#parts + 1] = (tier.enabled and "1" or "0") .. (tier.pending and "p" or "-")
	end
	return table.concat(parts, ",")
end

-- True when the open draw has a Need or Greed tier still waiting for an answer.
function retry.pending(d)
	if not d or d.phase ~= "open" or d.myTier then
		return false
	end
	local state = ns.votecard.tierState(d)
	return state.N.pending == true or state.G.pending == true
end

-- Re-read the tiers; tell the card to repaint when the state changed. Returns whether it changed.
function retry.reevaluate()
	local d = ns.draw.current
	if not d then
		return false
	end
	local now = signature(d)
	if now == tracked.signature then
		return false
	end
	tracked.signature = now
	if retry.onChange then
		retry.onChange()
	end
	return true
end

-- Start tracking a draw the card is showing. Safe to call on every show: it acts once per draw.
function retry.begin(d)
	if not d or tracked.key == d.id then
		return
	end
	tracked.key, tracked.wait, tracked.interval = d.id, 0, retry.FIRST
	tracked.signature = signature(d)
	local items = _G.C_Item
	if d.itemId and type(items) == "table" and type(items.RequestLoadItemDataByID) == "function" then
		pcall(items.RequestLoadItemDataByID, d.itemId)
	end
end

-- GET_ITEM_INFO_RECEIVED: the open draw's item arrived, so answer without waiting for the timer.
function retry.onItemInfo(itemId)
	local d = ns.draw.current
	if d and d.phase == "open" and d.itemId == itemId then
		retry.reevaluate()
	end
end

-- The wait before the next re-read, in seconds (for tests and diagnostics).
function retry.interval()
	return tracked.interval
end

-- Called every frame with the elapsed seconds. Does one comparison when nothing is pending.
function retry.step(elapsed)
	local d = ns.draw.current
	-- Judge by the state last painted, so an answer that arrived since is still repainted once.
	local waiting = tracked.signature:find("p", 1, true) ~= nil
	if not d or d.phase ~= "open" or d.myTier or not waiting then
		tracked.wait, tracked.interval = 0, retry.FIRST
		return false
	end
	tracked.wait = tracked.wait + elapsed
	if tracked.wait < tracked.interval then
		return false
	end
	tracked.wait = 0
	tracked.interval = math.min(retry.CAP, tracked.interval * retry.GROWTH)
	return retry.reevaluate()
end

ns.on("GET_ITEM_INFO_RECEIVED", retry.onItemInfo)
