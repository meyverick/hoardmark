-- test_namespace.lua -- Hoardmark owns the runtime namespace: one canonical
-- `_G.Hoardmark` table, no `_G.LootRoll` table on fresh load.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

_G.LootRoll = nil
local ns = S.fullLoad()

check("canonical namespace exists", type(_G.Hoardmark) == "table")
check("loaded table is the canonical one", ns == _G.Hoardmark)
check("no legacy namespace table", _G.LootRoll == nil)
check("addon identity is Hoardmark", ns.ADDON == "Hoardmark")

S.realPrint("test_namespace ok")
