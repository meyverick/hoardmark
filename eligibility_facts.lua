-- eligibility_facts.lua -- what this client knows about its own character, read locally when a vote
-- card opens: class, active spec, primary professions with skill, known recipe spells, owned
-- collectibles, usable check and owned gear level. Every game call is guarded; an unreadable
-- value is nil, never a guess.

local ns = _G.Hoardmark

local facts = {}
ns.eligibilityFacts = facts

local function safe(call, ...)
	if type(call) ~= "function" then
		return false
	end
	return pcall(call, ...)
end

local skillsReady = false
function facts.skillsReady()
	return skillsReady
end
ns.on("SKILL_LINES_CHANGED", function()
	skillsReady = true
end)

local function readableNumber(value)
	local read = ns.readable(value)
	return type(read) == "number" and read or nil
end

-- Classic 3-tree spec for one trait config: the display name of the tree with the most
-- points spent, every tied tree joined with "/", `false` for a readable 0/0/0 config
-- (known unspecialized), or nil when the config cannot be read yet. Reusable by the
-- host inspect cache, which reads the inspect config (-1) through this same helper.
function facts.readTraitSpec(configID)
	local traits = _G.C_Traits
	if type(traits) ~= "table" or readableNumber(configID) == nil then
		return nil
	end
	if configID ~= -1 then
		local info = _G.C_SpecializationInfo
		if type(info) == "table" and type(info.IsInitialized) == "function" then
			local ok, initialized = safe(info.IsInitialized)
			if not ok or ns.readable(initialized) == false then
				return nil
			end
		end
	end
	local cfgOk, cfg = safe(traits.GetConfigInfo, configID)
	cfg = cfgOk and ns.readable(cfg) or nil
	if type(cfg) ~= "table" then
		return nil
	end
	local treeIDs = ns.readable(cfg.treeIDs)
	if type(treeIDs) ~= "table" or readableNumber(treeIDs[1]) == nil then
		return nil
	end
	local displaysOk, displays = safe(traits.GetGroupDisplayInfoByTreeID, treeIDs[1])
	displays = displaysOk and ns.readable(displays) or nil
	if type(displays) ~= "table" or #displays == 0 then
		return nil
	end
	local groups = {}
	for _, display in ipairs(displays) do
		display = type(display) == "table" and ns.readable(display) or nil
		local name = display and ns.readable(display.displayName) or nil
		local groupID = display and readableNumber(display.groupID) or nil
		local order = display and readableNumber(display.orderIndex) or nil
		if type(name) == "string" and name ~= "" and groupID ~= nil then
			groups[#groups + 1] = { name = name, groupID = groupID, order = order or #groups + 1 }
		end
	end
	if #groups == 0 then
		return nil
	end
	table.sort(groups, function(a, b)
		return a.order < b.order
	end)
	local groupIDs = {}
	for _, group in ipairs(groups) do
		groupIDs[#groupIDs + 1] = group.groupID
	end
	local currencyOk, currency = safe(traits.GetGroupCurrencyInfo, configID, groupIDs)
	currency = currencyOk and ns.readable(currency) or nil
	if type(currency) ~= "table" then
		return nil
	end
	local spentByGroup = {}
	for _, rawEntry in ipairs(currency) do
		local entry = ns.readable(rawEntry)
		if type(entry) ~= "table" then
			return nil
		end
		local groupID = readableNumber(entry.traitNodeGroupID)
		if groupID == nil then
			return nil
		end
		local infos = ns.readable(entry.currencyInfos)
		if type(infos) ~= "table" then
			return nil
		end
		local rawFirst = infos[1]
		if rawFirst == nil then
			spentByGroup[groupID] = 0
		else
			local first = ns.readable(rawFirst)
			if type(first) ~= "table" then
				return nil
			end
			local spent = readableNumber(first.spent)
			if spent == nil then
				return nil
			end
			spentByGroup[groupID] = spent
		end
	end
	local maxSpent = 0
	for _, group in ipairs(groups) do
		-- Forever omits 0-point trees from GetGroupCurrencyInfo; a group absent above
		-- (or returned only with empty currencyInfos, recorded as 0) has 0 spent.
		local spent = spentByGroup[group.groupID] or 0
		group.spent = spent
		maxSpent = math.max(maxSpent, spent)
	end
	if maxSpent <= 0 then
		return false
	end
	local tied = {}
	for _, group in ipairs(groups) do
		if group.spent == maxSpent then
			tied[#tied + 1] = group.name
		end
	end
	return table.concat(tied, "/")
end

local function traitConfigForGroup(groupIndex)
	local info = _G.C_SpecializationInfo
	if type(info) == "table" and type(info.GetCombatConfigIDForSpecGroup) == "function" then
		local ok, configID = safe(info.GetCombatConfigIDForSpecGroup, groupIndex)
		local read = ok and readableNumber(configID) or nil
		if read ~= nil then
			return read
		end
	end
	return nil
end

local function traitsAvailable()
	local traits = _G.C_Traits
	return type(traits) == "table"
		and type(traits.GetConfigInfo) == "function"
		and type(traits.GetGroupDisplayInfoByTreeID) == "function"
		and type(traits.GetGroupCurrencyInfo) == "function"
end

-- Active and Dual Spec (second) specs on Forever through C_Traits. Uninitialized traits
-- read nil/nil (pending); a locked single spec group reads secondSpec = false.
local function readTraitSpecs()
	local info = _G.C_SpecializationInfo
	if type(info) == "table" and type(info.IsInitialized) == "function" then
		local ok, initialized = safe(info.IsInitialized)
		if not ok or ns.readable(initialized) == false then
			return nil, nil
		end
	end
	local activeGroup = 1
	if type(info) == "table" and type(info.GetActiveSpecGroup) == "function" then
		local ok, group = safe(info.GetActiveSpecGroup)
		group = ok and readableNumber(group) or nil
		if group == 1 or group == 2 then
			activeGroup = group
		end
	end
	local activeConfigID = traitConfigForGroup(activeGroup)
	if activeConfigID == nil then
		local talents = _G.C_ClassTalents
		if type(talents) == "table" and type(talents.GetActiveConfigID) == "function" then
			local ok, configID = safe(talents.GetActiveConfigID)
			activeConfigID = ok and readableNumber(configID) or nil
		end
	end
	local numGroups = nil
	if type(_G.GetNumSpecGroups) == "function" then
		local ok, count = safe(_G.GetNumSpecGroups)
		local read = ok and readableNumber(count) or nil
		numGroups = read ~= nil and math.floor(read) or nil
	end
	local specName
	if activeConfigID ~= nil then
		specName = facts.readTraitSpec(activeConfigID)
	end
	local secondSpec
	if numGroups ~= nil and numGroups < 2 then
		secondSpec = false
	elseif numGroups ~= nil and numGroups >= 2 then
		local otherConfigID = traitConfigForGroup(activeGroup == 1 and 2 or 1)
		if otherConfigID ~= nil then
			secondSpec = facts.readTraitSpec(otherConfigID)
		end
	end
	return specName, secondSpec
end

-- The active spec name, or nil when the client cannot say (no spec system, no spec chosen).
-- Legacy Retail path, used only when C_Traits is absent; secondSpec stays nil there.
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

-- Primary professions the character holds, name to current skill. The held map covers slots
-- 1 and 2 only (secondary skills and skill-line headers never match), but readiness follows
-- D5: any non-nil GetProfessions() slot (primary, archaeology, fishing, or cooking) flips
-- skillsReady, so a secondary-only character resolves to a definite {} instead of staying
-- pending. Returns nil while skill lines have not loaded (pending) and {} only once the
-- client is known to hold no primary profession.
local function readProfessions()
	if type(_G.GetProfessions) ~= "function" or type(_G.GetProfessionInfo) ~= "function" then
		return nil
	end
	local ok, first, second, archaeology, fishing, cooking = safe(_G.GetProfessions)
	if not ok then
		return nil
	end
	local slots = { first, second }
	local anySlot = false
	for slot = 1, 2 do
		if slots[slot] ~= nil then
			if ns.readable(slots[slot]) == nil then
				return nil
			end
			anySlot = true
		end
	end
	local secondarySlots = { archaeology, fishing, cooking }
	for slot = 1, 3 do
		local extra = secondarySlots[slot]
		if extra ~= nil then
			if ns.readable(extra) == nil then
				return nil
			end
			anySlot = true
		end
	end
	if anySlot then
		skillsReady = true
	elseif not skillsReady then
		local skills = _G.C_SkillInfo
		local lines = nil
		if type(skills) == "table" and type(skills.GetNumSkillLines) == "function" then
			local linesOk, count = safe(skills.GetNumSkillLines)
			lines = linesOk and readableNumber(count) or nil
		end
		if lines ~= nil and lines > 0 then
			skillsReady = true
		else
			return nil
		end
	end
	local held = {}
	for slot = 1, 2 do
		local index = slots[slot]
		if index ~= nil then
			local infoOk, name, _, rank = safe(_G.GetProfessionInfo, index)
			if not infoOk then
				return nil
			end
			name = ns.readable(name)
			if type(name) == "string" and ns.PROFESSION_SET[name] then
				local readRank = readableNumber(rank)
				if rank ~= nil and readRank == nil then
					return nil
				end
				held[name] = math.floor(readRank or 0)
			elseif name == nil then
				return nil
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
		if read and type(collected) == "boolean" then
			return collected
		end
		return nil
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
facts.requiredLevel = requiredLevel

local function readLevel()
	local ok, level = safe(_G.UnitLevel, "player")
	return ok and type(ns.readable(level)) == "number" and ns.readable(level) or nil
end

local function readOwned(itemId)
	if not itemId or not ns.ownedGear or not ns.ownedGear.level then
		return false, "nonequip"
	end
	local level, status = ns.ownedGear.level(itemId)
	if status == "ok" then
		return level, "ok"
	elseif status == "nonequip" then
		return false, "nonequip"
	end
	return nil, "unknown"
end

-- A fresh local facts table for eligibility.evaluate / eligibility.tiers.
-- Passing itemId also populates ownedLevel and ownedUnknown so Need holds on "checking" while unreadable.
function facts.read(itemId)
	local token, classId
	if type(_G.UnitClass) == "function" then
		local _
		_, token, classId = UnitClass("player")
	end
	local ownedLevel, ownedStatus
	if itemId ~= nil then
		ownedLevel, ownedStatus = readOwned(itemId)
	end
	local specName, secondSpec
	if traitsAvailable() then
		specName, secondSpec = readTraitSpecs()
	else
		specName, secondSpec = readSpec(classId), nil
	end
	return {
		classToken = ns.readable(token),
		specName = specName,
		secondSpec = secondSpec,
		professions = readProfessions(),
		knowsSpell = knowsSpell,
		owns = owns,
		canUse = canUse,
		level = readLevel(),
		requiredLevel = requiredLevel,
		ownedLevel = ownedLevel,
		ownedUnknown = ownedStatus == "unknown",
	}
end

-- Concrete wire-ready fact set for FACTS / DECLARE messages.
function facts.snapshot(filter, itemId, raw)
	raw = raw or facts.read(itemId)
	local ownedLevel = raw.ownedLevel
	if ownedLevel == nil and not raw.ownedUnknown and itemId ~= nil then
		ownedLevel = readOwned(itemId)
	end
	local knowsRecipe
	if filter and filter.recipe and filter.recipe.spell then
		knowsRecipe = raw.knowsSpell and raw.knowsSpell(filter.recipe.spell)
	end
	local ownsCollectible
	if filter and filter.collect and filter.collect ~= "wear" and itemId then
		ownsCollectible = raw.owns and raw.owns(filter.collect, itemId)
	end
	-- Explicit branch, not an and/or idiom: a definite false must survive as false
	-- (wire "0"), never collapse to nil (wire "?", which alone drives REQFACTS).
	local usable
	if itemId and raw.canUse then
		usable = raw.canUse(itemId)
	end
	local avg = ns.ilvl and ns.ilvl.ownLevel and ns.ilvl.ownLevel() or nil
	return {
		classToken = raw.classToken,
		specName = raw.specName,
		secondSpec = raw.secondSpec,
		level = raw.level,
		professions = raw.professions,
		knowsRecipe = knowsRecipe,
		ownsCollectible = ownsCollectible,
		canUse = usable,
		ownedLevel = ownedLevel,
		avgIlvl = avg,
	}
end
