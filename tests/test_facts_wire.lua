-- test_facts_wire.lua -- round-trip, unknowns, worst-case byte budget and malformed rejection.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.load("core.lua", "protocol.lua", "facts_wire.lua")
local fw = ns.factsWire

local function equalSet(a, b)
	if
		a.classToken ~= b.classToken
		or a.specName ~= b.specName
		or a.secondSpec ~= b.secondSpec
		or a.level ~= b.level
	then
		return false
	end
	if a.knowsRecipe ~= b.knowsRecipe or a.ownsCollectible ~= b.ownsCollectible or a.canUse ~= b.canUse then
		return false
	end
	if a.ownedLevel ~= b.ownedLevel or a.avgIlvl ~= b.avgIlvl then
		return false
	end
	if (a.professions == nil) ~= (b.professions == nil) then
		return false
	end
	if a.professions then
		local ca, cb = 0, 0
		for k, v in pairs(a.professions) do
			ca = ca + 1
			if b.professions[k] ~= v then
				return false
			end
		end
		for _ in pairs(b.professions) do
			cb = cb + 1
		end
		if ca ~= cb then
			return false
		end
	end
	return true
end

-- 1. Full round-trip with equipment owned level.
local full = {
	classToken = "WARRIOR",
	specName = "Protection",
	secondSpec = "Arms",
	level = 60,
	professions = { Blacksmithing = 300, Engineering = 295 },
	knowsRecipe = false,
	ownsCollectible = true,
	canUse = true,
	ownedLevel = 75,
	avgIlvl = 68.25,
}
local encoded, err = fw.encode(full)
check("full encodes", encoded ~= nil and err == nil)
local decoded, derr = fw.decode(encoded)
check("full decodes", decoded ~= nil and derr == nil)
check("full round-trip exact", equalSet(full, decoded))

-- 2. All-unknown set round-trips cleanly.
local unknown = {}
local encU = assert(fw.encode(unknown))
for i = 1, fw.FIELD_COUNT do
	check("unknown field " .. i .. " is ?", encU[i] == "?")
end
local decU = assert(fw.decode(encU))
check("unknown round-trip exact", equalSet(unknown, decU))

-- 3. Non-equipment item (ownedLevel = false) and empty professions ({}) stay distinct from unknown.
local nonEquip = {
	classToken = "MAGE",
	specName = false,
	secondSpec = false,
	level = 60,
	professions = {},
	knowsRecipe = true,
	ownsCollectible = false,
	canUse = false,
	ownedLevel = false,
}
local encNE = assert(fw.encode(nonEquip))
check("non-equip encodes as -", encNE[8] == "-")
check("known-unspecialized specs encode as -", encNE[2] == "-" and encNE[10] == "-")
check("empty profs encodes as empty string", encNE[4] == "")
local decNE = assert(fw.decode(encNE))
check("non-equip round-trip exact", equalSet(nonEquip, decNE))

-- 4. Offset decoding (as in DECLARE: drawId, tier, f1..f9).
local withPrefix = { "draw-42", "N" }
for _, f in ipairs(encoded) do
	withPrefix[#withPrefix + 1] = f
end
local decOff = assert(fw.decode(withPrefix, 3))
check("offset decode exact", equalSet(full, decOff))
local wireMsg = assert(ns.encode("DECLARE", withPrefix))
check("DECLARE fits under 255 bytes", #wireMsg <= ns.MAX_MESSAGE_BYTES)

-- 5. Longest realistic fact set stays strictly under 255 bytes with full DECLARE header.
local longest = {
	classToken = "DEMONHUNTER",
	specName = "Beast Mastery",
	level = 100,
	professions = { Leatherworking = 300, Blacksmithing = 300 },
	knowsRecipe = true,
	ownsCollectible = true,
	canUse = true,
	ownedLevel = 9999,
	avgIlvl = 999.99,
}
local encLong = assert(fw.encode(longest))
local longFields = { "1234567890-abcdef-123456", "N" }
for _, f in ipairs(encLong) do
	longFields[#longFields + 1] = f
end
local longWire = assert(ns.encode("DECLARE", longFields))
check("longest realistic DECLARE <= 255 bytes (" .. #longWire .. ")", #longWire <= 255)
check("longest realistic round-trips", equalSet(longest, assert(fw.decode(encLong))))

-- 6. Over-budget input is rejected by encode; an over-long spec name encodes unknown.
local tooLong, budgetErr = fw.encode({ professions = { [string.rep("A", 230)] = 300 } })
check("oversized fact set rejected", tooLong == nil and budgetErr ~= nil)
local longSpec = assert(fw.encode({ specName = string.rep("A", 41) }))
check("over-long spec encodes unknown", longSpec[2] == "?" and assert(fw.decode(longSpec)).specName == nil)

-- 7. Malformed fields rejected by decode.
local badCases = {
	{ "truncated", { "WARRIOR", "?", "60" } },
	{ "bad class lowercase", { "warrior", "?", "60", "", "?", "?", "?", "0", "?" } },
	{ "bad spec empty", { "WARRIOR", "", "60", "", "?", "?", "?", "0", "?" } },
	{ "bad level text", { "WARRIOR", "?", "sixty", "", "?", "?", "?", "0", "?" } },
	{ "bad level zero", { "WARRIOR", "?", "0", "", "?", "?", "?", "0", "?" } },
	{ "bad prof format", { "WARRIOR", "?", "60", "Mining", "?", "?", "?", "0", "?" } },
	{ "too many profs", { "WARRIOR", "?", "60", "A:1,B:2,C:3", "?", "?", "?", "0", "?" } },
	{ "bad tri recipe", { "WARRIOR", "?", "60", "", "2", "?", "?", "0", "?" } },
	{ "bad tri collectible", { "WARRIOR", "?", "60", "", "?", "yes", "?", "0", "?" } },
	{ "bad tri canUse", { "WARRIOR", "?", "60", "", "?", "?", "x", "0", "?" } },
	{ "bad owned negative", { "WARRIOR", "?", "60", "", "?", "?", "?", "-5", "?" } },
	{ "bad avg zero", { "WARRIOR", "?", "60", "", "?", "?", "?", "0", "0" } },
	{ "bad avg text", { "WARRIOR", "?", "60", "", "?", "?", "?", "0", "abc" } },
	{ "bad secondSpec empty", { "WARRIOR", "?", "60", "", "?", "?", "?", "0", "?", "" } },
	{ "bad secondSpec digits", { "WARRIOR", "?", "60", "", "?", "?", "?", "0", "?", "Arms2" } },
	{
		"bad secondSpec four tokens",
		{ "WARRIOR", "?", "60", "", "?", "?", "?", "0", "?", "Arms/Fury/Protection/Holy" },
	},
	{
		"bad active spec four tokens",
		{ "WARRIOR", "Arms/Fury/Protection/Holy", "60", "", "?", "?", "?", "0", "?", "?" },
	},
}
for _, case in ipairs(badCases) do
	local res, why = fw.decode(case[2])
	check("rejects " .. case[1], res == nil and why ~= nil)
end

-- 8. Dual Spec: tied active plus a second spec round-trips in one message under 255 bytes.
local dual = {
	classToken = "HUNTER",
	specName = "Beast Mastery/Marksmanship",
	secondSpec = "Beast Mastery/Survival",
	level = 100,
	professions = { Leatherworking = 300, Blacksmithing = 300 },
	knowsRecipe = true,
	ownsCollectible = true,
	canUse = true,
	ownedLevel = 9999,
	avgIlvl = 999.99,
}
local encDual = assert(fw.encode(dual))
check("dual_spec_round_trip_under_255_bytes: ten fields", #encDual == 10 and fw.FIELD_COUNT == 10)
local dualFields = { "1234567890-abcdef-123456", "N" }
for _, f in ipairs(encDual) do
	dualFields[#dualFields + 1] = f
end
local dualWire = assert(ns.encode("DECLARE", dualFields))
check("dual_spec_round_trip_under_255_bytes: DECLARE " .. #dualWire .. " bytes <= 255", #dualWire <= 255)
check("dual_spec_round_trip_under_255_bytes: round-trip exact", equalSet(dual, assert(fw.decode(encDual))))
check("dual_spec_round_trip_under_255_bytes: offset decode", equalSet(dual, assert(fw.decode(dualFields, 3))))

-- 9. Legacy 9-field payloads decode cleanly with secondSpec unknown (nil).
local legacy = {}
for index = 1, 9 do
	legacy[index] = encDual[index]
end
local decLegacy = assert(fw.decode(legacy))
check(
	"legacy_nine_field_compat: nine fields decode with secondSpec nil",
	decLegacy.secondSpec == nil and decLegacy.specName == dual.specName and fw.MIN_FIELD_COUNT == 9
)
local withPrefixLegacy = { "draw-42", "N" }
for _, f in ipairs(legacy) do
	withPrefixLegacy[#withPrefixLegacy + 1] = f
end
check(
	"legacy_nine_field_compat: DECLARE offset legacy decodes",
	assert(fw.decode(withPrefixLegacy, 3)).secondSpec == nil
)

print = S.realPrint
io.write("test_facts_wire ok\n")
