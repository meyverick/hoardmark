-- test_cards.lua -- the live vote card across clients: frozen voters table, public votes
-- rebinding in place, tier row state, roster loading, collapse and visible-row
-- persistence, keyboard and controller focus, urgency and throttling.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local SWORD = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"

S.items[19019] = { name = "Thunderfury", quality = 4, ilvl = 80, req = 60, equipLoc = "INVTYPE_WEAPONMAINHAND" }
S.items[SWORD] = S.items[19019]

local world = W.new({ "Me", "Bob", "Cat" }, "Me")
world.classes = { Me = "WARRIOR", Bob = "MAGE", Cat = "PRIEST" }
for _, name in ipairs({ "Me", "Bob", "Cat" }) do
	world.fire(name, "GROUP_ROSTER_UPDATE")
end
world.advance(4)

local ns = world.as("Me")
ns.queue.add(assert(ns.lootintake.stage(SWORD, { specs = { "Mage:All" }, professions = {} }, "mages only")))
assert(ns.drawhost.startQueue())
world.flush()
world.advance(1)

-- The live card spawns on every client: socket, item name, note, one tier row, countdown
-- capsule and the frozen voters table; no ticket dock, title bar or close control.
local bob = world.as("Bob")
local card = bob.cardView.frame
check(
	"live card exists with socket, item name, note and voters table but no dock, title or close",
	card ~= nil
		and card:IsShown()
		and card:GetWidth() == 560
		and card.tab == nil
		and card.costNum == nil
		and card.title == nil
		and card.close == nil
		and card.itemName.text == "Thunderfury"
		and card.itemName.text:find("%[", 1, true) == nil
		and card.itemName.colour[1] == 0.64
		and card.itemName.colour[2] == 0.21
		and card.itemName.colour[3] == 0.93
		and card.socket ~= nil
		and card.note.text == '"mages only"'
		and card.voters ~= nil
		and card.votersToggle ~= nil
		and card.rowsSlider ~= nil
		and card.grip ~= nil
		and card.colNeed.text == "Need"
)
check("a note keeps the name at the top of its inset", card.itemName.points[1][1] == "TOPLEFT")
check(
	"the note sits below the name with a clear gap",
	card.status.points[1][1] == "TOPLEFT" and card.status.points[1][5] <= -42
)
check("timer text counts down in the timer row", card.timerText.text:find("^%d+s$") ~= nil)
check(
	"every tier is open for a tagged class",
	card.need.enabled and card.greed.enabled and card.roll.enabled and card.pass.enabled
)
local host = world.as("Me")
check(
	"warrior loses Need and Greed, keeps Roll and Pass",
	host.cardView.frame.need.enabled == false
		and host.cardView.frame.greed.enabled == false
		and host.cardView.frame.roll.enabled
		and host.cardView.frame.pass.enabled
)
S.cursorX = (S.cursorX or 0) + 10
host.cardView.frame.need.scripts.OnEnter(host.cardView.frame.need)
check("Need tooltip names the class requirement", GameTooltip.lines[3]:find("Needs Mage", 1, true) ~= nil)
host.cardView.frame.need.scripts.OnLeave(host.cardView.frame.need)

-- Frozen roster: one row per member present at draw start, best tier then counter then
-- name (Bob can Need, Cat and Me cannot), cells showing vote, available, counter, specs.
do
	local items = card.voters.items
	check(
		"frozen rows keep best-tier, counter, name order",
		#items == 3 and items[1].name == "Bob-Realm" and items[2].name == "Cat-Realm" and items[3].name == "Me-Realm"
	)
	local first = card.voters:RowForIndex(1)
	check(
		"first row shows name, empty vote, available tiers, counter and unknown specs",
		first.nameText.text == "Bob"
			and first.voteText.text == "—"
			and first.availText.text == "N/G"
			and first.needText.text == "0"
			and first.specsText.text == "?"
			and first.profsText.text == "-"
	)
	local third = card.voters:RowForIndex(3)
	check("a gated-out row shows no available tiers", third.nameText.text == "Me" and third.availText.text == "-")
end

-- Tier buttons form one header row at one height, Need to Pass left to right.
do
	local xs = {}
	for _, key in ipairs({ "N", "G", "R", "X" }) do
		local button = card.tiers[key]
		xs[#xs + 1] = button.points[1][4]
		check(
			key .. " tier button is 28 units on the header baseline",
			button.width == 28 and button.points[1][5] == -26
		)
	end
	check(
		"tier row runs Need, Greed, Roll, Pass",
		xs[1] < xs[2] and xs[2] < xs[3] and xs[3] < xs[4] and card.tiers.X == card.pass
	)
end

-- Every tier icon, Pass included, names itself on hover, and the tooltip opens clear of the card.
local hostStrip = host.cardView.frame
for key, name in pairs({ N = "Need", G = "Greed", R = "Roll", X = "Pass" }) do
	local icon = hostStrip.tiers[key]
	S.cursorX = (S.cursorX or 0) + 10
	icon.scripts.OnEnter(icon)
	check("hover names " .. name, GameTooltip.lines[1] == name)
	check(
		name .. " tooltip opens below the card",
		GameTooltip.anchor == "ANCHOR_NONE"
			and GameTooltip.points[1][1] == "TOP"
			and GameTooltip.points[1][2] == hostStrip
			and GameTooltip.points[1][3] == "BOTTOM"
	)
	icon.scripts.OnLeave(icon)
end
check("Pass tooltip text is the Pass description", ns.tooltips.TIER.X[2]:find("free", 1, true) ~= nil)
hostStrip.GetCenter = function()
	return 960, 100
end
S.cursorX = (S.cursorX or 0) + 10
hostStrip.pass.scripts.OnEnter(hostStrip.pass)
check(
	"a card in the lower half gets its tooltip above",
	GameTooltip.lines[1] == "Pass" and GameTooltip.points[1][1] == "BOTTOM" and GameTooltip.points[1][3] == "TOP"
)
hostStrip.pass.scripts.OnLeave(hostStrip.pass)
hostStrip.GetCenter = nil

-- Roster still arriving: header, tiers and timer stay usable, table area shows loading.
do
	local b = world.as("Bob")
	local d = b.draw.current
	local roster = d.roster
	d.roster = nil
	b.cardView.refresh()
	local f = b.cardView.frame
	check(
		"loading roster shows the loading line instead of a partial table",
		f.loading:IsShown() and not f.voters:IsShown() and not f.tableHeader:IsShown() and f.need.enabled
	)
	d.roster = roster
	b.cardView.refresh()
	check(
		"arrived roster replaces the loading line",
		not f.loading:IsShown() and f.voters:IsShown() and #f.voters.items == 3
	)
end

-- Overlay focus: noAutoFocus on spawn; step-in wakes listening + Vote/Release hints; PAD3 safe; disabled tier focusable + PAD1 explains reason; PAD2 releases focus without hiding.
bob = world.as("Bob")
card = bob.cardView.frame
check("no docked legendPlate on FlareUI overlay", card.legendPlate == nil)
check(
	"timerText and Need header wear titleYellow (not white fallback)",
	card.timerText.colour[1] == bob.UIStyle.T.titleYellow[1]
		and card.timerText.colour[3] == bob.UIStyle.T.titleYellow[3]
)
check("countdown bar owns fill-edge UIStyle.SPARK texture", card.bar.spark ~= nil)
check("noAutoFocus keeps vote overlay idle on spawn", not bob.cardFocus.pad:IsListening())
-- check: mouse_press_dormant_in_mkb
S.inputStyle = 0
card.scripts.OnMouseDown(card)
check(
	"mouse_press_dormant_in_mkb: MKB press starts no listening, no ring and no escape proxy",
	bob.cardFocus.held == false
		and bob.cardFocus.pad:IsListening() == false
		and bob.cardFocus.pad.ring:IsShown() == false
		and (bob.cardFocus.escapeProxy == nil or bob.cardFocus.escapeProxy:IsShown() == false)
)
-- check: escape_proxy_releases_card_focus
S.inputStyle = 1
card.scripts.OnMouseDown(card)
check(
	"mouse press in Gamepad UI wakes PadNav listening and shows Vote/Release hints",
	bob.cardFocus.held == true
		and bob.cardFocus.pad:IsListening() == true
		and bob.cardFocus.pad:HintsText():find("Vote", 1, true) ~= nil
		and bob.cardFocus.pad:HintsText():find("Release", 1, true) ~= nil
)
do
	local proxy, registered = bob.cardFocus.escapeProxy, false
	for _, name in ipairs(_G.UISpecialFrames or {}) do
		if proxy ~= nil and name == proxy.name then
			registered = true
		end
	end
	check(
		"escape_proxy_releases_card_focus: proxy is a shown UISpecialFrames frame while focus is held",
		proxy ~= nil and proxy.name ~= nil and proxy:IsShown() and registered
	)
end
-- check: card_hints_one_label_per_button
bob.cardFocus.pad:Focus(card.rowsSlider.slider)
local sliderHints = bob.cardFocus.pad:HintsText()
check(
	"card_hints_one_label_per_button: slider focus offers Grab/Release with no duplicate or Release-rows label",
	sliderHints:find("Grab", 1, true) ~= nil
		and sliderHints:find("Release rows", 1, true) == nil
		and sliderHints:find("Vote", 1, true) == nil
)
bob.cardFocus.pad:Press("PAD1")
local grabbedHints = bob.cardFocus.pad:HintsText()
check(
	"card_hints_one_label_per_button: grabbed slider shows Done for both buttons and no Release",
	bob.cardFocus.pad:IsGrabbed()
		and grabbedHints:find("Done", 1, true) ~= nil
		and grabbedHints:find("Release", 1, true) == nil
		and grabbedHints:find("Grab", 1, true) == nil
)
bob.cardFocus.pad:Press("PAD2")
check(
	"card_hints_one_label_per_button: ungrabbed slider restores Grab/Release",
	not bob.cardFocus.pad:IsGrabbed() and bob.cardFocus.pad:HintsText():find("Grab", 1, true) ~= nil
)
bob.cardFocus.pad:Focus(card.voters:RowForIndex(1))
local voterHints = bob.cardFocus.pad:HintsText()
check(
	"card_hints_one_label_per_button: voter-table focus shows one Vote label",
	select(2, voterHints:gsub("Vote", "")) == 1 and voterHints:find("Release rows", 1, true) == nil
)
-- Client Escape hides the shown UISpecialFrames proxy; its OnHide releases card focus.
bob.cardFocus.escapeProxy:Hide()
check(
	"escape_proxy_releases_card_focus: Escape releases focus without hiding the card",
	bob.cardFocus.held == false
		and not bob.cardFocus.pad:IsListening()
		and card:IsShown()
		and bob.cardFocus.escapeProxy:IsShown() == false
)
card.scripts.OnMouseDown(card)
check("PAD3 on vote overlay never throws", bob.cardFocus.pad:Press("PAD3") == true)
check(
	"PAD2 releases focus without hiding vote overlay",
	bob.cardFocus.pad:Press("PAD2") == true
		and bob.cardFocus.held == false
		and not bob.cardFocus.pad:IsListening()
		and bob.cardFocus.escapeProxy:IsShown() == false
		and card:IsShown()
)
S.inputStyle = nil
-- Disabled Need tier on Warrior host remains focusable in PadNav and prints reason on PAD1.
do
	local hostNs = world.as("Me")
	local hFrame = hostNs.cardView.frame
	local printed = {}
	local oldPrint = _G.print
	_G.print = function(msg)
		printed[#printed + 1] = tostring(msg)
	end
	S.inputStyle = 1
	hFrame.scripts.OnMouseDown(hFrame)
	hostNs.cardFocus.pad:Focus(hFrame.need)
	check("disabled Need is focusable by PadNav", hostNs.cardFocus.pad:Current() == hFrame.need)
	hostNs.cardFocus.pad:Press("PAD1")
	_G.print = oldPrint
	check(
		"PAD1 on disabled Need prints class reason and declares nothing",
		hostNs.draw.current.pendingTier == nil and #printed > 0 and printed[#printed]:find("Needs Mage", 1, true) ~= nil
	)
	hostNs.cardFocus.pad:Press("PAD2")
	S.inputStyle = nil
end
bob = world.as("Bob")
card = bob.cardView.frame
card.greed:Click()
check("Greed click submits Greed", bob.draw.current.pendingTier == "G")
world.flush()
world.advance(1)
bob = world.as("Bob")
card = bob.cardView.frame
check("ACK confirms Greed on the voter", bob.draw.current.myTier == "G")
check(
	"chosen tier shows the checkmark and the others lock",
	card.greed.check:IsShown()
		and card.greed.selected == true
		and card.need.selected == false
		and card.need.check:IsShown() == false
		and card.need.enabled == false
		and card.need.art.alpha == 0.4
		and card.need.ring.alpha == 0.4
)
check("the vote reaches the host's tally", world.as("Me").draw.current.tally["Bob-Realm"].tier == "G")

-- The vote appears on every card in place, rows keep positions, and no winner shows early.
do
	local catNs = world.as("Cat")
	local catCard = catNs.cardView.frame
	local items = catCard.voters.items
	local first = catCard.voters:RowForIndex(1)
	check(
		"Bob's vote rebinds his frozen row on Cat's card without moving rows",
		#items == 3
			and items[1].name == "Bob-Realm"
			and first.voteText.text == "Greed"
			and catCard.status.text == '"mages only"'
	)
	check("Bob's own card names his declaration", card.status.text == "You voted Greed")
	-- Row tooltip carries the full facts and counter (mouse and focus share onHot).
	first.onHot(first, true)
	check(
		"row tooltip shows spec, professions and Need counter",
		GameTooltip.lines[2] == "Spec: unknown"
			and GameTooltip.lines[3] == "Professions: None"
			and GameTooltip.lines[4] == "Need counter: 0"
	)
	first.onHot(first, false)
end

local cat = world.as("Cat")
local catCard = cat.cardView.frame
catCard.roll:Click()
check("Roll click submits Roll", cat.draw.current.pendingTier == "R")
world.flush()
cat = world.as("Cat")
catCard = cat.cardView.frame
check("ACK confirms Roll on Cat", cat.draw.current.myTier == "R")

-- A leaver keeps his row; the vote cell reads Leaver.
do
	local catNs = world.as("Cat")
	local d = catNs.draw.current
	catNs.voters.markLeaver(d.roster, "Cat-Realm")
	catNs.cardView.refresh()
	local row = catNs.cardView.frame.voters:RowForIndex(2)
	check(
		"leaver row stays in place reading Leaver",
		#catNs.cardView.frame.voters.items == 3 and row.nameText.text == "Cat" and row.voteText.text == "Leaver"
	)
	catNs.voters.rowFor(d.roster, "Cat-Realm").flag = nil
	catNs.cardView.refresh()
end

-- Pass declares Pass and locks like any tier; unanimity then auto-seals at once.
host = world.as("Me")
local hc = host.cardView.frame
hc.pass:Click()
check("Pass declares and locks", host.draw.current.myTier == "X" and hc.pass.selected == true)
world.flush()
world.advance(2)
check(
	"unanimity auto-seals and hides the card everywhere",
	world.as("Me").draw.current == nil and world.as("Bob").draw.current == nil
)
check("seal announced the winner", S.announced[#S.announced].text:find("wins", 1, true) ~= nil)

-- Urgency, act-now swell, throttling, tweened drawer, and 0.25 combat muting on a fresh draw.
host = world.as("Me")
host.queue.add(assert(host.lootintake.stage(SWORD, { specs = {}, professions = {} }, "")))
host.drawhost.startQueue()
world.flush()
world.advance(1)
world.advance(51)
bob = world.as("Bob")
card = bob.cardView.frame
check(
	"urgent timer shifts bad color with no veil swell",
	card.timerText.colour[1] == bob.UIStyle.T.bad[1]
		and card.timerText.text:find("^%d+s$") ~= nil
		and card.bar.actGlow == nil
)
local writes, setText = 0, card.status.SetText
card.status.SetText = function(self, text)
	writes = writes + 1
	setText(self, text)
end
for _ = 1, 20 do
	S.clock = S.clock + 0.1
	card.scripts.OnUpdate(card, 0.1)
end
card.status.SetText = setText
check("status updates at most twice a second", writes <= 5 and writes >= 3)
bob.draw.current.phase, bob.draw.current.remaining = "open", bob.draw.current.duration / 2
bob.cardView.paintStatus()
check(
	"timer bar tracks remaining fraction with visible fill-edge spark",
	card.bar ~= nil and card.timerText.text ~= nil and card.bar.spark ~= nil and card.bar.spark:IsShown()
)

-- With no note the name centres in its inset; a second line moves it to the top, clearing returns it.
do
	local d, name, clears = bob.draw.current, card.itemName, 0
	local function centred()
		return #name.points == 1 and name.points[1][1] == "LEFT" and name.justifyV == "MIDDLE"
	end
	check("no note centres the name", d.note == "" and card.status.text == "" and centred())
	d.myTier = "N"
	bob.cardView.paintStatus()
	check(
		"a second line moves the name to the top",
		card.status.text == "You voted Need" and name.points[1][1] == "TOPLEFT" and name.justifyV == "TOP"
	)
	local clear = name.ClearAllPoints
	name.ClearAllPoints = function(self)
		clears = clears + 1
		clear(self)
	end
	bob.cardView.paintStatus()
	check("an unchanged line does not re-anchor", clears == 0)
	d.myTier = nil
	bob.cardView.paintStatus()
	check("clearing the line centres the name again", clears == 1 and centred())
	name.ClearAllPoints = clear
end

-- check: long_note_stays_in_name_box
-- A maximum-length (42-char) note in wide glyphs ellipsises inside the 310-wide name box.
do
	local d, f = bob.draw.current, bob.cardView.frame
	d.myTier = nil
	d.note = string.rep("W", 42)
	f.status.glyphWidth = 10
	bob.cardView.paintStatus()
	check(
		"long_note_stays_in_name_box: 42-char wide note ends in ellipsis within the box width",
		f.status.text:sub(-3) == "..." and f.status:GetStringWidth() <= 310 and #f.status.text < 44
	)
	f.status.glyphWidth = nil
	d.note = ""
	bob.cardView.paintStatus()
end

-- Combat cancels the open draw and hides the card; leaving combat auto-restarts it.
ns = world.as("Me")
ns.UIStyle.reduceMotion = true
S.combatNames = { Me = true }
world.fire("Me", "PLAYER_REGEN_DISABLED")
world.advance(1)
check("combat cancels and hides the card", ns.draw.current == nil and not ns.cardView.frame:IsShown())
S.combatNames = {}
world.fire("Me", "PLAYER_REGEN_ENABLED")
world.advance(1)
check(
	"leaving combat auto-restarts the requeued head at a fresh 60s",
	ns.draw.current ~= nil and ns.draw.current.duration == 60 and ns.queue.runState() == "RUNNING"
)
world.flush()
world.advance(1)
check("restart reshows the card", ns.cardView.frame:IsShown())
ns.UIStyle.reduceMotion = false

-- Collapse keeps voting usable; resize and collapse obey the combat lock.
do
	local b = world.as("Bob")
	local f = b.cardView.frame
	local save = b.settings.windowSave("card")
	local expandedH = f:GetHeight()
	check("expanded card shows table, slider and grip", f.voters:IsShown() and f.rowsSlider:IsShown())
	b.cardView.setCollapsed(true)
	check(
		"collapse hides table and Rows control, keeps tiers usable",
		save.collapsed == true
			and not f.voters:IsShown()
			and not f.rowsSlider:IsShown()
			and f:GetHeight() < expandedH
			and f.need.enabled
	)
	S.combat = true
	check(
		"collapse and resize refuse in combat without saving",
		b.cardView.setCollapsed(false) == false
			and b.cardView.setVisibleRows(12) == false
			and save.collapsed == true
			and save.visibleRows == nil
	)
	S.combat = false
	b.cardView.setCollapsed(false)
	check("expanding restores the table", save.collapsed == false and f.voters:IsShown())
end

-- check: live_card_visible_rows_persist
-- Visible rows persist in the card save, snap to the Rows choices, and the same
-- saved value drives the slider label and table height after a simulated reload
-- (the save table is rewritten and the view re-reads it).
do
	bob = world.as("Bob")
	card = bob.cardView.frame
	local save = bob.settings.windowSave("card")
	check(
		"live_card_visible_rows_persist: card is the 560-wide live card with a voters table",
		card:GetWidth() == 560 and card.voters ~= nil and card.votersToggle ~= nil and card.rowsSlider ~= nil
	)
	bob.cardView.setVisibleRows(8)
	check(
		"live_card_visible_rows_persist: setting 8 rows writes the save, slider and table height",
		save.visibleRows == 8 and card.rowsSlider.valueText.text == "8" and card.voters:GetHeight() == 8 * 26 + 4
	)
	-- Simulated reload: only the saved value survives; the view must read it back.
	save.visibleRows = 5
	bob.cardView.refresh()
	check(
		"live_card_visible_rows_persist: saved 5 rows survive a reload read-back",
		bob.cardView.visibleRows() == 5
			and card.rowsSlider.valueText.text == "5"
			and card.voters:GetHeight() == 5 * 26 + 4
	)
	bob.cardView.setVisibleRows(99)
	check("live_card_visible_rows_persist: rows clamp to the 40 maximum", save.visibleRows == 40)
	bob.cardView.setVisibleRows(1)
	check("live_card_visible_rows_persist: rows clamp to the 3 minimum", save.visibleRows == 3)
	bob.cardView.setVisibleRows(6)
	check("live_card_visible_rows_persist: rows snap to the nearest Rows choice", save.visibleRows == 5)
	-- The 60%-of-screen clamp bounds the effective count on a short screen.
	UIParent.GetHeight = function()
		return 400
	end
	check(
		"live_card_visible_rows_persist: visible rows clamp to 60 percent of screen height",
		bob.cardView.maxVisibleRows() == 3
	)
	-- The displayed card obeys the same clamp on a short screen: with 40 rows saved
	-- and a 600-unit screen, the card height and voters table stay within 60% of it.
	UIParent.GetHeight = function()
		return 600
	end
	bob.cardView.setVisibleRows(40)
	bob.cardView.layout()
	check(
		"live_card_visible_rows_persist: displayed card height respects the 60 percent clamp",
		save.visibleRows == 40 and card:GetHeight() <= 360 and card.voters:GetHeight() == 6 * 26 + 4
	)
	UIParent.GetHeight = nil
	bob.cardView.layout()
	-- Mouse grip drags the same persisted count (52px down = two 26-unit row steps).
	bob.cardView.setVisibleRows(3)
	S.cursorY = 500
	card.grip.scripts.OnMouseDown(card.grip)
	S.cursorY = 448
	card.grip.scripts.OnUpdate(card.grip, 0)
	card.grip.scripts.OnMouseUp(card.grip)
	check("live_card_visible_rows_persist: mouse grip resizes rows into the same save", save.visibleRows == 5)
	-- check: live_card_stays_clamped_after_growth
	-- At a low saved anchor with grown rows, layout must pull the card (grip included)
	-- back on screen instead of leaving its bottom off-canvas.
	UIParent.height = 600
	bob.cardView.setVisibleRows(8)
	card:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -102, -400)
	bob.cardView.layout()
	check(
		"grown card stays clamped on screen including grip",
		card:GetBottom() >= 0 and card.grip:GetBottom() >= 0,
		tostring(card:GetBottom())
	)
	UIParent.height = nil
end

-- The live card carries no strip parts: no dock, drawer, banner, compass, title or close.
local hostFrame = ns.cardView.frame
check(
	"live card carries no strip parts",
	hostFrame.title == nil
		and hostFrame.close == nil
		and hostFrame.drawer == nil
		and hostFrame.banner == nil
		and hostFrame.tallyToggle == nil
		and hostFrame.compass == nil
		and hostFrame.tab == nil
		and hostFrame.tiers.X == hostFrame.pass
		and hostFrame.tiers.N == hostFrame.need
)

-- The socket rim follows hover: quality border at rest.
hostFrame.iconHit:GetScript("OnEnter")(hostFrame.iconHit)
check("icon rim shows on hover", hostFrame.iconRim:GetAlpha() > 0.5)
hostFrame.iconHit:GetScript("OnLeave")(hostFrame.iconHit)
check("icon rim resets to zero", hostFrame.iconRim:GetAlpha() == 0)

bob = world.as("Bob")
bob.minimapButton.init()
check("minimap button parents to Minimap", bob.minimapButton.frame:GetParent() == Minimap)
S.cursorX, S.cursorY = (S.cursorX or 0) + 10, (S.cursorY or 0) + 10
bob.minimapButton.frame.scripts.OnEnter(bob.minimapButton.frame)
check("minimap button tooltip anchors below top edge", GameTooltip.anchor == "ANCHOR_BOTTOMLEFT")
bob.minimapButton.frame.scripts.OnLeave(bob.minimapButton.frame)

print = S.realPrint
io.write("test_cards ok\n")
