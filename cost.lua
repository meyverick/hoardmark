-- cost.lua -- effective item level fallback and seal-time contention/replacement pricing.
-- Price is an integer in [0, 100] computed by one exact round-half-up division.

local ns = _G.Hoardmark

local cost = { DEFAULT_REQ_LEVEL = 60, MAX_PRICE = 100 }
ns.cost = cost

-- Required-level fallback for items that report item level 1 or less.
function cost.effectiveItemLevel(itemLevel, requiredLevel)
	if type(itemLevel) == "number" and itemLevel > 1 then
		return itemLevel
	end
	local r = (type(requiredLevel) == "number" and requiredLevel > 0) and requiredLevel or cost.DEFAULT_REQ_LEVEL
	if r <= 60 then
		return math.max(1, r + 5)
	elseif r <= 70 then
		return 65 + 6.5 * (r - 60)
	elseif r <= 80 then
		return 130 + 10 * (r - 70)
	end
	return 230 + 18 * (r - 80)
end

-- Owned level argument for cost.price: numeric only for equipment items;
-- non-equipment items or unknown levels return nil (full replacement, R = 1).
function cost.ownedArg(owned, hasSlot)
	if hasSlot and type(owned) == "number" then
		return owned
	end
	return nil
end

-- Seal-time Need price: C * R in [0, 100], single round-half-up integer division.
-- owned == nil denotes a non-equipment item (full replacement, R = 1).
function cost.price(claimants, eligible, owned, itemLevel)
	local c = type(claimants) == "number" and math.floor(claimants) or 0
	if c <= 1 then
		return 0
	end
	local e = type(eligible) == "number" and math.floor(eligible) or c
	if e < c then
		e = c
	end
	local item = type(itemLevel) == "number" and math.max(1, math.floor(itemLevel)) or 1
	local own = (owned == nil) and item or math.max(0, math.floor(owned))
	local num = cost.MAX_PRICE * (c - 1) * math.min(own, item)
	local den = math.max(1, e - 1) * item
	return math.floor((2 * num + den) / (2 * den))
end
