-- test_filter_views.lua -- Create and Config with the shipped default and the override layer: the
-- default shows and is not saved by adding, a live edit is saved by Validate & Roll, Forget restores.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local REAGENT = "|cffffffff|Hitem:900001::::::::60:::::|h[Test Reagent]|h|r"
local PLAIN = "|cffffffff|Hitem:900099::::::::60:::::|h[Plain Thing]|h|r"

local ns = S.fullLoad()
ns.filterdb.feed("reagents", { "900001:1;" }) -- an Alchemy reagent
S.setGroup({ "Alice" })
S.lootMethod = { 2, 0, nil }
S.classes = { player = "WARRIOR", party1 = "MAGE" }
S.login()
-- Gate-ready fixtures: Alice's version answer plus library facts and canuse
-- answers for both members (the gate checks them before a draw can open).
for _, name in ipairs({ "Me", "Alice" }) do
	S.setFacts(name, {
		class = name == "Me" and "WARRIOR" or "MAGE",
		level = 60,
		spec = { active = false, second = false },
		professions = { { name = "Mining", rank = 100 }, { name = "Alchemy", rank = 100 } },
	})
	S.facts[name .. "-Realm"] = S.facts[name]
	S.setFactAnswer(name, "canuse", 900001, true)
	S.setFactAnswer(name, "canuse", 900099, true)
	S.factAnswers[name .. "-Realm"] = S.factAnswers[name]
end
ns.onAddonMessage("Hoardmark", assert(ns.encode("VER", { "0.1.0" })), "PARTY", "Alice-Realm")
ns.tool.open("create")
local create = ns.createView
local page = create.page

-- check: create_row_uses_default
-- An unsaved item shows its shipped default with the Default badge, and
-- adding it to the roll list does not save an override.
local entry = assert(create.addItem(REAGENT))
check(
	"create_row_uses_default: the inspector shows the shipped default",
	entry.filter.professions[1] == "Alchemy" and page.tags:GetFilter().professions[1] == "Alchemy"
)
check("the badge reads Default", page.header.badge.text == "Default")
check("adding does not save an override", ns.templates.get(900001) == nil)

-- check: unrestricted_summary_shown
-- An item with no rule says it is open to everyone and Greed is off.
S.items[PLAIN] = { class = 15, subclass = 0 }
local plain = assert(create.addItem(PLAIN))
check("unrestricted_summary_shown: open to everyone", page.tags.summary.text == "Open to everyone: Greed is off")
check("its filter is empty", ns.filter.isEmpty(page.tags:GetFilter()) and plain.filter ~= nil)
create.select(1)
check("selecting back shows the first entry live", page.tags:GetFilter().professions[1] == "Alchemy")

-- Live editing updates the selected entry immediately.
page.tags.professions.Alchemy:Click()
page.tags.professions.Mining:Click()
check(
	"live edit writes the selected entry",
	ns.queue.list()[1].filter.professions[1] == "Mining" and entry.filter.professions[1] == "Mining"
)

-- check: validate_saves_only_changed_overrides
-- The edited entry saves, the untouched default does not.
create.validateAndRoll()
local override = ns.templates.get(900001)
check(
	"validate_saves_only_changed_overrides: changed filter saved whole",
	override and #override.professions == 1 and override.professions[1] == "Mining"
)
check("the untouched default stays unsaved", ns.templates.get(900099) == nil)
if ns.draw.current then
	ns.draw.clear()
end
create.clearList()

-- check: create_row_restores_override
-- The saved override wins whole on the next add.
assert(create.addItem(REAGENT))
create.select(1)
check(
	"create_row_restores_override: inspector shows the saved filter",
	#page.tags:GetFilter().professions == 1 and page.tags:GetFilter().professions[1] == "Mining"
)
check("the badge reads Customized", page.header.badge.text == "Customized")

-- GATE_CHANGED: the Create start button follows the dispatched verdict payload
-- alone; the listener must not recompute the gate (no verdict() calls).
do
	local verdictCalls = 0
	local origVerdict = ns.gate.verdict
	ns.gate.verdict = function()
		verdictCalls = verdictCalls + 1
		return origVerdict()
	end
	ns.dispatch("GATE_CHANGED", { ok = false, reason = "Offline: Bob." })
	local blockedOk = page.validate.enabled == false and (page.lock.text or ""):find("Offline: Bob.", 1, true) ~= nil
	local blockedCalls = verdictCalls
	ns.dispatch("GATE_CHANGED", { ok = true, reason = "" })
	local clearOk = page.validate.enabled == true and page.lock.text == ""
	ns.gate.verdict = origVerdict
	check(
		"GATE_CHANGED payload drives Validate & Roll and the reason line without calling the gate",
		blockedOk and blockedCalls == 0 and clearOk and verdictCalls == blockedCalls
	)
end

-- Config: selecting shows the override, Forget restores the shipped default and keeps the shipped data.
ns.tool.open("config")
local cfg, cpage = ns.configView, ns.configView.page
cfg.refresh()
cfg.select({ itemId = 900001, link = REAGENT, name = "Test Reagent", cost = 5, quality = 1 })
check("config shows the override", cpage.tags:GetFilter().professions[1] == "Mining" and cpage.forget.enabled == true)
local r0, c0, g0 = ns.filterdb.counts()
cpage.forget:Click()
check("Forget removes the override", ns.templates.get(900001) == nil)
check("Forget restores the shipped default in the editor", cpage.tags:GetFilter().professions[1] == "Alchemy")
local again = assert(create.addItem(REAGENT))
check(
	"the next add starts from the default again",
	again.filter.professions[1] == "Alchemy" and page.tags:GetFilter().professions[1] == "Alchemy"
)
local r1, c1, g1 = ns.filterdb.counts()
check("the shipped data never changed", r0 == r1 and c0 == c1 and g0 == g1)
check("Forget with nothing saved reports it", select(2, cfg.forget()) == "nothing to forget")

-- check: config_list_selects_without_drag
-- Activating a Config list row by click selects it into the editor; no drag is needed.
do
	cfg.refresh()
	local row = cpage.itemList:RowForIndex(1)
	local firstEntry = row and row.entry
	if row then
		row:Click()
	end
	check(
		"config_list_selects_without_drag: row click loads the item into the editor",
		firstEntry ~= nil and cfg.selected ~= nil and cfg.selected.itemId == firstEntry.itemId
	)
end

-- check: save_syncs_matching_socket
-- Saving from Config syncs the matching Create socket: the queued entry, the
-- live editor, and the Customized badge all show the saved rules.
do
	cfg.select({ itemId = 900001, link = REAGENT, name = "Test Reagent", quality = 1 })
	cpage.tags.professions.Alchemy:Click()
	cpage.tags.professions.Mining:Click()
	cfg.save()
	local socketed = ns.createView.socketed
	create.refresh()
	check(
		"save_syncs_matching_socket: socketed row shows the saved rules and Customized",
		socketed ~= nil
			and socketed.itemId == 900001
			and socketed.filter.professions[1] == "Mining"
			and page.tags:GetFilter().professions[1] == "Mining"
			and page.header.badge.text == "Customized"
	)
end

-- check: attribution_only_in_settings
-- The ForeverDB attribution field lives only in Settings, preselects its URL on
-- activation, and never appears on Create or Config.
do
	ns.tool.open("settings")
	local spage = ns.settings.view.page
	local field = spage.attribution
	field.scripts.OnMouseDown(field)
	check(
		"attribution_only_in_settings: Settings field preselects foreverdb.net; Create/Config carry none",
		field ~= nil
			and field:GetText() == "https://foreverdb.net"
			and field.highlighted == true
			and page.attribution == nil
			and cpage.attribution == nil
	)
	ns.tool.open("config")
end

-- Config search: substring/ID filtering with saved first, numeric-ID load-on-demand, Shift-click
-- capture, combat blur, bag drop, and a read-only catalog. Fresh client so the catalog can be
-- seeded before its first decode; link-hook globals are installed before the load.
do
	local inserted = {}
	_G.ChatFrameUtil = {
		InsertLink = function(link)
			inserted[#inserted + 1] = link
			return true
		end,
	}
	_G.hooksecurefunc = function(tbl, name, fn)
		if type(tbl) == "string" then
			local globalName, hookFn = tbl, name
			local globalOriginal = _G[globalName]
			_G[globalName] = function(...)
				if globalOriginal then
					globalOriginal(...)
				end
				return hookFn(...)
			end
			return
		end
		local original = tbl[name]
		tbl[name] = function(...)
			if original then
				original(...)
			end
			return fn(...)
		end
	end
	local ns = S.fullLoad()
	assert(ns.itemCatalog.feed({
		ns.itemCatalog.encodeRecord(19019, 4, "Thunderfury, Blessed Blade of the Windseeker"),
		ns.itemCatalog.encodeRecord(18803, 3, "Second Test Blade"),
		ns.itemCatalog.encodeRecord(12345, 2, "Axe"),
		ns.itemCatalog.encodeRecord(9999, 4, "Search Target"),
	}))
	-- The stub client answers every item query with a generic name unless seeded, so seed the
	-- catalog ids with their real names (the catalog still supplies the search index).
	S.items[19019] = { name = "Thunderfury, Blessed Blade of the Windseeker", quality = 4, class = 15, subclass = 0 }
	S.items[18803] = { name = "Second Test Blade", quality = 3, class = 15, subclass = 0 }
	S.items[12345] = { name = "Axe", quality = 2, class = 15, subclass = 0 }
	S.items[9999] = { name = "Search Target", quality = 4, class = 15, subclass = 0 }
	S.setGroup({ "Alice" })
	S.lootMethod = { 2, 0, nil }
	S.classes = { player = "WARRIOR", party1 = "MAGE" }
	S.login()
	ns.tool.open("config")
	local cfg, cpage = ns.configView, ns.configView.page
	check("search box is the 24u field above the list", cpage.search ~= nil and cpage.search:GetHeight() == 24)

	-- substring_search_saved_first (view side): saved overrides lead catalog substring matches.
	ns.templates.save(18803, { specs = {}, professions = {}, note = "" })
	cfg.setQuery("blade")
	local found = cfg.entries()
	local sawThunder, sawAxe = false, false
	for _, entry in ipairs(found) do
		sawThunder = sawThunder or entry.itemId == 19019
		sawAxe = sawAxe or entry.itemId == 12345
	end
	check(
		"substring_search_saved_first: saved leads, catalog matches follow",
		found[1] ~= nil and found[1].itemId == 18803 and found[1].saved == true and sawThunder and not sawAxe
	)
	cfg.setQuery("BLADE")
	check("search is case-insensitive", cfg.entries()[1].itemId == 18803)
	cfg.setQuery("search")
	check(
		"catalog substring finds uncached items",
		(function()
			for _, entry in ipairs(cfg.entries()) do
				if entry.itemId == 9999 then
					return true
				end
			end
		end)()
	)
	cfg.setQuery("")
	check(
		"empty query lists saved first plus the bounded catalog prefix",
		(function()
			local entries = cfg.entries()
			local bound = ns.templates.count() + #cfg.activeEntries() + 100
			return entries[1] ~= nil and entries[1].itemId == 18803 and #entries >= 2 and #entries <= bound
		end)()
	)

	-- config_id_and_shift_click_select: numeric uncataloged id loads on demand, then selects.
	local requested = nil
	_G.C_Item.RequestLoadItemDataByID = function(id)
		requested = id
	end
	_G.C_Item.DoesItemExistByID = function()
		return true
	end
	cfg.setQuery("9999")
	check("a cataloged numeric id needs no load request", requested == nil)
	cfg.setQuery("424242")
	check("an uncataloged numeric id requests its data", requested == 424242)
	S.items[424242] = { name = "Numeric Relic", quality = 4, class = 15, subclass = 0 }
	S.fire("GET_ITEM_INFO_RECEIVED", 424242, true)
	check("the loaded id selects on arrival", cfg.selected ~= nil and cfg.selected.itemId == 424242)
	_G.C_Item.DoesItemExistByID = function()
		return false
	end
	requested = nil
	cfg.setQuery("313131")
	check("a nonexistent id is never requested", requested == nil)
	_G.C_Item.DoesItemExistByID = function()
		return true
	end

	-- Shift-click capture only while Config is shown.
	S.items[12345] = { name = "Axe", quality = 2, class = 15, subclass = 0 }
	local AXE = "|cffffffff|Hitem:12345::::::::60:::::|h[Axe]|h|r"
	ChatFrameUtil.InsertLink(AXE)
	check(
		"config_id_and_shift_click_select: shift-click selects and still inserts",
		inserted[#inserted] == AXE and cfg.selected ~= nil and cfg.selected.itemId == 12345
	)
	ns.tool.select("standings")
	ChatFrameUtil.InsertLink(AXE)
	check("shift-click is ignored while Config is hidden", cfg.selected.itemId == 12345)
	ns.tool.open("config")

	-- Combat start blurs the search box without error (PadNav typing pause rides keyboardTask).
	cfg.setQuery("")
	cpage.search:SetFocus()
	check("search focus holds the keyboard task", ns.UIStyle.keyboardTask == cpage.search)
	S.combat = true
	S.fire("PLAYER_REGEN_DISABLED")
	check("combat start blurs the search box", cpage.search:HasFocus() == false)
	S.combat = false

	-- Bag drop selects, and save/forget never mutate the catalog.
	local oneBefore = ns.itemCatalog.get(18803)
	cfg.select({ itemId = 18803, link = "item:18803", name = "Second Test Blade", quality = 3 })
	cfg.save()
	cfg.forget()
	local oneAfter = ns.itemCatalog.get(18803)
	check(
		"catalog stays read-only across save and forget",
		oneBefore.name == oneAfter.name and oneBefore.quality == oneAfter.quality
	)
	S.cursor = { kind = "item", id = 9999, link = "|cffffffff|Hitem:9999::::::::60:::::|h[Search Target]|h|r" }
	cpage.scripts.OnReceiveDrag()
	check("bag drop selects the dropped item", cfg.selected ~= nil and cfg.selected.itemId == 9999)
	S.cursor = {}
	_G.ChatFrameUtil, _G.hooksecurefunc = nil, nil
end

-- Audit S3: without ChatFrameUtil, the ChatEdit_InsertLink fallback installs through
-- hooksecurefunc (string form) instead of replacing the global, and both the original
-- insertion and the Config handler still run.
do
	local inserted, hookedName, hookedFn = {}, nil, nil
	_G.ChatFrameUtil = nil
	_G.ChatEdit_InsertLink = function(link)
		inserted[#inserted + 1] = link
		return true
	end
	_G.hooksecurefunc = function(name, fn)
		if type(name) == "string" then
			hookedName, hookedFn = name, fn
			local original = _G[name]
			_G[name] = function(...)
				local result
				if original then
					result = original(...)
				end
				fn(...)
				return result
			end
		end
	end
	local ns = S.fullLoad()
	S.items[12345] = { name = "Axe", quality = 2, class = 15, subclass = 0 }
	S.setGroup({ "Alice" })
	S.lootMethod = { 2, 0, nil }
	S.classes = { player = "WARRIOR", party1 = "MAGE" }
	S.login()
	check(
		"audit S3: fallback installs hooksecurefunc on ChatEdit_InsertLink",
		hookedName == "ChatEdit_InsertLink" and hookedFn ~= nil
	)
	ns.tool.open("config")
	local cfg = ns.configView
	local AXE = "|cffffffff|Hitem:12345::::::::60:::::|h[Axe]|h|r"
	_G.ChatEdit_InsertLink(AXE)
	check(
		"audit S3: fallback keeps the original insertion and still selects",
		inserted[#inserted] == AXE and cfg.selected ~= nil and cfg.selected.itemId == 12345
	)
	_G.ChatFrameUtil, _G.hooksecurefunc, _G.ChatEdit_InsertLink = nil, nil, nil
end

-- Audit catalog bound: the empty query must stay bounded at saved + active + 100 catalog
-- records and must not fire per-item info lookups beyond that set, even once the full
-- catalog has decoded. Seeds 1500 extra records on top of the shipped shards.
do
	local ns = S.fullLoad()
	local records = {}
	for i = 1, 1500 do
		records[i] = ns.itemCatalog.encodeRecord(900000 + i, 3, "Bound Item " .. i)
	end
	assert(ns.itemCatalog.feed(records))
	assert(ns.itemCatalog.get(900001) ~= nil) -- force decode so ns.items holds the whole catalog
	S.setGroup({ "Alice" })
	S.lootMethod = { 2, 0, nil }
	S.classes = { player = "WARRIOR", party1 = "MAGE" }
	S.login()
	ns.templates.save(900001, { specs = {}, professions = {}, note = "" })
	ns.lootintake.list = { { itemId = 900002, link = "item:900002" } }
	local cfg = ns.configView
	local lookups = 0
	local realGetItemInfo = _G.C_Item.GetItemInfo
	_G.C_Item.GetItemInfo = function(...)
		lookups = lookups + 1
		return realGetItemInfo(...)
	end
	cfg.query = ""
	local entries = cfg.entries()
	_G.C_Item.GetItemInfo = realGetItemInfo
	local sawSaved, sawActive = false, false
	for _, entry in ipairs(entries) do
		sawSaved = sawSaved or entry.itemId == 900001
		sawActive = sawActive or entry.itemId == 900002
	end
	check(
		"audit catalog bound: empty query stays within saved + active + 100",
		sawSaved and sawActive and #entries <= 102
	)
	check("audit catalog bound: empty query fires no lookup storm", lookups <= 250)
	ns.lootintake.list = {}
end

-- Audit catalog determinism: a fresh client that has not decoded the catalog yet must
-- see the same empty-query list before and after a search forces the decode. Seeds 150
-- records on top of the shipped shards (no saved/active entries, so nothing else in the
-- refresh path can trigger the decode first).
do
	local ns = S.fullLoad()
	local records = {}
	for i = 1, 150 do
		records[i] = ns.itemCatalog.encodeRecord(800000 + i, 3, "Determinism Item " .. i)
	end
	assert(ns.itemCatalog.feed(records))
	S.setGroup({ "Alice" })
	S.lootMethod = { 2, 0, nil }
	S.classes = { player = "WARRIOR", party1 = "MAGE" }
	S.login()
	local cfg = ns.configView
	local function entryIds()
		local ids = {}
		cfg.query = ""
		for _, entry in ipairs(cfg.entries()) do
			ids[#ids + 1] = entry.itemId
		end
		return ids
	end
	local wasDecoded = ns.itemCatalog.decoded()
	local before = entryIds()
	assert(#ns.itemCatalog.search("Determinism", 1) >= 1) -- a search forces the decode
	local after = entryIds()
	local same = #before == #after
	if same then
		for i = 1, #before do
			same = same and before[i] == after[i]
		end
	end
	check(
		"audit catalog determinism: empty query identical before and after decode (fresh="
			.. tostring(wasDecoded)
			.. ")",
		same and #before == 100
	)
end

S.realPrint("test_filter_views ok")
