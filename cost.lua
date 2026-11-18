-- cost.lua -- the mockup's item price formula, frozen when a vote is staged.
-- cost = 100 * (effIlvl/ref)^2.2 * slotWeight * qualityMult * vendorFactor, minimum 5 IP.

local ns = _G.Hoardmark

local cost = { REFERENCE_ILVL = 81, MIN_COST = 5, DEFAULT_REQ_LEVEL = 60 }
ns.cost = cost

local SLOT_WEIGHT = {
	[17] = 1.25,
	[12] = 1.15,
	[15] = 1.15,
	[26] = 1.15,
	[1] = 1.00,
	[5] = 1.00,
	[7] = 1.00,
	[20] = 1.00,
	[13] = 0.80,
	[21] = 0.80,
	[22] = 0.80,
	[3] = 0.75,
	[6] = 0.75,
	[8] = 0.75,
	[10] = 0.75,
	[14] = 0.60,
	[23] = 0.60,
	[2] = 0.56,
	[9] = 0.56,
	[11] = 0.56,
	[16] = 0.56,
	[28] = 0.50,
	[18] = 0.35,
	[4] = 0.20,
	[19] = 0.20,
	[25] = 0.20,
}
cost.SLOT_WEIGHT = SLOT_WEIGHT
local UNKNOWN_SLOT_WEIGHT = 0.75

local QUALITY_MULT = { [0] = 0.40, [1] = 0.60, [2] = 0.70, [3] = 0.80, [4] = 1.00, [5] = 1.35, [6] = 1.45 }
cost.QUALITY_MULT = QUALITY_MULT

local function clamp(value, low, high)
	return math.min(high, math.max(low, value))
end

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

-- Inventory type decides the weight; type 0 falls back to class and subclass.
function cost.slotWeight(inventoryType, classId, subclassId)
	if type(inventoryType) == "number" and inventoryType > 0 then
		return SLOT_WEIGHT[inventoryType] or UNKNOWN_SLOT_WEIGHT
	end
	classId, subclassId = classId or 0, subclassId or 0
	if classId == 12 then
		return 0.90
	elseif classId == 15 and subclassId == 5 then
		return 0.75
	elseif classId == 15 and subclassId == 2 then
		return 0.30
	elseif classId == 15 then
		return 0.85
	elseif classId == 1 then
		return 0.35
	elseif classId == 9 or classId == 3 then
		return 0.25
	elseif classId == 16 then
		return 0.20
	elseif classId == 0 then
		return 0.10
	end
	return 0.15
end

function cost.qualityMultiplier(quality)
	return QUALITY_MULT[quality] or 1.00
end

-- item: { itemLevel, requiredLevel, inventoryType, classId, subclassId, quality, sellPrice }
function cost.resolve(item)
	if type(item) ~= "table" then
		return cost.MIN_COST
	end
	local eff = cost.effectiveItemLevel(item.itemLevel, item.requiredLevel)
	local levelFactor = clamp((eff / cost.REFERENCE_ILVL) ^ 2.2, 0.35, 2.50)
	local weight = cost.slotWeight(item.inventoryType, item.classId, item.subclassId)
	local quality = cost.qualityMultiplier(item.quality)
	local vendor = 1.00
	local sell = item.sellPrice
	if type(sell) == "number" and sell > 0 then
		local expected = math.max(100, 18 * eff ^ 1.65 * weight * quality)
		vendor = clamp((sell / expected) ^ 0.15, 0.92, 1.12)
	end
	return math.max(cost.MIN_COST, math.floor(100 * levelFactor * weight * quality * vendor + 0.5))
end
