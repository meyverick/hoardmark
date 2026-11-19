-- standings_view.lua -- Track B IP Standings tab: host-adaptive 2-pane split (50% sortable
-- WowScrollBoxList table on leftPane, Inspector on rightPane) collapsing cleanly to full-width
-- 1-pane read-only view for non-host peers.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle
local srows = ns.standingsRows

local view = {
	sort = { key = srows.DEFAULT_SORT.key, dir = srows.DEFAULT_SORT.dir },
	isSplit = ns.canHost,
}
ns.standingsView = view

local NUM_COLS = {
	{ "tickets", "Tickets", 60, 10, 0 },
	{ "ip", "IP", 54, 10, 68 },
	{ "ilvl", "iLvl", 86, 10, 130 },
}

local SORT_COLS = {
	{ key = "tickets", label = "Tickets" },
	{ key = "ip", label = "IP" },
	{ key = "ilvlCur", label = "iLvl: current" },
	{ key = "ilvlMax", label = "iLvl: max" },
	{ key = "name", label = "Name" },
}
local SORT_DIRS = {
	{ key = "desc", label = "Descending" },
	{ key = "asc", label = "Ascending" },
}
local SORT_COL_LABEL = {
	tickets = "Tickets",
	ip = "IP",
	ilvlCur = "iLvl: current",
	ilvlMax = "iLvl: max",
	name = "Name",
}
local SORT_DIR_LABEL = { desc = "Descending", asc = "Ascending" }

local function canEdit()
	return ns.canHost() and not ns.mut.drawOpen() and not (ns.session and ns.session.loading)
end

local function listWidth()
	local page = view.page
	if not (page and page.list) then
		return 320
	end
	local w = page.list:GetWidth()
	return (w and w > 40) and (w - 20) or (ns.canHost() and 340 or 680)
end

function view.select(target)
	view.selectedTarget = target
	view.refresh()
end

function view.items()
	return srows.sort(srows.build(srows.presentNames()), view.sort.key, view.sort.dir)
end

local function updateSortDrops(page)
	if page.sortColDrop and page.sortColDrop.SetDefaultText then
		page.sortColDrop:SetDefaultText(SORT_COL_LABEL[view.sort.key] or "Tickets")
	end
	if page.sortDirDrop and page.sortDirDrop.SetDefaultText then
		page.sortDirDrop:SetDefaultText(SORT_DIR_LABEL[view.sort.dir] or "Descending")
	end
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
	local host = ns.canHost()
	if page.syncBtn then
		page.syncBtn:SetShown(host)
	end
	if page.verifyBtn then
		page.verifyBtn:SetShown(host)
	end
	page.leftPane:SetShown(host)
	page.rightPane:SetShown(host)
	ns.tool.syncInset("standings")
	local parent = host and page.leftPane or page
	page.tableWrap:SetParent(parent)
	page.tableWrap:ClearAllPoints()
	local pad = host and 8 or 0
	page.tableWrap:SetPoint("TOPLEFT", parent, "TOPLEFT", pad, -pad)
	page.tableWrap:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -pad, pad)
	if host then
		ns.tool.layoutSplit(page.leftPane, page.rightPane, page, 0.50)
		ns.standingsInspector.layout()
	end
end

function view.build(page)
	view.page = page
	local rowH = UIStyle.Size("target")
	local left, right = ns.tool.createSplitPanes(page, ns.tool.window)
	page.leftPane, page.rightPane = left, right
	local wrap = CreateFrame("Frame", nil, left)
	page.tableWrap = wrap
	page.count = UIStyle.Text(wrap, "small", "dim")
	page.count:SetPoint("TOPLEFT", wrap, "TOPLEFT", 2, -32)
	page.sessionStart = UIStyle.Text(wrap, "small", "dim")
	page.sessionStart:SetPoint("LEFT", page.count, "RIGHT", 12, 0)
	page.lock = UIStyle.Text(wrap, "small", "bad")
	page.lock:SetPoint("LEFT", page.sessionStart, "RIGHT", 10, 0)
	page.sortDirDrop = UIStyle.CreateDropdown(wrap, 108, {
		defaultText = "Descending",
		tag = "MENU_LR_SORT_DIR",
		choices = SORT_DIRS,
		getSelected = function()
			return view.sort.dir
		end,
		onSelect = function(dir)
			view.sort.dir = dir
			view.refresh()
		end,
	})
	page.sortDirDrop:SetPoint("TOPRIGHT", wrap, "TOPRIGHT", 0, 0)
	page.sortColDrop = UIStyle.CreateDropdown(wrap, 92, {
		defaultText = "Tickets",
		tag = "MENU_LR_SORT_COL",
		choices = SORT_COLS,
		getSelected = function()
			return view.sort.key
		end,
		onSelect = function(key)
			view.sort.key = key
			view.refresh()
		end,
	})
	page.sortColDrop:SetPoint("RIGHT", page.sortDirDrop, "LEFT", -6, 0)
	page.syncBtn = UIStyle.CreateButton(wrap, "Sync", 52, function()
		if UIStyle.Locked() then
			ns.print("not available in combat")
			return
		end
		if ns.ilvl and ns.ilvl.requestSync() then
			view.refresh()
		end
	end)
	page.syncBtn:SetPoint("RIGHT", page.sortColDrop, "LEFT", -6, 0)
	page.verifyBtn = UIStyle.CreateButton(wrap, "Verify", 60, function()
		if UIStyle.Locked() then
			ns.print("not available in combat")
			return
		end
		if ns.ilvl and ns.ilvl.requestVerify() then
			view.refresh()
		end
	end)
	page.verifyBtn:SetPoint("RIGHT", page.syncBtn, "LEFT", -6, 0)
	ns.tool.alignActions(page.sortDirDrop, page.sortColDrop)
	local header = CreateFrame("Frame", nil, wrap)
	header:SetHeight(rowH)
	header:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, -50)
	header:SetPoint("TOPRIGHT", wrap, "TOPRIGHT", -20, -50)
	header.bg = header:CreateTexture(nil, "BACKGROUND")
	header.bg:SetAtlas("common-button-list-collapseExpand", false)
	header.bg:SetAllPoints(header)
	header.title = UIStyle.Text(header, "body", "voice")
	header.title:SetText("Raiders")
	header.title:SetPoint("LEFT", header, "LEFT", 12, 0)
	page.header = header
	for _, col in ipairs(NUM_COLS) do
		local label = srows.buildHeaderLabel(header, col[2], col[3], col[5], col[4])
		page["col" .. col[1]] = label
		-- FontStrings take neither mouse nor focus: a bare overlay per header carries
		-- hover and controller focus into the shared header-tip renderer.
		local key = col[1]
		local hit = CreateFrame("Button", nil, header)
		hit:SetAllPoints(label)
		UIStyle.Interactive(hit, function() end)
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
		blizzardRow = true,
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
	page.empty = UIStyle.Text(page.list, "body", "dim")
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
	updateSortDrops(page)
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
	updateSortDrops(page)
	if ns.toolfocus then
		ns.toolfocus.rebuild("standings", true)
	end
end

function view.zones()
	local page, fm = view.page, ns.toolfocus and ns.toolfocus.fm
	local zones = {
		{
			name = "sort",
			controls = { page.syncBtn, page.verifyBtn, page.sortColDrop, page.sortDirDrop },
			columns = 4,
		},
		{
			name = "headers",
			controls = { page.colHitilvl, page.colHitip, page.colHittickets },
			columns = 3,
		},
	}
	if #page.list.items > 0 then
		zones[#zones + 1] = page.list:ZoneSpec(fm, "rows")
	end
	if ns.canHost() then
		for _, z in ipairs(ns.standingsInspector.zones()) do
			zones[#zones + 1] = z
		end
	end
	return zones
end

function view.default()
	local page = view.page
	return (page.list and (page.list:RowForIndex(1) or page.list.focusProxy)) or page.sortColDrop
end

function view.legend()
	if ns.canHost() then
		return {
			{ button = "PADLTRIGGER", key = "Wheel", verb = "Step x10 / Scroll" },
			{ button = "PAD1", key = "Enter", verb = "Sync, Verify selected" },
		}
	end
	return {}
end

ns.tool.register("standings", view)
