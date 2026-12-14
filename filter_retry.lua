-- filter_retry.lua -- keeps asking while an open draw has an unanswered filter check or
-- core character fact, whether or not the vote strip is shown. Requests the item once,
-- re-reads immediately on item/skill/talent events, retries other checks on a growing
-- interval from the draw ticker, and re-sends FACTS whenever a pending value resolves.
-- Retries stop on a definite answer, on declaration, or at draw end; never unbounded.

local ns = _G.Hoardmark

local retry = { FIRST = 0.25, GROWTH = 1.5, CAP = 1.0 }
ns.filterRetry = retry

local tracked = { key = nil, wait = 0, interval = retry.FIRST, signature = "", pending = false }

local function factText(value)
	if value == false then
		return "-"
	elseif type(value) == "string" then
		return value
	end
	return "?"
end

local function professionsText(professions)
	if type(professions) ~= "table" then
		return "?"
	end
	local names = {}
	for name in pairs(professions) do
		names[#names + 1] = name
	end
	table.sort(names)
	local parts = {}
	for _, name in ipairs(names) do
		parts[#parts + 1] = name .. ":" .. tostring(math.floor(tonumber(professions[name]) or 0))
	end
	return table.concat(parts, ",")
end

-- The second spec counts as unknown only on the C_Traits path: the legacy
-- fallback (C_Traits absent) leaves it nil by design (D1), which is a known
-- answer there, not a pending read that would arm the ticker for a full draw.
local function secondSpecUnknown(raw)
	return raw.secondSpec == nil and type(_G.C_Traits) == "table"
end

-- True when a core character fact is still unknown: class, professions, active spec,
-- second spec (nil only, and only on the C_Traits path; false is a known answer),
-- or the readable owned-gear level.
function retry.coreFactsUnknown(d)
	if not d or not ns.eligibilityFacts or not ns.eligibilityFacts.read then
		return false
	end
	local raw = ns.eligibilityFacts.read(d.itemId)
	return raw.classToken == nil
		or raw.professions == nil
		or raw.specName == nil
		or secondSpecUnknown(raw)
		or raw.ownedUnknown == true
end

-- One string naming tier states plus the core fact values, and whether anything is
-- still pending, to detect a change worth a repaint and a FACTS re-send.
local function computeState(d)
	local state = ns.votecard.tierState(d)
	local parts = {}
	for _, key in ipairs({ "N", "G" }) do
		local tier = state[key]
		parts[#parts + 1] = (tier.enabled and "1" or "0") .. (tier.pending and "p" or "-")
	end
	local raw = ns.eligibilityFacts and ns.eligibilityFacts.read and ns.eligibilityFacts.read(d.itemId) or {}
	parts[#parts + 1] = factText(raw.classToken)
	parts[#parts + 1] = factText(raw.specName)
	parts[#parts + 1] = factText(raw.secondSpec)
	parts[#parts + 1] = professionsText(raw.professions)
	parts[#parts + 1] = raw.ownedUnknown == true and "owned?" or factText(raw.ownedLevel)
	local tierPending = state.N.pending == true or state.G.pending == true
	local coreUnknown = raw.classToken == nil
		or raw.professions == nil
		or raw.specName == nil
		or secondSpecUnknown(raw)
		or raw.ownedUnknown == true
	return table.concat(parts, ","), tierPending or coreUnknown
end

-- True when the open draw has a tier or a core character fact still waiting for an answer.
function retry.pending(d)
	if not d or d.phase ~= "open" or d.myTier or d.pendingTier then
		return false
	end
	local _, pending = computeState(d)
	return pending
end

-- Re-read the tiers; re-send FACTS and tell the card to repaint when the state changed.
function retry.reevaluate()
	local d = ns.draw.current
	if not d then
		return false
	end
	-- Draw facts freeze once the player has declared (pending or accepted):
	-- a post-vote spec swap updates the session PROFILE for future draws
	-- without mutating this draw's in-flight seal eligibility.
	if d.myTier ~= nil or d.pendingTier ~= nil then
		return false
	end
	local now, pending = computeState(d)
	tracked.pending = pending
	if now == tracked.signature then
		return false
	end
	tracked.signature = now
	if d.phase == "open" and ns.peerstate and ns.peerstate.sendFacts then
		ns.peerstate.sendFacts(d)
	end
	if retry.onChange then
		retry.onChange()
	end
	return true
end

-- Start tracking a draw. Safe to call on every show: it acts once per draw.
function retry.begin(d)
	if not d or tracked.key == d.id then
		return
	end
	tracked.key, tracked.wait, tracked.interval = d.id, 0, retry.FIRST
	tracked.signature, tracked.pending = computeState(d)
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

-- Called every frame with the elapsed seconds from the draw ticker (and the card
-- when shown). Does one comparison when nothing is pending.
function retry.step(elapsed)
	local d = ns.draw.current
	if d and tracked.key ~= d.id then
		retry.begin(d)
	end
	local waiting = tracked.pending == true
	if not d or d.phase ~= "open" or d.myTier or d.pendingTier or not waiting then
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

local function onFactsEvent()
	local d = ns.draw.current
	if not d then
		return
	end
	if d.myTier ~= nil or d.pendingTier ~= nil then
		return
	end
	if tracked.key == d.id then
		retry.reevaluate()
	end
end

ns.on("GET_ITEM_INFO_RECEIVED", retry.onItemInfo)
ns.on("SKILL_LINES_CHANGED", onFactsEvent)
ns.on("ACTIVE_TALENT_GROUP_CHANGED", onFactsEvent)
ns.on("PLAYER_TALENT_UPDATE", onFactsEvent)
ns.on("TRAIT_CONFIG_UPDATED", onFactsEvent)
ns.on("TRAIT_TREE_CURRENCY_INFO_UPDATED", onFactsEvent)
ns.on("DRAW_STARTED", retry.begin)
ns.on("DRAW_SYNCED", retry.begin)
