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
ns.queue.add(
	assert(ns.lootintake.stage(SWORD, { specs = { "Mage:All", "Priest:All" }, professions = {} }, "mages and priests"))
)
assert(ns.drawhost.startQueue())
world.flush()
world.advance(1)

-- The strip spawns on every client as a native loot-roll strip: socket, item name, note, cost tab, five tier icons.
local bob = world.as("Bob")
local card = bob.cardView.frame
check(
	"strip exists with socket, item name, note and cost tab but no title bar or close control",
	card ~= nil
		and card:IsShown()
		and card.template == "DefaultDialogPanelTemplate"
		and card.title == nil
		and card.close == nil
		and card.itemName.text == "Thunderfury"
		and card.itemName.text:find("%[", 1, true) == nil
		and card.itemName.colour[1] == 0.64
		and card.itemName.colour[2] == 0.21
		and card.itemName.colour[3] == 0.93
		and card.socket ~= nil
		and card.note.text == '"mages and priests"'
		and card.costNum.text == tostring(world.as("Me").draw.current.cost)
		and card.costCur.text == "IP"
)
check("a note keeps the name at the top of its inset", card.itemName.points[1][1] == "TOPLEFT")
check(
	"the note sits below the name with a clear gap",
	card.status.points[1][1] == "TOPLEFT" and card.status.points[1][5] <= -42
)
check(
	"strip registers for Escape and counts down in the timer row",
	(function()
		for _, n in ipairs(_G.UISpecialFrames) do
			if n == "HoardmarkVoteCard" then
				return card.timerText.text:find("^%d+s$") ~= nil
			end
		end
		return false
	end)()
)
check(
	"Specs/Need/Roll enabled; Profession disabled",
	card.specs.enabled and card.need.enabled and card.roll.enabled and not card.profession.enabled
)
S.cursorX = (S.cursorX or 0) + 10
card.profession.scripts.OnEnter(card.profession)
check("disabled tier tooltip names missing tag", GameTooltip.lines[3]:find("no profession tag", 1, true) ~= nil)
card.profession.scripts.OnLeave(card.profession)
local host = world.as("Me")
check("warrior excluded from Specs", host.cardView.frame.specs.enabled == false)
S.cursorX = (S.cursorX or 0) + 10
host.cardView.frame.specs.scripts.OnEnter(host.cardView.frame.specs)
check("Specs tooltip names classes", GameTooltip.lines[3]:find("Mage:All", 1, true) ~= nil)
host.cardView.frame.specs.scripts.OnLeave(host.cardView.frame.specs)

-- Every tier icon, Pass included, names itself on hover, and the tooltip opens clear of the strip.
local hostStrip = host.cardView.frame
for key, name in pairs({ N = "Need", S = "Specs", P = "Profession", R = "Roll", X = "Pass" }) do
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

-- Strip focus: no number hotkeys, D-pad/stick glide the tier row, PAD1 votes.
bob = world.as("Bob")
card = bob.cardView.frame
check("legend names Step in before focus", bob.cardFocus.legendEntries()[1].verb == "Step in")
check("mouse player sees no legend before stepping in", card.legend:IsShown() == false)
check("legend plate hides with the legend", card.legendPlate ~= nil and card.legendPlate:IsShown() == false)
check("pad and keyboard uncaptured on spawn", not card.padEnabled and not card.keyboardEnabled)
card.scripts.OnKeyDown(card, "1")
check("keys 1-4 do nothing", bob.draw.current.myTier == nil)
card.scripts.OnMouseDown(card)
local bLeg = bob.cardFocus.legendEntries()
check(
	"mouse press steps in and updates legend",
	bob.cardFocus.held
		and card.padEnabled
		and card.keyboardEnabled
		and bLeg[1].verb == "Vote"
		and bLeg[2].verb == "Release"
)
check("step-in defaults focus to Need", bob.cardFocus.fm:Current() == card.need)
card.scripts.OnGamePadButtonDown(card, "PADDRIGHT")
check(
	"PADDRIGHT aims Specs without voting",
	bob.cardFocus.fm:Current() == card.specs and bob.draw.current.myTier == nil
)
card.scripts.OnGamePadButtonDown(card, "PADDDOWN")
check("PADDDOWN walks the grid to Roll", bob.cardFocus.fm:Current() == card.roll)
card.scripts.OnGamePadButtonDown(card, "PADDDOWN")
check("PADDDOWN again reaches Pass", bob.cardFocus.fm:Current() == card.pass)
card.scripts.OnGamePadButtonDown(card, "PADDUP")
card.scripts.OnGamePadButtonDown(card, "PADDUP")
check("PADDUP twice returns to Specs", bob.cardFocus.fm:Current() == card.specs)
card.scripts.OnGamePadButtonDown(card, "PADDLEFT")
check("PADDLEFT aims Need", bob.cardFocus.fm:Current() == card.need)
card.scripts.OnGamePadButtonDown(card, "PADDDOWN")
check("PADDDOWN from Need reaches Profession", bob.cardFocus.fm:Current() == card.profession)
card.scripts.OnGamePadButtonDown(card, "PADDDOWN")
check("PADDDOWN from Profession reaches Pass", bob.cardFocus.fm:Current() == card.pass)
card.scripts.OnGamePadButtonDown(card, "PADDUP")
check("PADDUP returns to the last column", bob.cardFocus.fm:Current() == card.profession)
card.scripts.OnGamePadButtonDown(card, "PADDUP")
check("PADDUP again returns to Need", bob.cardFocus.fm:Current() == card.need)
card.scripts.OnGamePadButtonDown(card, "PADDRIGHT")
check("PADDRIGHT aims Specs again", bob.cardFocus.fm:Current() == card.specs)
card.scripts.OnGamePadStick(card, "LEFT", 0.9, 0.0)
check("thumbstick right aims Specs", bob.cardFocus.fm:Current() == card.specs)
S.combat = true
card.scripts.OnGamePadButtonDown(card, "PAD1")
check("confirm never votes in combat", bob.draw.current.myTier == nil)
S.combat = false
bob.UIStyle.SetInputMode("mouse")
card.scripts.OnGamePadButtonDown(card, "PAD1")
check("PAD1 votes Specs and consumes input", bob.draw.current.myTier == "S" and card.propagate == false)
check(
	"chosen tier shows the checkmark and the others lock",
	card.specs.check:IsShown()
		and card.specs.selected == true
		and card.need.selected == false
		and card.need.check:IsShown() == false
		and card.need.enabled == false
		and card.need.art.alpha == 0.4
)
world.flush()
world.advance(1)
check("the vote reaches the host's tally", world.as("Me").draw.current.tally["Bob-Realm"].tier == "S")

-- Back never votes: it only releases focus and leaves the card on screen.
local cat = world.as("Cat")
local catCard = cat.cardView.frame
S.padDevice = 0
cat.UIStyle.SetInputMode("pad")
check("pad legend names PADRTRIGGER step-in", cat.cardFocus.legendEntries()[1].button == "PADRTRIGGER")
catCard.scripts.OnMouseDown(catCard)
check("virtual click steps in", cat.cardFocus.held == true)
check("pad mode shows the legend below the strip", catCard.legend:IsShown() == true)
check(
	"legend plate shows exactly when the legend shows",
	catCard.legendPlate ~= nil
		and catCard.legendPlate:IsShown() == true
		and catCard.legendPlate:GetWidth() == ns.cardShell.WIDTH
)
check(
	"stepping in shows the Need tooltip clear of the strip",
	GameTooltip.lines[1] == "Need" and GameTooltip.anchor == "ANCHOR_NONE" and GameTooltip.points[1][1] == "TOP"
)
catCard.scripts.OnGamePadButtonDown(catCard, "PADDDOWN")
check("a disabled tier can be focused to read its tooltip", cat.cardFocus.fm:Current() == catCard.profession)
check(
	"controller focus shows the Profession tooltip with its reason",
	GameTooltip.lines[1] == "Profession" and GameTooltip.lines[3]:find("no profession tag", 1, true) ~= nil
)
catCard.scripts.OnGamePadButtonDown(catCard, "PADDRIGHT")
catCard.scripts.OnGamePadButtonDown(catCard, "PADDDOWN")
check(
	"controller focus on Pass shows the Pass tooltip below the strip",
	cat.cardFocus.fm:Current() == catCard.pass
		and GameTooltip.lines[1] == "Pass"
		and GameTooltip.points[1][3] == "BOTTOM"
)
catCard.scripts.OnGamePadButtonDown(catCard, "PADDUP")
catCard.scripts.OnGamePadButtonDown(catCard, "PADDLEFT")
check("back on Profession for the confirm check", cat.cardFocus.fm:Current() == catCard.profession)
local said, realSay = nil, cat.print
cat.print = function(text)
	said = text
end
catCard.scripts.OnGamePadButtonDown(catCard, "PAD1")
cat.print = realSay
check(
	"confirming a disabled tier explains why and declares nothing",
	said ~= nil and said:find("no profession tag", 1, true) ~= nil and cat.draw.current.myTier == nil
)
catCard.scripts.OnGamePadButtonDown(catCard, "PADDUP")
check("up returns to Need", cat.cardFocus.fm:Current() == catCard.need)
catCard.scripts.OnGamePadButtonDown(catCard, "PAD2")
world.advance(0.5)
check(
	"Back releases focus without voting and leaves the strip up",
	not cat.cardFocus.held and not cat.draw.current.myTier and catCard:IsShown()
)
cat.cardView.show()
catCard.scripts.OnMouseDown(catCard)
catCard.scripts.OnGamePadButtonDown(catCard, "PADDRIGHT")
local le = cat.cardFocus.legendEntries()
local hasFilterTally = false
for _, e in ipairs(le) do
	if e.verb == "Filter" or e.verb == "Tally" then
		hasFilterTally = true
	end
end
check(
	"legend names Vote and Back, never Filter or Tally",
	not cat.draw.current.myTier and le[1].verb == "Vote" and le[2].verb == "Back" and not hasFilterTally
)
catCard.scripts.OnGamePadButtonDown(catCard, "PAD1")
check("focus plus confirm votes focused tier", cat.draw.current.myTier == "S")
catCard.scripts.OnKeyDown(catCard, "ESCAPE")
world.advance(0.5)
check("Escape releases focus too", cat.cardFocus.held == false and catCard:IsShown())
cat.cardView.show()
catCard.scripts.OnMouseDown(catCard)
cat.UIStyle.SetInputMode("mouse")
S.padDevice = nil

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
local sparkX = card.bar.spark.points[#card.bar.spark.points][4]
check("spark tracks fill while open", card.bar.spark:IsShown() and sparkX == card.bar:GetWidth() / 2)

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

-- The IP dock: header-size cost over a gold IP label, one block centred on the visible body, the
-- cost stepping down only when it would not fit with a margin on each side.
do
	local d, num, dock = bob.draw.current, card.costNum, bob.cardShell
	check("dock roles", num.role == "display" and card.costCur.role == "body" and card.costCur.key == "voice")
	local at = card.costBlock.points[1]
	check(
		"cost block centres on the visible body",
		at[1] == "CENTER" and at[2] == card.tab and at[4] == dock.TAB_BODY_CENTER and dock.TAB_BODY_CENTER > 0
	)
	local GLYPH = { GameFontNormalHuge = 13, GameFontNormalLarge = 10, GameFontNormal = 8, GameFontNormalSmall = 6 }
	local width, cost = num.GetStringWidth, d.cost
	num.GetStringWidth = function(self)
		return #tostring(self.text or "") * GLYPH[self.font]
	end
	d.cost = 5
	bob.cardView.refresh()
	check("a 5 IP cost keeps header size", num.text == "5" and num.role == "display")
	d.cost = 1250
	bob.cardView.refresh()
	check(
		"a 1250 IP cost steps down and fits the body",
		num.text == "1250" and num.role ~= "display" and num:GetStringWidth() <= dock.TAB_BODY_WIDTH - 12
	)
	num.GetStringWidth, d.cost = width, cost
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

-- The socket rim follows the eased hover value: quality border only at rest.
local savedReduce = ns.UIStyle.reduceMotion
ns.UIStyle.reduceMotion = true
check("icon rim rests at zero", hostFrame.iconRim:GetAlpha() == 0)
hostFrame.iconHit:SetHot(true)
check("icon rim eases to the hover edge", hostFrame.iconRim:GetAlpha() == ns.UIStyle.DRAWN.buttonEdgeHover)
hostFrame.iconHit:SetHot(false)
check("icon rim eases back to zero", hostFrame.iconRim:GetAlpha() == 0)
ns.UIStyle.reduceMotion = savedReduce

-- No Filter or Tally binds remain; the legend is Vote, Back, and Move.
bob = world.as("Bob")
bob.cardView.frame.scripts.OnMouseDown(bob.cardView.frame)
local verbs = {}
for _, e in ipairs(bob.cardFocus.legendEntries()) do
	verbs[e.verb or false] = true
end
check("legend drops Filter and Tally", verbs.Vote and verbs.Back and not verbs.Filter and not verbs.Tally)
bob.minimapButton.init()
S.cursorX, S.cursorY = (S.cursorX or 0) + 10, (S.cursorY or 0) + 10
bob.minimapButton.frame.scripts.OnEnter(bob.minimapButton.frame)
check("beacon tooltip anchors below top edge", GameTooltip.anchor == "ANCHOR_BOTTOMLEFT")
bob.minimapButton.frame.scripts.OnLeave(bob.minimapButton.frame)

print = S.realPrint
io.write("test_cards ok\n")
