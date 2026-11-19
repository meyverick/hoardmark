-- minimap.lua -- movable Blizzard 1.60.1 Minimap beacon (HoardmarkBeacon): native
-- UI-HUD-Minimap-Frame-Cycle ring chrome (with ring.tga fallback), masked icon, 60ms tactile
-- press, single 300ms glow.tga swell on collapsed draw, 0.25 combat mute, and frame.onHot tooltips.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local button = {
	frame = nil,
	collapsed = false,
	DEFAULT_POS = { point = "TOPRIGHT", x = -212, y = -28 },
}
ns.minimapButton = button

local SIZE, ICON, BORDER, GLOW = 34, 22, 44, 50

function button.tooltipLines()
	local shown = ns.tool.window and ns.tool.window:IsShown() and not ns.tool.window.dismissing
	local lines = { shown and "Hide Hoardmark (/hoardmark)" or "Open Hoardmark (/hoardmark)" }
	if button.collapsed then
		lines[#lines + 1] = "A draw is open; the window is collapsed"
	end
	if not ns.canHost() then
		lines[#lines + 1] = "Standings and logs only (not the Master Looter)"
	end
	return lines
end

-- Single eased 300ms glow swell on collapsed draw (zero looping BOUNCE pulse).
function button.setCollapsed(value)
	button.collapsed = value == true
	local frame = button.frame
	if not frame then
		return
	end
	local glow = frame.glow
	if button.collapsed then
		glow:Show()
		UIStyle.TweenValue(glow, "swell", 0, 1, 0.3, function(p)
			local peak = p < 0.5 and (p * 2 * 0.9) or (0.9 - (p - 0.5) * 2 * 0.45)
			glow:SetAlpha(peak)
		end)
	else
		UIStyle.StopTween(glow, "swell")
		UIStyle.TweenValue(glow, "swell", glow:GetAlpha() or 0, 0, UIStyle.MOTION.hoverOut, function(a)
			glow:SetAlpha(a)
		end, function()
			if not button.collapsed then
				glow:Hide()
			end
		end)
	end
	if frame.isHot and frame.onHot then
		frame:onHot(true)
	end
end

function button.place()
	if not button.frame then
		return
	end
	UIStyle.Place(button.frame, ns.settings.windowSave("minimap"), button.DEFAULT_POS)
end

function button.init()
	if button.frame then
		return
	end
	local frame = CreateFrame("Button", "HoardmarkBeacon", UIParent)
	frame:SetSize(SIZE, SIZE)
	frame:SetFrameStrata("MEDIUM")

	frame.icon = frame:CreateTexture(nil, "ARTWORK")
	frame.icon:SetTexture("Interface\\AddOns\\Hoardmark\\media\\icon.tga")
	frame.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	frame.icon:SetSize(ICON, ICON)
	frame.icon:SetPoint("CENTER", frame, "CENTER", 0, 0)
	local mask = frame.CreateMaskTexture and frame.icon.AddMaskTexture and frame:CreateMaskTexture()
	if mask then
		mask:SetAllPoints(frame)
		local hasMask = _G.C_Texture
			and _G.C_Texture.GetAtlasInfo
			and _G.C_Texture.GetAtlasInfo("ui-hud-minimap-frame-generic-mask")
		if hasMask and mask.SetAtlas then
			mask:SetAtlas("ui-hud-minimap-frame-generic-mask")
		else
			mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
		end
		frame.icon:AddMaskTexture(mask)
		frame.mask = mask
	end
	local hasRingAtlas = _G.C_Texture
		and _G.C_Texture.GetAtlasInfo
		and _G.C_Texture.GetAtlasInfo("UI-HUD-Minimap-Frame-Cycle")
	if hasRingAtlas and frame.CreateTexture then
		local ring = UIStyle.NoSnap(frame:CreateTexture(nil, "OVERLAY", nil, 1))
		ring:SetAtlas("UI-HUD-Minimap-Frame-Cycle")
		ring:SetSize(BORDER, BORDER)
		ring:SetPoint("CENTER", frame, "CENTER", 0, 0)
		ring:SetVertexColor(1, 1, 1, 0.96)
		frame.ring = ring
	else
		frame.ring = UIStyle.Tex(frame, "ring.tga", "edge", 0.9, "OVERLAY", 1)
		frame.ring:SetAllPoints(frame)
	end
	frame.ringAccent = UIStyle.Tex(frame, "ring.tga", "accent", 0, "OVERLAY", 2)
	frame.ringAccent:SetSize(SIZE + 2, SIZE + 2)
	frame.ringAccent:SetPoint("CENTER", frame, "CENTER", 0, 0)
	frame.glow = UIStyle.Tex(frame, "glow.tga", "accent", 0, "OVERLAY", 3)
	frame.glow:SetSize(GLOW, GLOW)
	frame.glow:SetPoint("CENTER", frame, "CENTER", 0, 0)
	frame.glow:Hide()
	local hoverGlow = UIStyle.Tex(frame, "glow.tga", "focus", 0, "HIGHLIGHT")
	hoverGlow:SetSize(SIZE + 10, SIZE + 10)
	hoverGlow:SetPoint("CENTER", frame, "CENTER", 0, 0)
	frame.hoverGlow = hoverGlow

	UIStyle.Interactive(frame, function(self, hot)
		if hasRingAtlas then
			local r, g, b = UIStyle.Color("accent")
			self.ringAccent:SetVertexColor(r, g, b, hot * 0.85)
		else
			local r1, g1, b1 = UIStyle.Color("edge")
			local r2, g2, b2 = UIStyle.Color("accent")
			self.ring:SetVertexColor(r1 + (r2 - r1) * hot, g1 + (g2 - g1) * hot, b1 + (b2 - b1) * hot, 0.9)
		end
		self.ringAccent.alpha = hot * 0.85
		-- snap-ok: driven by eased UIStyle.Interactive hot value
		self.hoverGlow:SetAlpha(hot * 0.45)
	end)
	UIStyle.Pressable(frame, frame.icon)
	ns.tooltips.bind(frame, function(self)
		ns.tooltips.beacon(self, button.tooltipLines())
	end)
	frame:HookScript("OnHide", function(self)
		self:SetHot(false)
	end)
	frame:SetScript("OnClick", function()
		ns.tool.toggle()
		button.setCollapsed(false)
		if frame.isHot and frame.onHot then
			frame:onHot(true)
		end
	end)
	local save = ns.settings.windowSave("minimap")
	UIStyle.Scalable(frame, save)
	UIStyle.MakeMovable(frame, frame, save, button.DEFAULT_POS)
	UIStyle.Watch(frame, false)
	button.frame = frame
end

ns.on("PLAYER_LOGIN", button.init)
ns.on("DRAW_STARTED", function()
	button.setCollapsed(true)
end)
ns.on("DRAW_FINISHED", function()
	button.setCollapsed(false)
end)
