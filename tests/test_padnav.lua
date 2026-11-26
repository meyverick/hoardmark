-- ui-padnav-test-template.lua -- headless tests for FlareUI rows.lua and padnav.lua.
-- Run: luajit tests/test_padnav.lua (from addon folder) or luajit references/ui-padnav-test-template.lua references

local DIR = (arg and arg[1] and not arg[1]:match("%.lua$")) and arg[1] or "."
local SAVED_KEYS, saved = {}, {}
for k in
	("CreateFrame GetCursorPosition InCombatLockdown UnitAffectingCombat UIParent UISpecialFrames UIErrorsFrame GameTooltip GameTooltipStatusBar C_Sound SOUNDKIT C_Texture C_Item C_GamePad C_InputInterfaceStyle CreateColor Enum GameFontNormalSmall GetPhysicalScreenSize IsGamePadCursorControlEnabled SmartNavigation_MarkFrameIgnored GetBindingText GetTime canaccessallvalues hooksecurefunc strtrim ExecuteFrameScript CreateScrollBoxListLinearView ScrollUtil CreateDataProvider ScrollBoxConstants"):gmatch(
		"%S+"
	)
do
	SAVED_KEYS[#SAVED_KEYS + 1], saved[k] = k, _G[k]
end

local S = assert(
	loadfile(DIR .. "/tests/stub.lua")
		or loadfile(DIR .. "/../tests/stub.lua")
		or loadfile(DIR .. "/ui-stub-template.lua")
)()
S.padDevice = 1
S.padEnabled = true

local ns = {}
for _, name in ipairs({ "style", "layout", "chrome", "controls", "rows", "padnav" }) do
	local chunk = loadfile(DIR .. "/" .. name .. ".lua") or loadfile(DIR .. "/ui-" .. name .. "-template.lua")
	assert(chunk, "cannot load " .. name)
	chunk("Test", ns)
end
local U, PadNav = ns.UIStyle, ns.PadNav

-- Grouped CreateNavList: RingIcon, horizontal bronze active gradient, 3px gold left bar, dot-paths.
local win = U.CreateWindow("TestPadWin", 1020, 660, "PadTest", {}, nil, { columns = true })
local pickedNav = "about"
local nav = U.CreateNavList(win.leftBox, {
	{
		items = {
			{ key = "about", label = "About", icon = 134481 },
			{ key = "controls", label = "Controls", icon = 134481, isNew = true },
		},
	},
	{ group = "ui", label = "Components", items = {
		{ key = "lists", label = "Lists", icon = 134481 },
	} },
}, function(k)
	pickedNav = k
end)
win.nav = nav
nav:SetActive("about")
assert(
	nav.about.selected:IsShown() and nav.about.bar:IsShown() and not nav.controls.selected:IsShown(),
	"nav lights active item + gold bar"
)
nav:Step(1)
assert(pickedNav == "controls" and nav.controls.selected:IsShown(), "nav:Step steps cleanly between entries")

-- Collapsible CreateSectionBox: chevron rotates and Reset fires callback.
local resetCount = 0
local sec = U.CreateSectionBox(win.content, "Look", {
	onReset = function()
		resetCount = resetCount + 1
	end,
})
sec:SetPoint("TOPLEFT", win.content, "TOPLEFT", 10, -10)
sec:SetSize(420, 140)
sec:SetBodyHeight(84)
local expandedH = sec:GetHeight()
sec.toggleBtn:Click("LeftButton")
assert(sec.collapsed and sec:GetHeight() < expandedH, "SectionBox collapses body cleanly")
sec.toggleBtn:Click("LeftButton")
assert(not sec.collapsed, "SectionBox expands on second click")
sec.reset:Click("LeftButton")
assert(resetCount == 1, "SectionBox Reset fires callback")

-- Option row + 20px stepped slider (MinimalSliderWithSteppersTemplate) inside sec.body.
local sliderVal = 50
local row = U.CreateRow(sec.body, { label = "Scale" })
row:SetPoint("TOPLEFT", sec.body, "TOPLEFT", 0, 0)
row:SetSize(400, 36)
local sliderWrap = U.CreateSlider(row, {
	min = 10,
	max = 100,
	step = 10,
	get = function()
		return sliderVal
	end,
	set = function(v)
		sliderVal = v
	end,
})
row:AttachControl(sliderWrap)

local btnRow = U.CreateRow(sec.body, { label = "Action" })
btnRow:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 0, -4)
btnRow:SetSize(400, 36)
local clickedAction = 0
local actionBtn = U.CreateButton(btnRow, "Apply", 100, function()
	clickedAction = clickedAction + 1
end)
btnRow:AttachControl(actionBtn, -68)

-- Selectable ScrollList with FlareUI gradient selection + PadScroll.
local list = U.CreateScrollList(win.content, {
	rowHeight = 28,
	bindRow = function(r, item)
		r.text = item
	end,
})
list:SetPoint("TOPLEFT", sec, "BOTTOMLEFT", 0, -8)
list:SetSize(300, 120)
list:SetItems({ "Alpha", "Beta", "Gamma" })
list:SelectIndex(2, false)
assert(
	list.row1.sel and not list.row1.sel:IsShown() and list.row2.sel:IsShown() and list.row2.mark:IsShown(),
	"ScrollList lights selected horizontal gradient and 3px left bar"
)
assert(list.row1.contentLeft == 10, "ScrollList exposes >= 10u leading inset")
assert(list:PadScroll(1) and list.cursorIndex == 3 and not list:PadScroll(1), "PadScroll steps rows and stops at end")

-- GuardDropdown in Gamepad UI builds plain dark list popup without Blizzard Menu taint.
local ddPicked = "x"
local dd = U.CreateDropdown(sec.body, 160, {
	choices = { { key = "x", label = "Choice X" }, { key = "y", label = "Choice Y" } },
	getSelected = function()
		return ddPicked
	end,
	onSelect = function(k)
		ddPicked = k
	end,
})
dd:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 0, -8)
assert(dd.padCatcher ~= nil, "GuardDropdown installs catcher in Gamepad UI")
dd.padCatcher:Click("LeftButton")
assert(PadNav.list and PadNav.list:IsShown(), "GuardDropdown opens plain dark list popup")
PadNav.list.rows[2]:Click("LeftButton")
assert(ddPicked == "y" and not PadNav.list:IsShown(), "plain list picks choice and closes")

-- Spatial PadNav: attaches cleanly, moves focus by geometry, grabs slider with PAD1 -> RIGHT increments -> PAD1 releases -> B closes.
local tabs = 0
local padNav = PadNav.Attach(win, {
	close = function()
		win:Hide()
	end,
	tab = function(d)
		tabs = tabs + d
	end,
	page = function(d)
		nav:Step(d)
	end,
	start = function()
		return win.content
	end,
})
win:Show()
assert(win.padNav == padNav and S.ignoredPadNav[win] == true, "Attach marks IgnorePadNav and stores window.padNav")
padNav:Focus(actionBtn)
assert(padNav:Current() == actionBtn and padNav.ring:IsShown(), "Focus lights gold ring")
assert(padNav:Press("PADDUP"), "PADDUP moves spatially upward to slider")
assert(padNav:Current() == sliderWrap.holder, "spatial navigation targets slider holder above")
assert(padNav:Press("PAD1") and padNav:IsGrabbed(), "PAD1 grabs MinimalSliderWithSteppersTemplate holder")
assert(padNav:HintsText():find("Done", 1, true), "hints update to Done while grabbing")
assert(padNav:Press("PADDRIGHT") and sliderVal == 60, "PADDRIGHT increments grabbed slider")
assert(padNav:Press("PAD1") and not padNav:IsGrabbed(), "second PAD1 releases grab")
assert(padNav:Press("PADLSHOULDER") and tabs == -1, "LB cycles sub-tabs")
assert(padNav:Press("PADRTRIGGER") and pickedNav == "lists", "RT cycles nav pages")

-- Combat pauses PadNav cleanly and closes ring.
S.combat = true
S.fire("PLAYER_REGEN_DISABLED")
assert(not padNav.ring:IsShown() and not padNav:Press("PAD1"), "combat pauses PadNav input and hides ring")
S.combat = false
S.fire("PLAYER_REGEN_ENABLED")

-- PAD2 closes window out of combat.
padNav:Focus(actionBtn)
assert(padNav:Press("PAD2") and not win:IsShown(), "PAD2 closes window")

-- Nav visibility relayout hides empty group headings and Step skips hidden items.
nav:SetItemVisible("lists", false)
assert(not nav.lists:IsShown() and not nav.groups[2].heading:IsShown(), "hiding sole group item hides heading")
nav:SetActive("about")
nav:Step(1)
assert(pickedNav == "controls", "Step advances across visible items")
nav:Step(1)
assert(pickedNav == "about", "Step wraps past hidden items")
nav:SetItemVisible("lists", true)
assert(nav.lists:IsShown() and nav.groups[2].heading:IsShown(), "showing item restores group heading")

-- ScrollList forwards row.onHot and PadNav supports padFocusDisabled + options.padX + options.hints.
local hotState = nil
list.row1.onHot = function(_, hot)
	hotState = hot
end
list.row1:GetScript("OnEnter")(list.row1)
assert(hotState == true, "ScrollList forwards row.onHot on enter")
list.row1:GetScript("OnLeave")(list.row1)
assert(hotState == false, "ScrollList forwards row.onHot on leave")

local optWin = CreateFrame("Frame", "TestOptPadWin", UIParent)
optWin:SetSize(200, 100)
local disBtn = U.CreateButton(optWin, "Disabled", 80, function() end)
disBtn:SetPoint("TOPLEFT", optWin, "TOPLEFT", 10, -10)
disBtn:SetEnabled(false)
disBtn.padFocusDisabled = true
local disAct = 0
disBtn.padActivate = function()
	disAct = disAct + 1
end
local winPadX = 0
local optNav = PadNav.Attach(optWin, {
	noAutoFocus = true,
	padX = function()
		winPadX = winPadX + 1
	end,
	hints = function()
		return { "X Filter" }
	end,
})
optWin:Show()
assert(optNav:Current() == nil and not optNav:IsListening(), "noAutoFocus leaves initial focus empty and listener idle")
optNav:SetListening(true)
assert(optNav:IsListening(), "SetListening(true) activates listening")
assert(optNav:Press("PADDRIGHT") and optNav:Current() == disBtn, "padFocusDisabled button is focusable")
assert(optNav:HintsText():find("X Filter", 1, true), "options.hints appends custom hint")
assert(optNav:Press("PAD1") and disAct == 1, "PAD1 calls padActivate on disabled opt-in button")
assert(optNav:Press("PAD3") and winPadX == 1, "PAD3 calls window options.padX")

-- PAD2 closes an open PadNav plain dropdown list without closing the parent window.
win:Show()
dd.padCatcher:Click("LeftButton")
assert(PadNav.list and PadNav.list:IsShown(), "dropdown list opens on catcher click")
assert(
	padNav:Press("PAD2") and not PadNav.list:IsShown() and win:IsShown(),
	"PAD2 closes open list without hiding window"
)

-- Single-choice dropdown PAD1 grabs and steps via padCycle; multi-check dropdown PAD1 opens plain list with immediate ring.
local beforeDd = ddPicked
padNav:Focus(dd)
assert(
	padNav:Press("PAD1") and padNav:IsGrabbed() and not PadNav.list:IsShown(),
	"PAD1 grabs single-choice dropdown without opening list"
)
assert(padNav:Press("PADDRIGHT") and ddPicked ~= beforeDd, "PADDRIGHT steps grabbed single-choice dropdown")
assert(padNav:Press("PAD2") and not padNav:IsGrabbed(), "PAD2 releases grabbed single-choice dropdown")

local multiMap = { a = true, b = false }
local cdd = U.CreateCheckDropdown(sec.body, 160, {
	defaultText = function()
		return "Flags"
	end,
	groups = function()
		return {
			{
				title = "Flags",
				items = {
					{ key = "a", label = "Alpha" },
					{ key = "b", label = "Beta" },
				},
			},
		}
	end,
	isChecked = function(k)
		return multiMap[k] == true
	end,
	onToggle = function(k)
		multiMap[k] = not multiMap[k]
	end,
})
cdd:SetPoint("TOPLEFT", dd, "BOTTOMLEFT", 0, -8)
padNav:Focus(cdd)
assert(
	padNav:Press("PAD1") and PadNav.list and PadNav.list:IsShown() and not padNav:IsGrabbed(),
	"PAD1 opens PadNav plain list on multi-check dropdown"
)
assert(
	padNav.ring:IsShown() and select(2, padNav.ring:GetPoint(1)) == PadNav.list.rows[1],
	"OpenList places 2px gold ring immediately onto initial row"
)
assert(
	padNav:Press("PADDDOWN") and select(2, padNav.ring:GetPoint(1)) == PadNav.list.rows[2],
	"PADDDOWN moves ring onto second list row"
)
assert(
	padNav:Press("PAD1") and multiMap.b == true and PadNav.list:IsShown(),
	"PAD1 toggles multi-check item and keeps list open"
)
assert(
	padNav:Press("PAD2") and not PadNav.list:IsShown() and select(2, padNav.ring:GetPoint(1)) == cdd,
	"PAD2 closes multi-check list and restores ring onto dropdown"
)

-- CreatePageHeader, CreateHalfRowPair, and CreateRow row-click switch toggling + tooltip.
local hdrToggleVal, hdrActionCount = false, 0
local hdr = U.CreatePageHeader(win.content, {
	title = "Controls",
	subtitle = "Compact FlareUI controls",
	icon = 134481,
	checked = false,
	onToggle = function(on)
		hdrToggleVal = on
	end,
	actionLabel = "Reset",
	onAction = function()
		hdrActionCount = hdrActionCount + 1
	end,
})
assert(
	hdr.icon
		and hdr.icon.ftRing
		and hdr.title:GetText() == "Controls"
		and hdr.subtitle:GetText() == "Compact FlareUI controls",
	"CreatePageHeader builds icon, title, and subtitle"
)
hdr.toggle:Click("LeftButton")
assert(hdrToggleVal == true, "CreatePageHeader toggle invokes onToggle")
hdr.action:Click("LeftButton")
assert(hdrActionCount == 1, "CreatePageHeader action button invokes onAction")

local pair = U.CreateHalfRowPair(sec.body, { label = "Left" }, { label = "Right" }, { gap = 8, width = 408 })
assert(pair.left:GetWidth() == 200, "CreateHalfRowPair divides initial width evenly")
pair:SetWidth(508)
assert(pair.left:GetWidth() == 250, "CreateHalfRowPair reflows left half width on resize")

local tipShown, tipLine = false, nil
_G.GameTooltipStatusBar = CreateFrame("StatusBar", nil, UIParent)
_G.GameTooltip = {
	owner = nil,
	IsOwned = function(s, o)
		return s.owner == o
	end,
	GetOwner = function(s)
		return s.owner
	end,
	SetOwner = function(s, o)
		s.owner = o
	end,
	AddLine = function(_, text)
		tipLine = text
	end,
	Show = function()
		tipShown = true
	end,
	Hide = function()
		tipShown = false
	end,
}
local swRowState = false
local swRow = U.CreateRow(sec.body, {
	label = "Row Click Toggle",
	tooltip = function(tip)
		tip:AddLine("Row Tooltip")
	end,
})
local swCtrl = U.CreateSwitch(swRow, {
	checked = false,
	onChange = function(on)
		swRowState = on
	end,
})
swRow:AttachControl(swCtrl)
S.fireWidget(swRow, "OnMouseUp", "LeftButton")
assert(swRowState == true and swCtrl:GetChecked(), "left-clicking switch row toggles attached switch")
S.fireWidget(swRow, "OnMouseUp", "RightButton")
assert(swRowState == true, "right-clicking switch row does not toggle switch")
S.combat = true
S.fireWidget(swRow, "OnMouseUp", "LeftButton")
assert(swRowState == true, "combat blocks row-click switch toggle")
S.combat = false
S.fireWidget(swRow, "OnEnter")
assert(tipShown and tipLine == "Row Tooltip", "CreateRow opts.tooltip binds hover tooltip")
S.fireWidget(swRow, "OnLeave")
assert(not tipShown, "CreateRow tooltip hides on leave")

-- Page switch revalidate() lands focus inside opts.start() rather than header mode plates.
local swWin = CreateFrame("Frame", "TestRevalidateWin", UIParent)
swWin:SetSize(400, 300)
swWin:SetPoint("CENTER")
local hdrPlate = U.CreatePlate(swWin, "HeaderMode", { width = 90, height = 24 })
hdrPlate:SetPoint("TOPLEFT", swWin, "TOPLEFT", 10, -10)
local bodyHost = CreateFrame("Frame", nil, swWin)
bodyHost:SetPoint("TOPLEFT", swWin, "TOPLEFT", 10, -50)
bodyHost:SetSize(380, 240)
local pageA = CreateFrame("Frame", nil, bodyHost)
pageA:SetAllPoints(bodyHost)
local btnA = U.CreateButton(pageA, "Alpha", 90, function() end)
btnA:SetPoint("TOPLEFT", pageA, "TOPLEFT", 8, -8)
local pageB = CreateFrame("Frame", nil, bodyHost)
pageB:SetAllPoints(bodyHost)
local btnB = U.CreateButton(pageB, "Beta", 90, function() end)
btnB:SetPoint("TOPLEFT", pageB, "TOPLEFT", 8, -8)
pageB:Hide()
local swNav = PadNav.Attach(swWin, {
	start = function()
		return bodyHost
	end,
})
swWin:Show()
swNav:Focus(btnA)
assert(swNav:Current() == btnA, "initial focus on pageA button")
pageA:Hide()
pageB:Show()
swNav:Revalidate()
assert(
	swNav:Current() == btnB,
	"revalidate prefers top-left control inside opts.start() over header plate on page switch"
)

-- MKB dormancy: even when C_GamePad is enabled + connected, InputDeviceInterfaceType.Mkb keeps PadNav off.
do
	swWin:Hide()
	S.inputStyle = 0
	S.padDevice = 1
	S.padEnabled = true
	local mkbWin = CreateFrame("Frame", "TestMkbWin", UIParent)
	mkbWin:SetSize(400, 300)
	mkbWin:SetPoint("CENTER")
	local mkbBtn = U.CreateButton(mkbWin, "HoverOnly", 100, function() end)
	mkbBtn:SetPoint("TOPLEFT", mkbWin, "TOPLEFT", 12, -12)
	local mkbNav = PadNav.Attach(mkbWin, {
		start = function()
			return mkbWin
		end,
	})
	mkbWin:Show()
	assert(not U.IsGamepadUI(), "MKB inputStyle=0 keeps IsGamepadUI false while padEnabled=true")
	assert(mkbNav:Current() == nil and not mkbNav:IsListening(), "PadNav stays dormant in MKB mode")
	mkbNav:Revalidate()
	mkbNav:Focus(mkbBtn)
	assert(
		mkbNav:Current() == nil and not mkbNav.ring:IsShown() and not mkbNav.hints:IsShown(),
		"Revalidate/Focus stay dormant and keep ring/hints hidden in MKB mode"
	)
	S.inputStyle = nil
end

for _, k in ipairs(SAVED_KEYS) do
	_G[k] = saved[k]
end
print("padnav tests ok")
