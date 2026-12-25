-- votecard_view.lua -- the live vote card: header (rarity socket, name box, one row of tier
-- buttons, countdown capsule), the frozen voters table, and the footer (Voters collapse
-- plate, Rows slider, mouse grip). Every control hangs off frame.content so the scenarios
-- and tests keep their paths. The shared voter-row builders (ns.voterRows) also serve the
-- History detail table, which reads the same frozen rows without the Available column.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle
local card = ns.votecard
local shell = ns.cardShell
local tiers = ns.cardTiers

local view = {
	WIDTH = shell.WIDTH,
	HEIGHT = shell.HEIGHT,
	DEFAULT_POS = shell.DEFAULT_POS,
	accum = 0,
}
ns.cardView = view

local NAME_ROOM = 310
local TIER_X = 418
local TIER_GAP = 6

-- Vertical rhythm (design D10): header row 56 at the top, 24 timer capsule, 22 table
-- header, the scroll list, then the 22 footer. TABLE_TOP is where the list starts.
local TABLE_TOP = 136
local FOOTER_H = 22
local FOOTER_GAP = 8
local BOTTOM_PAD = 12
local COLLAPSED_H = 102 + 10 + FOOTER_H + BOTTOM_PAD

local ROW_H = 22
local ROW_GAP = 4
local ROW_STEP = ROW_H + ROW_GAP
local ROW_CHOICES = { 3, 5, 8, 12, 20, 40 }

local function tableHeight(rows)
	return rows * ROW_H + (rows - 1) * ROW_GAP + 8
end

local function expandedHeight(rows)
	return TABLE_TOP + tableHeight(rows) + FOOTER_GAP + FOOTER_H + BOTTOM_PAD
end

local function snapRows(value)
	local v = math.max(3, math.min(40, math.floor(tonumber(value) or 3)))
	local best, bestDist = ROW_CHOICES[1], math.huge
	for _, choice in ipairs(ROW_CHOICES) do
		local dist = math.abs(choice - v)
		if dist < bestDist then
			best, bestDist = choice, dist
		end
	end
	return best
end

local function screenHeight()
	local h = UIParent and UIParent.GetHeight and UIParent:GetHeight()
	local s = UIParent and UIParent.GetEffectiveScale and UIParent:GetEffectiveScale()
	if type(h) == "number" and h > 0 then
		return h * (type(s) == "number" and s or 1)
	end
	return 1080
end

-- The 60%-of-screen clamp on visible rows (design D10), at least the 3-row minimum.
function view.maxVisibleRows()
	local chrome = expandedHeight(0) - tableHeight(0)
	local budget = math.floor(screenHeight() * 0.6) - chrome - 8
	return math.max(3, math.min(40, math.floor(budget / ROW_STEP)))
end

-- The persisted visible-row count: the saved choice, or roster size clamped to 3..10
-- (snapped to the Rows choices) until the player first changes it.
function view.visibleRows()
	local saved = view.save and view.save.visibleRows
	if type(saved) == "number" then
		return snapRows(saved)
	end
	local d = ns.draw and ns.draw.current
	local n = d and d.roster and #d.roster or 3
	return snapRows(math.max(3, math.min(10, n)))
end

local function effectiveRows()
	return math.min(view.visibleRows(), view.maxVisibleRows())
end

function view.isCollapsed()
	return view.save ~= nil and view.save.collapsed == true
end

local function inset(parent, width, height, x, y)
	local plate = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	plate:SetSize(width, height)
	plate:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	plate:SetFrameLevel(parent:GetFrameLevel() + 1)
	UIStyle.Box(plate, 0.55)
	return plate
end

local function buildSocket(frame, content)
	frame.iconHit = CreateFrame("Button", nil, content)
	frame.iconHit:SetSize(56, 56)
	frame.iconHit:SetPoint("TOPLEFT", content, "TOPLEFT", 12, -12)
	frame.socket = ns.createRows.createSocketIcon(frame.iconHit, 56)
	frame.socket:SetAllPoints(frame.iconHit)
	frame.icon = frame.socket.icon
	local rim = CreateFrame("Frame", nil, frame.iconHit, "BackdropTemplate")
	rim:SetAllPoints()
	local rimEdge = UIStyle.ThinEdge(rim)
	rimEdge:SetBackdropBorderColor(UIStyle.Color("goldHighlight"))
	rim:SetAlpha(0)
	frame.iconRim = rim
	frame.iconHit:SetScript("OnEnter", function(self)
		self.isHot = true
		rim:SetAlpha(0.85)
		if self.onHot then
			self:onHot(true)
		end
	end)
	frame.iconHit:SetScript("OnLeave", function(self)
		self.isHot = false
		rim:SetAlpha(0)
		if self.onHot then
			self:onHot(false)
		end
	end)
	ns.tooltips.bind(frame.iconHit, function(self)
		local d = ns.draw.current
		if not d then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetHyperlink(d.link)
		GameTooltip:Show()
	end)
end

local function buildName(frame, content)
	frame.nameInset = inset(content, TIER_X - 12 - 80, 56, 80, -12)
	frame.itemName = UIStyle.Text(frame.nameInset, "body", "LEFT")
	frame.itemName:SetTextColor(UIStyle.Color("text"))
	frame.itemName:SetPoint("TOPLEFT", frame.nameInset, "TOPLEFT", 8, -6)
	frame.itemName:SetSize(NAME_ROOM, 30)
	frame.itemName:SetJustifyV("TOP")
	frame.itemName:SetWordWrap(true)
	frame.itemName:SetMaxLines(2)
	frame.status = UIStyle.Text(frame.nameInset, "small", "LEFT")
	frame.status:SetTextColor(UIStyle.Color("dim"))
	frame.status:SetPoint("TOPLEFT", frame.nameInset, "TOPLEFT", 8, -42)
	frame.status:SetWidth(NAME_ROOM)
	frame.status:SetWordWrap(false)
	if frame.status.SetMaxLines then
		frame.status:SetMaxLines(1)
	end
	frame.note = frame.status
	frame.nameHasLine = true
end

-- With a second line the name sits at the top of the inset above it; without one it centres.
-- Re-anchors only when that changes, so the twice-a-second status paint allocates nothing.
local function layoutName(frame, hasLine)
	if frame.nameHasLine == hasLine then
		return
	end
	frame.nameHasLine = hasLine
	local name = frame.itemName
	name:ClearAllPoints()
	if hasLine then
		name:SetPoint("TOPLEFT", frame.nameInset, "TOPLEFT", 8, -6)
		name:SetJustifyV("TOP")
	else
		name:SetPoint("LEFT", frame.nameInset, "LEFT", 8, 0)
		name:SetJustifyV("MIDDLE")
	end
end

local function buildTimer(frame, content)
	frame.timerPlate = inset(content, shell.WIDTH - 24, 24, 12, -78)
	frame.timerText = UIStyle.Text(frame.timerPlate, "number", "LEFT")
	frame.timerText:SetTextColor(UIStyle.Color("titleYellow"))
	frame.timerText:SetPoint("LEFT", frame.timerPlate, "LEFT", 8, 0)
	frame.bar =
		UIStyle.CreateBar(frame.timerPlate, shell.WIDTH - 24 - 54, 10, { color = { UIStyle.Color("goldHighlight") } })
	frame.bar:SetPoint("LEFT", frame.timerPlate, "LEFT", 46, 0)
	local spark = frame.bar.bar:CreateTexture(nil, "OVERLAY")
	spark:SetTexture(UIStyle.SPARK)
	spark:SetSize(14, 18)
	spark:SetBlendMode("ADD")
	spark:SetPoint("CENTER", frame.bar.bar, "LEFT", 480, 0)
	frame.bar.spark = spark
end

-- ---------------------------------------------------------------------------
-- Card footer: collapse plate, Rows slider, mouse grip.
-- ---------------------------------------------------------------------------

local function buildFooter(frame, content)
	local plate = UIStyle.CreatePlate(content, "Voters", {
		width = 104,
		height = FOOTER_H,
		onClick = function()
			view.setCollapsed(not view.isCollapsed())
		end,
	})
	plate:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 16, BOTTOM_PAD)
	frame.votersToggle = plate
	local chevron = plate:CreateTexture(nil, "OVERLAY")
	chevron:SetTexture(UIStyle.CHEVRON)
	chevron:SetSize(12, 12)
	chevron:SetVertexColor(UIStyle.Color("titleYellow"))
	chevron:SetPoint("LEFT", plate, "LEFT", 8, 0)
	plate.chevron = chevron
	frame.collapseChevron = chevron

	local choices = {}
	for _, n in ipairs(ROW_CHOICES) do
		choices[#choices + 1] = { value = n, text = tostring(n) }
	end
	local slider = UIStyle.CreateSlider(content, {
		half = true,
		choices = choices,
		get = function()
			return view.visibleRows()
		end,
		set = function(value)
			view.setVisibleRows(value)
		end,
	})
	slider:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -40, BOTTOM_PAD + 1)
	frame.rowsSlider = slider
	local label = UIStyle.Text(content, "small", "RIGHT")
	label:SetTextColor(UIStyle.Color("dim"))
	label:SetText("Rows")
	label:SetPoint("RIGHT", slider, "LEFT", -8, 0)
	frame.rowsLabel = label

	local grip = CreateFrame("Button", nil, content)
	grip:SetSize(22, 22)
	grip:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -6, BOTTOM_PAD - 6)
	local gripTex = grip:CreateTexture(nil, "OVERLAY")
	gripTex:SetTexture(UIStyle.SPARK)
	gripTex:SetSize(13, 13)
	if gripTex.SetRotation then
		gripTex:SetRotation(math.pi / 4)
	end
	gripTex:SetVertexColor(UIStyle.Color("titleYellow"))
	gripTex:SetPoint("CENTER", grip, "CENTER", 0, 0)
	grip.tex = gripTex
	frame.grip = grip
end

local function cursorY(frame)
	if not (_G.GetCursorPosition and frame) then
		return nil
	end
	local _, y = GetCursorPosition()
	if type(y) ~= "number" then
		return nil
	end
	local scale = frame.GetEffectiveScale and frame:GetEffectiveScale()
	return y / (type(scale) == "number" and scale > 0 and scale or 1)
end

-- Keep the whole card (grip included) on screen after a height change or a drag:
-- growing the rows at a low anchor, or a drag ending low, must not leave the bottom
-- edge off-canvas. Shifts the current anchor by the exact overshoot only.
local function clampToScreen(frame)
	local l, r, b, t = frame:GetLeft(), frame:GetRight(), frame:GetBottom(), frame:GetTop()
	local sw = UIParent.GetWidth and UIParent:GetWidth() or UIParent.width
	local sh = UIParent.GetHeight and UIParent:GetHeight() or UIParent.height
	if not (l and r and b and t and sw and sh and UIStyle.CanAccess(l, r, b, t, sw, sh)) then
		return
	end
	local k = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
	local dx, dy = UIStyle.SafeShift(l * k, r * k, b * k, t * k, sw, sh, UIStyle.safeMargin or 0)
	if (dx == 0 or dx ~= dx) and (dy == 0 or dy ~= dy) then
		return
	end
	local point, relTo, relPoint, x, y = frame:GetPoint(1)
	if not point or type(x) ~= "number" or type(y) ~= "number" then
		return
	end
	frame:SetPoint(point, relTo, relPoint, x + dx / k, y + dy / k)
end

local function wireGrip(frame)
	local grip = frame.grip
	grip:SetScript("OnMouseDown", function(self)
		if UIStyle.InCombat() then
			return
		end
		local y = cursorY(frame)
		if y == nil then
			return
		end
		self._dragY = y
		self._dragRows = view.visibleRows()
	end)
	grip:SetScript("OnUpdate", function(self)
		if self._dragY == nil then
			return
		end
		local y = cursorY(frame)
		if y == nil then
			return
		end
		local rows = self._dragRows + math.floor((self._dragY - y) / ROW_STEP + 0.5)
		if rows ~= view.visibleRows() then
			view.setVisibleRows(rows)
		end
	end)
	grip:SetScript("OnMouseUp", function(self)
		self._dragY, self._dragRows = nil, nil
	end)
end

local function buildTable(frame, content)
	local header = CreateFrame("Frame", nil, content, "BackdropTemplate")
	header:SetHeight(ROW_H)
	header:SetPoint("TOPLEFT", content, "TOPLEFT", 16, -(TABLE_TOP - ROW_H - 4))
	header:SetPoint("TOPRIGHT", content, "TOPRIGHT", -16, -(TABLE_TOP - ROW_H - 4))
	UIStyle.Box(header, 0.45)
	frame.tableHeader = header
	local function headLabel(text, x, w, justify)
		local fs = UIStyle.Text(header, "small", justify or "CENTER")
		fs:SetTextColor(UIStyle.Color("dim"))
		fs:SetWidth(w)
		fs:SetPoint("LEFT", header, "LEFT", x, 0)
		fs:SetText(text)
		return fs
	end
	local x = 6
	headLabel("Name", x, 140, "LEFT")
	x = x + 140 + 8
	frame.colVote = headLabel("Vote", x, 48)
	x = x + 48 + 8
	frame.colAvail = headLabel("Available", x, 56)
	x = x + 56 + 8
	frame.colNeed = headLabel("Need", x, 40)
	x = x + 40 + 8
	frame.colSpecs = headLabel("Specs", x, 100)
	x = x + 100 + 8
	frame.colProfs = headLabel("Profs", x, 88)

	frame.voters = UIStyle.CreateScrollList(content, {
		rowHeight = ROW_H,
		spacing = ROW_GAP,
		padding = 4,
		barGap = 16,
		combat = true,
		selectable = false,
		buildRow = ns.voterRows.buildCardRow,
		bindRow = function(row, voterRow)
			ns.voterRows.bindCardRow(row, voterRow)
		end,
	})
	frame.voters:SetPoint("TOPLEFT", content, "TOPLEFT", 16, -TABLE_TOP)
	frame.voters:SetPoint("TOPRIGHT", content, "TOPRIGHT", -16, -TABLE_TOP)

	frame.loading = UIStyle.Text(content, "small", "CENTER")
	frame.loading:SetTextColor(UIStyle.Color("dim"))
	frame.loading:SetText("Loading voters...")
	frame.loading:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -TABLE_TOP)
	frame.loading:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -16, -TABLE_TOP)
	frame.loading:SetJustifyH("CENTER")
	if frame.loading.SetJustifyV then
		frame.loading:SetJustifyV("MIDDLE")
	end
	frame.loading:Hide()
end

local MIRROR = {
	"tiers",
	"need",
	"greed",
	"roll",
	"pass",
	"status",
	"timerText",
	"bar",
	"note",
	"itemName",
	"iconHit",
	"voters",
	"votersToggle",
	"rowsSlider",
	"grip",
	"loading",
	"tableHeader",
}

function view.build()
	if view.frame then
		return view.frame
	end
	local save = ns.settings and ns.settings.windowSave("card") or {}
	local frame = shell.build(save)
	view.frame = ns.ui.track(frame)
	view.save = frame.save
	local content = frame.content
	buildSocket(frame, content)
	buildName(frame, content)
	buildTimer(frame, content)
	buildTable(frame, content)
	buildFooter(frame, content)
	frame.tiers = tiers.build(content, card)
	local tx = TIER_X
	for _, tier in ipairs(card.TIERS) do
		local button = frame.tiers[tier.key]
		button:SetPoint("TOPLEFT", content, "TOPLEFT", tx, -26)
		frame[tiers.FIELD[tier.key]] = button
		tx = tx + tiers.ICON + TIER_GAP
	end
	for _, key in ipairs(MIRROR) do
		content[key] = frame[key]
	end
	frame:SetScript("OnUpdate", view.onUpdate)
	if ns.eligibility then
		ns.eligibility.onRecheckChange = view.refresh
	end
	UIStyle.Watch(frame, false)
	wireGrip(frame)
	-- After MakeMovable saves the drag-end placement, pull the card back on screen.
	frame:HookScript("OnDragStop", function()
		clampToScreen(frame)
	end)
	view.layout()
	ns.cardFocus.attach(frame)
	frame:Hide()
	return frame
end

-- Heights and table/footer visibility for the current state. While the roster is
-- still arriving (phase open, no roster yet) the header, tiers and timer stay
-- usable and the table area shows the loading line instead of a partial table.
function view.layout()
	local frame = view.frame
	if not frame then
		return
	end
	local d = ns.draw and ns.draw.current
	local collapsed = view.isCollapsed()
	local loading = d ~= nil and d.phase == "open" and d.roster == nil
	local rows = effectiveRows()
	local listH = tableHeight(rows)
	frame.voters:SetHeight(listH)
	frame.loading:SetHeight(listH)
	frame.voters:SetShown(not collapsed and not loading)
	frame.tableHeader:SetShown(not collapsed and not loading)
	frame.loading:SetShown(not collapsed and loading)
	frame.rowsSlider:SetShown(not collapsed)
	frame.rowsLabel:SetShown(not collapsed)
	frame.grip:SetShown(not collapsed)
	if frame.collapseChevron and frame.collapseChevron.SetRotation then
		frame.collapseChevron:SetRotation(collapsed and math.pi / 2 or 0)
	end
	frame:SetHeight(collapsed and COLLAPSED_H or expandedHeight(rows))
	clampToScreen(frame)
end

function view.setVisibleRows(value)
	if not view.save or UIStyle.InCombat() then
		return false
	end
	view.save.visibleRows = snapRows(value)
	view.layout()
	if view.frame and view.frame.rowsSlider and view.frame.rowsSlider.Refresh then
		view.frame.rowsSlider:Refresh()
	end
	if ns.cardFocus then
		ns.cardFocus.rebuild()
	end
	return true
end

function view.setCollapsed(collapsed)
	if not view.save or UIStyle.InCombat() then
		return false
	end
	view.save.collapsed = collapsed == true
	view.layout()
	if ns.cardFocus then
		ns.cardFocus.rebuild()
	end
	return true
end

function view.onUpdate(_, elapsed)
	view.accum = view.accum + elapsed
	if view.accum < card.STATUS_INTERVAL then
		return
	end
	view.accum = 0
	if view.frame and view.frame:IsShown() then
		view.paintStatus()
	end
end

-- Bound the one-line status (a loot note can run 42 wide-glyph characters) to the
-- name box with an ellipsis, the same clip the standings rows use for names.
local function clipStatusLine(frame, line)
	local fs = frame.status
	fs:SetText(line)
	if not (fs.GetStringWidth and line ~= "") then
		return
	end
	if (fs:GetStringWidth() or 0) <= NAME_ROOM then
		return
	end
	if NAME_ROOM <= 12 then
		fs:SetText("...")
		return
	end
	local lo, hi, best = 1, #line, "..."
	while lo <= hi do
		local mid = math.floor((lo + hi) / 2)
		local cand = UIStyle.Utf8Prefix(line, mid) .. "..."
		fs:SetText(cand)
		if (fs:GetStringWidth() or 0) <= NAME_ROOM then
			best, lo = cand, mid + 1
		else
			hi = mid - 1
		end
	end
	fs:SetText(best)
end

function view.paintStatus()
	local frame, d = view.frame, ns.draw.current
	if not frame or not d then
		return
	end
	local line = card.detailLine(d)
	clipStatusLine(frame, line)
	layoutName(frame, line ~= "")
	frame.status:SetTextColor(UIStyle.Color(d.phase == "open" and not (d.myTier or ns.draw.frozen) and "dim" or "text"))
	local urgent = d.phase == "open" and card.isUrgent(d.remaining)
	frame.timerText:SetText(card.timeText(d.remaining))
	frame.timerText:SetTextColor(UIStyle.Color(urgent and "bad" or "titleYellow"))
	local fraction = d.duration > 0 and math.max(0, math.min(1, d.remaining / d.duration)) or 0
	frame.bar:SetBarColor(UIStyle.Color(urgent and "bad" or "goldHighlight"))
	frame.bar:SetProgress(fraction)
	if frame.bar.spark then
		local barW = (frame.bar.bar.GetWidth and frame.bar.bar:GetWidth()) or 0
		if barW <= 0 then
			barW = shell.WIDTH - 24 - 54
		end
		frame.bar.spark:ClearAllPoints()
		frame.bar.spark:SetPoint("CENTER", frame.bar.bar, "LEFT", barW * fraction, 0)
		frame.bar.spark:SetVertexColor(UIStyle.Color(urgent and "bad" or "goldHighlight"))
		frame.bar.spark:SetShown(fraction > 0.01 and fraction < 0.99)
	end
end

function view.refresh()
	local frame, d = view.frame, ns.draw.current
	if not frame or not d then
		return
	end
	frame.socket:SetItem(d.link, d.quality)
	frame.itemName:SetText(card.itemTitle(d.link))
	-- Peers receive no quality on the wire, so resolve it from the link like the socket does.
	local quality = d.quality
	if quality == nil and d.link ~= nil and _G.C_Item and C_Item.GetItemInfo then
		local _, _, q = C_Item.GetItemInfo(d.link)
		if q ~= nil and (not _G.issecretvalue or not _G.issecretvalue(q)) then
			quality = q
		end
	end
	if UIStyle.FitText then
		UIStyle.FitText(frame.itemName, NAME_ROOM * 2 - 12)
	end
	-- SetFontObject (inside FitText) resets the colour to the font's own, so colour last.
	frame.itemName:SetTextColor(UIStyle.Quality(quality or 1))
	view.layout()
	if frame.rowsSlider and frame.rowsSlider.Refresh then
		frame.rowsSlider:Refresh()
	end
	-- Frozen order: bind once per roster, then rebind cells in place as votes land.
	if d.roster ~= nil then
		if view.boundDrawId ~= d.id or view.boundRoster ~= d.roster or view.boundCount ~= #d.roster then
			frame.voters:SetItems(d.roster, false)
			view.boundDrawId, view.boundRoster, view.boundCount = d.id, d.roster, #d.roster
		else
			frame.voters:RepaintRows()
		end
	else
		view.boundDrawId, view.boundRoster, view.boundCount = nil, nil, 0
	end
	tiers.paint(frame.tiers, card.tierState(d))
	view.paintStatus()
	ns.cardFocus.rebuild()
end

function view.show()
	view.build()
	if ns.eligibility then
		ns.eligibility.onRecheckChange = view.refresh
	end
	local save = view.frame.save
	local pos = (save and save.point and save) or view.DEFAULT_POS
	view.frame:ClearAllPoints()
	view.frame:SetPoint(pos.point or "TOPRIGHT", UIParent, pos.point or "TOPRIGHT", pos.x or -102, pos.y or -172)
	local wasShown = view.frame:IsShown()
	view.frame:Show()
	if not wasShown then
		UIStyle.Play("hudOpen")
	end
	UIStyle.Flash(view.frame)
	view.refresh()
end

function view.hide()
	if view.frame and view.frame:IsShown() then
		UIStyle.Play("hudClose")
		view.frame:Hide()
	end
end
