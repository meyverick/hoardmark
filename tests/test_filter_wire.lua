-- test_filter_wire.lua -- the filter on the wire (START/STATE fields, QUEUESTATE records), the saved
-- queue migration from 0.1.x tags, and a peer that never trusts what it reads.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice" })
local filter = ns.filter

local full = assert(filter.normalize({
	specs = { "Warrior:Arms", "Mage:All" },
	professions = { "Blacksmithing" },
	recipe = { spell = 3100, skill = 250 },
	collect = "mount",
}))

-- START and STATE: the filter has four fixed fields (6-9); tally rows are omitted while open and start at field 17 when locked.
local d = ns.draw.open({
	id = "1:1",
	epoch = 1,
	link = "[X]",
	itemId = 19019,
	filter = full,
	note = "n",
	host = true,
})
ns.draw.addRow({ voter = "Alice-Realm", tier = "G", tickets = 1, owned = 0, flags = "", order = 1 })
local openFields = ns.draw.fields("nonce")
check("open draw omits tally rows (sixteen header fields)", #openFields == 16)
check("specs travel as a comma list", openFields[6] == "Mage:All,Warrior:Arms")
check(
	"professions, recipe and collect travel in order",
	openFields[7] == "Blacksmithing" and openFields[8] == "3100:250" and openFields[9] == "mount"
)
check("note and phase follow the filter", openFields[10] == "n" and openFields[11] == "open")
d.phase = "locked"
local fields = ns.draw.fields("nonce")
check("locked draw includes tally rows starting at field 17", #fields == 17 and fields[17] == "Alice-Realm~G~1~0~")
local parsed = ns.draw.fromFields(fields)
check("the filter reads back equal", filter.equal(parsed.filter, full))
check(
	"note, phase, winner and rows read back",
	parsed.note == "n"
		and parsed.phase == "locked"
		and parsed.winner == nil
		and #parsed.rows == 1
		and parsed.rows[1].tier == "G"
)
check(
	"an empty filter has empty wire fields",
	select(1, filter.toWire(filter.empty())) == "" and select(4, filter.toWire(filter.empty())) == ""
)
ns.draw.clear()

-- A peer never trusts the wire: a filter that fails normalization reads as the empty filter.
local bad = { unpack(fields) }
bad[7] = "Cooking"
check("a secondary profession on the wire reads as empty", filter.isEmpty(ns.draw.fromFields(bad).filter))
bad = { unpack(fields) }
bad[9] = "dragon"
check("an unknown collectible on the wire reads as empty", filter.isEmpty(ns.draw.fromFields(bad).filter))
bad = { unpack(fields) }
bad[8] = "junk"
check("a junk recipe on the wire drops the recipe", ns.draw.fromFields(bad).filter.recipe == nil)

-- QUEUESTATE records carry the filter too.
ns.queue.replace({})
assert(ns.queue.add({
	link = "[Sword]",
	itemId = 19019,
	name = "Sword",
	quality = 4,
	filter = full,
	note = "tank",
}))
local queueFields = ns.sync.queueFields("n")
check("a record has nine fields", #queueFields == 3 + ns.sync.QUEUE_FIELDS and ns.sync.QUEUE_FIELDS == 9)
check("queueSeq encoded in field 3", tostring(queueFields[3]):find(":", 1, true) ~= nil)
local read = ns.sync.readQueue(queueFields)
check("the queued filter reads back equal", filter.equal(read.items[1].filter, full))
check("queueSeq round-trips through readQueue", read.queueSeq == ns.queue.seq() and read.queueSeq >= 1)
local legacyRead = ns.sync.readQueue({ "n", 1, "5", "[Sword]", "19019", "", "", "", "", "tank", "Sword", "4" })
check(
	"legacy bare seq in QUEUESTATE parses with queueSeq 0",
	legacyRead and legacyRead.seq == 5 and legacyRead.queueSeq == 0
)
check(
	"note, name and quality follow",
	read.items[1].note == "tank" and read.items[1].name == "Sword" and read.items[1].quality == 4
)

-- Saved queue entries from 0.1.x carry tags and load once as an equal filter.
ns.session.state.queueSchema = nil
ns.session.state.queue = {
	{
		uid = "old.1",
		link = "[Old]",
		itemId = 5,
		cost = 10,
		tags = { specs = { "Mage:All" }, professions = { "Mining" } },
		note = "old",
	},
	{
		uid = "old.2",
		link = "[Older]",
		itemId = 6,
		cost = 10,
		tags = { specs = {}, professions = { "Cooking" } },
		note = "",
	},
}
local list = ns.queue.list()
check(
	"a tags entry becomes the same filter",
	list[1].filter.specs[1] == "Mage:All" and list[1].filter.professions[1] == "Mining" and list[1].tags == nil
)
check("an invalid saved entry becomes the empty filter", filter.isEmpty(list[2].filter) and list[2].tags == nil)
check("the migration is recorded on the profile", ns.session.state.queueSchema == 2)
list[1].filter.specs[1] = "Druid:All"
check("a second load is a no-op", ns.queue.list()[1].filter.specs[1] == "Druid:All")

-- A requeued item keeps its filter.
local entry = assert(ns.queue.add({ link = "[New]", itemId = 7, cost = 5, filter = full }))
check("the queue copies the filter", entry.filter ~= full and filter.equal(entry.filter, full))

S.realPrint("test_filter_wire ok")
