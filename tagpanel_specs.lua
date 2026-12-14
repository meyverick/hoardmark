-- tagpanel_specs.lua -- the specialization list guard and narrowing keys for the tag editor.
-- Pure except catalogue (which reads the client spec APIs). All list functions return new
-- sorted lists and never mutate their input.

local ns = _G.Hoardmark

local FOREVER_TREES = {
	WARRIOR = { "Arms", "Fury", "Protection" },
	PALADIN = { "Holy", "Protection", "Retribution" },
	HUNTER = { "Beast Mastery", "Marksmanship", "Survival" },
	ROGUE = { "Assassination", "Combat", "Subtlety" },
	PRIEST = { "Discipline", "Holy", "Shadow" },
	SHAMAN = { "Elemental", "Enhancement", "Restoration" },
	MAGE = { "Arcane", "Fire", "Frost" },
	WARLOCK = { "Affliction", "Demonology", "Destruction" },
	DRUID = { "Balance", "Feral Combat", "Restoration" },
}

local specs = {
	FOREVER_TREES = FOREVER_TREES,
	CLASS_IDS = {
		WARRIOR = 1,
		PALADIN = 2,
		HUNTER = 3,
		ROGUE = 4,
		PRIEST = 5,
		SHAMAN = 7,
		MAGE = 8,
		WARLOCK = 9,
		DRUID = 11,
	},
}
ns.tagpanelSpecs = specs

function specs.className(token)
	return token:sub(1, 1) .. token:sub(2):lower()
end

local function copySorted(list)
	local out = {}
	for _, value in ipairs(list or {}) do
		out[#out + 1] = value
	end
	table.sort(out)
	return out
end

local function hasKey(list, key)
	for _, value in ipairs(list or {}) do
		if value == key then
			return true
		end
	end
	return false
end

local function classOf(keyOrClass)
	local name = tostring(keyOrClass or ""):match("^([^:]+)")
	return name or ""
end

local function traitsPresent()
	local traits = _G.C_Traits
	return type(traits) == "table" and type(traits.GetGroupDisplayInfoByTreeID) == "function"
end

local function playerClassToken()
	if type(_G.UnitClass) ~= "function" then
		return nil
	end
	local ok, _, token = pcall(UnitClass, "player")
	token = ok and ns.readable(token) or nil
	return type(token) == "string" and token ~= "" and token or nil
end

-- True when the client explicitly signalled a class-named-only spec list for this
-- class (Retail spec selection enabled and its first entry is the class name), the
-- no-spec layout signal: that class then lists no specs even on Forever traits.
local function classNamedOnly(id, classToken)
	local info = _G.C_SpecializationInfo
	if type(info) ~= "table" or type(info.IsSpecSelectionEnabled) ~= "function" then
		return false
	end
	local okEnabled, enabled = pcall(info.IsSpecSelectionEnabled, id)
	if not okEnabled or enabled ~= true then
		return false
	end
	local get = _G.GetSpecializationInfoForClassID
	if type(get) ~= "function" then
		return false
	end
	local ok, _, first = pcall(get, id, 1)
	return ok and type(first) == "string" and first:lower() == specs.className(classToken):lower()
end

-- Live display names for the local player's own class tree through C_Traits, or nil
-- when the queried class is not the local class (or no config can be read). An empty
-- list is an explicit empty answer from the client for that tree.
local function liveTreeNames(classToken)
	if playerClassToken() ~= classToken then
		return nil
	end
	local traits = _G.C_Traits
	local configID
	local talents = _G.C_ClassTalents
	if type(talents) == "table" and type(talents.GetActiveConfigID) == "function" then
		local ok, id = pcall(talents.GetActiveConfigID)
		configID = ok and ns.readable(id) or nil
	end
	if type(configID) ~= "number" then
		configID = nil
		local info = _G.C_SpecializationInfo
		if type(info) == "table" and type(info.GetCombatConfigIDForSpecGroup) == "function" then
			local group = 1
			if type(info.GetActiveSpecGroup) == "function" then
				local ok, active = pcall(info.GetActiveSpecGroup)
				active = ok and ns.readable(active) or nil
				if active == 1 or active == 2 then
					group = active
				end
			end
			local ok, id = pcall(info.GetCombatConfigIDForSpecGroup, group)
			id = ok and ns.readable(id) or nil
			configID = type(id) == "number" and id or nil
		end
	end
	if configID == nil or type(traits.GetConfigInfo) ~= "function" then
		return nil
	end
	local okCfg, cfg = pcall(traits.GetConfigInfo, configID)
	cfg = okCfg and ns.readable(cfg) or nil
	local treeIDs = type(cfg) == "table" and ns.readable(cfg.treeIDs) or nil
	local treeID = type(treeIDs) == "table" and ns.readable(treeIDs[1]) or nil
	if type(treeID) ~= "number" then
		return nil
	end
	local okDisplays, displays = pcall(traits.GetGroupDisplayInfoByTreeID, treeID)
	displays = okDisplays and ns.readable(displays) or nil
	if type(displays) ~= "table" then
		return nil
	end
	local named = {}
	for index, display in ipairs(displays) do
		display = type(display) == "table" and ns.readable(display) or nil
		local name = display and ns.readable(display.displayName) or nil
		local order = display and ns.readable(display.orderIndex) or nil
		if type(name) == "string" and name ~= "" then
			named[#named + 1] = { name = name, order = type(order) == "number" and order or index }
		end
	end
	table.sort(named, function(a, b)
		return a.order < b.order
	end)
	local names = {}
	for _, entry in ipairs(named) do
		names[#names + 1] = entry.name
	end
	return names
end

-- The spec names the client lists for a class token, in order; empty when it lists none.
-- On Forever (C_Traits present) the embedded 9x3 Classic catalogue answers for every
-- class, live tree names win for the local class, and an explicit class-named-only
-- override hides that class. Without C_Traits the legacy guard applies:
-- C_SpecializationInfo.IsSpecSelectionEnabled must answer true for the class ID, then
-- GetSpecializationInfoForClassID(index) for 1..6 under pcall, stopping at the first
-- non-string or empty name and skipping any name equal to the class display name.
function specs.catalogue(classToken)
	local id = specs.CLASS_IDS[classToken]
	if not id then
		return {}
	end
	if traitsPresent() then
		if classNamedOnly(id, classToken) then
			return {}
		end
		local live = liveTreeNames(classToken)
		if live ~= nil then
			return live
		end
		return copySorted(FOREVER_TREES[classToken] or {})
	end
	local info = _G.C_SpecializationInfo
	if type(info) ~= "table" or type(info.IsSpecSelectionEnabled) ~= "function" then
		return {}
	end
	local okEnabled, enabled = pcall(info.IsSpecSelectionEnabled, id)
	if not okEnabled or enabled ~= true then
		return {}
	end
	local get = _G.GetSpecializationInfoForClassID
	if type(get) ~= "function" then
		return {}
	end
	local display = specs.className(classToken)
	local names = {}
	for index = 1, 6 do
		local ok, _, name = pcall(get, id, index)
		if not ok or type(name) ~= "string" or name == "" then
			break
		end
		if name:lower() ~= display:lower() then
			names[#names + 1] = name
		end
	end
	return names
end

-- True when some class has a catalogue. An explicitly empty local tree on a traits
-- client (the no-spec signal) hides the dropdown entirely.
function specs.available()
	if traitsPresent() then
		local token = playerClassToken()
		if token then
			local live = liveTreeNames(token)
			if live ~= nil and #live == 0 then
				return false
			end
		end
	end
	for token in pairs(specs.CLASS_IDS) do
		if #specs.catalogue(token) > 0 then
			return true
		end
	end
	return false
end

-- True when any key of the chip's class is present. Accepts a chip key ("Warrior:All")
-- or a class name ("Warrior").
function specs.classIsOn(keys, keyOrClass)
	local class = classOf(keyOrClass)
	if class == "" then
		return false
	end
	for _, key in ipairs(keys or {}) do
		if key:match("^([^:]+):") == class then
			return true
		end
	end
	return false
end

-- Toggle a whole class: remove every key of the class when any is present,
-- else add Class:All. Returns a new sorted list.
function specs.toggleClass(keys, keyOrClass)
	local class = classOf(keyOrClass)
	local out = {}
	if not specs.classIsOn(keys, class) then
		out = copySorted(keys)
		out[#out + 1] = class .. ":All"
		table.sort(out)
		return out
	end
	for _, key in ipairs(keys or {}) do
		if key:match("^([^:]+):") ~= class then
			out[#out + 1] = key
		end
	end
	table.sort(out)
	return out
end

-- Display names of selected classes, in ns.CLASSES order.
function specs.classesOn(keys)
	local out = {}
	local classes = ns.CLASSES
	if type(classes) == "table" then
		for _, class in ipairs(classes) do
			if specs.classIsOn(keys, class.name) then
				out[#out + 1] = class.name
			end
		end
		return out
	end
	local seen = {}
	for _, key in ipairs(keys or {}) do
		local name = key:match("^([^:]+):")
		if name and not seen[name] then
			seen[name] = true
			out[#out + 1] = name
		end
	end
	table.sort(out)
	return out
end

-- Spec names checked for a class; empty when Class:All is present or none checked.
function specs.checked(keys, class)
	if hasKey(keys, class .. ":All") then
		return {}
	end
	local out = {}
	for _, key in ipairs(keys or {}) do
		local name, spec = key:match("^([^:]+):(.+)$")
		if name == class and spec ~= "All" then
			out[#out + 1] = spec
		end
	end
	table.sort(out)
	return out
end

-- Narrow a class to a spec, or widen back to Class:All when the last spec unchecks.
-- Returns a new sorted list, never mutates its input.
function specs.toggleSpec(keys, class, spec)
	local allKey, specKey = class .. ":All", class .. ":" .. spec
	local out = {}
	if hasKey(keys, allKey) then
		for _, key in ipairs(keys or {}) do
			if key ~= allKey then
				out[#out + 1] = key
			end
		end
		out[#out + 1] = specKey
		table.sort(out)
		return out
	end
	local removed = false
	for _, key in ipairs(keys or {}) do
		if key == specKey then
			removed = true
		else
			out[#out + 1] = key
		end
	end
	if not removed then
		out[#out + 1] = specKey
		table.sort(out)
		return out
	end
	local still = false
	for _, key in ipairs(out) do
		if key:match("^([^:]+):") == class then
			still = true
			break
		end
	end
	if not still then
		out[#out + 1] = allKey
	end
	table.sort(out)
	return out
end
