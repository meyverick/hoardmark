-- minimap.lua -- real Blizzard 1.60.1 Minimap button (HoardmarkMinimapButton) & Addon
-- Compartment callbacks: Minimap rim orbit, combat-locked drag, FlareUI RingIcon chrome,
-- UI-HUD-Minimap-Frame-Cycle collapsed glow + UIStyle.Flash, 0.25 combat mute, and tooltips.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local button = {
	frame = nil,
	collapsed = false,
	DEFAULT_ANGLE = 225,
}
ns.minimapButton = button

local SIZE = 32
local ICON_SIZE = 22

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

local function renderTooltip(tip)
	tip:SetText("Hoardmark")
	for _, line in ipairs(button.tooltipLines()) do
		tip:AddLine(line)
	end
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
	if button.frame and button.frame.Place then
		button.frame:Place()
	end
end

function button.init()
	if button.frame then
		return
	end
	local frame = UIStyle.CreateMinimapButton("HoardmarkMinimapButton", {
		icon = "Interface\\AddOns\\Hoardmark\\media\\icon.tga",
		size = SIZE,
		iconSize = ICON_SIZE,
		defaultAngle = button.DEFAULT_ANGLE,
		save = ns.settings.windowSave("minimap"),
		onClick = function()
			ns.tool.toggle()
			button.setCollapsed(false)
			local selfFrame = button.frame
			if selfFrame and selfFrame.isHot and selfFrame.onHot then
				selfFrame:onHot(true)
			end
		end,
		tooltip = renderTooltip,
		tooltipAnchor = "ANCHOR_BOTTOMLEFT",
	})

	local glow = frame:CreateTexture(nil, "OVERLAY", nil, 3)
	glow:SetAllPoints(frame)
	glow:SetAtlas("UI-HUD-Minimap-Frame-Cycle", false)
	glow:SetVertexColor(UIStyle.Color("goldHighlight"))
	glow:SetBlendMode("ADD")
	glow:Hide()
	frame.glow = glow

	button.frame = frame
end

-- Blizzard Addon Compartment entry points (## AddonCompartmentFunc* in Hoardmark.toc).
_G.Hoardmark_OnAddonCompartmentClick = function()
	ns.tool.toggle()
	button.setCollapsed(false)
end

_G.Hoardmark_OnAddonCompartmentEnter = function(_, menuButtonFrame)
	local tip = UIStyle.OwnGameTooltip(menuButtonFrame, "ANCHOR_LEFT")
	if not tip then
		return
	end
	renderTooltip(tip)
	if tip.Show then
		tip:Show()
	end
end

_G.Hoardmark_OnAddonCompartmentLeave = function(_, menuButtonFrame)
	local tip = _G.GameTooltip
	if not tip then
		return
	end
	local owned = not menuButtonFrame
		or (tip.IsOwned and tip:IsOwned(menuButtonFrame))
		or (tip.GetOwner and tip:GetOwner() == menuButtonFrame)
		or (tip.IsOwned == nil and tip.GetOwner == nil)
	if owned and tip.Hide then
		tip:Hide()
	end
end

ns.on("PLAYER_LOGIN", button.init)
ns.on("DRAW_STARTED", function()
	button.setCollapsed(true)
end)
ns.on("DRAW_FINISHED", function()
	button.setCollapsed(false)
end)
