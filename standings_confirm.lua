-- standings_confirm.lua -- inline confirmation workflow for Need adjustments, counter resets
-- and backup restores inside the Standings inspector right pane (zero page-switching).

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local PAD = 10
local GAP = 6

local confirm = {
	pending = nil,
	amountValue = ns.mut.STEP_DEFAULT,
	wrap = nil,
	pane = nil,
	onMode = nil,
	onCommit = nil,
	onCancel = nil,
}
ns.standingsConfirm = confirm

local function hasAmount(spec)
	return spec ~= nil and spec.kind == "adjust"
end

local function trim(text)
	return (text or ""):match("^%s*(.-)%s*$")
end

local function place(frame, width, anchor, x, y)
	frame:SetWidth(width)
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", anchor, "TOPLEFT", x, y)
end

function confirm.syncButton()
	if not confirm.apply or not confirm.reason then
		return
	end
	local text = confirm.reason:GetText() or ""
	local locked = ns.mut.drawOpen() or (UIStyle.InCombat and UIStyle.InCombat())
	-- Restore needs no reason (the engine backs up current data first either way);
	-- adjustments and resets require a valid 1-80 char reason.
	local reasonOk = confirm.pending and confirm.pending.kind == "restore" or ns.mut.validReason(text) ~= nil
	confirm.apply:SetEnabled(reasonOk and not locked)
	confirm.err:SetText(#text > ns.mut.REASON_MAX and "Max 80 characters" or "")
end

function confirm.layout()
	if not confirm.wrap then
		return
	end
	local w = math.max(250, ((confirm.pane and confirm.pane:GetWidth()) or 381) - (PAD * 2))
	local halfW, w3 = math.floor((w - GAP) / 2), math.floor((w - (GAP * 2)) / 3)
	local showAmt = hasAmount(confirm.pending)
	local reasonY = showAmt and -34 or 0
	confirm.amountLabel:SetShown(showAmt)
	confirm.amountRow:SetWidth(math.max(180, w - 58))
	confirm.amountRow:SetShown(showAmt)
	place(confirm.reason, w, confirm.wrap, 0, reasonY)
	for i = 1, #ns.mut.PRESETS do
		place(confirm["preset" .. i], w3, confirm.wrap, (i - 1) * (w3 + GAP), reasonY - 34)
	end
	place(confirm.err, w, confirm.wrap, 0, reasonY - 68)
	confirm.apply:SetWidth(halfW)
	confirm.back:SetWidth(halfW)
	place(confirm.apply, halfW, confirm.wrap, halfW + GAP, reasonY - 88)
	ns.tool.alignActions(confirm.apply, confirm.back, GAP)
end

local function kindOf(spec)
	return spec and spec.kind or nil
end

function confirm.headerLines()
	local spec = confirm.pending
	if not spec then
		return nil, nil
	end
	if spec.kind == "adjust" then
		local sign = spec.delta < 0 and "-" or "+"
		return string.format("Adjust Need (%s): %s", sign, ns.standingsRows.displayName(spec.target)),
			"Confirm amount and pick or type a 1-80 char reason."
	end
	if kindOf(spec) == "restore" then
		return "Confirm: Restore last backup",
			"Current counters and history are backed up first, then the last backup is restored."
	end
	return "Confirm: Reset counters",
		"Every Need counter is zeroed and roll history is cleared everywhere, after a backup of current data is saved first. Pick or type a 1-80 char reason."
end

function confirm.arm(spec)
	if not ns.canHost() then
		return false, "only the Master Looter can change standings"
	end
	if ns.mut.drawOpen() then
		return false, "a draw is open"
	end
	local kind = kindOf(spec)
	if kind == "reset" and ns.actions.resetAvailability then
		local ok, why = ns.actions.resetAvailability()
		if not ok then
			return false, why
		end
	elseif kind == "restore" and ns.actions.restoreAvailability then
		local ok, why = ns.actions.restoreAvailability()
		if not ok then
			return false, why
		end
	end
	if spec.kind == "adjust" and (not spec.target or spec.target == "") then
		if confirm.err then
			confirm.err:SetText("Select a raider first.")
		end
		return false, "select a raider first"
	end
	confirm.pending = spec
	confirm.amountValue = ns.mut.getStep()
	if confirm.wrap then
		confirm.amountRow:Refresh()
		confirm.reason:SetText(spec.reason or "")
		confirm.err:SetText("")
		confirm.layout()
		confirm.syncButton()
	end
	if confirm.onMode then
		confirm.onMode(true)
	end
	if ns.sound then
		ns.sound.play("latch")
	end
	if ns.toolfocus and ns.tool and ns.tool.active == "standings" then
		ns.toolfocus.rebuild("standings", false)
		local target = hasAmount(spec) and (confirm.amountRow and confirm.amountRow.holder) or confirm.preset1
		if target and ns.toolfocus.fm then
			ns.toolfocus.fm:Focus(target)
		end
	end
	return true
end

function confirm.cancel(silent)
	if not confirm.pending then
		return false
	end
	confirm.pending = nil
	if confirm.wrap then
		confirm.reason:SetText("")
		confirm.err:SetText("")
	end
	if confirm.onMode then
		confirm.onMode(false)
	end
	if not silent and ns.sound then
		ns.sound.play("tick")
	end
	if confirm.onCancel then
		confirm.onCancel()
	end
	return true
end

function confirm.applyPending()
	local spec = confirm.pending
	if not spec then
		return false
	end
	local reason = trim(confirm.reason and confirm.reason:GetText() or "")
	local ok, why
	if spec.kind == "adjust" then
		ok, why = ns.actions.adjust(spec.target, (spec.delta < 0 and -1 or 1) * confirm.amountValue, reason)
	elseif kindOf(spec) == "restore" then
		ok, why = ns.actions.restoreLastBackup()
	else
		ok, why = ns.actions.reset(reason)
	end
	if not ok then
		if confirm.err then
			confirm.err:SetText(why or "refused")
		end
		return false, why
	end
	confirm.pending = nil
	if confirm.wrap then
		confirm.reason:SetText("")
		confirm.err:SetText("")
	end
	if confirm.onMode then
		confirm.onMode(false)
	end
	if confirm.onCommit then
		confirm.onCommit()
	end
	return true
end

function confirm.pickPreset(preset)
	if not confirm.reason then
		return
	end
	confirm.reason:SetText(preset)
	confirm.err:SetText("")
	confirm.syncButton()
	if ns.sound then
		ns.sound.play("latch")
	end
end

function confirm.build(pane, opts)
	confirm.pane = pane
	confirm.onMode = opts and opts.onMode
	confirm.onCommit = opts and opts.onCommit
	confirm.onCancel = opts and opts.onCancel
	local wrap = CreateFrame("Frame", nil, pane)
	wrap:SetPoint("TOPLEFT", pane, "TOPLEFT", PAD, -118)
	wrap:SetPoint("BOTTOMRIGHT", pane, "BOTTOMRIGHT", -PAD, PAD)
	wrap:Hide()
	confirm.wrap = wrap
	confirm.amountLabel = UIStyle.Text(wrap, "goldSmall", "LEFT")
	confirm.amountLabel:SetText("Amount")
	confirm.amountLabel:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, -4)
	confirm.amountRow = UIStyle.CreateSlider(wrap, {
		min = 0,
		max = ns.mut.AMOUNT_MAX,
		step = 10,
		big = 50,
		half = true,
		format = function(v)
			return tostring(math.max(1, v))
		end,
		get = function()
			return confirm.amountValue
		end,
		set = function(value)
			confirm.amountValue = math.max(1, value)
		end,
	})
	confirm.amountRow:SetPoint("TOPLEFT", wrap, "TOPLEFT", 58, 0)
	-- keyboard-task: mandatory ledger adjustment reason (all presets work by controller alone)
	confirm.reason = UIStyle.CreateTextField(wrap, 280, {
		placeholder = "Reason (1-80 characters)",
		maxBytes = ns.mut.REASON_MAX,
		onChange = confirm.syncButton,
	})
	for i, preset in ipairs(ns.mut.PRESETS) do
		confirm["preset" .. i] = UIStyle.CreateButton(wrap, preset, 90, function()
			confirm.pickPreset(preset)
		end)
	end
	confirm.err = UIStyle.Text(wrap, "small", "LEFT")
	confirm.err:SetTextColor(UIStyle.Color("bad"))
	confirm.back = UIStyle.CreateButton(wrap, "Cancel", 120, function()
		confirm.cancel()
	end)
	confirm.apply = UIStyle.CreateButton(wrap, "Apply", 120, function()
		confirm.applyPending()
	end, { primary = true })
	return confirm
end
