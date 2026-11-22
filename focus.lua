-- ui-focus-template.lua -- engine part 10 of 11: focus.lua, copy as focus.lua after scrolllist.lua
-- `widgets_more.lua`. One focus for every input, a glide marker, a Back chain, Move mode, the legend, and
-- controller ownership: a window holds the controller only while the player is in it, and never in combat.
-- Button names: Blizzard_SharedXML/Shared/GamepadConstants.lua (PAD1 selects, PAD2 backs out).

local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle

-- PASS_UNHANDLED lets buttons the window does not use reach the player's bindings (confirm in game).
local UIFocus = { PASS_UNHANDLED = true, PAGE = 5, REPEAT_DELAY = 0.4, REPEAT_RATE = 0.08 }
ns.UIFocus = UIFocus

local MOVES = { PADDUP = { 0, 1 }, PADDDOWN = { 0, -1 }, PADDLEFT = { -1, 0 }, PADDRIGHT = { 1, 0 } }
local KEYS = { UP = "PADDUP", DOWN = "PADDDOWN", LEFT = "PADDLEFT", RIGHT = "PADDRIGHT", ENTER = "PAD1" }

local Manager = {}
Manager.__index = Manager
local managers = setmetatable({}, { __mode = "k" })

-- Held directions and adjust buttons repeat after a short pause, then speed up. One shared repeater.
local repeater = CreateFrame("Frame")
local function stopRepeat()
	repeater:SetScript("OnUpdate", nil)
end
local function startRepeat(action)
	local wait = UIFocus.REPEAT_DELAY
	repeater:SetScript("OnUpdate", function(_, dt)
		wait = wait - dt
		if wait <= 0 then
			wait = UIFocus.REPEAT_RATE
			action()
		end
	end)
end

-- Rectangle of `control` in the window's own units, guarded against combat-tainted rects.
local function rectIn(window, control)
	local left, bottom, wl, wb = control:GetLeft(), control:GetBottom(), window:GetLeft(), window:GetBottom()
	if not (left and bottom and wl and wb and control.GetWidth and control.GetHeight) then
		return nil
	end
	local w, h = control:GetWidth(), control:GetHeight()
	if not (w and h and UIStyle.CanAccess(left, bottom, w, h, wl, wb)) then
		return nil
	end
	local ws, cs = window:GetEffectiveScale(), control:GetEffectiveScale()
	local k = cs / ws
	return (left * cs - wl * ws) / ws, (bottom * cs - wb * ws) / ws, w * k, h * k
end

-- The marker: a light edge in the accent colour with a soft additive glow, drawn only while a pad or key drives.
local function newMarker(window)
	local marker = CreateFrame("Frame", nil, window)
	marker:SetFrameLevel(window:GetFrameLevel() + 50)
	marker.edge = UIStyle.Sheet(
		marker,
		"edge.tga",
		{ tint = "accent", alpha = UIStyle.DRAWN.markerAlpha, edge = 8, layer = "OVERLAY", fill = false }
	)
	marker.glow = UIStyle.Sheet(marker, "glow.tga", {
		tint = "accent",
		alpha = UIStyle.DRAWN.markerGlow,
		corner = 32,
		edge = 12,
		outset = 0,
		layer = "BACKGROUND",
		fill = false,
		blend = "ADD",
	}) -- tight halo: hugs the focused control instead of spilling a gliding square
	marker:Hide()
	return marker
end

function Manager:Glide(control)
	local marker, from = self.marker, self.rect
	local to = { rectIn(self.window, control) }
	if not from or not to[1] then
		marker:ClearAllPoints()
		marker:SetAllPoints(control)
		self.rect = to[1] and to or nil
		return
	end
	UIStyle.Tween(marker, "glide", UIStyle.MOTION.focus, function(t)
		marker:ClearAllPoints()
		marker:SetPoint(
			"BOTTOMLEFT",
			self.window,
			"BOTTOMLEFT",
			from[1] + (to[1] - from[1]) * t,
			from[2] + (to[2] - from[2]) * t
		)
		marker:SetSize(from[3] + (to[3] - from[3]) * t, from[4] + (to[4] - from[4]) * t)
	end, function()
		marker:ClearAllPoints()
		marker:SetAllPoints(control)
	end)
	self.rect = to
end

---@class UIFocusZoneSpec
---@field name string
---@field controls table[]
---@field columns? integer
---@field move? fun(fm: table, dx: integer, dy: integer): boolean?
---@field onEnter? fun(fm: table, dy: integer)

---@param window table
---@return table fm
function UIFocus.New(window)
	local fm = setmetatable(
		{ window = window, zones = {}, pages = {}, binds = {}, bindOrder = {}, backs = {}, zone = 1, index = 1 },
		Manager
	)
	fm.marker = newMarker(window)
	window.fm = fm
	window:SetScript("OnGamePadButtonDown", function(_, button)
		fm.keyDriven = false
		UIStyle.SetInputMode("pad")
		UIStyle.MouseMoved() -- take a fresh cursor baseline, so a cursor that stays put never counts as the mouse later
		local handled = fm:Handle(button)
		fm:Pass(handled)
		if handled and (MOVES[button] or button == "PADLTRIGGER" or button == "PADRTRIGGER") then
			startRepeat(function()
				fm:Handle(button)
			end)
		end
	end)
	window:SetScript("OnGamePadButtonUp", stopRepeat)
	window:SetScript("OnKeyDown", function(_, key)
		local mapped = (fm.escapeBack and key == "ESCAPE" and "PAD2") or (not fm.moving and KEYS[key]) or nil
		if mapped then
			fm.keyDriven = true
			if fm.open or UIStyle.InCombat() then
				fm:Pass(fm:Handle(mapped))
			else
				-- First keyboard contact opens focus without moving: the keypress
				-- lands on the default control instead of skipping past it.
				fm:Open()
			end
		else
			fm:Pass(false)
		end
	end)
	window:HookScript("OnHide", function()
		fm:Close()
	end)
	managers[fm] = true
	return fm
end

local function hookControl(self, control)
	if control._uiFocusHooked then
		return
	end
	control._uiFocusHooked = true
	control:HookScript("OnEnter", function(c)
		if not self.driving then
			local moved = c.mouseMoved
			c.mouseMoved = nil
			if moved == nil then
				moved = UIStyle.MouseMoved()
			end
			if moved then
				self.keyDriven = false
				UIStyle.SetInputMode("mouse") -- a real cursor move; a frame sliding under a still cursor keeps the glyphs
			end
			if moved or (UIStyle.inputMode == "mouse" and not self.keyDriven) then
				self:Focus(c)
			end
		end
	end)
end

-- An ordered zone of controls; `columns` turns it into a grid for left and right moves.
---@param name string
---@param controls table[]
---@param columns? integer
---@param opts? { move?: fun(fm: table, dx: integer, dy: integer): boolean?, onEnter?: fun(fm: table, dy: integer) }
---@return table zone
function Manager:AddZone(name, controls, columns, opts)
	local zone = {
		name = name,
		controls = controls,
		columns = columns or 1,
		move = opts and opts.move,
		onEnter = opts and opts.onEnter,
	}
	self.zones[#self.zones + 1] = zone
	for i, control in ipairs(controls) do
		control.focusZone, control.focusIndex = #self.zones, i
		hookControl(self, control)
	end
	return zone
end

local function firstZoneControl(zones)
	for _, z in ipairs(zones) do
		if z.controls and z.controls[1] then
			return z.controls[1]
		end
	end
	return nil
end

-- Multi-page focus: each tab page owns its zones and remembers the last focused control on that page.
---@param pageKey string
---@param zoneSpecs UIFocusZoneSpec[]
---@param defaultControl? table
function Manager:SetPageZones(pageKey, zoneSpecs, defaultControl)
	self.pages[pageKey] = { zones = zoneSpecs or {}, default = defaultControl, last = nil }
	if self.activePage == pageKey then
		self:EnterPage(pageKey)
	end
end

---@param pageKey string
---@return boolean entered
function Manager:EnterPage(pageKey)
	local prevKey = self.activePage
	local previous = self:Current()
	if prevKey and self.pages[prevKey] then
		self.pages[prevKey].last = previous or self.lastFocus
	end
	self.driving = true
	if previous then
		previous.padFocused = false
		if previous.SetHot then
			previous:SetHot(false)
		end
	end
	self.driving = false
	for _, zone in ipairs(self.zones) do
		for _, c in ipairs(zone.controls or {}) do
			c.focusZone, c.focusIndex = nil, nil
		end
	end
	self.zones, self.zone, self.index, self.lastFocus, self.activePage = {}, 1, 1, nil, pageKey
	local page = self.pages[pageKey]
	if not page then
		self.default = nil
		self.marker:Hide()
		return false
	end
	for _, spec in ipairs(page.zones) do
		self:AddZone(spec.name, spec.controls or {}, spec.columns, spec)
	end
	self.default = page.default
	local landing = (page.last and page.last.focusZone and page.last)
		or (page.default and page.default.focusZone and page.default)
		or firstZoneControl(self.zones)
	if landing then
		self:Focus(landing)
	else
		self.marker:Hide()
	end
	return true
end

---@param control? table
function Manager:SetDefault(control)
	self.default = control
end

---@return table? control
function Manager:Current()
	local zone = self.zones[self.zone]
	return zone and zone.controls[self.index]
end

-- Move the shared focus. Hover and focus use the same hot state, so what hover reveals, focus reveals.
---@param control table
function Manager:Focus(control)
	local previous = self:Current()
	self.zone, self.index = control.focusZone or self.zone, control.focusIndex or self.index
	self.lastFocus = control
	if control.onFocusScroll then
		control.onFocusScroll(control, self)
	end
	UIStyle.Wake(self.window)
	local driven = UIStyle.inputMode == "pad" or self.keyDriven == true
	self.marker:SetShown(driven)
	if driven then
		self:Glide(control)
	end
	-- `padFocused` keeps a control lit when the mouse passes over and away (see UIStyle.Interactive).
	self.driving = true
	if previous and previous ~= control then
		previous.padFocused = false
		if previous.SetHot then
			previous:SetHot(false)
		end
	end
	control.padFocused = driven
	if driven and control.SetHot then
		control:SetHot(true)
	end
	self.driving = false
end

-- Nearest control in the direction inside the zone, then the neighbouring zone. Long lists do not wrap.
---@param dx integer
---@param dy integer
function Manager:Move(dx, dy)
	local zone = self.zones[self.zone] or { controls = {}, columns = 1 }
	if zone.move and zone.move(self, dx, dy) then
		return
	end
	local target = self.index + dx - dy * zone.columns
	if dx ~= 0 and math.floor((target - 1) / zone.columns) ~= math.floor((self.index - 1) / zone.columns) then
		return
	end
	local step = dy > 0 and 1 or -1
	if math.abs(dy) > 1 and #zone.controls > 0 then
		local edge = dy > 0 and 1 or #zone.controls
		if self.index ~= edge then
			target = math.max(1, math.min(#zone.controls, target))
		end
	end
	if target >= 1 and target <= #zone.controls then
		self:Focus(zone.controls[target])
	elseif dy ~= 0 and self.zones[self.zone - step] then
		-- Only an up or down move leaves the zone; right on the last item of a short row stays put.
		local nextZone = self.zones[self.zone - step]
		if nextZone.onEnter then
			nextZone.onEnter(self, dy)
		end
		local landing = nextZone.controls[dy > 0 and #nextZone.controls or 1]
		if landing then
			self:Focus(landing)
		end
	end
end

-- A button is clicked (with the press feedback the mouse gets); a text field takes focus, because reaching it
-- is the pad's part and typing needs the keyboard. An EditBox has no Click method in Forever.
function Manager:Activate()
	local control = self:Current()
	if not control then
		return
	end
	if control.menuToggle and control.SetMenuOpen and control:IsEnabled() then
		-- A dropdown opens on mouse down (DropdownButton.xml), which Click does not run: toggle its menu.
		-- UIStyle.CreateDropdown and CreateCheckDropdown mark theirs with menuToggle.
		if control.PressFeedback then
			control:PressFeedback()
		end
		control:SetMenuOpen(not control:IsMenuOpen())
	elseif control.Click and control:IsEnabled() then
		if control.PressFeedback then
			control:PressFeedback()
		end
		control:Click()
	elseif not control.Click and control.SetFocus and (not control.IsEnabled or control:IsEnabled()) then
		control:SetFocus()
	end
end

-- Popovers, sub-zones and carried items push an undo step; Back runs the last one, else closes.
---@param step fun()
function Manager:PushBack(step)
	self.backs[#self.backs + 1] = step
end

-- Back climbs one level: cancel a move (leaving the undo stack alone), else the latest undo step, else fade
-- the window out.
function Manager:Back()
	if self.moving then
		self.moving.cancel()
		self.moving = nil
		return
	end
	local step = table.remove(self.backs)
	if step then
		step()
	else
		UIStyle.Dismiss(self.window)
	end
end

-- Extra actions (PAD3, PAD4, shoulders) with the verb the legend shows. opts: padOnly (show in the legend only while
-- a controller is in use), key (the keyboard hint for mouse and keyboard mode).
---@param button string
---@param handler fun()
---@param verb string
---@param opts? { key?: string, padOnly?: boolean }
function Manager:Bind(button, handler, verb, opts)
	if not self.binds[button] then
		self.bindOrder[#self.bindOrder + 1] = button
	end
	self.binds[button] = { handler = handler, verb = verb, key = opts and opts.key, padOnly = opts and opts.padOnly }
end

-- Bind the shoulders to a tab rail (UIStyle.CreateTabRail); the rail's onSwitch decides what a tab shows. The two
-- prompts are controller-only: the mouse clicks the tabs.
---@param rail table
function Manager:BindRail(rail)
	self:Bind("PADLSHOULDER", function()
		rail:Step(-1)
	end, "Previous Tab", { padOnly = true })
	self:Bind("PADRSHOULDER", function()
		rail:Step(1)
	end, "Next Tab", { padOnly = true })
end

-- The legend entries for the actions bound with Bind and BindRail, after `base` (the window's own entries):
-- legend:Set(fm:LegendEntries({ { button = "PAD1", key = "Enter", verb = "Select" } })).
---@param base? table[]
---@return table[] entries
function Manager:LegendEntries(base)
	local entries = {}
	for _, entry in ipairs(base or {}) do
		entries[#entries + 1] = entry
	end
	for _, button in ipairs(self.bindOrder) do
		local bind = self.binds[button]
		entries[#entries + 1] = { button = button, key = bind.key or "", verb = bind.verb, padOnly = bind.padOnly }
	end
	return entries
end

-- Move mode: the d-pad nudges the window, PAD1 drops it, PAD2 puts it back. Refused in combat.
---@param save table
---@param default? table
---@return boolean started
function Manager:BeginMove(save, default)
	self.moving = UIStyle.BeginMove(self.window, save, default)
	return self.moving ~= nil
end

local function handleMove(self, button)
	local move = MOVES[button]
	if move then
		self.moving.nudge(move[1], move[2])
	elseif button == "PAD1" then
		self.moving.confirm()
		self.moving = nil
	elseif button == "PAD2" then
		self:Back()
	end
	return true
end

---@param button string
---@return boolean handled
function Manager:Handle(button)
	if self.moving then
		return handleMove(self, button)
	end
	local control, move = self:Current(), MOVES[button]
	if move and move[1] ~= 0 and control and control.Step then
		control:Step(move[1])
	elseif move then
		self:Move(move[1], move[2])
	elseif button == "PAD1" then
		self:Activate()
	elseif button == "PAD2" then
		self:Back()
	elseif (button == "PADLTRIGGER" or button == "PADRTRIGGER") and control then
		local dir = button == "PADRTRIGGER" and 1 or -1
		if control.Step then
			control:Step(dir, true)
		else
			self:Move(0, -dir * UIFocus.PAGE)
		end
	elseif self.binds[button] then
		self.binds[button].handler()
	else
		return false
	end
	return true
end

-- Unhandled presses go on to the player's bindings; never touched during a fight.
---@param handled boolean
function Manager:Pass(handled)
	if UIFocus.PASS_UNHANDLED and not UIStyle.InCombat() then
		self.window:SetPropagateKeyboardInput(not handled)
	end
end

-- Take the controller and keyboard when the player opens the window or steps into it.
---@return boolean opened
function Manager:Open()
	if UIStyle.InCombat() then
		return false
	end
	self.open = true
	self.window:EnableGamePadButton(true)
	self.window:EnableKeyboard(true)
	if self.window.SetFocused then
		self.window:SetFocused(true)
	end
	local first = self.lastFocus or self.default or (self.zones[1] and self.zones[1].controls[1])
	if first then
		self:Focus(first)
	end
	return true
end

function Manager:Close()
	if self.moving then
		self.moving.cancel()
		self.moving = nil
	end
	self.wasOpen = self.open
	self.keyDriven = false
	local current = self:Current()
	if current then
		current.padFocused = false
		if current.SetHot then
			current:SetHot(false) -- a closed window keeps nothing lit
		end
	end
	UIStyle.Rest(self.window) -- an idle window returns to its resting presence
	self.open = false
	self.window:EnableGamePadButton(false)
	self.window:EnableKeyboard(false)
	self.marker:Hide()
	stopRepeat()
	if self.window.SetFocused then
		self.window:SetFocused(false)
	end
end

-- A text field takes the keyboard: release the controller while it is typed in, retake it afterwards.
table.insert(UIStyle.keyboardListeners, function(active)
	for fm in pairs(managers) do
		if fm.open then
			fm.window:EnableGamePadButton(not active)
			fm.window:EnableKeyboard(not active)
		end
	end
end)

-- Combat releases every window and cancels any move; the input mode follows the device touched last.
local function releaseAll()
	for fm in pairs(managers) do
		fm:Close()
	end
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_DISABLED")
events:RegisterEvent("GAME_PAD_ACTIVE_CHANGED")
events:RegisterEvent("GAME_PAD_DISCONNECTED")
events:SetScript("OnEvent", function(_, event, active)
	if event == "PLAYER_REGEN_DISABLED" then
		releaseAll()
	elseif event == "GAME_PAD_DISCONNECTED" then
		-- An unplugged pad leaves no stale marker or glyphs behind.
		UIStyle.SetInputMode("mouse")
		for fm in pairs(managers) do
			fm.keyDriven = false
			fm.marker:Hide()
			local current = fm:Current()
			if current then
				current.padFocused = false
				if current.SetHot then
					current:SetHot(false)
				end
			end
		end
	else
		UIStyle.SetInputMode(active and "pad" or "mouse")
	end
end)
if ns.on then
	ns.on("COMBAT_FREEZE", releaseAll)
end
