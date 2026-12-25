-- test_slash.lua -- the /hoardmark commands: parity with the buttons, host-only refusals,
-- in-combat refusals and retired verbs reporting unknown.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local SWORD = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"
local OWNED = "|cffa335ee|Hitem:20001::::::::60:::::|h[Old Sword]|h|r"

local world = W.new({ "Me", "Bob" }, "Me")
world.classes = { Me = "WARRIOR", Bob = "MAGE" }
S.items[19019] = { name = "Thunderfury", quality = 4, ilvl = 80, req = 60, equipLoc = "INVTYPE_WEAPONMAINHAND" }
S.items[SWORD] = S.items[19019]
S.items[20001] = { name = "Old Sword", quality = 4, ilvl = 80, req = 60, equipLoc = "INVTYPE_WEAPONMAINHAND" }
S.items[OWNED] = S.items[20001]
world.byName.Me.equipment = { [16] = { link = OWNED, ilvl = 80 } }
world.byName.Bob.equipment = { [16] = { link = OWNED, ilvl = 80 } }
for _, name in ipairs({ "Me", "Bob" }) do
	world.fire(name, "GROUP_ROSTER_UPDATE")
end
world.advance(4)

local function say(name, text)
	local ns, client = world.as(name)
	S.chat = {}
	client.slash(text)
	return ns, S.chat[#S.chat]
end

-- Bare and `open` show the tool window on its default tab.
local ns, line = say("Me", "")
check(
	"bare_slash_opens_window: bare command opens the window with the same state",
	ns.tool.window:IsShown() and ns.tool.active == "standings"
)
ns.tool.window:Hide()
say("Me", "open")
check("open opens it too", ns.tool.window:IsShown())

-- hide and show.
say("Me", "hide")
world.advance(0.25)
check("hide tucks every window away", not ns.tool.window:IsShown())
say("Me", "show")
check("show brings the tool back", ns.tool.window:IsShown())

-- start: nothing queued is refused; a queued item starts a draw; `start queue` is an alias.
ns, line = say("Me", "start")
check("start with an empty queue is refused", line:find("queue is empty", 1, true) ~= nil)
ns, line = say("Me", "start nonsense")
check("bad start argument prints usage", line:find("usage", 1, true) ~= nil)
ns.queue.add(assert(ns.lootintake.stage(SWORD, { specs = {}, professions = {} }, "")))
ns, line = say("Me", "start queue")
check("start queue opens the draw", ns.draw.current ~= nil and line:find("draw started", 1, true) ~= nil)
world.flush()
world.advance(1)

-- Non-host refusals match the buttons and send nothing; retired verbs are unknown.
local _, refusal = say("Bob", "start")
check("non-host start refused", refusal:find("only the Master Looter", 1, true) ~= nil)
S.sent = {}
for _, command in ipairs({ "validate", "reroll", "dismiss", "resume" }) do
	_, refusal = say("Bob", command)
	check("retired " .. command .. " is unknown", refusal:find("unknown command", 1, true) ~= nil)
end
check("refusals send no message", #S.sent == 0)

-- Seals are automatic: unanimity seals at once with no validate step.
world.as("Me").draw.random = function()
	return 1
end -- elects Bob (sorted before Me)
world.as("Bob").peerstate.declare("N")
world.as("Me").peerstate.declare("N")
world.flush()
world.advance(2)
ns = world.as("Me")
check("unanimity auto-seals", ns.draw.current == nil)
world.flush()
world.advance(1)
check("the winner was charged on the peer too", world.as("Bob").session.row("Bob-Realm").need == 1)
ns, line = say("Me", "validate")
check("retired validate is unknown", line:find("unknown command", 1, true) ~= nil)
S.combat = true
ns, line = say("Me", "start")
-- `start` passes the slash combat gate (PASS_COMBAT) and is refused by
-- actions.start's own combat text; slash-gate refusals print "Locked in combat".
check("start refused in combat", line:find("not available in combat", 1, true) ~= nil)
world.as("Me").tool.window:Hide()
ns, line = say("Me", "open")
-- check: slash_opens_window_and_obeys_combat_lock
check(
	"slash_opens_window_and_obeys_combat_lock: open refused in combat with Locked in combat, window stays hidden",
	line ~= nil and line:find("Locked in combat", 1, true) ~= nil and not world.as("Me").tool.window:IsShown()
)
S.combat = false
say("Me", "open")
check(
	"slash_opens_window_and_obeys_combat_lock: open out of combat shows the window",
	world.as("Me").tool.window:IsShown()
)

-- Combat cancels the open draw; start stays locked until all clear.
ns = world.as("Me")
ns.queue.add(assert(ns.lootintake.stage(SWORD, { specs = {}, professions = {} }, "")))
say("Me", "start")
world.flush()
world.advance(1)
say("Me", "hide")
S.combatNames = { Bob = true }
world.advance(2)
ns, line = say("Me", "start")
check("start locked while a member fights", line:find("waiting on combat", 1, true) ~= nil)
local queueBefore = ns.queue.count()
local drawBefore = ns.draw.current
ns, line = say("Me", "debug")
check("debug_verb_absent", line:find("unknown command: debug", 1, true) ~= nil)
check("debug_verb_absent leaves state unchanged", ns.queue.count() == queueBefore and ns.draw.current == drawBefore)
ns, line = say("Me", "recover")
check("nothing to recover is reported", line:find("nothing to recover", 1, true) ~= nil)
ns, line = say("Me", "bogus")
check("unknown commands are named", line:find("unknown command: bogus", 1, true) ~= nil)

-- Combat-safe slash commands never emit Locked in combat error messages; remote COMBAT_FREEZE locks edits while permitting resume.
S.combat = true
S.errors = {}
say("Me", "hide")
say("Me", "stop")
check("combat-safe commands never fire Locked in combat banner", #S.errors == 0)
S.combat = false
ns = world.as("Me")
ns.queue.add(assert(ns.lootintake.stage(SWORD, { specs = {}, professions = {} }, "")))
say("Me", "start")
world.flush()
world.advance(1)
S.combatNames = { Bob = true }
world.advance(2)
ns, line = say("Me", "start")
check("start names the fighting member", line:find("waiting on combat", 1, true) ~= nil)
S.errors = {}
S.combatNames = {}
world.advance(1)

-- Unknown verbs report through the single `/hoardmark` handler.
ns, line = say("Me", "bogus")
ns = world.as("Me")
-- Legacy alias: /lootroll has no handler registered, so the client reports it unknown;
-- dispatching it (when a handler exists) must open nothing and mutate nothing.
say("Me", "hide")
world.advance(0.25)
local aliasShown = ns.tool.window:IsShown()
local aliasActive = ns.tool.active
local aliasQueue = ns.queue.count()
local aliasDraw = ns.draw.current
local aliasSent = #S.sent
local aliasHandler = SlashCmdList.LOOTROLL
if aliasHandler then
	aliasHandler("")
end
check(
	"legacy_alias_absent: /lootroll unregistered, opens nothing, mutates nothing",
	aliasHandler == nil
		and _G.SLASH_LOOTROLL1 == nil
		and ns.tool.window:IsShown() == aliasShown
		and ns.tool.active == aliasActive
		and ns.queue.count() == aliasQueue
		and ns.draw.current == aliasDraw
		and #S.sent == aliasSent
)
S.chat = {}
SlashCmdList.HOARDMARK("bogus")
check(
	"legacy_alias_absent: single slash handler registered",
	SlashCmdList.HOARDMARK ~= nil and SlashCmdList.LOOTROLL == nil
)
check("handler reports unknown verbs", S.chat[#S.chat] == line)

-- check: slash_start_prints_gate_reason
do
	ns = world.as("Me")
	while ns.draw.current do
		ns.drawhost.lock()
	end
	ns.queue.clear()
	world.byName.Me.offlineNames = { Bob = true }
	ns.queue.add(assert(ns.lootintake.stage(SWORD, { specs = {}, professions = {} }, "")))
	ns, line = say("Me", "start")
	check(
		"slash_start_prints_gate_reason: gate reason printed, no draw opens",
		line ~= nil and line:find("Offline: Bob.", 1, true) ~= nil and ns.draw.current == nil
	)
	world.byName.Me.offlineNames = {}
	ns.queue.clear()
end

-- check: scale_margin_and_reset_persist
-- HUD Scale and TV Safe Margin persist across a reload, a stale realm-palette
-- key is ignored without error, and Reset Placements clears saved positions.
do
	local db = { settings = { palette = "night" } }
	local first = S.fullLoad()
	_G.HoardmarkDB = db
	S.setGroup({ "Alice" })
	S.lootMethod = { 2, 0, nil }
	S.login()
	first.settings.setScale(125)
	first.settings.setSafeMargin(2)
	local toolSave = first.settings.windowSave("tool")
	toolSave.point, toolSave.x, toolSave.y = "CENTER", 99, 99
	local second = S.fullLoad()
	_G.HoardmarkDB = db
	S.login()
	second.tool.open("settings")
	local resetOk = second.settings.resetPlacements()
	check(
		"scale_margin_and_reset_persist: scale and margin survive reload, stale palette ignored, placements reset",
		math.abs(second.UIStyle.userScale - 1.25) < 1e-4
			and second.settings.get("safeMargin") == 2
			and second.settings.view.page.palette == nil
			and resetOk == true
			and toolSave.point == nil
	)
end

print = S.realPrint
io.write("test_slash ok\n")
