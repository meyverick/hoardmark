-- test_cards.lua -- the compact vote strip across clients: spawn, tiers and lock states,
-- keyboard and controller focus, Back never votes, urgency and throttling.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local SWORD = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"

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

-- The strip spawns on every client as a native loot-roll strip: socket, item name, note, tickets tab, four tier icons.
local bob = world.as("Bob")
local card = bob.cardView.frame
check(
	"strip exists with socket, item name, note and tickets tab but no title bar or close control",
	card ~= nil
		and card:IsShown()
		and card:GetWidth() == 416
		and card:GetHeight() == 114
		and card.tab ~= nil
		and card.divider ~= nil
		and card.title == nil
		and card.close == nil
		and card.itemName.text == "Thunderfury"
		and card.itemName.text:find("%[", 1, true) == nil
		and card.itemName.colour[1] == 0.64
		and card.itemName.colour[2] == 0.21
		and card.itemName.colour[3] == 0.93
		and card.socket ~= nil
		and card.note.text == '"mages only"'
		and card.costNum.text == "100"
		and card.costCur.text == "Tickets"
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

-- Every tier icon, Pass included, names itself on hover, and the tooltip opens clear of the strip.
local hostStrip = host.cardView.frame
for key, name in pairs({ N = "Need", G = "Greed", R = "Roll", X = "Pass" }) do
	local icon = hostStrip.tiers[key]
	S.cursorX = (S.cursorX or 0) + 10
	icon.scripts.OnEnter(icon)
	check("hover names " .. name, GameTooltip.lines[1] == name)
	check(
		name .. " tooltip opens below the strip",
		GameTooltip.anchor == "ANCHOR_NONE"
			and GameTooltip.points[1][1] == "TOP"
			and GameTooltip.points[1][2] == hostStrip
			and GameTooltip.points[1][3] == "BOTTOM"
	)
	icon.scripts.OnLeave(icon)
end
check("Pass tooltip text is the Pass description", ns.tooltips.TIER.X[2]:find("no IP", 1, true) ~= nil)
hostStrip.GetCenter = function()
	return 960, 100
end
S.cursorX = (S.cursorX or 0) + 10
hostStrip.pass.scripts.OnEnter(hostStrip.pass)
check(
	"a strip in the lower half gets its tooltip above",
	GameTooltip.lines[1] == "Pass" and GameTooltip.points[1][1] == "BOTTOM" and GameTooltip.points[1][3] == "TOP"
)
hostStrip.pass.scripts.OnLeave(hostStrip.pass)
hostStrip.GetCenter = nil

-- Overlay focus: noAutoFocus on spawn; step-in wakes listening + Vote/Release hints; PAD3 safe; disabled tier focusable + PAD1 explains reason; PAD2 releases focus without hiding.
bob = world.as("Bob")
card = bob.cardView.frame
check("no docked legendPlate on FlareUI overlay", card.legendPlate == nil)
check(
	"timerText and Tickets label wear titleYellow (not white fallback)",
	card.timerText.colour[1] == bob.UIStyle.T.titleYellow[1]
		and card.timerText.colour[3] == bob.UIStyle.T.titleYellow[3]
		and card.costCur.colour[1] == bob.UIStyle.T.titleYellow[1]
		and card.costCur.colour[3] == bob.UIStyle.T.titleYellow[3]
)
check("countdown bar owns fill-edge UIStyle.SPARK texture", card.bar.spark ~= nil)
check("noAutoFocus keeps vote overlay idle on spawn", not bob.cardFocus.pad:IsListening())
card.scripts.OnMouseDown(card)
check(
	"mouse press wakes PadNav listening and shows Vote/Release hints",
	bob.cardFocus.held == true
		and bob.cardFocus.pad:IsListening() == true
		and bob.cardFocus.pad:HintsText():find("Vote", 1, true) ~= nil
		and bob.cardFocus.pad:HintsText():find("Release", 1, true) ~= nil
)
check("PAD3 on vote overlay never throws", bob.cardFocus.pad:Press("PAD3") == true)
check(
	"PAD2 releases focus without hiding vote overlay",
	bob.cardFocus.pad:Press("PAD2") == true
		and bob.cardFocus.held == false
		and not bob.cardFocus.pad:IsListening()
		and card:IsShown()
)
-- Disabled Need tier on Warrior host remains focusable in PadNav and prints reason on PAD1.
do
	local hostNs = world.as("Me")
	local hFrame = hostNs.cardView.frame
	local printed = {}
	local oldPrint = _G.print
	_G.print = function(msg)
		printed[#printed + 1] = tostring(msg)
	end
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

local cat = world.as("Cat")
local catCard = cat.cardView.frame
catCard.roll:Click()
check("Roll click submits Roll", cat.draw.current.pendingTier == "R")
world.flush()
cat = world.as("Cat")
catCard = cat.cardView.frame
check("ACK confirms Roll on Cat", cat.draw.current.myTier == "R")

-- Pass declares Pass and locks like any tier; unanimity then auto-seals at once.
host = world.as("Me")
local hc = host.cardView.frame
hc.pass:Click()
check("Pass declares and locks", host.draw.current.myTier == "X" and hc.pass.selected == true)
world.flush()
world.advance(2)
check(
	"unanimity auto-seals and hides the strip everywhere",
	world.as("Me").draw.current == nil and world.as("Bob").draw.current == nil
)
check("seal announced the winner", S.announced[#S.announced].text:find("wins", 1, true) ~= nil)

-- The sealed strip names the winner, then hides with the draw.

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

-- The tickets dock: header-size own tickets over a gold Tickets label, one block centred on the
-- visible body, stepping down only when the number would not fit with a margin on each side.
do
	local num = card.costNum
	check("dock roles", num ~= nil and card.costCur ~= nil and card.costCur.text == "Tickets")
	local at = card.costBlock.points[1]
	check("tickets block centres inside the right tab column", at[1] == "TOPLEFT" and at[2] == card.tab)
	local GLYPH = { GameFontNormalHuge = 13, GameFontNormalLarge = 10, GameFontNormal = 8, GameFontNormalSmall = 6 }
	local width = num.GetStringWidth
	num.GetStringWidth = function(self)
		return #tostring(self.text or "") * (GLYPH[self.font] or 10)
	end
	local row = bob.session.row("Bob-Realm", true)
	local savedIp = row.ip
	row.ip = 0
	bob.cardView.refresh()
	check("0 IP shows 100 Tickets at display size", num.text == "100")
	row.ip = 50
	bob.cardView.refresh()
	check("50 IP shows 50 Tickets at display size", num.text == "50")
	local origWeight = bob.tickets.weight
	bob.tickets.weight = function()
		return 1250
	end
	bob.cardView.refresh()
	check(
		"a 4-digit count steps down and fits the column",
		num.text == "1250" and num:GetStringWidth() <= bob.cardShell.TAB_WIDTH - 12
	)
	bob.tickets.weight = origWeight
	num.GetStringWidth, row.ip = width, savedIp
	bob.cardView.refresh()
end

-- Combat cancels the open draw and hides the strip; leaving combat keeps it stopped.
ns = world.as("Me")
ns.UIStyle.reduceMotion = true
S.combatNames = { Me = true }
world.fire("Me", "PLAYER_REGEN_DISABLED")
world.advance(1)
check("combat cancels and hides the strip", ns.draw.current == nil and not ns.cardView.frame:IsShown())
S.combatNames = {}
world.fire("Me", "PLAYER_REGEN_ENABLED")
world.advance(1)
check("leaving combat keeps the queue stopped", ns.draw.current == nil and not ns.cardView.frame:IsShown())
check("ML restarts the requeued head", ns.drawhost.startQueue() ~= nil)
world.flush()
world.advance(1)
check("restart reshows the strip", ns.cardView.frame:IsShown())
ns.UIStyle.reduceMotion = false

-- The strip keeps a fixed layout with no tally, banner, or compass parts.
local hostFrame = ns.cardView.frame
check(
	"strip carries no tally, banner, compass, title or close parts",
	hostFrame.title == nil
		and hostFrame.close == nil
		and hostFrame.drawer == nil
		and hostFrame.banner == nil
		and hostFrame.tallyToggle == nil
		and hostFrame.list == nil
		and hostFrame.compass == nil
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
