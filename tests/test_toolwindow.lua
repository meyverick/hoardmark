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
check("Heavy Bronze dimensions are 1100x540", window:GetWidth() == 1100 and window:GetHeight() == 540)
check("minimum equals default 1100x540", tool.MIN_WIDTH == 1100 and tool.MIN_HEIGHT == 540)
check(
	"legacy_saved_size_clamps_to_1100x540: tool constants",
	tool.WIDTH == 1100 and tool.MIN_WIDTH == 1100 and tool.HEIGHT == 540 and tool.MIN_HEIGHT == 540
)
do
	local save = { w = 780, h = 520 }
	local probe = ns.UIStyle.CreateWindow("HoardmarkProbeMin", 1100, 540, "Probe", save, nil, {
		columns = true,
		leftWidth = 164,
		minWidth = 1100,
		minHeight = 540,
		rightWidth = 0,
		bareMiddle = true,
	})
	check(
		"legacy_saved_size_clamps_to_1100x540: saved 780x520 opens clamped at 1100x540",
		probe:GetWidth() == 1100 and probe:GetHeight() == 540
	)
	local legacy = ns.UIStyle.CreateWindow("HoardmarkProbeLegacy", 1100, 540, "Probe", { w = 940, h = 540 }, nil, {
		columns = true,
		leftWidth = 164,
		minWidth = 1100,
		minHeight = 540,
		rightWidth = 0,
		bareMiddle = true,
	})
	check(
		"legacy_saved_size_clamps_to_1100x540: saved 940x540 opens clamped at 1100x540",
		legacy:GetWidth() == 1100 and legacy:GetHeight() == 540
	)
end
check(
	"FlareUI Heavy Bronze shell, close, and resize present",
	window.bgArt ~= nil and window.close ~= nil and window.resize ~= nil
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
	"FlareUI Left-Nav RingIcon rail built cleanly",
	window.nav ~= nil and window.rail.create ~= nil and window.rail.standings ~= nil and window.rail.settings ~= nil
)
check("host sees five tabs", #tool.visibleTabs() == 5)
tool.open("create")
check(
	"open selects the requested tab",
	tool.active == "create" and window.pages.create:IsShown() and not window.pages.logs:IsShown()
)
tool.select("standings")
check("select switches to standings", tool.active == "standings" and window.pages.standings:IsShown())
tool.select("create")
check(
	"creation_header_names_timer: creation header names the timer",
	window.header.text == "Vote Creation - 60s roll timer"
)
tool.select("standings")
check("other headers", window.header.text == "IP Standings")

-- Typing guard: EditBox focus blocks cycling.
local box = {
	GetObjectType = function()
		return "EditBox"
	end,
}
check("typing_suspends_controller_capture: typing blocks cycling", tool.shouldCycle(box) == false)
check("no focus allows cycling", tool.shouldCycle(nil) == true and tool.shouldCycle({
	GetObjectType = function()
		return "Frame"
	end,
}) == true)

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

-- Combat dims open non-combat windows to 0.25 alpha without hiding.
tool.open("standings")
S.combat = true
S.fire("PLAYER_REGEN_DISABLED")
check(
	"combat mutes tool window to 0.25 alpha while keeping it open",
	window:IsShown() and math.abs(window:GetAlpha() - 0.25) < 0.05
)
S.combat = false
S.fire("PLAYER_REGEN_ENABLED")
check("combat end returns tool to resting alpha", window:GetAlpha() > 0.85)

-- A draw collapses the tool window.
ns.dispatch("DRAW_STARTED")
check("draw start collapses the tool", not window:IsShown())

-- Role loss cancels privileged inline confirmations and hides host panes/tabs.
tool.open("create")
ns.standingsInspector.arm({ kind = "adjust", target = "Alice-Realm", delta = 1 })
check("pending confirmation armed", ns.standingsConfirm.pending ~= nil)
ns.recoveryPrompt.show()
S.lootMethod = { 2, 1, nil }
ns.tool.onRoleChange()
check(
	"role_loss_exits_privileged_subpages: role loss closes recovery prompt, cancels pending confirm, and hides right inspector pane",
	not ns.recoveryPrompt.window:IsShown()
		and ns.standingsConfirm.pending == nil
		and tool.active == "standings"
		and ns.standingsView.page.leftPane:IsShown()
		and not ns.standingsView.page.rightPane:IsShown()
)
check("non-host sees three tabs", #tool.visibleTabs() == 3)
tool.select("create")
check("privileged tabs redirect to standings", tool.active == "standings")
S.lootMethod = { 2, 0, nil }

-- Inspector Raider Profile: full details for the selected raider, hidden while
-- inline IP confirmation is active and restored on cancel; no-data wording
-- matches the row states.
ns.profile = {
	entries = {
		["Alice-Realm"] = {
			specName = "Protection",
			secondSpec = "Fury",
			professions = { Blacksmithing = 300, Engineering = 285 },
			source = "profile",
		},
	},
}
ns.ilvl.entries["Alice-Realm"] = { cur = 64.25, max = 66.10 }
ns.standingsView.select("Alice-Realm")
do
	local insp = ns.standingsInspector
	check("inspector profile block exists", insp.profileHeader ~= nil and insp.profileSpec ~= nil)
	check(
		"inspector Raider Profile shows full spec and professions",
		insp.profileSpec.text == "Spec: Protection (Dual: Fury)"
			and insp.profileProfs.text == "Professions: Blacksmithing 300, Engineering 285"
	)
	check(
		"inspector Raider Profile shows iLvl",
		(insp.profileIlvl.text or ""):find("iLvl 64.25 / 66.10", 1, true) ~= nil
	)
	local _, hrel, _, _, hy = insp.profileHeader:GetPoint(1)
	local _, irel, _, _, iy = insp.profileIlvl:GetPoint(1)
	check(
		"inspector Raider Profile sits inside idleWrap at the designed offsets",
		hrel == insp.idleWrap and hy == -176 and irel == insp.idleWrap and iy == -242
	)
	local idleH = insp.idleWrap:GetHeight()
	check(
		"inspector Raider Profile leaves at least 72u spare in idleWrap",
		not idleH or idleH <= 258 or idleH - 258 >= 72
	)
	check(
		"inspector profile block exposes pane dot-paths",
		ns.standingsView.page.rightPane.profileSpec == insp.profileSpec
	)
	ns.standingsInspector.arm({ kind = "adjust", target = "Alice-Realm", delta = 1 })
	-- The block lives inside idleWrap, so idleWrap visibility is the toggle:
	-- children inherit it on the client.
	check(
		"inspector Raider Profile hides while inline confirmation is active",
		ns.standingsConfirm.pending ~= nil and insp.idleWrap:IsShown() == false
	)
	ns.standingsInspector.abort(true)
	check(
		"inspector Raider Profile restores on cancel",
		ns.standingsConfirm.pending == nil
			and insp.idleWrap:IsShown() == true
			and insp.profileSpec.text == "Spec: Protection (Dual: Fury)"
	)
	insp.sync({
		focused = { name = "Ghost-Realm", ip = 0, tickets = 100, ilvlState = "noaddon", outdated = false },
		host = true,
		canEdit = false,
	})
	check(
		"inspector Raider Profile no-addon wording matches the row",
		insp.profileSpec.text == "Spec: no reply yet" and insp.profileProfs.text == "Professions: no reply yet"
	)
	ns.standingsView.refresh()
end

-- Non-hosts land on standings and cannot open host modals/sub-pages.
local peer = client(false)
peer.tool.open()
check("non_host_lands_on_standings: non-host lands on standings", peer.tool.active == "standings")
check(
	"inspector confirmation refused for non-host",
	select(2, peer.standingsInspector.arm({ kind = "session" })) == "only the Master Looter can change standings"
)
check("import window refused", peer.iowindow.open("import") == false)

-- Settings tab: HUD scale, TV safe margin, attribution, and reset persist (palette retired).
local db = { settings = { palette = "night" } }
ns = client(true, db)
ns.tool.open("settings")
local sp = ns.settings.view.page
check(
	"settings tab renders scale, safe margin, reset, and attribution without palette (stale palette ignored)",
	sp.palette == nil and sp.scale ~= nil and sp.margin ~= nil and sp.resetPos ~= nil and sp.attribution ~= nil
)
ns.settings.setScale(125)
ns.settings.setSafeMargin(2)
check(
	"scale and safe margin apply",
	math.abs(ns.UIStyle.userScale - 1.25) < 1e-4 and math.abs(ns.UIStyle.safeMargin - 0.05) < 1e-4
)
ns = client(true, db)
check(
	"scale and safe margin persist",
	math.abs(ns.UIStyle.userScale - 1.25) < 1e-4 and math.abs(ns.UIStyle.safeMargin - 0.05) < 1e-4
)
-- Passive refresh in combat disables controls without spamming UIErrorsFrame.
do
	local errs = 0
	local oldErr = _G.UIErrorsFrame
	_G.UIErrorsFrame = {
		AddMessage = function()
			errs = errs + 1
		end,
	}
	S.combat = true
	ns.settings.view.refresh()
	S.combat = false
	_G.UIErrorsFrame = oldErr
	check("settings.view.refresh in combat never spams UIErrorsFrame", errs == 0)
end
-- PAD2 backs out of inline confirm and envelope sub-page before hiding HoardmarkTool.
do
	ns.tool.open("standings")
	ns.standingsInspector.arm({ kind = "adjust", target = "Alice-Realm", delta = 1 })
	check("confirm armed before PAD2", ns.standingsConfirm.pending ~= nil and ns.tool.window:IsShown())
	ns.tool.window.padNav:Press("PAD2")
	check(
		"PAD2 cancels inline confirm without hiding tool window",
		ns.standingsConfirm.pending == nil and ns.tool.window:IsShown()
	)
	ns.iowindow.open("export")
	check("envelope open before PAD2", ns.tool.active == "envelope" and ns.tool.window:IsShown())
	ns.tool.window.padNav:Press("PAD2")
	check(
		"PAD2 closes envelope sub-page back to standings without hiding tool window",
		ns.tool.active == "standings" and ns.tool.window:IsShown()
	)
	ns.tool.window.padNav:Press("PAD2")
	check("PAD2 hides tool window when no sub-page or confirm is active", not ns.tool.window:IsShown())
end
check("sounds play", ns.sound.play("coin") == true and ns.sound.play("nope") == false)
local saveTool = ns.settings.windowSave("tool")
saveTool.point, saveTool.x, saveTool.y = "CENTER", 99, 99
check("reset placements clears saved positions", ns.settings.resetPlacements() == true and saveTool.point == nil)

-- Paired-button geometry on the real surfaces.
do
	ns.tool.open("standings")
	ns.standingsInspector.arm({ kind = "adjust", target = "Alice-Realm", delta = 1 })
	local confirm = ns.standingsConfirm
	check(
		"standings-apply-cancel-geometry: paired heights match",
		confirm.apply:GetHeight() == confirm.back:GetHeight() and confirm.apply:GetHeight() >= 20
	)
	local gap
	for i = 1, confirm.back:GetNumPoints() do
		local pt, rel, _, x = confirm.back:GetPoint(i)
		if pt == "RIGHT" and rel == confirm.apply then
			gap = x
		end
	end
	check("standings-apply-cancel-geometry: Cancel sits one gap left of Apply", gap == -6)
	confirm.cancel()
	ns.iowindow.open("export")
	local apply = ns.iowindow.window.apply
	check("lone-primary-geometry: lone Import plate keeps the shared height", apply:GetHeight() == 22)
	local agap
	for i = 1, apply:GetNumPoints() do
		local pt, rel, _, x = apply:GetPoint(i)
		if pt == "RIGHT" and rel == ns.iowindow.window.close then
			agap = x
		end
	end
	check("lone-primary-geometry: Import anchors beside the close plate with one gap", agap == -6)
	ns.tool.closeSubpage(false)
end

-- padnav-reaches-all-actions (headless collect): Config search/list/Save/Forget and the
-- standings rows are in the PadNav spatial collectable set; the exhaustive Create walk and
-- Handoff walk are covered by create-padnav.toml / handoff-trade.toml in the simulator.
do
	local function collectable(obj)
		for _, o in ipairs(ns.tool.window.padNav:Controls()) do
			if o == obj then
				return true
			end
		end
		return false
	end
	ns.tool.open("config")
	local cfg, cpage = ns.configView, ns.configView.page
	ns.itemCatalog.get(19019) -- lazily decode the shipped catalog so entries exist
	cfg.refresh()
	if cpage.itemList.items[1] then
		cfg.select(cpage.itemList.items[1])
	end
	cfg.save()
	check(
		"padnav-reaches-all-actions: Config search, list row, Save and Forget are collectable",
		collectable(cpage.search)
			and collectable(cpage.itemList:RowForIndex(1))
			and collectable(cpage.save)
			and collectable(cpage.forget)
	)
	ns.tool.open("create")
	assert(ns.createView.addItem("|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"))
	check("padnav-reaches-all-actions: Create Validate & Roll is collectable", collectable(ns.createView.page.validate))
	ns.tool.open("standings")
	check(
		"padnav-reaches-all-actions: Standings list row is collectable",
		collectable(ns.standingsView.page.list:RowForIndex(1))
	)
end

-- Action pairs share one visual baseline.
do
	local UIStyle = ns.UIStyle
	local save = UIStyle.CreateButton(tool.window, "Save", 90, function() end, { primary = true })
	local forget = UIStyle.CreateButton(tool.window, "Forget", 80, function() end)
	ns.tool.alignActions(save, forget)
	local pt, rel, relPt, x, y = forget:GetPoint(1)
	check(
		"alignActions anchors the secondary left of the primary",
		pt == "RIGHT" and rel == save and relPt == "LEFT" and x == -6 and y == 0
	)
end

S.realPrint("test_toolwindow ok")
