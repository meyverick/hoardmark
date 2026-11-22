-- ui-focus-test-template.lua -- headless tests for the focus manager. Copy it into an addon as
-- `tests/test_focus.lua`, or run it here against the templates:
--   luajit references/ui-focus-test-template.lua references
-- The argument is the folder holding style, motion, palette, layout and focus (as `<name>.lua` in an addon or
-- `ui-<name>-template.lua` in this skill). It carries its own stubs and drives the manager with fake controls.
--
-- Covers: grid moves that stop at a short row's end and never leave a zone sideways, Back's order (cancel a move
-- first, then the undo stack, then a faded close), Activate on a button and on a text field (an EditBox has no
-- Click in Forever), Open with no zones, the pad-focus flag, and the controller release in combat and while typing.

local DIR = (arg and arg[1] and not arg[1]:match("%.lua$")) and arg[1] or "."
local SAVED_KEYS, saved = {}, {}
for k in
	("CreateFrame GetCursorPosition GetGameTime InCombatLockdown UnitAffectingCombat UIParent UISpecialFrames UIErrorsFrame C_Sound SOUNDKIT C_Texture GameFontNormalSmall GetPhysicalScreenSize IsGamePadCursorControlEnabled canaccessallvalues"):gmatch(
		"%S+"
	)
do
	SAVED_KEYS[#SAVED_KEYS + 1], saved[k] = k, _G[k]
end

local scripts = {}
local frame_mt = {}
local function newFrame()
	return setmetatable({}, frame_mt)
end
local RETS = { GetAlpha = 1, GetFrameLevel = 1, IsEnabled = true }
frame_mt.__index = function(_, name)
	if name:match("^%l") or name:sub(1, 1) == "_" or name == "Step" then
		return nil
	end
	if name:sub(1, 6) == "Create" then
		return newFrame
	end
	if name == "SetScript" or name == "HookScript" then
		return function(self, event, fn)
			scripts[#scripts + 1] = { self = self, event = event, fn = fn }
			self[event] = fn
		end
	elseif RETS[name] ~= nil then
		return function()
			return RETS[name]
		end
	elseif name == "Hide" then
		return function(self)
			self.hidden = true
			if self.OnHide then
				self:OnHide()
			end
		end
	elseif name == "SetShown" then
		return function(self, v)
			self.hidden = not v
		end
	elseif name == "SetBlendMode" then
		return function(self, m)
			self.blend = m
		end
	elseif name == "EnableGamePadButton" then
		return function(self, v)
			self.pad = v
		end
	end
	return function() end
end
_G.CreateFrame = newFrame
local combat, cursor = false, { 0, 0 }
function InCombatLockdown()
	return combat
end
function UnitAffectingCombat()
	return combat
end
function GetCursorPosition()
	return cursor[1], cursor[2]
end
function GetGameTime()
	return 12, 0
end
_G.UIParent = setmetatable({
	GetEffectiveScale = function()
		return 1
	end,
}, frame_mt)

local ns = {}
for _, name in ipairs({ "style", "motion", "palette", "layout", "focus" }) do
	local chunk = loadfile(DIR .. "/" .. name .. ".lua") or loadfile(DIR .. "/ui-" .. name .. "-template.lua")
	assert(chunk, "cannot load " .. name)
	chunk("Test", ns)
	if name == "layout" then
		ns.UIStyle.reduceMotion, ns.UIStyle.keyboardListeners = true, {}
	end
end
local U, UIFocus = ns.UIStyle, ns.UIFocus

local function control(name)
	local c = newFrame()
	c.name = name
	function c:SetHot(hot)
		self.hot = hot
	end
	function c:Click()
		self.clicks = (self.clicks or 0) + 1
	end
	return c
end
local function manager(zones)
	local window = newFrame()
	local fm = UIFocus.New(window)
	for _, z in ipairs(zones) do
		fm:AddZone(z.name, z.controls, z.columns)
	end
	return fm, window
end

-- Moves: a grid of three controls in two columns. Right on the last, short row stays put; (0, 0) goes nowhere.
local a, b, c = control("a"), control("b"), control("c")
local fm = manager({ { name = "grid", controls = { a, b, c }, columns = 2 } })
fm:Focus(c)
fm:Move(1, 0)
assert(fm:Current() == c, "right on the end of a short row stays put")
fm:Move(0, 0)
assert(fm:Current() == c, "a move of nothing goes nowhere")
fm:Focus(a)
fm:Move(0, -1)
assert(fm:Current() == c, "down from the first column reaches the next row")
fm:Move(0, -1)
assert(fm:Current() == c, "down from the last row stays put in a single zone")

-- Moves between zones: up and down cross zones; sideways never does.
local z1, z2 = control("z1"), control("z2")
local two = manager({ { name = "top", controls = { z1 } }, { name = "bottom", controls = { z2 } } })
two:Focus(z1)
two:Move(1, 0)
assert(two:Current() == z1, "a sideways move never leaves its zone")
two:Move(0, -1)
assert(two:Current() == z2, "down crosses into the next zone")

-- Pad focus: the focused control is lit and flagged, the previous one is not.
U.SetInputMode("pad")
fm:Focus(a)
fm:Focus(b)
assert(b.padFocused == true and a.padFocused == false, "only the focused control carries the pad flag")
assert(b.hot == true and a.hot == false, "the focused control is hot, the previous one is not")

-- Prompts and focus follow a real cursor move only: a control that slides under a still cursor keeps pad focus and glyphs.
U.SetInputMode("pad")
local hFirst, hover = control("first"), control("hover")
local hFm = manager({ { name = "h", controls = { hFirst, hover } } })
hover.OnEnter(hover)
assert(U.inputMode == "pad" and hFm:Current() == hFirst, "OnEnter without a cursor move keeps pad focus and glyphs")
cursor[1], cursor[2] = 60, 60
hover.OnEnter(hover)
assert(U.inputMode == "mouse" and hFm:Current() == hover, "OnEnter after a real move switches to the mouse and focuses")
U.SetInputMode("pad")

-- Back: cancel a move first (undo stack untouched), then the undo stack, then a faded close.
local undone = 0
local backFm, window = manager({ { name = "main", controls = { control("x") } } })
backFm:PushBack(function()
	undone = undone + 1
end)
local cancelled = false
backFm.moving = {
	cancel = function()
		cancelled = true
	end,
}
backFm:Back()
assert(cancelled and undone == 0 and #backFm.backs == 1, "Back cancels a move and keeps the undo step")
backFm:Back()
assert(undone == 1 and not window.hidden, "the next Back runs the undo step")
backFm:Back()
assert(window.hidden, "with nothing to undo, Back closes the window")

-- Activate: a button is clicked with press feedback; a text field (no Click) takes focus.
local button, pressed = control("button"), false
function button:PressFeedback()
	pressed = true
end
local focused = false
local field = {
	HookScript = function() end,
	GetLeft = function() end,
	GetBottom = function() end,
	SetAllPoints = function() end,
	SetFocus = function()
		focused = true
	end,
}
local actFm = manager({ { name = "main", controls = { button, field } } })
actFm:Focus(button)
actFm:Activate()
assert(button.clicks == 1 and pressed, "a button is clicked with press feedback")
actFm:Focus(field)
actFm:Activate()
assert(focused, "a text field takes focus")

-- A dropdown opens through its menu API: it opens on mouse down, which Click does not run.
local drop, menuOpen = control("drop"), false
drop.menuToggle = true -- how UIStyle.CreateDropdown marks its dropdowns
function drop:SetMenuOpen(open)
	menuOpen = open
end
function drop:IsMenuOpen()
	return menuOpen
end
local dropFm = manager({ { name = "main", controls = { drop } } })
dropFm:Focus(drop)
dropFm:Activate()
assert(menuOpen == true and (drop.clicks or 0) == 0, "Activate opens a dropdown's menu without Click")
dropFm:Activate()
assert(menuOpen == false, "Activate again closes the menu")

local empty, emptyWindow = manager({})
assert(empty:Open() == true and emptyWindow.pad == true, "Open with no zones does not error")

local combatFm, combatWindow = manager({ { name = "main", controls = { control("y") } } })
combatFm:Open()
assert(combatWindow.pad == true, "Open takes the controller")
for _, listener in ipairs(U.keyboardListeners) do
	listener(true)
end
assert(combatWindow.pad == false, "typing releases the controller")
for _, listener in ipairs(U.keyboardListeners) do
	listener(false)
end
assert(combatWindow.pad == true, "leaving the field retakes it")
for _, s in ipairs(scripts) do
	if s.event == "OnEvent" then
		s.fn(s.self, "PLAYER_REGEN_DISABLED")
	end
end
assert(combatWindow.pad == false, "combat releases the controller")
combat = true
assert(combatFm:Open() == false, "Open refuses in combat")
combat = false

-- Trigger paging: clamps to a short list's ends before crossing into the neighbouring zone.
local list = {}
for i = 1, 8 do
	list[i] = control("item" .. i)
end
local nextZoneItem = control("next")
local pageFm = manager({ { name = "list", controls = list }, { name = "footer", controls = { nextZoneItem } } })
pageFm:Focus(list[4])
pageFm:Handle("PADRTRIGGER")
assert(pageFm:Current() == list[8], "right trigger clamps to the last item of a short list")
pageFm:Handle("PADRTRIGGER")
assert(pageFm:Current() == nextZoneItem, "right trigger at the end of a zone steps into the next zone")
pageFm:Handle("PADLTRIGGER")
assert(pageFm:Current() == list[8], "left trigger from the next zone lands on the previous zone's end")
pageFm:Focus(list[3])
pageFm:Handle("PADLTRIGGER")
assert(pageFm:Current() == list[1], "left trigger clamps to the first item of a short list")

-- Keyboard focus in mouse mode lights the marker and control without flipping inputMode to pad; Move mode ignores keys.
local k1, k2 = control("k1"), control("k2")
local keyFm, keyWin = manager({ { name = "keys", controls = { k1, k2 } } })
U.SetInputMode("mouse")
keyFm:Open()
keyWin.OnKeyDown(keyWin, "DOWN")
assert(keyFm:Current() == k2 and k2.hot == true and keyFm.marker.hidden == false, "arrow keys light the focus marker")
assert(U.inputMode == "mouse", "keyboard navigation keeps key hints in the legend")
local nudged = 0
keyFm.moving = {
	nudge = function()
		nudged = nudged + 1
	end,
	cancel = function()
		nudged = -1
	end,
	confirm = function()
		nudged = 99
	end,
}
keyWin.OnKeyDown(keyWin, "RIGHT")
assert(nudged == 0, "Move mode is a mouse and controller task, not driven by keyboard arrows")

-- Closing or hiding a window mid-move cancels Move mode so the next PAD1 clicks instead of confirming a stale move.
keyWin:Hide()
assert(keyFm.moving == nil and nudged == -1, "hiding the window cancels an active move")
keyFm:Open()
keyFm:Focus(k1)
keyFm:Handle("PAD1")
assert(k1.clicks == 1, "PAD1 after reopening activates the focused control")

local s1, s2 = control("s1"), control("s2")
local preScrolled = 0
s1.onFocusScroll = function()
	preScrolled = preScrolled + 1
end
s2.GetLeft = function()
	return "SECRET"
end
_G.canaccessallvalues = function(...)
	for i = 1, select("#", ...) do
		if select(i, ...) == "SECRET" then
			return false
		end
	end
	return true
end
local secFm = manager({ { name = "sec", controls = { s1, s2 } } })
secFm:Focus(s1)
assert(preScrolled == 1 and secFm.marker.glow.textures.tl.blend == "ADD")
secFm:Focus(s2)
assert(secFm.rect == nil and secFm:Current() == s2)
_G.canaccessallvalues = nil

-- Multi-page focus management: SetPageZones + EnterPage + per-page focus memory + OnEnter deduplication.
do
	local pWin = newFrame()
	local pfm = UIFocus.New(pWin)
	local a1, a2, b1 = control("a1"), control("a2"), control("b1")
	local function countEnters(target)
		local n = 0
		for _, s in ipairs(scripts) do
			if s.self == target and s.event == "OnEnter" then
				n = n + 1
			end
		end
		return n
	end
	pfm:SetPageZones("a", { { name = "main", controls = { a1, a2 }, columns = 1 } }, a1)
	pfm:SetPageZones("b", { { name = "main", controls = { b1 }, columns = 1 } }, b1)
	pfm:Open()
	assert(pfm:EnterPage("a") == true and pfm:Current() == a1, "EnterPage a lands on default a1")
	assert(a1.focusZone == 1 and a1.focusIndex == 1 and b1.focusZone == nil, "only active page holds focusZone")
	pfm:Focus(a2)
	assert(pfm:Current() == a2, "focus advances to a2 on page a")
	assert(pfm:EnterPage("b") == true and pfm:Current() == b1, "EnterPage b lands on default b1")
	assert(a1.focusZone == nil and a2.focusZone == nil and b1.focusZone == 1, "switching clears old page focusZone")
	assert(pfm:EnterPage("a") == true and pfm:Current() == a2, "returning to page a restores last focus a2")
	assert(countEnters(a1) == 1 and countEnters(a2) == 1 and countEnters(b1) == 1, "OnEnter hooked once per control")
	assert(
		pfm:EnterPage("missing") == false and pfm.marker.hidden == true,
		"EnterPage missing returns false and hides marker"
	)
end

for _, k in ipairs(SAVED_KEYS) do
	_G[k] = saved[k]
end
print("focus tests ok")
