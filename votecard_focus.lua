-- votecard_focus.lua -- PadNav controller and keyboard focus on the live vote card. Focus
-- steps in on card click and never on spawn. Spatial order: the header tier row
-- (Need, Greed, Roll, Pass), the Voters collapse plate, the voters table rows
-- (D-pad scrolls), then the Rows slider (grab, step, release). Disabled tiers stay
-- focusable and PAD1 prints their reason; PAD2 / Escape only releases focus, leaving
-- the card on screen for mouse voting. Dormant outside Gamepad UI: a mouse press wakes
-- controller focus only in Gamepad UI style. Escape releases through a small proxy
-- frame registered in UISpecialFrames and shown only while the card holds controller
-- focus, so the card itself never captures the keyboard.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle
local PadNav = ns.PadNav

local ESCAPE_PROXY_NAME = "HoardmarkVoteCardEscape"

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

local function sliderCurrent(frame, current)
	return current ~= nil
		and frame.rowsSlider ~= nil
		and (current == frame.rowsSlider or current == frame.rowsSlider.slider or current == frame.rowsSlider.holder)
end

function focus.attach(frame)
	if not (PadNav and PadNav.Attach) then
		return
	end
	local proxy = CreateFrame("Frame", ESCAPE_PROXY_NAME, UIParent)
	proxy:SetSize(1, 1)
	if proxy.EnableMouse then
		proxy:EnableMouse(false)
	end
	if UIStyle.RegisterEscape then
		UIStyle.RegisterEscape(ESCAPE_PROXY_NAME)
	end
	focus.escapeProxy = proxy
	local function release()
		focus.held = false
		if focus.pad and focus.pad.SetListening then
			focus.pad:SetListening(false)
		end
		if proxy:IsShown() then
			proxy:Hide()
		end
	end
	proxy:SetScript("OnHide", release)
	local pad = PadNav.Attach(frame, {
		close = release,
		start = function()
			return focus.defaultControl or frame.pass
		end,
		replaceHints = true,
		hints = function(current, grabbed)
			-- One label per button for the current state: PAD1 grabs a focused
			-- slider or votes elsewhere, both buttons finish a grab, and PAD2
			-- otherwise releases card focus.
			local pad1, pad2 = "Vote", "Release"
			if grabbed ~= nil then
				pad1, pad2 = "Done", "Done"
			elseif sliderCurrent(frame, current) then
				pad1, pad2 = "Grab", "Release"
			end
			return {
				UIStyle.KeyText("PAD1") .. " " .. pad1,
				UIStyle.KeyText("PAD2") .. " " .. pad2,
			}
		end,
		noAutoFocus = true,
	})
	focus.pad = pad
	frame:SetScript("OnMouseDown", function()
		if not UIStyle.IsGamepadUI() then
			return
		end
		focus.held = true
		if focus.pad and focus.pad.SetListening then
			focus.pad:SetListening(true)
			focus.pad:Focus(focus.defaultControl or frame.pass)
		end
		proxy:Show()
		focus.rebuild()
	end)
	frame:HookScript("OnHide", function()
		focus.held = false
		if proxy:IsShown() then
			proxy:Hide()
		end
	end)
	focus.rebuild()
end

ns.on("DRAW_LOCKED", function()
	if ns.cardView and ns.cardView.frame then
		focus.rebuild()
	end
end)
