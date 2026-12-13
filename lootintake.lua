-- lootintake.lua -- staging sources: the loot window snapshot and the cursor. Items stage only when
-- the client has their data (never blind); a cache miss waits for GET_ITEM_INFO_RECEIVED.
-- Automatic intake (config host only): on LOOT_OPENED, item slots at or above the loot threshold
-- are deduplicated by opaque loot-source fingerprint, resolved through `stage`, and either appended
-- to the roll queue with the Create preview opened (when idle) or buffered in `buffered` while a
-- draw is open / the queue waits on combat, flushing into the queue when the chain finishes.

local ns = _G.Hoardmark

local intake = { list = {}, pending = {}, unreadable = {}, buffered = {}, seen = {} }
ns.lootintake = intake

-- Per-open counter for the fallback fingerprint used when GetLootSourceInfo is unavailable.
local lootSeq = 0

local function itemId(link)
	return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local function readable(value)
	if ns.readable then
		return ns.readable(value)
	end
	return value
end

local function readableNumber(value)
	local number = readable(value)
	return type(number) == "number" and number or nil
end

-- True in combat via the shared combat lock, without firing its error banner: InCombat is
-- checked first, so Locked only runs out of combat (where it simply returns false).
local function locked()
	local uiStyle = ns.UIStyle
	if not uiStyle then
		return false
	end
	if uiStyle.InCombat and uiStyle.InCombat() then
		return true
	end
	if uiStyle.Locked and uiStyle.Locked() then
		return true
	end
	return false
end

local function busy()
	if ns.draw and ns.draw.isOpen() then
		return true
	end
	return ns.queue ~= nil and ns.queue.runState() ~= nil and ns.queue.runState() == "WAITING_COMBAT"
end

local function openPreview()
	if locked() then
		return false
	end
	if ns.tool and ns.tool.open then
		ns.tool.open("create")
		return true
	end
	return false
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

-- Route one staged item: buffered while a draw is open or the queue waits on combat (the frozen
-- queue is never mutated), otherwise appended to the roll queue. Returns "queued", "buffered", nil.
local function routeStaged(item)
	if not item then
		return nil
	end
	if busy() then
		intake.buffered[#intake.buffered + 1] = item
		return "buffered"
	end
	local entry, why = ns.queue.add(item)
	if entry then
		return "queued"
	end
	if why == "a draw is open" then
		intake.buffered[#intake.buffered + 1] = item
		return "buffered"
	end
	return nil
end

-- Move buffered drops into the roll queue and open the Create preview. Refused (returns false,
-- buffered items kept) while a draw is open, while WAITING_COMBAT, while the queue still holds
-- chained entries, or in combat: combat.poll retries the flush once combat clears.
function intake.flushBuffer()
	if #intake.buffered == 0 then
		return false
	end
	if not ns.queue then
		return false
	end
	if busy() then
		return false
	end
	if ns.queue.count() > 0 then
		return false
	end
	if locked() then
		return false
	end
	local buffered, failed = intake.buffered, {}
	intake.buffered = {}
	local moved = 0
	for _, item in ipairs(buffered) do
		if ns.queue.add(item) then
			moved = moved + 1
		else
			failed[#failed + 1] = item
		end
	end
	if #failed > 0 then
		for _, item in ipairs(failed) do
			intake.buffered[#intake.buffered + 1] = item
		end
	end
	if moved == 0 then
		return false
	end
	ns.queue.setRunState("STOPPED")
	openPreview()
	return true
end

-- Snapshot on open: one entry per distinct item slot, skipping slots whose link is nil
-- (coin and other non-item slots). The snapshot feeds the loot list regardless of host or
-- threshold; automatic staging below applies the threshold, dedup and host gates.
function intake.onLootOpened()
	intake.list = {}
	lootSeq = lootSeq + 1
	local host = ns.canHost ~= nil and ns.canHost() == true
	local threshold = 0
	if _G.GetLootThreshold then
		threshold = readableNumber(GetLootThreshold()) or 0
	end
	local itemSlotType = _G.Enum and Enum.LootSlotType and Enum.LootSlotType.Item
	local occurrences = {}
	local queued = false
	for slot = 1, GetNumLootItems() do
		local link = GetLootSlotLink(slot)
		if link then
			local id = itemId(link)
			intake.list[#intake.list + 1] = { slot = slot, link = link, itemId = id }
		end
		if host and link then
			local slotType = _G.GetLootSlotType and readableNumber(GetLootSlotType(slot)) or nil
			local isItem = slotType == nil or itemSlotType == nil or slotType == itemSlotType
			local quality = nil
			if _G.GetLootSlotInfo then
				local _, _, _, _, slotQuality = GetLootSlotInfo(slot)
				quality = readableNumber(slotQuality)
			end
			if isItem and quality ~= nil and quality >= threshold then
				local guid = nil
				if _G.GetLootSourceInfo then
					guid = readable(GetLootSourceInfo(slot))
					if type(guid) ~= "string" and type(guid) ~= "number" then
						guid = nil
					end
				end
				local id = itemId(link)
				local key = (guid ~= nil and tostring(guid) or ("slot:" .. slot)) .. ":" .. tostring(id or link)
				occurrences[key] = (occurrences[key] or 0) + 1
				local fingerprint
				if guid ~= nil then
					fingerprint = tostring(guid) .. ":" .. tostring(id or link) .. ":" .. occurrences[key]
				else
					fingerprint = "session:"
						.. lootSeq
						.. ":slot:"
						.. slot
						.. ":"
						.. tostring(id or link)
						.. ":"
						.. occurrences[key]
				end
				if not intake.seen[fingerprint] then
					intake.seen[fingerprint] = true
					local pendingBefore = id and intake.pending[id] and #intake.pending[id] or 0
					local item = intake.stage(link, nil, nil, { origin = "loot", sourceGuid = guid })
					if item then
						if routeStaged(item) == "queued" then
							queued = true
						end
					else
						-- stage appended exactly one waiting occurrence for this drop slot;
						-- tag that occurrence (not a sibling duplicate) with its routing.
						local pending = id and intake.pending[id]
						if pending and #pending > pendingBefore then
							local waiting = pending[#pending]
							waiting.auto = true
							waiting.fingerprint = fingerprint
						end
					end
				end
			end
		end
	end
	if queued then
		openPreview()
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

-- Build a staged item, or note it unreadable and wait for the data. `meta` carries the optional
-- drop origin ({ origin = "loot", sourceGuid = <opaque guid> }) from the loot window; it is
-- preserved on cache-miss retries and propagated through queue/draw into the handoff.
function intake.stage(link, filter, note, meta)
	local origin = type(meta) == "table" and type(meta.origin) == "string" and meta.origin or nil
	local sourceGuid = nil
	if type(meta) == "table" and (type(meta.sourceGuid) == "string" or type(meta.sourceGuid) == "number") then
		sourceGuid = meta.sourceGuid
	end
	local facts = intake.itemFacts(link)
	if not facts then
		local id = itemId(link)
		if id then
			-- One waiting occurrence per staged drop: duplicate copies of the same
			-- itemId in one corpse must each drain on GET_ITEM_INFO_RECEIVED.
			local waiting = intake.pending[id]
			if not waiting then
				waiting = {}
				intake.pending[id] = waiting
			end
			waiting[#waiting + 1] =
				{ link = link, filter = filter, note = note, origin = origin, sourceGuid = sourceGuid }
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
		itemLevel = facts.itemLevel,
		requiredLevel = facts.requiredLevel,
		filter = filter,
		note = note or "",
		origin = origin,
		sourceGuid = sourceGuid,
	}
end

-- GET_ITEM_INFO_RECEIVED: retry every waiting occurrence for the id, in drop order, then
-- tell the UI each ready item. Automatic (loot-open) retries route through the same
-- queue/buffer path as a cached drop; manual stages keep the historical onReady-only
-- behaviour. The list is detached before draining: a still-uncached retry re-appends to a
-- fresh list (stage owns all appends), so draining never chases its own tails.
function intake.onItemInfo(id, success)
	local waiting = intake.pending[id]
	if not waiting or success == false then
		return
	end
	intake.pending[id] = nil
	for _, occurrence in ipairs(waiting) do
		local pendingBefore = intake.pending[id] and #intake.pending[id] or 0
		local item = intake.stage(occurrence.link, occurrence.filter, occurrence.note, {
			origin = occurrence.origin,
			sourceGuid = occurrence.sourceGuid,
		})
		if item then
			if occurrence.auto and routeStaged(item) == "queued" then
				openPreview()
			end
			if intake.onReady then
				intake.onReady(item)
			end
		else
			local retry = intake.pending[id]
			if retry and occurrence.auto and #retry > pendingBefore then
				local kept = retry[#retry]
				kept.auto = true
				kept.fingerprint = occurrence.fingerprint
			end
		end
	end
end

ns.on("LOOT_OPENED", intake.onLootOpened)
ns.on("LOOT_CLOSED", intake.onLootClosed)
ns.on("GET_ITEM_INFO_RECEIVED", intake.onItemInfo)
ns.on("DRAW_FINISHED", function()
	if ns.queue and ns.queue.count() == 0 then
		intake.flushBuffer()
	end
end)
