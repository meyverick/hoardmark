-- recovery_prompt.lua -- peripheral top-left Track B recovery card (DefaultPanelTemplate +
-- InsetFrameTemplate) for a newly promoted Master Looter and trial-account notice:
-- UIStyle.Watch(0.25 combat mute), UIFocus navigation + PADBACK Move mode, and footer legend.

local ns = _G.Hoardmark
local UIStyle, UIFocus = ns.UIStyle, ns.UIFocus

local prompt = { WIDTH = 380, HEIGHT = 204, DEFAULT_POS = { point = "TOPLEFT", x = 32, y = -140 } }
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

local function refreshLegend(window)
	if window.legend and window.focus then
		window.legend:Set(window.focus:LegendEntries({
			{ button = "PAD1", key = "Enter", verb = "Select" },
			{ button = "PAD2", key = "Esc", verb = "Dismiss" },
		}))
	end
end

function prompt.build()
	if prompt.window then
		return prompt.window
	end
	local window = UIStyle.CreateWindow(
		"HoardmarkRecovery",
		prompt.WIDTH,
		prompt.HEIGHT,
		"Recover Standings",
		ns.settings.windowSave("recovery"),
		prompt.DEFAULT_POS,
		{ portrait = false }
	)
	prompt.window = ns.ui.track(window)
	window:SetFrameStrata("DIALOG")
	UIStyle.FitToScreen(window, prompt.WIDTH, prompt.HEIGHT, window.save)
	UIStyle.Watch(window, false)
	local content = window.content
	window.text = UIStyle.Text(content, "body", "text")
	window.text:SetPoint("TOPLEFT", content, "TOPLEFT", 6, -10)
	window.text:SetPoint("TOPRIGHT", content, "TOPRIGHT", -6, -10)
	window.text:SetHeight(68)
	window.text:SetJustifyH("LEFT")
	window.text:SetJustifyV("TOP")
	window.text:SetWordWrap(true)
	local rule = UIStyle.Mark(content, "ARTWORK", "edge", 0.25)
	rule:SetPoint("BOTTOMLEFT", content, "BOTTOMLEFT", 4, 38)
	rule:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -4, 38)
	rule:SetHeight(1)
	window.rule = rule
	window.later = UIStyle.CreateButton(content, "Not Now", 96, function()
		UIStyle.Dismiss(window)
	end, { combat = true })
	window.recover = UIStyle.CreateButton(content, "Recover", 112, function()
		ns.recovery.accept()
		prompt.refresh()
	end, { primary = true })
	window.later:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -4, 4)
	window.recover:SetPoint("RIGHT", window.later, "LEFT", -8, 0)
	local base = window.shell
			and ((type(window.shell.NineSlice) == "table" and window.shell.NineSlice.GetFrameLevel and window.shell.NineSlice:GetFrameLevel()) or window.shell:GetFrameLevel())
		or window:GetFrameLevel()
	window.legend = UIStyle.CreateLegend(window)
	window.legend:SetFrameLevel(base + 10)
	window.legend:SetPoint("BOTTOMLEFT", window, "BOTTOMLEFT", 10, 4)
	window.legend:SetPoint("BOTTOMRIGHT", window, "BOTTOMRIGHT", -10, 4)
	local fm = UIFocus.New(window)
	fm:AddZone("actions", { window.recover, window.later }, 2)
	fm:SetDefault(window.recover)
	fm:PushBack(function()
		UIStyle.Dismiss(window)
	end)
	fm:Bind("PADBACK", function()
		if fm:BeginMove(window.save, window.default) then
			refreshLegend(window)
		end
	end, "Move Window", { padOnly = true })
	local close = fm.Close
	function fm:Close()
		close(self)
		refreshLegend(window)
	end
	window.focus = fm
	refreshLegend(window)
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
	if window.focus then
		window.focus:SetDefault(canAccept and window.recover or window.later)
	end
	refreshLegend(window)
end

function prompt.show()
	if ns.tool and ns.tool.collapse then
		ns.tool.collapse()
	elseif ns.tool and ns.tool.window and ns.tool.window:IsShown() then
		UIStyle.Dismiss(ns.tool.window)
	end
	local window = prompt.build()
	UIStyle.Open(window)
	prompt.refresh()
end

ns.on("RECOVERY_NEEDED", prompt.show)
ns.on("RECOVERY_DONE", function()
	prompt.refresh()
	if prompt.window and prompt.window:IsShown() and not ns.session.isPartial() then
		UIStyle.Dismiss(prompt.window)
	end
end)
-- Losing the role closes the prompt without applying anything.
ns.on("ROLE_LOST", function()
	if prompt.window and prompt.window:IsShown() then
		UIStyle.Dismiss(prompt.window)
	end
end)
ns.on("PLAYER_LOGIN", function()
	if ns.isTrial() then
		ns.print("trial account: standings and chat lines only, no addon messages")
	end
end)
