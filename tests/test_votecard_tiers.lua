-- test_votecard_tiers.lua -- the strip's tier icons: art resolver, fallbacks, icon-only buttons,
-- and the chosen, dimmed and disabled paint states.
local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local tiers, card = ns.cardTiers, ns.votecard

-- Native icons for Need, Roll and Pass.
check("Need art", tiers.art("N").atlas == "lootroll-toast-icon-need-up")
check("Roll art is the Greed icon", tiers.art("R").atlas == "lootroll-toast-icon-greed-up")
check("Pass art", tiers.art("X").atlas == "lootroll-toast-icon-pass-up")

-- Specs is the player's own class crest, one per Forever class.
for _, class in ipairs(_G.CLASS_SORT_ORDER) do
	check("Specs crest for " .. class, tiers.art("S", { classToken = class }).atlas == "classicon-" .. class:lower())
end
check(
	"unknown class falls back to the Greed icon",
	tiers.art("S", { classToken = "DEATHKNIGHT" }).atlas == "lootroll-toast-icon-greed-up"
)
check("missing class falls back to the Greed icon", tiers.art("S", {}).atlas == "lootroll-toast-icon-greed-up")
S.atlases = {}
check(
	"missing crest atlas falls back to the Greed icon",
	tiers.art("S", { classToken = "WARRIOR" }).atlas == "lootroll-toast-icon-greed-up"
)
S.atlases = nil

-- Profession is the matching profession's icon, else the native Disenchant icon.
check("profession icon texture", tiers.art("P", { professionIcon = 136248 }).texture == 136248)
check("no match uses Disenchant", tiers.art("P", {}).atlas == "lootroll-toast-icon-disenchant-up")

-- Buttons are icon-only, 28 units, with the checkmark and highlight children.
local content = CreateFrame("Frame", nil, UIParent)
local buttons = tiers.build(content, card)
for _, tier in ipairs(card.TIERS) do
	local button = buttons[tier.key]
	check(tier.key .. " is a 28 unit icon", button.width == 28 and button.height == 28)
	check(tier.key .. " has no text label", button.label == nil and button.text == "")
	check(tier.key .. " has art, highlight and checkmark", button.art and button.highlight and button.check)
end
check(
	"masks exist on S and P only",
	buttons.S.mask ~= nil
		and buttons.P.mask ~= nil
		and buttons.N.mask == nil
		and buttons.R.mask == nil
		and buttons.X.mask == nil
)
check("masks use the TempPortraitAlphaMask", buttons.S.mask.texture == 130924 and buttons.P.mask.texture == 130924)
check(
	"rings exist on S and P only",
	buttons.S.ring ~= nil
		and buttons.P.ring ~= nil
		and buttons.N.ring == nil
		and buttons.R.ring == nil
		and buttons.X.ring == nil
)
-- The crest and profession icon wear the minimap button's atlas ring around a smaller masked art.
for _, key in ipairs({ "S", "P" }) do
	local b = buttons[key]
	check(
		key .. " ring is the minimap atlas at the ring size",
		b.ring.atlas == "UI-HUD-Minimap-Frame-Cycle"
			and b.ring.atlas == tiers.RING_ATLAS
			and b.ring.width == tiers.RING
			and b.ring.height == tiers.RING
			and b.ring.points[1][1] == "CENTER"
			and b.ring.texture == nil
	)
	check(key .. " ring renders unsnapped", b.ring.snap == false and b.ring.bias == 0)
	check(
		key .. " art and mask shrink to the ring opening",
		b.art.width == tiers.MASK and b.mask.width == tiers.MASK and b.mask.points[1][2] == b.art
	)
end
check("ring visible edge matches the 28 unit footprint", math.abs(tiers.RING * 36 / 42 - tiers.ICON) < 1e-9)
check("native icons keep the full footprint", buttons.N.art.width == 28 and buttons.X.art.width == 28)
do
	local source = assert(io.open("votecard_tiers.lua")):read("*a")
	check("tiers no longer use ring.tga", source:find("ring.tga", 1, true) == nil)
end
S.atlases = { ["lootroll-toast-icon-greed-highlight"] = true, ["lootroll-icon-checkmark"] = true }
local ringless = tiers.build(CreateFrame("Frame", nil, UIParent), card)
S.atlases = nil
check(
	"missing ring atlas leaves a masked icon with no ring",
	ringless.S.mask ~= nil and ringless.S.ring == nil and ringless.P.mask ~= nil and ringless.P.ring == nil
)
local origCreate = _G.CreateFrame
_G.CreateFrame = function(...)
	local frame = origCreate(...)
	frame.CreateMaskTexture = function()
		return nil
	end
	return frame
end
local bare = tiers.build(CreateFrame("Frame", nil, UIParent), card)
_G.CreateFrame = origCreate
check(
	"guard path leaves square icons with no ring",
	bare.S.mask == nil and bare.S.ring == nil and bare.P.mask == nil and bare.P.ring == nil
)

-- Paint: no draw disables and dims everything; a declaration shows exactly one checkmark.
tiers.paint(buttons, card.tierState(nil))
check(
	"no draw dims every icon",
	buttons.N.art.alpha == 0.4 and buttons.N.enabled == false and not buttons.N.check:IsShown()
)
check("a disabled tier's ring dims with its icon", buttons.S.ring.alpha == 0.4 and buttons.P.ring.alpha == 0.4)
local d = {
	phase = "open",
	tags = { specs = {}, professions = {} },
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
check("open undeclared enables eligible tiers at full strength", buttons.N.enabled and buttons.N.art.alpha == 1)
check(
	"untagged Profession is disabled with its reason",
	buttons.P.enabled == false and buttons.P.reason:find("no profession tag", 1, true) ~= nil
)
check(
	"an enabled tier's ring is at full strength, a disabled one dims",
	buttons.S.ring.alpha == 1 and buttons.P.ring.alpha == 0.4
)
local tipStrip = CreateFrame("Frame", nil, UIParent)
tipStrip.legendPlate = CreateFrame("Frame", nil, tipStrip)
local tip = tiers.tipPlacement(tipStrip)
check(
	"tooltip placement clears the legend plate",
	tip.point == "TOP" and tip.relativePoint == "BOTTOM" and tip.y == -(ns.cardShell.legendDepth() + 10)
)

print = S.realPrint
io.write("test_votecard_tiers ok\n")
