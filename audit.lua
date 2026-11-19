-- audit.lua -- pure peer-side verification of a published CLOSE audit record.
-- Replays winner from tickets and winning ticket, recomputes Need price when item slot data is
-- readable, and compares Need tickets against local standings when complete and at the same seq.
-- Returns a list of difference strings (empty when the record matches).

local ns = _G.Hoardmark

local audit = {}
ns.audit = audit

-- Returns (readable: boolean, hasSlot: boolean). Skips price verification when item metadata
-- cannot be read by this client.
local function readItemHasSlot(d)
	local items = _G.C_Item
	if type(items) ~= "table" or type(items.GetItemInfoInstant) ~= "function" then
		return false, false
	end
	local query = (type(d.itemId) == "number" and d.itemId > 0) and d.itemId or d.link
	if not query then
		return false, false
	end
	local ok, id, _, _, equipLoc = pcall(items.GetItemInfoInstant, query)
	if not ok or not id then
		return false, false
	end
	local hasSlot = ns.slotgroups ~= nil and ns.slotgroups.resolve(equipLoc, false) ~= nil
	return true, hasSlot
end

local function sortedRows(tally)
	local rows = {}
	for _, row in pairs(tally or {}) do
		rows[#rows + 1] = row
	end
	table.sort(rows, function(a, b)
		return (a.voter or "") < (b.voter or "")
	end)
	return rows
end

function audit.check(d, ledgerComplete)
	local diffs = {}
	if type(d) ~= "table" then
		return diffs
	end
	local rec = d.record or {}
	local rows = sortedRows(d.tally)
	local tierRank = ns.election.TIER_RANK

	-- (a) Replay winner from published rows and winning ticket u.
	local bestRank, bestTier = 0, nil
	for _, row in ipairs(rows) do
		local rank = tierRank[row.tier] or 0
		if rank > bestRank then
			bestRank, bestTier = rank, row.tier
		end
	end
	local replayedWinner = nil
	if bestTier then
		local claimants = {}
		for _, row in ipairs(rows) do
			if row.tier == bestTier then
				local t = bestTier == ns.TIER.NEED and (row.tickets or 0) or 1
				claimants[#claimants + 1] = { voter = row.voter, tickets = t }
			end
		end
		replayedWinner = ns.election.replay(claimants, rec.u)
	end
	if replayedWinner ~= d.winner then
		diffs[#diffs + 1] = string.format(
			"winner published %s, replayed %s",
			tostring(d.winner or "none"),
			tostring(replayedWinner or "none")
		)
	end

	-- (b) Recompute Need price from published counts, winner owned level and item level.
	if d.winner and d.winnerTier == ns.TIER.NEED then
		local winnerRow = d.tally and d.tally[d.winner]
		local readable, hasSlot = readItemHasSlot(d)
		if winnerRow and readable then
			local ownedArg = ns.cost.ownedArg(winnerRow.owned, hasSlot)
			local expectedPrice = ns.cost.price(rec.claimants, rec.eligible, ownedArg, rec.itemLevel)
			local publishedPrice = rec.price or 0
			if expectedPrice ~= publishedPrice then
				diffs[#diffs + 1] = string.format("price published %d, recomputed %d", publishedPrice, expectedPrice)
			end
		end
	end

	-- (c) Compare Need row ticket counts against local standings when complete and unchanged since open.
	if ledgerComplete and ns.session and d.startSeq ~= nil and ns.session.seq() == d.startSeq then
		for _, row in ipairs(rows) do
			if row.tier == ns.TIER.NEED then
				local localRow = ns.session.row(row.voter)
				local expected = ns.tickets.weight(localRow and localRow.ip or 0)
				local published = row.tickets or 0
				if published ~= expected then
					diffs[#diffs + 1] =
						string.format("tickets for %s published %d, local %d", row.voter, published, expected)
				end
			end
		end
	end

	return diffs
end
