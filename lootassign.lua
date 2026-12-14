-- lootassign.lua -- hybrid 1-click Master Loot corpse assignment: tracks live open corpse
-- slots, resolves eligible Master Loot candidates, dispatches GiveMasterLoot on explicit
-- Assign, and confirms delivery only when LOOT_SLOT_CLEARED lands (never optimistically).
-- Both Hoardmark Assign and Blizzard's MasterLooterFrame funnel through one taint-free
-- hooksecurefunc("GiveMasterLoot", ...) snapshot, so manual assignments clear pending
-- handoffs FIFO exactly like our own. Master Looter self-assigning another winner's drop
-- records a selfBagged fact and keeps that winner's handoff pending for bag trade.
-- A plain Blizzard loot-window self-loot has no snapshot; its clear speaks only for the
-- Master Looter (clears a matching corpse self-win, else records the drop self-bagged).
-- Events: HANDOFF_LOOT_CHANGED(reason) with reason "open", "list", "cleared" or "closed",
-- dispatched on the shared ns.dispatch bus like HANDOFF_CHANGED / HANDOFF_TRADE_CHANGED.

local ns = _G.Hoardmark

local lootassign = {
	ASSIGN_TTL = 5,
}
ns.lootassign = lootassign

local liveSlots = {}
local pendingAssign = {}
local selfBagged = {}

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

local function locked()
	local uiStyle = ns.UIStyle
	if uiStyle and uiStyle.InCombat and uiStyle.InCombat() then
		return true
	end
	return uiStyle ~= nil and uiStyle.Locked ~= nil and uiStyle.Locked() == true
end

local function canonicalName(raw)
	local name = readable(raw)
	if type(name) ~= "string" or name == "" then
		return nil
	end
	return (ns.canonical and ns.canonical(name)) or name
end

local function itemIdOf(link)
	return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local function sourceGuidOf(slot)
	if type(_G.GetLootSourceInfo) ~= "function" then
		return nil
	end
	local guid = readable(GetLootSourceInfo(slot))
	if type(guid) == "string" or type(guid) == "number" then
		return guid
	end
	return nil
end

local function candidatesOf(slot)
	local candidates = {}
	if type(_G.GetMasterLootCandidate) ~= "function" then
		return candidates
	end
	local limit = readableNumber(_G.MAX_RAID_MEMBERS) or 40
	for index = 1, limit do
		local name = canonicalName(GetMasterLootCandidate(slot, index))
		if name then
			candidates[index] = name
		end
	end
	return candidates
end

local function fireLoot(reason)
	if ns.dispatch then
		ns.dispatch("HANDOFF_LOOT_CHANGED", reason)
	end
end

-- Rebuild the live corpse cache from the client: one entry per item slot still open, with
-- its opaque loot source and canonical Master Loot candidates. Sealed reads skip slots and
-- candidates instead of erroring, so a restricted slot simply never matches a handoff.
local function refreshSlots()
	local fresh = {}
	local count = 0
	if type(_G.GetNumLootItems) == "function" then
		count = readableNumber(GetNumLootItems()) or 0
	end
	for slot = 1, count do
		local link = nil
		if type(_G.GetLootSlotLink) == "function" then
			link = readable(GetLootSlotLink(slot))
		end
		if type(link) == "string" and link ~= "" then
			fresh[slot] = {
				slot = slot,
				itemId = itemIdOf(link),
				link = link,
				sourceGuid = sourceGuidOf(slot),
				candidates = candidatesOf(slot),
			}
		end
	end
	liveSlots = fresh
	return liveSlots
end

-- Snapshot one GiveMasterLoot dispatch for later LOOT_SLOT_CLEARED verification, reading the
-- live slot first and falling back to the cached slot. Returns the snapshot or nil (fail
-- closed: an unreadable recipient or item records nothing and can clear nothing).
local function recordPending(slot, candidateId)
	slot = tonumber(slot)
	candidateId = tonumber(candidateId)
	if not slot or not candidateId then
		return nil
	end
	local live = liveSlots[slot]
	local link = nil
	if type(_G.GetLootSlotLink) == "function" then
		link = readable(GetLootSlotLink(slot))
	end
	if type(link) ~= "string" or link == "" then
		link = live and live.link or nil
	end
	local guid = sourceGuidOf(slot)
	if guid == nil and live then
		guid = live.sourceGuid
	end
	local recipient = nil
	if type(_G.GetMasterLootCandidate) == "function" then
		recipient = canonicalName(GetMasterLootCandidate(slot, candidateId))
	end
	if not recipient and live and live.candidates then
		recipient = live.candidates[candidateId]
	end
	local id = itemIdOf(link)
	if not id and live then
		id = live.itemId
	end
	if not recipient or not id then
		return nil
	end
	local snapshot = {
		slot = slot,
		itemId = math.floor(id),
		link = link,
		recipient = recipient,
		sourceGuid = guid,
		at = (ns.now and ns.now()) or 0,
	}
	pendingAssign[slot] = snapshot
	return snapshot
end

local function slotList()
	local slots = {}
	for slot in pairs(liveSlots) do
		slots[#slots + 1] = slot
	end
	table.sort(slots)
	return slots
end

local function candidateIndexFor(slotInfo, winner)
	for index, name in pairs(slotInfo.candidates or {}) do
		if ns.sameCharacter and ns.sameCharacter(name, winner) then
			return index
		end
	end
	return nil
end

-- The live slot Assign would dispatch for this entry: the originating loot source first,
-- then any open slot holding the same item with the winner eligible. Returns slot info
-- ({ slot, candidateId, itemId, link, sourceGuid, recipient }) or nil plus a tooltip reason.
function lootassign.findTarget(entry)
	local target = ns.handoff and ns.handoff.find and ns.handoff.find(entry) or nil
	if not target and type(entry) == "table" and entry.itemId and entry.winner then
		target = entry
	end
	if not target or not target.itemId or type(target.winner) ~= "string" or target.winner == "" then
		return nil, "no such pending handoff"
	end
	local itemId = math.floor(tonumber(target.itemId))
	local sawItem = false
	local function probe(slotInfo, requireSource)
		if slotInfo.itemId ~= itemId then
			return nil
		end
		sawItem = true
		if requireSource then
			if slotInfo.sourceGuid == nil or target.sourceGuid == nil then
				return nil
			end
			if tostring(slotInfo.sourceGuid) ~= tostring(target.sourceGuid) then
				return nil
			end
		end
		local index = candidateIndexFor(slotInfo, target.winner)
		if not index then
			return nil
		end
		return {
			slot = slotInfo.slot,
			candidateId = index,
			itemId = slotInfo.itemId,
			link = slotInfo.link,
			sourceGuid = slotInfo.sourceGuid,
			recipient = slotInfo.candidates[index],
		}
	end
	for _, slot in ipairs(slotList()) do
		local hit = probe(liveSlots[slot], true)
		if hit then
			return hit
		end
	end
	for _, slot in ipairs(slotList()) do
		local hit = probe(liveSlots[slot], false)
		if hit then
			return hit
		end
	end
	if sawItem then
		local who = target.winner
		if ns.bareName then
			who = ns.bareName(who)
		end
		return nil, who .. " is not eligible on this corpse"
	end
	return nil, "Item not in open loot window"
end

-- True when any pending handoff currently matches a live corpse slot for Assign.
function lootassign.hasMatchingOpenSlot()
	if not (ns.handoff and ns.handoff.pending) then
		return false
	end
	for _, entry in ipairs(ns.handoff.pending()) do
		if lootassign.findTarget(entry) then
			return true
		end
	end
	return false
end

local function sameGuid(a, b)
	if a == nil or b == nil then
		return false
	end
	return tostring(a) == tostring(b)
end

local function holdsItem(itemId)
	for _, slotInfo in pairs(liveSlots) do
		if slotInfo.itemId == itemId then
			return true
		end
	end
	return false
end

-- One-shot: true (and consumes the record) when this corpse drop was already assigned to
-- the Master Looter before its draw sealed. An exact (itemId, sourceGuid) record matches
-- first; a bare itemId record is only consumed when no open corpse still holds that item,
-- so a duplicate copy on another corpse never eats the wrong record.
function lootassign.consumeSelfBagged(itemId, sourceGuid)
	itemId = tonumber(itemId)
	if not itemId then
		return false
	end
	itemId = math.floor(itemId)
	for index, record in ipairs(selfBagged) do
		if record.itemId == itemId and sameGuid(record.sourceGuid, sourceGuid) then
			table.remove(selfBagged, index)
			return true
		end
	end
	if sourceGuid == nil then
		for index, record in ipairs(selfBagged) do
			if record.itemId == itemId and record.sourceGuid == nil then
				table.remove(selfBagged, index)
				return true
			end
		end
	end
	if holdsItem(itemId) then
		return false
	end
	for index, record in ipairs(selfBagged) do
		if record.itemId == itemId then
			table.remove(selfBagged, index)
			return true
		end
	end
	return false
end

local function refuse(reason)
	ns.print("Handoff assign refused: " .. reason)
	return nil, reason
end

-- 1-click corpse assignment: combat-locked, no confirmation dialog, and never clears the
-- entry itself -- only the LOOT_SLOT_CLEARED confirmation does (see onLootSlotCleared).
function lootassign.assign(entry)
	if not (ns.canHost and ns.canHost()) then
		return refuse("only the Master Looter can do that")
	end
	local target = ns.handoff and ns.handoff.find and ns.handoff.find(entry) or nil
	if not target and type(entry) == "table" and entry.itemId and entry.winner then
		target = entry
	end
	if not target then
		return refuse("no such pending handoff")
	end
	if locked() then
		return refuse("Locked in combat")
	end
	local hit, why = lootassign.findTarget(target)
	if not hit then
		return refuse(why or "no matching open loot slot")
	end
	if type(_G.GiveMasterLoot) ~= "function" then
		return refuse("Master Loot assignment unavailable")
	end
	recordPending(hit.slot, hit.candidateId)
	if ns.sound and ns.sound.play then
		ns.sound.play("latch")
	end
	GiveMasterLoot(hit.slot, hit.candidateId)
	return true
end

local function announceDelivered(cleared, link, itemId)
	ns.print("Handoff delivered: " .. tostring(cleared.link or link or itemId) .. " -> " .. tostring(cleared.winner))
	if ns.sound and ns.sound.play then
		ns.sound.play("complete")
	end
end

local function onLootSlotCleared(slot)
	slot = tonumber(slot)
	if not slot then
		return
	end
	local snapshot = pendingAssign[slot]
	local hadSnapshot = snapshot ~= nil
	local captured = liveSlots[slot]
	pendingAssign[slot] = nil
	liveSlots[slot] = nil
	if snapshot then
		local now = (ns.now and ns.now()) or 0
		if now - (tonumber(snapshot.at) or 0) > lootassign.ASSIGN_TTL then
			snapshot = nil
		end
	end
	if snapshot and ns.handoff and ns.handoff.verifyAssign then
		local cleared = ns.handoff.verifyAssign(snapshot.recipient, snapshot.itemId, snapshot.sourceGuid)
		if cleared then
			announceDelivered(cleared, snapshot.link, snapshot.itemId)
		elseif ns.sameCharacter and ns.playerName and ns.sameCharacter(snapshot.recipient, ns.playerName()) then
			selfBagged[#selfBagged + 1] = { itemId = snapshot.itemId, sourceGuid = snapshot.sourceGuid }
		elseif ns.handoff.pending then
			local expected = nil
			for _, candidate in ipairs(ns.handoff.pending()) do
				if candidate.itemId == snapshot.itemId then
					expected = candidate
					break
				end
			end
			if expected then
				ns.print(
					"Handoff assign mismatch: "
						.. tostring(snapshot.link or snapshot.itemId)
						.. " assigned to "
						.. tostring(snapshot.recipient)
						.. ", expected winner "
						.. tostring(expected.winner)
						.. " (still pending)"
				)
			end
		end
	elseif not hadSnapshot and captured and captured.itemId and ns.handoff and ns.handoff.pending then
		-- Plain Blizzard loot-window self-loot: no GiveMasterLoot was ever recorded for this
		-- slot (an expired snapshot still means one was issued, so it never infers self-loot),
		-- so this
		-- clear only ever speaks for the Master Looter personally -- a pending corpse
		-- self-win for this item (exact source preferred, inside verifyAssign) clears, and
		-- with no such entry the drop is recorded self-bagged for a later seal. Other
		-- winners' entries are never touched on a snapshot-less clear.
		local me = ns.playerName and ns.playerName() or nil
		if type(me) == "string" and me ~= "" then
			local selfPending = false
			for _, candidate in ipairs(ns.handoff.pending()) do
				if
					candidate.itemId == captured.itemId
					and ns.sameCharacter
					and ns.sameCharacter(candidate.winner, me)
				then
					selfPending = true
					break
				end
			end
			if selfPending then
				local cleared = ns.handoff.verifyAssign
					and ns.handoff.verifyAssign(me, captured.itemId, captured.sourceGuid)
				if cleared then
					announceDelivered(cleared, captured.link, captured.itemId)
				end
			else
				selfBagged[#selfBagged + 1] = { itemId = captured.itemId, sourceGuid = captured.sourceGuid }
			end
		end
	end
	fireLoot("cleared")
end

local function onLootOpened()
	refreshSlots()
	fireLoot("open")
end

local function onLootClosed()
	liveSlots = {}
	pendingAssign = {}
	fireLoot("closed")
end

ns.on("LOOT_OPENED", onLootOpened)
ns.on("LOOT_CLOSED", onLootClosed)
ns.on("LOOT_SLOT_CLEARED", onLootSlotCleared)
ns.on("UPDATE_MASTER_LOOT_LIST", function()
	refreshSlots()
	fireLoot("list")
end)

if _G.hooksecurefunc and type(_G.GiveMasterLoot) == "function" then
	hooksecurefunc("GiveMasterLoot", function(slot, candidateId)
		recordPending(slot, candidateId)
	end)
end
