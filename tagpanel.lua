-- tagpanel.lua -- the eligibility editor shared by the Create and Config tabs: class chips (Specs
-- tier tags), profession chips, a 42-character Loot Note and a one-line summary of what is tagged.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local tagpanel = {}
ns.tagpanel = tagpanel

-- The summary line right of the Class:Spec heading.
function tagpanel.summary(tags)
	return "Specs: "
		.. ns.chipgrid.summary(tags.specs or {}, "All Specs")
		.. "   Prof: "
		.. ns.chipgrid.summary(tags.professions or {}, "none")
end

-- Two 3x3 chip grids, two compact headings, and one CreateTextField row.
function tagpanel.height(rows)
	rows = rows or 3
	local step = UIStyle.Size("target") + ns.chipgrid.GAP
	return 2 * (rows * step - ns.chipgrid.GAP) + 32 + UIStyle.Size("target") + 4
end

function tagpanel.create(parent, width, opts)
	opts = opts or {}
	local panel = CreateFrame("Frame", nil, parent)
	panel:SetWidth(width)
	local function changed()
		panel.summary:SetText(tagpanel.summary(panel:GetTags()))
		if panel.ready and opts.onChange then
			opts.onChange(panel)
		end
	end
	panel.specLabel = UIStyle.Text(panel, "small", "voice")
	panel.specLabel:SetText("Class:Spec")
	panel.specLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
	panel.summary = UIStyle.Text(panel, "small", "dim")
	panel.summary:SetPoint("LEFT", panel.specLabel, "RIGHT", 8, 0)
	panel.summary:SetPoint("RIGHT", panel, "RIGHT", 0, 0)
	panel.summary:SetJustifyH("RIGHT")
	panel.summary:SetWordWrap(false)
	panel.specs = ns.chipgrid.create(
		panel,
		ns.chipgrid.classEntries(),
		{ width = width, rows = opts.rows or 3, onToggle = changed }
	)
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
	panel.noteLabel = UIStyle.Text(panel, "small", "voice")
	panel.noteLabel:SetText("Loot Note (42)")
	panel.noteLabel:SetPoint("TOPLEFT", panel.professions, "BOTTOMLEFT", 0, -10)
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
	panel.note:SetPoint("TOPLEFT", panel.professions, "BOTTOMLEFT", 104, -4)
	function panel:GetTags()
		return { specs = self.specs:GetSelected(), professions = self.professions:GetSelected() }
	end
	function panel:GetNote()
		return self.note:GetText() or ""
	end
	function panel:Set(tags, note)
		self.specs:SetSelected(tags and tags.specs)
		self.professions:SetSelected(tags and tags.professions)
		self.note:SetText(note or "")
		self.summary:SetText(tagpanel.summary(self:GetTags()))
	end
	function panel:SetEditable(value)
		for _, grid in ipairs({ self.specs, self.professions }) do
			for _, chip in ipairs(grid.chips) do
				chip:SetEnabled(value)
			end
		end
		self.note:SetEnabled(value)
		if not value and self.note:HasFocus() then
			self.note:ClearFocus()
		end
	end
	function panel:Resize(newWidth)
		self:SetWidth(newWidth)
		self.specs:SetWidth(newWidth)
		self.professions:SetWidth(newWidth)
		self.note:SetWidth(math.max(120, newWidth - 104))
	end
	UIStyle.Register(panel, function(self)
		self:SetHeight(tagpanel.height(opts.rows))
	end)
	panel:Set({}, "")
	panel.ready = true
	return panel
end

-- Controls in focus order: class chips, profession chips, then the text field (PAD1 opens keyboard).
function tagpanel.controls(panel)
	local controls = {}
	for _, chip in ipairs(panel.specs.chips) do
		controls[#controls + 1] = chip
	end
	for _, chip in ipairs(panel.professions.chips) do
		controls[#controls + 1] = chip
	end
	controls[#controls + 1] = panel.note
	return controls
end
