-- test_migration.lua -- legacy LootRollDB and LRR1 are retired; fresh install starts empty.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

-- Legacy LootRollDB is ignored: fresh install starts from an empty ledger.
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
	check("HoardmarkDB initializes", type(db) == "table")
	check(
		"HoardmarkChar stores remembered guild key",
		type(_G.HoardmarkChar) == "table" and _G.HoardmarkChar.lastKey == ns.session.key
	)
	check("legacy LootRollDB rows are not migrated", ns.session.row("Alice-Realm") == nil)
	check("fresh session starts at epoch 0", ns.session.epoch() == 0)
	check("only current Hoardmark prefix registered", S.prefixes.Hoardmark == true and S.prefixes.LootRoll == nil)
end

-- Fresh player: both keys absent initializes an empty new key, per-character key, and no legacy key.
do
	S.guild = nil
	S.inGuild = nil
	local ns = S.fullLoad()
	S.login()
	check("fresh key initializes", type(_G.HoardmarkDB) == "table")
	check(
		"HoardmarkChar stores local key for guildless character",
		type(_G.HoardmarkChar) == "table" and _G.HoardmarkChar.lastKey == ns.session.key
	)
	check("no legacy key is created", _G.LootRollDB == nil)
end

S.realPrint("test_migration ok")
