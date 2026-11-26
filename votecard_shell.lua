-- votecard_shell.lua -- unified FlareUI dark chamfered bronze overlay for the vote card
-- (416x114 with integrated right Tickets column, #0D0A08 @ 0.95 + thick_border.tga).

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local shell = {
	NAME = "HoardmarkVoteCard",
	WIDTH = 416,
	HEIGHT = 114,
	TAB_WIDTH = 76,
	DEFAULT_POS = { point = "TOPRIGHT", x = -102, y = -172 },
}
ns.cardShell = shell

function shell.build(save)
	local frame =
		UIStyle.CreateOverlay(UIParent, shell.WIDTH, shell.HEIGHT, { name = shell.NAME, strata = "HIGH", alpha = 0.95 })
	frame.save, frame.default = save or {}, shell.DEFAULT_POS
	local content = CreateFrame("Frame", nil, frame)
	content:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -shell.TAB_WIDTH, 0)
	content:SetFrameLevel(frame:GetFrameLevel() + 2)
	frame.content = content

	local divider = UIStyle.Line(frame, "ARTWORK", 0.35)
	divider:SetWidth(1)
	divider:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -shell.TAB_WIDTH, -10)
	divider:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -shell.TAB_WIDTH, 10)
	frame.divider = divider

	local tab = CreateFrame("Frame", nil, frame)
	tab:SetPoint("TOPLEFT", frame, "TOPRIGHT", -shell.TAB_WIDTH, 0)
	tab:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	frame.tab = tab

	UIStyle.FitToScreen(frame, shell.WIDTH, shell.HEIGHT, frame.save)
	UIStyle.MakeMovable(frame, frame, frame.save, shell.DEFAULT_POS)
	UIStyle.Watch(frame, false)
	return frame
end
