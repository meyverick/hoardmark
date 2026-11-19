-- test_backups.lua -- pre-mutation backups on import and new session, 3-entry cap, reload
-- survival, round-trip restore, Envelope Last backup button, disabled tooltip, controller focus.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local serverTime = 1700001200
GetServerTime = function()
	return serverTime
end

local function host(db)
	local ns = S.fullLoad()
	if db then
		_G.HoardmarkDB = db
	end
	S.setGroup({ "Alice", "Bob" })
	S.lootMethod = { 2, 0, nil }
	S.login()
	return ns
end

-- 1. No backup disables the control and its tooltip names the reason; controller zone & legend reach it.
do
	local ns = host({})
	local io_ = ns.iowindow
	io_.open("export")
	local page = io_.window
	check("no backup disables Last backup control", page.backup:IsEnabled() == false)
	GameTooltip.visible = false
	GameTooltip.lines = {}
	page.backup:SetHot(true)
	check(
		"disabled Last backup tooltip names the reason via onHot",
		GameTooltip.visible == true
			and GameTooltip.lines[2]
			and GameTooltip.lines[2]:find("No backup yet", 1, true) ~= nil
	)
	page.backup:SetHot(false)

	-- Controller focus walk reaches Last backup in export and import actions zones, and legend names it.
	local function zoneHasBackup(zones)
		for _, z in ipairs(zones) do
			if z.name == "actions" then
				for _, c in ipairs(z.controls) do
					if c == page.backup then
						return true
					end
				end
			end
		end
		return false
	end
	check("export actions zone contains Last backup", zoneHasBackup(io_.zones()))
	io_.open("import")
	check("import actions zone contains Last backup", zoneHasBackup(io_.zones()))
	local legendHasBackup = false
	for _, entry in ipairs(ns.toolfocus.legendEntries()) do
		if entry.button == "PAD1" and entry.verb:find("Last backup", 1, true) then
			legendHasBackup = true
		end
	end
	check("live legend lists Last backup on PAD1", legendHasBackup)
end

-- 2. Import keeps a backup of standings, templates and live logs from just before the swap.
do
	local ns = host({})
	ns.session.row("Alice-Realm", true).ip = 120
	ns.session.row("Bob-Realm", true).ip = 45
	ns.templates.save(19019, { specs = { "Warrior:All" }, professions = {}, note = "Tank prio" })
	assert(ns.mut.adjust("Alice-Realm", 10, "Correction")) -- Alice now 130, 1 log entry
	local incoming = assert(ns.importexport.encode({
		v = ns.importexport.VERSION,
		k = "S",
		epoch = 2,
		partial = false,
		sessionStart = 1700001000,
		standings = { { n = "New-Realm", i = 5 } },
	}))
	assert(ns.importexport.import(incoming))
	check("import kept one backup", ns.backups.count() == 1)
	local head = ns.backups.newest()
	check(
		"import backup holds prior standings, templates and live logs",
		head.kind == "import"
			and #head.envelope.standings == 2
			and head.envelope.templates[19019] ~= nil
			and #head.envelope.logs == 1
	)
	-- Backups are never part of session.snapshot.
	check("backups excluded from session.snapshot", ns.session.snapshot().backups == nil)
end

-- 3. New session keeps a backup of balances from just before the reset; restoring returns standings & templates.
do
	local db = {}
	local ns = host(db)
	ns.session.row("Alice-Realm", true).ip = 240
	ns.session.row("Absent-Realm", true).ip = 80
	ns.templates.save(19019, { specs = { "Mage:All" }, professions = {}, note = "Caster" })
	serverTime = 1700002400
	assert(ns.mut.newSession("Raid night"))
	check(
		"new session zeroes live balances and saves a backup",
		ns.session.row("Alice-Realm").ip == 0
			and ns.session.row("Absent-Realm").ip == 0
			and ns.backups.count() == 1
			and ns.backups.newest().kind == "session"
			and ns.backups.newest().reason == "Raid night"
	)

	-- 4. Backup survives a reload (rebuild state through session.loadSaved on the saved table).
	local reloaded = host(db)
	check("backup survives reload", reloaded.backups.count() == 1 and reloaded.backups.newest().reason == "Raid night")
	local io_ = reloaded.iowindow
	io_.open("import")
	local page = io_.window
	check("Last backup control enabled after reload", page.backup:IsEnabled() == true)

	-- Combat lock keeps the control inert.
	S.combat = true
	page.backup:Click()
	check("Last backup inert in combat", io_.fieldText() == "")
	S.combat = false

	-- Activate via controller PAD1 on focused backup button.
	local fm = reloaded.toolfocus.fm
	fm:Open()
	fm:Focus(page.backup)
	fm:Handle("PAD1")
	check(
		"PAD1 loads newest backup string and shows metadata in feedback",
		io_.fieldText():sub(1, 5) == "LVR1:"
			and page.feedback.text:find("Raid night", 1, true) ~= nil
			and page.apply:IsEnabled() == true
	)

	-- 5. Restoring through ie.import(backups.string()) returns prior standings and templates.
	reloaded.templates.forget(19019)
	check("template cleared before restore", reloaded.templates.get(19019) == nil)
	local str = assert(reloaded.backups.string())
	assert(reloaded.importexport.import(str))
	check(
		"restore through import recovers prior standings and templates",
		reloaded.session.row("Alice-Realm").ip == 240
			and reloaded.session.row("Absent-Realm").ip == 80
			and reloaded.templates.get(19019) ~= nil
			and reloaded.templates.get(19019).note == "Caster"
	)
	-- The restore is itself an import: the state it replaced becomes the newest backup (an undo).
	check(
		"restore keeps a backup of the state it replaced",
		reloaded.backups.count() == 2
			and reloaded.backups.newest().kind == "import"
			and #reloaded.backups.newest().envelope.standings == 2
	)
end

-- 6. Only the newest three backups remain when a fourth is saved.
do
	local ns = host({})
	for i = 1, 4 do
		serverTime = 1700003000 + i * 60
		assert(ns.mut.newSession("Session " .. i))
	end
	check("backup ring capped at 3", ns.backups.count() == 3)
	check(
		"oldest backup evicted, newest three retained in order",
		ns.session.state.backups[1].reason == "Session 4"
			and ns.session.state.backups[2].reason == "Session 3"
			and ns.session.state.backups[3].reason == "Session 2"
	)
end

S.realPrint("test_backups ok")
