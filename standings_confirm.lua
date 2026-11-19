-- standings_confirm.lua -- inline confirmation workflow for IP adjustments and new-session
-- resets inside the Standings inspector right pane (zero page-switching).

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local PAD = 10
local GAP = 6

local confirm = {
	pending = nil,
	amountValue = ns.mut.STEP_DEFAULT,
	wrap = nil,
	pane = nil,
	backFn = nil,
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

local function clearBackStep()
	local fm, fn = ns.toolfocus and ns.toolfocus.fm, confirm.backFn
	confirm.backFn = nil
	if not (fm and fn and fm.backs) then
		return
	end
	for i = #fm.backs, 1, -1 do
		if fm.backs[i] == fn then
			table.remove(fm.backs, i)
		end
	end
end

local function pushBackStep()
	local fm = ns.toolfocus and ns.toolfocus.fm
	if not (fm and fm.PushBack) or confirm.backFn then
		return
	end
	local fn = function()
		confirm.cancel()
	end
	confirm.backFn = fn
	fm:PushBack(fn)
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
	local locked = ns.mut.drawOpen() or (UIStyle.Locked and UIStyle.Locked())
	confirm.apply:SetEnabled(ns.mut.validReason(text) ~= nil and not locked)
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
	confirm.amountRow:SetWidth(w)
	confirm.amountRow:SetShown(showAmt)
	place(confirm.reason, w, confirm.wrap, 0, reasonY)
	for i = 1, #ns.mut.PRESETS do
		place(confirm["preset" .. i], w3, confirm.wrap, (i - 1) * (w3 + GAP), reasonY - 34)
	end
	place(confirm.err, w, confirm.wrap, 0, reasonY - 68)
	place(confirm.back, halfW, confirm.wrap, 0, reasonY - 88)
	place(confirm.apply, halfW, confirm.wrap, halfW + GAP, reasonY - 88)
end

function confirm.headerLines()
	local spec = confirm.pending
	if not spec then
		return nil, nil
	end
	if spec.kind == "adjust" then
		local sign = spec.delta < 0 and "-" or "+"
		return string.format("Adjust IP (%s): %s", sign, ns.standingsRows.displayName(spec.target)),
			"Confirm amount and pick or type a 1-80 char reason."
	end
	return "Confirm: New session", "Zeroes IP across all stored rows and stamps a new session start."
end

function confirm.arm(spec)
	if not ns.canHost() then
		return false, "only the Master Looter can change standings"
	end
	if ns.mut.drawOpen() then
		return false, "a draw is open"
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
		confirm.amountRow.value:SetText(tostring(confirm.amountValue))
		confirm.reason:SetText(spec.reason or "")
		confirm.err:SetText("")
		confirm.layout()
		confirm.syncButton()
	end
	if confirm.onMode then
		confirm.onMode(true)
	end
	pushBackStep()
	if ns.sound then
		ns.sound.play("latch")
	end
	if ns.toolfocus and ns.tool and ns.tool.active == "standings" then
		ns.toolfocus.rebuild("standings", false)
		local target = hasAmount(spec) and confirm.amountRow or confirm.preset1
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
	clearBackStep()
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
	else
		ok, why = ns.actions.newSession(reason)
	end
	if not ok then
		if confirm.err then
			confirm.err:SetText(why or "refused")
		end
		return false, why
	end
	clearBackStep()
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

function confirm.zones(z)
	if hasAmount(confirm.pending) then
		z[#z + 1] = { name = "amount", controls = { confirm.amountRow }, columns = 1 }
	end
	z[#z + 1] = { name = "reason", controls = { confirm.reason }, columns = 1 }
	local presets = {}
	for i = 1, #ns.mut.PRESETS do
		presets[#presets + 1] = confirm["preset" .. i]
	end
	z[#z + 1] = { name = "presets", controls = presets, columns = #presets }
	z[#z + 1] = { name = "confirm", controls = { confirm.back, confirm.apply }, columns = 2 }
	return z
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
	confirm.amountRow = UIStyle.CreateValueRow(wrap, "Amount", {
		min = 1,
		max = ns.mut.AMOUNT_MAX,
		step = 10,
		big = 50,
		get = function()
			return confirm.amountValue
		end,
		set = function(value)
			confirm.amountValue = value
		end,
	})
	confirm.amountRow:SetPoint("TOPLEFT", wrap, "TOPLEFT", 0, 0)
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
	confirm.err = UIStyle.Text(wrap, "small", "bad")
	confirm.err:SetJustifyH("LEFT")
	confirm.back = UIStyle.CreateButton(wrap, "Cancel", 120, function()
		confirm.cancel()
	end)
	confirm.apply = UIStyle.CreateButton(wrap, "Apply", 120, function()
		confirm.applyPending()
	end, { primary = true })
	return confirm
end
