-- votecard_focus.lua -- PadNav controller and keyboard focus on the vote overlay. Focus steps
-- in on card click and never on spawn. D-pad, arrows, or stick walk the 2x2 tier grid
-- (Need Greed / Roll Pass); PAD1 votes the focused tier, PAD2 / Escape only releases focus,
-- leaving the overlay on screen for mouse voting.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle
local PadNav = ns.PadNav

local focus = { held = false, defaultControl = nil }
ns.cardFocus = focus

function focus.rebuild()
	local frame = ns.cardView and ns.cardView.frame
	if not frame then
		return
	end
	local def = frame.pass
	for _, key in ipairs({ "N", "G", "R", "X" }) do
		local b = frame.tiers[key]
		if b and b:IsEnabled() then
			def = b
			break
		end
	end
	focus.defaultControl = def
	if focus.held and focus.pad and focus.pad.IsListening and focus.pad:IsListening() then
		focus.pad:Revalidate()
	end
end

function focus.attach(frame)
	if not (PadNav and PadNav.Attach) then
		return
	end
	local pad = PadNav.Attach(frame, {
		close = function()
			focus.held = false
			if focus.pad and focus.pad.SetListening then
				focus.pad:SetListening(false)
			end
		end,
		start = function()
			return focus.defaultControl or frame.pass
		end,
		replaceHints = true,
		hints = function()
			return {
				UIStyle.KeyText("PAD1") .. " Vote",
				UIStyle.KeyText("PAD2") .. " Release",
			}
		end,
		noAutoFocus = true,
	})
	focus.pad = pad
	frame:SetScript("OnMouseDown", function()
		focus.held = true
		if focus.pad and focus.pad.SetListening then
			focus.pad:SetListening(true)
			focus.pad:Focus(focus.defaultControl or frame.pass)
		end
		focus.rebuild()
	end)
	frame:HookScript("OnHide", function()
		focus.held = false
	end)
	focus.rebuild()
end

ns.on("DRAW_LOCKED", function()
	if ns.cardView and ns.cardView.frame then
		focus.rebuild()
	end
end)
