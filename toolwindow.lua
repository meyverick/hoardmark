-- toolwindow.lua -- Track B HoardmarkTool frame (780x520u PortraitFrameTemplateNoCloseButton): external
-- LargeSideTabButtonTemplate rail (Create, Config, Standings, Logs, Settings), 120ms ShowPage
-- cross-fades (plus inline Reason/Envelope), inset split helper, 0.92/0.25 presence, and legend.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local tool = {
	WIDTH = 780,
	HEIGHT = 520,
	MIN_WIDTH = 780, -- equals WIDTH: window never resizes below its default size
	MIN_HEIGHT = 520, -- equals HEIGHT: window never resizes below its default size
	TAB_WIDTH = 56,
	DEFAULT_POS = { point = "LEFT", x = 32, y = 0 },
	TABS = {
		{ key = "create", label = "Create", host = true, icon = "Interface\\ICONS\\INV_SideTab_GroupFinder_c60" },
		{ key = "config", label = "Config", host = true, icon = "Interface\\ICONS\\INV_SideTab_Bank_c60" },
		{ key = "standings", label = "Standings", icon = "Interface\\ICONS\\INV_SideTab_Currency_c60" },
		{ key = "logs", label = "Logs", icon = "Interface\\ICONS\\INV_SideTab_Stats_c60" },
		{ key = "settings", label = "Settings", icon = "Interface\\ICONS\\INV_SideTab_Professions_c60" },
	},
	SUBPAGES = { envelope = true },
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
	ns.toolrail.sync(tool.window, tool.TABS, tool.isVisibleTab, tool.activeTab)
end

function tool.refresh()
	local view = tool.views[tool.active]
	if view and view.refresh then
		view.refresh()
	end
	if tool.focus then
		tool.focus.refreshLegend()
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
	tool.syncInset(key)
	UIStyle.ShowPage(tool.window.pages, key)
	tool.window.rail:SetActive(key)
	tool.window.header:SetText(key == "create" and tool.creationHeader() or tool.headerFor(key))
	if tool.focus then
		tool.focus.enter(key)
	end
	tool.refresh()
	if ns.sound and ns.sound.play then
		ns.sound.play("lacquer")
	end
end

function tool.openSubpage(key, opts)
	if not tool.isSubpage(key) then
		return false
	end
	tool.build()
	if not tool.isSubpage(tool.active) then
		tool.returnTab = tool.activeTab or "standings"
	end
	if not tool.window:IsShown() or tool.window.dismissing then
		UIStyle.Open(tool.window)
	end
	tool.active = key
	tool.syncInset(key)
	UIStyle.ShowPage(tool.window.pages, key)
	tool.window.header:SetText((opts and opts.header) or tool.headerFor(key))
	if tool.focus then
		tool.focus.enter(key)
		tool.focus.fm:PushBack(function()
			tool.closeSubpage(true)
		end)
	end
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

-- Cycle among visible tabs cleanly (for tests and wrapped programmatic stepping).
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
	UIStyle.ClampSideTabs(window, tool.TAB_WIDTH)
	local view = tool.views[tool.active]
	if view and view.onResize then
		view.onResize(window)
	end
	tool.refresh()
	if tool.focus and tool.focus.fm and tool.focus.fm.open then
		tool.focus.rebuild(tool.active, true)
	end
end

function tool.build()
	if tool.window then
		return tool.window
	end
	local window = UIStyle.CreateWindow(
		"HoardmarkTool",
		tool.WIDTH,
		tool.HEIGHT,
		"Hoardmark",
		ns.settings.windowSave("tool"),
		tool.DEFAULT_POS,
		{
			portrait = "bag-main",
			resizable = true,
			minWidth = tool.MIN_WIDTH,
			minHeight = tool.MIN_HEIGHT,
			onResize = onWindowResize,
		}
	)
	tool.window = ns.ui.track(window)
	UIStyle.FitToScreen(window, tool.WIDTH + tool.TAB_WIDTH, tool.HEIGHT, window.save)
	UIStyle.ClampSideTabs(window, tool.TAB_WIDTH)
	UIStyle.Watch(window, false)
	window.pages = {}
	local base = window.shell
			and ((type(window.shell.NineSlice) == "table" and window.shell.NineSlice.GetFrameLevel and window.shell.NineSlice:GetFrameLevel()) or window.shell:GetFrameLevel())
		or window:GetFrameLevel()
	local lvl = base + 10
	window.headerBar = CreateFrame("Frame", nil, window)
	window.headerBar:SetFrameLevel(lvl)
	window.headerBar:SetPoint("TOPLEFT", window, "TOPLEFT", 68, -32)
	window.headerBar:SetPoint("TOPRIGHT", window, "TOPRIGHT", -18, -32)
	window.headerBar:SetHeight(22)
	window.header = UIStyle.Text(window.headerBar, "body", "voice")
	window.header:SetPoint("TOPLEFT", window.headerBar, "TOPLEFT", 0, -2)
	window.header:SetPoint("TOPRIGHT", window.headerBar, "TOPRIGHT", 0, -2)
	window.header:SetJustifyH("LEFT")
	window.rail = ns.toolrail.build(window, tool.TABS, tool.TAB_WIDTH, tool.select)
	window.legend = UIStyle.CreateLegend(window)
	window.legend:SetFrameLevel(lvl)
	window.legend:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", 12, 4)
	window.legend:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -26, 4)
	for _, tab in ipairs(tool.TABS) do
		buildPage(window, tab.key)
	end
	for _, key in ipairs({ "envelope" }) do
		buildPage(window, key)
	end
	if ns.settings and ns.settings.view and not tool.views.settings then
		tool.register("settings", ns.settings.view)
	end
	tool.focus = ns.toolfocus.attach(tool)
	syncRail()
	window:HookScript("OnShow", function()
		window:EnableKeyboard(true)
		if window.SetFocused then
			window:SetFocused(true)
		end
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
	UIStyle.Open(tool.window)
	tool.select(target)
	tool.pendingTab = nil
end

function tool.toggle()
	tool.build()
	if tool.window:IsShown() and not tool.window.dismissing then
		UIStyle.Dismiss(tool.window)
	else
		tool.open()
	end
end

-- Opening a Vote Card gracefully dismisses the Tool Window over 120ms so the stage stays clear.
function tool.collapse()
	if tool.window and tool.window:IsShown() then
		UIStyle.Dismiss(tool.window)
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

table.insert(UIStyle.keyboardListeners, function()
	if tool.focus then
		tool.focus.refreshLegend()
	end
end)

ns.on("DRAW_STARTED", tool.collapse)
ns.on("ROLE_CHANGED", tool.onRoleChange)
ns.on("GROUP_ROSTER_UPDATE", tool.onRoleChange)
ns.on("LEDGER_CHANGED", tool.refresh)
ns.on("PROFILE_BOUND", tool.refresh)
ns.on("ILVL_CHANGED", tool.refresh)
ns.on("DRAW_FINISHED", tool.refresh)
ns.on("DRAW_LOCKED", tool.refresh)
ns.on("PLAYER_LOGIN", function()
	tool.build()
end)

ns.commands.open = function()
	tool.open()
end
