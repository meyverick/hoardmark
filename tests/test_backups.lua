-- test_backups.lua -- native pre-mutation backups: new session snapshots standings, templates
-- and live logs into the ring, 3-entry cap, reload survival, detached copies, direct restore.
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

-- 1. A new session keeps a native snapshot of the standings, templates and logs from just before it.
do
	local ns = host({})
	ns.session.row("Alice-Realm", true).need = 120
	ns.session.row("Bob-Realm", true).need = 45
	ns.templates.save(19019, { specs = { "Warrior:All" }, professions = {}, note = "Tank prio" })
	assert(ns.mut.adjust("Alice-Realm", 10, "Correction")) -- Alice now 130, 1 log entry
	assert(ns.history.storeRecord({
		rollSeq = 1,
		gen = 1,
		time = serverTime,
		drawId = "d1",
		link = "[Sword]",
		itemId = 19019,
		winner = "Alice-Realm",
		tier = "N",
		u = 1,
		tiedN = 1,
		counterBefore = 120,
		voters = {},
	}))
	assert(ns.mut.newSession("Raid night"))
	check("new session zeroes live balances and saves a backup", ns.backups.count() == 1)
	local head = ns.backups.newest()
	-- check: reset_keeps_native_backup
	check(
		"reset_keeps_native_backup: backup holds prior standings, templates, live logs and history",
		head.kind == "session"
			and head.reason == "Raid night"
			and #head.snapshot.standings == 2
			and head.snapshot.standings[1].name == "Alice-Realm"
			and head.snapshot.standings[1].need == 130
			and head.snapshot.templates[19019] ~= nil
			and head.snapshot.templates[19019].note == "Tank prio"
			and #head.snapshot.logs == 1
			and head.snapshot.history ~= nil
			and head.snapshot.history.gen == 1
			and #head.snapshot.history.records == 1
			and head.snapshot.history.records[1].rollSeq == 1
			and head.snapshot.history.records[1].winner == "Alice-Realm"
	)
	check("reset clears live history into a new generation", ns.history.count() == 0 and ns.history.gen() == 2)
	-- Backups are never part of session.snapshot.
	check("backups excluded from session.snapshot", ns.session.snapshot().backups == nil)
	-- The snapshot is detached: later edits never reach back into it.
	ns.session.row("Alice-Realm", true).need = 999
	ns.templates.save(19019, { specs = { "Mage:All" }, professions = {}, note = "Changed" })
	check(
		"snapshot is detached from later edits",
		head.snapshot.standings[1].need == 130 and head.snapshot.templates[19019].note == "Tank prio"
	)
end

-- 2. The backup survives a reload, and restoring it returns standings and templates.
do
	local db = {}
	local ns = host(db)
	ns.session.row("Alice-Realm", true).need = 240
	ns.session.row("Absent-Realm", true).need = 80
	ns.templates.save(19019, { specs = { "Mage:All" }, professions = {}, note = "Caster" })
	assert(ns.history.storeRecord({
		rollSeq = 1,
		gen = 1,
		time = 1700002000,
		drawId = "d7",
		link = "[Ring]",
		itemId = 19020,
		winner = "Alice-Realm",
		tier = "N",
		u = 1,
		tiedN = 1,
		counterBefore = 240,
		voters = {},
	}))
	serverTime = 1700002400
	assert(ns.mut.newSession("Raid night"))
	local reloaded = host(db)
	-- check: backups_survive_reload
	check(
		"backups_survive_reload: backup survives reload",
		reloaded.backups.count() == 1 and reloaded.backups.newest().reason == "Raid night"
	)

	reloaded.templates.forget(19019)
	check("template cleared before restore", reloaded.templates.get(19019) == nil)
	-- A player first tracked after the backup was taken must not survive the
	-- restore: counters are replaced by the snapshot, never merged into them.
	reloaded.session.row("Late-Realm", true).need = 9
	check("restore applies the newest snapshot", reloaded.backups.restoreNewest() == true)
	check(
		"restore recovers prior standings and templates, post-backup player gone",
		reloaded.session.row("Alice-Realm").need == 240
			and reloaded.session.row("Absent-Realm").need == 80
			and reloaded.session.row("Late-Realm") == nil
			and reloaded.templates.get(19019) ~= nil
			and reloaded.templates.get(19019).note == "Caster"
	)
	-- check: restore_last_backup_directly
	local restoredRecord = reloaded.history.records()[1]
	check(
		"restore_last_backup_directly: counters, templates, logs and history return, history in a new generation",
		reloaded.history.count() == 1
			and restoredRecord ~= nil
			and restoredRecord.rollSeq == 1
			and restoredRecord.gen == reloaded.history.gen()
			and restoredRecord.gen > 2
			and restoredRecord.winner == "Alice-Realm"
			and restoredRecord.counterBefore == 240
			and reloaded.logs.count() >= 1
	)
	-- The restore is itself backed up first: the state it replaced becomes the newest backup (an undo).
	-- check: restore_backups_current_first
	check(
		"restore_backups_current_first: restore keeps a backup of the state it replaced",
		reloaded.backups.count() == 2
			and reloaded.backups.newest().kind == "restore"
			and #reloaded.backups.newest().snapshot.standings == 3
			and reloaded.backups.newest().snapshot.standings[1].need == 0
	)
	-- Restoring again undoes the restore, back to the pre-restore (zeroed) balances for Alice.
	check("second restore undoes the first", reloaded.backups.restoreNewest() == true)
	check("undo returns the zeroed balances", reloaded.session.row("Alice-Realm").need == 0)
end

-- 3. Restoring with no backup names the cause.
do
	local ns = host({})
	local ok, why = ns.backups.restoreNewest()
	check("restore with no backup refused", ok == nil and why == "No backup yet")
	-- check: no_backup_disables_restore
	local available, unavailableWhy = false, nil
	if ns.actions.restoreAvailability then
		available, unavailableWhy = ns.actions.restoreAvailability()
	end
	check(
		"no_backup_disables_restore: availability query disables restore and names the missing backup",
		available == false and unavailableWhy == "No backup yet"
	)
	ns.tool.open("standings")
	local insp = ns.standingsInspector
	check(
		"no_backup_disables_restore: Restore plate is disabled and the lock line reads the reason",
		insp.restoreBtn.enabled == false and insp.lock.text == "No backup yet"
	)
end

-- 4. Only the newest three backups remain when a fourth is saved.
do
	local ns = host({})
	for i = 1, 4 do
		serverTime = 1700003000 + i * 60
		assert(ns.mut.newSession("Session " .. i))
	end
	-- check: only_newest_three_remain
	check("only_newest_three_remain: backup ring capped at 3", ns.backups.count() == 3)
	check(
		"oldest backup evicted, newest three retained in order",
		ns.session.state.backups[1].reason == "Session 4"
			and ns.session.state.backups[2].reason == "Session 3"
			and ns.session.state.backups[3].reason == "Session 2"
	)
end

S.realPrint("test_backups ok")
