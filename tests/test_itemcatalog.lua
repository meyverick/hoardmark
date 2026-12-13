-- test_itemcatalog.lua -- lazy-decoded sealed read-only catalog: record codec round-trip
-- (names with `:`, `;`, `\` and quotes), substring/ID search, saved-first config ordering,
-- immutability, and that template saves never touch the shipped catalog.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.login()
-- Load the catalog module under test with in-test fixtures (independent of generated shards).
assert(loadfile("itemcatalog.lua"))()
local catalog = ns.itemCatalog
check("catalog module loaded", catalog ~= nil and ns.ATTRIBUTION_URL == "https://foreverdb.net")

-- Layer 2 property: decode(encode(x)) == x for names containing `:`, `;`, `\` and quotes.
local propertyNames = {
	"Plain Blade",
	"Sword: Dawn",
	"Edge;Semicolon",
	"Back\\Slash",
	'It\'s a "Quoted" Blade',
	"Mix:;\\;ed",
	"Trail;",
	"Trail\\",
}
for index, name in ipairs(propertyNames) do
	local record = catalog.encodeRecord(30000 + index, 4, name)
	local decoded = catalog.decodeRecord(record)
	check(
		"catalog_decode_encode_roundtrip: " .. name,
		decoded ~= nil and decoded.id == 30000 + index and decoded.quality == 4 and decoded.name == name
	)
end
check(
	"malformed records decode to nil",
	catalog.decodeRecord("nope") == nil
		and catalog.decodeRecord("x:4:Name;") == nil
		and catalog.decodeRecord(42) == nil
		and catalog.encodeRecord("x", 4, "Name") == nil
)

-- Feed in two shards (records sorted by id across shards) before any read: nothing decodes yet.
local shard1 = {
	"19019:5:Thunderfury, Blessed Blade of the Windseeker;",
	"20001:4:Sword: Dawn\\; Edge\\\\Case;",
}
local shard2 = {
	catalog.encodeRecord(20002, 3, 'It\'s a "Quoted" Blade'),
	catalog.encodeRecord(20003, 4, "Plain Sword"),
	"garbage-record",
}
check("feed buffers shard one", catalog.feed(shard1) == true)
check("feed buffers shard two", catalog.feed(shard2) == true)
check("catalog_lazy_decode: feed buffers raw records without decoding", catalog.decoded() == false and #ns.items == 0)

-- Bounded prefix accessor: first(n) forces the same one-time decode as get/search, returns
-- copies of the first n entries by ascending id, and clamps n like search's limit.
local prefix = catalog.first(2)
check(
	"catalog_first_forces_decode: first(2) decodes the fresh store and returns the ascending prefix",
	catalog.decoded() == true
		and #prefix == 2
		and prefix[1].id == 19019
		and prefix[2].id == 20001
		and prefix[2].name == "Sword: Dawn; Edge\\Case"
)
local whole = catalog.first(100)
check(
	"catalog_first_clamps_limit: missing, non-number and <1 limits fall back to 100 like search",
	#whole == 4
		and #catalog.first() == 4
		and #catalog.first(0) == 4
		and #catalog.first(-3) == 4
		and #catalog.first("2") == 4
)
-- Layer 2: first(n) is a prefix of first(100), repeat calls are idempotent, and results are
-- copies the caller can mutate without reaching the store or ns.items.
prefix[1].name = "HACKED"
local reprefix = catalog.first(2)
check(
	"catalog_first_idempotent_copies: first(n) prefixes first(100) and returns store-safe copies",
	#reprefix == 2
		and reprefix[1].id == whole[1].id
		and reprefix[1].name == whole[1].name
		and reprefix[2].id == whole[2].id
		and reprefix[2].name == whole[2].name
		and reprefix[1] ~= whole[1]
		and reprefix[1] ~= ns.items[1]
		and catalog.get(19019).name == whole[1].name
)

local thunder = catalog.get(19019)
check(
	"get decodes on first read and seals",
	catalog.decoded() == true
		and thunder ~= nil
		and thunder.id == 19019
		and thunder.quality == 5
		and thunder.name == "Thunderfury, Blessed Blade of the Windseeker"
)
check("decoded items list is sorted by id", #ns.items == 4 and ns.items[1].id == 19019 and ns.items[4].id == 20003)
check(
	"feed after decode is refused as a no-op",
	catalog.feed({ "99999:3:Late Entry;" }) == false and catalog.get(99999) == nil and #ns.items == 4
)
check(
	"get handles string ids and misses",
	catalog.get("20001").id == 20001 and catalog.get(1) == nil and catalog.get() == nil
)

local special = catalog.get(20001)
check(
	"escaped record decodes colon, semicolon and backslash literally",
	special.name == "Sword: Dawn; Edge\\Case" and special.quality == 4
)

-- Substring search (case-insensitive) and numeric ID prefix search.
local swords = catalog.search("sword")
check("substring search finds catalog items by name", #swords == 2 and swords[1].id == 20001 and swords[2].id == 20003)
check("substring search is case-insensitive", catalog.search("THUNDERFURY")[1].id == 19019)
check("ID search matches by numeric prefix", #catalog.search("2000") == 3 and catalog.search("19019")[1].id == 19019)
check("empty and unmatched searches are empty", #catalog.search("") == 0 and #catalog.search("zzz-no-match") == 0)
local capped = catalog.search("a", 2)
check("search honours the limit", #capped == 2)

-- Layer 2: search is idempotent, and mutating a result cannot reach the store.
local again = catalog.search("sword")
swords[1].name = "HACKED"
capped[1].quality = 1
local fresh = catalog.search("sword")
local equal = #fresh == #again
for index = 1, #fresh do
	equal = equal and fresh[index].id == again[index].id and fresh[index].name == again[index].name
end
check(
	"search idempotent and results are copies",
	equal and fresh[1].name == "Sword: Dawn; Edge\\Case" and catalog.get(20001).name == fresh[1].name
)
local entry = ns.itemEntry(20003)
entry.name = "HACKED"
ns.items[4].name = "HACKED"
check(
	"catalog_read_only_on_save: entries returned are copies the store never aliases",
	ns.itemEntry(20003).name == "Plain Sword" and catalog.get(20003).name == "Plain Sword"
)

-- Saved overrides sort first over catalog search hits (config_view.buildEntries contract).
local saved = { [20002] = { specs = { "Warrior:All" }, professions = {}, note = "" } }
local hits = catalog.search("blade")
local entries = ns.configView.buildEntries(hits, saved, {}, function(id)
	return catalog.get(id) or { name = "Item " .. id, quality = 1 }
end)
check(
	"substring_search_saved_first: saved override leads the catalog hits",
	#entries == 2 and entries[1].itemId == 20002 and entries[1].saved == true and entries[2].itemId == 19019
)

-- Saving and forgetting an override stores only filter rules and note; the catalog is untouched.
local before = catalog.get(20002)
assert(ns.templates.save(20002, { specs = { "Warrior:All" }, professions = {}, note = "tank" }))
local afterSave = catalog.get(20002)
check(
	"catalog_read_only_on_save: shipped catalog unchanged across save",
	afterSave.name == before.name and afterSave.quality == before.quality and #ns.items == 4
)
check("override stored apart from the catalog", ns.templates.get(20002).note == "tank")
ns.templates.forget(20002)
check(
	"catalog_read_only_on_save: shipped catalog unchanged across forget",
	catalog.get(20002).name == before.name and ns.templates.get(20002) == nil
)

S.realPrint("test_itemcatalog ok")
