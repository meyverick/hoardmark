-- test_tabs.lua -- Create and Config split-pane tabs: WowScrollBoxList rows, rarity sockets,
-- class icon chips in CLASS_SORT_ORDER, queueing, templates, and focus zones.
-- ForeverDB attribution lives only in Settings.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local SWORD = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"
local AXE = "|cffa335ee|Hitem:12345::::::::60:::::|h[Axe]|h|r"

local ns = S.fullLoad()
S.items[AXE] = { quality = 2 } -- uncommon; links with no entry read as epic (4)
C_Item.GetItemQualityColor = function(q) -- the red channel encodes the quality
	return q / 10, 0.5, 0.25
end
-- Names drop link brackets and wear the quality colour set after the font (SetFontObject clears it).
local function named(fs, quality, name)
	return not (fs.text or ""):find("[%[%]]")
		and (name == nil or fs.text == name)
		and (fs.colour or {})[1] == quality / 10
end
S.setGroup({ "Alice", "Bob" })
S.lootMethod = { 2, 0, nil }
S.classes = { player = "WARRIOR", party1 = "MAGE", party2 = "PRIEST" }
S.login()
local tool = ns.tool
tool.open("create")
local create = ns.createView
local page = create.page

-- Split-pane FlareUI dark bronze layout & empty states.
check("create uses split dark bronze panes", create.split == true and page.leftPane ~= nil and page.rightPane ~= nil)
check("empty loot text shown", page.lootEmpty.shown ~= false)
check("empty queue text shown", page.queueEmpty.shown ~= false and page.queueLabel.text == "Roll queue (0 queued)")
check("start is disabled with nothing socketed", page.start.enabled == false and page.start:GetText() == "Start")
check("clear is hidden on an empty socket", page.clear.shown == false)
check("empty socket hint", page.hint.text:find("to socket", 1, true) ~= nil)
check("Create carries no attribution field", page.attribution == nil)
check("class chip attaches groupfinder-icon-class atlas", page.tags.specs.Warrior.icon ~= nil)
check(
	"lock reason hangs under the tag editor",
	(function()
		local _, rel1 = page.lock:GetPoint(1)
		local _, rel2 = page.lock:GetPoint(2)
		return rel1 == page.tags and rel2 == page.tags
	end)()
)

-- Open Loot snapshot feeds WowScrollBoxList; a row click sockets with rarity visuals.
S.loot = { SWORD, false, AXE }
S.fire("LOOT_OPENED")
check("two loot rows (the coin slot is skipped)", #page.lootList.items == 2 and page.lootEmpty.shown == false)
local lootRow1 = page.lootList:RowForIndex(1)
check("loot row renders rarity socket icon", lootRow1 ~= nil and lootRow1.socket.icon.shown ~= false)
lootRow1:Click()
check(
	"socketed with rarity icon and no cost cell",
	create.socketed ~= nil
		and create.socketed.itemId == 19019
		and create.socketed.cost == nil
		and page.socket.cost == nil
		and page.socket.icon.icon.shown ~= false
		and page.socket.icon.border.shown ~= false
)
check("socket shows the template badge with no cost", page.socket.badge.text == "Default")
check(
	"start is blocked with a socketed item",
	page.start.enabled == false
		and page.start:GetText() == "Start"
		and page.lock.text:find("Queue or clear", 1, true) ~= nil
)
check("clear appears and queue roll is live", page.clear.shown ~= false and page.enqueue.enabled == true)

-- Every socket size keeps the icon inside its quality border: the border is larger than the holder by
-- the atlas padding ratio and centred on it, the icon is inset by at least the frame thickness.
do
	local rows = ns.createRows
	local ratio = rows.BORDER_ATLAS / rows.BORDER_FRAME
	for _, size in ipairs({ 20, 32, 56 }) do
		local socket = rows.createSocketIcon(CreateFrame("Frame", nil, UIParent), size)
		local border, texel = socket.border, size / rows.BORDER_FRAME
		check(
			"border at " .. size .. " is larger than the holder by the padding ratio",
			math.abs(border.width - size * ratio) < 1e-9 and border.height == border.width and border.width > size
		)
		local anchor = border.points[1]
		check(
			"border at " .. size .. " is centred on the visible frame",
			#border.points == 1
				and anchor[1] == "CENTER"
				and anchor[2] == socket
				and anchor[4] == -rows.BORDER_SHIFT * texel
				and anchor[5] == rows.BORDER_SHIFT * texel
		)
		local tl, br = socket.icon.points[1], socket.icon.points[2]
		local inset = tl[4]
		check(
			"icon at " .. size .. " is smaller than the holder and inside the frame",
			inset >= rows.BORDER_THICK * texel
				and inset >= 2
				and tl[1] == "TOPLEFT"
				and tl[5] == -inset
				and br[1] == "BOTTOMRIGHT"
				and br[4] == -inset
				and br[5] == inset
				and size - 2 * inset < size
		)
		socket:SetItem(SWORD)
		check(
			"socket at " .. size .. " shows icon and border",
			socket.icon.shown ~= false and socket.border.shown ~= false
		)
		socket:Clear()
		check("Clear at " .. size .. " hides both", socket.icon.shown == false and socket.border.shown == false)
	end
end

-- Tags and note save as the template when the roll is queued; sockets restore it later.
page.tags.specs["Warrior:All"]:Click()
page.tags.professions.Mining:Click()
page.tags.note:SetText("tank first")
check(
	"chips toggle and summarize",
	page.tags:GetFilter().specs[1] == "Warrior:All" and page.tags.summary.text:find("Warrior", 1, true) ~= nil
)
local entry = assert(create.queueRoll())
check(
	"queued with the configuration",
	ns.queue.count() == 1 and entry.filter.specs[1] == "Warrior:All" and entry.note == "tank first"
)
check("the socket clears after queuing", create.socketed == nil and page.queueLabel.text == "Roll queue (1 queued)")
check(
	"template saved",
	ns.templates.get(19019).note == "tank first" and ns.templates.get(19019).professions[1] == "Mining"
)
page.lootList:RowForIndex(1):Click()
check(
	"the template restores on socket",
	page.tags:GetNote() == "tank first" and page.tags:GetFilter().specs[1] == "Warrior:All"
)
check("badge names the customized item", page.socket.badge.text == "Customized")
for _, when in ipairs({ "bound", "repainted" }) do -- loot, queue and socket names, then after a repaint
	local l1, l2, q1 = page.lootList:RowForIndex(1), page.lootList:RowForIndex(2), page.queueList:RowForIndex(1)
	local l1ok = named(l1.text, 4) and l1.text.text:sub(1, 2) == "Th"
	local ok = l1ok and named(l2.text, 2, "Axe") and named(q1.text, 4) and q1.cost == nil
	check("names drop brackets and wear quality when " .. when, ok and named(page.socket.name, 4, "Thunderfury"))
end
local long = CreateFrame("Frame", nil, UIParent)
long:SetSize(160, 28)
ns.createRows.buildLoot(long)
ns.createRows.bindLoot(long, { link = SWORD:gsub("Thunderfury", "Thunderfury, Blessed Blade of the Windseeker") })
check("a long name cuts with ... and no bracket", named(long.text, 4) and long.text.text:sub(-3) == "...")
check(
	"start label shows the queue count while blocked",
	page.start:GetText() == "Start Queue (1)" and page.start.enabled == false
)
do
	local pad = ns.UIStyle.BUTTON_PAD or 16
	local width = page.start:GetWidth()
	local fs = page.start.Text or page.start:GetFontString()
	check("start button fits its queue label", width >= fs:GetStringWidth() + 2 * pad and width >= 124 and width <= 220)
end
create.clear()
check("clear resets the socket and tags", create.socketed == nil and #page.tags:GetFilter().specs == 0)

-- Gamepad ScrollList focus moves across loot rows seamlessly.
do
	ns.toolfocus.rebuild("create")
	check("loot ScrollList renders both rows", #page.lootList.items == 2 and page.lootList:RowForIndex(2) ~= nil)
end

-- The Start button follows its label across queue counts and returns to the resting width.
do
	local pad, count, widths = ns.UIStyle.BUTTON_PAD or 16, ns.queue.count, {}
	for _, n in ipairs({ 0, 1, 9, 12 }) do
		ns.queue.count = function()
			return n
		end
		create.refresh()
		local width, text = page.start:GetWidth(), page.start:GetText()
		local fs = page.start.Text or page.start:GetFontString()
		widths[n] = width
		check(
			"start fits at queue count " .. n,
			width >= fs:GetStringWidth() + 2 * pad and width >= 124 and width <= 220
		)
		local point = page.enqueue.points[#page.enqueue.points]
		check(
			"queue roll stays left of start at " .. n,
			point[1] == "RIGHT" and point[2] == page.start and point[4] == -6
		)
		check("label matches count " .. n, n == 0 and text == "Start" or text == "Start Queue (" .. n .. ")")
	end
	check("start widens with the count and shrinks back", widths[12] > widths[1] and widths[0] == 124)
	ns.queue.count = count
	create.refresh()
end

-- Duplicates queue separately; remove and clear work; the cursor stages too.
page.lootList:RowForIndex(1):Click()
create.queueRoll()
check("duplicate items queue separately", ns.queue.count() == 2 and ns.queue.list()[1].uid ~= ns.queue.list()[2].uid)
S.cursorX = (S.cursorX or 0) + 10
local qrow1 = page.queueList:RowForIndex(1)
qrow1:GetScript("OnEnter")(qrow1)
check("every queued row washes on hover, first through last", qrow1.hover ~= nil and GameTooltip.visible == true)
create.clear()
page.queueList:RowForIndex(1):Click()
check(
	"queue row body re-sockets for edit without deleting",
	create.socketed ~= nil and create.socketed.itemId == 19019 and ns.queue.count() == 2
)
S.cursor = { kind = "item", id = 12345, link = AXE }
S.cursorX, S.cursorY = (S.cursorX or 0) + 10, (S.cursorY or 0) + 10
page.socket.scripts.OnEnter(page.socket)
check("drag-over highlights the socket", page.socket.highlight.shown ~= false)
page.socket.scripts.OnReceiveDrag()
check("the cursor sockets the item", create.socketed and create.socketed.itemId == 12345)
page.socket.scripts.OnLeave(page.socket)
check("leaving drops the highlight", page.socket.highlight.shown == false)
S.cursor = {}
page.queueList:RowForIndex(1).remove:Click()
check("queue remove button removes item", ns.queue.count() == 1)
page.clearQueue:Click()
check("clear queue", ns.queue.count() == 0)
check(
	"an unreadable item says so",
	(function()
		S.items[AXE] = false
		create.clear()
		local item, why = create.socketItem(AXE)
		S.items[AXE] = nil
		return item == nil and why:find("not cached", 1, true) ~= nil and page.hint.text:find("loading", 1, true) ~= nil
	end)()
)

-- Start stays blocked while an item is staged; the socket must queue (or clear) first.
page.lootList:RowForIndex(1):Click()
page.tags.note:SetText("go")
page.start:Click()
check(
	"staged socket blocks Start with its reason",
	ns.draw.current == nil and page.start.enabled == false and page.lock.text:find("Queue or clear", 1, true) ~= nil
)
create.queueRoll()
check("the template was saved on queue", ns.templates.get(19019).note == "go")
page.start:Click()
check("the draw opened from the queue", ns.draw.current and ns.draw.current.note == "go" and create.socketed == nil)
tool.open("create")
check(
	"controls disable behind the lock banner",
	page.start.enabled == false and page.enqueue.enabled == false and page.lock.text:find("locked", 1, true) ~= nil
)
check("socketing refused during a draw", select(2, create.socketItem(SWORD)) == "a draw is open")
check("queueing refused during a draw", create.queueRoll() == nil)
ns.draw.clear()

-- Config editor: split panes, WowScrollBoxList selection, header preview, save, forget.
tool.open("config")
local cfg, cpage = ns.configView, ns.configView.page
cfg.refresh()
check("config uses split dark bronze panes", cfg.split == true and cpage.leftPane ~= nil and cpage.rightPane ~= nil)
local cfgRow1 = cpage.itemList:RowForIndex(1)
check(
	"the list shows the saved item first with no cost cell",
	#cpage.itemList.items >= 1
		and cfgRow1 ~= nil
		and cfgRow1.cost == nil
		and cfgRow1.entry.itemId == 19019
		and cfgRow1.entry.saved == true
)
check("saved count", cpage.count.text == "1 Saved")
cfgRow1:Click()
check(
	"selecting loads template and header rarity icon",
	cpage.tags:GetNote() == "go" and cpage.save.enabled == true and cpage.header.icon.icon.shown ~= false
)
check("config names wear quality", named(cfgRow1.text, 4) and named(cpage.header.name, 4, "Test Item"))
create.socketItem(SWORD)
cpage.tags.specs["Mage:All"]:Click()
cpage.tags.note:SetText("mages")
cpage.save:Click()
check("save overwrites the template", ns.templates.get(19019).note == "mages" and cpage.toast.text == "Saved")
check("save syncs the matching socket", create.socketed.note == "mages" and create.page.tags:GetNote() == "mages")
cpage.forget:Click()
check("forget clears the template", ns.templates.get(19019) == nil and cpage.toast.text == "Forgotten")
check("forget resets the matching socket", create.socketed.note == "" and #create.socketed.filter.specs == 0)
cpage.scripts.OnUpdate(cpage, 4)
check("toast fades", cpage.toast.text == "")
cfg.selected = nil
check(
	"save needs a selection",
	select(2, cfg.save()) == "select an item first" and select(2, cfg.forget()) == "select an item first"
)
S.cursor = { kind = "item", id = 12345, link = AXE }
cpage.scripts.OnReceiveDrag()
check("dropping an item selects it without a mouse drag", cfg.selected and cfg.selected.itemId == 12345)
S.cursor = {}
check("Config carries no attribution field", cpage.attribution == nil)
check(
	"Config carries itemList, tags, and Save/Forget actions",
	cpage.itemList ~= nil and cpage.tags ~= nil and cpage.save ~= nil and cpage.forget ~= nil
)
tool.open("settings")
local spage = ns.settings.view.page
spage.attribution:SetFocus()
check(
	"ForeverDB attribution lives only in Settings",
	spage.attribution:GetText() == "https://foreverdb.net" and spage.attribution.highlighted == true
)

print = S.realPrint
io.write("test_tabs ok\n")
