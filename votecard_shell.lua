-- votecard_shell.lua -- unified FlareUI dark chamfered bronze overlay for the live vote card
-- (560 wide, #0D0A08 @ 0.95 + thick_border.tga): header with item socket, name box and tier
-- row, countdown capsule, voters table and footer. No ticket dock, divider, title or close.
-- The view (votecard_view) owns the height: it grows downward from the top anchor as the
-- visible row count changes.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local shell = {
	NAME = "HoardmarkVoteCard",
	WIDTH = 560,
	HEIGHT = 200,
	DEFAULT_POS = { point = "TOPRIGHT", x = -102, y = -172 },
}
ns.cardShell = shell

function shell.build(save)
	local frame =
		UIStyle.CreateOverlay(UIParent, shell.WIDTH, shell.HEIGHT, { name = shell.NAME, strata = "HIGH", alpha = 0.95 })
	frame.save, frame.default = save or {}, shell.DEFAULT_POS
	local content = CreateFrame("Frame", nil, frame)
	content:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	content:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
	content:SetFrameLevel(frame:GetFrameLevel() + 2)
	frame.content = content

	UIStyle.FitToScreen(frame, shell.WIDTH, shell.HEIGHT, frame.save)
	UIStyle.MakeMovable(frame, frame, frame.save, shell.DEFAULT_POS)
	UIStyle.Watch(frame, false)
	return frame
end
