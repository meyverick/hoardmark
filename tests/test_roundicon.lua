-- test_roundicon.lua -- the shared round icon: masked disc, native ring with fallback,
-- accent hover glow, and one-call dimming and press re-anchoring.

local S = assert(loadfile("tests/stub.lua"))()

local function check(label, ok)
	if not ok then
		error("FAIL: " .. label, 2)
	end
end

local ns = S.fullLoad()
local U = ns.UIStyle

local parent = CreateFrame("Button", nil, UIParent)
local round = U.RoundIcon(parent, {
	texture = 134481,
	coords = { 0.08, 0.92, 0.08, 0.92 },
	disc = 22,
	ring = 31,
	tint = "voice",
})

-- Layer 1: the pieces exist with the right geometry.
check("icon is a 22-unit disc", round.icon:GetWidth() == 22 and round.icon:GetHeight() == 22)
check("icon shows the ticket", round.icon.texture == 134481)
check("icon crops its square corners", round.icon.texCoords[1] == 0.08 and round.icon.texCoords[4] == 0.92)
check("mask clips to the icon", round.mask ~= nil and round.mask.allPoints == round.icon)
check("mask is attached to the icon", round.icon.masks ~= nil and round.icon.masks[1] == round.mask)
check("mask uses the native atlas", round.mask.atlas == "ui-hud-minimap-frame-generic-mask")
check(
	"ring is 31 units of native art",
	round.nativeRing == true
		and round.ring:GetWidth() == 31
		and round.ring:GetHeight() == 31
		and round.ring.atlas == "UI-HUD-Minimap-Frame-Cycle"
)
check("accent rests invisible", round.accent.alpha == 0)

-- Hover: the accent eases to the tint at 0.85.
round:SetHot(1)
local vr, vg, vb = U.Color("voice")
check(
	"hot paints the voice glow",
	round.accent.va == 0.85
		and round.accent.alpha == 0.85
		and round.accent.vr == vr
		and round.accent.vg == vg
		and round.accent.vb == vb
)

-- Without the shipped atlases the helper falls back to generated art, like the beacon.
S.atlases = {}
local plain = U.RoundIcon(parent, { texture = 134481, disc = 22, ring = 31 })
check("fallback ring covers the parent", plain.nativeRing == false and plain.ring.allPoints == parent)
check(
	"fallback mask clips without the atlas",
	plain.mask.texture == "Interface\\CharacterFrame\\TempPortraitAlphaMask" and plain.mask.allPoints == plain.icon
)
S.atlases = nil

-- Layer 2: dimming acts on icon and ring together, and cooling restores the rest alpha.
round:SetDesaturated(true)
check("dimming hits icon and ring", round.icon.desaturated == true and round.ring.desaturated == true)
round:SetDesaturated(false)
check("undimming restores both", round.icon.desaturated == false and round.ring.desaturated == false)
round:SetAlpha(0.4)
check("alpha hits icon and ring", round.icon.alpha == 0.4 and round.ring.alpha == 0.4)
round:SetHot(0)
check("cooling restores the rest alpha", round.accent.alpha == 0 and round.accent.va == 0)

-- Press feedback moves every layer together: the ring follows the icon.
round:ClearAllPoints()
round:SetPoint("CENTER", parent, "CENTER", 0, -1)
local function at(region)
	local pt, rel, relPt, x, y = region:GetPoint()
	return pt == "CENTER" and rel == parent and relPt == "CENTER" and x == 0 and y == -1
end
check("icon, ring and accent move as one", at(round.icon) and at(round.ring) and at(round.accent))

S.realPrint("test_roundicon ok")
