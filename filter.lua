-- filter.lua -- the item filter: a plain table of up to four rules that decides which players can use a
-- looted item. specs are `Class:Spec` keys (`Class:All` for a whole class), professions are profession
-- names (secondary professions only together with a recipe rule), recipe narrows the profession rule
-- (`{ skill, profession?, spell? }`; the spell is legacy/generated-data baggage and never proves
-- knowledge -- the queued item's id is asked instead), and collect names a mount, toy, or heirloom
-- collectible. An empty filter means the item is unrestricted. Pure: no game calls.

local ns = _G.Hoardmark

local filter = {
	KINDS = { mount = true, toy = true, heirloom = true },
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
	-- The recipe shape parses first: whether a secondary profession is allowed depends on its
	-- presence. `spell` stays tolerated for legacy saved filters and generated data (0 = absent
	-- on the wire) but is never required and never proves the recipe is known.
	local recipeOut
	if raw.recipe ~= nil then
		local recipe = raw.recipe
		if type(recipe) ~= "table" then
			return nil, "recipe rule needs a skill"
		end
		local spell = tonumber(recipe.spell)
		local skill = tonumber(recipe.skill)
		if not (skill and skill >= 0 and skill == math.floor(skill)) then
			return nil, "recipe rule needs a skill"
		end
		if spell ~= nil and not (spell >= 1 and spell == math.floor(spell)) then
			return nil, "recipe rule needs a spell and a skill"
		end
		local profession = recipe.profession
		if
			profession ~= nil
			and (type(profession) ~= "string" or not ns.ALL_PROFESSION_SET or not ns.ALL_PROFESSION_SET[profession])
		then
			return nil, tostring(profession) .. " is not a profession"
		end
		recipeOut = { skill = skill, spell = spell, profession = profession }
	end
	local professions = cleanList(raw.professions)
	for _, name in ipairs(professions) do
		-- Primary professions are accepted on every rule; secondaries only with a recipe rule.
		local secondary = ns.SECONDARY_PROFESSION_SET and ns.SECONDARY_PROFESSION_SET[name]
		if not ns.PROFESSION_SET[name] and not secondary then
			return nil, name .. " is not a profession"
		end
		if secondary and not recipeOut then
			return nil, name .. " is a secondary profession and needs a recipe rule"
		end
	end
	local out = { specs = specs, professions = professions }
	if recipeOut then
		if #professions == 0 then
			return nil, "recipe rule needs a profession"
		end
		if recipeOut.profession then
			local listed = false
			for _, name in ipairs(professions) do
				if name == recipeOut.profession then
					listed = true
				end
			end
			if not listed then
				return nil, "recipe rule profession " .. recipeOut.profession .. " is not listed"
			end
		end
		out.recipe = recipeOut
	end
	-- The legacy "wear" usable-now marker is tolerated so older saved filters keep loading,
	-- then stripped: usable-now is a tier rule now, not a filter rule.
	if raw.collect ~= nil and raw.collect ~= "wear" then
		if not filter.KINDS[raw.collect] then
			return nil, "item check must be mount, toy, heirloom"
		end
		out.collect = raw.collect
	end
	return out
end

-- True when the filter has no rule: the item is unrestricted (see eligibility).
function filter.isEmpty(f)
	return f == nil or (#(f.specs or {}) == 0 and #(f.professions or {}) == 0 and f.collect == nil and f.recipe == nil)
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
		or (
			ra ~= nil
			and rb ~= nil
			and ra.spell == rb.spell
			and ra.skill == rb.skill
			and ra.profession == rb.profession
		)
	return sameList(a.specs or {}, b.specs or {})
		and sameList(a.professions or {}, b.professions or {})
		and sameRecipe
		and a.collect == b.collect
end

function filter.copy(f)
	f = f or filter.empty()
	local out = { specs = cleanList(f.specs), professions = cleanList(f.professions), collect = f.collect }
	if f.recipe then
		out.recipe = { spell = f.recipe.spell, skill = f.recipe.skill, profession = f.recipe.profession }
	end
	return out
end

-- "spell:skill" for the wire and archives (spell 0 = none stored), "" for none.
function filter.encodeRecipe(recipe)
	if not recipe then
		return ""
	end
	return (recipe.spell or 0) .. ":" .. recipe.skill
end

function filter.decodeRecipe(text)
	local spell, skill = tostring(text or ""):match("^(%d+):(%d+)$")
	if not skill then
		return nil
	end
	spell = tonumber(spell)
	return { spell = spell > 0 and spell or nil, skill = tonumber(skill) }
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
