-- ui-blizzard-controls-template.lua -- engine part 8 of 11: blizzard_controls.lua, copy as blizzard_controls.lua after widgets_more.lua

local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle
local Size = UIStyle.Size

---@param parent table
---@param text? string
---@param width number
---@param onClick? fun(btn: table, ...)
---@param opts? { combat?: boolean, silent?: boolean }
---@return table button
function UIStyle.CreateRedButton(parent, text, width, onClick, opts)
	opts = opts or {}
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width, math.max(Size("target"), 28))
	button:SetText(text or "")
	UIStyle.AttachHoverGlow(button, opts)
	UIStyle.Interactive(button, function(self, hot)
		if self.hoverGlow then
			self.hoverGlow:SetMult(self:IsEnabled() and hot or 0)
		end
	end)
	local fs = button.GetFontString and button:GetFontString() or nil
	UIStyle.Pressable(button, fs)
	local handler = function(self, ...)
		if not opts.silent then
			UIStyle.Play("click")
		end
		if onClick then
			onClick(self, ...)
		end
	end
	button:SetScript("OnClick", opts.combat and handler or UIStyle.Guard(handler))
	return button
end

---@param parent table
---@param width number
---@param opts? { defaultText?: string, tag?: string, choices?: { key: any, label: string }[], getSelected?: fun(): any, onSelect?: fun(key: any) }
---@return table dropdown
function UIStyle.CreateDropdown(parent, width, opts)
	opts = opts or {}
	local dd = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	dd.menuToggle = true -- the focus manager opens a dropdown through SetMenuOpen, not Click
	dd:SetSize(width, math.max(Size("target"), 28))
	if dd.SetDefaultText and opts.defaultText then
		dd:SetDefaultText(opts.defaultText)
	end
	UIStyle.AttachHoverGlow(dd, opts)
	UIStyle.Interactive(dd, function(self, hot)
		if self.hoverGlow then
			self.hoverGlow:SetMult(self:IsEnabled() and hot or 0)
		end
	end)
	local choices = opts.choices or {}
	local function applyChoice(key)
		if opts.onSelect then
			opts.onSelect(key)
		end
		if dd.GenerateMenu then
			dd:GenerateMenu()
		end
		UIStyle.Play("click")
	end
	if dd.SetupMenu then
		dd:SetupMenu(function(_, rootDescription)
			if opts.tag and rootDescription.SetTag then
				rootDescription:SetTag(opts.tag)
			end
			for _, choice in ipairs(choices) do
				rootDescription:CreateRadio(choice.label, function(v)
					return opts.getSelected and opts.getSelected() == v
				end, function(v)
					applyChoice(v)
				end, choice.key)
			end
		end)
	end
	function dd:SelectKey(key)
		applyChoice(key)
	end
	return dd
end

---@param parent table
---@param width number
---@param opts? { defaultText?: fun(): string, tag?: string, groups?: fun(): table[], isChecked?: fun(key: any): boolean, onToggle?: fun(key: any) }
---@return table dropdown
function UIStyle.CreateCheckDropdown(parent, width, opts)
	opts = opts or {}
	local dd = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	dd.menuToggle = true -- the focus manager opens a dropdown through SetMenuOpen, not Click
	dd:SetSize(width, math.max(Size("target"), 28))
	UIStyle.AttachHoverGlow(dd, opts)
	UIStyle.Interactive(dd, function(self, hot)
		if self.hoverGlow then
			self.hoverGlow:SetMult(self:IsEnabled() and hot or 0)
		end
	end)
	local function currentText()
		if opts.defaultText then
			return opts.defaultText() or ""
		end
		return ""
	end
	-- The label is ours alone: OverrideText paints it at once and stops selection text from replacing it
	-- (SetDefaultText keeps showing a text an earlier selection update already set, MenuTemplates.lua:783).
	local function paintText()
		local text = currentText()
		if dd.OverrideText then
			dd:OverrideText(text)
		elseif dd.SetDefaultText then
			dd:SetDefaultText(text)
		end
	end
	local function applyToggle(key)
		if opts.onToggle then
			opts.onToggle(key)
		end
		dd:Refresh()
		UIStyle.Play("click")
	end
	local guardedToggle = UIStyle.Guard(function(key)
		applyToggle(key)
	end)
	if dd.SetupMenu then
		dd:SetupMenu(function(_, rootDescription)
			if opts.tag and rootDescription.SetTag then
				rootDescription:SetTag(opts.tag)
			end
			for _, group in ipairs(opts.groups and opts.groups() or {}) do
				if rootDescription.CreateTitle then
					rootDescription:CreateTitle(group.title)
				end
				for _, item in ipairs(group.items or {}) do
					local box = rootDescription:CreateCheckbox(item.label, function(data)
						return opts.isChecked and opts.isChecked(data or item.key)
					end, function(data)
						guardedToggle(data or item.key)
					end, item.key)
					if box and box.SetSelectionIgnored then
						box:SetSelectionIgnored()
					end
				end
			end
		end)
	end
	paintText()
	-- Repaint the label; rebuild the menu only while it is closed. An open menu keeps its frames and its
	-- checkboxes re-read their state through the Refresh response (a closed menu is rebuilt on open and
	-- here, so its groups follow the class chips).
	function dd:Refresh()
		paintText()
		if self.GenerateMenu and not (self.IsMenuOpen and self:IsMenuOpen()) then
			self:GenerateMenu()
		end
	end
	return dd
end
