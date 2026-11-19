-- election.lua -- host-only winner election by weighted ticket draw.
-- Tier order Need > Greed > Roll. Claimants in the winning tier sort by byte order of canonical
-- name; Need holds tickets from pre-draw IP (tickets.weight), Greed and Roll hold 1 ticket each.
-- One uniform integer draw u in [1, S] selects the unique claimant with A_{i-1} < u <= A_i.

local ns = _G.Hoardmark

local election = {}
ns.election = election

local TIER_RANK = { N = 3, G = 2, R = 1 }
election.TIER_RANK = TIER_RANK

function election.ticketsFor(voter, tier)
	if tier == ns.TIER.NEED then
		local row = ns.session and ns.session.row(voter)
		return ns.tickets.weight(row and row.ip or 0)
	end
	if TIER_RANK[tier] then
		return 1
	end
	return 0
end

-- Deterministic replay from a list of { voter, tickets } (sorted by byte order of voter) and u.
-- Returns winner (or nil) and total ticket pool S.
function election.replay(claimants, u)
	local sorted = {}
	for _, entry in ipairs(claimants or {}) do
		if type(entry.tickets) == "number" and entry.tickets > 0 then
			sorted[#sorted + 1] = entry
		end
	end
	table.sort(sorted, function(a, b)
		return a.voter < b.voter
	end)
	local sum, winner = 0, nil
	for _, entry in ipairs(sorted) do
		local low = sum + 1
		sum = sum + entry.tickets
		if not winner and type(u) == "number" and u >= low and u <= sum then
			winner = entry.voter
		end
	end
	return winner, sum
end

-- rows: { { voter, tier, ... } }. rng: optional function(1, S) -> integer in [1, S].
-- Returns { winner, tier, u, S, tickets, claimants, ranked }.
function election.run(rows, rng)
	local pool, bestRank, bestTier = {}, 0, nil
	local ticketMap = {}
	for _, row in ipairs(rows or {}) do
		local t = election.ticketsFor(row.voter, row.tier)
		ticketMap[row.voter] = t
		local entry = { voter = row.voter, tier = row.tier, tickets = t, order = row.order or 0 }
		pool[#pool + 1] = entry
		local rank = TIER_RANK[row.tier] or 0
		if rank > bestRank then
			bestRank, bestTier = rank, row.tier
		end
	end
	table.sort(pool, function(a, b)
		local ra, rb = TIER_RANK[a.tier] or 0, TIER_RANK[b.tier] or 0
		if ra ~= rb then
			return ra > rb
		end
		return a.voter < b.voter
	end)
	if not bestTier then
		return { winner = nil, tier = nil, u = 0, S = 0, tickets = ticketMap, claimants = {}, ranked = pool }
	end
	local claimants = {}
	for _, entry in ipairs(pool) do
		if entry.tier == bestTier then
			claimants[#claimants + 1] = entry
		end
	end
	table.sort(claimants, function(a, b)
		return a.voter < b.voter
	end)
	local total = 0
	for _, entry in ipairs(claimants) do
		entry.low = total + 1
		total = total + entry.tickets
		entry.high = total
	end
	local drawRandom = rng or (ns.draw and ns.draw.random) or math.random
	local u = drawRandom(1, total)
	local winner = election.replay(claimants, u)
	return {
		winner = winner,
		tier = bestTier,
		u = u,
		S = total,
		tickets = ticketMap,
		claimants = claimants,
		ranked = pool,
	}
end
