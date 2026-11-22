-- test_parchment_options.lua -- Options rows carry Forever parchment rest + blue hover wash.
local S = assert(loadfile("tests/stub.lua"))()
local ns = S.load(
	"core.lua",
	"style.lua",
	"motion.lua",
	"palette.lua",
	"layout.lua",
	"widgets.lua",
	"widgets_more.lua",
	"scrolllist.lua",
	"create_rows.lua",
	"create_panes.lua",
	"focus.lua",
	"legend.lua"
)
local U = ns.UIStyle
U.reduceMotion = true
ns.tooltips = ns.tooltips or {}
ns.tooltips.config = ns.tooltips.config or function() end
ns.tooltips.item = ns.tooltips.item or function() end
ns.tooltips.queue = ns.tooltips.queue or function() end

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

-- Settings stepper value rows: parchment rest band + blue ADD hover wash, gamepad parity.
local win = U.CreateWindow("ParchmentOptionsWin", 400, 300, "Options", {}, { point = "CENTER", x = 0, y = 0 })
local state = { v = 1 }
local stepped = U.CreateValueRow(win.content, "Realm Palette", {
	min = 0,
	max = 4,
	step = 1,
	big = 1,
	get = function()
		return state.v
	end,
	set = function(v)
		state.v = v
	end,
})
check("value row exposes ResultBG rest band", stepped.ResultBG ~= nil and stepped.back == stepped.ResultBG)
check("value row rest is Forever parchment atlas", stepped.back.atlas == "groupfinder-highlightbar")
check("value row exposes Highlight wash", stepped.Highlight ~= nil and stepped.highlight == stepped.Highlight)
check("value row hover is Forever blue atlas", stepped.highlight.atlas == "groupfinder-highlightbar-blue")
check("value row hover uses ADD blend", stepped.highlight:GetBlendMode() == "ADD")
check("value row wash rests transparent", (stepped.highlight.va or 0) == 0)
stepped:SetHot(true)
check("value row blue washes on SetHot(true)", (stepped.highlight.va or 0) > 0.5)
stepped:SetHot(false)
check("value row rest shows marble band at zero wash", (stepped.highlight.va or 0) == 0)
stepped:SetEnabled(false)
stepped:SetHot(true)
check("disabled value row suppresses wash", (stepped.highlight.va or 0) == 0)
stepped:SetEnabled(true)
check("value row keeps stepper arrows", stepped.dec ~= nil and stepped.inc ~= nil)
check("value row keeps value text", stepped.value ~= nil and stepped.value:GetText() == "1")
-- Keyboard focus washes settings steppers like hover, with the marker ring.
do
	local stepFm = ns.UIFocus.New(win)
	stepFm.keyDriven = true
	stepFm:Focus(stepped)
	assert(stepped.isHot == true, "keyboard focus hots the stepper row")
	assert((stepped.highlight.va or 0) > 0.5, "keyboard focus washes the stepper like hover")
	assert(stepFm.marker:IsShown(), "keyboard focus shows the marker on the stepper")
end

-- Config item rows on a blizzardRow list: no opaque select fill, yellow ADD selection, refill-safe.
local cfg = U.CreateScrollList(win.content, {
	rowHeight = 30,
	blizzardRow = true,
	buildRow = ns.createRows.buildConfig,
	bindRow = function(row, entry)
		ns.createRows.bindConfig(row, entry, "item:1", entry.name)
	end,
})
cfg:SetItems({
	{ itemId = 1, link = "item:1", name = "Blade", cost = 10, quality = 3 },
	{ itemId = 2, link = "item:2", name = "Helm", cost = 5, quality = 2 },
})
local cfirst = cfg:RowForIndex(1)
check("config pooled row builds", cfirst ~= nil)
check("config list rest is Forever parchment atlas", cfirst.back.atlas == "groupfinder-highlightbar")
check("config list hover is Forever blue atlas", cfirst.highlight.atlas == "groupfinder-highlightbar-blue")
check("config hover uses ADD blend", cfirst.highlight:GetBlendMode() == "ADD")
check("config selection is yellow ADD overlay", cfirst.sel ~= nil and cfirst.sel:GetBlendMode() == "ADD")
check("config keeps ARTWORK mark accent", cfirst.mark ~= nil)
check("config keeps rarity socket", cfirst.socket ~= nil)
cfirst:SetHot(true)
check("config blue washes on SetHot(true)", (cfirst.highlight.va or 0) > 0.5)
cfirst:SetHot(false)
cfg:SetItems({
	{ itemId = 3, link = "item:3", name = "Boots", cost = 7, quality = 1 },
})
cfg:RepaintRows()
local crefill = cfg:RowForIndex(1)
check("config chrome survives refill", crefill ~= nil and crefill.back.atlas == "groupfinder-highlightbar")
check("config hover survives refill", crefill.highlight.atlas == "groupfinder-highlightbar-blue")
check("config selection survives refill", crefill.sel ~= nil and crefill.sel:GetBlendMode() == "ADD")

-- Loot rows use built-in selected chrome: socket at LEFT 10 (4px gap after 3..6 mark),
-- selection driven by isSelected (socket identity), resetting on refill.
local function lootListFor(socketed)
	local list = U.CreateScrollList(win.content, {
		rowHeight = 30,
		blizzardRow = true,
		isSelected = function(entry)
			return ns.createRows.isPicked(entry, socketed)
		end,
		buildRow = ns.createRows.buildLoot,
		bindRow = function(row, entry)
			ns.createRows.bindLoot(row, entry, socketed)
		end,
	})
	return list
end
local function lootRow(link, itemId, socketed)
	local list = lootListFor(socketed)
	list:SetItems({ { link = link, itemId = itemId } })
	local row = list:RowForIndex(1)
	local pt = row.socket.points and row.socket.points[1]
	check("loot socket at LEFT 10 for 4px gap after mark", pt ~= nil and pt[1] == "LEFT" and pt[2] == 10)
	return row
end
local socketedSword = { link = "item:123", itemId = 123 }
local litLoot = lootRow("item:123", 123, socketedSword)
check("socketed loot row shows yellow wash", litLoot.sel:IsShown())
check("socketed loot wash is Forever yellow atlas", litLoot.sel.atlas == "groupfinder-highlightbar-yellow")
check("socketed loot wash uses ADD blend", litLoot.sel:GetBlendMode() == "ADD")
check("socketed loot row shows mark", litLoot.mark:IsShown())
local clearedLoot = lootRow("item:123", 123, nil)
check("cleared socket lits no loot row", not clearedLoot.sel:IsShown() and not clearedLoot.mark:IsShown())
local absentLoot = lootRow("item:999", 999, socketedSword)
check("socketed-absent feed lits no loot row", not absentLoot.sel:IsShown())
local staleList = lootListFor(socketedSword)
staleList:SetItems({ { link = "item:123", itemId = 123 } })
local staleLoot = staleList:RowForIndex(1)
check("loot row lit while socketed", staleLoot.sel:IsShown())
staleList:SetItems({ { link = "item:999", itemId = 999 } })
staleLoot = staleList:RowForIndex(1)
check("loot refill resets stale highlight", not staleLoot.sel:IsShown() and not staleLoot.mark:IsShown())

local function queueRow(entry, index, locked, socketed)
	local list = U.CreateScrollList(win.content, {
		rowHeight = 30,
		blizzardRow = true,
		isSelected = function(e)
			return ns.createRows.isPicked(e, socketed)
		end,
		buildRow = function(row)
			ns.createRows.buildQueue(row, function() end)
		end,
		bindRow = function(row, e, i)
			ns.createRows.bindQueue(row, e, i, locked, socketed)
		end,
	})
	list:SetItems({ entry })
	local row = list:RowForIndex(1)
	local pt = row.position.points and row.position.points[1]
	check("queue position at LEFT 10 for 4px gap after mark", pt ~= nil and pt[1] == "LEFT" and pt[2] == 10)
	return row
end
local litQueue = queueRow({ link = "item:7", itemId = 7, name = "Boots" }, 1, false, {
	link = "item:7",
	itemId = 7,
})
check("socketed queue row shows yellow wash", litQueue.sel:IsShown() and litQueue.mark:IsShown())
local lockedQueue = queueRow({ link = "item:7", itemId = 7, name = "Boots" }, 1, true, {
	link = "item:7",
	itemId = 7,
})
check("locked queue row keeps selection", lockedQueue.sel:IsShown())
local unlitQueue = queueRow({ link = "item:8", itemId = 8, name = "Helm" }, 2, false, { link = "item:7", itemId = 7 })
check("non-socketed queue row stays unlit", not unlitQueue.sel:IsShown() and not unlitQueue.mark:IsShown())

-- Config header card: the item socket plus rarity border fits inside the card with margins.
local headerCard, headerPanel = ns.createRows.buildHeader(win.content, nil)
check("header card carries an item socket", headerCard.icon ~= nil)
check("header socket fits inside the card with margins", headerCard.icon:GetWidth() + 16 <= headerPanel:GetHeight())

U.reduceMotion = false
S.realPrint("parchment options tests ok")
