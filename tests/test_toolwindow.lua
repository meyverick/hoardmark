-- test_toolwindow.lua -- the tool window shell: role tabs, header text, typing guard, cycling,
-- combat fold, auto-collapse, role loss, settings persistence, the modals, the minimap button
-- and the recovery prompt.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local function client(host, db)
	local ns = S.fullLoad()
	if db then
		_G.HoardmarkDB = db
	end
	S.setGroup({ "Alice" })
	S.lootMethod = host and { 2, 0, nil } or { 2, 1, nil }
	S.login()
	return ns
end

local ns = client(true)
local tool = ns.tool
local window = tool.window
check("Track B dimensions are 780x520", window:GetWidth() == 780 and window:GetHeight() == 520)
check("minimum equals default 780x520", tool.MIN_WIDTH == 780 and tool.MIN_HEIGHT == 520)
check("resize bounds report 780x520", window.resize._bounds[1] == 780 and window.resize._bounds[2] == 520)
do
	local save = { w = 640, h = 460 }
	local probe = ns.UIStyle.CreateWindow("HoardmarkProbeMin", 780, 520, "Probe", save, nil, {
		resizable = true,
		minWidth = 780,
		minHeight = 520,
	})
	check("saved 640x460 opens at 780x520", probe:GetWidth() == 780 and probe:GetHeight() == 520)
end
check(
	"Track B shell and portrait applied",
	window.track == "B"
		and window.shell.template == "PortraitFrameTemplateNoCloseButton"
		and window.shell.portraitAtlas == "bag-main"
)
check(
	"Track B inset, close, drag, and resize chrome present",
	window.insets[1].template == "InsetFrameTemplate"
		and window.close.template == "UIPanelCloseButtonNoScripts"
		and window.grip.template == "PanelDragBarTemplate"
		and window.resize.template == "PanelResizeButtonTemplate"
)
check("the window exists after login", window ~= nil and window.pages.create ~= nil and window.pages.logs ~= nil)
check(
	"all five tab pages exist",
	window.pages.create ~= nil
		and window.pages.config ~= nil
		and window.pages.standings ~= nil
		and window.pages.logs ~= nil
		and window.pages.settings ~= nil
)
check(
	"external LargeSideTabButtonTemplate rail built cleanly",
	window.rail.create.template == "LargeSideTabButtonTemplate"
		and window.rail.create.Click == nil
		and window.rail.create._fillToInterior == true
		and window.rail.standings ~= nil
		and window.rail.settings ~= nil
)
check("host sees five tabs", #tool.visibleTabs() == 5)
tool.open("create")
check(
	"active side tab checks and clears siblings",
	window.rail.create.checked == true and window.rail.standings.checked == false
)
S.sounds = {}
window.rail.settings._mouseUpHandler(window.rail.settings, "LeftButton", true)
check(
	"clicking LargeSideTabButton switches tab with sound",
	tool.active == "settings"
		and window.rail.settings.checked == true
		and S.sounds[1] == _G.SOUNDKIT.IG_CHARACTER_INFO_TAB
)
tool.open("create")
ns.UIStyle.reduceMotion = true
tool.select("standings")
tool.select("create")
ns.UIStyle.reduceMotion = false
check(
	"open selects the requested tab",
	tool.active == "create" and window.pages.create:IsShown() and not window.pages.logs:IsShown()
)
check("creation header names the timer", window.header.text == "Vote Creation - 60s roll timer")
tool.select("standings")
check("other headers", window.header.text == "IP Standings")
S.combat = true
check("Track B resize locks in combat", not window.onResizeStartCallback() and not window.onDragStartCallback())
S.combat = false

-- Typing guard and UIStyle.keyboardListeners suspend controller/cycling while a text field has focus.
local box = {
	GetObjectType = function()
		return "EditBox"
	end,
}
check("typing blocks cycling", tool.shouldCycle(box) == false)
check("no focus allows cycling", tool.shouldCycle(nil) == true and tool.shouldCycle({
	GetObjectType = function()
		return "Frame"
	end,
}) == true)
tool.open("standings")
ns.UIStyle.SetInputMode("pad")
ns.toolfocus.step()
check("pad opens controller focus", ns.toolfocus.fm.open == true and window.padEnabled == true)
for _, listener in ipairs(ns.UIStyle.keyboardListeners) do
	ns.UIStyle.keyboardTask = true
	listener(true)
end
check(
	"keyboardListeners suspend controller and cycling",
	tool.shouldCycle(nil) == false and window.padEnabled == false and window.keyboardEnabled == false
)
for _, listener in ipairs(ns.UIStyle.keyboardListeners) do
	ns.UIStyle.keyboardTask = false
	listener(false)
end
check("keyboardListeners restore controller", tool.shouldCycle(nil) == true and window.padEnabled == true)
ns.UIStyle.SetInputMode("mouse")

tool.select("create")
check(
	"cycle forward",
	tool.cycle(1) == "config"
		and tool.cycle(1) == "standings"
		and tool.cycle(1) == "logs"
		and tool.cycle(1) == "settings"
		and tool.cycle(1) == "create"
)
check("cycle back", tool.cycle(-1) == "settings")
-- Shoulder buttons step through the Create -> ... -> Settings tab rail.
local fm = ns.toolfocus.fm
tool.select("logs")
fm:Handle("PADRSHOULDER")
check("shoulder advances to settings", tool.active == "settings")
fm:Handle("PADLSHOULDER")
check("shoulder returns to logs", tool.active == "logs")
check(
	"legend names select, back, and padOnly move/tab prompts",
	(function()
		local seenSelect, seenBack, seenTab, seenMove = false, false, false, false
		for _, entry in ipairs(ns.toolfocus.legendEntries()) do
			if entry.verb == "Select" then
				seenSelect = true
			elseif entry.verb == "Back" then
				seenBack = true
			elseif entry.verb == "Next Tab" then
				seenTab = entry.padOnly == true
			elseif entry.verb == "Move Window" then
				seenMove = entry.padOnly == true
			end
		end
		return seenSelect and seenBack and seenTab and seenMove
	end)()
)

-- Back chain ends by fading out the window.
tool.select("standings")
local pushed = false
fm:PushBack(function()
	pushed = true
end)
fm:Handle("PAD2")
check("Back runs the pushed step first", pushed and window:IsShown())
ns.UIStyle.reduceMotion = true
fm:Handle("PAD2")
check("Back then dismisses the window", not window:IsShown())
ns.UIStyle.reduceMotion = false

-- Combat dims open non-combat windows to 0.25 alpha and releases controller focus without hiding.
tool.open("standings")
ns.UIStyle.SetInputMode("pad")
ns.toolfocus.step()
S.combat = true
S.fire("PLAYER_REGEN_DISABLED")
for _ = 1, 8 do
	S.advance(0.05)
end
check(
	"combat mutes tool window to 0.25 alpha while keeping it open",
	window:IsShown() and math.abs(window:GetAlpha() - 0.25) < 0.05
)
check("combat releases controller", ns.toolfocus.fm.open == false and window.padEnabled == false)
S.combat = false
S.fire("PLAYER_REGEN_ENABLED")
for _ = 1, 8 do
	S.advance(0.05)
end
check("combat end returns tool to resting presence", math.abs(window:GetAlpha() - 0.92) < 0.05)
ns.UIStyle.SetInputMode("mouse")

-- A draw collapses the tool window via UIStyle.Dismiss (immediate under reduceMotion, eased otherwise).
ns.UIStyle.reduceMotion = true
ns.dispatch("DRAW_STARTED")
check("draw start collapses the tool", not window:IsShown())
ns.UIStyle.reduceMotion = false
tool.open("standings")
ns.dispatch("DRAW_STARTED")
check("dismiss starts fade out smoothly", window.dismissing == true)
for _ = 1, 6 do
	S.advance(0.05)
end
check("fade finishes hidden", not window:IsShown())

-- Role loss cancels privileged inline confirmations and hides host tabs.
tool.open("create")
ns.standingsInspector.arm({ kind = "adjust", target = "Alice-Realm", delta = 1 })
check("pending confirmation armed", ns.standingsConfirm.pending ~= nil)
ns.recoveryPrompt.show()
S.lootMethod = { 2, 1, nil }
ns.tool.onRoleChange()
for _ = 1, 5 do
	S.advance(0.05)
end
check(
	"role loss closes recovery prompt, cancels pending confirm, and hides split panes",
	not ns.recoveryPrompt.window:IsShown()
		and ns.standingsConfirm.pending == nil
		and tool.active == "standings"
		and ns.standingsView.page.leftPane.shown == false
)
check("non-host sees three tabs", #tool.visibleTabs() == 3)
tool.select("create")
check("privileged tabs redirect to standings", tool.active == "standings")
S.lootMethod = { 2, 0, nil }

-- Non-hosts land on standings and cannot open host modals/sub-pages.
local peer = client(false)
peer.tool.open()
check("non-host lands on standings", peer.tool.active == "standings")
check(
	"inspector confirmation refused for non-host",
	select(2, peer.standingsInspector.arm({ kind = "session" })) == "only the Master Looter can change standings"
)
check("import window refused", peer.iowindow.open("import") == false)

-- Settings tab: realm palette pin, HUD scale, TV safe margin, reduce motion, mute and reset persist.
local db = {}
ns = client(true, db)
ns.tool.open("settings")
local sp = ns.settings.view.page
check(
	"settings tab renders palette, scale, safe margin and reset",
	sp.palette ~= nil
		and sp.scale ~= nil
		and sp.margin ~= nil
		and sp.resetPos ~= nil
		and sp.motion == nil
		and sp.sound == nil
)
ns.settings.setPalettePin("dusk")
ns.settings.setScale(125)
ns.settings.setSafeMargin(2)
check("palette pin applies", ns.UIStyle.pin == "dusk" and db.settings.palette == "dusk")
check(
	"scale and safe margin apply",
	math.abs(ns.UIStyle.userScale - 1.25) < 1e-4 and math.abs(ns.UIStyle.safeMargin - 0.05) < 1e-4
)
ns = client(true, db)
check("palette pin persists", ns.UIStyle.pin == "dusk")
check(
	"scale and safe margin persist",
	math.abs(ns.UIStyle.userScale - 1.25) < 1e-4 and math.abs(ns.UIStyle.safeMargin - 0.05) < 1e-4
)
check("motion and audio stay enabled", ns.UIStyle.reduceMotion == false and ns.sound.muted == false)
check("first run scale defaults to 100%", ns.UIStyle.FirstRunScale() == 1)
check("sounds play", ns.sound.play("coin") == true and ns.sound.play("nope") == false)
check("bad palette pin refused", ns.settings.setPalettePin("neon") == false)
local saveTool = ns.settings.windowSave("tool")
saveTool.point, saveTool.x, saveTool.y = "CENTER", 99, 99
check("reset placements clears saved positions", ns.settings.resetPlacements() == true and saveTool.point == nil)

-- Action pairs share one visual baseline: CreateButton seats every label on the frame
-- centre, and alignActions only positions the secondary beside the primary.
do
	local UIStyle = ns.UIStyle
	local save = UIStyle.CreateButton(tool.window, "Save", 90, function() end, { primary = true })
	local forget = UIStyle.CreateButton(tool.window, "Forget", 80, function() end)
	local function centered(btn)
		local pt, rel, relPt, x, y = btn.label:GetPoint(1)
		return pt == "CENTER" and rel == btn and relPt == "CENTER" and x == 0 and y == 0
	end
	check("CreateButton seats both action labels on the frame centre", centered(save) and centered(forget))
	ns.tool.alignActions(save, forget)
	local pt, rel, relPt, x, y = forget:GetPoint(1)
	check(
		"alignActions anchors the secondary left of the primary",
		pt == "RIGHT" and rel == save and relPt == "LEFT" and x == -6 and y == 0
	)
	check("alignActions keeps both action labels centred", centered(save) and centered(forget))
end

-- Focus survives close and reopen: keyboard keeps working with no reload and no gamepad.
-- Rebind: an earlier section reloaded the addon, so capture the current tool and window.
tool = ns.tool
window = tool.window
ns.UIStyle.SetInputMode("mouse")
tool.open("standings")
local tfm = ns.toolfocus.fm
tfm:Close()
tfm:Close()
check("fresh closed window ignores keyboard", not tfm.open and not tfm.wasOpen and window.keyboardEnabled == false)
local landing = tfm.lastFocus
check("saved landing exists before first key", landing ~= nil)
window.scripts.OnKeyDown(window, "DOWN")
check(
	"first arrow opens focus and lands on saved spot",
	tfm.open == true and tfm.keyDriven == true and tfm:Current() == landing and tfm.marker:IsShown()
)
window.scripts.OnKeyDown(window, "DOWN")
check("second arrow keeps focus open", tfm.open == true and tfm.keyDriven == true)
window:Hide()
check(
	"close records was-open and releases input",
	tfm.open == false and tfm.wasOpen == true and window.keyboardEnabled == false
)
window:Show()
check(
	"reopen restores keyboard without keys or pad",
	tfm.open == true and window.keyboardEnabled == true and tfm.wasOpen == true
)
window:Hide()
S.combat = true
window:Show()
check("reopen stays shut in combat", tfm.open == false)
window.scripts.OnKeyDown(window, "DOWN")
check("keyboard stays shut in combat", tfm.open == false)
S.combat = false
window:Hide()

S.realPrint("test_toolwindow ok")
