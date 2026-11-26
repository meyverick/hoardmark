-- ui-layout-test-template.lua -- headless tests for FlareUI layout.lua primitives.
-- Run: luajit tests/test_layout.lua (from addon folder) or luajit references/ui-layout-test-template.lua references

local DIR = (arg and arg[1] and not arg[1]:match("%.lua$")) and arg[1] or "."
local SAVED_KEYS, saved = {}, {}
for k in
	("CreateFrame InCombatLockdown UnitAffectingCombat UIParent UIErrorsFrame GameFontNormalSmall GetPhysicalScreenSize canaccessallvalues"):gmatch(
		"%S+"
	)
do
	SAVED_KEYS[#SAVED_KEYS + 1], saved[k] = k, _G[k]
end

local scripts, combat = {}, false
local frame_mt
local function newFrame(kind, name, parent, template)
	return setmetatable({
		kind = kind,
		name = name,
		parent = parent,
		template = template,
		_lvl = 1,
		scale = 1,
	}, frame_mt)
end
frame_mt = {
	__index = function(_, name)
		if name:match("^%l") or name:sub(1, 1) == "_" then
			return nil
		end
		if name == "SetScript" then
			return function(s, ev, fn)
				scripts[#scripts + 1] = { self = s, event = ev, fn = fn }
				s[ev] = fn
			end
		elseif name == "HookScript" then
			return function(s, ev, fn)
				s._hooks = s._hooks or {}
				s._hooks[ev] = s._hooks[ev] or {}
				table.insert(s._hooks[ev], fn)
			end
		elseif name == "SetPoint" then
			return function(s, ...)
				s.lastPoint = { ... }
				s.points = s.points or {}
				s.points[#s.points + 1] = { ... }
			end
		elseif name == "ClearAllPoints" then
			return function(s)
				s.points = {}
			end
		elseif name == "SetSize" then
			return function(s, w, h)
				s.w, s.h = w, h
			end
		elseif name == "SetWidth" then
			return function(s, w)
				s.w = w
			end
		elseif name == "SetHeight" then
			return function(s, h)
				s.h = h
			end
		elseif name == "GetWidth" then
			return function(s)
				return s.w or 0
			end
		elseif name == "GetHeight" then
			return function(s)
				return s.h or 0
			end
		elseif name == "SetScale" then
			return function(s, sc)
				s.scale = sc
			end
		elseif name == "GetEffectiveScale" then
			return function(s)
				return s.scale or 1
			end
		elseif name == "GetFrameLevel" then
			return function(s)
				return s._lvl
			end
		elseif name == "SetFrameLevel" then
			return function(s, l)
				s._lvl = l
			end
		elseif name == "SetClampRectInsets" then
			return function(s, l, r, t, b)
				s._clamp = { l, r, t, b }
			end
		elseif name == "SetClampedToScreen" then
			return function(s, v)
				s._clamped = v
			end
		elseif name == "SetBackdrop" then
			return function(s, bd)
				s.backdrop = bd
			end
		elseif name == "SetBackdropColor" then
			return function(s, ...)
				s.bgc = { ... }
			end
		elseif name == "SetBackdropBorderColor" then
			return function(s, ...)
				s.bdc = { ... }
			end
		end
		return function() end
	end,
}

_G.CreateFrame = newFrame
_G.InCombatLockdown = function()
	return combat
end
_G.UnitAffectingCombat = _G.InCombatLockdown
_G.UIErrorsFrame = { AddMessage = function() end }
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
for _, name in ipairs({ "style", "layout" }) do
	local chunk = loadfile(DIR .. "/" .. name .. ".lua") or loadfile(DIR .. "/ui-" .. name .. "-template.lua")
	assert(chunk, "cannot load " .. name)
	chunk("Test", ns)
end
local U = ns.UIStyle

local function near(a, b)
	return math.abs(a - b) < 1e-6
end

-- Adaptive scaling, clamps, and TextFloor.
assert(near(U.ScaleFor(1, 1), 768 / 1080), "scale at UI scale 1")
assert(U.ScaleFor(0.2, 1) == U.SCALE_MAX and U.ScaleFor(5, 1) == U.SCALE_MIN, "scale clamps")
assert(near(U.TextFloorScale(10, 1080), 0.9), "1080p 9px floor")
assert(near(U.SuggestedScale(true, 10, 1080), 1.5), "pad starter scale 1.5")

-- FitToScreen scales large windows to fit viewport without violating TextFloor.
U.userScale = 1.5
local wide = newFrame("Frame")
U.FitToScreen(wide, 1020, 660, {})
assert(wide.scale < U.ScaleFor(1, 1.5), "FitToScreen shrinks oversized window")
U.userScale = 1

-- 9-point placement & MakeMovable combat rollback.
assert(U.NearestAnchor(0.9, 0.1)[1] == "BOTTOMRIGHT")
assert(U.NearestAnchor(0.1, 0.95)[1] == "TOPLEFT")
local win, grip, place = newFrame("Frame"), newFrame("Frame"), { point = "TOP", x = 1, y = 2 }
U.MakeMovable(win, grip, place, { point = "CENTER", x = 0, y = 0 })
grip.OnDragStart(grip)
combat = true
grip.OnDragStop(grip)
assert(place.point == "TOP" and place.x == 1, "combat release preserves original placement")
combat = false
grip.OnDragStart(grip)
place.x = 99
for _, s in ipairs(scripts) do
	if s.event == "OnEvent" then
		s.fn(s.self, "PLAYER_REGEN_DISABLED")
	end
end
assert(place.x == 1 and win.lastPoint[1] == "TOP", "combat start mid-drag restores saved position")

-- ResetPlacement clears persisted point/x/y/w/h and restores default size.
local resetWin = newFrame("Frame")
resetWin.defaultW, resetWin.defaultH = 1020, 660
resetWin:SetSize(780, 500)
local resetSave = { point = "TOPLEFT", x = 12, y = -24, w = 780, h = 500 }
U.ResetPlacement(resetWin, resetSave, { point = "CENTER", x = 0, y = 0 })
assert(
	resetSave.point == nil and resetSave.x == nil and resetSave.y == nil and resetSave.w == nil and resetSave.h == nil,
	"ResetPlacement clears persisted position and size fields"
)
assert(resetWin:GetWidth() == 1020 and resetWin:GetHeight() == 660, "ResetPlacement restores window defaultW/defaultH")
local explicitWin = newFrame("Frame")
explicitWin:SetSize(400, 300)
local explicitSave = { point = "RIGHT", x = -10, y = 5, w = 400, h = 300 }
U.ResetPlacement(explicitWin, explicitSave, { point = "CENTER", x = 0, y = 0, w = 640, h = 480 })
assert(explicitWin:GetWidth() == 640 and explicitWin:GetHeight() == 480, "ResetPlacement honors explicit default w/h")

local miniReset = false
local miniSave = { point = "TOPRIGHT", x = -212, y = -28, angle = 45 }
local miniBtn = {
	isMinimapButton = true,
	ResetAngle = function()
		miniReset = true
	end,
}
assert(
	U.ResetPlacement(miniBtn, miniSave)
		and miniReset
		and miniSave.angle == nil
		and miniSave.point == nil
		and miniSave.x == nil
		and miniSave.y == nil,
	"ResetPlacement clears minimap angle and delegates to ResetAngle"
)
combat = true
miniReset = false
assert(not U.ResetPlacement(miniBtn, miniSave) and not miniReset, "ResetPlacement locks in combat")
combat = false

-- ClampInsets & PinTopLeft.
local clampWin = newFrame("Frame")
U.ClampInsets(clampWin, -9, 9, 15, -15)
assert(clampWin._clamped and clampWin._clamp[1] == -9 and clampWin._clamp[3] == 15, "ClampInsets stores insets")

-- SplitPanes uses FlareUI dark chamfered bronze boxes by default, or bare frames on request.
local host = newFrame("Frame")
host:SetSize(400, 300)
local lPane, rPane = U.SplitPanes(host, nil, { ratio = 0.5, gap = 8, inset = 10 })
assert(
	lPane.template == "BackdropTemplate" and rPane.template == "BackdropTemplate",
	"SplitPanes uses BackdropTemplate"
)
assert(
	lPane.backdrop.edgeFile == U.THIN_BORDER and rPane.backdrop.edgeFile == U.THIN_BORDER,
	"SplitPanes uses dark bronze Box border"
)
assert(lPane:GetWidth() == math.floor((400 - 20 - 8) * 0.5), "SplitPanes divides width")
host:SetWidth(600)
for _, fn in ipairs((host._hooks and host._hooks.OnSizeChanged) or {}) do
	fn(host, 600, 300)
end
assert(lPane:GetWidth() == math.floor((600 - 20 - 8) * 0.5), "SplitPanes reflows on resize")
local bareL, bareR = U.SplitPanes(host, nil, { bare = true, defaultWidth = 500 })
assert(bareL.template == nil and bareR.template == nil, "bare SplitPanes uses plain Frames")

-- Grid, Stack, ActionRow, FitButtonGroup, DeriveMinSize.
local gridHost = newFrame("Frame")
gridHost:SetSize(300, 100)
local chips = { newFrame("Frame"), newFrame("Frame"), newFrame("Frame"), newFrame("Frame") }
local _, gh = U.Grid(gridHost, chips, { cols = 3, gap = 6, gutter = 9, rowHeight = 22 })
assert(gh == 18 + 2 * 22 + 6 and gridHost:GetHeight() == gh, "Grid computes total height")

local stackHost = newFrame("Frame")
local s1, s2 = newFrame("Frame"), newFrame("Frame")
s1:SetHeight(22)
s2:SetHeight(36)
s2.stretch = true
assert(U.Stack(stackHost, { s1, s2 }, { gap = 6, gutter = 9 }) == 9 + 22 + 6 + 36 + 9, "Stack computes height")
assert(#s2.points == 2 and s2.points[2][1] == "TOPRIGHT", "Stack stretches flagged rows")

local pBtn, sBtn = newFrame("Button"), newFrame("Button")
pBtn.Text, sBtn.Text = newFrame("FontString"), newFrame("FontString")
U.ActionRow(host, pBtn, sBtn, { gap = 6, right = -10, bottom = 8, height = 22 })
assert(pBtn:GetHeight() == 22 and sBtn.lastPoint[2] == pBtn, "ActionRow aligns secondary beside primary")

U.ButtonWidthForText = function()
	return 140
end
local grpBtns = { newFrame("Button"), newFrame("Button"), newFrame("Button") }
local ghGroup = U.FitButtonGroup(host, grpBtns, 200, { gap = 6, height = 22 })
assert(ghGroup == 50, "FitButtonGroup splits overflowing buttons cleanly into two rows")

local minW, minH = U.DeriveMinSize({ a = { minW = 300, minH = 220 }, b = { minW = 420, minH = 180 } }, 30, 50)
assert(minW == 450 and minH == 270, "DeriveMinSize takes max across pages")

for _, k in ipairs(SAVED_KEYS) do
	_G[k] = saved[k]
end
print("layout tests ok")
