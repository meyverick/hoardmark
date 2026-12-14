-- standings_inspector.lua -- right-pane Standings inspector: focus summary, signed -IP/+IP
-- actions, Step stepper, inline Amount + 1-80 char Reason confirmation (without leaving Standings),
-- New session, Import/Export entry, and the Raider Profile detail block.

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
		return "Focus: " .. ns.standingsRows.displayName(row.name),
			string.format("%d IP  |  %d Tickets", row.ip or 0, row.tickets or 0)
	end
	return "Focus: Select a raider", "Pick a raider on the left, then adjust IP or start a new session."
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
	else
		insp.profileSpec:SetText("Spec: not reported yet")
		insp.profileProfs:SetText("Professions: not reported yet")
		insp.profileIlvl:SetText("iLvl: not reported yet")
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
	place(insp.ipDown, halfW, insp.pane, PAD, -48)
	place(insp.ipUp, halfW, insp.pane, PAD + halfW + GAP, -48)
	insp.stepRow:SetWidth(math.max(180, w - 44))
	place(insp.newSession, w, insp.idleWrap, 0, -78)
	place(insp.import, halfW, insp.idleWrap, 0, -138)
	place(insp.export, halfW, insp.idleWrap, halfW + GAP, -138)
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
	insp.ipDown:SetEnabled(canEdit and target ~= nil)
	insp.ipUp:SetEnabled(canEdit and target ~= nil)
	insp.stepRow:SetEnabled(canEdit)
	insp.stepRow:Refresh()
	local loading = ns.session and ns.session.loading == true
	insp.newSession:SetEnabled(canEdit)
	insp.import:SetEnabled(host and not loading)
	insp.export:SetEnabled(host and not loading)
	insp.lock:SetText(
		loading and "Standings are loading..."
			or (
				ns.mut.drawOpen() and "Editing is locked while a draw is open."
				or (not host and "Only the Master Looter can edit standings." or "")
			)
	)
	refreshHeader()
	refreshProfile()
	if C().pending then
		C().syncButton()
	end
end

local IDLE_ACTIONS = {
	{ "newSession", "New session", { kind = "session" } },
	{ "import", "Import", "import" },
	{ "export", "Export", "export" },
}

local function buildIdleWrap(pane)
	local wrap = CreateFrame("Frame", nil, pane)
	wrap:SetPoint("TOPLEFT", pane, "TOPLEFT", PAD, -118)
	wrap:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -PAD, PAD)
	insp.idleWrap = wrap
	insp.hint = addText(wrap, "small", "dim", 0, "Use -IP / +IP on Focus target, or start a new session.")
	insp.lock = addText(wrap, "small", "bad", -34)
	insp.sessionHeader = addText(wrap, "small", "voice", -60, "Session")
	insp.ioHeader = addText(wrap, "small", "voice", -120, "Ledger Transfer")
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
	for _, a in ipairs(IDLE_ACTIONS) do
		local act = a[3]
		insp[a[1]] = UIStyle.CreateButton(wrap, a[2], 120, function()
			if type(act) == "string" then
				ns.iowindow.open(act)
			else
				insp.arm(act)
			end
		end)
	end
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
		{ "ipDown", "-IP", -1 },
		{ "ipUp", "+IP", 1 },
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
		"ipDown",
		"ipUp",
		"stepRow",
		"newSession",
		"import",
		"export",
		"profileHeader",
		"profileSpec",
		"profileProfs",
		"profileIlvl",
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
