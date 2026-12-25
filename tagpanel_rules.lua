-- tagpanel_rules.lua -- the single control row of the tag editor: the specialization
-- dropdown (shown only when the client lists specs), the collectible choice, and the recipe
-- switch (shown only for an item that teaches a recipe).

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local rules = {}
ns.tagpanelRules = rules

local specs = function()
	return ns.tagpanelSpecs
end

-- The collectible choice cycles None/Mount/Toy/Heirloom. A legacy "wear" filter still
-- loads (filter.normalize tolerates it) and keeps its label, but is never offered here.
local KINDS = { false, "mount", "toy", "heirloom" }
local KIND_LABEL = { [false] = "None", mount = "Mount", toy = "Toy", heirloom = "Heirloom", wear = "Wearable now" }

local function setText(button, text)
	UIStyle.SetButtonText(button, text)
end

local function hasKey(list, key)
	for _, value in ipairs(list or {}) do
		if value == key then
			return true
		end
	end
	return false
end

local function tokenForClass(className)
	for _, class in ipairs(ns.CLASSES or {}) do
		if class.name == className then
			return class.token
		end
	end
	return tostring(className or ""):upper()
end

local function selectedClasses(panel)
	return specs().classesOn(panel.specs:GetSelected())
end

local function checkedCount(panel)
	local total, single = 0, nil
	for _, class in ipairs(selectedClasses(panel)) do
		for _, name in ipairs(specs().checked(panel.specs:GetSelected(), class)) do
			total = total + 1
			single = name
		end
	end
	return total, single
end

function rules.defaultText(panel)
	local classes = selectedClasses(panel)
	if #classes == 0 then
		return "Select a class"
	end
	local total, single = checkedCount(panel)
	if total == 0 then
		return "All Specs"
	elseif total == 1 then
		return single
	end
	return total .. " Specs"
end

function rules.groups(panel)
	local out = {}
	for _, class in ipairs(selectedClasses(panel)) do
		local names = specs().catalogue(tokenForClass(class))
		if #names > 0 then
			local items = {}
			for _, name in ipairs(names) do
				items[#items + 1] = { key = class .. ":" .. name, label = name }
			end
			out[#out + 1] = { title = class, items = items }
		end
	end
	return out
end

-- Recompute dropdown visibility, enabled state and menu. Shown only when available().
function rules.refreshDrop(panel)
	local drop = panel.specDrop
	if not drop then
		return
	end
	local avail = specs().available()
	drop:SetShown(avail)
	if not avail then
		return
	end
	local hasClass = #selectedClasses(panel) > 0
	local editable = panel.editable ~= false
	drop:SetEnabled(editable and hasClass)
	drop:Refresh()
end

-- Position the single control row: dropdown, Item check, Recipe check in that order. The
-- dropdown and Recipe check each take one chip column; Item check takes the room the
-- visible one-column controls leave and sizes to its label through the shared fit path.
function rules.layout(panel)
	local row = panel.row
	if not row then
		return
	end
	local width = panel.rulesWidth or row:GetWidth() or 0
	local columnWidth = ns.chipgrid.columnWidth(width)
	local step = UIStyle.Size("target") + ns.chipgrid.GAP
	row:SetSize(width, step)
	local others = 0
	if panel.specDrop and panel.specDrop:IsShown() then
		others = others + 1
	end
	if panel.recipeBtn and panel.recipeBtn:IsShown() then
		others = others + 1
	end
	local room = math.max(columnWidth, width - others * (columnWidth + ns.chipgrid.GAP))
	local itemWidth = columnWidth
	if panel.collectBtn then
		itemWidth = UIStyle.FitButton(panel.collectBtn, columnWidth, room)
	end
	local x = 0
	local function place(control, controlWidth)
		control:SetWidth(controlWidth)
		control:ClearAllPoints()
		control:SetPoint("TOPLEFT", row, "TOPLEFT", x, 0)
		x = x + controlWidth + ns.chipgrid.GAP
	end
	if panel.specDrop and panel.specDrop:IsShown() then
		place(panel.specDrop, columnWidth)
	end
	if panel.collectBtn then
		place(panel.collectBtn, itemWidth)
	end
	if panel.recipeBtn and panel.recipeBtn:IsShown() then
		place(panel.recipeBtn, columnWidth)
	end
end

-- Refresh the text and visibility of the collectible and recipe controls from the panel state.
-- Labels go through the shared fit path (UIStyle.SetButtonText), never raw label:SetText,
-- so a longer label re-sizes its button instead of leaving it.
function rules.sync(panel)
	setText(panel.collectBtn, "Item check: " .. KIND_LABEL[panel.collect or false])
	local record = panel.itemId and ns.filterDefaults.recipeFor(panel.itemId)
	panel.recipeBtn:SetShown(record ~= nil)
	setText(panel.recipeBtn, "Recipe check: " .. (panel.recipe and "On" or "Off"))
end

function rules.attach(panel, width, changed)
	panel.rulesWidth, panel.rulesChanged = width, changed
	panel.editable = true
	local step = UIStyle.Size("target") + ns.chipgrid.GAP
	local row = CreateFrame("Frame", nil, panel)
	row:SetSize(width, step)
	row:SetPoint("TOPLEFT", panel.professions, "BOTTOMLEFT", 0, -4)
	panel.row = row
	panel.specDrop = UIStyle.CreateCheckDropdown(row, ns.chipgrid.columnWidth(width), {
		groups = function()
			return rules.groups(panel)
		end,
		isChecked = function(key)
			return hasKey(panel.specs:GetSelected(), key)
		end,
		onToggle = function(key)
			local class, spec = tostring(key):match("^([^:]+):(.+)$")
			if not class or not spec then
				return
			end
			local nextKeys = specs().toggleSpec(panel.specs:GetSelected(), class, spec)
			panel.specs:SetSelected(nextKeys)
			panel.rulesChanged()
			rules.refreshDrop(panel)
			rules.layout(panel)
		end,
		defaultText = function()
			return rules.defaultText(panel)
		end,
	})
	panel.specDrop:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0)
	panel.collectBtn = UIStyle.CreateButton(row, "Item check: None", ns.chipgrid.columnWidth(width), function()
		local at = 1
		for index, kind in ipairs(KINDS) do
			if kind == (panel.collect or false) then
				at = index
			end
		end
		local nextKind = KINDS[at % #KINDS + 1]
		panel.collect = nextKind or nil
		rules.sync(panel)
		rules.layout(panel)
		changed()
	end)
	panel.recipeBtn = UIStyle.CreateButton(row, "Recipe check: Off", ns.chipgrid.columnWidth(width), function()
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
		rules.layout(panel)
		changed()
	end)
	rules.sync(panel)
	rules.refreshDrop(panel)
	rules.layout(panel)
end

-- The buttons in focus order: the spec dropdown when shown, then collectible and recipe.
function rules.controls(panel)
	local controls = {}
	if panel.specDrop and panel.specDrop:IsShown() then
		controls[#controls + 1] = panel.specDrop
	end
	controls[#controls + 1] = panel.collectBtn
	if panel.recipeBtn and panel.recipeBtn:IsShown() then
		controls[#controls + 1] = panel.recipeBtn
	end
	return controls
end

function rules.setEditable(panel, value)
	panel.editable = value and true or false
	if panel.specDrop then
		local hasClass = #selectedClasses(panel) > 0
		panel.specDrop:SetEnabled(value and hasClass)
	end
	panel.collectBtn:SetEnabled(value)
	panel.recipeBtn:SetEnabled(value)
end

function rules.onClassChange(panel)
	rules.refreshDrop(panel)
	rules.layout(panel)
end

-- Pull the carried rules from a filter into the panel state and repaint the row.
function rules.load(panel, filter, itemId)
	panel.itemId = itemId
	panel.recipe, panel.collect = filter and filter.recipe, filter and filter.collect
	rules.sync(panel)
	rules.refreshDrop(panel)
	rules.layout(panel)
end

function rules.resize(panel, width)
	panel.rulesWidth = width
	rules.sync(panel)
	rules.refreshDrop(panel)
	rules.layout(panel)
end
