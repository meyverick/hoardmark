-- test_owned_gear.lua -- slot groups and owned item level scan over equipment and bags 0..4.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.load("core.lua", "cost.lua", "slotgroups.lua", "owned_gear.lua")
local owned = ns.ownedGear

local function resetGear()
	S.items, S.equipment, S.bags, S.unusable, S.dualWield, S.canUse = {}, {}, {}, {}, false, true
end

local function defineItem(id, equipLoc, ilvl, req)
	S.items[id] = { equipLoc = equipLoc, ilvl = ilvl, req = req or 60 }
	return { id = id, ilvl = ilvl, req = req or 60 }
end

-- 1. Single slot takes the best piece across equipped chest and bagged robe.
resetGear()
local dropChest = defineItem(100, "INVTYPE_CHEST", 50)
S.equipment[5] = defineItem(101, "INVTYPE_CHEST", 40)
S.bags[0] = { [1] = defineItem(102, "INVTYPE_ROBE", 45) }
local lvl, status = owned.level(dropChest.id)
check("single slot best piece across chest and robe", lvl == 45 and status == "ok")

-- 2. Rings use the weaker piece of the pair (36 and 38 -> 36).
resetGear()
local dropRing = defineItem(200, "INVTYPE_FINGER", 50)
S.equipment[11] = defineItem(201, "INVTYPE_FINGER", 36)
S.equipment[12] = defineItem(202, "INVTYPE_FINGER", 38)
lvl, status = owned.level(dropRing.id)
check("ring pair returns second highest (36)", lvl == 36 and status == "ok")

-- 3. One trinket leaves the pair empty -> 0.
resetGear()
local dropTrinket = defineItem(300, "INVTYPE_TRINKET", 50)
S.equipment[13] = defineItem(301, "INVTYPE_TRINKET", 44)
lvl, status = owned.level(dropTrinket.id)
check("one trinket gives 0", lvl == 0 and status == "ok")

-- 4. Bank containers and unusable pieces are ignored.
resetGear()
local dropHelm = defineItem(400, "INVTYPE_HEAD", 60)
S.equipment[1] = defineItem(401, "INVTYPE_HEAD", 30)
S.bags[-1] = { [1] = defineItem(402, "INVTYPE_HEAD", 58) } -- bank container
S.bags[5] = { [1] = defineItem(403, "INVTYPE_HEAD", 59) } -- bank bag
local plateHelm = defineItem(404, "INVTYPE_HEAD", 55)
S.unusable[plateHelm.id] = true
S.bags[1] = { [1] = plateHelm }
lvl, status = owned.level(dropHelm.id)
check("bank and unusable ignored", lvl == 30 and status == "ok")

-- 5. Dual-wield pair for one-hand weapons (34 and 30 -> 30).
resetGear()
S.dualWield = true
local drop1H = defineItem(500, "INVTYPE_WEAPON", 45)
S.equipment[16] = defineItem(501, "INVTYPE_WEAPON", 34)
S.equipment[17] = defineItem(502, "INVTYPE_WEAPON", 30)
lvl, status = owned.level(drop1H.id)
check("dual-wield 1H pair returns 30", lvl == 30 and status == "ok")

-- Dual-wield with only one 1H returns 0.
S.equipment[17] = nil
lvl, status = owned.level(drop1H.id)
check("dual-wield single 1H returns 0", lvl == 0 and status == "ok")

-- 6. One-hand weapon without dual-wield uses best main-hand weapon.
resetGear()
S.dualWield = false
local drop1HNoDW = defineItem(600, "INVTYPE_WEAPON", 50)
S.equipment[16] = defineItem(601, "INVTYPE_2HWEAPON", 42)
S.bags[0] = { [1] = defineItem(602, "INVTYPE_WEAPONMAINHAND", 38) }
lvl, status = owned.level(drop1HNoDW.id)
check("non-dual-wield 1H takes best main hand (42)", lvl == 42 and status == "ok")

-- 7. Two-hand weapon compares with main hand (including 1H + shield on a dual-wield class).
resetGear()
S.dualWield = true
local drop2H = defineItem(700, "INVTYPE_2HWEAPON", 55)
S.equipment[16] = defineItem(701, "INVTYPE_WEAPON", 41)
S.equipment[17] = defineItem(702, "INVTYPE_SHIELD", 48)
lvl, status = owned.level(drop2H.id)
check("2H compares against main hand 1H, ignoring shield", lvl == 41 and status == "ok")

-- 8. Shirt and tabard carry no slot group and price as non-equipment.
resetGear()
local dropShirt = defineItem(800, "INVTYPE_BODY", 1)
local dropTabard = defineItem(801, "INVTYPE_TABARD", 1)
lvl, status = owned.level(dropShirt.id)
check("shirt excluded as nonequip", lvl == nil and status == "nonequip")
lvl, status = owned.level(dropTabard.id)
check("tabard excluded as nonequip", lvl == nil and status == "nonequip")
check("shirt prices as non-equipment", ns.cost.price(4, 25, lvl, 1) == 13)

-- 9. Unknown reads give nil with unknown status (never 0).
resetGear()
local dropBoots = defineItem(900, "INVTYPE_FEET", 50)
S.equipment[8] = { id = 901, unknownIlvl = true }
S.items[901] = { equipLoc = "INVTYPE_FEET" }
lvl, status = owned.level(dropBoots.id)
check("unknown equipped level gives nil", lvl == nil and status == "unknown")

-- Unknown bag read (both GetCurrentItemLevel and GetItemInfo unavailable) gives nil.
resetGear()
local dropLegs = defineItem(910, "INVTYPE_LEGS", 50)
S.bags[0] = { [1] = { id = 911, link = false } }
lvl, status = owned.level(dropLegs.id)
check("unknown bag link gives nil", lvl == nil and status == "unknown")

-- Bag fallback to C_Item.GetItemInfo when GetCurrentItemLevel returns nil.
resetGear()
local dropGloves = defineItem(920, "INVTYPE_HAND", 50)
S.items[921] = { equipLoc = "INVTYPE_HAND", ilvl = 39, req = 34 }
S.bags[0] = { [1] = { id = 921, unknownIlvl = true } }
lvl, status = owned.level(dropGloves.id)
check("bag fallback reads GetItemInfo level (39)", lvl == 39 and status == "ok")

-- Classic ilvl 1 piece uses cost.effectiveItemLevel fallback.
resetGear()
local dropBelt = defineItem(930, "INVTYPE_WAIST", 70)
S.items[931] = { equipLoc = "INVTYPE_WAIST", ilvl = 1, req = 60 }
S.equipment[6] = { id = 931, ilvl = 1 }
lvl, status = owned.level(dropBelt.id)
check("ilvl 1 piece uses effectiveItemLevel (65)", lvl == 65 and status == "ok")

print = S.realPrint
io.write("test_owned_gear ok\n")
