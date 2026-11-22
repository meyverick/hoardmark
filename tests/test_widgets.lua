-- test_widgets.lua -- headless tests for Track B/H windows, buttons, text fields, value rows, and move clamps.

local DIR = (arg and arg[1] and not arg[1]:match("%.lua$")) and arg[1] or "."
local SAVED_KEYS, saved = {}, {}
for k in
	("CreateFrame GetCursorPosition GetGameTime InCombatLockdown UnitAffectingCombat UIParent UISpecialFrames UIErrorsFrame C_Sound SOUNDKIT C_Texture GameFontNormalSmall GetPhysicalScreenSize IsGamePadCursorControlEnabled"):gmatch(
		"%S+"
	)
do
	SAVED_KEYS[#SAVED_KEYS + 1], saved[k] = k, _G[k]
end

local scripts, played = {}, {}
local frame_mt = {}
local function newFrame(kind, _, _, tmpl)
	local f = setmetatable({ kind = kind, template = tmpl }, frame_mt)
	if tmpl == "PortraitFrameTemplateNoCloseButton" or tmpl == "DefaultPanelTemplate" then
		f.TitleContainer = { TitleText = setmetatable({}, frame_mt) }
		f.SetTitle = function(s, t)
			s.TitleContainer.TitleText:SetText(t)
		end
	end
	if tmpl == "PanelResizeButtonTemplate" then
		f.SetOnResizeStoppedCallback = function(s, cb)
			s._resizeStopped = cb
		end
	end
	if tmpl == "UIPanelGoldButtonTemplate" then
		-- The client seats three chrome textures plus a highlight texture on the button.
		f.Left, f.Middle, f.Right = newFrame(), newFrame(), newFrame()
		local highlight = newFrame()
		f.GetHighlightTexture = function()
			return highlight
		end
	end
	return f
end
local function run(self, event, ...)
	if self[event] then
		self[event](self, ...)
	end
	for _, hook in ipairs((self._hooks or {})[event] or {}) do
		hook(self, ...)
	end
end
local SET = {
	SetShown = "shown",
	SetAlpha = "a",
	SetText = "t",
	EnableGamePadButton = "pad",
	SetValue = "v",
	SetFrameLevel = "lvl",
}
local DEF =
	{ GetAlpha = 1, GetText = "", GetValue = 0, GetFrameLevel = 1, IsShown = true, HasFocus = false, IsEnabled = true }
local GET = {
	GetAlpha = "a",
	GetText = "t",
	GetValue = "v",
	GetFrameLevel = "lvl",
	IsShown = "shown",
	HasFocus = "foc",
	IsEnabled = "en",
}
local NUM = { GetEffectiveScale = 1, GetWidth = 1000, GetHeight = 600 }
local EDGE = { GetLeft = { 4, 0 }, GetRight = { 4, 200 }, GetBottom = { 5, 0 }, GetTop = { 5, 200 } }
local METHODS = {
	SetTexCoord = function(self, left, right, top, bottom)
		self._texCoords = { left, right, top, bottom }
	end,
	SetWidth = function(self, width)
		self._width = width
	end,
	SetHeight = function(self, height)
		self._height = height
	end,
	ClearAllPoints = function(self)
		self._point = nil
	end,
	SetAllPoints = function(self, other)
		self._allPoints = other
	end,
	SetScript = function(self, event, fn)
		scripts[#scripts + 1] = { self = self, event = event, fn = fn }
		self[event] = fn
	end,
	HookScript = function(self, event, fn)
		self._hooks = self._hooks or {}
		self._hooks[event] = self._hooks[event] or {}
		table.insert(self._hooks[event], fn)
	end,
	GetStringWidth = function(self)
		return #(self.t or "") * 6
	end,
	SetPoint = function(self, ...)
		self._point = { ... }
	end,
	SetSize = function(self, width, height)
		self._size = { width, height }
	end,
	GetPoint = function(self)
		return unpack(self._point or {})
	end,
	SetEnabled = function(self, value)
		self.en = value ~= false
		run(self, self.en and "OnEnable" or "OnDisable")
	end,
	SetMinMaxValues = function(self, low, high)
		self._range = { low, high }
	end,
	SetAtlas = function(self, atlas)
		self.atlas = atlas
	end,
	SetBlendMode = function(self, mode)
		self.blend = mode
	end,
	GetBlendMode = function(self)
		return self.blend
	end,
	SetVertexColor = function(self, _, _, _, a)
		self.va = a
	end,
}
frame_mt.__index = function(self, name)
	if name:match("^%l") or name:sub(1, 1) == "_" then
		return nil
	end
	if METHODS[name] then
		return METHODS[name]
	end
	if name == "Show" or name == "Hide" then
		return function(s)
			local v = name == "Show"
			if s:IsShown() ~= v then
				s.shown = v
				run(s, "On" .. name)
			end
		end
	elseif name == "SetFocus" or name == "ClearFocus" then
		return function(s)
			s.foc = name == "SetFocus"
			run(s, s.foc and "OnEditFocusGained" or "OnEditFocusLost")
		end
	elseif name == "Click" then
		return self.kind == "Button" and function(s)
			if s:IsEnabled() then
				run(s, "OnClick")
			end
		end or nil
	elseif EDGE[name] then
		return function(s)
			return s._edge and s._point[EDGE[name][1]] + EDGE[name][2] or nil
		end
	elseif NUM[name] then
		return function()
			return NUM[name]
		end
	elseif SET[name] then
		return function(s, value)
			s[SET[name]] = value
		end
	elseif GET[name] then
		return function(s)
			local v = s[GET[name]]
			return v == nil and DEF[name] or v
		end
	elseif name:sub(1, 6) == "Create" or name == "GetStatusBarTexture" then
		return newFrame
	end
	return function() end
end
_G.CreateFrame = newFrame
local combat, cursor = false, { 0, 0 }
function GetCursorPosition()
	return cursor[1], cursor[2]
end
function InCombatLockdown()
	return combat
end
_G.UnitAffectingCombat = InCombatLockdown
function GetGameTime()
	return 12, 0
end
_G.UIParent = newFrame()
_G.UISpecialFrames = nil
_G.UIErrorsFrame = { AddMessage = function() end }
_G.C_Sound = {
	PlaySound = function(id)
		played[#played + 1] = id
	end,
}
_G.SOUNDKIT = {
	IG_MAINMENU_OPEN = 1,
	IG_MAINMENU_CLOSE = 2,
	IG_MAINMENU_OPTION_CHECKBOX_ON = 3,
	IG_CHARACTER_INFO_TAB = 4,
	U_CHAT_SCROLL_BUTTON = 5,
	IG_CHARACTER_INFO_OPEN = 6,
	IG_CHARACTER_INFO_CLOSE = 7,
}
_G.C_Texture = { GetAtlasInfo = newFrame }

local ns = {}
local MODS = "style:ui-style motion:ui-motion palette:ui-palette layout:ui-layout "
	.. "widgets:ui-style-widgets widgets_more:ui-widgets-more focus:ui-focus legend:ui-legend"
for a, b in MODS:gmatch("(%S+):(%S+)") do
	local chunk = loadfile(DIR .. "/" .. a .. ".lua") or loadfile(DIR .. "/" .. b .. "-template.lua")
	assert(chunk, "cannot load " .. a .. " from " .. DIR)
	chunk("Test", ns)
end
local U, UIFocus = ns.UIStyle, ns.UIFocus

local function tick(dt)
	for i = #scripts, 1, -1 do
		if scripts[i].event == "OnUpdate" and scripts[i].fn then
			scripts[i].fn(scripts[i].self, dt)
			return
		end
	end
end

-- Window: Track B native shell always; Escape registered once.
local win = U.CreateWindow("TestWin", 300, 200, "Title", {}, { point = "CENTER", x = 0, y = 0 })
assert(not win:IsShown() and win.track == "B" and not win.veil, "Track B starts hidden with no veil")
assert(win.shell.template == "PortraitFrameTemplateNoCloseButton" and win.insets[1].template == "InsetFrameTemplate")
assert(win.close.template == "UIPanelCloseButtonNoScripts" and win.grip.template == "PanelDragBarTemplate")
local cpoint = { win.close:GetPoint() }
assert(
	cpoint[1] == "TOPRIGHT" and cpoint[2] == win and cpoint[3] == "TOPRIGHT" and cpoint[4] == 0 and cpoint[5] == 3,
	"close button nests on the frame corner per Camelot anchors"
)
assert(win.close._size[1] == 28 and win.close._size[2] == 28, "close button uses the native 28x28 hit area")
local res = U.CreateWindow("TestRes", 300, 200, "R", {}, nil, { portrait = false, resizable = true })
assert(res.shell.template == "DefaultPanelTemplate" and res.resize.template == "PanelResizeButtonTemplate")
combat = true
assert(not res.onResizeStartCallback() and not res.onDragStartCallback(), "Track B drag and resize lock in combat")
combat = false
U.CreateWindow("TestWin", 300, 200, "Title", {}, nil)
local registered = 0
for _, name in ipairs(_G.UISpecialFrames) do
	registered = registered + (name == "TestWin" and 1 or 0)
end
assert(registered == 1, "a window name is registered for Escape once")

-- Open fade with UIFocus attached: monotonic fade-in, clean Dismiss, Rest mid-Dismiss safe, Open rescues a fade-out.
local fm = UIFocus.New(win)
local btn = U.CreateButton(win.content, "Act", 80, function() end)
local box = U.CreateTextField(win.content, 160, { placeholder = "Reason" }) -- keyboard-task: reason
fm:AddZone("main", { btn, box })
U.reduceMotion = false
U.Open(win)
fm:Open()
assert(win:IsShown() and win:GetAlpha() == 0, "first Open shows the window and starts fade at 0")
local prevAlpha = 0
for _ = 1, 10 do
	tick(0.02)
	assert(win:GetAlpha() >= prevAlpha, "open fade with focus never dips backward")
	prevAlpha = win:GetAlpha()
end
assert(win:GetAlpha() == 1, "the fade ends at full alpha")
U.Dismiss(win)
tick(0.05)
assert(win:IsShown() and win:GetAlpha() < 1, "a window mid-dismiss is still shown and fading")
U.Open(win)
fm:Open()
tick(0.5)
assert(win:IsShown() and win:GetAlpha() == 1, "Open during a fade-out brings the window back")
U.Dismiss(win)
tick(0.06)
U.Rest(win)
tick(0.1)
tick(0.1)
assert(not win:IsShown() and win:GetAlpha() == 1, "Rest mid-Dismiss keeps hidden reset alpha 1")
U.reduceMotion = true

-- Close button: sits above the drag grip and dismisses the window even in combat.
assert(win.close:GetFrameLevel() > win.grip:GetFrameLevel(), "close button sits above drag grip")
U.Open(win)
combat = true
win.close.OnClick(win.close)
assert(not win:IsShown(), "close button dismisses window in combat")
combat = false

-- Real CreateButton in AddZone: mouse move after key navigation clears keyDriven, hides marker, and cools hot on leave.
U.Open(win)
fm:Open()
cursor[1], cursor[2] = 0, 0
U.MouseMoved()
win.OnKeyDown(win, "DOWN")
assert(fm.keyDriven == true and fm.marker:IsShown(), "arrow key enables keyDriven marker")
cursor[1], cursor[2] = 40, 40
run(btn, "OnEnter")
assert(not fm.keyDriven and not fm.marker:IsShown() and not btn.padFocused, "mouse hover clears keyDriven")
run(btn, "OnLeave")
assert(btn.hot == 0, "leaving a mouse-hovered button after key navigation cools hot back to 0")

-- Text field: refuses focus in combat, Activate() focuses EditBox (no Click), and the back button leaves it.
combat = true
box:SetFocus()
assert(not box:HasFocus(), "a text field refuses focus in combat")
combat = false
fm:Focus(box)
fm:Activate()
assert(box:HasFocus() and box.pad == true, "fm:Activate() focuses CreateTextField and listens for the pad")
box.OnGamePadButtonDown(box, "PAD2")
assert(not box:HasFocus() and box.pad == false, "the back button leaves the field")

-- Value row: locked in combat and when disabled; steps out of combat when enabled.
local value = 10
local function gv()
	return value
end
local function sv(v)
	value = v
end
local row = U.CreateValueRow(win.content, "Step", { min = 0, max = 100, step = 5, get = gv, set = sv })
combat = true
row:Step(1)
assert(value == 10, "a value row does not change in combat")
combat = false
row:SetEnabled(false)
row:Step(1)
row.OnMouseWheel(row, 1)
row.arrows[1].OnClick(row.arrows[1])
assert(value == 10, "a disabled value row ignores Step, wheel and arrow clicks")
assert(
	btn.template == "UIPanelButtonTemplate" and btn.hoverGlow and btn.label,
	"buttons use native chrome and additive glow"
)
assert(row.ResultBG and row.ResultBG.atlas == "groupfinder-highlightbar", "value rows rest on Forever parchment band")
assert(
	row.Highlight and row.Highlight.atlas == "groupfinder-highlightbar-blue" and row.Highlight:GetBlendMode() == "ADD",
	"value rows hover with Forever blue ADD wash"
)
played = {}
row:SetEnabled(true)
row:Step(1)
assert(value == 15 and played[1] == _G.SOUNDKIT.U_CHAT_SCROLL_BUTTON, "enabled value row steps with sound")

-- Primary role: exactly one primary action per surface; secondaries share the standard fill.
local primA = U.CreateButton(win.content, "Save", 90, function() end, { primary = true })
local primB = U.CreateButton(win.content, "Forget", 80, function() end)
local primC = U.CreateButton(win.content, "Back", 90, function() end)
local primaries = 0
for _, b in ipairs({ primA, primB, primC }) do
	if b.isPrimary then
		primaries = primaries + 1
	end
end
assert(primA.template == "UIPanelGoldButtonTemplate", "primary uses gold native chrome")
assert(
	primB.template == "UIPanelButtonTemplate" and primC.template == "UIPanelButtonTemplate",
	"secondaries use standard native chrome"
)
assert(primaries == 1, "exactly one primary per surface")
assert(primA.isPrimary == true and not primB.isPrimary, "primary flag marks the primary action")

-- Gold template double: the client seats three chrome textures and a highlight texture on the
-- button, so widget code can crop them like the shipped art (task 1.2 asserts the crop itself).
assert(primA.Left and primA.Middle and primA.Right, "gold template exposes Left, Middle and Right chrome textures")
local goldGlow = primA:GetHighlightTexture()
assert(goldGlow and goldGlow.ClearAllPoints and goldGlow.SetAllPoints, "gold template exposes its highlight texture")

-- Gold crop (issues #3-#5): the visible gold body fills the frame like the red art.
-- GOLD_BODY pins the measured solid-body coordinates as literals, so a production-side
-- typo cannot move the expectation with it.
local GOLD_BODY = {
	left = { 15 / 64, 1, 1 / 32, 27 / 32 },
	middle = { 0, 1, 1 / 32, 27 / 32 },
	right = { 0, 14 / 32, 1 / 32, 27 / 32 },
	leftWidth = 49,
	rightWidth = 14,
}
local crop = U.GOLD_CROP
assert(crop.left.width == 49 and crop.right.width == 14, "gold caps are 49 and 14 units wide")
local function texEquals(region, want)
	local got = region._texCoords
	if not got or #got ~= #want then
		return false
	end
	for i, v in ipairs(want) do
		if got[i] ~= v then
			return false
		end
	end
	return true
end
assert(texEquals(primA.Left, GOLD_BODY.left), "Left crops to its solid body")
assert(texEquals(primA.Middle, GOLD_BODY.middle), "Middle crops to its solid body")
assert(texEquals(primA.Right, GOLD_BODY.right), "Right crops to its solid body")
assert(primA.Left._width == 49 and primA.Right._width == 14, "gold caps keep their native widths")
assert(goldGlow._allPoints == primA, "gold highlight re-anchors to the whole frame")
local function centred(candidate)
	local pt, rel, relPt, x, y = candidate.label:GetPoint()
	return pt == "CENTER" and rel == candidate and relPt == "CENTER" and x == 0 and y == 0
end
assert(centred(primA) and centred(primB), "primary and secondary labels sit on the frame centre")

-- Gold crop invariants (Layer 2): crops stay inside the texture, the fixed caps fit the
-- narrowest primary frame, equal frames align, and cropping is idempotent.
do
	for _, part in ipairs({ GOLD_BODY.left, GOLD_BODY.middle, GOLD_BODY.right }) do
		assert(#part == 4, "each gold crop is one texture-coordinate tuple")
		for _, v in ipairs(part) do
			assert(v >= 0 and v <= 1, "gold crop coordinates stay inside the texture")
		end
		assert(part[3] < part[4], "gold crop top sits above its bottom")
	end
	-- Narrowest primary frame the addon builds: Save at 90 (config_view.lua); Start 124,
	-- Import 104, Recover 112, Apply 120.
	assert(crop.left.width + crop.right.width == 63, "gold caps total 63 units")
	assert(crop.left.width + crop.right.width < 90, "gold caps fit the narrowest primary frame")
	local twin = U.CreateButton(win.content, "Save", 90, function() end, { primary = true })
	local other = U.CreateButton(win.content, "Forget", 90, function() end)
	assert(twin._size[2] == other._size[2], "equal frames share one height")
	assert(centred(twin) and centred(other), "equal frames share one label anchor")
	assert(
		twin.Left._width == primA.Left._width and twin.Right._width == primA.Right._width,
		"rebuilding a primary repeats the cap widths"
	)
	assert(
		texEquals(twin.Left, GOLD_BODY.left)
			and texEquals(twin.Middle, GOLD_BODY.middle)
			and texEquals(twin.Right, GOLD_BODY.right),
		"rebuilding a primary repeats the crop"
	)
end

-- Resize stopped forwards the real window (regression: wrapper-table nil call in ClampSideTabs).
do
	local seen
	local rw = U.CreateWindow("TestResizeFwd", 300, 200, "R", {}, nil, {
		portrait = false,
		resizable = true,
		onResize = function(w)
			seen = w
		end,
	})
	assert(rw.resize and rw.resize._resizeStopped, "resize stores its stopped callback")
	local clamped, insetRight = false, nil
	rw.SetClampedToScreen = function(s, v)
		clamped = (s == rw and v == true)
	end
	rw.SetClampRectInsets = function(s, _, right)
		s._insetRight = right
		insetRight = right
	end
	rw.resize._resizeStopped(rw)
	assert(seen == rw, "resize stopped forwards the real window to onResize")
	U.ClampSideTabs(rw, 56)
	assert(clamped and insetRight == 56, "clamp keeps the side-tab rail on screen")
	assert(pcall(U.ClampSideTabs, {}, 44), "clamp tolerates frames without clamp methods")
end

-- Button halo fit: the hover glow ring stays flush inside native button bounds (no spill).
-- Legend, TabRail, Bar, Pool, ShowPage, ScrollList, and Move edge clamp verified in test_scrolllist.lua.
do
	local fitBtn = U.CreateButton(win.content, "Fit", 120, function() end)
	local glow = assert(fitBtn.hoverGlow, "buttons carry a hover glow")
	for _, corner in ipairs({ "tl", "tr", "bl", "br" }) do
		local tex = assert(glow.textures[corner], "halo has corner " .. corner)
		local point, anchor, relPoint, x, y = tex:GetPoint()
		assert(anchor == fitBtn, "halo corner anchors to its button")
		assert(x == 0 and y == 0, "halo corner sits flush with no outset spill")
		assert(point == relPoint, "halo corner keeps its own anchor point")
	end
end
-- Focus marker glow: tight halo hugs the focused control (no oversized gliding square).
do
	local mfm = UIFocus.New(win.content)
	local mglow = assert(mfm.marker and mfm.marker.glow, "focus builds a marker glow")
	for _, corner in ipairs({ "tl", "tr", "bl", "br" }) do
		local tex = assert(mglow.textures[corner], "marker glow has corner " .. corner)
		local point, anchor, relPoint, x, y = tex:GetPoint()
		assert(anchor == mfm.marker, "marker glow corner anchors to its marker")
		assert(x == 0 and y == 0, "marker glow corner sits flush with no outset spill")
		assert(point == relPoint, "marker glow corner keeps its own anchor point")
	end
end
-- Countdown bar casting chrome: Forever border art when the client ships it.
do
	local cbar = U.CreateBar(win.content, 200, 10)
	assert(cbar.backdrop and cbar.backdrop.atlas == "UI-CastingBar-Background", "bar uses Forever casting backdrop")
	assert(cbar.border and cbar.border.atlas == "UI-CastingBar-Frame", "bar uses Forever casting border")
	assert(cbar.spark.atlas == "UI-CastingBar-Pip", "bar spark uses the Forever pip")
	assert(cbar.track:IsShown() == false, "flat track hides under casting chrome")
end
do
	local savedTex = _G.C_Texture
	_G.C_Texture = nil
	local fbar = U.CreateBar(win.content, 200, 10)
	assert(fbar.backdrop == nil and fbar.border == nil, "no chrome without atlas support")
	assert(fbar.track:IsShown(), "flat track shows as fallback")
	assert(fbar.spark.atlas == nil, "spark keeps flat art as fallback")
	_G.C_Texture = savedTex
end
-- FitButton (width, state fonts) is covered by tests/test_fitbutton.lua.
for _, k in ipairs(SAVED_KEYS) do
	_G[k] = saved[k]
end
print("widgets tests ok")
