-- election.lua -- host-only winner election by Need counter, then replayable random.
-- Tier order Need > Greed > Roll. Need goes to the lowest Need counter held before
-- the draw; ties, and every Greed/Roll claimant, are picked by one uniform integer
-- u in [1, tiedN] over voters in name order. Leaver rows are void and Pass never
-- wins. Rows arrive in either shape: legacy tally rows {voter, tier, need?} or
-- voters.lua rows {name, vote, need, flag}; a missing counter reads from the
-- local ledger (0 for an unknown player).

local ns = _G.Hoardmark

local election = {}
ns.election = election

local TIER_RANK = { N = 3, G = 2, R = 1 }
election.TIER_RANK = TIER_RANK

local function tierOf(row)
	local tier = row.tier
	if tier == nil and row.vote ~= nil and ns.voters then
		local char = ns.voters.tierChar(row.vote)
		if char == "p" then
			return "X"
		end
		return char and char:upper() or nil
	end
	if type(tier) == "string" and #tier == 1 then
		return tier:upper()
	end
	return tier
end

local function isLeaver(row)
	return row.flag == "leaver"
end

local function needOf(row)
	local need = row.need
	if need == nil then
		need = row.counter
	end
	if type(need) == "number" then
		return math.max(0, math.floor(need))
	end
	local name = row.voter or row.name
	local stored = ns.session and ns.session.row(name)
	return stored and stored.need or 0
end

-- Normalize one row to { voter, tier, need, flag }; nil for a nameless row.
local function normalize(row)
	if type(row) ~= "table" then
		return nil
	end
	local voter = row.voter or row.name
	if type(voter) ~= "string" or voter == "" then
		return nil
	end
	return { voter = voter, tier = tierOf(row), need = needOf(row), flag = row.flag }
end
election.normalize = normalize

-- The tied pool for one tier: Need narrows to the lowest counter first. Returns
-- the pool in name order plus the winning tier (nil when nobody contests it).
local function tiedPool(rows, bestTier)
	local pool = {}
	for _, row in ipairs(rows) do
		if row.tier == bestTier and not isLeaver(row) then
			pool[#pool + 1] = row
		end
	end
	if bestTier == ns.TIER.NEED and #pool > 0 then
		local lowest = pool[1].need
		for _, row in ipairs(pool) do
			if row.need < lowest then
				lowest = row.need
			end
		end
		local tied = {}
		for _, row in ipairs(pool) do
			if row.need == lowest then
				tied[#tied + 1] = row
			end
		end
		pool = tied
	end
	table.sort(pool, function(a, b)
		return a.voter < b.voter
	end)
	return pool
end

-- Deterministic replay from candidate rows and the published u. Returns the
-- winner (or nil) and the tied pool size.
function election.replay(rows, u)
	local normalized = {}
	for _, row in ipairs(rows or {}) do
		local entry = normalize(row)
		if entry and not isLeaver(entry) and TIER_RANK[entry.tier] then
			normalized[#normalized + 1] = entry
		end
	end
	local bestRank, bestTier = 0, nil
	for _, entry in ipairs(normalized) do
		local rank = TIER_RANK[entry.tier] or 0
		if rank > bestRank then
			bestRank, bestTier = rank, entry.tier
		end
	end
	if not bestTier then
		return nil, 0
	end
	local pool = tiedPool(normalized, bestTier)
	if type(u) ~= "number" or u < 1 or u > #pool then
		return nil, #pool
	end
	return pool[math.floor(u)].voter, #pool
end

-- rows: { { voter|name, tier|vote, need?, flag? } }. rng: optional function(1, tiedN).
-- Returns { winner, tier, u, tiedN, S, claimants, counts, ranked } where S mirrors
-- tiedN for callers that still read the pool size under the old name.
function election.run(rows, rng)
	local normalized = {}
	local counts = { N = 0, G = 0, R = 0 }
	for _, row in ipairs(rows or {}) do
		local entry = normalize(row)
		if entry then
			if not isLeaver(entry) and TIER_RANK[entry.tier] then
				counts[entry.tier] = counts[entry.tier] + 1
			end
			normalized[#normalized + 1] = entry
		end
	end
	local bestRank, bestTier = 0, nil
	for _, entry in ipairs(normalized) do
		local rank = TIER_RANK[entry.tier] or 0
		if not isLeaver(entry) and rank > bestRank then
			bestRank, bestTier = rank, entry.tier
		end
	end
	local ranked = {}
	for index, entry in ipairs(normalized) do
		ranked[index] = entry
	end
	table.sort(ranked, function(a, b)
		local ra, rb = TIER_RANK[a.tier] or 0, TIER_RANK[b.tier] or 0
		local la, lb = isLeaver(a), isLeaver(b)
		if la ~= lb then
			return not la
		end
		if ra ~= rb then
			return ra > rb
		end
		if a.need ~= b.need then
			return a.need < b.need
		end
		return a.voter < b.voter
	end)
	if not bestTier then
		return {
			winner = nil,
			tier = nil,
			u = 0,
			tiedN = 0,
			S = 0,
			claimants = {},
			counts = counts,
			ranked = ranked,
		}
	end
	local pool = tiedPool(normalized, bestTier)
	local drawRandom = rng or (ns.draw and ns.draw.random) or math.random
	local u = drawRandom(1, #pool)
	local winner = election.replay(normalized, u)
	return {
		winner = winner,
		tier = bestTier,
		u = u,
		tiedN = #pool,
		S = #pool,
		claimants = pool,
		counts = counts,
		ranked = ranked,
	}
end
