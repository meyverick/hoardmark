-- filter_defaults.lua -- resolves the item filter a vote starts with, in three layers used
-- whole (never merged): the Master Looter's saved override, else the curated database entry
-- (data/curated.lua, hand-maintained), else the generated default built from the item's gear
-- type intersected with its own class restriction, the profession tables, and the host
-- client's own collectible classification, else the empty filter. Never writes to the
-- shipped data or to saved overrides; generated defaults never list specs.

local ns = _G.Hoardmark

local defaults = {}
ns.filterDefaults = defaults

-- The collectible kind the game assigns an item, from the host client's data and independent of
-- anything the host owns. Every call is guarded: a missing API or an error means "not classified".
local PROBES = {
	{
		"mount",
		function(id)
			return _G.C_MountJournal and C_MountJournal.GetMountFromItem(id)
		end,
	},
	{
		"toy",
		function(id)
			return _G.C_ToyBox and C_ToyBox.GetToyInfo(id)
		end,
	},
	{
		"heirloom",
		function(id)
			return _G.C_Heirloom and C_Heirloom.GetHeirloomInfo(id)
		end,
	},
}

local function classify(itemId)
	for _, probe in ipairs(PROBES) do
		local ok, found = pcall(probe[2], itemId)
		if ok and found ~= nil and found ~= false then
			return probe[1]
		end
	end
	return nil
end

-- { spell, skill, profession } of the recipe the item teaches, nil for any other item.
function defaults.recipeFor(itemId)
	return ns.filterdb.recipe(itemId)
end

local function addAll(list, values)
	for _, value in ipairs(values or {}) do
		list[#list + 1] = value
	end
end

-- The shipped default for an item. `facts` is the item data the host staged it with (classId,
-- subclassId from `C_Item.GetItemInfo`); without it only profession and collectible rules apply.
function defaults.build(itemId, facts)
	local f = ns.filter.empty()
	local isGear = facts and (facts.classId == 2 or facts.classId == 4)
	for _, class in ipairs(isGear and ns.filterdb.gearClasses(facts.classId, facts.subclassId) or {}) do
		f.specs[#f.specs + 1] = class .. ":All"
	end
	-- The item's own class restriction (the generated `itemclasses` kind) narrows the type
	-- list: intersect, and an empty intersection falls back to the item's own list. With no
	-- type list the item list stands alone; with no item list the type list stands.
	local ownClasses = ns.filterdb.itemClasses(itemId)
	if ownClasses then
		local listed = {}
		for _, class in ipairs(ownClasses) do
			listed[class] = true
		end
		local narrowed = {}
		for _, key in ipairs(f.specs) do
			if listed[key:gsub(":All$", "")] then
				narrowed[#narrowed + 1] = key
			end
		end
		if #narrowed == 0 then
			for _, class in ipairs(ownClasses) do
				narrowed[#narrowed + 1] = class .. ":All"
			end
		end
		f.specs = narrowed
	end
	local recipe = ns.filterdb.recipe(itemId)
	if recipe then
		f.professions[#f.professions + 1] = recipe.profession
		f.recipe = { spell = recipe.spell, skill = recipe.skill, profession = recipe.profession }
	end
	addAll(f.professions, ns.filterdb.reagentProfessions(itemId))
	-- No wear rule is emitted: usable-now is judged per tier by eligibility, with the class
	-- keys above naming the expected wearer for Greed.
	f.collect = classify(itemId)
	return assert(ns.filter.normalize(f))
end

-- The filter a staged item carries and where it came from: "override" (saved), "curated"
-- (data/curated.lua), or "default" (generated). Each layer is used whole; a curated entry
-- that fails normalization is skipped so a broken hand edit cannot break staging.
function defaults.resolve(itemId, facts)
	local override = ns.templates.get(itemId)
	if override then
		local clean = ns.filter.normalize(override)
		if clean then
			return clean, "override"
		end
	end
	local curated = ns.CURATED_FILTERS and ns.CURATED_FILTERS[itemId]
	if curated then
		local clean = ns.filter.normalize(curated)
		if clean then
			clean.note = type(curated.note) == "string" and curated.note or ""
			return clean, "curated"
		end
	end
	return defaults.build(itemId, facts), "default"
end

-- The curated entry for an item (raw saved-template shape), or nil. Exposed for the editor
-- and tests; staging goes through resolve.
function defaults.curated(itemId)
	return ns.CURATED_FILTERS and ns.CURATED_FILTERS[itemId] or nil
end

function defaults.isCustomized(itemId)
	return ns.templates.get(itemId) ~= nil
end

-- The item facts a list entry or staged item carries (classId, subclassId), read from the entry
-- itself or from the client's item data through its link; nil when neither is known.
function defaults.factsFor(entry)
	if entry and entry.classId then
		return entry
	end
	if entry and entry.link and ns.lootintake then
		return ns.lootintake.itemFacts(entry.link)
	end
	return nil
end

-- True when `filter` and `note` differ from what the item would start with: its override, else its
-- shipped default with no note. Queuing saves an override only then, so an untouched default never
-- becomes one.
function defaults.changed(itemId, facts, filter, note)
	local baseFilter, source = defaults.resolve(itemId, facts)
	local baseNote = source == "default" and ""
		or (ns.templates.get(itemId) or defaults.curated(itemId) or {}).note
		or ""
	return not ns.filter.equal(filter, baseFilter) or (note or "") ~= baseNote
end
