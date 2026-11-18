-- votecard_tiers.lua -- the strip's five tier icons: a pure art resolver plus the button builder and
-- painter. Need, Roll and Pass wear the native loot-roll icons, Specs the player's class crest and
-- Profession the matching profession icon; names and reasons live in tooltips, never on the icons.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local tiers = { ICON = 28, HIGHLIGHT = "lootroll-toast-icon-greed-highlight", CHECK = "lootroll-icon-checkmark" }
ns.cardTiers = tiers

-- The crest and profession icon sit in the minimap button's anti-aliased bronze ring. The 42 texel
-- atlas shows its outer outline across 36 texels and its opening across 27 (spike 1.2), so RING puts
-- the visible outer edge on the 28 unit footprint and MASK puts the art's edge under the inner line.
tiers.RING_ATLAS = "UI-HUD-Minimap-Frame-Cycle"
tiers.RING = tiers.ICON * 42 / 36
tiers.MASK = 23

tiers.FIELD = { N = "need", S = "specs", P = "profession", R = "roll", X = "pass" }

local NATIVE = {
	N = "lootroll-toast-icon-need-up",
	R = "lootroll-toast-icon-greed-up",
	X = "lootroll-toast-icon-pass-up",
}
local PROFESSION_FALLBACK = "lootroll-toast-icon-disenchant-up"

local function hasAtlas(name)
	return name ~= nil and _G.C_Texture ~= nil and C_Texture.GetAtlasInfo ~= nil and C_Texture.GetAtlasInfo(name) ~= nil
end

-- A token is a Forever class when CLASS_SORT_ORDER lists it; without that table the atlas check decides.
local function knownClass(token)
	local order = _G.CLASS_SORT_ORDER
	if type(order) ~= "table" then
		return true
	end
	for _, class in ipairs(order) do
		if class == token then
			return true
		end
	end
	return false
end

-- The art of one tier: { atlas = name } or { texture = FileDataID }. ctx: classToken, professionIcon.
function tiers.art(key, ctx)
	ctx = ctx or {}
	if NATIVE[key] then
		return { atlas = NATIVE[key] }
	end
	if key == "S" then
		local atlas = ctx.classToken and knownClass(ctx.classToken) and ("classicon-" .. ctx.classToken:lower())
		if atlas and hasAtlas(atlas) then
			return { atlas = atlas }
		end
		return { atlas = NATIVE.R }
	end
	if ctx.professionIcon then
		return { texture = ctx.professionIcon }
	end
	return { atlas = PROFESSION_FALLBACK }
end

local function paintArt(texture, art)
	texture:SetTexCoord(0, 1, 0, 1)
	if art.atlas then
		texture:SetAtlas(art.atlas)
	else
		texture:SetTexture(art.texture)
		texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	end
end

-- Tooltips open below the strip and its legend, or above it when the strip rests in the lower half.
function tiers.tipPlacement(strip)
	local _, cy = strip:GetCenter()
	local scale = strip:GetEffectiveScale()
	local screen = UIParent:GetHeight() * UIParent:GetEffectiveScale()
	if cy and UIStyle.CanAccess(cy) and cy * scale < screen / 2 then
		return { frame = strip, point = "BOTTOM", relativePoint = "TOP", y = 10 }
	end
	local plate = strip.legendPlate
	local depth = plate and plate:IsShown() and ns.cardShell.legendDepth() or 0
	return { frame = strip, point = "TOP", relativePoint = "BOTTOM", y = -(depth + 10) }
end

-- One 28 unit icon button with its art, additive highlight, checkmark, tooltip and press feedback.
local function build(content, card, tier)
	local button = CreateFrame("Button", nil, content)
	local size = tiers.ICON
	button:SetSize(size, size)
	button.tier = tier.key
	button.art = button:CreateTexture(nil, "ARTWORK")
	button.art:SetSize(size, size)
	button.art:SetPoint("CENTER", button, "CENTER", 0, 0)
	if tier.key == "S" or tier.key == "P" then
		local mask = button.CreateMaskTexture and button.art.AddMaskTexture and button:CreateMaskTexture()
		if mask then
			button.art:SetSize(tiers.MASK, tiers.MASK)
			mask:SetSize(tiers.MASK, tiers.MASK)
			mask:SetPoint("CENTER", button.art, "CENTER", 0, 0)
			mask:SetTexture(130924)
			button.art:AddMaskTexture(mask)
			button.mask = mask
			if hasAtlas(tiers.RING_ATLAS) then
				local ring = UIStyle.NoSnap(button:CreateTexture(nil, "OVERLAY", nil, 1))
				ring:SetAtlas(tiers.RING_ATLAS)
				ring:SetSize(tiers.RING, tiers.RING)
				ring:SetPoint("CENTER", button, "CENTER", 0, 0)
				button.ring = ring
			end
		end
	end
	button.highlight = button:CreateTexture(nil, "OVERLAY")
	button.highlight:SetAtlas(tiers.HIGHLIGHT)
	button.highlight:SetBlendMode("ADD")
	button.highlight:SetAllPoints(button)
	button.highlight:SetAlpha(0)
	button.check = button:CreateTexture(nil, "OVERLAY", nil, 2)
	button.check:SetAtlas(tiers.CHECK)
	button.check:SetSize(15, 13)
	button.check:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 2, -2)
	button.check:Hide()
	if button.SetMotionScriptsWhileDisabled then
		button:SetMotionScriptsWhileDisabled(true)
	end
	UIStyle.Interactive(button, function(self, hot)
		self.highlight:SetAlpha(self:IsEnabled() and hot or 0)
	end)
	UIStyle.Pressable(button, button.art)
	button:SetScript(
		"OnClick",
		UIStyle.Guard(function()
			UIStyle.Play("click")
			local ok, why = card.vote(tier.key)
			if not ok and why then
				ns.print(why)
			end
		end)
	)
	button.tipAnchor = function()
		return tiers.tipPlacement(content:GetParent())
	end
	ns.tooltips.bind(button, function(self)
		local state = card.tierState(ns.draw.current)[self.tier]
		ns.tooltips.tier(self, self.tier, state and not state.enabled and state.reason or nil)
	end)
	return button
end

-- Build the five icons under `content`; returns them keyed by tier key.
function tiers.build(content, card)
	local buttons = {}
	for _, tier in ipairs(card.TIERS) do
		buttons[tier.key] = build(content, card, tier)
	end
	return buttons
end

-- Choose the Specs crest and Profession icon for the current player and item.
function tiers.refreshArt(buttons, tags)
	local ctx = {
		classToken = ns.eligibility.classToken("player"),
		professionIcon = ns.eligibility.professionIcon(tags),
	}
	for key, button in pairs(buttons) do
		paintArt(button.art, tiers.art(key, ctx))
	end
end

-- Chosen shows the checkmark; disabled and unchosen dim; state comes from card.tierState.
function tiers.paint(buttons, state)
	for key, button in pairs(buttons) do
		local s = state[key]
		button.selected = s.chosen == true
		button.reason = s.reason
		button:SetEnabled(s.enabled == true)
		local dim = not s.enabled and not s.chosen
		button.art:SetDesaturated(dim)
		button.art:SetAlpha(dim and 0.4 or 1)
		if button.ring then
			button.ring:SetDesaturated(dim)
			button.ring:SetAlpha(dim and 0.4 or 1)
		end
		button.check:SetShown(s.chosen == true)
	end
end
