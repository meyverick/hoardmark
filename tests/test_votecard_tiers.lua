-- test_votecard_tiers.lua -- the strip's four tier icons: art resolver, icon-only buttons of one
-- footprint with no mask or ring, and the chosen, dimmed and disabled paint states.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local tiers, card = ns.cardTiers, ns.votecard

-- Four distinct native loot-roll icons.
check("Need art", tiers.art("N").atlas == "lootroll-toast-icon-need-up")
check("Greed art", tiers.art("G").atlas == "lootroll-toast-icon-greed-up")
check("Roll art is its own icon", tiers.art("R").atlas == "lootroll-toast-icon-disenchant-up")
check("Pass art", tiers.art("X").atlas == "lootroll-toast-icon-pass-up")
local seen = {}
for _, key in ipairs({ "N", "G", "R", "X" }) do
	check("art is distinct for " .. key, not seen[tiers.art(key).atlas])
	seen[tiers.art(key).atlas] = true
end
check("each tier has its own highlight", tiers.art("N").highlight == "lootroll-toast-icon-need-highlight")
S.atlases = {}
check(
	"a missing highlight atlas falls back to Greed",
	tiers.art("R").highlight == "lootroll-toast-icon-greed-highlight"
)
S.atlases = nil
check("no Specs or Profession art remains", tiers.art("S").atlas == nil and tiers.art("P").atlas == nil)

-- Buttons are icon-only, 28 units, with the checkmark and highlight children.
local content = CreateFrame("Frame", nil, UIParent)
local buttons = tiers.build(content, card)
check("four buttons", buttons.N and buttons.G and buttons.R and buttons.X and not buttons.S and not buttons.P)
for _, tier in ipairs(card.TIERS) do
	local button = buttons[tier.key]
	check(tier.key .. " is a 28 unit icon", button.width == 28 and button.height == 28)
	check(tier.key .. " has no text label", button.label == nil and button.text == "")
	check(tier.key .. " has art, highlight and checkmark", button.art and button.highlight and button.check)
	check(tier.key .. " has no mask or ring", button.mask == nil and button.ring == nil)
	check(tier.key .. " art keeps the full footprint", button.art.width == 28 and button.art.height == 28)
end
check(
	"field names for the scenarios",
	tiers.FIELD.N == "need" and tiers.FIELD.G == "greed" and tiers.FIELD.R == "roll" and tiers.FIELD.X == "pass"
)
do
	local source = assert(io.open("votecard_tiers.lua")):read("*a")
	check(
		"tiers carry no crest, profession, mask or ring code",
		source:find("classicon", 1, true) == nil
			and source:find("Mask", 1, true) == nil
			and source:find("RING", 1, true) == nil
	)
end

-- Paint: no draw disables and dims everything; a declaration shows exactly one checkmark.
tiers.paint(buttons, card.tierState(nil))
check(
	"no draw dims every icon",
	buttons.N.art.alpha == 0.4 and buttons.N.enabled == false and not buttons.N.check:IsShown()
)
local d = {
	phase = "open",
	filter = { specs = {}, professions = {} },
	myTier = "R",
}
tiers.paint(buttons, card.tierState(d))
check(
	"chosen Roll shows the checkmark at full strength",
	buttons.R.check:IsShown() and buttons.R.art.alpha == 1 and buttons.R.selected
)
check(
	"unchosen tiers dim and lock",
	buttons.N.art.alpha == 0.4 and buttons.N.enabled == false and not buttons.N.check:IsShown()
)
d.myTier = nil
tiers.paint(buttons, card.tierState(d))
check("open undeclared enables Need at full strength", buttons.N.enabled and buttons.N.art.alpha == 1)
check(
	"an unrestricted item disables Greed with the Roll pointer",
	buttons.G.enabled == false and buttons.G.reason:find("use Roll", 1, true) ~= nil and buttons.G.art.alpha == 0.4
)
check("Roll and Pass stay open", buttons.R.enabled and buttons.X.enabled)
S.classes.player = "MAGE"
d.filter = { specs = { "Warrior:All" }, professions = {} }
tiers.paint(buttons, card.tierState(d))
check(
	"a class the item excludes loses Need and Greed with the reason",
	not buttons.N.enabled and not buttons.G.enabled and buttons.N.reason:find("Needs Warrior", 1, true) ~= nil
)
check("Roll and Pass stay open then", buttons.R.enabled and buttons.X.enabled)

-- Tooltip placement clears the legend plate.
local tipStrip = CreateFrame("Frame", nil, UIParent)
tipStrip.legendPlate = CreateFrame("Frame", nil, tipStrip)
local tip = tiers.tipPlacement(tipStrip)
check(
	"tooltip placement clears the legend plate",
	tip.point == "TOP" and tip.relativePoint == "BOTTOM" and tip.y == -(ns.cardShell.legendDepth() + 10)
)

-- Every tier names itself in its tooltip.
for key, name in pairs({ N = "Need", G = "Greed", R = "Roll", X = "Pass" }) do
	check(name .. " has a tooltip entry", ns.tooltips.TIER[key] and ns.tooltips.TIER[key][1] == name)
end
check("no Specs or Profession tooltip entry", ns.tooltips.TIER.S == nil and ns.tooltips.TIER.P == nil)

print = S.realPrint
io.write("test_votecard_tiers ok\n")
