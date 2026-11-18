-- standings_inspector.lua -- right-pane Standings inspector: focus summary, signed -EP/+EP/-IP/+IP
-- actions, Step stepper, inline Amount + 1-80 char Reason confirmation (without leaving Standings),
-- bulk/session resets, and Import/Export entry. Replaces the old reason sub-page.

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
			string.format("%d EP  |  %d IP  |  %.2f PR", row.ep or 0, row.ip or 0, row.pr or 0)
	end
	return "Focus: Select a raider", "Pick a raider on the left, then adjust EP/IP or run a raid action."
end

local function refreshHeader()
	if not insp.title then
		return
	end
	local head, sub = headerLines()
	insp.title:SetText(head)
	insp.summary:SetText(sub)
end

local function addText(parent, variant, color, y, text)
	local fs = UIStyle.Text(parent, variant, color)
	fs:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, y)
	fs:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, y)
	fs:SetJustifyH("LEFT")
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
	local qW, halfW = math.floor((w - (GAP * 3)) / 4), math.floor((w - GAP) / 2)
	for i, btn in ipairs({ insp.epDown, insp.epUp, insp.ipDown, insp.ipUp }) do
		place(btn, qW, insp.pane, PAD + (i - 1) * (qW + GAP), -48)
	end
	insp.stepRow:SetWidth(w)
	for _, pair in ipairs({
		{ insp.bulkEp, insp.bulkIp, -78 },
		{ insp.resetAll, insp.sessionReset, -112 },
		{ insp.import, insp.export, -170 },
	}) do
		place(pair[1], halfW, insp.idleWrap, 0, pair[3])
		place(pair[2], halfW, insp.idleWrap, halfW + GAP, pair[3])
	end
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
	for _, btn in ipairs({ insp.epDown, insp.epUp, insp.ipDown, insp.ipUp }) do
		btn:SetEnabled(canEdit and target ~= nil)
	end
	insp.stepRow:SetEnabled(canEdit)
	insp.stepRow.value:SetText(tostring(ns.mut.getStep()))
	for _, btn in ipairs({ insp.bulkEp, insp.bulkIp, insp.resetAll, insp.sessionReset }) do
		btn:SetEnabled(canEdit)
	end
	insp.import:SetEnabled(host)
	insp.export:SetEnabled(host)
	insp.lock:SetText(
		ns.mut.drawOpen() and "Editing is locked while a draw is open."
			or (not host and "Only the Master Looter can edit standings." or "")
	)
	refreshHeader()
	if C().pending then
		C().syncButton()
	end
end

function insp.zones()
	local z = {
		{ name = "adjust", controls = { insp.epDown, insp.epUp, insp.ipDown, insp.ipUp }, columns = 4 },
		{ name = "step", controls = { insp.stepRow }, columns = 1 },
	}
	if C().pending then
		return C().zones(z)
	end
	z[#z + 1] =
		{ name = "bulk", controls = { insp.bulkEp, insp.bulkIp, insp.resetAll, insp.sessionReset }, columns = 2 }
	z[#z + 1] = { name = "io", controls = { insp.import, insp.export }, columns = 2 }
	return z
end

local IDLE_ACTIONS = {
	{ "bulkEp", "+EP All", { kind = "bulk", category = "EP" } },
	{ "bulkIp", "+IP All", { kind = "bulk", category = "IP" } },
	{ "resetAll", "Reset All", { kind = "reset" } },
	{ "sessionReset", "Session Reset IP", { kind = "session" } },
	{ "import", "Import", "import" },
	{ "export", "Export", "export" },
}

local function buildIdleWrap(pane)
	local wrap = CreateFrame("Frame", nil, pane)
	wrap:SetPoint("TOPLEFT", pane, "TOPLEFT", PAD, -118)
	wrap:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -PAD, PAD)
	insp.idleWrap = wrap
	insp.hint = addText(wrap, "small", "dim", 0, "Use -EP / +EP / -IP / +IP on Focus target, or trigger a raid action.")
	insp.lock = addText(wrap, "small", "bad", -34)
	insp.bulkHeader = addText(wrap, "small", "voice", -60, "Raid & Session Actions")
	insp.ioHeader = addText(wrap, "small", "voice", -152, "Ledger Transfer")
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
	insp.title = UIStyle.Text(pane, "body", "voice")
	insp.title:SetPoint("TOPLEFT", pane, "TOPLEFT", PAD, -PAD)
	insp.title:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -PAD, -PAD)
	insp.title:SetJustifyH("LEFT")
	insp.summary = UIStyle.Text(pane, "small", "dim")
	insp.summary:SetPoint("TOPLEFT", pane, "TOPLEFT", PAD, -28)
	insp.summary:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -PAD, -28)
	insp.summary:SetJustifyH("LEFT")
	for _, s in ipairs({
		{ "epDown", "-EP", "EP", -1 },
		{ "epUp", "+EP", "EP", 1 },
		{ "ipDown", "-IP", "IP", -1 },
		{ "ipUp", "+IP", "IP", 1 },
	}) do
		insp[s[1]] = UIStyle.CreateButton(pane, s[2], 64, function()
			insp.arm({
				kind = "adjust",
				target = insp.focused and insp.focused.name or nil,
				category = s[3],
				delta = s[4],
			})
		end)
	end
	insp.stepRow = UIStyle.CreateValueRow(pane, "Step", {
		min = 1,
		max = ns.mut.STEP_MAX,
		step = 10,
		big = 50,
		get = ns.mut.getStep,
		set = ns.mut.setStep,
	})
	insp.stepRow:SetPoint("TOPLEFT", pane, "TOPLEFT", PAD, -82)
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
		"epDown",
		"epUp",
		"ipDown",
		"ipUp",
		"stepRow",
		"bulkEp",
		"bulkIp",
		"resetAll",
		"sessionReset",
		"import",
		"export",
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
	return insp
end
