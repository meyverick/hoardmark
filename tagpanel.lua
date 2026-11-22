-- tagpanel.lua -- the eligibility editor shared by the Create and Config tabs: class chips (Specs
-- tier tags), profession chips, a 42-character Loot Note and a one-line summary of what is tagged.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local tagpanel = {}
ns.tagpanel = tagpanel

-- The summary line right of the Class:Spec heading.
local KIND_LABEL = { mount = "Mount", toy = "Toy", heirloom = "Heirloom", wear = "Wearable now" }
function tagpanel.summary(f)
	f = f or {}
	if ns.filter.isEmpty(f) then
		return "Open to everyone: Greed is off"
	end
	local names = ns.filter.specNames(f.specs)
	local shown = {}
	for index = 1, math.min(#names, 3) do
		shown[index] = names[index]
	end
	if #names > 3 then
		shown[#shown + 1] = "+" .. (#names - 3)
	end
	local text = "Classes: "
		.. (#shown > 0 and table.concat(shown, ", ") or "Any")
		.. "   Professions: "
		.. ns.chipgrid.summary(f.professions or {}, "None")
	if f.collect then
		text = text .. "   Item check: " .. (KIND_LABEL[f.collect] or f.collect)
	end
	return text
end

-- Two 3x3 chip grids, one control row on the chip grid, two compact headings, and one note row.
-- The panel bottom equals the note field's bottom exactly.
function tagpanel.height(rows)
	rows = rows or 3
	local step = UIStyle.Size("target") + ns.chipgrid.GAP
	local heading, label = 14, 10
	local gapTop, gapMid, rowGap, noteGap = 4, 2, 4, 4
	local grid = rows * step - ns.chipgrid.GAP
	return heading + grid + gapTop + label + gapMid + grid + rowGap + step + noteGap + UIStyle.Size("target")
end

function tagpanel.create(parent, width, opts)
	opts = opts or {}
	local panel = CreateFrame("Frame", nil, parent)
	panel:SetWidth(width)
	local function changed()
		panel.summary:SetText(tagpanel.summary(panel:GetFilter()))
		if panel.ready and opts.onChange then
			opts.onChange(panel)
		end
	end
	panel.specLabel = UIStyle.Text(panel, "small", "voice")
	panel.specLabel:SetText("Class:Spec")
	panel.specLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
	panel.summary = UIStyle.Text(panel, "small", "dim")
	panel.summary:SetPoint("TOPLEFT", panel.specLabel, "TOPRIGHT", 8, 0)
	panel.summary:SetPoint("TOPRIGHT", panel, "TOPRIGHT", 0, 0)
	panel.summary:SetJustifyH("RIGHT")
	panel.summary:SetWordWrap(false)
	panel.specs = ns.chipgrid.create(panel, ns.chipgrid.classEntries(), {
		width = width,
		rows = opts.rows or 3,
		isOn = ns.tagpanelSpecs.classIsOn,
		toggle = ns.tagpanelSpecs.toggleClass,
		onToggle = function()
			changed()
			if panel.specDrop then
				ns.tagpanelRules.onClassChange(panel)
			end
		end,
	})
	panel.specs:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, -14)
	panel.profLabel = UIStyle.Text(panel, "small", "voice")
	panel.profLabel:SetText("Professions")
	panel.profLabel:SetPoint("TOPLEFT", panel.specs, "BOTTOMLEFT", 0, -4)
	panel.professions = ns.chipgrid.create(
		panel,
		ns.chipgrid.professionEntries(),
		{ width = width, rows = opts.rows or 3, onToggle = changed }
	)
	panel.professions:SetPoint("TOPLEFT", panel.profLabel, "BOTTOMLEFT", 0, -2)
	ns.tagpanelRules.attach(panel, width, changed)
	panel.noteLabel = UIStyle.Text(panel, "small", "voice")
	panel.noteLabel:SetText("Loot Note (42)")
	panel.noteLabel:SetPoint("TOPLEFT", panel.row, "BOTTOMLEFT", 0, -4)
	-- keyboard-task: optional 42-character loot or saved template note
	panel.note = UIStyle.CreateTextField(panel, width - 104, {
		placeholder = "Optional note (max 42)",
		maxBytes = ns.templates.NOTE_MAX,
		onChange = function()
			if panel.ready and opts.onChange then
				opts.onChange(panel)
			end
		end,
	})
	panel.note:SetPoint("TOPLEFT", panel.row, "BOTTOMLEFT", 104, -4)
	-- The full filter: the chips plus the recipe and collectible rules the panel carries. A recipe
	-- rule without a profession is dropped, since it only narrows the profession rule.
	function panel:GetFilter()
		local raw = {
			specs = self.specs:GetSelected(),
			professions = self.professions:GetSelected(),
			recipe = self.recipe,
			collect = self.collect,
		}
		return ns.filter.normalize(raw)
			or ns.filter.normalize({ specs = raw.specs, professions = raw.professions, collect = raw.collect })
			or ns.filter.empty()
	end
	function panel:GetNote()
		return self.note:GetText() or ""
	end
	function panel:Set(filter, note, itemId)
		self.specs:SetSelected(filter and filter.specs)
		self.professions:SetSelected(filter and filter.professions)
		ns.tagpanelRules.load(self, filter, itemId)
		self.note:SetText(note or "")
		self.summary:SetText(tagpanel.summary(self:GetFilter()))
	end
	function panel:SetEditable(value)
		for _, grid in ipairs({ self.specs, self.professions }) do
			for _, chip in ipairs(grid.chips) do
				chip:SetEnabled(value)
			end
		end
		ns.tagpanelRules.setEditable(self, value)
		self.note:SetEnabled(value)
		if not value and self.note:HasFocus() then
			self.note:ClearFocus()
		end
	end
	function panel:Resize(newWidth)
		self:SetWidth(newWidth)
		self.specs:SetWidth(newWidth)
		self.professions:SetWidth(newWidth)
		ns.tagpanelRules.resize(self, newWidth)
		self.note:SetWidth(math.max(120, newWidth - 104))
	end
	UIStyle.Register(panel, function(self)
		self:SetHeight(tagpanel.height(opts.rows))
	end)
	panel:Set({}, "")
	panel.ready = true
	return panel
end

-- Controls in visual focus order: class chips, profession chips, the dropdown when shown,
-- Item check, Recipe check when shown, then the note field (PAD1 opens keyboard).
function tagpanel.controls(panel)
	local controls = {}
	for _, chip in ipairs(panel.specs.chips) do
		controls[#controls + 1] = chip
	end
	for _, chip in ipairs(panel.professions.chips) do
		controls[#controls + 1] = chip
	end
	for _, control in ipairs(ns.tagpanelRules.controls(panel)) do
		controls[#controls + 1] = control
	end
	controls[#controls + 1] = panel.note
	return controls
end
