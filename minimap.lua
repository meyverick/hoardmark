-- minimap.lua -- movable Blizzard 1.60.1 Minimap beacon (HoardmarkBeacon): FlareUI RingIcon
-- chrome, masked icon, single UIStyle.Flash pulse on collapsed draw, 0.25 combat mute, and frame.onHot tooltips.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local button = {
	frame = nil,
	collapsed = false,
	DEFAULT_POS = { point = "TOPRIGHT", x = -212, y = -28 },
}
ns.minimapButton = button

local SIZE = 34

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

function button.setCollapsed(value)
	button.collapsed = value == true
	local frame = button.frame
	if not frame then
		return
	end
	if button.collapsed then
		if frame.glow then
			frame.glow:Show()
		end
		UIStyle.Flash(frame)
	elseif frame.glow then
		frame.glow:Hide()
	end
	if frame.isHot and frame.onHot then
		frame:onHot(true)
	end
end

function button.place()
	if not button.frame then
		return
	end
	local save = ns.settings.windowSave("minimap")
	local pos = (save and save.point and save) or button.DEFAULT_POS
	button.frame:ClearAllPoints()
	button.frame:SetPoint(pos.point or "TOPRIGHT", UIParent, pos.point or "TOPRIGHT", pos.x or -212, pos.y or -28)
end

function button.init()
	if button.frame then
		return
	end
	local frame = CreateFrame("Button", "HoardmarkBeacon", UIParent)
	frame:SetSize(SIZE, SIZE)
	frame:SetFrameStrata("MEDIUM")

	local icon = frame:CreateTexture(nil, "ARTWORK")
	icon:SetSize(22, 22)
	icon:SetPoint("CENTER", frame, "CENTER", 0, 0)
	icon:SetTexture("Interface\\AddOns\\Hoardmark\\media\\icon.tga")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	UIStyle.RingIcon(icon, frame, { tint = "bronze4" })
	frame.icon = icon
	frame.ring = icon.ftRing

	local glow = frame:CreateTexture(nil, "OVERLAY", nil, 3)
	glow:SetSize(SIZE + 8, SIZE + 8)
	glow:SetPoint("CENTER", frame, "CENTER", 0, 0)
	glow:SetAtlas("UI-HUD-Minimap-Frame-Cycle", false)
	glow:SetVertexColor(UIStyle.Color("goldHighlight"))
	glow:SetBlendMode("ADD")
	glow:Hide()
	frame.glow = glow

	frame:SetScript("OnEnter", function(self)
		self.isHot = true
		if self.ring and self.ring.SetVertexColor then
			self.ring:SetVertexColor(UIStyle.Color("goldHighlight"))
		end
		if self.onHot then
			self:onHot(true)
		end
	end)
	frame:SetScript("OnLeave", function(self)
		self.isHot = false
		if self.ring and self.ring.SetVertexColor then
			self.ring:SetVertexColor(UIStyle.Color("bronze4"))
		end
		if self.onHot then
			self:onHot(false)
		end
	end)
	ns.tooltips.bind(frame, function(self)
		ns.tooltips.beacon(self, button.tooltipLines())
	end)
	frame:HookScript("OnHide", function(self)
		self.isHot = false
		if self.onHot then
			self:onHot(false)
		end
	end)
	frame:SetScript("OnClick", function()
		ns.tool.toggle()
		button.setCollapsed(false)
		if frame.isHot and frame.onHot then
			frame:onHot(true)
		end
	end)
	local save = ns.settings.windowSave("minimap")
	UIStyle.FitToScreen(frame, SIZE, SIZE, save)
	UIStyle.MakeMovable(frame, frame, save, button.DEFAULT_POS)
	UIStyle.Watch(frame, false)
	button.frame = frame
	button.place()
end

ns.on("PLAYER_LOGIN", button.init)
ns.on("DRAW_STARTED", function()
	button.setCollapsed(true)
end)
ns.on("DRAW_FINISHED", function()
	button.setCollapsed(false)
end)
