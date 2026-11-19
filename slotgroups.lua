-- slotgroups.lua -- maps WoW itemEquipLoc strings to Hoardmark slot groups and pair flags.
-- Shirt (INVTYPE_BODY), tabard (INVTYPE_TABARD), bags and non-equipment map to nil.

local ns = _G.Hoardmark

local slotgroups = {}
ns.slotgroups = slotgroups

local GROUPS = {
	INVTYPE_HEAD = { group = "HEAD", pair = false },
	INVTYPE_NECK = { group = "NECK", pair = false },
	INVTYPE_SHOULDER = { group = "SHOULDER", pair = false },
	INVTYPE_CHEST = { group = "CHEST", pair = false },
	INVTYPE_ROBE = { group = "CHEST", pair = false },
	INVTYPE_WAIST = { group = "WAIST", pair = false },
	INVTYPE_LEGS = { group = "LEGS", pair = false },
	INVTYPE_FEET = { group = "FEET", pair = false },
	INVTYPE_WRIST = { group = "WRIST", pair = false },
	INVTYPE_HAND = { group = "HAND", pair = false },
	INVTYPE_CLOAK = { group = "CLOAK", pair = false },
	INVTYPE_FINGER = { group = "FINGER", pair = true },
	INVTYPE_TRINKET = { group = "TRINKET", pair = true },
	INVTYPE_2HWEAPON = { group = "MAINHAND", pair = false },
	INVTYPE_WEAPONMAINHAND = { group = "MAINHAND", pair = false },
	INVTYPE_WEAPON = { group = "MAINHAND", pair = false },
	INVTYPE_SHIELD = { group = "OFFHAND", pair = false },
	INVTYPE_HOLDABLE = { group = "OFFHAND", pair = false },
	INVTYPE_WEAPONOFFHAND = { group = "OFFHAND", pair = false },
	INVTYPE_RANGED = { group = "RANGED", pair = false },
	INVTYPE_RANGEDRIGHT = { group = "RANGED", pair = false },
	INVTYPE_THROWN = { group = "RANGED", pair = false },
	INVTYPE_RELIC = { group = "RANGED", pair = false },
}
slotgroups.GROUPS = GROUPS

-- Resolve an itemEquipLoc to (group, isPair). Returns nil, false for non-equipment, shirt, tabard.
function slotgroups.resolve(equipLoc, dualWield)
	if type(equipLoc) ~= "string" then
		return nil, false
	end
	if equipLoc == "INVTYPE_WEAPON" and dualWield then
		return "ONEHAND", true
	end
	local entry = GROUPS[equipLoc]
	if not entry then
		return nil, false
	end
	return entry.group, entry.pair
end

-- True when an owned piece with ownedEquipLoc competes in targetGroup.
-- One-hand weapons fit MAINHAND even for classes that can dual-wield (e.g. 2H drop vs 1H + shield).
function slotgroups.fits(targetGroup, ownedEquipLoc, dualWield)
	if not targetGroup or type(ownedEquipLoc) ~= "string" then
		return false
	end
	if targetGroup == "MAINHAND" and ownedEquipLoc == "INVTYPE_WEAPON" then
		return true
	end
	local group = slotgroups.resolve(ownedEquipLoc, dualWield)
	return group == targetGroup
end
