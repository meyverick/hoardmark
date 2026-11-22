-- ui-scrolllist-template.lua -- engine part 9 of 11: scrolllist.lua, copy as scrolllist.lua after blizzard_controls.lua

local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle
local Size = UIStyle.Size

local function clamp(value, low, high)
	return math.max(low, math.min(high, value))
end

local function wireRowChrome(row, list, opts)
	if opts.blizzardRow then
		row.back = row:CreateTexture(nil, "BACKGROUND", nil, -1)
		row.back:SetAtlas("groupfinder-highlightbar")
		row.back:SetPoint("TOPLEFT", row, "TOPLEFT", 3, -2)
		row.back:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -3, 0)
		row.ResultBG = row.back
		row.highlight = row:CreateTexture(nil, "HIGHLIGHT", nil, 0)
		row.highlight:SetAtlas("groupfinder-highlightbar-blue")
		row.highlight:SetBlendMode("ADD")
		row.highlight:SetPoint("TOPLEFT", row, "TOPLEFT", 3, -2)
		row.highlight:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", -3, 0)
		row.Highlight = row.highlight
		row.highlight:SetVertexColor(1, 1, 1, 0)
		UIStyle.Interactive(row, function(r, hot)
			local en = r:IsEnabled()
			r.highlight:SetVertexColor(1, 1, 1, en and (0.75 * hot) or 0)
			if opts.onHotRow then
				opts.onHotRow(r, hot)
			end
		end)
	end
	if opts.buildRow then
		opts.buildRow(row)
	end
	local function onClick(r)
		list:SelectIndex(r._index, true)
	end
	row:SetScript("OnClick", opts.combat and onClick or UIStyle.Guard(onClick))
	row:HookScript("OnEnter", function(r)
		local moved = UIStyle.MouseMoved()
		if list.fm and not list.fm.driving and moved and r._index then
			list.fm.keyDriven = false
			UIStyle.SetInputMode("mouse")
			list:SetCursor(r._index)
			list.fm:Focus(list.focusProxy)
		end
		-- Wash the exact row under the cursor even when the focus manager is
		-- absent or driving: the shared MouseMoved sample above is already
		-- consumed, so reuse it instead of sampling the cursor twice.
		if r._index and r.SetHot and (moved or UIStyle.inputMode == "mouse") then
			r:SetHot(true)
		end
	end)
end

---@param parent table
---@param opts? { rowHeight?: number, spacing?: number, padding?: number, barGap?: number, blizzardRow?: boolean, combat?: boolean, selectable?: boolean, buildRow?: fun(row: table), bindRow?: fun(row: table, item: any, index: number), onSelect?: fun(item: any, index: number, row: table, clicked: boolean), onHotRow?: fun(row: table, hot: number), onFocusIndex?: fun(index: number, item: any, row: table), onHorizontal?: fun(dx: number, item: any, index: number, row: table) }
---@return table scrollList
function UIStyle.CreateScrollList(parent, opts)
	opts = opts or {}
	local list = CreateFrame("Frame", nil, parent)
	local rowH = math.max(opts.rowHeight or Size("target"), 28)
	local spacing = math.max(opts.spacing or Size("gap"), 4)
	local pad = opts.padding or 4
	local scrollBox = CreateFrame("Frame", nil, list, "WowScrollBoxList")
	scrollBox:SetPoint("TOPLEFT", 0, 0)
	scrollBox:SetPoint("BOTTOMRIGHT", -(opts.barGap or 18), 0)
	local scrollBar = CreateFrame("EventFrame", nil, list, "MinimalScrollBar")
	scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
	scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)
	local view = CreateScrollBoxListLinearView(pad, pad, pad, pad, spacing)
	view:SetElementExtent(rowH)
	view:SetElementInitializer("Button", function(row, elem)
		row._list, row._item, row._index = list, elem.data, elem.index
		list["row" .. elem.index] = row
		if not row._built then
			row._built = true
			row:SetHeight(rowH)
			wireRowChrome(row, list, opts)
		end
		row.padFocused = list.fmFocused == true and list.cursorIndex == elem.index
		if opts.bindRow then
			opts.bindRow(row, elem.data, elem.index)
		end
		if row.SetHot then
			row:SetHot(row.padFocused)
		end
	end)
	_G.ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)
	local provider = CreateDataProvider()
	scrollBox:SetDataProvider(provider)
	list.scrollBox, list.scrollBar, list.view, list.provider = scrollBox, scrollBar, view, provider
	list.items, list.elems, list.cursorIndex, list.fmFocused = {}, {}, 0, false
	-- Hover-only lists (Logs) opt out of selection: clicks and PAD1 activation
	-- never move the cursor, while focus, scroll, and tooltips keep working.
	list.selectable = opts.selectable ~= false
	local proxy = CreateFrame("Button", nil, list)
	proxy:SetAllPoints(scrollBox)
	list.focusProxy = proxy
	function list:RowForIndex(index)
		local elem = self.elems[index]
		return elem and scrollBox.FindFrame and scrollBox:FindFrame(elem) or nil
	end
	function list:SyncProxy()
		local row = self.cursorIndex >= 1 and self:RowForIndex(self.cursorIndex) or nil
		proxy:ClearAllPoints()
		proxy:SetAllPoints(row or scrollBox)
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
		local prevIndex = self.cursorIndex
		local prevRow = prevIndex >= 1 and self:RowForIndex(prevIndex) or nil
		if not prevRow and prevIndex >= 1 then
			local cached = self["row" .. prevIndex]
			if cached and cached._index == prevIndex then
				prevRow = cached
			end
		end
		if prevRow then
			prevRow.padFocused = false
			if prevRow.SetHot then
				prevRow:SetHot(false)
			end
		end
		if #self.items == 0 then
			self.cursorIndex = 0
			self:SyncProxy()
			return
		end
		self.cursorIndex = clamp(index, 1, #self.items)
		self:ScrollToIndex(self.cursorIndex)
		self:SyncProxy()
		local row = self:RowForIndex(self.cursorIndex)
		if row and self.fmFocused then
			row.padFocused = true
			if row.SetHot then
				row:SetHot(true)
			end
		end
		if opts.onFocusIndex then
			opts.onFocusIndex(self.cursorIndex, self.items[self.cursorIndex], row)
		end
	end
	function list:SelectIndex(index, clicked)
		if self.selectable == false then
			return
		end
		if #self.items == 0 then
			return
		end
		self:SetCursor(index)
		if opts.onSelect then
			opts.onSelect(self.items[self.cursorIndex], self.cursorIndex, self:RowForIndex(self.cursorIndex), clicked)
		end
	end
	function list:SetItems(items, preserveIndex)
		local prevCount = #self.items
		self.items = items or {}
		for i = #self.items + 1, prevCount do
			self["row" .. i] = nil
		end
		local elems = {}
		for i, item in ipairs(self.items) do
			elems[i] = { data = item, index = i }
		end
		self.elems = elems
		provider:Flush()
		provider:InsertTable(elems)
		if #self.items == 0 then
			self.cursorIndex = 0
		elseif preserveIndex and self.cursorIndex >= 1 then
			self.cursorIndex = clamp(self.cursorIndex, 1, #self.items)
		else
			self.cursorIndex = self.cursorIndex > #self.items and #self.items or self.cursorIndex
		end
		self:SyncProxy()
	end
	function list:GetSelectedIndex()
		return self.cursorIndex
	end
	function list:RepaintRows()
		if not opts.bindRow then
			return
		end
		for i, elem in ipairs(self.elems) do
			local row = self:RowForIndex(i)
			if row then
				opts.bindRow(row, elem.data, elem.index)
			end
		end
	end
	function list:ZoneSpec(fm, name)
		self.fm = fm
		proxy.onFocusScroll = function()
			local idx = self.cursorIndex >= 1 and self.cursorIndex or (#self.items > 0 and 1 or 0)
			if idx > 0 then
				self:SetCursor(idx)
			end
		end
		proxy.SetHot = function(_, hot)
			self.fmFocused = hot == true
			local row = self.cursorIndex >= 1 and self:RowForIndex(self.cursorIndex) or nil
			if row then
				row.padFocused = self.fmFocused
				if row.SetHot then
					row:SetHot(self.fmFocused)
				end
			end
		end
		local function activate()
			if #self.items > 0 then
				self:SelectIndex(self.cursorIndex >= 1 and self.cursorIndex or 1, false)
			end
		end
		proxy:SetScript("OnClick", opts.combat and activate or UIStyle.Guard(activate))
		return {
			name = name,
			controls = #self.items > 0 and { proxy } or {},
			columns = 1,
			onEnter = function(_, dy)
				if #self.items > 0 then
					self.cursorIndex = (dy and dy > 0) and #self.items or 1
				end
			end,
			move = function(_, dx, dy)
				if dy == 0 then
					if opts.onHorizontal and #self.items > 0 and self.cursorIndex >= 1 then
						opts.onHorizontal(
							dx,
							self.items[self.cursorIndex],
							self.cursorIndex,
							self:RowForIndex(self.cursorIndex)
						)
						return true
					end
					return false
				end
				if #self.items == 0 then
					return false
				end
				local cur = self.cursorIndex >= 1 and self.cursorIndex or 1
				if math.abs(dy) > 1 then
					local edge = dy > 0 and 1 or #self.items
					if cur == edge then
						return false
					end
					self:SetCursor(clamp(cur - dy, 1, #self.items))
					fm:Focus(proxy)
					return true
				end
				local nxt = cur - dy
				if nxt < 1 or nxt > #self.items then
					return false
				end
				self:SetCursor(nxt)
				fm:Focus(proxy)
				return true
			end,
		}
	end
	function list:FocusZone(fm, name)
		local spec = self:ZoneSpec(fm, name)
		local zone = fm:AddZone(name, { proxy })
		zone.onEnter, zone.move = spec.onEnter, spec.move
		return zone
	end
	return list
end
