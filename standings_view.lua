-- standings_view.lua -- FlareUI Standings tab: host-adaptive 2-pane dark bronze split
-- (sortable WowScrollBoxList table on leftPane, Inspector on rightPane) collapsing cleanly
-- to full-width 1-pane read-only view for non-host peers.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle
local srows = ns.standingsRows

local view = {
	sort = { key = srows.DEFAULT_SORT.key, dir = srows.DEFAULT_SORT.dir },
	isSplit = ns.canHost,
}
ns.standingsView = view

local function canEdit()
	return ns.canHost() and not ns.mut.drawOpen() and not UIStyle.InCombat() and not (ns.session and ns.session.loading)
end

local function listWidth()
	local page = view.page
	if not (page and page.list) then
		return 320
	end
	local w = page.list:GetWidth()
	-- Fallback row width at the 1100x540 host minimum (left pane 593 - wrap insets
	-- 16 - scrollbar/pad 24 = 553) and the full-width peer pane (900 - 40 = 860).
	return (w and w > 40) and (w - 16 - 8) or (ns.canHost() and 553 or 860)
end

function view.select(target)
	view.selectedTarget = target
	view.refresh()
end

function view.items()
	return srows.sort(srows.build(srows.presentNames()), view.sort.key, view.sort.dir)
end

local function resolveSelection(items)
	if #items == 0 then
		view.selectedTarget = nil
		return nil
	end
	for _, item in ipairs(items) do
		if item.name == view.selectedTarget then
			return item
		end
	end
	view.selectedTarget = items[1].name
	return items[1]
end

function view.layout()
	local page = view.page
	if not (page and page.tableWrap) then
		return
	end
	ns.standingsToolbar.anchor(page, ns.canHost())
	local host = ns.canHost()
	if page.verifyBtn then
		page.verifyBtn:SetShown(host)
	end
	page.leftPane:SetShown(true)
	page.rightPane:SetShown(host)
	page.tableWrap:SetParent(page.leftPane)
	page.tableWrap:ClearAllPoints()
	page.tableWrap:SetPoint("TOPLEFT", page.leftPane, "TOPLEFT", 8, -8)
	page.tableWrap:SetPoint("BOTTOMRIGHT", page.leftPane, "BOTTOMRIGHT", -8, 8)
	-- Top stack: the host keeps the status line below the full toolbar row;
	-- the peer shares the half-empty dropdown row and pulls the table up.
	local wrap = page.tableWrap
	local rowH = UIStyle.Size("target")
	page.count:ClearAllPoints()
	if host then
		page.count:SetPoint("TOPLEFT", wrap, "TOPLEFT", 2, -32)
	else
		-- Centred on the real 22-unit dropdown row (half of the target row height).
		page.count:SetPoint("LEFT", wrap, "TOPLEFT", 2, -(rowH / 2))
	end
	local headY = host and -50 or -34
	page.header:ClearAllPoints()
	page.header:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, headY)
	page.header:SetPoint("TOPRIGHT", wrap, "TOPRIGHT", -20, headY)
	page.list:ClearAllPoints()
	page.list:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, (host and -52 or -36) - rowH)
	page.list:SetPoint("BOTTOMRIGHT", wrap, "BOTTOMRIGHT", 0, 0)
	if host then
		ns.tool.layoutSplit(page.leftPane, page.rightPane, page, 0.665, 590)
		ns.standingsInspector.layout()
	else
		page.leftPane:ClearAllPoints()
		page.leftPane:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
		page.leftPane:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
	end
end

function view.build(page)
	view.page = page
	local rowH = UIStyle.Size("target")
	local left, right = ns.tool.createSplitPanes(page, ns.tool.window, 0.665, 590)
	page.leftPane, page.rightPane = left, right
	local wrap = CreateFrame("Frame", nil, left)
	page.tableWrap = wrap
	page.count = UIStyle.Text(wrap, "small", "LEFT")
	page.count:SetTextColor(UIStyle.Color("dim"))
	page.count:SetPoint("TOPLEFT", wrap, "TOPLEFT", 2, -32)
	page.sessionStart = UIStyle.Text(wrap, "small", "LEFT")
	page.sessionStart:SetTextColor(UIStyle.Color("dim"))
	page.sessionStart:SetPoint("LEFT", page.count, "RIGHT", 12, 0)
	page.lock = UIStyle.Text(wrap, "small", "LEFT")
	page.lock:SetTextColor(UIStyle.Color("bad"))
	page.lock:SetPoint("LEFT", page.sessionStart, "RIGHT", 10, 0)
	ns.standingsToolbar.build(page, wrap, view.sort)
	local header = CreateFrame("Frame", nil, wrap, "BackdropTemplate")
	header:SetHeight(rowH)
	header:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, -50)
	header:SetPoint("TOPRIGHT", wrap, "TOPRIGHT", -20, -50)
	UIStyle.Box(header, 0.45)
	header.title = UIStyle.Text(header, "body", "LEFT")
	header.title:SetTextColor(UIStyle.Color("titleYellow"))
	header.title:SetText("Raiders")
	header.title:SetPoint("LEFT", header, "LEFT", 12, 0)
	page.header = header
	for _, col in ipairs(srows.COLUMNS) do
		local label = srows.buildHeaderLabel(header, col)
		page["col" .. col.key] = label
		-- FontStrings take neither mouse nor focus: a bare overlay per header carries
		-- hover and controller focus into the shared header-tip renderer.
		local key = col.key
		local hit = CreateFrame("Button", nil, header)
		hit:SetPoint("TOPLEFT", label, "TOPLEFT", 0, 5)
		hit:SetPoint("BOTTOMRIGHT", label, "BOTTOMRIGHT", 0, -5)
		ns.tooltips.bind(hit, function(self)
			ns.tooltips.header(self, key)
		end)
		page["colHit" .. key] = hit
	end
	page.list = UIStyle.CreateScrollList(wrap, {
		rowHeight = rowH,
		spacing = 4,
		padding = 4,
		barGap = 16,
		combat = true,
		isSelected = function(item)
			return item ~= nil and view.selectedTarget == item.name
		end,
		buildRow = srows.buildRow,
		bindRow = function(row, item)
			srows.bindRow(row, item, view.selectedTarget, listWidth())
		end,
		onSelect = function(item)
			if item and item.name then
				view.select(item.name)
			end
		end,
	})
	page.list:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, -(52 + rowH))
	page.list:SetPoint("BOTTOMRIGHT", wrap, "BOTTOMRIGHT", 0, 0)
	page.region = page.list
	page.empty = UIStyle.Text(page.list, "body", "CENTER")
	page.empty:SetTextColor(UIStyle.Color("dim"))
	page.empty:SetPoint("CENTER", 0, 0)
	page.empty:SetText("No group members yet.")
	ns.standingsInspector.build(right, page, {
		onCommit = function()
			view.refresh()
		end,
		onCancel = function()
			view.refresh()
		end,
	})
	view.layout()
	ns.standingsToolbar.update(page, view.sort)
end

function view.onResize()
	view.layout()
	if view.page and view.page.list then
		view.page.list:RepaintRows()
	end
end

function view.refresh()
	local page = view.page
	if not page then
		return
	end
	view.layout()
	local items = view.items()
	local focused = resolveSelection(items)
	page.list:SetItems(items, true)
	page.count:SetText(#items .. " Active")
	page.sessionStart:SetText(srows.sessionStartText(ns.session.sessionStart and ns.session.sessionStart() or 0))
	local loading = ns.session and ns.session.loading == true
	page.empty:SetText(loading and "Standings are loading..." or "No group members yet.")
	page.empty:SetShown(#items == 0)
	local host = ns.canHost()
	if loading then
		page.lock:SetText("Standings are loading...")
	else
		page.lock:SetText(not host and "Read-only (Master Looter only)" or "")
	end
	ns.standingsInspector.sync({ focused = focused, host = host, canEdit = canEdit() })
	ns.standingsToolbar.update(page, view.sort)
	if ns.toolfocus then
		ns.toolfocus.rebuild("standings", true)
	end
end

ns.tool.register("standings", view)

-- Combat start/end refreshes the view so the Inspector lock line and the
-- mutating controls track the lockdown without waiting for another refresh.
ns.on("PLAYER_REGEN_DISABLED", function()
	view.refresh()
end)
ns.on("PLAYER_REGEN_ENABLED", function()
	view.refresh()
end)
