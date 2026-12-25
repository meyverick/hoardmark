-- handoff.lua -- persisted Master Looter delivery queue: every non-self award appends one
-- pending entry to session.state.pendingHandoffs (SavedVariables-bound, survives reload).
-- The Need point (for a Need award) still charges at seal in drawhost.lock; this module only tracks physical delivery.
-- Trade completion (trade.lua) clears entries FIFO via verifyTrade and corpse assignment
-- (lootassign.lua) clears one entry FIFO via verifyAssign on LOOT_SLOT_CLEARED; Done/Void
-- are the combat-locked manual escape hatches. Corpse-origin Master Looter self-wins carry
-- origin/sourceGuid and enqueue unless lootassign already recorded the drop bagged to self.
-- Events: HANDOFF_CHANGED(entryOrCleared, action) with action "add", "done", "void",
-- "trade" (the cleared array) or "assign".

local ns = _G.Hoardmark

local handoff = {}
ns.handoff = handoff

local counter = 0
local orphan = {}

local function list()
	if ns.session and ns.session.state then
		local state = ns.session.state
		if type(state.pendingHandoffs) ~= "table" then
			state.pendingHandoffs = {}
		end
		return state.pendingHandoffs
	end
	return orphan
end

local function locked()
	local uiStyle = ns.UIStyle
	if uiStyle and uiStyle.InCombat and uiStyle.InCombat() then
		return true
	end
	return uiStyle ~= nil and uiStyle.Locked ~= nil and uiStyle.Locked() == true
end

local function hostOnly()
	return ns.canHost ~= nil and ns.canHost() == true
end

local function fire(entry, action)
	if ns.dispatch then
		ns.dispatch("HANDOFF_CHANGED", entry, action)
	end
end

-- The live pending array on the saved profile (lazily created). Entries are plain
-- { uid, drawId, link, itemId, name, quality, winner, tier, charged, at, origin?, sourceGuid? }.
function handoff.pending()
	return list()
end

function handoff.count()
	return #list()
end

-- Find a pending entry by uid string or by entry table; entry, index or nil.
function handoff.find(target)
	local entries = list()
	local uid = type(target) == "table" and target.uid or target
	if type(uid) == "string" then
		for index, entry in ipairs(entries) do
			if entry.uid == uid then
				return entry, index
			end
		end
	end
	if type(target) == "table" then
		for index, entry in ipairs(entries) do
			if entry == target then
				return entry, index
			end
		end
	end
	return nil
end

-- Record one award for physical delivery. Self-awards need no handoff, except a corpse-origin
-- Master Looter self-win still on the corpse: that one enqueues so Assign (or the Blizzard loot
-- window) can clear it on LOOT_SLOT_CLEARED. Manual/bag-origin self-wins and corpse drops
-- already bagged to the Master Looter before seal still skip.
function handoff.add(fields)
	if type(fields) ~= "table" then
		return nil, "handoff fields are required"
	end
	local winner = fields.winner
	if type(winner) ~= "string" or winner == "" then
		return nil, "handoff winner is required"
	end
	local itemId = tonumber(fields.itemId)
	if not itemId or itemId <= 0 then
		return nil, "handoff item id is required"
	end
	if ns.sameCharacter and ns.playerName and ns.sameCharacter(winner, ns.playerName()) then
		local alreadyBagged = false
		if fields.origin == "loot" and ns.lootassign and ns.lootassign.consumeSelfBagged then
			alreadyBagged = ns.lootassign.consumeSelfBagged(math.floor(itemId), fields.sourceGuid) == true
		end
		if fields.origin ~= "loot" or alreadyBagged then
			return nil, "self award needs no handoff"
		end
	end
	counter = counter + 1
	local entry = {
		uid = tostring(fields.drawId or (ns.newNonce and ns.newNonce() or "draw")) .. "." .. counter,
		drawId = fields.drawId,
		link = fields.link,
		itemId = math.floor(itemId),
		name = type(fields.name) == "string" and fields.name or tostring(math.floor(itemId)),
		quality = tonumber(fields.quality) or 1,
		winner = winner,
		tier = fields.tier or "",
		charged = math.max(0, math.floor(tonumber(fields.charged) or 0)),
		at = tonumber(fields.at) or (ns.now and ns.now()) or 0,
		origin = type(fields.origin) == "string" and fields.origin or nil,
		sourceGuid = (type(fields.sourceGuid) == "string" or type(fields.sourceGuid) == "number") and fields.sourceGuid
			or nil,
	}
	local entries = list()
	entries[#entries + 1] = entry
	fire(entry, "add")
	return entry
end

-- FIFO-clear pending entries matching (partner, itemId), honoring offered stack counts.
-- Returns the cleared entries in order ({} when nothing matched); idempotent on repeat,
-- since cleared entries are gone and a repeat only finds the next FIFO match, if any.
function handoff.verifyTrade(partner, offered)
	local cleared = {}
	if type(partner) ~= "string" or partner == "" or type(offered) ~= "table" then
		return cleared
	end
	local entries = list()
	for _, item in ipairs(offered) do
		local itemId = type(item) == "table" and tonumber(item.itemId) or nil
		if itemId then
			local remaining = math.max(1, math.floor(tonumber(item.count) or 1))
			while remaining > 0 do
				local found = nil
				for index, entry in ipairs(entries) do
					if entry.itemId == itemId and ns.sameCharacter(entry.winner, partner) then
						found = index
						break
					end
				end
				if not found then
					break
				end
				cleared[#cleared + 1] = table.remove(entries, found)
				remaining = remaining - 1
			end
		end
	end
	if #cleared > 0 then
		fire(cleared, "trade")
	end
	return cleared
end

-- Corpse assignment confirmation: clear the first pending entry matching
-- (recipient, itemId), preferring an exact (recipient, itemId, sourceGuid) match so
-- duplicate drops from distinct corpses clear in origin order. Returns the cleared
-- entry or nil; a repeat call only finds the next FIFO match, if any.
function handoff.verifyAssign(recipient, itemId, sourceGuid)
	if type(recipient) ~= "string" or recipient == "" then
		return nil
	end
	itemId = tonumber(itemId)
	if not itemId or itemId <= 0 then
		return nil
	end
	itemId = math.floor(itemId)
	local entries = list()
	local function matches(entry, exactSource)
		if entry.itemId ~= itemId or not (ns.sameCharacter and ns.sameCharacter(entry.winner, recipient)) then
			return false
		end
		if exactSource then
			return entry.sourceGuid ~= nil and sourceGuid ~= nil and tostring(entry.sourceGuid) == tostring(sourceGuid)
		end
		return true
	end
	for index, entry in ipairs(entries) do
		if matches(entry, true) then
			table.remove(entries, index)
			fire(entry, "assign")
			return entry
		end
	end
	for index, entry in ipairs(entries) do
		if matches(entry, false) then
			table.remove(entries, index)
			fire(entry, "assign")
			return entry
		end
	end
	return nil
end

-- Manual delivery confirmation: clear local tracking only, standings untouched.
function handoff.done(target)
	if not hostOnly() then
		return nil, "only the Master Looter can do that"
	end
	if locked() then
		return nil, "Locked in combat"
	end
	local entry, index = handoff.find(target)
	if not entry then
		return nil, "no such pending handoff"
	end
	table.remove(list(), index)
	fire(entry, "done")
	return entry
end

-- Void a pending handoff: refund its charged Need point via a reason-gated adjustment, then clear.
-- Refused in combat and while a draw is open; a refused refund keeps the entry pending.
function handoff.void(target)
	if not hostOnly() then
		return nil, "only the Master Looter can do that"
	end
	if locked() then
		return nil, "Locked in combat"
	end
	if ns.mut and ns.mut.drawOpen and ns.mut.drawOpen() then
		return nil, "a draw is open"
	end
	local entry, index = handoff.find(target)
	if not entry then
		return nil, "no such pending handoff"
	end
	local charged = tonumber(entry.charged) or 0
	if charged > 0 then
		local reason = ns.UIStyle.Utf8Prefix("Void handoff: " .. tostring(entry.name or entry.itemId), 80)
		local result, why = ns.actions.adjust(entry.winner, -charged, reason)
		if not result then
			return nil, why
		end
		entry, index = handoff.find(entry)
		if not entry then
			return nil, "no such pending handoff"
		end
	end
	-- The sealed roll reads voided in history everywhere (design D6): mark locally
	-- and broadcast HISTVOID so online members mark theirs too.
	if ns.history and ns.history.voidByDraw then
		ns.history.voidByDraw(entry.drawId)
	end
	table.remove(list(), index)
	fire(entry, "void")
	return entry
end
