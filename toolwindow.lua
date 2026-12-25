-- toolwindow.lua -- FlareUI Left-Nav 3-Column Heavy Bronze HoardmarkTool window (1100x540 min):
-- circular header logo, grouped RingIcon nav rail (Loot [host-only], Ledger, System), bare
-- middle workspace hosting split or single dark bronze panes, and PadNav spatial navigation.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local tool = {
	WIDTH = 1100,
	HEIGHT = 540,
	MIN_WIDTH = 1100,
	MIN_HEIGHT = 540,
	LEFT_WIDTH = 164,
	DEFAULT_POS = { point = "LEFT", x = 32, y = 0 },
	TABS = {
		{ key = "create", label = "Create", host = true, icon = "Interface\\ICONS\\INV_SideTab_GroupFinder_c60" },
		{ key = "config", label = "Config", host = true, icon = "Interface\\ICONS\\INV_SideTab_Bank_c60" },
		{ key = "standings", label = "Standings", icon = "Interface\\ICONS\\INV_SideTab_Currency_c60" },
		{ key = "history", label = "History", icon = "Interface\\ICONS\\INV_SideTab_QuestLog_c60" },
		{ key = "logs", label = "Logs", icon = "Interface\\ICONS\\INV_SideTab_Stats_c60" },
		{ key = "settings", label = "Settings", icon = "Interface\\ICONS\\INV_SideTab_Professions_c60" },
	},
	NAV_GROUPS = {
		{
			label = "Loot",
			items = {
				{ key = "create", label = "Create", icon = "Interface\\ICONS\\INV_SideTab_GroupFinder_c60" },
				{ key = "config", label = "Config", icon = "Interface\\ICONS\\INV_SideTab_Bank_c60" },
			},
		},
		{
			label = "Ledger",
			items = {
				{ key = "standings", label = "Standings", icon = "Interface\\ICONS\\INV_SideTab_Currency_c60" },
				{ key = "history", label = "History", icon = "Interface\\ICONS\\INV_SideTab_QuestLog_c60" },
				{ key = "logs", label = "Logs", icon = "Interface\\ICONS\\INV_SideTab_Stats_c60" },
			},
		},
		{
			label = "System",
			items = {
				{ key = "settings", label = "Settings", icon = "Interface\\ICONS\\INV_SideTab_Professions_c60" },
			},
		},
	},
	SUBPAGES = {},
	views = {},
	active = nil,
	activeTab = nil,
	returnTab = nil,
}
ns.tool = tool
ns.toolrail.attachHelpers(tool)

function tool.isSubpage(key)
	return tool.SUBPAGES[key] == true
end

local function mountView(key, view)
	if not tool.window or not view or not view.build then
		return
	end
	local page = tool.window.pages[key]
	if page and not page._built then
		page._built = true
		view.build(page, tool.window)
	end
end

function tool.register(key, view)
	tool.views[key] = view
	mountView(key, view)
end

local function syncRail()
	local w = tool.window
	if not (w and w.nav) then
		return
	end
	local host = ns.canHost()
	w.nav:SetItemVisible("create", host)
	w.nav:SetItemVisible("config", host)
	local active = (tool.activeTab and tool.isVisibleTab(tool.activeTab)) and tool.activeTab or "standings"
	w.nav:SetActive(active)
end

local function showPage(key)
	for k, page in pairs(tool.window.pages) do
		page:SetShown(k == key)
	end
end

function tool.refresh()
	local view = tool.views[tool.active]
	if view and view.refresh then
		view.refresh()
	end
	if tool.focus then
		tool.focus.rebuild(tool.active, true)
	end
end

function tool.select(key)
	if not tool.window then
		return
	end
	if not tool.isVisibleTab(key) then
		key = "standings"
	end
	tool.active, tool.activeTab, tool.returnTab = key, key, nil
	showPage(key)
	if tool.window.nav then
		tool.window.nav:SetActive(key)
	end
	tool.window.header:SetText(key == "create" and tool.creationHeader() or tool.headerFor(key))
	tool.refresh()
end

function tool.openSubpage(key, opts)
	if not tool.isSubpage(key) then
		return false
	end
	tool.build()
	if not tool.isSubpage(tool.active) then
		tool.returnTab = tool.activeTab or "standings"
	end
	if not tool.window:IsShown() then
		tool.window:Show()
	end
	tool.active = key
	showPage(key)
	tool.window.header:SetText((opts and opts.header) or tool.headerFor(key))
	tool.refresh()
	return true
end

function tool.closeSubpage(cancelled)
	if not tool.isSubpage(tool.active) then
		return
	end
	local view = tool.views[tool.active]
	if cancelled and view and view.onCancel then
		view.onCancel()
	end
	local back = tool.returnTab
	if not back or not tool.isVisibleTab(back) then
		back = "standings"
	end
	tool.select(back)
end

function tool.cycle(step)
	local tabs = tool.visibleTabs()
	local current = tool.activeTab or tool.active
	for index, tab in ipairs(tabs) do
		if tab.key == current then
			local nextTab = tabs[(index - 1 + step) % #tabs + 1]
			tool.select(nextTab.key)
			return nextTab.key
		end
	end
end

local function buildPage(window, key)
	local page = CreateFrame("Frame", nil, window.content)
	page:SetAllPoints(window.content)
	page:Hide()
	window.pages[key], window[key] = page, page
	mountView(key, tool.views[key])
	return page
end

local function onWindowResize(window)
	local view = tool.views[tool.active]
	if view and view.onResize then
		view.onResize(window)
	end
	tool.refresh()
end

function tool.build()
	if tool.window then
		return tool.window
	end
	local ownVersion = (ns.ilvl and ns.ilvl.ownVersion()) or ""
	local window = UIStyle.CreateWindow(
		"HoardmarkTool",
		tool.WIDTH,
		tool.HEIGHT,
		"Hoardmark",
		ns.settings.windowSave("tool"),
		tool.DEFAULT_POS,
		{
			columns = true,
			leftWidth = tool.LEFT_WIDTH,
			rightWidth = 0,
			bareMiddle = true,
			logo = "Interface\\AddOns\\Hoardmark\\media\\icon.tga",
			version = ownVersion ~= "" and ("v" .. ownVersion) or "",
			resizable = true,
			minWidth = tool.MIN_WIDTH,
			minHeight = tool.MIN_HEIGHT,
			onResize = onWindowResize,
		}
	)
	tool.window = ns.ui.track(window)
	UIStyle.Watch(window, false)
	window.pages = {}

	window.header = UIStyle.Text(window, "goldSmall", "LEFT")
	window.header:SetPoint("LEFT", window.version, "RIGHT", 16, -4)
	window.header:SetPoint("RIGHT", window.close, "LEFT", -8, -4)
	if window.header.SetWordWrap then
		window.header:SetWordWrap(false)
	end

	local nav = UIStyle.CreateNavList(window.leftBox, tool.NAV_GROUPS, function(key)
		tool.select(key)
	end, { width = tool.LEFT_WIDTH - 12 })
	window.nav = nav
	window.leftBox.nav = nav
	window.rail = nav -- preserve HoardmarkTool.rail.<tab> dot-path compatibility
	for k, btn in pairs(nav.buttons or {}) do
		nav[k] = btn
	end

	for _, tab in ipairs(tool.TABS) do
		buildPage(window, tab.key)
	end
	if ns.settings and ns.settings.view and not tool.views.settings then
		tool.register("settings", ns.settings.view)
	end
	tool.focus = ns.toolfocus.attach(tool)
	syncRail()
	window:HookScript("OnShow", function()
		syncRail()
		local target = tool.pendingTab or tool.active or "standings"
		if not tool.isSubpage(target) then
			tool.select(target)
		end
	end)
	return window
end

function tool.open(key)
	tool.build()
	local target = key or tool.activeTab or "standings"
	if not tool.isVisibleTab(target) then
		target = "standings"
	end
	tool.pendingTab = target
	tool.window:Show()
	tool.select(target)
	tool.pendingTab = nil
end

function tool.toggle()
	tool.build()
	if tool.window:IsShown() then
		tool.window:Hide()
	else
		tool.open()
	end
end

function tool.collapse()
	if tool.window and tool.window:IsShown() then
		tool.window:Hide()
	end
end

function tool.onRoleChange()
	if not tool.window then
		return
	end
	syncRail()
	if not ns.canHost() then
		ns.dispatch("ROLE_LOST")
		if tool.active == "create" or tool.active == "config" or tool.isSubpage(tool.active) then
			if tool.isSubpage(tool.active) then
				tool.closeSubpage(true)
			else
				tool.select("standings")
			end
		end
	end
	tool.refresh()
end

ns.on("DRAW_STARTED", tool.collapse)
ns.on("ROLE_CHANGED", tool.onRoleChange)
ns.on("GROUP_ROSTER_UPDATE", tool.onRoleChange)
ns.on("LEDGER_CHANGED", tool.refresh)
ns.on("PROFILE_BOUND", tool.refresh)
ns.on("ILVL_CHANGED", tool.refresh)
ns.on("PROFILE_CHANGED", tool.refresh)
ns.on("DRAW_FINISHED", tool.refresh)
ns.on("DRAW_LOCKED", tool.refresh)
ns.on("PLAYER_LOGIN", function()
	tool.build()
end)

ns.commands.open = function()
	tool.open()
end
