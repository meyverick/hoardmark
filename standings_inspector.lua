-- standings_inspector.lua -- right-pane Standings inspector: focus summary, signed -Need/+Need
-- actions, Step stepper, inline Amount + 1-80 char Reason confirmation (without leaving Standings),
-- the Counters section (Reset counters, Restore last backup), and the Raider Profile block.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local PAD = 10
local GAP = 6

local insp = {
	pane = nil,
	page = nil,
	focused = nil,
}
ns.standingsInspector = insp

local function C()
	return ns.standingsConfirm
end

local function place(frame, width, anchor, x, y)
	frame:SetWidth(width)
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, y)
end

local function headerLines()
	local row = insp.focused
	local head, sub = C().headerLines()
	if head then
		return head, sub
	end
	if row then
		return "Focus: " .. ns.standingsRows.displayName(row.name), string.format("%d Need", row.need or 0)
	end
	return "Focus: Select a raider", "Pick a raider on the left, then adjust Need or reset the counters."
end

local function refreshHeader()
	if not insp.title then
		return
	end
	local head, sub = headerLines()
	insp.title:SetText(head)
	insp.summary:SetText(sub)
end

-- Raider Profile block: the same full spec/profession/iLvl lines the row tooltip
-- shows, for the focused raider. Lives inside idleWrap, so inline confirmation
-- hides it and cancel/commit restores it with no extra plumbing.
local function refreshProfile()
	if not insp.profileHeader then
		return
	end
	local row = insp.focused
	if row then
		local entry, state, profsState = ns.standingsRows.profileFor(row)
		insp.profileSpec:SetText(ns.standingsRows.specLine(entry, state))
		insp.profileProfs:SetText(ns.standingsRows.profsLine(entry, profsState))
		insp.profileIlvl:SetText(ns.standingsRows.ilvlLine(row))
		insp.profileNeed:SetText("Need counter: " .. tostring(row.need or 0))
	else
		insp.profileSpec:SetText("Spec: not reported yet")
		insp.profileProfs:SetText("Professions: not reported yet")
		insp.profileIlvl:SetText("iLvl: not reported yet")
		insp.profileNeed:SetText("Need counter: 0")
	end
end

local function addText(parent, variant, color, y, text)
	local fs = UIStyle.Text(parent, variant, "LEFT")
	fs:SetTextColor(UIStyle.Color(color))
	fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	fs:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, y)
	if text then
		fs:SetText(text)
	end
	return fs
end

local function onMode(confirming)
	if insp.pane then
		insp.idleWrap:SetShown(not confirming)
		C().wrap:SetShown(confirming)
		-- The two-line confirm description in the summary would paint over the
		-- adjustment row, so those controls stand down while confirming.
		insp.needDown:SetShown(not confirming)
		insp.needUp:SetShown(not confirming)
		insp.stepLabel:SetShown(not confirming)
		insp.stepRow:SetShown(not confirming)
		refreshHeader()
	end
end

function insp.arm(spec)
	return C().arm(spec)
end

function insp.abort(silent)
	return C().cancel(silent)
end

function insp.commit()
	return C().applyPending()
end

function insp.pickPreset(preset)
	return C().pickPreset(preset)
end

function insp.layout()
	if not insp.pane then
		return
	end
	local w = math.max(250, (insp.pane:GetWidth() or 381) - (PAD * 2))
	local halfW = math.floor((w - GAP) / 2)
	place(insp.needDown, halfW, insp.pane, PAD, -48)
	place(insp.needUp, halfW, insp.pane, PAD + halfW + GAP, -48)
	insp.stepRow:SetWidth(math.max(180, w - 44))
	place(insp.resetBtn, w, insp.idleWrap, 0, -78)
	place(insp.restoreBtn, w, insp.idleWrap, 0, -104)
	C().layout()
end

function insp.sync(opts)
	insp.focused = opts and opts.focused or nil
	local host, canEdit = opts and opts.host == true, opts and opts.canEdit == true
	if C().pending and (not canEdit or not host) then
		C().cancel(true)
	end
	if not insp.pane then
		return
	end
	local target = insp.focused and insp.focused.name or nil
	insp.needDown:SetEnabled(canEdit and target ~= nil)
	insp.needUp:SetEnabled(canEdit and target ~= nil)
	insp.stepRow:SetEnabled(canEdit)
	insp.stepRow:Refresh()
	local loading = ns.session and ns.session.loading == true
	local resetOk = ns.actions and ns.actions.resetAvailability and ns.actions.resetAvailability()
	local restoreOk, restoreWhy = false, nil
	if ns.actions and ns.actions.restoreAvailability then
		restoreOk, restoreWhy = ns.actions.restoreAvailability()
	end
	insp.resetBtn:SetEnabled(resetOk == true and canEdit)
	insp.restoreBtn:SetEnabled(restoreOk == true and canEdit)
	-- The lock line names the refusal: with no backup to restore it says so, so a
	-- disabled Restore plate always carries its reason on screen.
	local lockText = ""
	if loading then
		lockText = "Standings are loading..."
	elseif ns.mut.drawOpen() then
		lockText = "Editing is locked while a draw is open."
	elseif not host then
		lockText = "Only the Master Looter can edit standings."
	elseif ns.handoff and ns.handoff.count and ns.handoff.count() > 0 then
		lockText = "A handoff is pending."
	elseif UIStyle.InCombat() then
		lockText = "Not available in combat."
	elseif restoreWhy == "No backup yet" then
		lockText = restoreWhy
	end
	insp.lock:SetText(lockText)
	refreshHeader()
	refreshProfile()
	if C().pending then
		C().syncButton()
	end
end

local IDLE_ACTIONS = {
	{ "resetBtn", "Reset counters", { kind = "reset" } },
	{ "restoreBtn", "Restore last backup", { kind = "restore" } },
}

local function buildIdleWrap(pane)
	local wrap = CreateFrame("Frame", nil, pane)
	wrap:SetPoint("TOPLEFT", pane, "TOPLEFT", PAD, -118)
	wrap:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -PAD, PAD)
	insp.idleWrap = wrap
	insp.hint = addText(wrap, "small", "dim", 0, "Use -Need / +Need on the Focus target, or reset the counters below.")
	insp.lock = addText(wrap, "small", "bad", -34)
	insp.countersHeader = addText(wrap, "small", "voice", -60, "Counters")
	insp.profileHeader = addText(wrap, "small", "voice", -176, "Raider Profile")
	insp.profileSpec = addText(wrap, "small", "text", -194)
	insp.profileSpec:SetHeight(16)
	insp.profileProfs = addText(wrap, "small", "text", -212)
	insp.profileProfs:SetHeight(28)
	if insp.profileProfs.SetWordWrap then
		insp.profileProfs:SetWordWrap(true)
	end
	insp.profileIlvl = addText(wrap, "small", "dim", -242)
	insp.profileIlvl:SetHeight(16)
	insp.profileNeed = addText(wrap, "small", "text", -260)
	insp.profileNeed:SetHeight(16)
	for _, a in ipairs(IDLE_ACTIONS) do
		local act = a[3]
		insp[a[1]] = UIStyle.CreateButton(wrap, a[2], 120, function()
			local ok, why = insp.arm(act)
			if not ok and why then
				insp.lock:SetText(why)
			end
		end)
	end
	-- Backwards-compatible alias: the reset control was the session button.
	insp.newSession = insp.resetBtn
	insp.sessionHeader = insp.countersHeader
end

function insp.build(pane, page, opts)
	insp.pane, insp.page = pane, page
	insp.title = UIStyle.Text(pane, "body", "LEFT")
	insp.title:SetTextColor(UIStyle.Color("titleYellow"))
	insp.title:SetPoint("TOPLEFT", pane, "TOPLEFT", PAD, -PAD)
	insp.title:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -PAD, -PAD)
	insp.summary = UIStyle.Text(pane, "small", "LEFT")
	insp.summary:SetTextColor(UIStyle.Color("dim"))
	insp.summary:SetPoint("TOPLEFT", pane, "TOPLEFT", PAD, -28)
	insp.summary:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -PAD, -28)
	for _, s in ipairs({
		{ "needDown", "-Need", -1 },
		{ "needUp", "+Need", 1 },
	}) do
		insp[s[1]] = UIStyle.CreateButton(pane, s[2], 100, function()
			insp.arm({
				kind = "adjust",
				target = insp.focused and insp.focused.name or nil,
				delta = s[3],
			})
		end)
	end
	insp.stepLabel = UIStyle.Text(pane, "goldSmall", "LEFT")
	insp.stepLabel:SetText("Step")
	insp.stepLabel:SetPoint("TOPLEFT", pane, "TOPLEFT", PAD, -86)
	insp.stepRow = UIStyle.CreateSlider(pane, {
		min = 0,
		max = ns.mut.STEP_MAX,
		step = 10,
		big = 50,
		half = true,
		format = function(v)
			return tostring(math.max(1, v))
		end,
		get = ns.mut.getStep,
		set = function(value)
			ns.mut.setStep(math.max(1, value))
		end,
	})
	insp.stepRow:SetPoint("TOPLEFT", pane, "TOPLEFT", PAD + 44, -82)
	buildIdleWrap(pane)
	local c = C().build(pane, {
		onMode = onMode,
		onCommit = opts and opts.onCommit,
		onCancel = opts and opts.onCancel,
	})
	insp.amount, insp.reason, insp.cancel, insp.confirm, insp.err = c.amountRow, c.reason, c.back, c.apply, c.err
	for i = 1, #ns.mut.PRESETS do
		insp["preset" .. i] = c["preset" .. i]
	end
	for _, k in ipairs({
		"needDown",
		"needUp",
		"stepRow",
		"resetBtn",
		"restoreBtn",
		"countersHeader",
		"profileHeader",
		"profileSpec",
		"profileProfs",
		"profileIlvl",
		"profileNeed",
		"amount",
		"reason",
		"cancel",
		"confirm",
	}) do
		pane[k] = insp[k]
	end
	for i = 1, #ns.mut.PRESETS do
		pane["preset" .. i] = insp["preset" .. i]
	end
	page.inspector = pane
	insp.layout()
	refreshHeader()
	refreshProfile()
	return insp
end
