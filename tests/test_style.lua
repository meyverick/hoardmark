-- ui-style-test-template.lua -- headless tests for FlareUI style.lua primitives.
-- Run: luajit tests/test_style.lua (from addon folder) or luajit references/ui-style-test-template.lua references

local DIR = (arg and arg[1] and not arg[1]:match("%.lua$")) and arg[1] or "."
local SAVED_KEYS, saved = {}, {}
for k in
	("CreateFrame GetCursorPosition InCombatLockdown UnitAffectingCombat UIParent UISpecialFrames UIErrorsFrame C_Sound SOUNDKIT C_Texture C_Item C_GamePad C_InputInterfaceStyle CreateColor Enum GameFontNormalSmall GetPhysicalScreenSize IsGamePadCursorControlEnabled SmartNavigation_MarkFrameIgnored GetTime"):gmatch(
		"%S+"
	)
do
	SAVED_KEYS[#SAVED_KEYS + 1], saved[k] = k, _G[k]
end

local combat, cursor, played = false, { 0, 0 }, {}
local clock = 0
local frame_mt
local function newFrame(kind, name, parent, template)
	local f = setmetatable({
		kind = kind,
		name = name,
		parent = parent,
		template = template,
		_lvl = 1,
		_textScale = 1,
	}, frame_mt)
	return f
end
frame_mt = {
	__index = function(_, name)
		if name:match("^%l") or name:sub(1, 1) == "_" then
			return nil
		end
		if name == "CreateTexture" then
			return function(s, _, layer, _, sub)
				local t = newFrame("Texture", nil, s)
				t.layer, t.sub = layer, sub
				return t
			end
		elseif name == "CreateFontString" then
			return function(s, _, _, font)
				local fs = newFrame("FontString", nil, s)
				fs.font = font
				return fs
			end
		elseif name == "SetAllPoints" then
			return function(s, rel)
				s.allPoints = rel or s.parent
			end
		elseif name == "SetPoint" then
			return function(s, ...)
				s.lastPoint = { ... }
			end
		elseif name == "SetHeight" then
			return function(s, h)
				s.h = h
			end
		elseif name == "SetFrameLevel" then
			return function(s, l)
				s._lvl = l
			end
		elseif name == "GetFrameLevel" then
			return function(s)
				return s._lvl
			end
		elseif name == "Set" .. "ColorTexture" then
			return function(s, r, g, b, a)
				s.colorTex = { r, g, b, a }
			end
		elseif name == "SetGradient" then
			return function(s, orient, c1, c2)
				s.gradient = { orient, c1, c2 }
			end
		elseif name == "SetTexture" then
			return function(s, p)
				s.texture = p
			end
		elseif name == "SetTextureSliceMargins" then
			return function(s, ...)
				s.margins = { ... }
			end
		elseif name == "SetTextureSliceMode" then
			return function(s, m)
				s.sliceMode = m
			end
		elseif name == "SetVertexColor" then
			return function(s, r, g, b, a)
				s.vc = { r, g, b, a }
			end
		elseif name == "SetSnapToPixelGrid" then
			return function(s, v)
				s.snap = v
			end
		elseif name == "SetTexelSnappingBias" then
			return function(s, v)
				s.bias = v
			end
		elseif name == "SetBackdrop" then
			return function(s, bd)
				s.backdrop = bd
			end
		elseif name == "SetBackdropColor" then
			return function(s, r, g, b, a)
				s.bgc = { r, g, b, a }
			end
		elseif name == "SetBackdropBorderColor" then
			return function(s, r, g, b, a)
				s.bdc = { r, g, b, a }
			end
		elseif name == "SetText" then
			return function(s, t)
				s.text = t
			end
		elseif name == "GetText" then
			return function(s)
				return s.text or ""
			end
		elseif name == "SetTextScale" then
			return function(s, sc)
				s._textScale = sc
			end
		elseif name == "GetUnboundedStringWidth" then
			return function(s)
				return #(s.text or "") * 10
			end
		elseif name == "GetNumLines" then
			return function(s)
				return math.max(1, math.ceil((#(s.text or "") * 10 * s._textScale) / (s._fitW or 100)))
			end
		elseif name == "SetAtlas" then
			return function(s, a)
				s.atlas = a
			end
		elseif name == "SetDesaturated" then
			return function(s, d)
				s.desat = d
			end
		elseif name == "SetSize" then
			return function(s, w, h)
				s.w, s.h = w, h
			end
		elseif name == "SetAlpha" then
			return function(s, a)
				s.a = a
			end
		elseif name == "SetJustifyH" then
			return function(s, j)
				s.justify = j
			end
		end
		return function() end
	end,
}

_G.CreateFrame = newFrame
_G.UIParent = newFrame("Frame", "UIParent")
_G.UIErrorsFrame = {
	AddMessage = function(_, m)
		_G.__lastErr = m
	end,
}
_G.InCombatLockdown = function()
	return combat
end
_G.UnitAffectingCombat = _G.InCombatLockdown
_G.GetTime = function()
	return clock
end
_G.GetCursorPosition = function()
	return cursor[1], cursor[2]
end
_G.C_Sound = {
	PlaySound = function(id)
		played[#played + 1] = id
	end,
}
_G.SOUNDKIT = { IG_CHARACTER_INFO_OPEN = 839 }
_G.C_Texture = {
	GetAtlasInfo = function(name)
		return name ~= "missing" and { width = 16, height = 16 } or nil
	end,
}
_G.C_Item = {
	GetItemQualityColor = function(q)
		return q == 4 and 0.64 or 1, q == 4 and 0.21 or 1, q == 4 and 0.93 or 1
	end,
}
_G.CreateColor = function(r, g, b, a)
	return { r = r, g = g, b = b, a = a or 1 }
end
_G.Enum = { UITextureSliceMode = { Stretched = 0 }, InputDeviceInterfaceType = { Gamepad = 1 } }
local ignored = {}
_G.SmartNavigation_MarkFrameIgnored = function(f)
	ignored[f] = true
end

local ns = {}
local chunk = loadfile(DIR .. "/style.lua") or loadfile(DIR .. "/ui-style-template.lua")
assert(chunk, "cannot load style.lua from " .. DIR)
chunk("Test", ns)
local U = ns.UIStyle

-- Palette tokens, DRAWN keys, SoftColor, Quality.
assert(U.PALETTE.bronze3 == "#A67D45" and U.PALETTE.ground == "#0D0A08", "fixed FlareUI palette hexes present")
for _, key in ipairs({
	"navHeading",
	"navText",
	"resetDisabled",
	"chevronDisabled",
	"cardPlateSelected",
	"cardLabelSelected",
	"cardPlateHover",
	"cardLabelHover",
	"cardPlateIdle",
	"cardLabelIdle",
}) do
	assert(U.PALETTE[key] ~= nil, "named palette token present: " .. key)
	local r, g, b = U.Color(key)
	assert(r >= 0 and g >= 0 and b >= 0, "named palette token resolves: " .. key)
end
assert(U.DRAWN.hoverWash == 0.26 and U.DRAWN.overlayAlpha == 0.95, "DRAWN alphas present")
local sr, sg, sb = U.SoftColor(0.2, 0.8, 0.2)
assert(sg > sr and sr > 0.2, "SoftColor softens saturation cleanly")
local qr, _, qb = U.Quality(4)
assert(math.abs(qb - 0.93) < 0.01 and qr < qb, "Quality delegates to C_Item")

-- Combat lock & Guard.
local ran = 0
local fn = U.Guard(function()
	ran = ran + 1
end)
combat = true
fn()
assert(ran == 0 and U.Locked(), "Guard refuses in combat")
combat = false
fn()
assert(ran == 1 and not U.Locked(), "Guard executes out of combat")

-- Nine-slice noSnap & Rounded.
local t = newFrame("Texture")
assert(U.NoSnap(t) == t and t.snap == false and t.bias == 0, "NoSnap clears pixel grid snapping")
U.Rounded(t, "goldHighlight", 0.26)
assert(
	t.texture == U.ROUND_RECT and t.margins[1] == 8 and math.abs(t.vc[4] - 0.26) < 1e-6,
	"Rounded sets 9-slice margins and vertex tint"
)

-- Bronze Box & Edge helpers + Gradient + Line.
local box = newFrame("Frame")
U.Box(box, 0.40)
assert(box.backdrop.edgeFile == U.THIN_BORDER and box.backdrop.edgeSize == 8, "Box uses ThinBackdrop")
assert(math.abs(box.bgc[4] - 0.40) < 1e-6, "Box sets fill alpha")
local edgeFrame = U.ThickEdge(box)
assert(
	edgeFrame.backdrop.edgeFile == U.THICK_BORDER and edgeFrame.backdrop.edgeSize == 12,
	"ThickEdge uses THICK_BORDER"
)
local grad = U.Gradient(box, "BACKGROUND", "HORIZONTAL", "bronze4", "bronze1")
assert(grad.gradient[1] == "HORIZONTAL", "Gradient sets orientation and colors")
local line = U.Line(box)
assert(line.h == 1 and line.colorTex ~= nil, "Line sets 1px bronze separator")

-- Text + FitText scaling.
local fs = U.Text(box, "body")
fs._fitW = 80
fs:SetText("Long Label Name")
U.FitText(fs, 80, 1)
assert(fs._textScale >= 0.7 and fs._textScale < 1, "FitText scales single-line labels down to >= 0.7")
fs:SetText("Two Words Overflowing Tightly Here")
U.FitText(fs, 80, 2)
assert(fs._textScale >= 0.7, "FitText fits multi-line strings safely")

-- Shipped font role mapping checks (zero literal paths).
for _, fontObj in pairs(U.ROLES) do
	assert(not fontObj:find("[/\\]"), "ROLES strictly uses shipped Blizzard font objects")
end

-- IgnorePadNav, Debounced Play, KeyText, MouseMoved, Icon.
U.IgnorePadNav(box)
assert(box.ignorePadNav and ignored[box], "IgnorePadNav marks frame")
clock = 1.0
U.Play("windowOpen")
U.Play("windowOpen")
assert(#played == 1, "Play debounces rapid duplicate cues")
clock = 1.1
U.Play("windowOpen")
assert(#played == 2, "Play allows cue after cooldown")
assert(U.KeyText("PAD1") == "A", "KeyText maps gamepad key")

cursor[1], cursor[2] = 0, 0
assert(not U.MouseMoved(), "unchanged cursor is not MouseMoved")
cursor[1] = 10
assert(U.MouseMoved(), "4px+ motion triggers MouseMoved")
local ic = U.Icon(box, "missing", 16, "!")
assert(ic.isText and ic.region.text == "!", "Icon falls back cleanly on missing atlas")

-- Strict Gamepad UI mode follows C_InputInterfaceStyle only (desktop C_GamePad defaults enabled in MKB).
do
	local padActive, styleNow = true, 0
	_G.C_GamePad = {
		GetActiveDeviceID = function()
			return padActive and 1 or -1
		end,
		IsEnabled = function()
			return padActive
		end,
	}
	_G.C_InputInterfaceStyle = {
		GetCurrentStyle = function()
			return styleNow
		end,
	}
	assert(not U.IsGamepadUI(), "IsGamepadUI stays false in MKB style even when C_GamePad is enabled/connected")
	styleNow = 1
	assert(U.IsGamepadUI(), "IsGamepadUI returns true only when C_InputInterfaceStyle matches Gamepad")
	_G.C_InputInterfaceStyle = nil
	assert(not U.IsGamepadUI(), "IsGamepadUI defaults false when C_InputInterfaceStyle is unavailable")
end

for _, k in ipairs(SAVED_KEYS) do
	_G[k] = saved[k]
end
print("style tests ok")
