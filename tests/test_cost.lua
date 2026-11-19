-- test_cost.lua -- effective item level fallback and whitepaper seal-time pricing.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.load("core.lua", "cost.lua")
local cost = ns.cost

-- Removed staged-formula surface stays gone.
check("resolve removed", cost.resolve == nil)
check("slotWeight removed", cost.slotWeight == nil)
check("qualityMultiplier removed", cost.qualityMultiplier == nil)

-- Required-level fallback: itemLevel <= 1, reqLevel 0 or nil default to 60 (effIlvl 65).
check("effective level 65 for missing reqLevel", cost.effectiveItemLevel(1, nil) == 65)
check("effective level 65 for zero reqLevel", cost.effectiveItemLevel(0, 0) == 65)
check("high item level wins over fallback", cost.effectiveItemLevel(100, 10) == 100)
check("req 1 floors at 6", cost.effectiveItemLevel(1, 1) == 6)
check("req 60 band", cost.effectiveItemLevel(nil, 60) == 65)
check("req 70 band", cost.effectiveItemLevel(nil, 70) == 130)
check("req 80 band", cost.effectiveItemLevel(nil, 80) == 230)
check("req 90 band", cost.effectiveItemLevel(nil, 90) == 410)

-- Whitepaper pricing cases: price(claimants, eligible, owned, itemLevel).
check("uncontested is 0", cost.price(1, 6, 100, 150) == 0)
check("zero claimants is 0", cost.price(0, 6, 100, 150) == 0)
check("lightly contested major upgrade 5/2/75/150 gives 13", cost.price(2, 5, 75, 150) == 13)
check("fully contested sidegrade 4/4/150/150 gives 100", cost.price(4, 4, 150, 150) == 100)
check("fully contested major upgrade 4/4/75/150 gives 50", cost.price(4, 4, 75, 150) == 50)
check("lightly contested non-equipment 25/4 gives 13", cost.price(4, 25, nil, 1) == 13)
check("fully contested non-equipment 2/2 gives 100", cost.price(2, 2, nil, 1) == 100)
check("owned 0 gives 0 even when contested", cost.price(4, 4, 0, 150) == 0)
check("eligible clamped to at least claimants", cost.price(4, 2, 150, 150) == 100)
check("owned above item level caps at 100", cost.price(4, 4, 200, 150) == 100)

-- cost.ownedArg: numeric only for equipment items; unknown or non-equipment becomes nil (R = 1).
check("ownedArg keeps numeric level on equipment", cost.ownedArg(75, true) == 75)
check("ownedArg keeps zero for empty slot on equipment", cost.ownedArg(0, true) == 0)
check("ownedArg maps unknown level to nil on equipment", cost.ownedArg(nil, true) == nil)
check("ownedArg maps false to nil on equipment", cost.ownedArg(false, true) == nil)
check("ownedArg maps non-equipment to nil", cost.ownedArg(75, false) == nil and cost.ownedArg(0, false) == nil)
check("unknown winner level prices as equal item, never free", cost.price(2, 2, cost.ownedArg(nil, true), 150) == 100)
check("empty slot prices at zero", cost.price(2, 2, cost.ownedArg(0, true), 150) == 0)

-- Bounds and monotonicity in owned item level.
for e = 2, 10 do
	for c = 1, e do
		local prev = 0
		for owned = 0, 160, 5 do
			local p = cost.price(c, e, owned, 150)
			check("integer price", p == math.floor(p))
			check("price in [0, 100]", p >= 0 and p <= 100)
			check("monotonic in owned", p >= prev)
			prev = p
		end
	end
end

print = S.realPrint
io.write("test_cost ok\n")
