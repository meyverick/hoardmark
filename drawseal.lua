-- drawseal.lua -- pure/host helpers for voter fact freezing, eligible/claimant counts,
-- seal-time Need pricing, and CLOSE audit wire construction.

local ns = _G.Hoardmark

local seal = {}
ns.drawseal = seal

-- Record a voter's latest fact set on draw d, freezing the first known ownedLevel from start replies.
function seal.recordFacts(d, voter, set)
	if type(set) ~= "table" then
		return
	end
	local slot = d.facts[voter]
	if not slot then
		d.facts[voter] = { start = set, latest = set }
	else
		slot.latest = set
		if slot.start == nil or (slot.start.ownedLevel == nil and set.ownedLevel ~= nil) then
			slot.start = set
		end
	end
end

-- Winner or voter owned level: start reply if it had one, else latest (vote) set.
function seal.ownedFor(d, voter)
	local slot = d.facts and d.facts[voter]
	if not slot then
		return nil
	end
	if slot.start and slot.start.ownedLevel ~= nil then
		return slot.start.ownedLevel
	end
	if slot.latest and slot.latest.ownedLevel ~= nil then
		return slot.latest.ownedLevel
	end
	return nil
end

function seal.itemLevel(d)
	local items = _G.C_Item
	if type(items) == "table" and type(items.GetItemInfo) == "function" then
		local ok, name, _, _, ilvl, req = pcall(items.GetItemInfo, d.link or d.itemId)
		if ok and type(name) == "string" then
			return ns.cost.effectiveItemLevel(ilvl, req)
		end
	end
	return ns.cost.effectiveItemLevel(d.itemLevel, d.requiredLevel)
end

local function itemHasSlot(d)
	local items = _G.C_Item
	if type(items) ~= "table" or type(items.GetItemInfoInstant) ~= "function" then
		return false
	end
	local ok, id, _, _, equipLoc = pcall(items.GetItemInfoInstant, d.itemId or d.link)
	if not ok or not id then
		return false
	end
	return ns.slotgroups and ns.slotgroups.resolve(equipLoc, false) ~= nil
end

-- Run election, count claimants and Need-eligible respondents, price a Need win, and build
-- the audit record and CLOSE wire fields.
function seal.resolve(d)
	local rows = ns.draw.tallyRows()
	local result = ns.election.run(rows)
	local claimants = 0
	for _, row in ipairs(rows) do
		row.tickets = result.tickets[row.voter] or 0
		row.owned = seal.ownedFor(d, row.voter)
		if row.tier == ns.TIER.NEED then
			claimants = claimants + 1
		end
	end
	local respondents = ns.draw.respondentNames()
	local eligible = 0
	for _, name in ipairs(respondents) do
		local slot = d.facts[name]
		if slot and ns.eligibility.hostEligibleNeed(d.filter, name, slot.latest, d.itemId) then
			eligible = eligible + 1
		end
	end
	if eligible < claimants then
		eligible = claimants
	end
	if eligible > #respondents and #respondents >= claimants then
		eligible = #respondents
	end
	local itemEffLevel = seal.itemLevel(d)
	local price = 0
	if result.winner and result.tier == ns.TIER.NEED then
		local winnerOwned = seal.ownedFor(d, result.winner)
		local ownedArg
		if winnerOwned == false or not itemHasSlot(d) then
			ownedArg = nil
		else
			ownedArg = type(winnerOwned) == "number" and winnerOwned or 0
		end
		price = ns.cost.price(claimants, eligible, ownedArg, itemEffLevel)
	end
	local record = {
		u = result.u,
		S = result.S,
		eligible = eligible,
		claimants = claimants,
		price = price,
		itemLevel = itemEffLevel,
	}
	local fields = {
		d.id,
		result.winner or "",
		result.tier or "",
		result.u,
		result.S,
		eligible,
		claimants,
		price,
		itemEffLevel,
	}
	for _, row in ipairs(rows) do
		fields[#fields + 1] = ns.draw.encodeRow(row)
	end
	return result, record, fields
end
