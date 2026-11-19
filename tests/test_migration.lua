-- test_migration.lua -- LootRollDB to HoardmarkDB one-time copy: migrate-once,
-- never-clobber, and fresh-player cases.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

-- Migrate-once: legacy rows copy over deeply, then the new key stands alone.
do
	local ns = S.fullLoad()
	_G.LootRollDB = {
		profiles = {
			["guild:G-Cluster9Realm-Alliance"] = {
				epoch = 3,
				rows = { ["Alice-Realm"] = { ep = 500, ip = 140, seq = 7 } },
			},
		},
	}
	S.guild = "G"
	S.login()
	local db = _G.HoardmarkDB
	check("migration creates the new key", type(db) == "table")
	local profile = db.profiles and db.profiles["guild:G-Cluster9Realm-Alliance"]
	check("migration copies the profile", type(profile) == "table")
	local row = profile and profile.rows and profile.rows["Alice-Realm"]
	check("migration copies the row", row and row.ep == 500 and row.ip == 140 and row.seq == 7)
	row.ep = 999
	local legacy = _G.LootRollDB.profiles["guild:G-Cluster9Realm-Alliance"].rows["Alice-Realm"]
	check("migration deep-copies, legacy untouched", legacy.ep == 500)
	check("session binds the migrated profile", ns.session.state == profile)
end

-- Never-clobber: established HoardmarkDB wins over any legacy key.
do
	S.guild = nil
	S.fullLoad()
	_G.HoardmarkDB = { profiles = {} }
	_G.LootRollDB = { profiles = { ["guild:G-Cluster9Realm-Alliance"] = { epoch = 9 } } }
	S.login()
	check("established key keeps its table", _G.HoardmarkDB.profiles ~= nil)
	check("legacy rows never merge in", _G.HoardmarkDB.profiles["guild:G-Cluster9Realm-Alliance"] == nil)
end

-- Fresh player: both keys absent initializes an empty new key and no legacy key.
do
	S.fullLoad()
	S.login()
	check("fresh key initializes", type(_G.HoardmarkDB) == "table")
	check("no legacy key is created", _G.LootRollDB == nil)
end

S.realPrint("test_migration ok")
