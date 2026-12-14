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

-- Trait/skill/inspect events register optionally so unknown names can never abort load.
local function optionalEvent(name)
	for _, event in ipairs(ns.OPTIONAL_EVENTS) do
		if event == name then
			return true
		end
	end
	return false
end
check("trait events registered", optionalEvent("ACTIVE_TALENT_GROUP_CHANGED") and optionalEvent("PLAYER_TALENT_UPDATE"))
check(
	"trait config events registered",
	optionalEvent("TRAIT_CONFIG_UPDATED") and optionalEvent("TRAIT_TREE_CURRENCY_INFO_UPDATED")
)
check("inspect ready registered", optionalEvent("INSPECT_READY") and optionalEvent("SKILL_LINES_CHANGED"))

S.realPrint("test_namespace ok")
