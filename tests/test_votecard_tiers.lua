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
S.setFacts("Me", {
	class = "MAGE",
	level = 60,
	spec = { active = "Fire", second = false },
	professions = {},
})
S.facts["Me-Realm"] = S.facts["Me"]
S.setFactAnswer("Me", "canuse", 19019, true)
S.factAnswers["Me-Realm"] = S.factAnswers["Me"]

-- Need wears the ticket in the beacon ring; Greed, Roll and Pass wear native loot-roll icons.
local need = tiers.art("N")
check("Need art is the ticket", need.texture == 134481 and need.round == true and need.atlas == nil)
check("Greed art", tiers.art("G").atlas == "lootroll-toast-icon-greed-up")
check("Roll art is the dice", tiers.art("R").atlas == "lootroll-toast-icon-need-up")
check("Pass art", tiers.art("X").atlas == "lootroll-toast-icon-pass-up")
local seen = {}
for _, key in ipairs({ "N", "G", "R", "X" }) do
	local art = tiers.art(key)
	local id = art.atlas or ("texture:" .. tostring(art.texture))
	check("art is distinct for " .. key, not seen[id])
	seen[id] = true
end
check("Roll keeps its own highlight", tiers.art("R").highlight == "lootroll-toast-icon-need-highlight")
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
	if tier.key == "N" then
		check(
			"Need art is the round ticket with distinct ftRing",
			button.art and button.ring and button.ring ~= button.art and button.ring == button.art.ftRing
		)
		check("Need ticket is a 20-unit disc", button.art:GetWidth() == 20)
		check("Need has no native highlight", button.highlight == nil)
	else
		check(tier.key .. " has art, highlight and checkmark", button.art and button.highlight and button.check)
		check(tier.key .. " has no mask or ring", button.mask == nil and button.ring == nil)
		check(tier.key .. " art keeps the full footprint", button.art.width == 28 and button.art.height == 28)
	end
	check(
		tier.key .. " opts into PadNav disabled focus and activate reason",
		button.padFocusDisabled == true and type(button.padActivate) == "function"
	)
end
check(
	"field names for the scenarios",
	tiers.FIELD.N == "need" and tiers.FIELD.G == "greed" and tiers.FIELD.R == "roll" and tiers.FIELD.X == "pass"
)
do
	local source = assert(io.open("votecard_tiers.lua")):read("*a")
	check(
		"tiers carry no crest or profession code",
		source:find("classicon", 1, true) == nil and source:lower():find("profession", 1, true) == nil
	)
end

-- Paint: no draw disables and dims everything, as one icon plus ring for Need.
local function needAlpha(button)
	return button.art.alpha, button.ring.alpha
end
tiers.paint(buttons, card.tierState(nil))
check("no draw dims both icon and ftRing", (function()
	local iconAlpha, ringAlpha = needAlpha(buttons.N)
	return iconAlpha == 0.4 and ringAlpha == 0.4
end)() and buttons.N.enabled == false and not buttons.N.check:IsShown())
local d = {
	phase = "open",
	itemId = 19019,
	filter = { specs = {}, professions = {} },
	myTier = "R",
}
tiers.paint(buttons, card.tierState(d))
check(
	"chosen Roll shows the checkmark at full strength",
	buttons.R.check:IsShown() and buttons.R.art.alpha == 1 and buttons.R.selected
)
check("unchosen tiers dim and lock both icon and ftRing", (function()
	local iconAlpha, ringAlpha = needAlpha(buttons.N)
	return iconAlpha == 0.4 and ringAlpha == 0.4
end)() and buttons.N.enabled == false and not buttons.N.check:IsShown())
d.myTier = nil
ns.gate.ensureDrawQuestions(d)
tiers.paint(buttons, card.tierState(d))
check(
	"open undeclared enables Need at full strength",
	(function()
		local iconAlpha, ringAlpha = needAlpha(buttons.N)
		return buttons.N.enabled and iconAlpha == 1 and ringAlpha == 1
	end)()
)
buttons.N:GetScript("OnEnter")(buttons.N)
check(
	"hovering enabled Need tints ftRing to goldHighlight (not white)",
	buttons.N.ring.vr == ns.UIStyle.T.goldHighlight[1] and buttons.N.ring.vb == ns.UIStyle.T.goldHighlight[3]
)
buttons.N:GetScript("OnLeave")(buttons.N)
check(
	"leaving enabled Need restores ftRing to bronze4",
	buttons.N.ring.vr == ns.UIStyle.T.bronze4[1] and buttons.N.ring.vb == ns.UIStyle.T.bronze4[3]
)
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

-- Tooltip placement clears the vote overlay.
local tipStrip = CreateFrame("Frame", nil, UIParent)
tipStrip.GetCenter = function()
	return 960, 900
end
local tip = tiers.tipPlacement(tipStrip)
check(
	"tooltip placement clears the vote overlay",
	tip.point == "TOP" and tip.relativePoint == "BOTTOM" and tip.y == -10
)

-- Every tier names itself in its tooltip.
for key, name in pairs({ N = "Need", G = "Greed", R = "Roll", X = "Pass" }) do
	check(name .. " has a tooltip entry", ns.tooltips.TIER[key] and ns.tooltips.TIER[key][1] == name)
end
check("no Specs or Profession tooltip entry", ns.tooltips.TIER.S == nil and ns.tooltips.TIER.P == nil)

-- check: disabled_tier_explains_on_hover_and_focus
-- Hover (mouse) and controller focus (onHot, the path PadNav drives) must show the
-- identical tooltip: tier name, its rule, and the missing-requirement reason.
do
	local needButton = buttons.N
	check(
		"disabled_tier_explains_on_hover_and_focus: Need is disabled with a class reason",
		needButton.enabled == false and needButton.reason ~= nil and needButton.reason:find("Warrior", 1, true) ~= nil
	)
	ns.draw.current = d
	needButton:GetScript("OnEnter")(needButton)
	local hoverLines = { GameTooltip.lines[1], GameTooltip.lines[2], GameTooltip.lines[3] }
	needButton:GetScript("OnLeave")(needButton)
	needButton:onHot(true)
	local focusLines = { GameTooltip.lines[1], GameTooltip.lines[2], GameTooltip.lines[3] }
	needButton:onHot(false)
	check(
		"disabled_tier_explains_on_hover_and_focus: hover and focus tooltips match and name the requirement",
		hoverLines[1] == "Need"
			and hoverLines[3] ~= nil
			and hoverLines[3]:find("Warrior", 1, true) ~= nil
			and focusLines[1] == hoverLines[1]
			and focusLines[2] == hoverLines[2]
			and focusLines[3] == hoverLines[3]
	)
	ns.draw.current = nil
end

print = S.realPrint
io.write("test_votecard_tiers ok\n")
