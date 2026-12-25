-- ui-controls-template.lua -- engine part 4 of 6: controls.lua, copy as controls.lua after chrome.lua
local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle
local D = UIStyle.DRAWN

local CHECK_TEX = "Interface\\Buttons\\UI-CheckBox-Check"
local ROCK_TEX = "Interface\\FrameGeneral\\UI-Background-Rock"

local PLATE_STATES = {
	idle = "common-dropdown-c-button",
	hover = "common-dropdown-c-button-hover-1",
	pressed = "common-dropdown-c-button-pressed-1",
	pressedHover = "common-dropdown-c-button-pressedhover-1",
	open = "common-dropdown-c-button-open",
	disabled = "common-dropdown-c-button-disabled",
}

local function paintFace(btn)
	if not btn.fFace then
		return
	end
	local atlas
	if not btn:IsEnabled() then
		atlas = PLATE_STATES.disabled
	elseif btn.fDown and btn.fOver then
		atlas = PLATE_STATES.pressedHover
	elseif btn.fDown then
		atlas = PLATE_STATES.pressed
	elseif btn.fOver then
		atlas = PLATE_STATES.hover
	elseif btn.fSelected then
		atlas = PLATE_STATES.open
	else
		atlas = PLATE_STATES.idle
	end
	btn.fFace:SetAtlas(atlas)
end

-- Apply FlareUI bronze plate button chrome (common-dropdown-c-button* with instant state changes).
---@param btn table
function UIStyle.GreyFace(btn)
	local face = btn:CreateTexture(nil, "BACKGROUND", nil, 2)
	face:SetPoint("TOPLEFT", -7, 7)
	face:SetPoint("BOTTOMRIGHT", 7, -7)
	btn.fFace = face
	btn:HookScript("OnEnter", function(self)
		self.fOver = true
		paintFace(self)
	end)
	btn:HookScript("OnLeave", function(self)
		self.fOver = nil
		paintFace(self)
	end)
	btn:HookScript("OnMouseDown", function(self)
		if self:IsEnabled() then
			self.fDown = true
			paintFace(self)
		end
	end)
	btn:HookScript("OnMouseUp", function(self)
		self.fDown = nil
		paintFace(self)
	end)
	btn:HookScript("OnEnable", paintFace)
	btn:HookScript("OnDisable", function(self)
		self.fDown, self.fOver = nil, nil
		paintFace(self)
	end)
	btn:HookScript("OnShow", paintFace)
	paintFace(btn)
end

-- Selectable bronze plate tab button (mode plates & page sub-tabs).
---@param parent table
---@param label string
---@param opts? { role?: string, height?: number, width?: number, onClick?: fun(btn: table), combat?: boolean }
---@return table plate
function UIStyle.CreatePlate(parent, label, opts)
	opts = opts or {}
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(opts.width or 96, opts.height or 28)
	UIStyle.GreyFace(b)
	b.Text = UIStyle.Text(b, opts.role or "small", "CENTER")
	b.Text:SetPoint("LEFT", 8, 0)
	b.Text:SetPoint("RIGHT", -8, 0)
	if b.Text.SetWordWrap then
		b.Text:SetWordWrap(false)
	end
	b.Text:SetText(label or "")
	local function updateColor(self)
		if not self:IsEnabled() then
			self.Text:SetTextColor(UIStyle.Color("disabled"))
		elseif self.fSelected or self.fOver then
			self.Text:SetTextColor(UIStyle.Color("text"))
		else
			self.Text:SetTextColor(UIStyle.Color("titleYellow"))
		end
	end
	function b:SetSelected(selected)
		self.isSelected = selected == true
		self.fSelected = self.isSelected
		paintFace(self)
		updateColor(self)
	end
	b:HookScript("OnEnter", updateColor)
	b:HookScript("OnLeave", updateColor)
	b:HookScript("OnEnable", updateColor)
	b:HookScript("OnDisable", updateColor)
	if opts.onClick then
		local handler = function(self)
			UIStyle.Play("tab")
			opts.onClick(self)
		end
		b:SetScript("OnClick", opts.combat and handler or UIStyle.Guard(handler))
	end
	b:SetSelected(false)
	return b
end

---@param button table
---@param minWidth? number
---@param maxWidth? number
---@return number
function UIStyle.ButtonWidthForText(button, minWidth, maxWidth)
	local fs = (button.GetFontString and button:GetFontString()) or button.Text or button.label
	local strW = 0
	if fs then
		if fs.GetUnboundedStringWidth then
			strW = fs:GetUnboundedStringWidth() or 0
		end
		if strW == 0 and fs.GetStringWidth then
			strW = fs:GetStringWidth() or 0
		end
	end
	if strW == 0 and button.GetTextWidth then
		strW = button:GetTextWidth() or 0
	end
	local needed = math.max(minWidth or 80, math.ceil(strW) + 32)
	if maxWidth then
		return math.min(needed, maxWidth)
	end
	return needed
end

---@param button table
---@param minWidth? number
---@param maxWidth? number
---@return number
function UIStyle.FitButton(button, minWidth, maxWidth)
	local w = UIStyle.ButtonWidthForText(button, minWidth, maxWidth)
	button:SetWidth(w)
	local label = (button.GetFontString and button:GetFontString()) or button.Text or button.label
	if label then
		UIStyle.FitText(label, math.max(12, w - 12), 1)
	end
	return w
end

---@param button table
---@param text string
function UIStyle.SetButtonText(button, text)
	button:SetText(text)
	local label = (button.GetFontString and button:GetFontString()) or button.Text or button.label
	if label then
		UIStyle.FitText(label, math.max(12, (button:GetWidth() or 80) - 12), 1)
	end
end

-- Skin a standard UIPanelButtonTemplate with FlareUI bronze plate chrome and FitText scaling.
---@param b table
---@return table button
function UIStyle.SkinButton(b)
	if b.GetRegions then
		for _, r in ipairs({ b:GetRegions() }) do
			if r.IsObjectType and r:IsObjectType("Texture") then
				r:SetAlpha(0)
			end
		end
	end
	if type(b.NineSlice) == "table" and b.NineSlice.Hide then
		b.NineSlice:Hide()
	end
	if b.SetHighlightTexture then
		b:SetHighlightTexture(b:CreateTexture())
	end
	UIStyle.GreyFace(b)
	if b.isPrimary and not b.primaryEdge then
		local edge = UIStyle.ThinEdge(b)
		edge:SetBackdropBorderColor(UIStyle.Color("goldHighlight"))
		b.primaryEdge = edge
	end
	if not b.label and b.GetFontString then
		b.label = b:GetFontString()
	end
	local function updateLabelColor(self)
		if self.primaryEdge then
			self.primaryEdge:SetShown(self:IsEnabled())
		end
		local fs = (self.GetFontString and self:GetFontString()) or self.Text or self.label
		if not fs then
			return
		end
		if not self:IsEnabled() then
			fs:SetTextColor(UIStyle.Color("disabled"))
		elseif self.isDanger and not (self.fOver or self.fSelected) then
			fs:SetTextColor(UIStyle.Color("bad"))
		elseif self.fOver or self.fSelected then
			fs:SetTextColor(UIStyle.Color("text"))
		else
			fs:SetTextColor(UIStyle.Color("titleYellow"))
		end
	end
	local function fitFontAndLabel(self)
		local small = (self:GetHeight() or 22) <= 22.5
		if self.SetNormalFontObject then
			self:SetNormalFontObject(small and UIStyle.ROLES.goldSmall or UIStyle.ROLES.gold)
		end
		if self.SetHighlightFontObject then
			self:SetHighlightFontObject(small and UIStyle.ROLES.small or UIStyle.ROLES.body)
		end
		if self.SetDisabledFontObject then
			self:SetDisabledFontObject(small and UIStyle.ROLES.disableSmall or UIStyle.ROLES.disable)
		end
		local label = (self.GetFontString and self:GetFontString()) or self.Text or self.label
		if label then
			UIStyle.FitText(label, math.max(12, (self:GetWidth() or 80) - 12), 1)
		end
		updateLabelColor(self)
	end
	if _G.hooksecurefunc and b.SetText then
		hooksecurefunc(b, "SetText", fitFontAndLabel)
	end
	b:HookScript("OnSizeChanged", fitFontAndLabel)
	b:HookScript("OnEnter", updateLabelColor)
	b:HookScript("OnLeave", updateLabelColor)
	b:HookScript("OnEnable", updateLabelColor)
	b:HookScript("OnDisable", updateLabelColor)
	fitFontAndLabel(b)
	return b
end

---@param parent table
---@param text string
---@param width number
---@param onClick? fun(btn: table, ...)
---@param opts? { height?: number, combat?: boolean, silent?: boolean, primary?: boolean, danger?: boolean, minWidth?: number, maxWidth?: number }
---@return table button
function UIStyle.CreateButton(parent, text, width, onClick, opts)
	opts = opts or {}
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width or 120, opts.height or 22)
	button.isPrimary = opts.primary == true
	button.isDanger = opts.danger == true
	UIStyle.SkinButton(button)
	button:SetText(text or "")
	if opts.minWidth then
		UIStyle.FitButton(button, opts.minWidth, opts.maxWidth)
	end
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

-- Compact 30x29 FlareUI checkbox using Blizzard's shipped checkbox-minimal / checkmark-minimal atlases.
---@param parent table
---@param opts? { checked?: boolean, onChange?: fun(checked: boolean, self: table), combat?: boolean }
---@return table switch
function UIStyle.CreateSwitch(parent, opts)
	opts = opts or {}
	local s = CreateFrame("CheckButton", nil, parent)
	s:SetSize(30, 29)
	if s.SetNormalAtlas then
		s:SetNormalAtlas("checkbox-minimal")
		s:SetPushedAtlas("checkbox-minimal")
	end
	local tick = s:CreateTexture(nil, "ARTWORK")
	if tick.SetAtlas then
		tick:SetAtlas("checkmark-minimal", true)
	end
	tick:SetPoint("CENTER")
	if s.SetCheckedTexture then
		s:SetCheckedTexture(tick)
	end
	local greyTick = s:CreateTexture(nil, "ARTWORK")
	if greyTick.SetAtlas then
		greyTick:SetAtlas("checkmark-minimal-disabled", true)
	end
	greyTick:SetPoint("CENTER")
	if s.SetDisabledCheckedTexture then
		s:SetDisabledCheckedTexture(greyTick)
	end
	if s.SetMotionScriptsWhileDisabled then
		s:SetMotionScriptsWhileDisabled(true)
	end
	s:SetScript("OnDisable", function(self)
		self:SetAlpha(D.disabledAlpha)
	end)
	s:SetScript("OnEnable", function(self)
		self:SetAlpha(1)
	end)
	s:SetChecked(opts.checked == true)
	local clickHandler = function(self)
		local on = self:GetChecked() and true or false
		UIStyle.Play(on and "checkOn" or "checkOff")
		if opts.onChange then
			opts.onChange(on, self)
		end
	end
	s:SetScript("OnClick", function(self)
		if not opts.combat and UIStyle.Locked() then
			self:SetChecked(not self:GetChecked())
			return
		end
		clickHandler(self)
	end)
	return s
end

-- Place FlareUI's gold chevron inside WowStyle2DropdownTemplate.
---@param dd table
---@return table chevron
function UIStyle.BoxArrow(dd)
	local arrow = dd:CreateTexture(nil, "OVERLAY")
	arrow:SetTexture(UIStyle.CHEVRON)
	arrow:SetSize(12, 12)
	arrow:SetPoint("RIGHT", -10, 0)
	dd.fBoxArrow = arrow
	if dd.Text then
		dd.Text:ClearAllPoints()
		dd.Text:SetPoint("LEFT", 12, 0)
		dd.Text:SetPoint("RIGHT", arrow, "LEFT", -6, 0)
	end
	local function paint(self)
		if not self:IsEnabled() then
			arrow:SetVertexColor(UIStyle.Color("chevronDisabled"))
		elseif self.IsMouseOver and self:IsMouseOver() or self.fOver then
			arrow:SetVertexColor(UIStyle.Color("text"))
		else
			arrow:SetVertexColor(UIStyle.Color("titleYellow"))
		end
	end
	dd:HookScript("OnEnter", function(self)
		self.fOver = true
		paint(self)
	end)
	dd:HookScript("OnLeave", function(self)
		self.fOver = nil
		paint(self)
	end)
	dd:HookScript("OnEnable", paint)
	dd:HookScript("OnDisable", paint)
	paint(dd)
	return arrow
end

local function wireDropdownGamepad(dd, buildEntries, onClose)
	if ns.PadNav and ns.PadNav.GuardDropdown then
		ns.PadNav.GuardDropdown(dd, buildEntries, onClose)
	end
end

---@param parent table
---@param width? number
---@param opts? { defaultText?: string, tag?: string, choices?: { key: any, label: string }[], getSelected?: fun(): any, onSelect?: fun(key: any), padClose?: fun() }
---@return table dropdown
function UIStyle.CreateDropdown(parent, width, opts)
	opts = opts or {}
	local dd = CreateFrame("DropdownButton", nil, parent, "WowStyle2DropdownTemplate")
	dd:SetSize(width or 200, 24)
	UIStyle.BoxArrow(dd)
	if dd.SetDefaultText and opts.defaultText then
		dd:SetDefaultText(opts.defaultText)
	end
	if dd.Text and dd.Text.SetTextColor then
		local function paintText(self)
			if self:IsEnabled() then
				self.Text:SetTextColor(UIStyle.Color("titleYellow"))
			else
				self.Text:SetTextColor(UIStyle.Color("disabled"))
			end
		end
		if _G.hooksecurefunc and dd.OnButtonStateChanged then
			hooksecurefunc(dd, "OnButtonStateChanged", paintText)
		end
		dd:HookScript("OnEnable", paintText)
		dd:HookScript("OnDisable", paintText)
		paintText(dd)
	end
	local choices = opts.choices or {}
	local function applyChoice(key)
		if UIStyle.Locked() then
			return
		end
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
	dd.padCycle = function(delta)
		if #choices == 0 then
			return
		end
		local cur = opts.getSelected and opts.getSelected() or nil
		local idx = 0
		for i, c in ipairs(choices) do
			if c.key == cur then
				idx = i
				break
			end
		end
		local nextIdx = idx == 0 and (delta > 0 and 1 or #choices) or (((idx - 1 + delta) % #choices) + 1)
		applyChoice(choices[nextIdx].key)
	end
	function dd:SelectKey(key)
		applyChoice(key)
	end
	local function buildEntries()
		local entries = {}
		for _, c in ipairs(choices) do
			entries[#entries + 1] = {
				text = c.label,
				checked = function()
					return opts.getSelected and opts.getSelected() == c.key
				end,
				pick = function()
					applyChoice(c.key)
				end,
			}
		end
		return entries
	end
	dd._padBuildList, dd._padCloseList = buildEntries, opts.padClose
	wireDropdownGamepad(dd, buildEntries, opts.padClose)
	return dd
end

---@param parent table
---@param width? number
---@param opts? { defaultText?: fun(): string, tag?: string, groups?: fun(): table[], isChecked?: fun(key: any): boolean, onToggle?: fun(key: any), padClose?: fun() }
---@return table dropdown
function UIStyle.CreateCheckDropdown(parent, width, opts)
	opts = opts or {}
	local dd = CreateFrame("DropdownButton", nil, parent, "WowStyle2DropdownTemplate")
	dd:SetSize(width or 200, 24)
	UIStyle.BoxArrow(dd)
	local function paintTextColor(self)
		if not (self.Text and self.Text.SetTextColor) then
			return
		end
		if self:IsEnabled() then
			self.Text:SetTextColor(UIStyle.Color("titleYellow"))
		else
			self.Text:SetTextColor(UIStyle.Color("disabled"))
		end
	end
	if dd.Text and dd.Text.SetTextColor then
		if _G.hooksecurefunc and dd.OnButtonStateChanged then
			hooksecurefunc(dd, "OnButtonStateChanged", paintTextColor)
		end
		dd:HookScript("OnEnable", paintTextColor)
		dd:HookScript("OnDisable", paintTextColor)
		paintTextColor(dd)
	end
	local function paintText()
		local text = opts.defaultText and (opts.defaultText() or "") or ""
		if dd.OverrideText then
			dd:OverrideText(text)
		elseif dd.SetDefaultText then
			dd:SetDefaultText(text)
		end
		paintTextColor(dd)
	end
	local function applyToggle(key)
		if UIStyle.Locked() then
			return
		end
		if opts.onToggle then
			opts.onToggle(key)
		end
		dd:Refresh()
		UIStyle.Play("click")
	end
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
						applyToggle(data or item.key)
					end, item.key)
					if box and box.SetSelectionIgnored then
						box:SetSelectionIgnored()
					end
				end
			end
		end)
	end
	paintText()
	function dd:Refresh()
		paintText()
		if self.GenerateMenu and not (self.IsMenuOpen and self:IsMenuOpen()) then
			self:GenerateMenu()
		end
	end
	local function buildEntries()
		local entries = {}
		local groups = opts.groups and opts.groups() or {}
		for gIdx, group in ipairs(groups) do
			if gIdx > 1 then
				entries[#entries + 1] = { divider = true }
			end
			for _, item in ipairs(group.items or {}) do
				entries[#entries + 1] = {
					text = item.label,
					multi = true,
					checked = function()
						return opts.isChecked and opts.isChecked(item.key)
					end,
					pick = function()
						applyToggle(item.key)
					end,
				}
			end
		end
		return entries
	end
	dd._padBuildList, dd._padCloseList = buildEntries, opts.padClose
	wireDropdownGamepad(dd, buildEntries, opts.padClose)
	return dd
end

-- Compact 20px FlareUI stepped slider (`MinimalSliderWithSteppersTemplate`) with adaptive gold value text.
---@param parent table
---@param opts? { min?: number, max?: number, step?: number, choices?: { value: any, text: string }[], get?: fun(): any, set?: fun(v: any), onPreview?: fun(v: any), format?: fun(v: any): string, half?: boolean }
---@return table container
function UIStyle.CreateSlider(parent, opts)
	opts = opts or {}
	local wrap = CreateFrame("Frame", nil, parent)
	local holderW = opts.half and 150 or 234
	wrap:SetSize(holderW + 58, 22)

	local holder = CreateFrame("Frame", nil, wrap, "MinimalSliderWithSteppersTemplate")
	holder:SetSize(holderW, 20)
	local valueText = UIStyle.Text(wrap, "gold", "RIGHT")
	valueText:SetPoint("RIGHT", 0, 0)
	valueText:SetWidth(48)
	if valueText.SetWordWrap then
		valueText:SetWordWrap(false)
	end
	holder:SetPoint("RIGHT", valueText, "LEFT", -8, 0)

	local slider = holder.Slider
	local choices = opts.choices
	local minV, maxV, step = 1, 10, 1
	if choices then
		minV, maxV, step = 1, math.max(1, #choices), 1
	else
		minV = opts.min or 0
		maxV = opts.max or 100
		step = opts.step or 1
	end
	if slider.SetValueStep then
		slider:SetValueStep(step)
	end
	if slider.SetObeyStepOnDrag then
		slider:SetObeyStepOnDrag(true)
	end
	if slider.SetMinMaxValues then
		slider:SetMinMaxValues(minV, maxV)
	end

	local filling, dragging, pendingVal = false, false, nil
	local function labelFor(rawVal)
		if choices then
			local idx = math.max(1, math.min(#choices, math.floor(rawVal + 0.5)))
			local c = choices[idx]
			return c and c.text or "", c and c.value
		end
		local snapped = math.floor((rawVal - minV) / step + 0.5) * step + minV
		snapped = math.max(minV, math.min(maxV, snapped))
		return opts.format and opts.format(snapped) or tostring(snapped), snapped
	end
	local function commit(val)
		if UIStyle.Locked() then
			wrap:Refresh()
			return
		end
		if not opts.set then
			return
		end
		if val ~= nil then
			opts.set(val)
		end
	end

	slider:HookScript("OnMouseDown", function()
		dragging = true
	end)
	slider:HookScript("OnMouseUp", function()
		dragging = false
		commit(pendingVal)
	end)
	slider:HookScript("OnValueChanged", function(_, rawVal)
		if not filling and UIStyle.Locked() then
			wrap:Refresh()
			return
		end
		if holder.UpdateStepperStates then
			holder:UpdateStepperStates()
		end
		local str, actual = labelFor(rawVal)
		valueText:SetText(str)
		UIStyle.FitText(valueText, valueText:GetWidth(), 1)
		pendingVal = actual
		if filling then
			return
		end
		if dragging then
			if opts.onPreview then
				opts.onPreview(actual)
			end
		else
			UIStyle.Play("step")
			commit(actual)
		end
	end)

	function wrap:Refresh()
		filling = true
		local cur = opts.get and opts.get()
		local raw = cur
		if choices then
			raw = 1
			for i, c in ipairs(choices) do
				if c.value == cur then
					raw = i
					break
				end
			end
		elseif type(cur) ~= "number" then
			raw = minV
		end
		local lo, hi
		if slider.GetMinMaxValues then
			lo, hi = slider:GetMinMaxValues()
		end
		if lo and hi then
			raw = math.max(lo, math.min(hi, raw))
		end
		slider:SetValue(raw)
		local str = labelFor(raw)
		valueText:SetText(str)
		UIStyle.FitText(valueText, valueText:GetWidth(), 1)
		filling = false
	end
	function wrap:SetEnabled(on)
		if holder.SetEnabled then
			holder:SetEnabled(on)
		end
		if slider.SetEnabled then
			slider:SetEnabled(on)
		end
		wrap:SetAlpha(on and 1 or D.disabledAlpha)
	end
	local function stepBy(delta, useBig)
		if UIStyle.Locked() then
			return
		end
		-- parity-ok: Shift big-step has LT/RT grabbed-slider parity in padnav.lua
		local wantBig = useBig or (_G.IsShiftKeyDown and IsShiftKeyDown())
		local incStep = (opts.big and wantBig) and opts.big or step
		local cur = slider:GetValue() or minV
		local nextRaw = math.max(minV, math.min(maxV, cur + delta * incStep))
		slider:SetValue(nextRaw)
	end
	slider.padCycle = stepBy
	if slider.EnableMouseWheel then
		slider:EnableMouseWheel(true)
	end
	if slider.HookScript then
		slider:HookScript("OnMouseWheel", function(_, delta)
			stepBy(delta > 0 and 1 or -1)
		end)
	end
	wrap.holder, wrap.slider, wrap.valueText = holder, slider, valueText
	wrap.inc, wrap.dec, wrap.big = holder.Forward, holder.Back, opts.big
	wrap:Refresh()
	return wrap
end

-- Header/filter search field (24px SearchBoxTemplate; blurred in combat).
-- Call sites also carry `-- keyboard-task: <what is typed>`.
---@param parent table
---@param width number
---@param opts? { placeholder?: string, onSearch?: fun(text: string), onSubmit?: fun(text: string) }
---@return table searchBox
function UIStyle.CreateSearchBox(parent, width, opts)
	opts = opts or {}
	local search = CreateFrame("EditBox", nil, parent, "SearchBoxTemplate") -- keyboard-task: search input
	search:SetSize(width or 220, 24)
	if search.SetAutoFocus then
		search:SetAutoFocus(false)
	end
	if search.Instructions and opts.placeholder then
		search.Instructions:SetText(opts.placeholder)
	end
	local token = 0
	search:HookScript("OnTextChanged", function(self)
		local text = strtrim and strtrim(self:GetText() or "") or (self:GetText() or "")
		token = token + 1
		local mine = token
		if _G.C_Timer and C_Timer.After then
			C_Timer.After(0.15, function()
				if mine == token and opts.onSearch then
					opts.onSearch(text)
				end
			end)
		elseif opts.onSearch then
			opts.onSearch(text)
		end
	end)
	search:HookScript("OnEnterPressed", function(self)
		local text = strtrim and strtrim(self:GetText() or "") or (self:GetText() or "")
		if opts.onSubmit then
			opts.onSubmit(text)
		end
		self:ClearFocus()
	end)
	search:HookScript("OnEditFocusGained", function(self)
		if UIStyle.Locked() then
			self:ClearFocus()
			return
		end
		UIStyle.keyboardTask = self
	end)
	search:HookScript("OnEditFocusLost", function(self)
		if UIStyle.keyboardTask == self then
			UIStyle.keyboardTask = nil
		end
	end)
	local combatWatch = CreateFrame("Frame", nil, search)
	combatWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
	combatWatch:SetScript("OnEvent", function()
		if search:HasFocus() then
			search:ClearFocus()
		end
	end)
	return search
end

-- Declared keyboard-task input inside a dark chamfered bronze box.
---@param parent table
---@param width number
---@param opts? { placeholder?: string, maxLetters?: number, height?: number, onSubmit?: fun(text: string) }
---@return table editBox
function UIStyle.CreateTextField(parent, width, opts)
	opts = opts or {}
	local box = CreateFrame("EditBox", nil, parent, "BackdropTemplate") -- keyboard-task: text field
	box:SetSize(width or 200, opts.height or 24)
	UIStyle.Box(box, 0.90)
	-- Spec'd field ground: palette ground #0D0A08 at 0.90, not Box's pure black.
	box:SetBackdropColor(UIStyle.Color("ground", 0.90))
	if box.SetFontObject then
		box:SetFontObject(UIStyle.ROLES.body)
	end
	if box.SetTextInsets then
		box:SetTextInsets(8, 8, 2, 2)
	end
	if box.SetAutoFocus then
		box:SetAutoFocus(false)
	end
	if opts.maxLetters and box.SetMaxLetters then
		box:SetMaxLetters(opts.maxLetters)
	end
	if opts.maxBytes and box.SetMaxBytes then
		box:SetMaxBytes(opts.maxBytes)
	end
	if opts.placeholder then
		box.hint = UIStyle.Text(box, "disableSmall", "LEFT")
		box.hint:SetPoint("LEFT", 8, 0)
		box.hint:SetPoint("RIGHT", -8, 0)
		box.hint:SetText(opts.placeholder)
		box:HookScript("OnTextChanged", function(self)
			box.hint:SetShown((self:GetText() or "") == "")
		end)
	end
	if opts.onChange then
		box:HookScript("OnTextChanged", function(self)
			opts.onChange(self:GetText() or "", self)
		end)
	end
	box:SetScript("OnEditFocusGained", function(self)
		if UIStyle.Locked() then
			self:ClearFocus()
			return
		end
		UIStyle.keyboardTask = self
		if self.SetBackdropBorderColor then
			self:SetBackdropBorderColor(UIStyle.Color("goldHighlight"))
		end
	end)
	box:SetScript("OnEditFocusLost", function(self)
		if UIStyle.keyboardTask == self then
			UIStyle.keyboardTask = nil
		end
		if self.SetBackdropBorderColor then
			self:SetBackdropBorderColor(UIStyle.Color("bronze3"))
		end
	end)
	box:SetScript("OnEnterPressed", function(self)
		if opts.onSubmit then
			opts.onSubmit(self:GetText() or "")
		end
		self:ClearFocus()
	end)
	box:SetScript("OnEscapePressed", function(self)
		self:ClearFocus()
	end)
	if box.SetScript then
		box:SetScript("OnGamePadButtonDown", function(self, key)
			if key == "PAD2" then
				self:ClearFocus()
			end
		end)
	end
	local combatWatch = CreateFrame("Frame", nil, box)
	combatWatch:RegisterEvent("PLAYER_REGEN_DISABLED")
	combatWatch:SetScript("OnEvent", function()
		if box:HasFocus() then
			box:ClearFocus()
		end
	end)
	return box
end

-- FlareUI dark chamfered bronze StatusBar with sealed-value exponential interpolation.
---@param parent table
---@param width number
---@param height number
---@param opts? { color?: number[], soft?: boolean }
---@return table bar
function UIStyle.CreateBar(parent, width, height, opts)
	opts = opts or {}
	local frame = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	frame:SetSize(width, height)
	UIStyle.Box(frame, 0.92)
	local bar = CreateFrame("StatusBar", nil, frame)
	bar:SetPoint("TOPLEFT", 3, -3)
	bar:SetPoint("BOTTOMRIGHT", -3, 3)
	bar:SetStatusBarTexture(UIStyle.FLAT)
	bar:SetMinMaxValues(0, 1)
	bar:SetValue(1)
	local col = opts.color or { UIStyle.Color("healthGreen") }
	if opts.soft then
		local r, g, b = UIStyle.SoftColor(col[1], col[2], col[3])
		bar:SetStatusBarColor(r, g, b, 1)
	else
		bar:SetStatusBarColor(col[1], col[2], col[3], 1)
	end
	frame.bar = bar
	function frame:SetBarColor(r, g, b)
		if opts.soft then
			r, g, b = UIStyle.SoftColor(r, g, b)
		end
		bar:SetStatusBarColor(r, g, b, 1)
	end
	function frame:SetProgress(frac)
		bar:SetMinMaxValues(0, 1)
		bar:SetValue(math.max(0, math.min(1, frac or 0)))
	end
	-- Sealed combat values bypass Lua arithmetic and pass straight to native StatusBar interpolation.
	function frame:SetSealed(value, minVal, maxVal)
		bar:SetMinMaxValues(minVal or 0, maxVal or 1)
		local interp = _G.Enum and _G.Enum.StatusBarInterpolation
		if interp then
			local mode = UIStyle.reduceMotion and interp.Immediate or interp.ExponentialEaseOut
			bar:SetValue(value, mode)
		else
			bar:SetValue(value)
		end
	end
	return frame
end

-- Tiled dark natural stone style choice card with FlareUI thick chamfered bronze border.
---@param parent table
---@param width number
---@param height number
---@param label string
---@param onClick? fun(card: table)
---@return table card
function UIStyle.CreateStyleCard(parent, width, height, label, onClick)
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetSize(width or 140, height or 92)
	b:SetBackdrop({ edgeFile = UIStyle.THICK_BORDER, edgeSize = 12 })

	b.plate = b:CreateTexture(nil, "BACKGROUND")
	b.plate:SetPoint("TOPLEFT", 4, -4)
	b.plate:SetPoint("BOTTOMRIGHT", -4, 4)
	b.plate:SetTexture(ROCK_TEX, "REPEAT", "REPEAT")
	b.plate:SetHorizTile(true)
	b.plate:SetVertTile(true)

	b.label = UIStyle.Text(b, "goldSmall", "CENTER")
	b.label:SetPoint("BOTTOMLEFT", 6, 8)
	b.label:SetPoint("BOTTOMRIGHT", -6, 8)
	b.label:SetText(label or "")

	b.tick = b:CreateTexture(nil, "OVERLAY")
	b.tick:SetTexture(CHECK_TEX)
	b.tick:SetSize(14, 14)
	b.tick:SetPoint("BOTTOMRIGHT", -7, 7)
	b.tick:Hide()

	b.preview = CreateFrame("Frame", nil, b)
	b.preview:SetPoint("TOPLEFT", 8, -8)
	b.preview:SetPoint("BOTTOMRIGHT", -8, 24)

	function b:Paint()
		local r, g, bc = UIStyle.Color("bronze3")
		if self.selected then
			self:SetBackdropBorderColor(UIStyle.Color("goldHighlight"))
			self.plate:SetVertexColor(UIStyle.Color("cardPlateSelected"))
			self.label:SetTextColor(UIStyle.Color("cardLabelSelected"))
		elseif self.hovered then
			self:SetBackdropBorderColor(math.min(1, r * 1.2), math.min(1, g * 1.2), math.min(1, bc * 1.2), 1)
			self.plate:SetVertexColor(UIStyle.Color("cardPlateHover"))
			self.label:SetTextColor(UIStyle.Color("cardLabelHover"))
		else
			self:SetBackdropBorderColor(r * 0.8, g * 0.8, bc * 0.8, 1)
			self.plate:SetVertexColor(UIStyle.Color("cardPlateIdle"))
			self.label:SetTextColor(UIStyle.Color("cardLabelIdle"))
		end
		self.tick:SetShown(self.selected == true)
	end
	b:SetScript("OnEnter", function(self)
		self.hovered = true
		self:Paint()
	end)
	b:SetScript("OnLeave", function(self)
		self.hovered = nil
		self:Paint()
	end)
	b:SetScript(
		"OnClick",
		UIStyle.Guard(function(self)
			UIStyle.Play("click")
			if onClick then
				onClick(self)
			end
		end)
	)
	function b:SetSelected(selected)
		self.selected = selected == true
		self:Paint()
	end
	b:SetSelected(false)
	return b
end
