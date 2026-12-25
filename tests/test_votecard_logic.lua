-- test_votecard_logic.lua -- pure live-card logic: status, time, tier state, declaration and result lines.
local S = assert(loadfile("tests/stub.lua"))()
local W = assert(loadfile("tests/world.lua"))()(S)

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
S.setGroup({ "Alice" })
S.lootMethod = { 2, 0, nil }
ns.session.row("Bob-Realm", true).ip = 400
local card = ns.votecard

check("urgent at ten seconds", card.isUrgent(10) and not card.isUrgent(10.5) and not card.isUrgent(nil))
check("time text rounds up", card.timeText(9.2) == "10s" and card.timeText(-3) == "0s")
check(
	"item title strips chat-link brackets",
	card.itemTitle("|cffa335ee|Hitem:19019::::::::60:::::|h[Scaled Leather Tunic of Power]|h|r")
			== "Scaled Leather Tunic of Power"
		and card.itemTitle("Plain Name") == "Plain Name"
		and card.itemTitle("[a [b] c]") == "a [b] c"
		and card.itemTitle(nil) == ""
)

S.setFacts("Me", {
	class = "MAGE",
	level = 60,
	spec = { active = "Fire", second = false },
	professions = {},
})
S.facts["Me-Realm"] = S.facts["Me"]
S.setFactAnswer("Me", "canuse", 19019, true)
S.factAnswers["Me-Realm"] = S.factAnswers["Me"]
local d = ns.draw.open({
	id = "1:1",
	epoch = 1,
	itemId = 19019,
	link = "[X]",
	cost = 40,
	filter = { specs = {}, professions = {} },
	note = "n",
	host = true,
})
ns.draw.respondents["Me-Realm"], ns.draw.respondents["Alice-Realm"], ns.draw.respondents["Bob-Realm"] = true, true, true
check("open status counts down", card.statusText(d) == "Choose now: 60s")
d.remaining = 4.2
check("status rounds up", card.statusText(d) == "Choose now: 5s")
ns.draw.setFrozen(true)
ns.combat.flagged = { "Cat-Realm" }
ns.combat.frozen = true
check("frozen status names the member", card.statusText(d):find("Cat-Realm", 1, true) ~= nil)
ns.combat.frozen = false
ns.draw.setFrozen(false)
d.phase = "locking"
check("locking status", card.statusText(d) == "Locking...")
d.phase = "open"
check(
	"tier state: open and unvoted enables Need, Roll and Pass on an unrestricted item",
	card.tierState(d).N.enabled == true and card.tierState(d).R.enabled == true and card.tierState(d).X.enabled == true
)
check(
	"Greed is disabled with a reason on an unrestricted item",
	card.tierState(d).G.enabled == false and card.tierState(d).G.reason ~= nil
)
d.myTier = "N"
check(
	"chosen locks every tier",
	card.tierState(d).N.chosen == true
		and card.tierState(d).G.unchosen == true
		and card.tierState(d).G.enabled == false
		and card.tierState(d).X.enabled == false
)
check("no draw disables every tier", card.tierState(nil).N.enabled == false and card.tierState(nil).X.enabled == false)
check("declaration names the tier", card.statusText(d) == "You voted Need")
d.myTier = "X"
check("pass declaration names Pass", card.statusText(d) == "You voted Pass")
d.myTier = nil
d.phase, d.winner, d.winnerTier = "locked", "Bob-Realm", "G"
check("sealed names the winner and tier", card.statusText(d) == "Bob wins Greed")
d.winnerTier = "N"
check("sealed Need names the winner and tier with no price text", card.statusText(d) == "Bob wins Need")
d.winnerTier = "G"
d.winner = nil
check("winnerless seal names no votes", card.statusText(d) == "No votes.")
-- The name inset's second line follows the draw: note, declaration, result, freeze, empty.
d.phase, d.winner, d.winnerTier, d.myTier = "open", nil, nil, nil
check("open undeclared shows the quoted note", card.detailLine(d) == '"n"')
d.note = ""
check("open undeclared without a note is empty", card.detailLine(d) == "")
d.note = "n"
d.myTier = "N"
check("declared shows the declaration", card.detailLine(d) == "You voted Need")
d.myTier = nil
d.phase = "locking"
check("locking shows Locking", card.detailLine(d) == "Locking...")
d.phase, d.winner, d.winnerTier = "locked", "Bob-Realm", "G"
check("sealed shows the winner", card.detailLine(d) == "Bob wins Greed")
d.winner = nil
check("sealed winnerless shows No votes", card.detailLine(d) == "No votes.")
d.phase, d.winnerTier = "open", nil
ns.draw.setFrozen(true)
ns.combat.flagged, ns.combat.frozen = { "Cat-Realm" }, true
check("frozen shows the freeze text", card.detailLine(d):find("Cat-Realm", 1, true) ~= nil)
ns.combat.frozen = false
ns.draw.setFrozen(false)
check("no draw gives an empty line", card.detailLine(nil) == "")

check(
	"TIERS cover all four card actions with labels",
	#card.TIERS == 4
		and card.TIERS[1].key == "N"
		and card.TIERS[2].key == "G"
		and card.TIERS[4].key == "X"
		and card.TIERS[4].label == "Pass"
)

print = S.realPrint
io.write("test_votecard_logic ok\n")
