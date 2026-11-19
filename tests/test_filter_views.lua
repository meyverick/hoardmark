-- test_filter_views.lua -- Create and Config with the shipped default and the override layer: the
-- default shows and is not saved by queuing, a change is saved, Forget restores the default.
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

-- A shipped default shows in the editor with the Default badge and is frozen on queuing, unsaved.
local item = assert(create.socketItem(REAGENT))
check(
	"the socket shows the shipped default",
	item.filter.professions[1] == "Alchemy" and page.tags:GetFilter().professions[1] == "Alchemy"
)
check("the badge reads Default", page.socket.badge.text == "Default")
local entry = assert(create.queueRoll())
check("queuing freezes the default filter on the entry", entry.filter.professions[1] == "Alchemy")
check("an untouched default is not saved as an override", ns.templates.get(900001) == nil)

-- An item with no rule says it is open to everyone and Greed is off.
S.items[PLAIN] = { class = 15, subclass = 0 }
assert(create.socketItem(PLAIN))
check("an unrestricted item reads open to everyone", page.tags.summary.text == "Open to everyone: Greed is off")
check("its filter is empty", ns.filter.isEmpty(page.tags:GetFilter()))
create.clear()

-- Changing the filter saves an override that wins whole.
assert(create.socketItem(REAGENT))
page.tags.professions.Alchemy:Click()
page.tags.professions.Mining:Click()
assert(create.queueRoll())
local override = ns.templates.get(900001)
check(
	"a changed filter is saved as the override",
	override and #override.professions == 1 and override.professions[1] == "Mining"
)
assert(create.socketItem(REAGENT))
check(
	"the override replaces the default whole",
	#page.tags:GetFilter().professions == 1 and page.tags:GetFilter().professions[1] == "Mining"
)
check("the badge reads Customized", page.socket.badge.text == "Customized")
create.clear()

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
check(
	"the next socket starts from the default again",
	assert(create.socketItem(REAGENT)).filter.professions[1] == "Alchemy"
)
local r1, c1, g1 = ns.filterdb.counts()
check("the shipped data never changed", r0 == r1 and c0 == c1 and g0 == g1)
check("Forget with nothing saved reports it", select(2, cfg.forget()) == "nothing to forget")

S.realPrint("test_filter_views ok")
