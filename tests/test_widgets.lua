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
local function newFrame(kind, _, parent, tmpl)
	local p = type(kind) == "table" and kind or parent
	local f = setmetatable({ kind = kind, parent = type(p) == "table" and p or nil, template = tmpl }, frame_mt)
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
	if tmpl == "LargeSideTabButtonTemplate" then
		f.Icon = setmetatable({}, frame_mt)
		f.SetFillToInterior = function(s, v)
			s._fill = v
		end
		f.SetCustomOnMouseUpHandler = function(s, cb)
			s._mouseUp = cb
		end
		f.SetChecked = function(s, v)
			s._checked = v
		end
	end
	if tmpl == "UIPanelGoldButtonTemplate" or tmpl == "UIPanelButtonTemplate" then
		f.Left = setmetatable({ parent = f }, frame_mt)
		f.Middle = setmetatable({ parent = f }, frame_mt)
		f.Right = setmetatable({ parent = f }, frame_mt)
		f._highlight = setmetatable({ parent = f }, frame_mt)
		f.GetHighlightTexture = function(s)
			return s._highlight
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
	GetParent = function(self)
		return self.parent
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
	SetAllPoints = function(self, target)
		self.allPoints = target or self.parent or _G.UIParent
	end,
	ClearAllPoints = function(self)
		self._point = nil
		self.allPoints = nil
	end,
	SetSize = function(self, width, height)
		self._size = { width, height }
	end,
	SetWidth = function(self, width)
		local h = self._size and self._size[2] or 28
		self._size = { width, h }
	end,
	GetWidth = function(self)
		return (self._size and self._size[1]) or NUM.GetWidth
	end,
	GetHeight = function(self)
		return (self._size and self._size[2]) or NUM.GetHeight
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
	SetTexture = function(self, tex)
		self.texture = tex
	end,
	SetTexCoord = function(self, ...)
		self.texCoords = { ... }
	end,
	SetDesaturated = function(self, flag)
		self.desaturated = flag == true
	end,
	AddMaskTexture = function(self, mask)
		self.masks = self.masks or {}
		self.masks[#self.masks + 1] = mask
	end,
	SetBlendMode = function(self, mode)
		self.blend = mode
	end,
	GetBlendMode = function(self)
		return self.blend
	end,
	SetVertexColor = function(self, r, g, b, a)
		self.vr, self.vg, self.vb, self.va = r, g, b, a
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
local hud = U.CreateWindow("TestHud", 280, 180, "HUD", {}, nil, { track = "H" })
assert(hud.track == "H" and hud._hasVeil == true and hud.veil ~= nil and hud.close ~= nil, "track H window builds veil")
U.Open(hud)
assert(hud:IsShown() and played[#played] == _G.SOUNDKIT.IG_MAINMENU_OPEN, "track H window shows with hud open sound")
U.Dismiss(hud)
assert(played[#played] == _G.SOUNDKIT.IG_MAINMENU_CLOSE, "track H window plays hud close sound")
tick(1)
assert(not hud:IsShown(), "track H window dismisses after fade")

local host = newFrame("Frame")
local panel = U.CreatePanel(host, 200, 120, { read = true })
assert(
	panel.track == "H" and panel._hasVeil == true and panel.veil ~= nil and panel.edge ~= nil,
	"CreatePanel builds veil"
)
assert(not pcall(U.CreatePanel, panel, 100, 60), "nested veil on panel rejected")
assert(not pcall(U.CreatePanel, hud.content, 100, 60), "nested veil inside Track H window rejected")

local tabHost = newFrame("Frame")
local clamped
tabHost.SetClampRectInsets = function(_, l, r, t, b)
	clamped = { l, r, t, b }
end
local switched = {}
local sideRail
sideRail = U.CreateSideTabRail(tabHost, {
	{ key = "alpha", label = "Alpha", icon = "Interface\\Icons\\INV_Misc_QuestionMark" },
	{ key = "beta", label = "Beta" },
}, function(k)
	switched[#switched + 1] = k
	sideRail:SetActive(k)
end)
assert(
	sideRail.active == "alpha" and sideRail.alpha._checked == true and sideRail.beta._checked == false,
	"side rail initial active"
)
assert(clamped ~= nil and clamped[2] == 56, "side rail expands right clamp inset")
sideRail:Step(1)
assert(
	#switched == 1 and switched[1] == "beta" and sideRail.active == "beta" and sideRail.beta._checked == true,
	"side rail Step switches active"
)
sideRail.alpha._mouseUp(sideRail.alpha, "LeftButton", true)
assert(#switched == 2 and switched[2] == "alpha" and sideRail.active == "alpha", "side rail click switches active")

-- Primary gold crop & centered label: Left/Middle/Right solid-body crop and full-frame highlight.
do
	local c = U.GOLD_CROP
	assert(primA.Left.texCoords and primA.Left:GetWidth() == c.left.width, "primary crops Left slice to solid width")
	assert(primA.Left.texCoords[1] == c.left.tex[1] and primA.Left.texCoords[4] == c.left.tex[4], "Left tex coords")
	assert(
		primA.Middle.texCoords[1] == c.middle.tex[1] and primA.Middle.texCoords[4] == c.middle.tex[4],
		"Middle tex coords"
	)
	assert(primA.Right.texCoords and primA.Right:GetWidth() == c.right.width, "primary crops Right slice")
	assert(primA:GetHighlightTexture().allPoints == primA, "primary highlight spans full frame")
	local lp, lrel, lrp, lx, ly = primA.label:GetPoint()
	assert(lp == "CENTER" and lrel == primA and lrp == "CENTER" and lx == 0 and ly == 0, "button label centered")
end

-- RoundIcon: bounded 20/28/28 defaults, circular mask anchored to icon (not parent), fallback, dim & press.
do
	local iconHost = newFrame("Button", nil, win.content)
	iconHost:SetSize(28, 28)
	local round = U.RoundIcon(iconHost, { texture = 134481, coords = { 0.08, 0.92, 0.08, 0.92 }, tint = "voice" })
	assert(round.icon:GetWidth() == 20 and round.icon:GetHeight() == 20, "default disc is 20x20")
	assert(round.ring:GetWidth() == 28 and round.ring:GetHeight() == 28, "default ring is 28x28")
	assert(round.accent:GetWidth() == 28 and round.accent:GetHeight() == 28, "default accent fits inside 28x28")
	assert(round.mask ~= nil and round.mask.allPoints == round.icon, "circular mask anchors to icon")
	assert(round.icon.masks and round.icon.masks[1] == round.mask, "mask attached to icon")
	assert(round.nativeRing == true and round.ring.atlas == "UI-HUD-Minimap-Frame-Cycle", "native ring atlas")
	round:SetHot(1)
	local vr, vg, vb = U.Color("voice")
	assert(
		round.accent.va == 0.85 and round.accent.vr == vr and round.accent.vg == vg and round.accent.vb == vb,
		"hot tint"
	)
	round:SetHot(0)
	assert(round.accent.va == 0, "cooling hides accent")
	round:SetDesaturated(true)
	assert(round.icon.desaturated == true and round.ring.desaturated == true, "dimming hits icon and ring")
	round:SetAlpha(0.4)
	assert(round.icon.a == 0.4 and round.ring.a == 0.4, "alpha hits icon and ring")
	round:ClearAllPoints()
	round:SetPoint("CENTER", iconHost, "CENTER", 0, -1)
	local _, _, _, x, y = round.ring:GetPoint()
	assert(x == 0 and y == -1, "SetPoint moves ring with icon")
	local savedTex = _G.C_Texture
	_G.C_Texture = nil
	local plain = U.RoundIcon(iconHost, { texture = 134481 })
	assert(plain.nativeRing == false and plain.ring.allPoints == iconHost, "fallback ring covers parent")
	assert(plain.mask.texture == "Interface\\CharacterFrame\\TempPortraitAlphaMask", "fallback mask texture")
	_G.C_Texture = savedTex
end

-- FitButton (width, state fonts) is covered by tests/test_fitbutton.lua.
-- ScrollList built-in selected chrome (mirrors Hoardmark test_scrolllist.lua).
do
	-- Minimal ScrollBox fakes so CreateScrollList materializes rows headlessly.
	if _G.CreateScrollBoxListLinearView == nil then
		_G.ScrollBoxConstants = { AlignNearest = 1 }
		_G.CreateScrollBoxListLinearView = function(_, _, _, _, spacing)
			local view = { extent = 28, spacing = spacing or 0 }
			function view:SetElementExtent(e)
				self.extent = e
			end
			function view:SetElementInitializer(kind, init)
				self.kind, self.initializer = kind, init
			end
			return view
		end
		_G.CreateDataProvider = function(initial)
			local dp = { items = {} }
			function dp:InsertTable(tbl)
				for _, v in ipairs(tbl or {}) do
					self.items[#self.items + 1] = v
				end
			end
			function dp:Flush()
				self.items = {}
			end
			return dp
		end
		_G.ScrollUtil = _G.ScrollUtil or {}
		_G.ScrollUtil.InitScrollBoxListWithScrollBar = function() end
	end
	local chunk = loadfile(DIR .. "/scrolllist.lua") or loadfile(DIR .. "/../scrolllist.lua")
	if chunk then
		chunk("Test", ns)
		local selList = U.CreateScrollList(win.content, {
			rowHeight = 30,
			blizzardRow = true,
			isSelected = function(item)
				return item == "S2"
			end,
			bindRow = function(row, item)
				row._bound = item
			end,
		})
		-- Fake materialization: the headless stub has no ScrollBox view driver,
		-- so drive the initializer directly for two rows.
		local view = selList.view
		selList:SetItems({ "S1", "S2" })
		-- Manually build two rows through the registered initializer.
		if view and view.initializer then
			for _, elem in ipairs(selList.elems) do
				local row = newFrame("Button", nil, selList.scrollBox)
				-- Minimal texture/frame methods needed by wireRowChrome.
				view.initializer(row, elem)
				selList["row" .. elem.index] = row
				-- RowForIndex needs FindFrame; stub it to our manual rows.
				selList.scrollBox.FindFrame = function(_, e)
					return selList["row" .. e.index]
				end
			end
			-- Re-run bind + select now that FindFrame exists.
			selList:RepaintRows()
		end
		local s1 = selList:RowForIndex(1)
		local s2 = selList:RowForIndex(2)
		if s1 and s2 then
			assert(s1.sel and s1.mark and s1.contentLeft == 10, "auto sel/mark + 10 inset")
			assert(not s1.sel:IsShown() and s2.sel:IsShown(), "isSelected picks S2")
		end
		assert(selList.focusProxy.selectable == true, "proxy carries selectable")
		-- Default built-in selection when isSelected is omitted.
		local defList = U.CreateScrollList(win.content, {
			rowHeight = 30,
			blizzardRow = true,
			bindRow = function(row, item)
				row._bound = item
			end,
		})
		defList:SetItems({ "D1", "D2" })
		if defList.view and defList.view.initializer then
			for _, elem in ipairs(defList.elems) do
				local row = newFrame("Button", nil, defList.scrollBox)
				defList.view.initializer(row, elem)
				defList["row" .. elem.index] = row
				defList.scrollBox.FindFrame = function(_, e)
					return defList["row" .. e.index]
				end
			end
		end
		defList:SelectIndex(2, true)
		local d1, d2 = defList:RowForIndex(1), defList:RowForIndex(2)
		if d1 and d2 then
			assert(
				not d1.sel:IsShown() and d2.sel:IsShown() and d2.mark:IsShown(),
				"SelectIndex lights sel/mark without isSelected"
			)
		end
	end
end

for _, k in ipairs(SAVED_KEYS) do
	_G[k] = saved[k]
end
print("widgets tests ok")
