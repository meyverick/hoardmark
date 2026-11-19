-- filterdb.lua -- read-only lookups over the shipped default filter data (data/filters_N.lua, written by
-- modules/scripts/gen-hoardmark-filters.rs from ForeverDB). The data files call `feed` while the addon
-- loads; the first lookup decodes them and seals the store, so nothing can write to it afterwards.
-- Only accessor functions leave this file: the decoded tables are private.

local ns = _G.Hoardmark

local filterdb = {
	-- Bit `i` of a class mask names CLASS_ORDER[i + 1]; bit `i` of a profession mask names ns.PROFESSIONS[i + 1].
	CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" },
}
ns.filterdb = filterdb

local chunks = { reagents = {}, recipes = {}, gear = {} }
local store = nil

-- Called by the generated data files: append blob lines of one kind. Refused once sealed.
function filterdb.feed(kind, lines)
	if store then
		error("the filter database is sealed")
	end
	local list = chunks[kind]
	if not list then
		error("unknown filter data kind: " .. tostring(kind))
	end
	for _, line in ipairs(lines) do
		list[#list + 1] = line
	end
end

local function decode()
	local reagents, recipes, gear = {}, {}, {}
	for _, line in ipairs(chunks.reagents) do
		for item, mask in line:gmatch("(%d+):(%d+);") do
			reagents[tonumber(item)] = tonumber(mask)
		end
	end
	for _, line in ipairs(chunks.recipes) do
		for item, spell, skill, bit in line:gmatch("(%d+):(%d+):(%d+):(%d+);") do
			recipes[tonumber(item)] = { tonumber(spell), tonumber(skill), tonumber(bit) }
		end
	end
	for _, line in ipairs(chunks.gear) do
		for class, subclass, mask in line:gmatch("(%d+):(%d+):(%d+);") do
			gear[class .. ":" .. subclass] = tonumber(mask)
		end
	end
	return { reagents = reagents, recipes = recipes, gear = gear }
end

local function data()
	if not store then
		store = decode()
	end
	return store
end

local function hasBit(mask, index)
	return math.floor(mask / 2 ^ index) % 2 == 1
end

-- Profession names (ns.PROFESSIONS order) whose bit is set in `mask`.
local function professions(mask)
	local out = {}
	for index, name in ipairs(ns.PROFESSIONS) do
		if hasBit(mask, index - 1) then
			out[#out + 1] = name
		end
	end
	return out
end

-- Primary professions whose recipes use the item as a reagent, nil when none does.
function filterdb.reagentProfessions(itemId)
	local mask = data().reagents[itemId]
	return mask and professions(mask) or nil
end

-- { spell, skill, profession } of the recipe an item teaches, nil for any other item.
function filterdb.recipe(itemId)
	local entry = data().recipes[itemId]
	if not entry then
		return nil
	end
	return { spell = entry[1], skill = entry[2], profession = professions(entry[3])[1] }
end

-- Display names ("Warrior") of the classes that can equip an item type, nil when every class can.
function filterdb.gearClasses(itemClass, subclass)
	local mask = data().gear[tostring(itemClass) .. ":" .. tostring(subclass)]
	if not mask then
		return nil
	end
	local out = {}
	for index, token in ipairs(filterdb.CLASS_ORDER) do
		if hasBit(mask, index - 1) then
			out[#out + 1] = token:sub(1, 1) .. token:sub(2):lower()
		end
	end
	return out
end

-- Entry counts, for tests and the gate: reagents, recipes, gear rows.
function filterdb.counts()
	local d, n = data(), { 0, 0, 0 }
	for _ in pairs(d.reagents) do
		n[1] = n[1] + 1
	end
	for _ in pairs(d.recipes) do
		n[2] = n[2] + 1
	end
	for _ in pairs(d.gear) do
		n[3] = n[3] + 1
	end
	return n[1], n[2], n[3]
end
