-- eligibility_facts.lua -- what this client knows about its own character, read locally when a vote
-- card opens: class, active spec, primary professions with skill, known recipe spells, and owned
-- collectibles. Every game call is guarded. A value the client cannot answer is nil, never a
-- guess, so the filter test that needs it does not pass. Nothing here leaves the client.

local ns = _G.Hoardmark

local facts = {}
ns.eligibilityFacts = facts

local function safe(call, ...)
	if type(call) ~= "function" then
		return false
	end
	return pcall(call, ...)
end

-- The active spec name, or nil when the client cannot say (no spec system, no spec chosen).
local function readSpec(classId)
	local info = _G.C_SpecializationInfo
	if type(info) ~= "table" then
		return nil
	end
	if type(info.IsSpecSelectionEnabled) == "function" then
		local ok, enabled = safe(info.IsSpecSelectionEnabled, classId)
		if not ok or enabled ~= true then
			return nil
		end
	end
	local ok, index = safe(info.GetSpecialization)
	if not ok or type(index) ~= "number" or index < 1 then
		return nil
	end
	local named, _, name = safe(info.GetSpecializationInfo, index)
	local readable = named and ns.readable(name)
	return type(readable) == "string" and readable or nil
end

-- Primary professions the character holds, name to current skill. Slots 1 and 2 only: secondary
-- skills and skill-line headers never match.
local function readProfessions()
	local held = {}
	if type(_G.GetProfessions) ~= "function" or type(_G.GetProfessionInfo) ~= "function" then
		return held
	end
	local list = { GetProfessions() }
	for slot = 1, 2 do
		local index = list[slot]
		if index then
			local name, _, rank = GetProfessionInfo(index)
			if type(name) == "string" and ns.PROFESSION_SET[name] then
				held[name] = tonumber(rank) or 0
			end
		end
	end
	return held
end

-- Whether the character knows a recipe spell: true, false, or nil when `IsPlayerSpell` is absent.
local function knowsSpell(id)
	local ok, known = safe(_G.IsPlayerSpell, id)
	if ok and type(known) == "boolean" then
		return known
	end
	return nil
end

-- Whether the character owns the collectible item of `kind`: true, false, or nil when unanswerable.
local function owns(kind, itemId)
	if kind == "mount" then
		local space = _G.C_MountJournal
		if type(space) ~= "table" then
			return nil
		end
		local ok, mountId = safe(space.GetMountFromItem, itemId)
		if not ok or mountId == nil then
			return nil
		end
		local read, _, _, _, _, _, _, _, _, _, _, collected = safe(space.GetMountInfoByID, mountId)
		return read and type(collected) == "boolean" and collected or nil
	end
	local call
	if kind == "toy" then
		call = _G.PlayerHasToy
	elseif kind == "heirloom" and type(_G.C_Heirloom) == "table" then
		call = _G.C_Heirloom.PlayerHasHeirloom
	end
	local ok, has = safe(call, itemId)
	if ok and type(has) == "boolean" then
		return has
	end
	return nil
end

-- Whether this character can wear or wield the item now (class, proficiency, race, level): true,
-- false, or nil when `C_PlayerInfo.CanUseItem` is absent or gives no boolean.
local function canUse(itemId)
	local space = _G.C_PlayerInfo
	if type(space) ~= "table" then
		return nil
	end
	-- An uncached item answers a definite false, so the answer counts only when the item's data is held.
	local items = _G.C_Item
	local cached, name = safe(type(items) == "table" and items.GetItemInfo or nil, itemId)
	if not cached or type(name) ~= "string" then
		return nil
	end
	local ok, usable = safe(space.CanUseItem, itemId)
	if ok and type(usable) == "boolean" then
		return usable
	end
	return nil
end

-- The level an item requires, nil when the client has not cached the item or cannot say.
local function requiredLevel(itemId)
	local space = _G.C_Item
	if type(space) ~= "table" then
		return nil
	end
	local ok, _, _, _, _, minLevel = safe(space.GetItemInfo, itemId)
	return ok and type(minLevel) == "number" and minLevel or nil
end

local function readLevel()
	local ok, level = safe(_G.UnitLevel, "player")
	return ok and type(ns.readable(level)) == "number" and ns.readable(level) or nil
end

-- A fresh snapshot of this client's facts.
function facts.read()
	local token, classId
	if type(_G.UnitClass) == "function" then
		local _
		_, token, classId = UnitClass("player")
	end
	return {
		classToken = ns.readable(token),
		specName = readSpec(classId),
		professions = readProfessions(),
		knowsSpell = knowsSpell,
		owns = owns,
		canUse = canUse,
		level = readLevel(),
		requiredLevel = requiredLevel,
	}
end
