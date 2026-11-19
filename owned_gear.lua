-- owned_gear.lua -- reads the player's best usable owned item level for an item's slot group.
-- Scans equipped slots 1..19 (excluding shirt/tabard) and bags 0..4 through ItemLocation;
-- ignores bank containers. Pair slots take the second-highest piece (or 0 with fewer than two).

local ns = _G.Hoardmark

local owned = {}
ns.ownedGear = owned

local function safe(call, ...)
	if type(call) ~= "function" then
		return false
	end
	return pcall(call, ...)
end

local function canDualWield()
	local ok, result = safe(_G.CanDualWield)
	return ok and result == true
end

local function canUseOwned(itemId)
	local playerInfo = _G.C_PlayerInfo
	if type(playerInfo) ~= "table" or type(playerInfo.CanUseItem) ~= "function" then
		return nil
	end
	local ok, usable = safe(playerInfo.CanUseItem, itemId)
	if not ok or type(usable) ~= "boolean" then
		return nil
	end
	return usable
end

-- Read the effective item level at loc. Equipment slots require GetCurrentItemLevel;
-- bag slots fall back to C_Item.GetItemInfo when GetCurrentItemLevel returns nil.
local function readPieceLevel(loc, link)
	local items = _G.C_Item
	local ok, cur = safe(items.GetCurrentItemLevel, loc)
	if ok and type(cur) == "number" then
		if cur > 1 then
			return cur
		end
		local iok, name, _, _, _, req = safe(items.GetItemInfo, link)
		if not iok or type(name) ~= "string" then
			return nil
		end
		return ns.cost.effectiveItemLevel(cur, req)
	end
	if loc.IsBagAndSlot and loc:IsBagAndSlot() then
		local iok, name, _, _, infoLevel, req = safe(items.GetItemInfo, link)
		if not iok or type(name) ~= "string" or type(infoLevel) ~= "number" then
			return nil
		end
		return ns.cost.effectiveItemLevel(infoLevel, req)
	end
	return nil
end

local function inspectLocation(loc, hintLink, targetGroup, dualWield)
	local items = _G.C_Item
	local existsOk, exists = safe(items.DoesItemExist, loc)
	if not existsOk or not exists then
		return "skip"
	end
	local linkOk, link = safe(items.GetItemLink, loc)
	if not linkOk or type(link) ~= "string" or link == "" then
		link = hintLink
	end
	if type(link) ~= "string" or link == "" then
		return "unknown"
	end
	local instOk, itemId, _, _, equipLoc = safe(items.GetItemInfoInstant, link)
	if not instOk or not itemId then
		return "unknown"
	end
	if not ns.slotgroups.fits(targetGroup, equipLoc, dualWield) then
		return "skip"
	end
	local usable = canUseOwned(itemId)
	if usable == nil then
		return "unknown"
	end
	if not usable then
		return "skip"
	end
	local level = readPieceLevel(loc, link)
	if type(level) ~= "number" then
		return "unknown"
	end
	return "ok", level
end

-- Returns (level, status):
--   number, "ok"      -> equipment slot group resolved (0 when empty or pair has < 2 pieces)
--   nil, "nonequip"   -> item has no slot group (shirt, tabard, recipe, reagent, etc.)
--   nil, "unknown"    -> a needed read could not be answered yet
function owned.level(itemId, _)
	local items = _G.C_Item
	if not itemId or type(items) ~= "table" or type(items.GetItemInfoInstant) ~= "function" then
		return nil, "unknown"
	end
	local ok, resolvedId, _, _, equipLoc = safe(items.GetItemInfoInstant, itemId)
	if not ok or not resolvedId then
		return nil, "unknown"
	end
	local dualWield = canDualWield()
	local targetGroup, isPair = ns.slotgroups.resolve(equipLoc, dualWield)
	if not targetGroup then
		return nil, "nonequip"
	end
	local itemLoc = _G.ItemLocation
	if type(itemLoc) ~= "table" or type(items.DoesItemExist) ~= "function" then
		return nil, "unknown"
	end

	local first, second, count = 0, 0, 0
	local function record(level)
		count = count + 1
		if level >= first then
			second = first
			first = level
		elseif level > second then
			second = level
		end
	end

	for slot = 1, 19 do
		if slot ~= 4 and slot ~= 19 then
			local loc = itemLoc:CreateFromEquipmentSlot(slot)
			local state, level = inspectLocation(loc, nil, targetGroup, dualWield)
			if state == "unknown" then
				return nil, "unknown"
			elseif state == "ok" then
				record(level)
			end
		end
	end

	local container = _G.C_Container
	if type(container) == "table" and type(container.GetContainerNumSlots) == "function" then
		for bag = 0, 4 do
			local sok, numSlots = safe(container.GetContainerNumSlots, bag)
			if sok and type(numSlots) == "number" and numSlots > 0 then
				for slot = 1, numSlots do
					local info
					if type(container.GetContainerItemInfo) == "function" then
						local cok, bagInfo = safe(container.GetContainerItemInfo, bag, slot)
						if not cok or bagInfo == nil then
							info = false
						else
							info = bagInfo
						end
					end
					if info ~= false then
						local loc = itemLoc:CreateFromBagAndSlot(bag, slot)
						local hint = type(info) == "table" and info.hyperlink or nil
						local state, level = inspectLocation(loc, hint, targetGroup, dualWield)
						if state == "unknown" then
							return nil, "unknown"
						elseif state == "ok" then
							record(level)
						end
					end
				end
			end
		end
	end

	if isPair then
		return (count >= 2) and second or 0, "ok"
	end
	return first, "ok"
end
