-- tagpanel_rules.lua -- the rows of the tag editor beyond the class and profession chips: per-class
-- spec chips (shown only when the client lists specs), the collectible choice, and the recipe
-- switch (shown only for an item that teaches a recipe). Every control is a plain button or chip, so
-- controller and mouse reach them the same way and no spell id is ever typed.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local rules = { SPEC_LABEL_WIDTH = 112 }
ns.tagpanelRules = rules

local CLASS_IDS =
	{ WARRIOR = 1, PALADIN = 2, HUNTER = 3, ROGUE = 4, PRIEST = 5, SHAMAN = 7, MAGE = 8, WARLOCK = 9, DRUID = 11 }
local KINDS = { false, "mount", "toy", "heirloom", "wear" }
local KIND_LABEL = { [false] = "None", mount = "Mount", toy = "Toy", heirloom = "Heirloom", wear = "Wearable now" }

-- The spec names the client lists for a class, in order; empty when it lists none.
local function specNames(token)
	local id, get = CLASS_IDS[token], _G.GetSpecializationInfoForClassID
	local names = {}
	if not id or type(get) ~= "function" then
		return names
	end
	for index = 1, 6 do
		local ok, _, name = pcall(get, id, index)
		if not ok or type(name) ~= "string" or name == "" then
			break
		end
		names[#names + 1] = name
	end
	return names
end

local function displayName(token)
	return token:sub(1, 1) .. token:sub(2):lower()
end

local function setText(button, text)
	button.label:SetText(text)
end

-- The spec keys of one class held in a filter's class list (`Class:All` is not a spec key).
local function specKeysOf(list, class)
	local out = {}
	for _, key in ipairs(list or {}) do
		local name, spec = key:match("^([^:]+):(.+)$")
		if name == class and spec ~= "All" then
			out[#out + 1] = key
		end
	end
	return out
end

-- Build the spec grids for classes that list specs and have none yet; hide the row when none does.
function rules.refreshSpecs(panel)
	panel.specClasses = panel.specClasses or {}
	for _, class in ipairs(ns.CLASSES) do
		local token = class.token
		if not panel.specGrids[token] then
			local names = specNames(token)
			if #names > 0 then
				local entries = {}
				for _, name in ipairs(names) do
					entries[#entries + 1] = { key = class.name .. ":" .. name, label = name }
				end
				local grid = ns.chipgrid.create(panel, entries, {
					width = panel.rulesWidth - rules.SPEC_LABEL_WIDTH - 6,
					rows = 1,
					onToggle = function(key)
						panel.specs:SetSelected(ns.chipgrid.toggle(panel.specs:GetSelected(), key))
						panel.rulesChanged()
					end,
				})
				grid:SetPoint("LEFT", panel.specClass, "RIGHT", 6, 0)
				grid:Hide()
				panel.specGrids[token] = grid
				panel["specGrid" .. class.name] = grid -- a named field, so scenarios can address the chips
				panel.specClasses[#panel.specClasses + 1] = token
			end
		end
	end
	local any = #panel.specClasses > 0
	panel.specClass:SetShown(any)
	if any then
		panel.specClassIndex = math.min(panel.specClassIndex or 1, #panel.specClasses)
	end
	rules.showSpecGrid(panel)
end

-- Show the grid of the selected class only, and name the class on the cycling button.
function rules.showSpecGrid(panel)
	local active = panel.specClasses[panel.specClassIndex or 1]
	for token, grid in pairs(panel.specGrids) do
		grid:SetShown(token == active)
	end
	if active then
		setText(panel.specClass, "Specs: " .. displayName(active))
		panel.specGrids[active]:SetSelected(specKeysOf(panel.specs:GetSelected(), displayName(active)))
	end
end

-- Refresh the text and visibility of the collectible and recipe controls from the panel state.
function rules.sync(panel)
	setText(panel.collectBtn, "Item check: " .. KIND_LABEL[panel.collect or false])
	local record = panel.itemId and ns.filterDefaults.recipeFor(panel.itemId)
	panel.recipeBtn:SetShown(record ~= nil)
	setText(panel.recipeBtn, "Recipe check: " .. (panel.recipe and "On" or "Off"))
end

function rules.attach(panel, width, changed)
	panel.rulesWidth, panel.rulesChanged = width, changed
	panel.specGrids, panel.specClasses = {}, {}
	local step = UIStyle.Size("target") + ns.chipgrid.GAP
	local rowA = CreateFrame("Frame", nil, panel)
	rowA:SetSize(width, step)
	rowA:SetPoint("TOPLEFT", panel.professions, "BOTTOMLEFT", 0, -4)
	panel.specClass = UIStyle.CreateButton(rowA, "Specs", rules.SPEC_LABEL_WIDTH, function()
		panel.specClassIndex = (panel.specClassIndex or 1) % math.max(1, #panel.specClasses) + 1
		rules.showSpecGrid(panel)
	end)
	panel.specClass:SetPoint("LEFT", rowA, "LEFT", 0, 0)
	panel.rowA = rowA
	local half = math.floor((width - 4) / 2)
	local rowB = CreateFrame("Frame", nil, panel)
	rowB:SetSize(width, step)
	rowB:SetPoint("TOPLEFT", rowA, "BOTTOMLEFT", 0, 0)
	panel.collectBtn = UIStyle.CreateButton(rowB, "Item check: None", half, function()
		local at = 1
		for index, kind in ipairs(KINDS) do
			if kind == (panel.collect or false) then
				at = index
			end
		end
		local nextKind = KINDS[at % #KINDS + 1]
		panel.collect = nextKind or nil
		rules.sync(panel)
		changed()
	end)
	panel.collectBtn:SetPoint("LEFT", rowB, "LEFT", 0, 0)
	panel.recipeBtn = UIStyle.CreateButton(rowB, "Recipe check: Off", half, function()
		local record = panel.itemId and ns.filterDefaults.recipeFor(panel.itemId)
		if panel.recipe then
			panel.recipe = nil
		elseif record then
			panel.recipe = { spell = record.spell, skill = record.skill }
			if not ns.chipgrid.has(panel.professions:GetSelected(), record.profession) then
				panel.professions:SetSelected(ns.chipgrid.toggle(panel.professions:GetSelected(), record.profession))
			end
		end
		rules.sync(panel)
		changed()
	end)
	panel.recipeBtn:SetPoint("LEFT", panel.collectBtn, "RIGHT", 4, 0)
	panel.rowB = rowB
	rules.refreshSpecs(panel)
	rules.sync(panel)
end

-- The buttons and chips in focus order: the spec cycler, its visible chips, then collectible and recipe.
function rules.controls(panel)
	local controls = {}
	if panel.specClass:IsShown() then
		controls[#controls + 1] = panel.specClass
		local grid = panel.specGrids[panel.specClasses[panel.specClassIndex or 1]]
		for _, chip in ipairs(grid and grid.chips or {}) do
			controls[#controls + 1] = chip
		end
	end
	controls[#controls + 1] = panel.collectBtn
	if panel.recipeBtn:IsShown() then
		controls[#controls + 1] = panel.recipeBtn
	end
	return controls
end

function rules.setEditable(panel, value)
	panel.specClass:SetEnabled(value)
	panel.collectBtn:SetEnabled(value)
	panel.recipeBtn:SetEnabled(value)
	for _, grid in pairs(panel.specGrids) do
		for _, chip in ipairs(grid.chips) do
			chip:SetEnabled(value)
		end
	end
end

-- Pull the carried rules from a filter into the panel state and repaint the rows.
function rules.load(panel, filter, itemId)
	panel.itemId = itemId
	panel.recipe, panel.collect = filter and filter.recipe, filter and filter.collect
	rules.refreshSpecs(panel)
	rules.sync(panel)
end

function rules.resize(panel, width)
	panel.rulesWidth = width
	local half = math.floor((width - 4) / 2)
	panel.rowA:SetWidth(width)
	panel.rowB:SetWidth(width)
	panel.collectBtn:SetWidth(half)
	panel.recipeBtn:SetWidth(half)
	for _, grid in pairs(panel.specGrids) do
		grid:SetWidth(width - rules.SPEC_LABEL_WIDTH - 6)
	end
end
