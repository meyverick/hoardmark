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

-- START and STATE: the filter has four fixed fields (6-9); the drop origin is field 17; tally rows are omitted while open and start at field 18 when locked.
local d = ns.draw.open({
	id = "1:1",
	epoch = 1,
	link = "[X]",
	itemId = 19019,
	filter = full,
	note = "n",
	host = true,
})
ns.draw.addRow({ voter = "Alice-Realm", tier = "G", need = 3, order = 1 })
local openFields = ns.draw.fields("nonce")
check("open draw omits tally rows (seventeen header fields, origin last)", #openFields == 17 and openFields[17] == "")
check("specs travel as a comma list", openFields[6] == "Mage:All,Warrior:Arms")
check(
	"professions, recipe and collect travel in order",
	openFields[7] == "Blacksmithing" and openFields[8] == "3100:250" and openFields[9] == "mount"
)
check("note and phase follow the filter", openFields[10] == "n" and openFields[11] == "open")
d.phase = "locked"
local fields = ns.draw.fields("nonce")
check(
	"locked draw includes tally rows starting at field 18, after the origin",
	#fields == 18 and fields[17] == "" and fields[18] == "Alice-Realm~G~3~"
)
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
check(
	"a secondary profession with a recipe on the wire is kept",
	ns.draw.fromFields(bad).filter.professions[1] == "Cooking" and ns.draw.fromFields(bad).filter.recipe ~= nil
)
bad = { unpack(fields) }
bad[7] = "Cooking"
bad[8] = ""
check(
	"a secondary profession without a recipe on the wire reads as empty",
	filter.isEmpty(ns.draw.fromFields(bad).filter)
)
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
check(
	"a record has nine fields plus the trailing origins csv",
	#queueFields == 3 + ns.sync.QUEUE_FIELDS + 1 and ns.sync.QUEUE_FIELDS == 9
)
check("queueSeq encoded in field 3", tostring(queueFields[3]):find(":", 1, true) ~= nil)
local read = ns.sync.readQueue(queueFields)
check("the queued filter reads back equal", filter.equal(read.items[1].filter, full))
check("queueSeq round-trips through readQueue", read.queueSeq == ns.queue.seq() and read.queueSeq >= 1)
local strictRead =
	ns.sync.readQueue({ "n", 1, "5:0", "[Sword]", "19019", "", "", "", "", "tank", "Sword", "4", "loot" })
check(
	"QUEUESTATE seq:queueSeq and trailing origins field parse",
	strictRead and strictRead.seq == 5 and strictRead.queueSeq == 0 and strictRead.items[1].origin == "loot"
)
-- check: queuestate_origins_stay_on_their_items
-- Cases carry an explicit count: a nil origin is a hole, so neither ipairs nor
-- #origins can enumerate them.
for _, origins in ipairs({
	{ n = 2, [2] = "loot" },
	{ n = 3, [1] = "loot", [3] = "loot" },
	{ n = 3, [3] = "loot" },
	{ n = 3, [1] = "loot" },
}) do
	local items = {}
	for index = 1, origins.n do
		items[index] = {
			link = "[Item" .. index .. "]",
			itemId = 19000 + index,
			name = "Item" .. index,
			quality = 1,
			filter = filter.empty(),
			note = "",
			origin = origins[index],
		}
	end
	ns.queue.replace(items)
	local roundTrip = ns.sync.readQueue(ns.sync.queueFields("origins"))
	local kept = roundTrip ~= nil and #roundTrip.items == origins.n
	if kept then
		for index = 1, origins.n do
			kept = kept
				and roundTrip.items[index].origin == origins[index]
				and roundTrip.items[index].link == items[index].link
		end
	end
	check("queuestate_origins_stay_on_their_items: mixed origins stay on their own items", kept)
end
-- check: truncated_wires_refused
local shortDraw = {}
for index = 1, 16 do
	shortDraw[index] = openFields[index]
end
local fullState = ns.sync.stateFullFields("trunc")
local headlessState = {}
for index = 1, #fullState - 3 do
	headlessState[index] = fullState[index]
end
local shortTailState = {}
for index = 1, #fullState - 1 do
	shortTailState[index] = fullState[index]
end
check(
	"truncated_wires_refused: START/STATE under 17 fields and STATEFULL without the three-field head parse to nil",
	ns.draw.fromFields(shortDraw) == nil
		and ns.sync.readStateFull(headlessState) == nil
		and ns.sync.readStateFull(shortTailState) == nil
		and ns.draw.fromFields(openFields) ~= nil
		and ns.sync.readStateFull(fullState) ~= nil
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
