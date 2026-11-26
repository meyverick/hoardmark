-- test_dialogs.lua -- Reason sub-page, Import/Export sub-page, Minimap beacon, Recovery prompt, and controller scroll regressions.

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

-- Inline Standings inspector confirmation: reason gates Apply; presets fill it; confirms inline.
local ns = client(true)
ns.tool.open("standings")
ns.standingsInspector.arm({ kind = "adjust", target = "Alice-Realm", delta = 1 })
local insp, sc = ns.standingsInspector, ns.standingsConfirm
check(
	"confirm disabled while empty",
	ns.tool.active == "standings" and sc.wrap:IsShown() and insp.confirm.enabled == false
)
check("amount seeded from Step", sc.amountValue == 100 and insp.amount.valueText:GetText() == "100")
insp.preset1:Click()
check("preset fills the reason", insp.reason:GetText() == "Correction" and insp.confirm.enabled == true)
insp.amount.inc:Click()
check("steppers change the amount", sc.amountValue == 110)
insp.confirm:Click()
check(
	"confirm applies inline without leaving standings",
	ns.tool.active == "standings" and not sc.wrap:IsShown() and ns.session.row("Alice-Realm").ip == 110
)
ns.standingsInspector.arm({ kind = "session" })
check("new session hides the amount", insp.amount.shown == false)
insp.reason:SetText(string.rep("x", 81))
insp.reason.scripts.OnTextChanged(insp.reason, true)
check("over-long reason keeps confirm off", insp.confirm.enabled == false)
insp.reason:SetText("Correction")
insp.reason.scripts.OnTextChanged(insp.reason, true)
insp.confirm:Click()
check("new session applied", ns.session.row("Alice-Realm").ip == 0)
ns.draw.open({ id = "1:1", epoch = 1, link = "x", filter = ns.filter.empty(), host = true })
check("open draw refuses arming confirmation", ns.standingsInspector.arm({ kind = "session" }) == false)
ns.draw.clear()

-- Import/export window: export, copy, select all, import round trip.
ns.session.row("Alice-Realm", true).ip = 777
local io_ = ns.iowindow
io_.open("export")
local exported = io_.fieldText()
check(
	"export fills the field",
	exported:sub(1, 5) == "LVR1:" and io_.window.count.text:find("characters", 1, true) ~= nil
)
io_.window.archive:Click()
check("archive choice", io_.kind == "A" and io_.window.archive.enabled == false)
io_.copy()
check(
	"copy reports",
	io_.window.feedback.text == "Selected. Press Ctrl+C to copy."
		or io_.window.feedback.text == "Copied to the clipboard."
)
_G.CopyToClipboard = function() end
io_.copy()
check("copy uses the clipboard when available", io_.window.feedback.text == "Copied to the clipboard.")
_G.CopyToClipboard = function()
	error("ADDON_ACTION_FORBIDDEN")
end
local ok = pcall(io_.copy)
check(
	"forbidden clipboard falls back without throwing",
	ok and io_.window.feedback.text == "Selected. Press Ctrl+C to copy."
)
_G.CopyToClipboard = nil
io_.copy()
check("missing clipboard falls back to select-all", io_.window.feedback.text == "Selected. Press Ctrl+C to copy.")
io_.selectAll()
io_.open("import")
io_.setFieldText("junk")
io_.onPaste()
check(
	"bad paste reports and keeps import off",
	io_.window.feedback.text:find("Cannot import", 1, true) and io_.window.apply.enabled == false
)
io_.setFieldText(exported)
io_.onPaste()
check("good paste enables import", io_.window.apply.enabled == true)
check(
	"import applies and offers an export",
	io_.apply() == true and io_.mode == "export" and io_.window.feedback.text:find("Imported", 1, true) ~= nil
)
check(
	"failed import names the cause",
	(function()
		io_.open("import")
		io_.setFieldText("LVR1:zz")
		return io_.apply() == false and io_.window.feedback.text:find("Cannot import", 1, true) ~= nil
	end)()
)
ns.tool.window:Hide()

-- Beacon: glow swell, click opens tool, hover tooltip, leave hides tooltip.
local map = ns.minimapButton
map.init()
check(
	"beacon starts at top-right default placement with no veil disc",
	map.frame:GetPoint() == "TOPRIGHT" and map.frame.ring ~= nil and map.frame.veil == nil
)
check("tooltip lines name the next press", map.tooltipLines()[1]:find("Open", 1, true) ~= nil)
check(
	"collapsed glow swells without BOUNCE",
	(function()
		ns.dispatch("DRAW_STARTED")
		local lit = map.collapsed == true and map.frame.glow:IsShown()
		S.advance(0.15)
		local swelled = map.frame.glow:GetAlpha() > 0.2
		ns.dispatch("DRAW_FINISHED")
		S.advance(0.2)
		return lit and swelled and map.collapsed == false
	end)()
)
check(
	"beacon uses distinct FlareUI RingIcon ftRing and glow atlas",
	map.frame.ring ~= nil
		and map.frame.ring ~= map.frame.icon
		and map.frame.ring == map.frame.icon.ftRing
		and map.frame.glow ~= nil
		and map.frame.glow.atlas == "UI-HUD-Minimap-Frame-Cycle"
)
map.frame.scripts.OnClick()
check("click opens the tool", ns.tool.window:IsShown())
S.cursorX, S.cursorY = (S.cursorX or 0) + 10, (S.cursorY or 0) + 10
map.frame.scripts.OnEnter(map.frame)
check(
	"hover shows beacon tooltip and highlights ftRing gold (not white fallback)",
	map.frame.isHot == true
		and GameTooltip.visible == true
		and map.frame.ring.vr == ns.UIStyle.T.goldHighlight[1]
		and map.frame.ring.vb == ns.UIStyle.T.goldHighlight[3]
)
check("open beacon tooltip shows Hide", GameTooltip.lines[2] and GameTooltip.lines[2]:find("Hide", 1, true) ~= nil)
map.frame.scripts.OnClick()
check(
	"toggling tool refreshes live beacon tooltip",
	not ns.tool.window:IsShown() and GameTooltip.lines[2] and GameTooltip.lines[2]:find("Open", 1, true) ~= nil
)
map.frame.scripts.OnLeave(map.frame)
check(
	"leave hides tooltip and restores bronze4 ring without tinting icon",
	map.frame.isHot == false
		and GameTooltip.visible == false
		and map.frame.ring.vr == ns.UIStyle.T.bronze4[1]
		and map.frame.icon.vr == nil
)

-- Recovery prompt overlay.
local prompt = ns.recoveryPrompt
ns.recovery.state = "needed"
check("needed prompt", prompt.message():find("Master Looter", 1, true) ~= nil)
ns.recovery.state = "waiting"
check("waiting prompt", prompt.message():find("Asking", 1, true) ~= nil)
ns.recovery.state = "ready"
ns.session.state.partial = true
check("partial warning", prompt.message():find("partial", 1, true) ~= nil)
S.trial = true
check("trial degrade message", prompt.message():find("Trial", 1, true) ~= nil)
S.trial = false
ns.recovery.state = "needed"
prompt.show()
for _ = 1, 5 do
	S.advance(0.05)
end
local laterPt, laterRel, laterRelPt = prompt.window.later:GetPoint(1)
check(
	"recovery prompt uses compact 380x196 dark bronze overlay (never nested Heavy Bronze) with ActionRow + PadNav",
	prompt.window:IsShown()
		and prompt.window:GetFrameStrata() == "DIALOG"
		and prompt.window:GetWidth() == 380
		and prompt.window:GetHeight() == 196
		and prompt.window.isOverlay == true
		and prompt.window.bgArt == nil
		and prompt.window.close ~= nil
		and prompt.window.pad ~= nil
		and laterPt == "RIGHT"
		and laterRel == prompt.window.recover
		and laterRelPt == "LEFT"
)
prompt.window.recover:Click()
check("the button starts recovery", ns.recovery.state == "waiting")

-- Regression checks: DEFAULT_POS, ResetPlacement, controller standings/queue scroll, legend dedup.
check(
	"tool DEFAULT_POS uses keyed placement",
	ns.tool.DEFAULT_POS.point == "LEFT" and ns.tool.DEFAULT_POS.x == 32 and ns.tool.DEFAULT_POS.y == 0
)
ns = client(true, {})
local cardPos = ns.settings.windowSave("card")
cardPos.point, cardPos.x, cardPos.y = "CENTER", 111, 222
ns.cardView.build()
ns.cardView.frame:ClearAllPoints()
ns.cardView.frame:SetPoint(cardPos.point, UIParent, cardPos.point, cardPos.x, cardPos.y)
ns.settings.resetPlacements()
check("resetPlacements clears Vote Card saved position", cardPos.point == nil)

S.members = { player = "Me", raid1 = "Me" }
for i = 1, 10 do
	S.members["raid" .. (i + 1)] = "Raider" .. string.format("%02d", i)
end
S.fire("GROUP_ROSTER_UPDATE")
ns.tool.open("standings")
ns.standingsView.refresh()
local sl = ns.standingsView.page.list
check("standings ScrollList populates rows", #sl.items >= 10 and sl:RowForIndex(1) ~= nil)

for _ = 1, 5 do
	ns.queue.add(
		assert(
			ns.lootintake.stage(
				"|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r",
				{ specs = {}, professions = {} },
				""
			)
		)
	)
end
ns.tool.select("create")
local ql = ns.createView.page.queueList
check("create queue ScrollList populates 5 rows", #ql.items == 5 and ql:RowForIndex(1) ~= nil)

S.realPrint("test_dialogs ok")
