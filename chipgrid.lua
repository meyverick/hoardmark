-- chipgrid.lua -- toggle chips in a wrapped bronze-plate grid. Class chips write `Class:All` spec
-- tags; profession chips write profession names. Layout, toggle, and summary helpers are pure.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local chipgrid = { COLUMNS = 3, GAP = 4 }
ns.chipgrid = chipgrid

local CLASS_META = {
	DRUID = { token = "DRUID", name = "Druid" },
	HUNTER = { token = "HUNTER", name = "Hunter" },
	MAGE = { token = "MAGE", name = "Mage" },
	PALADIN = { token = "PALADIN", name = "Paladin" },
	PRIEST = { token = "PRIEST", name = "Priest" },
	ROGUE = { token = "ROGUE", name = "Rogue" },
	SHAMAN = { token = "SHAMAN", name = "Shaman" },
	WARLOCK = { token = "WARLOCK", name = "Warlock" },
	WARRIOR = { token = "WARRIOR", name = "Warrior" },
}

ns.CLASSES = {
	CLASS_META.WARRIOR,
	CLASS_META.PALADIN,
	CLASS_META.PRIEST,
	CLASS_META.SHAMAN,
	CLASS_META.DRUID,
	CLASS_META.ROGUE,
	CLASS_META.MAGE,
	CLASS_META.WARLOCK,
	CLASS_META.HUNTER,
}

function chipgrid.cell(index, columns)
	return (index - 1) % columns, math.floor((index - 1) / columns)
end

function chipgrid.rows(count, columns)
	return math.ceil(count / columns)
end

function chipgrid.toggle(list, key)
	local out, found = {}, false
	for _, value in ipairs(list) do
		if value == key then
			found = true
		else
			out[#out + 1] = value
		end
	end
	if not found then
		out[#out + 1] = key
	end
	table.sort(out)
	return out
end

function chipgrid.has(list, key)
	for _, value in ipairs(list) do
		if value == key then
			return true
		end
	end
	return false
end

function chipgrid.summary(list, empty, limit)
	if #list == 0 then
		return empty
	end
	limit = limit or 3
	local names = {}
	for index, key in ipairs(list) do
		if index > limit then
			names[#names + 1] = "+" .. (#list - limit)
			break
		end
		names[#names + 1] = key:match("^([^:]+)") or key
	end
	return table.concat(names, ", ")
end

function chipgrid.columnWidth(width)
	return math.max(72, math.floor((width - chipgrid.GAP * (chipgrid.COLUMNS - 1)) / chipgrid.COLUMNS))
end

function chipgrid.create(parent, entries, opts)
	local grid = CreateFrame("Frame", nil, parent)
	grid.chips, grid.selected, grid.offset = {}, {}, 0
	grid.visibleRows, grid.width = opts.rows or 3, opts.width
	grid.isOn = opts.isOn or chipgrid.has
	grid.toggle = opts.toggle or chipgrid.toggle
	for index, entry in ipairs(entries) do
		local button = UIStyle.CreateButton(grid, entry.label, 80, function()
			grid.selected = grid.toggle(grid.selected, entry.key)
			grid:Paint()
			if opts.onToggle then
				opts.onToggle(entry.key, grid.selected)
			end
		end)
		button.band = UIStyle.Mark(button, "ARTWORK", "goldHighlight", 1, 2)
		button.band:SetSize(3, 16)
		button.band:SetPoint("LEFT", button, "LEFT", 3, 0)
		button.band:Hide()
		local lbl = (button.GetFontString and button:GetFontString()) or button.Text or button.label
		button.label = lbl
		if entry.atlas and _G.C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(entry.atlas) then
			button.icon = button:CreateTexture(nil, "ARTWORK")
			button.icon:SetSize(16, 16)
			button.icon:SetAtlas(entry.atlas, false)
			button.icon:SetPoint("LEFT", button, "LEFT", 8, 0)
			if lbl and lbl.ClearAllPoints then
				lbl:ClearAllPoints()
				lbl:SetPoint("LEFT", button.icon, "RIGHT", 4, 0)
				lbl:SetPoint("RIGHT", button, "RIGHT", -4, 0)
				lbl:SetJustifyH("LEFT")
				lbl:SetWordWrap(false)
			end
		elseif lbl and lbl.ClearAllPoints then
			lbl:ClearAllPoints()
			lbl:SetPoint("LEFT", button, "LEFT", 8, 0)
			lbl:SetPoint("RIGHT", button, "RIGHT", -4, 0)
			lbl:SetJustifyH("CENTER")
			lbl:SetWordWrap(false)
		end
		button.key = entry.key
		button.labelText = entry.label
		grid.chips[index] = button
		grid[entry.key] = button
		grid[entry.label] = button
	end
	function grid:SetWidth(width)
		self.width = width
		self:Paint()
	end
	function grid:Paint()
		local step = UIStyle.Size("target") + chipgrid.GAP
		local chipWidth = chipgrid.columnWidth(self.width)
		for index, button in ipairs(self.chips) do
			local column, row = chipgrid.cell(index, chipgrid.COLUMNS)
			local visible = row >= self.offset and row < self.offset + self.visibleRows
			button:SetShown(visible)
			button:SetWidth(chipWidth)
			button:ClearAllPoints()
			button:SetPoint(
				"TOPLEFT",
				self,
				"TOPLEFT",
				column * (chipWidth + chipgrid.GAP),
				-(row - self.offset) * step
			)
			local on = self.isOn(self.selected, button.key)
			button.band:SetShown(on)
			if button.label then
				button.label:SetText(on and ("[x] " .. button.labelText) or button.labelText)
			end
			button:SetAlpha(on and 1 or 0.72)
		end
		self:SetSize(self.width, self.visibleRows * step - chipgrid.GAP)
	end
	function grid:SetSelected(list)
		self.selected = {}
		for _, key in ipairs(list or {}) do
			self.selected[#self.selected + 1] = key
		end
		table.sort(self.selected)
		self:Paint()
	end
	function grid:GetSelected()
		return self.selected
	end
	grid:Paint()
	return grid
end

function chipgrid.classEntries()
	local entries, seen = {}, {}
	local order = type(_G.CLASS_SORT_ORDER) == "table" and _G.CLASS_SORT_ORDER or nil
	if order then
		for _, token in ipairs(order) do
			local meta = CLASS_META[token]
			if meta and not seen[token] then
				seen[token] = true
				entries[#entries + 1] = {
					key = meta.name .. ":All",
					label = meta.name,
					atlas = "groupfinder-icon-class-" .. string.lower(meta.token),
				}
			end
		end
	end
	for _, class in ipairs(ns.CLASSES) do
		if not seen[class.token] then
			seen[class.token] = true
			entries[#entries + 1] = {
				key = class.name .. ":All",
				label = class.name,
				atlas = "groupfinder-icon-class-" .. string.lower(class.token),
			}
		end
	end
	return entries
end

function chipgrid.professionEntries()
	local entries = {}
	for _, name in ipairs(ns.PROFESSIONS) do
		entries[#entries + 1] = { key = name, label = name }
	end
	return entries
end
