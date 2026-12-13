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
ns.tool.open("create")
local create = ns.createView
local page = create.page

-- create_row_uses_default: an unsaved item shows its shipped default with the Default badge, and
-- adding it to the roll list does not save an override.
local entry = assert(create.addItem(REAGENT))
check(
	"create_row_uses_default: the inspector shows the shipped default",
	entry.filter.professions[1] == "Alchemy" and page.tags:GetFilter().professions[1] == "Alchemy"
)
check("the badge reads Default", page.header.badge.text == "Default")
check("adding does not save an override", ns.templates.get(900001) == nil)

-- unrestricted_summary_shown: an item with no rule says it is open to everyone and Greed is off.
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

-- validate_saves_only_changed_overrides: the edited entry saves, the untouched default does not.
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

-- create_row_restores_override: the saved override wins whole on the next add.
assert(create.addItem(REAGENT))
create.select(1)
check(
	"create_row_restores_override: inspector shows the saved filter",
	#page.tags:GetFilter().professions == 1 and page.tags:GetFilter().professions[1] == "Mining"
)
check("the badge reads Customized", page.header.badge.text == "Customized")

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
	check("empty query lists saved, active, and catalog", #cfg.entries() >= 4)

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

S.realPrint("test_filter_views ok")
