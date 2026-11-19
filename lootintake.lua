-- lootintake.lua -- staging sources: the loot window snapshot and the cursor. Items stage only when
-- the client has their data (never blind); a cache miss waits for GET_ITEM_INFO_RECEIVED. The cost
-- is resolved here once, at stage time, and never recomputed.

local ns = _G.Hoardmark

local intake = { list = {}, pending = {}, unreadable = {} }
ns.lootintake = intake

local function itemId(link)
	return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- Item facts for the cost formula; nil while the client has not cached the item.
function intake.itemFacts(link)
	local name, _, quality, itemLevel, minLevel, _, _, _, _, icon, sellPrice, classId, subclassId =
		C_Item.GetItemInfo(link)
	if not name then
		return nil
	end
	local id = itemId(link)
	local inventoryType = id and _G.C_Item.GetItemInventoryTypeByID and C_Item.GetItemInventoryTypeByID(id) or 0
	return {
		name = name,
		quality = quality,
		itemLevel = itemLevel,
		requiredLevel = minLevel,
		icon = icon,
		sellPrice = sellPrice,
		classId = classId,
		subclassId = subclassId,
		inventoryType = inventoryType or 0,
	}
end

-- Snapshot on open: one entry per distinct item slot, skipping slots whose link is nil
-- (coin and other non-item slots).
function intake.onLootOpened()
	intake.list = {}
	local seen = {}
	for slot = 1, GetNumLootItems() do
		local link = GetLootSlotLink(slot)
		if link and not seen[slot] then
			seen[slot] = true
			intake.list[#intake.list + 1] = { slot = slot, link = link, itemId = itemId(link) }
		end
	end
end

function intake.onLootClosed()
	intake.list = {}
end

-- An awarded item leaves the list.
function intake.drop(link)
	for index, entry in ipairs(intake.list) do
		if entry.link == link then
			table.remove(intake.list, index)
			return true
		end
	end
	return false
end

-- Cursor pick-up: the item link when the cursor holds one.
function intake.cursorItem()
	local kind, _, link = GetCursorInfo()
	if kind == "item" and type(link) == "string" then
		return link
	end
	return nil
end

-- Build a staged item with its frozen cost, or note it unreadable and wait for the data.
function intake.stage(link, filter, note)
	local facts = intake.itemFacts(link)
	if not facts then
		local id = itemId(link)
		if id then
			intake.pending[id] = { link = link, filter = filter, note = note }
		end
		intake.unreadable[link] = true
		return nil, "item data is not cached yet"
	end
	intake.unreadable[link] = nil
	local id = itemId(link)
	local override = id and ns.templates.get(id)
	if filter == nil then
		filter = ns.filterDefaults.resolve(id, facts)
		note = note or (override and override.note) or ""
	else
		local clean, reason = ns.filter.normalize(filter)
		if not clean then
			return nil, reason
		end
		filter = clean
	end
	return {
		link = link,
		itemId = id,
		name = facts.name,
		quality = facts.quality,
		icon = facts.icon,
		cost = ns.cost.resolve(facts),
		filter = filter,
		note = note or "",
	}
end

-- GET_ITEM_INFO_RECEIVED: retry the waiting item, then tell the UI it is ready.
function intake.onItemInfo(id, success)
	local waiting = intake.pending[id]
	if not waiting or success == false then
		return
	end
	local item = intake.stage(waiting.link, waiting.filter, waiting.note)
	if item then
		intake.pending[id] = nil
		if intake.onReady then
			intake.onReady(item)
		end
	end
end

ns.on("LOOT_OPENED", intake.onLootOpened)
ns.on("LOOT_CLOSED", intake.onLootClosed)
ns.on("GET_ITEM_INFO_RECEIVED", intake.onItemInfo)
