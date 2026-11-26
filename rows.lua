-- ui-rows-template.lua -- engine part 5 of 6: rows.lua, copy as rows.lua after controls.lua
local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle
local D = UIStyle.DRAWN

local function clamp(value, low, high)
	return math.max(low, math.min(high, value))
end

-- Grouped left navigation list with circular RingIcon items, active horizontal bronze gradient, and 3px gold bar.
---@param parent table
---@param groups table[]
---@param onSelect? fun(key: string, btn: table)
---@param opts? { width?: number, rowHeight?: number, pad?: number }
---@return table nav
function UIStyle.CreateNavList(parent, groups, onSelect, opts)
	opts = opts or {}
	local nav = CreateFrame("Frame", nil, parent)
	nav:SetAllPoints(parent)
	if parent and not parent.nav then
		parent.nav = nav
	end
	local rowW = opts.width or ((parent.GetWidth and parent:GetWidth() or 200) - 12)
	if rowW < 80 then
		rowW = 188
	end
	local rowH = opts.rowHeight or 28
	local navTextInset, navRightInset = 36, 6

	nav.buttons = {}
	nav.ordered = {}
	nav.groups = {}
	local padTop = opts.pad or 10

	for _, group in ipairs(groups or {}) do
		local heading
		if group.label and group.label ~= "" then
			heading = UIStyle.Text(nav, "disableSmall", "LEFT")
			heading:SetTextColor(UIStyle.Color("navHeading"))
			heading:SetText(group.label)
		end
		local grp = { heading = heading, gapBefore = group.gapBefore, items = {} }
		nav.groups[#nav.groups + 1] = grp
		for _, item in ipairs(group.items or {}) do
			local b = CreateFrame("Button", nil, nav)
			b:SetSize(rowW, rowH)
			UIStyle.ThinEdge(b)
			b.edge:SetBackdropBorderColor(UIStyle.Color("bronze3", 0))

			b.selected = UIStyle.Gradient(
				b,
				"BACKGROUND",
				"HORIZONTAL",
				{ UIStyle.Color("bronze4", D.navSelectStart) },
				{ UIStyle.Color("bronze1", D.navSelectEnd) },
				0
			)
			b.selected:SetPoint("TOPLEFT", 4, -4)
			b.selected:SetPoint("BOTTOMRIGHT", -4, 4)
			b.selected:Hide()

			b.bar = UIStyle.Mark(b, "ARTWORK", "goldHighlight", 1, 2)
			b.bar:SetPoint("TOPLEFT", 0, -5)
			b.bar:SetPoint("BOTTOMLEFT", 0, 5)
			b.bar:SetWidth(3)
			b.bar:Hide()

			local hl = b:CreateTexture(nil, "HIGHLIGHT")
			UIStyle.Rounded(hl, "goldHighlight", D.navHover)
			hl:SetAllPoints()
			if b.SetHighlightTexture then
				b:SetHighlightTexture(hl)
			end
			b.hover = hl

			if item.icon then
				b.dot = b:CreateTexture(nil, "ARTWORK", nil, 1)
				b.dot:SetSize(24, 24)
				b.dot:SetPoint("LEFT", 7, 0)
				b.dot:SetTexture(item.icon)
				UIStyle.RingIcon(b.dot, b, { tint = "bronze4" })
			end

			b.text = UIStyle.Text(b, "body", "LEFT")
			b.text:SetPoint("LEFT", navTextInset, 0)
			local room = math.max(40, rowW - navTextInset - navRightInset - (item.isNew and 24 or 0))
			b.text:SetWidth(room)
			if b.text.SetWordWrap then
				b.text:SetWordWrap(true)
			end
			b.text:SetText(item.label or item.key)
			UIStyle.FitText(b.text, room, 2)

			if item.isNew then
				b.newBadge = UIStyle.NewBadge(b)
				b.newBadge:SetPoint("RIGHT", -navRightInset / 0.65, 0)
			end

			b.navKey = item.key
			b.navVisible = item.hidden ~= true
			b.itemEnabled = item.enabled ~= false
			b:SetScript("OnClick", function()
				if not b.itemEnabled then
					return
				end
				UIStyle.Play("tab")
				nav:SetActive(item.key)
				if onSelect then
					onSelect(item.key, b)
				end
			end)

			nav.buttons[item.key] = b
			nav[item.key] = b
			nav.ordered[#nav.ordered + 1] = b
			grp.items[#grp.items + 1] = b
		end
	end

	function nav:Relayout()
		local anchor, anchorPoint, x, gap = self, "TOPLEFT", 6, padTop
		for _, grp in ipairs(self.groups) do
			local visible = {}
			for _, b in ipairs(grp.items) do
				b:SetShown(b.navVisible == true)
				if b.navVisible then
					visible[#visible + 1] = b
				end
			end
			if grp.heading then
				grp.heading:SetShown(#visible > 0)
			end
			if #visible > 0 then
				if grp.heading then
					grp.heading:ClearAllPoints()
					grp.heading:SetPoint("TOPLEFT", anchor, anchorPoint, x + 8, -gap - 10)
					gap = gap + 34
				elseif grp.gapBefore then
					gap = gap + grp.gapBefore
				end
				for _, b in ipairs(visible) do
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", anchor, anchorPoint, x, -gap)
					anchor, anchorPoint, x, gap = b, "BOTTOMLEFT", 0, 4
				end
			end
		end
	end

	function nav:SetItemVisible(key, shown)
		local b = self.buttons[key]
		if b then
			b.navVisible = shown == true
			self:Relayout()
		end
	end

	nav:Relayout()

	function nav:SetActive(activeKey)
		self.activeKey = activeKey
		for key, b in pairs(self.buttons) do
			local selected = key == activeKey
			b.selected:SetShown(selected)
			b.bar:SetShown(selected)
			if b.edge and b.edge.SetBackdropBorderColor then
				b.edge:SetBackdropBorderColor(UIStyle.Color("bronze3", selected and 1 or 0))
			end
			if b.dot then
				b.dot:SetVertexColor(selected and 1 or 0.92, selected and 1 or 0.92, selected and 1 or 0.92)
			end
			if selected then
				b.text:SetTextColor(UIStyle.Color("goldHighlight"))
			elseif b.itemEnabled then
				b.text:SetTextColor(UIStyle.Color("navText"))
			else
				b.text:SetTextColor(UIStyle.Color("disabled"))
			end
		end
	end

	function nav:Step(delta)
		local vis = {}
		for _, b in ipairs(self.ordered) do
			if b.navVisible ~= false and (not b.IsShown or b:IsShown()) then
				vis[#vis + 1] = b
			end
		end
		if #vis == 0 then
			return
		end
		local idx = 1
		for i, b in ipairs(vis) do
			if b.navKey == self.activeKey then
				idx = i
				break
			end
		end
		local nextIdx = ((idx - 1 + (delta or 1)) % #vis) + 1
		vis[nextIdx]:Click("LeftButton")
	end

	return nav
end

-- Collapsible dark chamfered bronze section container (`Box(0.25)`) with gold chevron and Reset button.
---@param parent table
---@param title string
---@param opts? { width?: number, collapsible?: boolean, collapsed?: boolean, onReset?: fun(), onToggle?: fun(collapsed: boolean, box: table) }
---@return table box
function UIStyle.CreateSectionBox(parent, title, opts)
	opts = opts or {}
	local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	UIStyle.Box(box, D.sectionBoxAlpha)
	local SECTION_H = UIStyle.Size("section")
	box.collapsed = opts.collapsed == true

	local header = CreateFrame("Frame", nil, box)
	header:SetHeight(SECTION_H)
	header:SetPoint("TOPLEFT", 0, -2)
	header:SetPoint("TOPRIGHT", 0, -2)
	box.header = header

	box.title = UIStyle.Text(header, "title", "LEFT")
	box.title:SetTextColor(UIStyle.Color("titleYellow"))
	box.title:SetText(title or "")

	if opts.collapsible ~= false then
		box.chevron = header:CreateTexture(nil, "OVERLAY")
		box.chevron:SetTexture(UIStyle.CHEVRON)
		box.chevron:SetSize(14, 14)
		box.chevron:SetVertexColor(UIStyle.Color("titleYellow"))
		box.title:SetPoint("BOTTOMLEFT", 26, 8)
		box.chevron:SetPoint("RIGHT", box.title, "LEFT", -5, 0)

		local toggleBtn = CreateFrame("Button", nil, header)
		toggleBtn:SetPoint("TOPLEFT", 0, 0)
		toggleBtn:SetPoint("BOTTOMRIGHT", opts.onReset and -64 or 0, 0)
		toggleBtn:SetScript("OnClick", function()
			UIStyle.Play("click")
			box:SetCollapsed(not box.collapsed)
		end)
		header.toggleBtn = toggleBtn
		box.toggleBtn = toggleBtn
	else
		box.title:SetPoint("BOTTOMLEFT", 10, 8)
	end

	if opts.onReset then
		local reset = CreateFrame("Button", nil, header)
		reset:SetSize(48, 20)
		reset:SetPoint("BOTTOMRIGHT", -10, 6)
		reset.Text = UIStyle.Text(reset, "goldSmall", "RIGHT")
		reset.Text:SetPoint("RIGHT", 0, 0)
		reset.Text:SetText("Reset")
		local function paintReset(self)
			if not self:IsEnabled() then
				self.Text:SetTextColor(UIStyle.Color("resetDisabled"))
			elseif self.hovered then
				self.Text:SetTextColor(UIStyle.Color("text"))
			else
				self.Text:SetTextColor(UIStyle.Color("titleYellow"))
			end
		end
		reset:SetScript("OnEnter", function(self)
			self.hovered = true
			paintReset(self)
		end)
		reset:SetScript("OnLeave", function(self)
			self.hovered = nil
			paintReset(self)
		end)
		reset:SetScript(
			"OnClick",
			UIStyle.Guard(function()
				UIStyle.Play("click")
				opts.onReset()
			end)
		)
		paintReset(reset)
		header.reset = reset
		box.reset = reset
		box.title:SetPoint("RIGHT", reset, "LEFT", -8, 0)
	else
		box.title:SetPoint("RIGHT", header, "RIGHT", -10, 0)
	end

	box.divider = UIStyle.Line(header, "ARTWORK", D.divider)
	box.divider:SetPoint("BOTTOMLEFT", 10, 2)
	box.divider:SetPoint("BOTTOMRIGHT", -10, 2)

	box.body = CreateFrame("Frame", nil, box)
	box.body:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 10, -4)
	box.body:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -10, 10)
	box.bodyHeight = 60

	function box:SetBodyHeight(h)
		self.bodyHeight = math.max(1, h or 60)
		self:SetHeight(self.collapsed and (SECTION_H + 6) or (SECTION_H + 6 + self.bodyHeight + 10))
	end

	function box:SetCollapsed(collapsed)
		self.collapsed = collapsed == true
		self.body:SetShown(not self.collapsed)
		if self.chevron and self.chevron.SetRotation then
			self.chevron:SetRotation(self.collapsed and (math.pi / 2) or 0)
		end
		self:SetBodyHeight(self.bodyHeight)
		local cb = self.onToggle or opts.onToggle
		if cb then
			cb(self.collapsed, self)
		end
	end

	box:SetCollapsed(box.collapsed)
	return box
end

-- Option row with instant 9-sliced hover pill (`#FFD680 @ 0.26`), label, and hover forwarding to info panel.
---@param parent table
---@param label string
---@param opts? { height?: number, onEnter?: fun(row: table), onLeave?: fun(row: table), onActivate?: fun(row: table) }
---@return table row
function UIStyle.CreateRow(parent, opts)
	opts = opts or {}
	local row = CreateFrame("Frame", nil, parent)
	row:SetHeight(opts.height or UIStyle.Size("row"))
	row:EnableMouse(true)

	row.hover = row:CreateTexture(nil, "BACKGROUND")
	row.hover:SetAllPoints()
	UIStyle.Rounded(row.hover, "goldHighlight", D.hoverWash)
	row.hover:Hide()

	row.label = UIStyle.Text(row, "body", "LEFT")
	row.label:SetPoint("LEFT", 8, 0)
	row.label:SetText(opts.label or "")

	local function enter()
		if not opts.noHover then
			row.hover:Show()
		end
		if opts.onEnter then
			opts.onEnter(row)
		end
	end
	local function leave()
		row.hover:Hide()
		if opts.onLeave then
			opts.onLeave(row)
		end
	end
	row:SetScript("OnEnter", enter)
	row:SetScript("OnLeave", leave)
	row:SetScript("OnMouseUp", function(self, button)
		if button and button ~= "LeftButton" then
			return
		end
		local ctrl = self.control
		if ctrl and ctrl.GetChecked and ctrl.Click and (not ctrl.IsEnabled or ctrl:IsEnabled()) then
			ctrl:Click("LeftButton")
		end
	end)
	if opts.tooltip and UIStyle.BindTooltip then
		UIStyle.BindTooltip(row, opts.tooltip, opts.tooltipAnchor)
	end

	function row:AttachControl(control, rightOffset)
		self.control = control
		self.ctrl = control
		control:ClearAllPoints()
		control:SetPoint("RIGHT", self, "RIGHT", rightOffset or -6, 0)
		self.label:SetPoint("RIGHT", control, "LEFT", -8, 0)
		if control.HookScript then
			control:HookScript("OnEnter", enter)
			control:HookScript("OnLeave", leave)
		end
		if control.slider and control.slider.HookScript then
			control.slider:HookScript("OnEnter", enter)
			control.slider:HookScript("OnLeave", leave)
		end
		return control
	end

	return row
end

-- FlareUI page header bar: dark bronze box with optional RingIcon, #FFD100 title, dim subtitle, toggle switch, and action button.
---@param parent table
---@param opts? { title?: string, subtitle?: string, icon?: string|number, checked?: boolean, onToggle?: fun(checked: boolean, sw: table), actionLabel?: string, actionWidth?: number, onAction?: fun(btn: table), height?: number, combat?: boolean }
---@return table header
function UIStyle.CreatePageHeader(parent, opts)
	opts = opts or {}
	local header = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	header:SetHeight(opts.height or 52)
	UIStyle.Box(header, D.sectionBoxAlpha)

	local leftX = 12
	if opts.icon then
		header.icon = header:CreateTexture(nil, "ARTWORK", nil, 1)
		header.icon:SetSize(32, 32)
		header.icon:SetPoint("LEFT", 10, 0)
		header.icon:SetTexture(opts.icon)
		UIStyle.RingIcon(header.icon, header, { tint = "bronze4" })
		leftX = 50
	end

	local rightTarget, rightInset = header, 10
	if opts.actionLabel then
		local aw = opts.actionWidth or 92
		header.action = UIStyle.CreateButton(header, opts.actionLabel, aw, opts.onAction, {
			height = 22,
			combat = opts.combat,
		})
		header.action:SetPoint("RIGHT", header, "RIGHT", -10, 0)
		rightTarget = header.action
		rightInset = rightInset + aw + 8
	end
	if opts.checked ~= nil or opts.onToggle then
		header.toggle = UIStyle.CreateSwitch(header, {
			checked = opts.checked,
			onChange = opts.onToggle,
			combat = opts.combat,
		})
		if rightTarget == header then
			header.toggle:SetPoint("RIGHT", header, "RIGHT", -10, 0)
		else
			header.toggle:SetPoint("RIGHT", rightTarget, "LEFT", -8, 0)
		end
		rightInset = rightInset + 30 + 8
	end

	header.title = UIStyle.Text(header, "title", "LEFT")
	header.title:SetTextColor(UIStyle.Color("titleYellow"))
	header.title:SetHeight(18)
	if header.title.SetWordWrap then
		header.title:SetWordWrap(false)
	end
	if header.title.SetMaxLines then
		header.title:SetMaxLines(1)
	end
	if opts.subtitle and opts.subtitle ~= "" then
		header.title:SetPoint("TOPLEFT", header, "TOPLEFT", leftX, -8)
		header.title:SetPoint("TOPRIGHT", header, "TOPRIGHT", -rightInset, -8)
		header.subtitle = UIStyle.Text(header, "small", "LEFT")
		header.subtitle:SetTextColor(UIStyle.Color("dim"))
		header.subtitle:SetHeight(14)
		if header.subtitle.SetWordWrap then
			header.subtitle:SetWordWrap(false)
		end
		if header.subtitle.SetMaxLines then
			header.subtitle:SetMaxLines(1)
		end
		header.subtitle:SetPoint("BOTTOMLEFT", header, "BOTTOMLEFT", leftX, 8)
		header.subtitle:SetPoint("BOTTOMRIGHT", header, "BOTTOMRIGHT", -rightInset, 8)
		header.subtitle:SetText(opts.subtitle)
	else
		header.title:SetPoint("LEFT", header, "LEFT", leftX, 0)
		header.title:SetPoint("RIGHT", header, "RIGHT", -rightInset, 0)
	end
	header.title:SetText(opts.title or "")
	return header
end

-- Two-column paired half-rows reflowing symmetrically across parent width.
---@param parent table
---@param leftOpts? table
---@param rightOpts? table
---@param opts? { gap?: number, height?: number, width?: number }
---@return table pair
function UIStyle.CreateHalfRowPair(parent, leftOpts, rightOpts, opts)
	opts = opts or {}
	local pair = CreateFrame("Frame", nil, parent)
	local rowH = opts.height or UIStyle.Size("row")
	local gap = opts.gap or 8
	pair:SetHeight(rowH)

	local lOpts = {}
	for k, v in pairs(leftOpts or {}) do
		lOpts[k] = v
	end
	lOpts.height = rowH
	local rOpts = {}
	for k, v in pairs(rightOpts or {}) do
		rOpts[k] = v
	end
	rOpts.height = rowH

	pair.left = UIStyle.CreateRow(pair, lOpts)
	pair.right = UIStyle.CreateRow(pair, rOpts)
	pair.left:SetPoint("TOPLEFT", pair, "TOPLEFT", 0, 0)
	pair.left:SetPoint("BOTTOMLEFT", pair, "BOTTOMLEFT", 0, 0)
	pair.right:SetPoint("TOPLEFT", pair.left, "TOPRIGHT", gap, 0)
	pair.right:SetPoint("BOTTOMRIGHT", pair, "BOTTOMRIGHT", 0, 0)

	local function relayout(_, width)
		local raw = (type(width) == "number" and width)
			or (pair.GetWidth and pair:GetWidth())
			or (parent.GetWidth and parent:GetWidth())
			or 0
		local totalW = (UIStyle.CanAccess(raw) and type(raw) == "number" and raw > 0) and raw or (opts.width or 440)
		pair.left:SetWidth(math.max(80, math.floor((totalW - gap) / 2)))
	end
	if pair.HookScript then
		pair:HookScript("OnSizeChanged", relayout)
	end
	relayout(pair, opts.width)
	return pair
end

-- Selectable WowScrollBoxList with 0.7x MinimalScrollBar, FlareUI hover pill, and horizontal bronze selection bar.
---@param parent table
---@param opts? { rowHeight?: number, spacing?: number, padding?: number, barGap?: number, combat?: boolean, selectable?: boolean, isSelected?: fun(item: any, index: number): boolean, buildRow?: fun(row: table), bindRow?: fun(row: table, item: any, index: number), onSelect?: fun(item: any, index: number, row: table, clicked: boolean), onHotRow?: fun(row: table, isHot: boolean) }
---@return table scrollList
function UIStyle.CreateScrollList(parent, opts)
	opts = opts or {}
	local list = CreateFrame("Frame", nil, parent)
	local rowH = math.max(opts.rowHeight or 28, 22)
	local spacing = opts.spacing or 4
	local pad = opts.padding or 4
	local scrollBox = CreateFrame("Frame", nil, list, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", 0, 0)
	scrollBox:SetPoint("BOTTOMRIGHT", -(opts.barGap or 16), 0)

	local scrollBar = UIStyle.ScrollLine(list)
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6 / 0.7, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6 / 0.7, 0)

	local function wireRowChrome(row)
		row.hover = row:CreateTexture(nil, "BACKGROUND")
		row.hover:SetAllPoints()
		UIStyle.Rounded(row.hover, "goldHighlight", D.hoverWash)
		row.hover:Hide()

		if list.selectable then
			row.sel = UIStyle.Gradient(
				row,
				"BACKGROUND",
				"HORIZONTAL",
				{ UIStyle.Color("bronze4", D.navSelectStart) },
				{ UIStyle.Color("bronze1", D.navSelectEnd) },
				1
			)
			row.sel:SetPoint("TOPLEFT", row, "TOPLEFT", 4, -2)
			row.sel:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -4, 2)
			row.sel:Hide()

			row.mark = UIStyle.Mark(row, "ARTWORK", "goldHighlight", 1, 2)
			row.mark:SetWidth(3)
			row.mark:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -4)
			row.mark:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 2, 4)
			row.mark:Hide()
			row.contentLeft = 10
		end

		if opts.buildRow then
			opts.buildRow(row)
		end

		local function onClick(r)
			list:SelectIndex(r._index, true)
		end
		row:SetScript("OnClick", opts.combat and onClick or UIStyle.Guard(onClick))
		row:SetScript("OnEnter", function(r)
			r.hover:Show()
			if r._index then
				list:SetCursor(r._index)
			end
			if r.onHot then
				r:onHot(true)
			end
			if opts.onHotRow then
				opts.onHotRow(r, true)
			end
		end)
		row:SetScript("OnLeave", function(r)
			if not r.padFocused then
				r.hover:Hide()
			end
			if r.onHot then
				r:onHot(false)
			end
			if opts.onHotRow then
				opts.onHotRow(r, false)
			end
		end)
	end

	local view = CreateScrollBoxListLinearView(pad, pad, pad, pad, spacing)
	view:SetElementExtent(rowH)
	view:SetElementInitializer("Button", function(row, elem)
		row._list, row._item, row._index = list, elem.data, elem.index
		list["row" .. elem.index] = row
		if not row._built then
			row._built = true
			row:SetHeight(rowH)
			wireRowChrome(row)
		end
		row.hover:SetShown(row.padFocused == true)
		if opts.bindRow then
			opts.bindRow(row, elem.data, elem.index)
		end
		list:UpdateRowSelected(row, elem.data, elem.index)
	end)
	_G.ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
	local provider = CreateDataProvider()
	scrollBox:SetDataProvider(provider)

	list.scrollBox, list.scrollBar, list.view, list.provider = scrollBox, scrollBar, view, provider
	list.items, list.elems, list.cursorIndex, list.selectedIndex = {}, {}, 0, 0
	list.selectable = opts.selectable ~= false

	function list:UpdateRowSelected(row, item, index)
		local picked = false
		if list.selectable then
			if opts.isSelected ~= nil then
				picked = opts.isSelected(item, index) == true
			else
				picked = self.selectedIndex >= 1 and index == self.selectedIndex
			end
		end
		if row.sel then
			row.sel:SetShown(picked)
		end
		if row.mark then
			row.mark:SetShown(picked)
		end
	end

	function list:RowForIndex(index)
		local elem = self.elems[index]
		return (elem and scrollBox.FindFrame and scrollBox:FindFrame(elem)) or self["row" .. tostring(index)]
	end

	function list:ScrollToIndex(index)
		if #self.items == 0 then
			return
		end
		index = clamp(index, 1, #self.items)
		if scrollBox.ScrollToElementDataIndex then
			local align = _G.ScrollBoxConstants and _G.ScrollBoxConstants.AlignNearest or nil
			scrollBox:ScrollToElementDataIndex(index, align, 0, true)
		end
	end

	function list:SetCursor(index)
		if #self.items == 0 then
			self.cursorIndex = 0
			return
		end
		self.cursorIndex = clamp(index, 1, #self.items)
		self:ScrollToIndex(self.cursorIndex)
	end

	function list:SelectIndex(index, clicked)
		if self.selectable == false or #self.items == 0 then
			return
		end
		self:SetCursor(index)
		self.selectedIndex = self.cursorIndex
		if opts.onSelect then
			opts.onSelect(self.items[self.cursorIndex], self.cursorIndex, self:RowForIndex(self.cursorIndex), clicked)
		end
		self:RepaintRows()
	end

	function list:SetItems(items, preserveIndex)
		local prevCount = #self.items
		self.items = items or {}
		for i = #self.items + 1, prevCount do
			self["row" .. i] = nil
		end
		if #self.items == 0 then
			self.cursorIndex, self.selectedIndex = 0, 0
		elseif preserveIndex then
			if self.cursorIndex >= 1 then
				self.cursorIndex = clamp(self.cursorIndex, 1, #self.items)
			end
			if self.selectedIndex >= 1 then
				self.selectedIndex = clamp(self.selectedIndex, 1, #self.items)
			end
		else
			self.cursorIndex = self.cursorIndex > #self.items and #self.items or self.cursorIndex
			self.selectedIndex = 0
		end
		local elems = {}
		for i, item in ipairs(self.items) do
			elems[i] = { data = item, index = i }
		end
		self.elems = elems
		provider:Flush()
		provider:InsertTable(elems)
		local viewH = scrollBox.GetHeight and scrollBox:GetHeight() or 160
		local totalH = #self.items * (rowH + spacing)
		local fits = totalH <= viewH
		if fits then
			scrollBar:Hide()
		elseif scrollBar.SetValues then
			scrollBar:SetValues(viewH / math.max(1, totalH), 0)
		end
	end

	function list:RepaintRows()
		for i, elem in ipairs(self.elems) do
			local row = self:RowForIndex(i)
			if row then
				if opts.bindRow then
					opts.bindRow(row, elem.data, elem.index)
				end
				self:UpdateRowSelected(row, elem.data, elem.index)
			end
		end
	end

	-- PadNav scroll integration (scrolls to next/prev element when D-pad steps across list bounds).
	function list:PadScroll(delta)
		if #self.items == 0 then
			return false
		end
		local cur = self.cursorIndex >= 1 and self.cursorIndex or 1
		local nxt = clamp(cur + (delta or 1), 1, #self.items)
		if nxt == cur then
			return false
		end
		self:SetCursor(nxt)
		return true
	end
	scrollBox.PadScroll = function(_, delta)
		return list:PadScroll(delta)
	end

	return list
end
