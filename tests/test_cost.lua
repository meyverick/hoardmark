-- test_cost.lua -- the mockup formula: golden vectors, clamps, fallbacks, every weight.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.load("core.lua", "cost.lua")
local cost = ns.cost

local function price(fields)
	local item = { itemLevel = 81, quality = 4, inventoryType = 17, sellPrice = 0 }
	for key, value in pairs(fields or {}) do
		item[key] = value
	end
	return cost.resolve(item)
end

-- Golden vectors.
check("Ashkandi prices at 140", price({ sellPrice = 246850 }) == 140)
check("mid-band vendor ratio gives 129", price({ sellPrice = 40000 }) == 129)
check("no sell price skips the vendor factor", price() == 125)

-- Required-level fallback: itemLevel <= 1, reqLevel 0 or nil default to 60 (effIlvl 65).
check("effective level 65 for missing reqLevel", cost.effectiveItemLevel(1, nil) == 65)
check("effective level 65 for zero reqLevel", cost.effectiveItemLevel(0, 0) == 65)
check("fallback vector", price({ itemLevel = 1, requiredLevel = nil }) == price({ itemLevel = 65 }))
check("high item level wins over fallback", cost.effectiveItemLevel(100, 10) == 100)
check("req 1 floors at 6", cost.effectiveItemLevel(1, 1) == 6)
check("req 60 band", cost.effectiveItemLevel(nil, 60) == 65)
check("req 70 band", cost.effectiveItemLevel(nil, 70) == 130)
check("req 80 band", cost.effectiveItemLevel(nil, 80) == 230)
check("req 90 band", cost.effectiveItemLevel(nil, 90) == 410)

-- Clamps.
check("minimum cost is 5", price({ itemLevel = 2, inventoryType = 18, quality = 0 }) == 5)
local capped = price({ itemLevel = 1000 })
check("level factor clamps at 2.50", capped == math.floor(100 * 2.5 * 1.25 * 1.00 + 0.5))
check("vendor factor clamps low", price({ sellPrice = 1 }) == math.floor(100 * 1.25 * 0.92 + 0.5))
check("vendor factor clamps high", price({ sellPrice = 99999999 }) == 140)
check("non-table item costs the minimum", cost.resolve(nil) == 5)

-- Every inventory type weight from the mockup table.
local expected = {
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
for inventoryType, weight in pairs(expected) do
	check("inventory type " .. inventoryType, cost.slotWeight(inventoryType, 0, 0) == weight)
end
check("unknown non-zero inventory type", cost.slotWeight(99, 0, 0) == 0.75)

-- Class and subclass fallbacks when the inventory type is 0.
local classWeights = {
	{ 12, 0, 0.90 },
	{ 15, 5, 0.75 },
	{ 15, 2, 0.30 },
	{ 15, 0, 0.85 },
	{ 1, 0, 0.35 },
	{ 9, 0, 0.25 },
	{ 3, 0, 0.25 },
	{ 16, 0, 0.20 },
	{ 0, 0, 0.10 },
	{ 7, 0, 0.15 },
}
for _, case in ipairs(classWeights) do
	check("class " .. case[1] .. "/" .. case[2], cost.slotWeight(0, case[1], case[2]) == case[3])
end
check("nil classes read as 0", cost.slotWeight(nil, nil, nil) == 0.10)

-- Quality multipliers.
local quality = { [0] = 0.40, [1] = 0.60, [2] = 0.70, [3] = 0.80, [4] = 1.00, [5] = 1.35, [6] = 1.45 }
for id, mult in pairs(quality) do
	check("quality " .. id, cost.qualityMultiplier(id) == mult)
end
check("unknown quality is 1.00", cost.qualityMultiplier(9) == 1.00)

print = S.realPrint
io.write("test_cost ok\n")
