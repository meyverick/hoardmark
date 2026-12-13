-- trade.lua -- Forever trade tracking for handoff verification. Snapshots tradable slots
-- 1..6 only (never the enchant slot 7), verifies pending handoffs FIFO only on client
-- trade completion (UI_INFO_MESSAGE ERR_TRADE_COMPLETE), and offers the combat-locked
-- one-click bag-to-trade slotting helper. Partner reads fail closed: a sealed or
-- unreadable partner name clears nothing and never errors. Events: HANDOFF_TRADE_CHANGED
-- (activeTradeOrNil) on show, snapshot refresh, close grace and completion.

local ns = _G.Hoardmark

local trade = {
	GRACE = 1.5,
	active = nil,
}
ns.trade = trade

local lastSnapshot = nil
local lastExpiresAt = nil
-- (bag, slot) pairs this addon placed into the active trade. A traded copy stays in its
-- bag slot (locked by the client) until completion, so re-picking it would place one
-- physical item twice. Cleared on trade close, completion, and every new TRADE_SHOW.
local placed = {}

local function placedKey(bag, slot)
	return bag .. ":" .. slot
end

local function clearPlaced()
	placed = {}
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

local function locked()
	local uiStyle = ns.UIStyle
	if uiStyle and uiStyle.InCombat and uiStyle.InCombat() then
		return true
	end
	return uiStyle ~= nil and uiStyle.Locked ~= nil and uiStyle.Locked() == true
end

local function itemIdOf(link)
	return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local function fire(active)
	if ns.dispatch then
		ns.dispatch("HANDOFF_TRADE_CHANGED", active)
	end
end

-- The trade partner as a canonical Name-Realm, or nil when sealed/unreadable (fail closed).
function trade.partnerName()
	local name = ns.fullName and ns.fullName("NPC") or nil
	name = readable(name)
	if type(name) == "string" and name ~= "" then
		return (ns.canonical and ns.canonical(name)) or name
	end
	local label = _G.TradeFrameRecipientNameText
	if label and label.GetText then
		local ok, text = pcall(function()
			return label:GetText()
		end)
		if ok then
			text = readable(text)
			if type(text) == "string" and text ~= "" then
				return (ns.canonical and ns.canonical(text)) or text
			end
		end
	end
	return nil
end

-- Partner of the live trade, or nil outside one.
function trade.partner()
	return trade.active and trade.active.partner or nil
end

local function snapshotItems()
	local items = {}
	if not _G.GetTradePlayerItemInfo then
		return items
	end
	for slot = 1, 6 do
		local name, _, numItems, _, _, _, _, itemID = GetTradePlayerItemInfo(slot)
		if readable(name) ~= nil then
			local link = _G.GetTradePlayerItemLink and readable(GetTradePlayerItemLink(slot)) or nil
			if type(link) ~= "string" then
				link = nil
			end
			local id = readableNumber(itemID) or itemIdOf(link)
			if id then
				items[#items + 1] = {
					slot = slot,
					itemId = math.floor(id),
					link = link,
					count = readableNumber(numItems) or 1,
				}
			end
		end
	end
	return items
end

-- The currently offered tradable items ({ slot, itemId, link, count }), {} outside a trade.
function trade.snapshot()
	return trade.active and trade.active.items or {}
end

function trade.onTradeShow()
	local partner = trade.partnerName()
	lastSnapshot, lastExpiresAt = nil, nil
	clearPlaced()
	trade.active = partner and { partner = partner, items = snapshotItems() } or nil
	fire(trade.active)
	return trade.active
end

local function refresh()
	if not trade.active then
		return nil
	end
	trade.active.items = snapshotItems()
	fire(trade.active)
	return trade.active
end

function trade.onTradePlayerItemChanged()
	return refresh()
end

function trade.onTradeAcceptUpdate()
	return refresh()
end

-- Closing keeps the last snapshot for a short grace window: TRADE_CLOSED can land just
-- before UI_INFO_MESSAGE(ERR_TRADE_COMPLETE), which must still verify. A cancelled trade
-- never emits completion, so its snapshot expires unused.
function trade.onTradeClosed()
	if trade.active then
		lastSnapshot = { partner = trade.active.partner, items = trade.active.items }
		lastExpiresAt = (ns.now and ns.now() or 0) + trade.GRACE
	end
	trade.active = nil
	clearPlaced()
	fire(nil)
	return nil
end

local function isComplete(errorType, message)
	if _G.GetGameMessageInfo then
		local ok, name = pcall(GetGameMessageInfo, errorType)
		if ok and readable(name) == "ERR_TRADE_COMPLETE" then
			return true
		end
	end
	local text = readable(message)
	return _G.ERR_TRADE_COMPLETE ~= nil and text ~= nil and text == _G.ERR_TRADE_COMPLETE
end

-- Trade completion: FIFO-clear matching handoffs for the partner and offered items.
-- Returns true when a completion was processed against a live or in-grace trade.
function trade.onUiInfoMessage(errorType, message)
	if not isComplete(errorType, message) then
		return false
	end
	local source = trade.active
	if not source and lastSnapshot and (ns.now and ns.now() or 0) <= (lastExpiresAt or 0) then
		source = lastSnapshot
	end
	if not source then
		lastSnapshot, lastExpiresAt = nil, nil
		return false
	end
	local cleared = {}
	if ns.handoff and ns.handoff.verifyTrade then
		cleared = ns.handoff.verifyTrade(source.partner, source.items)
	end
	for _, entry in ipairs(cleared) do
		ns.print("Handoff delivered: " .. tostring(entry.link or entry.name or entry.itemId) .. " -> " .. entry.winner)
	end
	if #cleared > 0 and ns.sound and ns.sound.play then
		ns.sound.play("complete")
	end
	trade.active = nil
	clearPlaced()
	lastSnapshot, lastExpiresAt = nil, nil
	fire(nil)
	return true
end

local function refuse(reason)
	ns.print("Handoff slot refused: " .. reason)
	return nil, reason
end

local function freeTradeSlot()
	for slot = 1, 6 do
		local occupied = false
		if _G.GetTradePlayerItemInfo then
			occupied = GetTradePlayerItemInfo(slot) ~= nil
		else
			for _, item in ipairs(trade.snapshot()) do
				if item.slot == slot then
					occupied = true
				end
			end
		end
		if not occupied then
			return slot
		end
	end
	return nil
end

-- True when the client reports this bag slot locked (e.g. already in the trade window).
-- Secret or unreadable reads fail open here: the tracked placed set still excludes slots
-- this addon placed, and a sealed isLocked is never boolean-tested directly.
local function bagSlotLocked(container, bag, slot)
	if type(container.GetContainerItemInfo) ~= "function" then
		return false
	end
	local ok, info = pcall(container.GetContainerItemInfo, bag, slot)
	if not ok or type(info) ~= "table" then
		return false
	end
	return readable(info.isLocked) == true
end

local function findBagItem(itemId)
	local container = _G.C_Container
	if not container or not container.GetContainerNumSlots then
		return nil
	end
	for bag = 0, 4 do
		local slots = readableNumber(container.GetContainerNumSlots(bag)) or 0
		for slot = 1, slots do
			local id = nil
			if container.GetContainerItemID then
				id = readableNumber(container.GetContainerItemID(bag, slot))
			end
			if not id and container.GetContainerItemLink then
				id = itemIdOf(readable(container.GetContainerItemLink(bag, slot)))
			end
			if
				id
				and math.floor(id) == itemId
				and not placed[placedKey(bag, slot)]
				and not bagSlotLocked(container, bag, slot)
			then
				return bag, slot
			end
		end
	end
	return nil
end

-- One-click delivery assist: place the winner's item from bags into the next free
-- tradable trade slot. Combat-locked; refuses cleanly (notice + nil, reason) when not
-- trading with the winner, combat-locked, the item is absent, or trade is full.
function trade.slotItem(target)
	local entry = ns.handoff and ns.handoff.find and ns.handoff.find(target) or nil
	if not entry and type(target) == "table" and target.itemId and target.winner then
		entry = target
	end
	if not entry or not entry.itemId then
		return refuse("no such pending handoff")
	end
	if locked() then
		return refuse("Locked in combat")
	end
	local active = trade.active
	if not active or not active.partner or not ns.sameCharacter(entry.winner, active.partner) then
		return refuse("not trading with the winner")
	end
	local container = _G.C_Container
	if not container or not container.PickupContainerItem or not _G.ClickTradeButton then
		return refuse("trade controls unavailable")
	end
	local freeSlot = freeTradeSlot()
	if not freeSlot then
		return refuse("no free trade slot")
	end
	local bag, bagSlot = findBagItem(math.floor(tonumber(entry.itemId)))
	if not bag then
		return refuse("item not in bags")
	end
	container.PickupContainerItem(bag, bagSlot)
	placed[placedKey(bag, bagSlot)] = true
	ClickTradeButton(freeSlot)
	if ns.sound and ns.sound.play then
		ns.sound.play("latch")
	end
	return true
end

ns.on("TRADE_SHOW", trade.onTradeShow)
ns.on("TRADE_PLAYER_ITEM_CHANGED", trade.onTradePlayerItemChanged)
ns.on("TRADE_ACCEPT_UPDATE", trade.onTradeAcceptUpdate)
ns.on("TRADE_CLOSED", trade.onTradeClosed)
ns.on("UI_INFO_MESSAGE", trade.onUiInfoMessage)
