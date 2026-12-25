-- audit.lua -- pure peer-side verification of a published CLOSE record: replay the
-- winner from the published counters before the roll and draw number, and compare
-- those counters with local standings (adjusted for the roll's own charge) when
-- the local ledger is complete. Returns a list of difference strings.

local ns = _G.Hoardmark

local audit = {}
ns.audit = audit

local function sortedRows(tally)
	local rows = {}
	for _, row in pairs(tally or {}) do
		rows[#rows + 1] = row
	end
	table.sort(rows, function(a, b)
		return (a.voter or a.name or "") < (b.voter or b.name or "")
	end)
	return rows
end

local function rowName(row)
	return row.voter or row.name
end

local function rowNeed(row)
	local need = row.need
	if need == nil then
		need = row.counter
	end
	return type(need) == "number" and math.floor(need) or nil
end

function audit.check(d, ledgerComplete, chargeApplied)
	local diffs = {}
	if type(d) ~= "table" then
		return diffs
	end
	local rec = d.record or {}
	local rows = sortedRows(d.tally)

	-- (a) Replay the winner from the published rows and draw number u.
	local replayedWinner = ns.election.replay(rows, rec.u)
	if replayedWinner ~= d.winner then
		diffs[#diffs + 1] = string.format(
			"winner published %s, replayed %s",
			tostring(d.winner or "none"),
			tostring(replayedWinner or "none")
		)
	end

	-- (b) Compare counters before the roll with local standings, adjusted for
	-- this roll's charge only when it has already been applied locally (a
	-- Need winner charged by an early VALIDATE reads one lower here, because
	-- the published counter is the one from before the draw; a normal-order
	-- CLOSE audits before VALIDATE, unadjusted). A voter with no local row
	-- means local standings are incomplete for that voter: skip the row
	-- rather than inventing a 0 (which could print a negative counter).
	if ledgerComplete and ns.session then
		for _, row in ipairs(rows) do
			local published = rowNeed(row)
			local name = rowName(row)
			if published ~= nil and name then
				local localRow = ns.session.row(name)
				if localRow ~= nil then
					local adjusted = localRow.need or 0
					if chargeApplied and d.winner == name and d.winnerTier == ns.TIER.NEED then
						adjusted = adjusted - 1
					end
					if adjusted >= 0 and published ~= adjusted then
						diffs[#diffs + 1] =
							string.format("counter for %s published %d, local %d", name, published, adjusted)
					end
				end
			end
		end
	end

	return diffs
end
