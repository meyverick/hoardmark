-- standings_toolbar.lua -- the Standings toolbar: Verify, Sync, sort column and sort direction in one
-- left-chained row at the table's top left. Without host controls the sort column takes the first slot.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local toolbar = {}
ns.standingsToolbar = toolbar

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

-- Chain the row from the wrap's top left (D6): Verify, Sync, sort column, sort direction, 6 apart.
function toolbar.anchor(page, host)
	if not (page and page.verifyBtn and page.syncBtn and page.sortColDrop and page.sortDirDrop) then
		return
	end
	page.verifyBtn:ClearAllPoints()
	page.syncBtn:ClearAllPoints()
	page.sortColDrop:ClearAllPoints()
	page.sortDirDrop:ClearAllPoints()
	if host then
		page.verifyBtn:SetPoint("TOPLEFT", page.tableWrap, "TOPLEFT", 0, 0)
		page.syncBtn:SetPoint("LEFT", page.verifyBtn, "RIGHT", 6, 0)
		page.sortColDrop:SetPoint("LEFT", page.syncBtn, "RIGHT", 6, 0)
		page.sortDirDrop:SetPoint("LEFT", page.sortColDrop, "RIGHT", 6, 0)
	else
		page.sortDirDrop:SetPoint("TOPRIGHT", page.tableWrap, "TOPRIGHT", 0, 0)
		page.sortColDrop:SetPoint("RIGHT", page.sortDirDrop, "LEFT", -6, 0)
	end
end

-- Show the current sort column and direction as the dropdown texts.
function toolbar.update(page, sort)
	if page.sortColDrop and page.sortColDrop.SetDefaultText then
		page.sortColDrop:SetDefaultText(SORT_COL_LABEL[sort.key] or "Tickets")
	end
	if page.sortDirDrop and page.sortDirDrop.SetDefaultText then
		page.sortDirDrop:SetDefaultText(SORT_DIR_LABEL[sort.dir] or "Descending")
	end
end

local function pull(action)
	return function()
		if UIStyle.Locked() then
			ns.print("not available in combat")
			return
		end
		if ns.ilvl and ns.ilvl[action]() then
			if action == "requestSync" and ns.profile and ns.profile.requestSync then
				ns.profile.requestSync()
			end
			ns.standingsView.refresh()
		end
	end
end

-- Build the four controls on `wrap` for `page`; `sort` is the view's { key, dir } table.
function toolbar.build(page, wrap, sort)
	-- combat=true: the handler's own Locked() guard runs and names the refusal
	-- ("not available in combat") instead of the engine Guard swallowing it silently.
	page.verifyBtn = UIStyle.CreateButton(wrap, "Verify", 60, pull("requestVerify"), { combat = true })
	page.syncBtn = UIStyle.CreateButton(wrap, "Sync", 52, pull("requestSync"), { combat = true })
	-- Wide enough for the longest option: "iLvl: current" (13 chars at 6 units)
	-- plus the template's left inset and arrow take roughly 34 units.
	page.sortColDrop = UIStyle.CreateDropdown(wrap, 112, {
		defaultText = "Tickets",
		tag = "MENU_LR_SORT_COL",
		choices = SORT_COLS,
		getSelected = function()
			return sort.key
		end,
		onSelect = function(key)
			sort.key = key
			ns.standingsView.refresh()
		end,
	})
	page.sortDirDrop = UIStyle.CreateDropdown(wrap, 108, {
		defaultText = "Descending",
		tag = "MENU_LR_SORT_DIR",
		choices = SORT_DIRS,
		getSelected = function()
			return sort.dir
		end,
		onSelect = function(dir)
			sort.dir = dir
			ns.standingsView.refresh()
		end,
	})
	page.sortColDrop:SetHeight(UIStyle.Size("target"))
	page.sortDirDrop:SetHeight(UIStyle.Size("target"))
	toolbar.anchor(page, ns.canHost())
end
