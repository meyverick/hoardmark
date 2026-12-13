-- stub_items.lua -- ItemLocation, C_Container, C_Item and usability fakes for tests/stub.lua.

return function(S)
	S.items, S.loot, S.cursor = {}, {}, {}
	-- Trade fixtures: S.tradeItems[slot]={id,link,name,quality,count}; calls record into
	-- S.tradeClicks / S.pickups. PickupContainerItem records only (does not move the item).
	S.tradeItems, S.tradeClicks, S.pickups = {}, {}, {}
	GetTradePlayerItemInfo = function(slot)
		local entry = S.tradeItems[slot]
		if not entry then
			return nil
		end
		local id = entry.id or (entry.link and tonumber(entry.link:match("item:(%d+)")))
		return entry.name or "Item",
			entry.texture or "Interface\\Icons\\INV_Misc_QuestionMark",
			entry.count or 1,
			entry.quality or 4,
			nil,
			false,
			false,
			id
	end
	GetTradePlayerItemLink = function(slot)
		local entry = S.tradeItems[slot]
		if not entry then
			return nil
		end
		if entry.link then
			return entry.link
		end
		if entry.id then
			return "|Hitem:" .. tostring(entry.id) .. "|h[" .. (entry.name or ("Item " .. tostring(entry.id))) .. "]|h"
		end
		return nil
	end
	ClickTradeButton = function(slot)
		S.tradeClicks[#S.tradeClicks + 1] = { slot = slot }
		return true
	end
	S.equipment, S.bags, S.bagSlots, S.unusable, S.dualWield = {}, {}, {}, {}, false
	-- The player can use every item unless a test sets S.canUse to false or nil-valued "unknown"
	-- or marks a specific item id in S.unusable.
	S.canUse = true
	CanDualWield = function()
		return S.dualWield == true
	end
	C_PlayerInfo = {
		CanUseItem = function(itemId)
			if itemId ~= nil and S.unusable[itemId] == true then
				return false
			end
			if S.canUse == "unknown" then
				return nil
			end
			return S.canUse
		end,
	}

	local function itemLocationEntry(loc)
		if type(loc) ~= "table" then
			return nil
		end
		if loc.equipmentSlotIndex ~= nil then
			return S.equipment[loc.equipmentSlotIndex]
		end
		if loc.bagID ~= nil and loc.slotIndex ~= nil then
			local bag = S.bags[loc.bagID]
			return bag and bag[loc.slotIndex] or nil
		end
		return nil
	end

	local function itemLocationLink(entry)
		if not entry or entry.link == false then
			return nil
		end
		if type(entry.link) == "string" then
			return entry.link
		end
		if entry.id then
			return "|Hitem:" .. tostring(entry.id) .. "|h[" .. (entry.name or ("Item " .. tostring(entry.id))) .. "]|h"
		end
		return nil
	end

	local function makeLocation(fields)
		fields.IsEquipmentSlot = function(self)
			return self.equipmentSlotIndex ~= nil
		end
		fields.IsBagAndSlot = function(self)
			return self.bagID ~= nil and self.slotIndex ~= nil
		end
		fields.GetEquipmentSlot = function(self)
			return self.equipmentSlotIndex
		end
		fields.GetBagAndSlot = function(self)
			return self.bagID, self.slotIndex
		end
		return fields
	end

	ItemLocation = {
		CreateFromEquipmentSlot = function(_, slot)
			return makeLocation({ equipmentSlotIndex = slot })
		end,
		CreateFromBagAndSlot = function(_, bag, slot)
			return makeLocation({ bagID = bag, slotIndex = slot })
		end,
	}

	C_Container = {
		GetContainerNumSlots = function(bag)
			if S.bagSlots[bag] ~= nil then
				return S.bagSlots[bag]
			end
			if type(bag) == "number" and bag >= 0 and bag <= 4 then
				return 16
			end
			return 0
		end,
		GetContainerItemID = function(bag, slot)
			local entry = S.bags[bag] and S.bags[bag][slot]
			return entry and entry.id or nil
		end,
		GetContainerItemLink = function(bag, slot)
			local entry = S.bags[bag] and S.bags[bag][slot]
			return entry and itemLocationLink(entry) or nil
		end,
		PickupContainerItem = function(bag, slot)
			S.pickups[#S.pickups + 1] = { bag = bag, slot = slot }
			return true
		end,
		GetContainerItemInfo = function(bag, slot)
			local entry = S.bags[bag] and S.bags[bag][slot]
			if not entry then
				return nil
			end
			return {
				itemID = entry.id,
				hyperlink = itemLocationLink(entry),
				stackCount = 1,
				iconFileID = 134400,
				itemName = entry.name or "Item",
				isLocked = entry.isLocked == true,
			}
		end,
	}

	local function itemIdOf(item)
		if type(item) == "number" then
			return item
		end
		if type(item) == "string" then
			return tonumber(item:match("item:(%d+)")) or tonumber(item)
		end
		return nil
	end

	local function lookupItem(item)
		local info = S.items[item]
		if info == nil then
			local id = itemIdOf(item)
			if id ~= nil then
				info = S.items[id]
			end
		end
		return info
	end

	local function defaultEquipLoc(info)
		if info.equipLoc ~= nil then
			return info.equipLoc
		end
		if info.class ~= nil and info.class ~= 2 and info.class ~= 4 then
			return ""
		end
		return "INVTYPE_CHEST"
	end

	C_Item = {
		GetItemInfo = function(link)
			local info = lookupItem(link)
			if info == false then
				return nil
			end
			info = info or {}
			return info.name or "Test Item",
				link,
				info.quality or 4,
				info.ilvl or 81,
				info.req or 60,
				"Armor",
				"Cloth",
				1,
				defaultEquipLoc(info),
				"Interface\\Icons\\INV_Misc_QuestionMark",
				info.price or 0,
				info.class or 4,
				info.subclass or 0
		end,
		GetItemInfoInstant = function(item)
			local info = lookupItem(item)
			if info == false then
				return nil
			end
			local id = itemIdOf(item)
			if not id then
				return nil
			end
			info = info or {}
			return id,
				info.itemType or "Armor",
				info.itemSubType or "Cloth",
				defaultEquipLoc(info),
				info.icon or "Interface\\Icons\\INV_Misc_QuestionMark",
				info.class or 4,
				info.subclass or 0
		end,
		DoesItemExist = function(loc)
			return itemLocationEntry(loc) ~= nil
		end,
		GetItemLink = function(loc)
			return itemLocationLink(itemLocationEntry(loc))
		end,
		GetCurrentItemLevel = function(loc)
			local entry = itemLocationEntry(loc)
			if not entry or entry.unknownIlvl then
				return nil
			end
			return entry.ilvl
		end,
		GetItemInventoryTypeByID = function()
			return 17
		end,
		GetItemQualityColor = function()
			return 0.64, 0.21, 0.93
		end,
	}
end
