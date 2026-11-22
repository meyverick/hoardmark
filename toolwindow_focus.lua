-- toolwindow_focus.lua -- single UIFocus manager for the Tool Window: binds the tab rail to
-- shoulders (PADLSHOULDER/PADRSHOULDER), binds PADBACK to Move mode, switches per-page zones and
-- binds without re-hooking OnEnter on pooled controls, and feeds the bottom legend.

local ns = _G.Hoardmark
local UIStyle, UIFocus = ns.UIStyle, ns.UIFocus

local focus = { pages = {}, managers = {}, activeKey = nil, fm = nil }
ns.toolfocus = focus

local tool

local function emptyPage()
	return { zones = {}, zone = 1, index = 1, default = nil, lastFocus = nil, backs = {}, binds = {}, bindOrder = {} }
end

local function ensurePage(key)
	if not focus.pages[key] then
		focus.pages[key] = emptyPage()
	end
	return focus.pages[key]
end

local function hookControl(control)
	if control._lrFocusHooked then
		return
	end
	control._lrFocusHooked = true
	-- parity-ok: mirrors controller focus ring to mouseover across pooled zones without leaking duplicate OnEnter hooks
	control:HookScript("OnEnter", function(c)
		local fm = focus.fm
		if fm and not fm.driving then
			local moved = c.mouseMoved
			c.mouseMoved = nil
			if moved == nil then
				moved = UIStyle.MouseMoved()
			end
			if moved then
				fm.keyDriven = false
				UIStyle.SetInputMode("mouse")
			end
			if moved or (UIStyle.inputMode == "mouse" and not fm.keyDriven) then
				fm:Focus(c)
			end
		end
	end)
end

local function saveFmToPage(key)
	local fm, state = focus.fm, key and focus.pages[key]
	if not fm or not state then
		return
	end
	state.zone, state.index = fm.zone, fm.index
	state.default, state.lastFocus = fm.default, fm.lastFocus
	state.backs = fm.backs
end

local function applyPageToFm(key)
	local fm, state = focus.fm, ensurePage(key)
	if not fm then
		return
	end
	fm.zones = state.zones
	fm.zone = state.zone
	fm.index = state.index
	fm.default = state.default
	fm.lastFocus = state.lastFocus
	fm.backs = state.backs
	fm.binds = state.binds
	fm.bindOrder = state.bindOrder
end

local function applyBaseBinds(fm, key, state)
	state.binds, state.bindOrder = {}, {}
	fm.binds, fm.bindOrder = state.binds, state.bindOrder
	if not tool.isSubpage(key) and tool.window.rail then
		fm:BindRail(tool.window.rail)
	end
	fm:Bind("PADBACK", function()
		if fm:BeginMove(tool.window.save, tool.window.default) then
			focus.refreshLegend()
		end
	end, "Move Window", { padOnly = true })
	local view = tool.views[key]
	if view and view.binds then
		view.binds(fm)
	end
end

-- Build or refresh `key`'s focus zones from its view without duplicating OnEnter hooks.
function focus.rebuild(key, keep)
	local fm, view = focus.fm, tool.views[key]
	if not fm then
		return
	end
	local state = ensurePage(key)
	local prevZone, prevIndex = state.zone, state.index
	state.zones = {}
	if view and view.zones then
		for _, spec in ipairs(view.zones()) do
			local controls = {}
			for _, control in ipairs(spec.controls or {}) do
				controls[#controls + 1] = control
				control.focusZone = #state.zones + 1
				control.focusIndex = #controls
				hookControl(control)
			end
			if #controls > 0 then
				state.zones[#state.zones + 1] = {
					name = spec.name,
					controls = controls,
					columns = spec.columns or 1,
					onEnter = spec.onEnter,
					move = spec.move,
				}
			end
		end
	end
	local default = view and view.default and view.default()
	if not default and state.zones[1] then
		default = state.zones[1].controls[1]
	end
	state.default = default
	if keep and state.zones[prevZone] and #state.zones[prevZone].controls > 0 then
		state.zone = prevZone
		state.index = math.max(1, math.min(prevIndex, #state.zones[prevZone].controls))
		state.lastFocus = state.zones[prevZone].controls[state.index]
	else
		state.zone = 1
		state.index = 1
		state.lastFocus = default
	end
	applyBaseBinds(fm, key, state)
	if focus.activeKey == key then
		applyPageToFm(key)
		if fm.open and fm:Current() then
			fm:Focus(fm:Current())
		end
	end
end

function focus.legendEntries()
	if not focus.fm then
		return {}
	end
	local cur = focus.fm:Current()
	local base = {
		{ button = "PAD2", key = "Esc", verb = "Back" },
	}
	if not (cur and cur.selectable == false) then
		table.insert(base, 1, { button = "PAD1", key = "Enter", verb = "Select" })
	end
	local entries = focus.fm:LegendEntries(base)
	local view = tool.views[tool.active]
	if view and view.legend then
		for _, entry in ipairs(view.legend()) do
			local replaced = false
			for i, existing in ipairs(entries) do
				if existing.button == entry.button then
					entries[i] = entry
					replaced = true
					break
				end
			end
			if not replaced then
				entries[#entries + 1] = entry
			end
		end
	end
	return entries
end

function focus.refreshLegend()
	if tool.window and tool.window.legend then
		tool.window.legend:Set(focus.legendEntries())
	end
end

function focus.enter(key)
	if focus.activeKey and focus.activeKey ~= key then
		saveFmToPage(focus.activeKey)
	end
	if focus.fm and focus.fm.moving then
		focus.fm.moving.cancel()
		focus.fm.moving = nil
	end
	focus.activeKey = key
	focus.rebuild(key, false)
	applyPageToFm(key)
	if
		focus.fm
		and (UIStyle.inputMode == "pad" or focus.fm.keyDriven or focus.fm.wasOpen)
		and tool.window:IsShown()
	then
		focus.fm:Open()
	end
	focus.refreshLegend()
end

-- Explicit gamepad activation inside the tool window.
function focus.step()
	if focus.fm and not UIStyle.InCombat() then
		return focus.fm:Open()
	end
	return false
end

function focus.attach(owner)
	tool = owner
	local window = tool.window
	local fm = UIFocus.New(window)
	focus.fm = fm
	focus.activeKey = tool.active or "standings"
	setmetatable(focus.managers, {
		__index = function()
			return fm
		end,
	})
	local baseFocus = fm.Focus
	function fm:Focus(ctrl)
		local prev = self:Current()
		local prevSel = prev and prev.selectable
		baseFocus(self, ctrl)
		local cur = self:Current()
		local curSel = cur and cur.selectable
		if prevSel ~= curSel or (cur and curSel == false) or (prev and prevSel == false) then
			focus.refreshLegend()
		end
	end
	local baseMove = fm.Move
	function fm:Move(dx, dy)
		local zone = self.zones[self.zone]
		local view = tool.views[focus.activeKey]
		if view and view.edge and zone and #zone.controls > 0 and dy ~= 0 then
			local cols = zone.columns or 1
			local atTop = dy > 0 and self.index <= cols
			local atBottom = dy < 0 and self.index > (#zone.controls - cols)
			if (atTop or atBottom or math.abs(dy) > 1) and view.edge(dx, dy, self.zone, self.index, zone.name) then
				return
			end
		end
		baseMove(self, dx, dy)
	end
	window:HookScript("OnMouseDown", function()
		if UIStyle.inputMode == "pad" then
			focus.step()
		end
	end)
	window:HookScript("OnHide", function()
		focus.refreshLegend()
	end)
	ns.on("GAME_PAD_ACTIVE_CHANGED", focus.refreshLegend)
	ns.on("GAME_PAD_DISCONNECTED", focus.refreshLegend)
	return focus
end
