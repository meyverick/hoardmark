-- recovery_prompt.lua -- peripheral top-left FlareUI dark chamfered bronze recovery overlay
-- (`380x196`, `DIALOG`) for a newly promoted Master Looter and trial-account notice:
-- `UIStyle.CreateOverlay`, `UISpecialFrames`, `UIPanelCloseButtonNoScripts`, `UIStyle.ActionRow`,
-- `UIStyle.Watch` (0.25 combat mute), and `PadNav`.

local ns = _G.Hoardmark
local UIStyle, PadNav = ns.UIStyle, ns.PadNav

local prompt = { WIDTH = 380, HEIGHT = 196, DEFAULT_POS = { point = "TOPLEFT", x = 32, y = -140 } }
ns.recoveryPrompt = prompt

-- The line the prompt shows for the current recovery state.
function prompt.message()
	if ns.isTrial() then
		return "Trial accounts cannot host Hoardmark. You can read standings and chat lines."
	end
	local state = ns.recovery.state
	if state == "needed" then
		return "You are now the Master Looter. Recover the night's standings from the group before the first draw?"
	elseif state == "waiting" then
		return "Asking the group for the newest copy of the standings..."
	elseif state == "ready" and ns.session.isPartial() then
		return "Recovered from a partial copy: members who are not here may be missing. Export soon."
	end
	return ""
end

local function closePrompt(window)
	if window and window:IsShown() then
		UIStyle.Play("hudClose")
		window:Hide()
	end
end

function prompt.build()
	if prompt.window then
		return prompt.window
	end
	local save = ns.settings.windowSave("recovery")
	local window = UIStyle.CreateOverlay(UIParent, prompt.WIDTH, prompt.HEIGHT, {
		name = "HoardmarkRecovery",
		strata = "DIALOG",
		alpha = 0.95,
	})
	window:SetToplevel(true)
	window:SetClampedToScreen(true)
	window:EnableMouse(true)
	window.save = save
	UIStyle.RegisterEscape("HoardmarkRecovery")
	prompt.window = ns.ui.track(window)
	UIStyle.FitToScreen(window, prompt.WIDTH, prompt.HEIGHT, save)
	UIStyle.Watch(window, false)

	window.title = UIStyle.Text(window, "title", "LEFT")
	window.title:SetTextColor(UIStyle.Color("titleYellow"))
	window.title:SetPoint("TOPLEFT", window, "TOPLEFT", 14, -12)
	window.title:SetPoint("TOPRIGHT", window, "TOPRIGHT", -42, -12)
	window.title:SetText("Recover Standings")

	local close = CreateFrame("Button", nil, window, "UIPanelCloseButtonNoScripts")
	close:SetSize(28, 28)
	close:SetPoint("TOPRIGHT", window, "TOPRIGHT", -6, -6)
	close:SetScript("OnClick", function()
		closePrompt(window)
	end)
	window.close = close

	local grip = CreateFrame("Frame", nil, window)
	grip:SetPoint("TOPLEFT", window, "TOPLEFT", 0, 0)
	grip:SetPoint("TOPRIGHT", window, "TOPRIGHT", -36, 0)
	grip:SetHeight(38)
	UIStyle.MakeMovable(window, grip, save, prompt.DEFAULT_POS)
	window.grip = grip

	local headerRule = UIStyle.Line(window, "ARTWORK", UIStyle.DRAWN.divider)
	headerRule:SetPoint("TOPLEFT", window, "TOPLEFT", 10, -40)
	headerRule:SetPoint("TOPRIGHT", window, "TOPRIGHT", -10, -40)
	window.headerRule = headerRule

	window.text = UIStyle.Text(window, "body", "LEFT")
	window.text:SetTextColor(UIStyle.Color("text"))
	window.text:SetPoint("TOPLEFT", window, "TOPLEFT", 14, -50)
	window.text:SetPoint("TOPRIGHT", window, "TOPRIGHT", -14, -50)
	window.text:SetHeight(82)
	window.text:SetJustifyV("TOP")
	window.text:SetWordWrap(true)

	local rule = UIStyle.Line(window, "ARTWORK", UIStyle.DRAWN.divider)
	rule:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", 10, 44)
	rule:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -10, 44)
	window.rule = rule

	window.later = UIStyle.CreateButton(window, "Not Now", 96, function()
		closePrompt(window)
	end, { combat = true, height = 24 })
	window.recover = UIStyle.CreateButton(window, "Recover", 112, function()
		ns.recovery.accept()
		prompt.refresh()
	end, { primary = true, height = 24 })
	UIStyle.ActionRow(window, window.recover, window.later, { gap = 8, right = -12, bottom = 10, height = 24 })

	if PadNav and PadNav.Attach then
		window.pad = PadNav.Attach(window, {
			close = function()
				closePrompt(window)
			end,
			start = function()
				return window.recover
			end,
		})
	end
	window:Hide()
	return window
end

function prompt.refresh()
	local window = prompt.window
	if not window then
		return
	end
	local canAccept = ns.recovery.state == "needed"
	window.text:SetText(prompt.message())
	window.recover:SetEnabled(canAccept)
end

function prompt.show()
	if ns.tool and ns.tool.collapse then
		ns.tool.collapse()
	elseif ns.tool and ns.tool.window and ns.tool.window:IsShown() then
		ns.tool.window:Hide()
	end
	local window = prompt.build()
	local wasShown = window:IsShown()
	window:Show()
	if not wasShown then
		UIStyle.Play("hudOpen")
	end
	UIStyle.Flash(window)
	prompt.refresh()
end

ns.on("RECOVERY_NEEDED", prompt.show)
ns.on("RECOVERY_DONE", function()
	prompt.refresh()
	if prompt.window and prompt.window:IsShown() and not ns.session.isPartial() then
		closePrompt(prompt.window)
	end
end)
-- Losing the role closes the prompt without applying anything.
ns.on("ROLE_LOST", function()
	closePrompt(prompt.window)
end)
ns.on("PLAYER_LOGIN", function()
	if ns.isTrial() then
		ns.print("trial account: standings and chat lines only, no addon messages")
	end
end)
