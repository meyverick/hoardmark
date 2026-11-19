-- votecard_view.lua -- the vote strip's layout and refresh, built on the native loot-roll shell
-- (votecard_shell) and the tier icons (votecard_tiers): rarity socket, name inset with the note or
-- result line, a 2x2 grid of Need, Greed, Roll and Pass, the seconds plus casting bar, and the docked Tickets tab. Every
-- control hangs off frame.content so the scenarios and tests keep their paths.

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

local NAME_ROOM = 166
local GRID = { N = { 266, -8 }, G = { 298, -8 }, R = { 266, -40 }, X = { 298, -40 } }

local function inset(parent, width, height, x, y)
	local plate = CreateFrame("Frame", nil, parent, "InsetFrameTemplate")
	plate:SetSize(width, height)
	plate:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
	plate:SetFrameLevel(parent:GetFrameLevel() + 1)
	return plate
end

local function buildSocket(frame, content)
	frame.iconHit = CreateFrame("Button", nil, content)
	frame.iconHit:SetSize(56, 56)
	frame.iconHit:SetPoint("TOPLEFT", content, "TOPLEFT", 12, -10)
	frame.socket = ns.createRows.createSocketIcon(frame.iconHit, 56)
	frame.socket:SetAllPoints(frame.iconHit)
	frame.icon = frame.socket.icon
	local rim = UIStyle.Tex(frame.iconHit, "edge.tga", "accent", 0, "OVERLAY", 2)
	rim:SetAllPoints()
	-- snap-ok: initial rest alpha at build before show
	rim:SetAlpha(0)
	frame.iconRim = rim
	UIStyle.Interactive(frame.iconHit, function(_, hot)
		-- snap-ok: driven by eased UIStyle.Interactive hot value
		rim:SetAlpha(hot * UIStyle.DRAWN.buttonEdgeHover)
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
	frame.nameInset = inset(content, NAME_ROOM + 12, 56, 80, -10)
	frame.itemName = UIStyle.Text(frame.nameInset, "body", "text")
	frame.itemName:SetPoint("TOPLEFT", frame.nameInset, "TOPLEFT", 8, -6)
	frame.itemName:SetSize(NAME_ROOM, 30)
	frame.itemName:SetJustifyH("LEFT")
	frame.itemName:SetJustifyV("TOP")
	frame.itemName:SetWordWrap(true)
	frame.itemName:SetMaxLines(2)
	frame.status = UIStyle.Text(frame.nameInset, "small", "dim")
	frame.status:SetPoint("TOPLEFT", frame.nameInset, "TOPLEFT", 8, -42)
	frame.status:SetWidth(NAME_ROOM)
	frame.status:SetJustifyH("LEFT")
	frame.status:SetWordWrap(false)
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
	frame.timerPlate = inset(content, 314, 24, 12, -76)
	frame.timerText = UIStyle.Text(frame.timerPlate, "number", "voice")
	frame.timerText:SetPoint("LEFT", frame.timerPlate, "LEFT", 8, 0)
	frame.bar = UIStyle.CreateBar(frame.timerPlate, 260, 10)
	frame.bar:SetPoint("LEFT", frame.timerPlate, "LEFT", 46, 0)
	frame.bar.spark:SetSize(18, 18)
	frame.bar.spark.tint = "accent"
	frame.bar.spark:Hide()
end

-- The dock: the viewer's Need tickets in header text over a gold Tickets label, one block centred on the visible body.
local function buildTab(frame)
	local tab = frame.tab
	local block = CreateFrame("Frame", nil, tab)
	block:SetSize(shell.TAB_BODY_WIDTH, shell.TAB_HEIGHT)
	block:SetPoint("CENTER", tab, "CENTER", shell.TAB_BODY_CENTER, 0)
	frame.costBlock = block
	frame.costNum = UIStyle.Text(block, "display", "text")
	frame.costNum:SetJustifyH("CENTER")
	frame.costCur = UIStyle.Text(block, "body", "voice")
	frame.costCur:SetJustifyH("CENTER")
	frame.costCur:SetText("Tickets")
end

local COST_GAP, COST_MARGIN = 2, 6

local function height(fs)
	local h = fs.GetStringHeight and fs:GetStringHeight()
	return type(h) == "number" and UIStyle.CanAccess(h) and h or 0
end

local function ownTickets()
	local row = ns.session and ns.session.row and ns.session.row(ns.playerName())
	local ip = row and row.ip or 0
	return ns.tickets and ns.tickets.weight(ip) or 100
end

-- Fit the ticket count inside the body with a margin on each side, then centre number and label as a pair.
local function paintTickets(frame, count)
	local num, cur, block = frame.costNum, frame.costCur, frame.costBlock
	num:SetText(tostring(count or 0))
	UIStyle.FitText(num, shell.TAB_BODY_WIDTH - 2 * COST_MARGIN)
	UIStyle.Repaint1(num)
	local mid = (height(cur) - height(num)) / 2
	num:ClearAllPoints()
	num:SetPoint("BOTTOM", block, "CENTER", 0, mid + COST_GAP / 2)
	cur:ClearAllPoints()
	cur:SetPoint("TOP", block, "CENTER", 0, mid - COST_GAP / 2)
end

local MIRROR = {
	"tiers",
	"need",
	"greed",
	"roll",
	"pass",
	"status",
	"timerText",
	"costNum",
	"costCur",
	"bar",
	"note",
	"itemName",
	"iconHit",
}

function view.build()
	if view.frame then
		return view.frame
	end
	local frame = shell.build(ns.settings.windowSave("card"))
	view.frame = ns.ui.track(frame)
	local content = frame.content
	buildSocket(frame, content)
	buildName(frame, content)
	buildTimer(frame, content)
	buildTab(frame)
	frame.tiers = tiers.build(content, card)
	for key, button in pairs(frame.tiers) do
		button:SetPoint("TOPLEFT", content, "TOPLEFT", GRID[key][1], GRID[key][2])
		frame[tiers.FIELD[key]] = button
	end
	for _, key in ipairs(MIRROR) do
		content[key] = frame[key]
	end
	frame.legendPlate = CreateFrame("Frame", nil, frame)
	shell.dockLegend(frame)
	frame.legendGate = UIStyle.Register({}, function()
		ns.cardFocus.syncLegend()
	end)
	frame:SetScript("OnUpdate", view.onUpdate)
	UIStyle.Watch(frame, false)
	ns.cardFocus.attach(frame)
	frame:Hide()
	return frame
end

function view.onUpdate(_, elapsed)
	if ns.filterRetry and view.frame and view.frame:IsShown() then
		ns.filterRetry.step(elapsed) -- repaints through onChange when a tier changes
	end
	view.accum = view.accum + elapsed
	if view.accum < card.STATUS_INTERVAL then
		return
	end
	view.accum = 0
	if view.frame and view.frame:IsShown() then
		view.paintStatus()
	end
end

function view.paintStatus()
	local frame, d = view.frame, ns.draw.current
	if not frame or not d then
		return
	end
	local line = card.detailLine(d)
	frame.status:SetText(line)
	layoutName(frame, line ~= "")
	frame.status:SetKey(d.phase == "open" and not (d.myTier or ns.draw.frozen) and "dim" or "text")
	local urgent = d.phase == "open" and card.isUrgent(d.remaining)
	frame.timerText:SetText(card.timeText(d.remaining))
	frame.timerText:SetKey(urgent and "bad" or "voice")
	local fraction = d.duration > 0 and d.remaining / d.duration or 0
	frame.bar:SetProgress(fraction, urgent and "bad" or "accent")
	local spark = frame.bar.spark
	local sparkOn = d.phase == "open" and fraction > 0
	spark:SetShown(sparkOn)
	if sparkOn then
		spark:ClearAllPoints()
		spark:SetPoint("CENTER", frame.bar, "LEFT", frame.bar:GetWidth() * fraction, 0)
	end
end

function view.refresh()
	local frame, d = view.frame, ns.draw.current
	if not frame or not d then
		return
	end
	frame.socket:SetItem(d.link, d.quality)
	frame.itemName:SetText(card.itemTitle(d.link))
	frame.itemName:SetKey(nil)
	-- Peers receive no quality on the wire, so resolve it from the link like the socket does.
	local quality = d.quality
	if quality == nil and d.link ~= nil and _G.C_Item and C_Item.GetItemInfo then
		local _, _, q = C_Item.GetItemInfo(d.link)
		if UIStyle.CanAccess(q) then
			quality = q
		end
	end
	if UIStyle.FitText then
		UIStyle.FitText(frame.itemName, NAME_ROOM * 2 - 12)
	end
	-- SetFontObject (inside FitText) resets the colour to the font's own, so colour last.
	frame.itemName:SetTextColor(UIStyle.Quality(quality or 1))
	paintTickets(frame, ownTickets())
	tiers.paint(frame.tiers, card.tierState(d))
	view.paintStatus()
	ns.cardFocus.rebuild()
	ns.cardFocus.refreshLegend()
end

function view.show()
	view.build()
	if ns.filterRetry then
		ns.filterRetry.onChange = view.refresh
		ns.filterRetry.begin(ns.draw.current)
	end
	UIStyle.Place(view.frame, view.frame.save, view.DEFAULT_POS)
	UIStyle.Open(view.frame)
	view.refresh()
	if UIStyle.inputMode == "pad" and ns.cardFocus and ns.cardFocus.fm then
		ns.cardFocus.fm:Open()
		ns.cardFocus.refreshLegend()
	end
end

function view.hide()
	if view.frame then
		UIStyle.Dismiss(view.frame)
	end
end
