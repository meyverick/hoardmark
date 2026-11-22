-- roundicon.lua -- one shared round icon: a masked disc inside the native minimap ring.
-- The beacon and the Need tier build through this helper so the ring, mask, fallbacks and
-- hover behavior stay identical in both places.

local ADDON, ns = ...
ADDON = ADDON or "Hoardmark"
ns = (ADDON == "Hoardmark" and _G.Hoardmark) or ns or _G.Hoardmark or _G[ADDON] or {}
local UIStyle = ns.UIStyle

-- A ticket-like square texture clipped to a disc inside the native minimap ring.
-- spec: { texture, coords?, disc?, ring?, tint? }. Returns a round table shaped like the
-- texture callers already drive: SetHot, SetDesaturated, SetAlpha, ClearAllPoints, SetPoint.
function UIStyle.RoundIcon(parent, spec)
	spec = spec or {}
	local disc, ringSize, tint = spec.disc or 22, spec.ring or 31, spec.tint or "accent"
	local round = {}
	local icon = parent:CreateTexture(nil, "ARTWORK")
	icon:SetTexture(spec.texture)
	if spec.coords then
		icon:SetTexCoord(spec.coords[1], spec.coords[2], spec.coords[3], spec.coords[4])
	end
	icon:SetSize(disc, disc)
	icon:SetPoint("CENTER", parent, "CENTER", 0, 0)
	round.icon = icon
	local mask = parent.CreateMaskTexture and icon.AddMaskTexture and parent:CreateMaskTexture()
	if mask then
		mask:SetAllPoints(icon)
		local hasMask = _G.C_Texture
			and _G.C_Texture.GetAtlasInfo
			and _G.C_Texture.GetAtlasInfo("ui-hud-minimap-frame-generic-mask")
		if hasMask and mask.SetAtlas then
			mask:SetAtlas("ui-hud-minimap-frame-generic-mask")
		else
			mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
		end
		icon:AddMaskTexture(mask)
		round.mask = mask
	end
	local ring, native = nil, false
	local hasRing = _G.C_Texture
		and _G.C_Texture.GetAtlasInfo
		and _G.C_Texture.GetAtlasInfo("UI-HUD-Minimap-Frame-Cycle")
	if hasRing and parent.CreateTexture then
		ring = UIStyle.NoSnap(parent:CreateTexture(nil, "OVERLAY", nil, 1))
		ring:SetAtlas("UI-HUD-Minimap-Frame-Cycle")
		ring:SetSize(ringSize, ringSize)
		ring:SetPoint("CENTER", parent, "CENTER", 0, 0)
		ring:SetVertexColor(1, 1, 1, 0.96)
		native = true
	else
		ring = UIStyle.Tex(parent, "ring.tga", "edge", 0.9, "OVERLAY", 1)
		ring:SetAllPoints(parent)
	end
	round.ring, round.nativeRing = ring, native
	local accent = UIStyle.Tex(parent, "ring.tga", tint, 0, "OVERLAY", 2)
	accent:SetSize(ringSize + 2, ringSize + 2)
	accent:SetPoint("CENTER", parent, "CENTER", 0, 0)
	round.accent = accent
	function round:SetHot(hot)
		local r, g, b = UIStyle.Color(tint)
		accent:SetVertexColor(r, g, b, hot * 0.85)
		accent.alpha = hot * 0.85
	end
	function round:SetDesaturated(flag)
		icon:SetDesaturated(flag)
		ring:SetDesaturated(flag)
	end
	-- snap-ok: state paint entry, repainted once per refresh like tiers.paint
	function round:SetAlpha(alpha)
		icon:SetAlpha(alpha) -- snap-ok: state paint
		ring:SetAlpha(alpha) -- snap-ok: state paint
	end
	function round:ClearAllPoints()
		icon:ClearAllPoints()
		ring:ClearAllPoints()
		accent:ClearAllPoints()
	end
	function round:SetPoint(point, rel, relPoint, x, y)
		icon:SetPoint(point, rel, relPoint, x, y)
		ring:SetPoint(point, rel, relPoint, x, y)
		accent:SetPoint(point, rel, relPoint, x, y)
	end
	return round
end
