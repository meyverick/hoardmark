-- test_tabs.lua -- Create and Config split-pane tabs: WowScrollBoxList rows, rarity sockets,
-- class icon chips in CLASS_SORT_ORDER, the unified roll list, templates, and focus zones.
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
-- Gate-ready fixtures: version answers plus library facts/canuse for the group.
for _, name in ipairs({ "Me", "Alice", "Bob" }) do
	S.setFacts(name, {
		class = name == "Me" and "WARRIOR" or name == "Alice" and "MAGE" or "PRIEST",
		level = 60,
		spec = { active = false, second = false },
		professions = {},
	})
	S.facts[name .. "-Realm"] = S.facts[name]
	S.setFactAnswer(name, "canuse", 19019, true)
	S.setFactAnswer(name, "canuse", 12345, true)
	S.factAnswers[name .. "-Realm"] = S.factAnswers[name]
end
for _, name in ipairs({ "Alice", "Bob" }) do
	ns.onAddonMessage("Hoardmark", assert(ns.encode("VER", { "0.1.0" })), "PARTY", name .. "-Realm")
end
local tool = ns.tool
tool.open("create")
local create = ns.createView
local page = create.page

-- Split-pane FlareUI dark bronze layout & empty states.
check("create uses split dark bronze panes", create.split == true and page.leftPane ~= nil and page.rightPane ~= nil)
check("empty roll list text shown", page.queueEmpty.shown ~= false and page.queueLabel.text == "Roll List (0)")
check(
	"validate is disabled with an empty roll list",
	page.validate.enabled == false and page.validate:GetText() == "Validate & Roll"
)
check("header carries no socket clear button", page.header.clear == nil)
check("empty inspector hint", page.hint.text:find("Select an item", 1, true) ~= nil)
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

-- Automatic LOOT_OPENED intake queues the threshold drops and opens Create on the first entry.
S.loot = { SWORD, false, AXE }
S.fire("LOOT_OPENED")
check("automatic intake queued the eligible drops", ns.queue.count() == 2)
check(
	"roll list renders both rows with the count header",
	#page.queueList.items == 2 and page.queueEmpty.shown == false and page.queueLabel.text == "Roll List (2)"
)
local lootRow1 = page.queueList:RowForIndex(1)
check("roll row renders rarity socket icon", lootRow1 ~= nil and lootRow1.socket.icon.shown ~= false)
check(
	"the first entry is selected into the inspector",
	create.selectedEntry() ~= nil and create.selectedEntry().itemId == 19019
)
check(
	"inspector shows the default badge with no cost cell",
	page.header.badge.text == "Default"
		and page.header.cost == nil
		and page.header.icon.icon.shown ~= false
		and page.header.icon.border.shown ~= false
)
check(
	"validate is live with the roll count",
	page.validate.enabled == true and page.validate:GetText() == "Validate & Roll (2)"
)
assert(ns.queue.clear())
create.refresh()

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

-- Tags and note edit the selected entry live; the template saves only at Validate & Roll.
local entry = assert(create.addItem(SWORD))
page.tags.specs["Warrior:All"]:Click()
page.tags.professions.Mining:Click()
page.tags.note:SetText("tank first")
check(
	"chips toggle and summarize",
	page.tags:GetFilter().specs[1] == "Warrior:All" and page.tags.summary.text:find("Warrior", 1, true) ~= nil
)
check(
	"the entry carries the live configuration",
	ns.queue.count() == 1 and entry.filter.specs[1] == "Warrior:All" and entry.note == "tank first"
)
check("no template is saved until validate", ns.templates.get(19019) == nil)
assert(create.addItem(AXE))
create.select(1)
check(
	"reselecting restores the live edit",
	page.tags:GetNote() == "tank first" and page.tags:GetFilter().specs[1] == "Warrior:All"
)
check("badge names the customized edit", page.header.badge.text == "Customized")
for _, when in ipairs({ "bound", "repainted" }) do -- roll rows and header, then after a repaint
	local q1, q2 = page.queueList:RowForIndex(1), page.queueList:RowForIndex(2)
	local q1ok = named(q1.text, 4) and q1.text.text:sub(1, 2) == "Th"
	local ok = q1ok and named(q2.text, 2, "Axe") and q1.cost == nil
	check("names drop brackets and wear quality when " .. when, ok and named(page.header.name, 4, "Thunderfury"))
	create.refresh()
end
local long = CreateFrame("Frame", nil, UIParent)
long:SetSize(160, 28)
ns.createRows.buildRollRow(long)
ns.createRows.bindRollRow(long, { link = SWORD:gsub("Thunderfury", "Thunderfury, Blessed Blade of the Windseeker") }, 1)
check("a long name cuts with ... and no bracket", named(long.text, 4) and long.text.text:sub(-3) == "...")

-- The Validate & Roll button follows its label across roll counts and returns to the resting width.
do
	local pad, widths = ns.UIStyle.BUTTON_PAD or 16, {}
	for _, n in ipairs({ 0, 1, 9, 12 }) do
		create.clearList()
		for _ = 1, n do
			assert(create.addItem(SWORD))
		end
		create.refresh()
		local width, text = page.validate:GetWidth(), page.validate:GetText()
		local fs = page.validate.Text or page.validate:GetFontString()
		widths[n] = width
		check(
			"validate fits at roll count " .. n,
			width >= fs:GetStringWidth() + 2 * pad and width >= 150 and width <= 260
		)
		local point = page.refreshBtn.points[#page.refreshBtn.points]
		check(
			"Refresh stays beside validate at " .. n,
			point[1] == "RIGHT" and point[2] == page.validate and point[4] == -6
		)
		local stopPoint = page.stop.points[#page.stop.points]
		check(
			"stop stays left of Refresh at " .. n,
			stopPoint[1] == "RIGHT" and stopPoint[2] == page.refreshBtn and stopPoint[4] == -6
		)
		check(
			"label matches count " .. n,
			n == 0 and text == "Validate & Roll" or text == "Validate & Roll (" .. n .. ")"
		)
	end
	check("validate widens with the count and shrinks back", widths[12] > widths[1] and widths[0] == 150)
	create.clearList()
end

-- fit_button_bounds: an over-long label stops at max width and steps down in scale, never
-- truncates. Moved here from the gallery-adopted test_controls.lua in the audit fix round;
-- the stub records SetTextScale on the label, mirrored into _textScale by this recorder.
do
	local boundBtn = ns.UIStyle.CreateButton(UIParent, "Validate & Roll (123456789012345)", 100, function() end, {
		minWidth = 100,
		maxWidth = 180,
	})
	local boundFs = boundBtn.Text or boundBtn:GetFontString()
	local stubSetTextScale = boundFs.SetTextScale
	boundFs.SetTextScale = function(self, v)
		self._textScale = v
		if stubSetTextScale then
			stubSetTextScale(self, v)
		end
	end
	ns.UIStyle.FitButton(boundBtn, 100, 180)
	check("fit_button_bounds: width stops at the maximum", boundBtn:GetWidth() == 180)
	check("fit_button_bounds: label steps down to fit inside the bound", (boundFs._textScale or 1) < 1)
	check("fit_button_bounds: full label kept", boundBtn:GetText() == "Validate & Roll (123456789012345)")
end

-- create-validate-geometry + primary-states-stable: the Validate/Stop pair shares one height,
-- and the primary plate keeps identical size across disabled/hover/enabled with its gold
-- border shown only while enabled.
do
	assert(create.addItem(SWORD))
	create.refresh()
	check(
		"create-validate-geometry: Validate and Stop share the baseline height",
		page.validate:GetHeight() == 22 and page.stop:GetHeight() == page.validate:GetHeight()
	)
	local w, h = page.validate:GetWidth(), page.validate:GetHeight()
	page.validate:SetEnabled(false)
	check(
		"primary-disabled-no-accent + primary-states-stable: disabled hides the gold border, size unchanged",
		page.validate.primaryEdge ~= nil
			and page.validate.primaryEdge.shown == false
			and page.validate:GetWidth() == w
			and page.validate:GetHeight() == h
	)
	if page.validate.scripts.OnEnter then
		page.validate.scripts.OnEnter(page.validate)
	end
	if page.validate.scripts.OnLeave then
		page.validate.scripts.OnLeave(page.validate)
	end
	check(
		"primary-states-stable: hover keeps the plate size",
		page.validate:GetWidth() == w and page.validate:GetHeight() == h
	)
	page.validate:SetEnabled(true)
	check(
		"primary-states-stable: enabled restores the gold border at the same size",
		page.validate.primaryEdge.shown ~= false and page.validate:GetWidth() == w and page.validate:GetHeight() == h
	)
	create.clearList()
end

-- Duplicates queue separately; remove, clear, and the bag drop work.
assert(create.addItem(SWORD))
assert(create.addItem(SWORD))
check("duplicate items queue separately", ns.queue.count() == 2 and ns.queue.list()[1].uid ~= ns.queue.list()[2].uid)
S.cursorX = (S.cursorX or 0) + 10
local qrow1 = page.queueList:RowForIndex(1)
qrow1:GetScript("OnEnter")(qrow1)
check(
	"every queued row washes on hover, first through last",
	qrow1.hover ~= nil and GameTooltip.visible == true and qrow1.remove.shown ~= false
)
page.queueList:RowForIndex(1):Click()
check(
	"roll row body selects for edit without deleting",
	create.selectedEntry() ~= nil and create.selectedEntry().itemId == 19019 and ns.queue.count() == 2
)
S.cursor = { kind = "item", id = 12345, link = AXE }
S.cursorX, S.cursorY = (S.cursorX or 0) + 10, (S.cursorY or 0) + 10
page.queueList.scripts.OnReceiveDrag()
check("the bag drop adds and selects the item", create.selectedEntry() and create.selectedEntry().itemId == 12345)
S.cursor = {}
page.queueList:RowForIndex(1).remove:Click()
check("roll remove button removes item", ns.queue.count() == 2)
page.clearQueue:Click()
check("clear empties the roll list", ns.queue.count() == 0)
check(
	"an unreadable item says so",
	(function()
		S.items[AXE] = false
		local item, why = create.addItem(AXE)
		S.items[AXE] = nil
		return item == nil and why:find("not cached", 1, true) ~= nil and page.lock.text:find("loading", 1, true) ~= nil
	end)()
)

-- Validate & Roll saves the changed override, opens the first draw, and collapses behind the lock.
assert(create.addItem(SWORD))
page.tags.note:SetText("go")
page.validate:Click()
check("the draw opened from the roll list", ns.draw.current and ns.draw.current.note == "go")
check("the template was saved on validate", ns.templates.get(19019).note == "go")
tool.open("create")
check(
	"controls disable behind the lock banner",
	page.validate.enabled == false and page.lock.text:find("locked", 1, true) ~= nil
)
check("adding refused during a draw", select(2, create.addItem(SWORD)) == "a draw is open")
check("adding returns nothing during a draw", create.addItem(SWORD) == nil)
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
assert(create.addItem(SWORD))
cpage.tags.specs["Mage:All"]:Click()
cpage.tags.note:SetText("mages")
cpage.save:Click()
check("save overwrites the template", ns.templates.get(19019).note == "mages" and cpage.toast.text == "Saved")
check(
	"save syncs the matching selected entry",
	create.socketed.note == "mages" and create.page.tags:GetNote() == "mages"
)
cpage.forget:Click()
check("forget clears the template", ns.templates.get(19019) == nil and cpage.toast.text == "Forgotten")
check("forget resets the matching selected entry", create.socketed.note == "" and #create.socketed.filter.specs == 0)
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
-- check: attribution_field_reverts_typed_text
spage.attribution:SetText("junk")
check(
	"attribution_field_reverts_typed_text: typed text reverts to the preselected URL at once",
	spage.attribution:GetText() == "https://foreverdb.net"
)

print = S.realPrint
io.write("test_tabs ok\n")
