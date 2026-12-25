-- votecard_tiers.lua -- the live card's four header tier icons: a pure art resolver plus the button builder and
-- painter. Greed, Roll and Pass wear distinct native loot-roll icons at one shared size; Need wears
-- the Darkmoon ticket masked to a disc inside the beacon ring. Names, rules and the failed tests
-- live in tooltips, never on the icons.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local tiers = { ICON = 28, CHECK = "lootroll-icon-checkmark" }
ns.cardTiers = tiers

tiers.FIELD = { N = "need", G = "greed", R = "roll", X = "pass" }

-- Roll wears the native dice; Need wears the ticket (returned as { texture, round }).
local ART = {
	G = "lootroll-toast-icon-greed-up",
	R = "lootroll-toast-icon-need-up",
	X = "lootroll-toast-icon-pass-up",
}
local HIGHLIGHT = {
	G = "lootroll-toast-icon-greed-highlight",
	R = "lootroll-toast-icon-need-highlight",
	X = "lootroll-toast-icon-pass-highlight",
}
local HIGHLIGHT_FALLBACK = "lootroll-toast-icon-greed-highlight"

local function hasAtlas(name)
	return name ~= nil and _G.C_Texture ~= nil and C_Texture.GetAtlasInfo ~= nil and C_Texture.GetAtlasInfo(name) ~= nil
end

-- The art of one tier: Need returns { texture, round }, the rest { atlas, highlight }.
function tiers.art(key)
	if key == "N" then
		return { texture = 134481, round = true }
	end
	local highlight = HIGHLIGHT[key]
	return { atlas = ART[key], highlight = hasAtlas(highlight) and highlight or HIGHLIGHT_FALLBACK }
end

-- Tooltips open below the card, or above it when the card rests in the lower half.
function tiers.tipPlacement(cardFrame)
	local _, cy = cardFrame:GetCenter()
	local scale = cardFrame:GetEffectiveScale()
	local screen = UIParent:GetHeight() * UIParent:GetEffectiveScale()
	local secret = _G.issecretvalue and _G.issecretvalue(cy)
	if cy and not secret and cy * scale < screen / 2 then
		return { frame = cardFrame, point = "BOTTOM", relativePoint = "TOP", y = 10 }
	end
	return { frame = cardFrame, point = "TOP", relativePoint = "BOTTOM", y = -10 }
end

-- One 28 unit icon button with its art, additive highlight, checkmark, tooltip and press feedback.
-- Need swaps the native icon for the ticket-in-ring; the footprint and everything else match.
local function build(content, card, tier)
	local button = CreateFrame("Button", nil, content)
	local size = tiers.ICON
	button:SetSize(size, size)
	button.tier = tier.key
	local art = tiers.art(tier.key)
	if art.round then
		local tex = button:CreateTexture(nil, "ARTWORK")
		tex:SetSize(20, 20)
		tex:SetPoint("CENTER", button, "CENTER", 0, 0)
		tex:SetTexture(art.texture)
		tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		button.art = tex
		UIStyle.RingIcon(tex, button, { tint = "bronze4" })
		button.ring = tex.ftRing
	else
		button.art = button:CreateTexture(nil, "ARTWORK")
		button.art:SetSize(size, size)
		button.art:SetPoint("CENTER", button, "CENTER", 0, 0)
		button.art:SetAtlas(art.atlas)
		button.highlight = button:CreateTexture(nil, "OVERLAY")
		button.highlight:SetAtlas(art.highlight)
		button.highlight:SetBlendMode("ADD")
		button.highlight:SetAllPoints(button)
		button.highlight:SetAlpha(0)
	end
	button.check = button:CreateTexture(nil, "OVERLAY", nil, 2)
	button.check:SetAtlas(tiers.CHECK)
	button.check:SetSize(15, 13)
	button.check:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", 0, 0)
	button.check:Hide()
	button.padFocusDisabled = true
	button.padActivate = function(self)
		if self:IsEnabled() then
			self:Click("LeftButton")
		elseif self.reason then
			ns.print(self.reason)
		end
	end
	if button.SetMotionScriptsWhileDisabled then
		button:SetMotionScriptsWhileDisabled(true)
	end
	button:SetScript("OnEnter", function(self)
		self.isHot = true
		if self.highlight then
			self.highlight:SetAlpha(self:IsEnabled() and 1 or 0)
		elseif self.ring and self.ring.SetVertexColor then
			self.ring:SetVertexColor(UIStyle.Color(self:IsEnabled() and "goldHighlight" or "dim"))
		end
		if self.onHot then
			self:onHot(true)
		end
	end)
	button:SetScript("OnLeave", function(self)
		self.isHot = false
		if self.highlight then
			self.highlight:SetAlpha(0)
		elseif self.ring and self.ring.SetVertexColor then
			self.ring:SetVertexColor(UIStyle.Color((self:IsEnabled() or self.selected) and "bronze4" or "dim"))
		end
		if self.onHot then
			self:onHot(false)
		end
	end)
	button:SetScript("OnMouseDown", function(self)
		if self:IsEnabled() and self.art then
			self.art:SetPoint("CENTER", self, "CENTER", 0, -1)
		end
	end)
	button:SetScript("OnMouseUp", function(self)
		if self.art then
			self.art:SetPoint("CENTER", self, "CENTER", 0, 0)
		end
	end)
	button:SetScript("OnClick", function()
		local ok, why = card.vote(tier.key)
		if not ok and why then
			ns.print(why)
		end
	end)
	button.tipAnchor = function()
		return tiers.tipPlacement(content:GetParent())
	end
	ns.tooltips.bind(button, function(self)
		local state = card.tierState(ns.draw.current)[self.tier]
		ns.tooltips.tier(self, self.tier, state and not state.enabled and state.reason or nil)
	end)
	return button
end

-- Build the four icons under `content`; returns them keyed by tier key.
function tiers.build(content, card)
	local buttons = {}
	for _, tier in ipairs(card.TIERS) do
		buttons[tier.key] = build(content, card, tier)
	end
	return buttons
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
		-- snap-ok: the dim paints a declared or locked state, repainted once per refresh
		button.art:SetAlpha(dim and 0.4 or 1)
		if button.ring then
			if button.ring.SetDesaturated then
				button.ring:SetDesaturated(dim)
			end
			button.ring:SetAlpha(dim and 0.4 or 1)
			if button.ring.SetVertexColor then
				button.ring:SetVertexColor(
					UIStyle.Color(dim and "dim" or (button.isHot and "goldHighlight" or "bronze4"))
				)
			end
		end
		button.check:SetShown(s.chosen == true)
	end
end
