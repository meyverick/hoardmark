-- ui-engine-test-template.lua -- headless tests for the projected-HUD engine. Copy it into an addon as
-- `tests/test_engine.lua`, or run it here against the templates:
--   luajit references/ui-engine-test-template.lua references
-- The argument is the folder holding style, motion, palette and layout (as `<name>.lua` in an addon or
-- `ui-<name>-template.lua` in this skill). It carries its own minimal stubs; an addon that runs these through
-- `tests/stub.lua` must stub the same load-time globals (see the `STUBS` list), because palette.lua calls
-- GetGameTime() when it loads and the engine registers events on frames it creates at load.
--
-- Covers: placement sanitising and drag-in-combat restore, the palette blend (plateaus, the boundary midpoint, no jump across the day), the screen scale and
-- its clamps, the nearest-anchor choice, the tween driver (eased values, exact end value, replacement of a
-- tween, reduced motion), the combat lock guard, and that DRAWN holds every key the widgets read.

local DIR = (arg and arg[1] and not arg[1]:match("%.lua$")) and arg[1] or "."
local SAVED_KEYS = {
	"CreateFrame",
	"GetCursorPosition",
	"GetGameTime",
	"InCombatLockdown",
	"UnitAffectingCombat",
	"UIParent",
	"UISpecialFrames",
	"UIErrorsFrame",
	"C_Sound",
	"SOUNDKIT",
	"C_Texture",
	"GameFontNormalSmall",
	"GetPhysicalScreenSize",
	"IsGamePadCursorControlEnabled",
	"canaccessallvalues",
}
local saved = {}
for _, k in ipairs(SAVED_KEYS) do
	saved[k] = _G[k]
end

-- STUBS: CreateFrame, GetGameTime, InCombatLockdown, UnitAffectingCombat, UIParent (GetEffectiveScale).
local frames, scripts = {}, {}
local frame_mt = {
	__index = function(_, name)
		if name == "SetScript" then
			return function(self, event, fn)
				scripts[#scripts + 1] = { self = self, event = event, fn = fn }
				self[event] = fn
			end
		elseif name == "SetPoint" then
			return function(self, ...)
				self.lastPoint = { ... }
			end
		elseif name == "SetScale" then
			return function(self, s)
				self.scale = s
			end
		end
		return function() end
	end,
}
function CreateFrame()
	local frame = setmetatable({}, frame_mt)
	frames[#frames + 1] = frame
	return frame
end
local clock = { 12, 0 }
local cursor = { 0, 0 }
function GetCursorPosition()
	return cursor[1], cursor[2]
end
function GetGameTime()
	return clock[1], clock[2]
end
local combat = false
function InCombatLockdown()
	return combat
end
function UnitAffectingCombat()
	return combat
end
_G.UIParent = setmetatable({
	GetWidth = function()
		return 1000
	end,
	GetHeight = function()
		return 600
	end,
	GetEffectiveScale = function()
		return 1
	end,
}, frame_mt)

local ns = {}
for _, name in ipairs({ "style", "motion", "palette", "layout" }) do
	local path = DIR .. "/" .. name .. ".lua"
	local chunk = loadfile(path) or loadfile(DIR .. "/ui-" .. name .. "-template.lua")
	assert(chunk, "cannot load " .. name .. " from " .. DIR)
	chunk("Test", ns)
end
local U = ns.UIStyle

local function near(a, b)
	return math.abs(a - b) < 1e-6
end

-- Palette: plateaus are pure, the boundary is the midpoint, the whole day is continuous.
assert(near(U.PaletteAt(12 * 60).accent[1], 0x8C / 255), "noon is the day palette")
assert(near(U.PaletteAt(120).accent[3], 0xF0 / 255), "02:00 is the night palette")
assert(near(U.PaletteAt(360).accent[1], 0xF2 / 255), "06:00 is the dawn palette")
assert(near(U.PaletteAt(300).accent[1], (0x93 / 255 + 0xF2 / 255) / 2), "05:00 is half way from night to dawn")
local previous = U.PaletteAt(0)
for minute = 1, 1440 do
	local current = U.PaletteAt(minute % 1440)
	for i = 1, 3 do
		assert(math.abs(current.accent[i] - previous.accent[i]) < 0.02, "palette jumps at minute " .. minute)
	end
	previous = current
end

-- Scale: the game's own UI scale cancels out; clamps hold.
assert(near(U.ScaleFor(1, 1), 768 / 1080), "scale at UI scale 1")
assert(U.ScaleFor(0.2, 1) == U.SCALE_MAX and U.ScaleFor(5, 1) == U.SCALE_MIN, "scale clamps")

-- Anchor: each region of the screen picks its nearest of the nine points.
assert(U.NearestAnchor(0.9, 0.1)[1] == "BOTTOMRIGHT")
assert(U.NearestAnchor(0.5, 0.52)[1] == "CENTER")
assert(U.NearestAnchor(0.1, 0.95)[1] == "TOPLEFT")

-- Tween driver: find the driver's OnUpdate, run it by hand.
local function driver()
	for i = #scripts, 1, -1 do
		if scripts[i].event == "OnUpdate" then
			return scripts[i]
		end
	end
end
local owner, seen = {}, {}
U.Tween(owner, "t", 0.2, function(t)
	seen[#seen + 1] = t
end)
local d = driver()
assert(d and d.fn, "starting a tween installs the driver")
d.fn(d.self, 0.1)
assert(#seen == 1 and seen[1] > 0 and seen[1] < 1, "a tween steps through eased values")
d.fn(d.self, 0.2)
assert(seen[#seen] == 1, "a tween ends at exactly 1")
assert(driver().fn == nil, "the driver goes idle when nothing moves")

-- Replacement: a second tween with the same owner and name supersedes the first.
local first, second = 0, 0
U.Tween(owner, "r", 0.2, function()
	first = first + 1
end)
U.Tween(owner, "r", 0.2, function()
	second = second + 1
end)
d = driver()
d.fn(d.self, 0.1)
assert(first == 0 and second == 1, "the replaced tween never runs")

-- Reduced motion applies the end state at once.
U.reduceMotion = true
local ended
U.Tween(owner, "m", 0.5, function(t)
	ended = t
end)
assert(ended == 1, "reduced motion snaps to the end value")
U.reduceMotion = false

-- Combat lock: a guarded handler does nothing in combat and runs outside it.
local calls = 0
local guarded = U.Guard(function()
	calls = calls + 1
end)
combat = true
guarded()
assert(calls == 0 and U.Locked(), "the guard blocks in combat")
combat = false
guarded()
assert(calls == 1 and not U.Locked(), "the guard allows out of combat")

-- Placement: a stale or corrupt saved placement falls back to the default; a valid one is applied.
local placed = CreateFrame()
U.Place(placed, { point = "NOWHERE", x = 0 / 0, y = 5 }, { point = "TOP", x = 3, y = 4 })
assert(placed.lastPoint[1] == "TOP" and placed.lastPoint[4] == 3, "a corrupt placement falls back to the default")
U.Place(placed, { point = "LEFT", x = 7, y = 8 })
assert(placed.lastPoint[1] == "LEFT" and placed.lastPoint[4] == 7, "a valid placement is applied")

-- A drag never commits in combat: released in a fight, or interrupted by one, the window returns and saves nothing.
local function fire(event)
	for _, s in ipairs(scripts) do
		if s.event == "OnEvent" then
			s.fn(s.self, event)
		end
	end
end
local win, grip, saved = CreateFrame(), CreateFrame(), { point = "TOP", x = 1, y = 2 }
U.MakeMovable(win, grip, saved, { point = "CENTER", x = 0, y = 0 })
grip.OnDragStart(grip)
combat = true
grip.OnDragStop(grip)
assert(saved.point == "TOP" and saved.x == 1 and saved.y == 2, "a drag released in combat is not saved")
combat = false
grip.OnDragStart(grip)
saved.x = 99 -- stands in for a half-committed move
fire("PLAYER_REGEN_DISABLED")
assert(saved.x == 1, "combat starting mid-drag restores the placement")
assert(win.lastPoint[1] == "TOP", "and puts the window back")

-- Text floor and the first-run scale: the smallest font stays at or above 9 physical pixels; a pad player starts at 1.5.
assert(near(U.TextFloorScale(10, 1080), 0.9), "a 1080p screen puts the 9px floor at 0.9")
assert(near(U.TextFloorScale(10, 1440), 9 * 1080 / (10 * 1440)), "a 1440p screen lets the slider reach 0.7")
assert(near(U.TextFloorScale(10, 800), 9 * 1080 / (10 * 800)), "an 800p handheld raises the floor")
assert(U.TextFloorScale(nil, 800) == 1, "an unknown font size means no floor")
assert(U.SuggestedScale(true, 10, 1080) == 1.5 and U.SuggestedScale(false, 10, 1080) == 1, "pad players start larger")
assert(near(U.SuggestedScale(false, 10, 800), 9 * 1080 / (10 * 800)), "the floor beats the default")
_G.GameFontNormalSmall = {
	GetFont = function()
		return "f", 10
	end,
}
_G.GetPhysicalScreenSize = function()
	return 1280, 800
end
U.userScale = 1.5
local scaledWin = CreateFrame()
U.Scalable(scaledWin, { scale = 0.5 })
assert(near(U.EffectiveUserScale(0.5), U.TextFloor()), "a per-window scale never drops text under the 9px floor")
assert(near(scaledWin.scale, U.ScaleFor(1, U.TextFloor())), "Scalable clamps userScale * save.scale to the text floor")
_G.GetPhysicalScreenSize = function()
	return 2560, 1440
end
U.userScale = 0.7
assert(near(U.EffectiveUserScale(), 0.7), "a 1440p screen honours the bottom of the global slider")
U.userScale = 1
_G.GameFontNormalSmall, _G.GetPhysicalScreenSize = nil, nil

-- Safe margin: shift a window in from the edges of the screen, and apply it in Place and RefreshScale.
local sx, sy = U.SafeShift(0, 100, 0, 50, 1000, 600, 0.05)
assert(sx == 50 and sy == 30, "a window on the bottom-left corner moves in by the margin")
sx, sy = U.SafeShift(900, 1000, 550, 600, 1000, 600, 0.05)
assert(sx == -50 and sy == -30, "a window on the top-right corner moves in the other way")
sx, sy = U.SafeShift(100, 200, 100, 200, 1000, 600, 0.05)
assert(sx == 0 and sy == 0, "a window inside the safe area stays put")
local geo = setmetatable({
	GetLeft = function()
		return 0
	end,
	GetRight = function()
		return 100
	end,
	GetBottom = function()
		return 0
	end,
	GetTop = function()
		return 50
	end,
	GetEffectiveScale = function()
		return 1
	end,
}, frame_mt)
local geoSave = { point = "BOTTOMLEFT", x = 0, y = 0 }
U.Scalable(geo, geoSave)
U.MakeMovable(geo, CreateFrame(), geoSave, geoSave)
U.safeMargin = 0.05
U.RefreshScale()
assert(geo.lastPoint[4] == 50 and geo.lastPoint[5] == 30, "RefreshScale re-applies Place with the safe margin")
U.safeMargin = 0
U.Place(geo, geoSave)
assert(geo.lastPoint[4] == 0, "no margin leaves the placement alone")

-- MouseMoved: a still cursor, a small jitter and the game's pad cursor never count; a real move does.
cursor[1], cursor[2] = 0, 0
assert(U.MouseMoved() == false, "a still cursor is not a move")
cursor[1], cursor[2] = 1, 1
assert(U.MouseMoved() == false, "a jitter of a pixel or two is not a move")
cursor[1], cursor[2] = 40, 40
assert(U.MouseMoved() == true, "a real move counts")
cursor[1], cursor[2] = 400, 400
_G.IsGamePadCursorControlEnabled = function()
	return true
end
assert(U.MouseMoved() == false, "the pad steering the cursor is not the mouse")
_G.IsGamePadCursorControlEnabled = nil

-- DRAWN holds every opacity the widgets read.
for _, key in ipairs({
	"buttonFill",
	"buttonFillHover",
	"primaryFill",
	"primaryFillHover",
	"fieldFill",
	"fieldEdge",
	"buttonEdge",
	"buttonEdgeHover",
	"markerAlpha",
	"selectBand",
	"windowEdge",
	"panelEdge",
	"arrowRest",
	"windowGlow",
	"buttonGlow",
	"divider",
	"barTrack",
	"barSpark",
	"railMarker",
	"markerGlow",
}) do
	assert(type(U.DRAWN[key]) == "number", "UIStyle.DRAWN is missing " .. key)
end
assert(U.TRACK_B_LOCKED_SURFACES.marble and U.TRACK_B_LOCKED_SURFACES.frame, "Track B locked surfaces declared")

-- CanAccess secret safety, FitToScreen, ClampSideTabs, PinTopLeft, and debounced Play guard.
local function noSecret(...)
	for i = 1, select("#", ...) do
		if select(i, ...) == "SECRET" then
			return false
		end
	end
	return true
end
_G.canaccessallvalues = noSecret
assert(not U.CanAccess("SECRET", 1) and U.CanAccess(1, 2), "CanAccess gates secret values")
local function kSecret()
	return "SECRET"
end
local secFrame = setmetatable({
	GetLeft = kSecret,
	GetBottom = function()
		return 0
	end,
	GetWidth = function()
		return 1
	end,
	GetHeight = function()
		return 1
	end,
}, frame_mt)
local secSave = { point = "CENTER", x = 5, y = 5 }
U.SavePlacement(secFrame, secSave)
assert(secSave.x == 5, "SavePlacement skips secret geometry")
_G.canaccessallvalues = nil

U.userScale = 1.5
local wide = CreateFrame()
U.FitToScreen(wide, 900, 600, {})
assert(wide.scale < U.ScaleFor(1, 1.5), "FitToScreen clamps oversized window scale to viewport")
U.userScale = 1
geo.SetClampRectInsets = function(s, _, right)
	s.clampRight = right
end
U.ClampSideTabs(geo, 44)
assert(geo.clampRight == 44 and U.PinTopLeft(geo) and geo.lastPoint[1] == "TOPLEFT", "clamp and pin")
local soundPlayed = 0
_G.SOUNDKIT, _G.C_Sound =
	{ IG_CHARACTER_INFO_OPEN = 11 }, {
		PlaySound = function(id)
			if id == 11 then
				soundPlayed = soundPlayed + 1
			end
		end,
	}
U.Play("windowOpen")
U.Play("missingCue")
assert(soundPlayed == 1, "UIStyle.Play resolves SOUNDS safely and skips missing cues")

for _, k in ipairs(SAVED_KEYS) do
	_G[k] = saved[k]
end
print("engine tests ok")
