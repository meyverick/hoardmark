-- election.lua -- host-only winner election. Tier order Need > Specs > Profession > Roll; inside
-- Need/Specs/Profession the exact priority ratio comes first then the host roll; inside Roll the
-- roll comes first then the ratio; a hash over the draw id plus the tied names ends every tie.

local ns = _G.Hoardmark

local election = {}
ns.election = election

local TIER_RANK = { N = 4, S = 3, P = 2, R = 1 }
election.TIER_RANK = TIER_RANK

-- Stable 31-bit string hash (draw id plus tied names); no creature or object GUID involved.
function election.hash(text)
	local h = 7
	for index = 1, #text do
		h = (h * 31 + text:byte(index)) % 2147483647
	end
	return h
end

local function ledgerRow(name)
	return ns.session.row(name) or { ep = ns.session.DEFAULT_EP, ip = ns.session.DEFAULT_IP }
end

-- Compare two tally rows of the same tier: negative when a ranks ahead of b.
local function compareWithin(a, b)
	local ratio = ns.session.compare(ledgerRow(a.voter), ledgerRow(b.voter))
	if a.tier == "R" then
		if a.roll ~= b.roll then
			return a.roll > b.roll and -1 or 1
		end
		return -ratio
	end
	if ratio ~= 0 then
		return -ratio
	end
	if a.roll ~= b.roll then
		return a.roll > b.roll and -1 or 1
	end
	return 0
end

-- rows: { {voter, tier, roll, order} }. Returns { winner, tier, ranked } with ranked best first.
function election.run(drawId, rows)
	local pool = {}
	for _, row in ipairs(rows) do
		pool[#pool + 1] = row
	end
	if #pool == 0 then
		return { winner = nil, tier = nil, ranked = {} }
	end
	table.sort(pool, function(a, b)
		if a.tier ~= b.tier then
			return (TIER_RANK[a.tier] or 0) > (TIER_RANK[b.tier] or 0)
		end
		local c = compareWithin(a, b)
		if c ~= 0 then
			return c < 0
		end
		return a.voter < b.voter
	end)
	local best, tied = nil, {}
	for _, row in ipairs(pool) do
		-- Pass rows carry no tier rank and never win; elect among ranked tiers only.
		if TIER_RANK[row.tier] then
			best = row
			break
		end
	end
	if not best then
		return { winner = nil, tier = nil, ranked = pool, tied = 0 }
	end
	for _, row in ipairs(pool) do
		if row.tier == best.tier and compareWithin(row, best) == 0 then
			tied[#tied + 1] = row.voter
		end
	end
	table.sort(tied)
	local winner = best.voter
	if #tied > 1 then
		winner = tied[election.hash(drawId .. "|" .. table.concat(tied, "|")) % #tied + 1]
	end
	return { winner = winner, tier = best.tier, ranked = pool, tied = #tied }
end
