-- tagpanel_specs.lua -- the specialization list guard and narrowing keys for the tag editor.
-- Pure except catalogue (which reads the client spec APIs). All list functions return new
-- sorted lists and never mutate their input.

local ns = _G.Hoardmark

local specs = {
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

-- The spec names the client lists for a class token, in order; empty when it lists none.
-- Guard (D4): C_SpecializationInfo.IsSpecSelectionEnabled must exist and answer true for the
-- class ID, then GetSpecializationInfoForClassID(index) for 1..6 under pcall, stopping at the
-- first non-string or empty name and skipping any name equal to the class display name.
function specs.catalogue(classToken)
	local id = specs.CLASS_IDS[classToken]
	if not id then
		return {}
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

-- True when some class has a catalogue.
function specs.available()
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
