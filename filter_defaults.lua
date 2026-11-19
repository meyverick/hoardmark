-- filter_defaults.lua -- resolves the item filter a vote starts with: the Master Looter's saved override
-- when one exists (whole, nothing merged), else the shipped default built from the item's gear type,
-- the profession tables, and the host client's own collectible classification. Never writes to the
-- shipped data or to saved overrides.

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
	local recipe = ns.filterdb.recipe(itemId)
	if recipe then
		f.professions[#f.professions + 1] = recipe.profession
		f.recipe = { spell = recipe.spell, skill = recipe.skill }
	end
	addAll(f.professions, ns.filterdb.reagentProfessions(itemId))
	-- Gear with no collectible kind also gets the wear rule: Need judges it on each client now, while
	-- the class keys above name the expected wearer for Greed.
	f.collect = classify(itemId) or (isGear and "wear" or nil)
	return assert(ns.filter.normalize(f))
end

-- The filter a staged item carries and where it came from: "override" or "default".
function defaults.resolve(itemId, facts)
	local override = ns.templates.get(itemId)
	if override then
		return assert(ns.filter.normalize(override)), "override"
	end
	return defaults.build(itemId, facts), "default"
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
	local override = ns.templates.get(itemId)
	local baseFilter = override and assert(ns.filter.normalize(override)) or defaults.build(itemId, facts)
	local baseNote = override and override.note or ""
	return not ns.filter.equal(filter, baseFilter) or (note or "") ~= baseNote
end
