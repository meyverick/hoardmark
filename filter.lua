-- filter.lua -- the item filter: a plain table of up to four rules that decides which players can use a
-- looted item. specs are `Class:Spec` keys (`Class:All` for a whole class), professions are primary
-- profession names, recipe narrows the profession rule (`{ spell, skill }`), and collect names a
-- collectible kind. An empty filter means usable by everyone. Pure: no game calls.

local ns = _G.Hoardmark

local filter = {
	KINDS = { mount = true, toy = true, heirloom = true, wear = true },
	-- The nine Forever classes as they appear in `Class:Spec` keys.
	CLASS_NAMES = { "Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid" },
}
ns.filter = filter

function filter.empty()
	return { specs = {}, professions = {} }
end

local function cleanList(list)
	local out, seen = {}, {}
	for _, value in ipairs(list or {}) do
		if type(value) == "string" and value ~= "" and not seen[value] then
			seen[value] = true
			out[#out + 1] = value
		end
	end
	table.sort(out)
	return out
end

local function sameClass(a, b)
	return a:lower():gsub("[%s_]", "") == b:lower():gsub("[%s_]", "")
end

-- A class list holding `Class:All` for every one of the nine classes restricts nobody.
local function coversEveryClass(specs)
	for _, class in ipairs(filter.CLASS_NAMES) do
		local found = false
		for _, key in ipairs(specs) do
			local name, spec = key:match("^([^:]+):([^:]+)$")
			if name and spec == "All" and sameClass(name, class) then
				found = true
			end
		end
		if not found then
			return false
		end
	end
	return true
end

-- A clean copy of `raw`, or nil and the reason it was refused.
function filter.normalize(raw)
	if type(raw) ~= "table" then
		return nil, "filter is not a table"
	end
	local specs = cleanList(raw.specs)
	for _, key in ipairs(specs) do
		if not key:find("^[^:]+:[^:]+$") then
			return nil, "spec tag must look like Class:Spec"
		end
	end
	if coversEveryClass(specs) then
		specs = {}
	end
	local professions = cleanList(raw.professions)
	for _, name in ipairs(professions) do
		if not ns.PROFESSION_SET[name] then
			return nil, name .. " is not a primary profession"
		end
	end
	local out = { specs = specs, professions = professions }
	if raw.recipe ~= nil then
		local recipe = raw.recipe
		local spell = type(recipe) == "table" and tonumber(recipe.spell)
		local skill = type(recipe) == "table" and tonumber(recipe.skill)
		if
			not (
				spell
				and skill
				and spell >= 1
				and skill >= 0
				and spell == math.floor(spell)
				and skill == math.floor(skill)
			)
		then
			return nil, "recipe rule needs a spell and a skill"
		end
		if #professions == 0 then
			return nil, "recipe rule needs a profession"
		end
		out.recipe = { spell = spell, skill = skill }
	end
	if raw.collect ~= nil then
		if not filter.KINDS[raw.collect] then
			return nil, "item check must be mount, toy, heirloom, or wear"
		end
		out.collect = raw.collect
	end
	return out
end

-- True when the filter has no rule: the item is usable by everyone.
function filter.isEmpty(f)
	return f == nil or (#(f.specs or {}) == 0 and #(f.professions or {}) == 0 and f.collect == nil)
end

local function sameList(a, b)
	if #a ~= #b then
		return false
	end
	for index, value in ipairs(a) do
		if b[index] ~= value then
			return false
		end
	end
	return true
end

function filter.equal(a, b)
	a, b = a or filter.empty(), b or filter.empty()
	local ra, rb = a.recipe, b.recipe
	local sameRecipe = (ra == nil and rb == nil)
		or (ra ~= nil and rb ~= nil and ra.spell == rb.spell and ra.skill == rb.skill)
	return sameList(a.specs or {}, b.specs or {})
		and sameList(a.professions or {}, b.professions or {})
		and sameRecipe
		and a.collect == b.collect
end

function filter.copy(f)
	f = f or filter.empty()
	local out = { specs = cleanList(f.specs), professions = cleanList(f.professions), collect = f.collect }
	if f.recipe then
		out.recipe = { spell = f.recipe.spell, skill = f.recipe.skill }
	end
	return out
end

-- "spell:skill" for the wire and archives, "" for none.
function filter.encodeRecipe(recipe)
	if not recipe then
		return ""
	end
	return recipe.spell .. ":" .. recipe.skill
end

function filter.decodeRecipe(text)
	local spell, skill = tostring(text or ""):match("^(%d+):(%d+)$")
	if not spell then
		return nil
	end
	return { spell = tonumber(spell), skill = tonumber(skill) }
end

local function split(text)
	local out = {}
	for part in tostring(text or ""):gmatch("[^,]+") do
		out[#out + 1] = part
	end
	return out
end

-- The four wire strings of a filter: specs, professions (comma lists), recipe, collect.
function filter.toWire(f)
	f = f or filter.empty()
	return table.concat(f.specs or {}, ","),
		table.concat(f.professions or {}, ","),
		filter.encodeRecipe(f.recipe),
		f.collect or ""
end

-- A filter from the four wire strings. Peers never trust the wire: a filter that fails
-- normalization reads as the empty filter.
function filter.fromWire(specs, professions, recipe, collect)
	local raw = {
		specs = split(specs),
		professions = split(professions),
		recipe = filter.decodeRecipe(recipe),
		collect = (collect ~= nil and collect ~= "") and collect or nil,
	}
	return filter.normalize(raw) or filter.empty()
end

local KIND_LABEL = { mount = "Mount", toy = "Toy", heirloom = "Heirloom", wear = "Wearable now" }

-- Display names of a class list: "Warrior" for a whole class, "Warrior Fury" for a spec key whose
-- class is not already whole, so one class never reads twice.
function filter.specNames(specs)
	local whole = {}
	for _, key in ipairs(specs or {}) do
		local class, spec = key:match("^([^:]+):(.+)$")
		if spec == "All" then
			whole[class] = true
		end
	end
	local names = {}
	for _, key in ipairs(specs or {}) do
		local class, spec = key:match("^([^:]+):(.+)$")
		if class and spec == "All" then
			names[#names + 1] = class
		elseif class and not whole[class] then
			names[#names + 1] = class .. " " .. spec
		end
	end
	return names
end

-- One short line for chat and the editor: "Warrior, Mage | Mining | Mount", or the open-to-all text.
function filter.summary(f)
	if filter.isEmpty(f) then
		return "Open to everyone"
	end
	local parts = {}
	if #f.specs > 0 then
		parts[#parts + 1] = table.concat(filter.specNames(f.specs), ", ")
	end
	if #f.professions > 0 then
		parts[#parts + 1] = table.concat(f.professions, ", ")
	end
	if f.collect then
		parts[#parts + 1] = KIND_LABEL[f.collect]
	end
	return table.concat(parts, " | ")
end
