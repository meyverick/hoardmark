-- standings_toolbar.lua -- the Standings toolbar: Verify, sort column and sort direction in one
-- left-chained row at the table's top left. Without host controls the sort column takes the first slot.
-- There is no Sync control: member facts stay current without it (D10).

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local toolbar = {}
ns.standingsToolbar = toolbar

local SORT_COLS = {
	{ key = "need", label = "Need" },
	{ key = "ilvlCur", label = "iLvl" },
	{ key = "name", label = "Name" },
}
local SORT_DIRS = {
	{ key = "desc", label = "Descending" },
	{ key = "asc", label = "Ascending" },
}
local SORT_COL_LABEL = {
	need = "Need",
	ilvlCur = "iLvl",
	name = "Name",
}
local SORT_DIR_LABEL = { desc = "Descending", asc = "Ascending" }

-- Chain the row from the wrap's top left (D6): Verify, sort column, sort direction, 6 apart.
function toolbar.anchor(page, host)
	if not (page and page.verifyBtn and page.sortColDrop and page.sortDirDrop) then
		return
	end
	page.verifyBtn:ClearAllPoints()
	page.sortColDrop:ClearAllPoints()
	page.sortDirDrop:ClearAllPoints()
	if host then
		page.verifyBtn:SetPoint("TOPLEFT", page.tableWrap, "TOPLEFT", 0, 0)
		page.sortColDrop:SetPoint("LEFT", page.verifyBtn, "RIGHT", 6, 0)
		page.sortDirDrop:SetPoint("LEFT", page.sortColDrop, "RIGHT", 6, 0)
	else
		page.sortDirDrop:SetPoint("TOPRIGHT", page.tableWrap, "TOPRIGHT", 0, 0)
		page.sortColDrop:SetPoint("RIGHT", page.sortDirDrop, "LEFT", -6, 0)
	end
end

-- Show the current sort column and direction as the dropdown texts.
function toolbar.update(page, sort)
	if page.sortColDrop and page.sortColDrop.SetDefaultText then
		page.sortColDrop:SetDefaultText(SORT_COL_LABEL[sort.key] or "Need")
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
		-- Verify pulls versions; nothing else pulls from this toolbar.
		local acted = false
		if ns.ilvl and type(ns.ilvl[action]) == "function" then
			acted = ns.ilvl[action]()
		end
		if acted then
			ns.standingsView.refresh()
		end
	end
end

-- Build the three controls on `wrap` for `page`; `sort` is the view's { key, dir } table.
function toolbar.build(page, wrap, sort)
	-- combat=true: the handler's own Locked() guard runs and names the refusal
	-- ("not available in combat") instead of the engine Guard swallowing it silently.
	page.verifyBtn = UIStyle.CreateButton(wrap, "Verify", 60, pull("requestVerify"), { combat = true })
	-- Wide enough for the longest option ("Descending", 10 chars at 6 units)
	-- plus the template's left inset and arrow.
	page.sortColDrop = UIStyle.CreateDropdown(wrap, 112, {
		defaultText = "Need",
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
	-- Sort labels sit left-aligned with cell padding (the gold chevron stays at the right).
	for _, dd in ipairs({ page.sortColDrop, page.sortDirDrop }) do
		if dd.Text and dd.Text.SetJustifyH then
			dd.Text:SetJustifyH("LEFT")
			dd.Text:ClearAllPoints()
			dd.Text:SetPoint("LEFT", dd, "LEFT", UIStyle.Size("rhythm"), 0)
			dd.Text:SetPoint("RIGHT", dd, "RIGHT", -20, 0)
		end
	end
	toolbar.anchor(page, ns.canHost())
end
