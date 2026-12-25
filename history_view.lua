-- history_view.lua -- the History tab (design D10/D11): two dark bronze panes for every
-- member. Left: selectable newest-first list (seal time, bracket-less quality item name,
-- winner and tier, Voided mark, `No rolls yet.` empty state). Right: the selected roll's
-- socket and name header, result line, and frozen voters table (vote, pre-roll Need
-- counter, specs, professions; rows non-selectable, tooltip-only on the right). Combat
-- allows inspection only; nothing here mutates stored history.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local view = { selectedRoll = nil, lastFetchAt = -1000 }
ns.historyView = view

local ROW_H = 22

local function clip(fs, text, maxW)
	fs:SetText(text)
	if not (fs.GetStringWidth and maxW and maxW > 16) then
		return
	end
	if (fs:GetStringWidth() or 0) <= maxW then
		return
	end
	local lo, hi, best = 1, #text, "..."
	while lo <= hi do
		local mid = math.floor((lo + hi) / 2)
		local cand = UIStyle.Utf8Prefix(text, mid) .. "..."
		fs:SetText(cand)
		if (fs:GetStringWidth() or 0) <= maxW then
			best, lo = cand, mid + 1
		else
			hi = mid - 1
		end
	end
	fs:SetText(best)
end

function view.timeText(stamp)
	if type(stamp) ~= "number" or stamp <= 0 then
		return "--:--"
	end
	return date("%H:%M", stamp)
end

local function qualityOf(link)
	if link ~= nil and _G.C_Item and C_Item.GetItemInfo then
		local _, _, q = C_Item.GetItemInfo(link)
		if q ~= nil and (not _G.issecretvalue or not _G.issecretvalue(q)) then
			return q
		end
	end
	return 1
end

local function winnerText(record)
	local label = record.winner and ns.standingsRows.displayName(record.winner) or "No winner"
	local tier = record.tier and ns.voters.tierName(ns.voters.tierChar(record.tier))
	if tier then
		label = label .. " — " .. tier
	end
	if record.voided then
		label = label .. " · Voided"
	end
	return label
end

local function buildRow(row)
	row.timeText = UIStyle.Text(row, "small", "LEFT")
	row.timeText:SetTextColor(UIStyle.Color("dim"))
	row.timeText:SetWidth(44)
	row.timeText:SetPoint("LEFT", row, "LEFT", 6, 0)
	row.nameText = UIStyle.Text(row, "body", "LEFT")
	row.nameText:SetPoint("LEFT", row, "LEFT", 56, 0)
	row.nameText:SetPoint("RIGHT", row, "RIGHT", -178, 0)
	if row.nameText.SetWordWrap then
		row.nameText:SetWordWrap(false)
	end
	row.winnerText = UIStyle.Text(row, "small", "RIGHT")
	row.winnerText:SetWidth(170)
	row.winnerText:SetPoint("RIGHT", row, "RIGHT", -8, 0)
end

local function bindRow(row, record)
	row.record = record
	row.timeText:SetText(view.timeText(record.time))
	local w = (row.GetWidth and row:GetWidth()) or 340
	clip(row.nameText, ns.createRows.itemTitle(record.link or ""), math.max(24, w - 240))
	row.nameText:SetTextColor(UIStyle.Quality(qualityOf(record.link)))
	clip(row.winnerText, winnerText(record), 170)
	row.winnerText:SetTextColor(UIStyle.Color(record.voided and "bad" or "textSoft"))
end

local function headLabel(header, text, width, offset)
	local fs = UIStyle.Text(header, "small", "CENTER")
	fs:SetTextColor(UIStyle.Color("dim"))
	fs:SetWidth(width)
	fs:SetPoint("RIGHT", header, "RIGHT", -offset, 0)
	fs:SetText(text)
	return fs
end

function view.build(page)
	view.page = page
	local left, right = ns.tool.createSplitPanes(page, ns.tool.window, 0.45, 300)
	page.leftPane, page.rightPane = left, right

	page.list = UIStyle.CreateScrollList(left, {
		rowHeight = ROW_H,
		spacing = 4,
		padding = 4,
		barGap = 16,
		combat = true,
		isSelected = function(item)
			return item ~= nil and view.selectedRoll == item.rollSeq
		end,
		buildRow = buildRow,
		bindRow = bindRow,
		onSelect = function(item)
			if item then
				view.selectedRoll = item.rollSeq
				view.refreshDetail()
			end
		end,
	})
	page.list:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -8)
	page.list:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -8, 8)
	page.region = page.list
	page.empty = UIStyle.Text(left, "body", "CENTER")
	page.empty:SetTextColor(UIStyle.Color("dim"))
	page.empty:SetPoint("CENTER", 0, 0)
	page.empty:SetText("No rolls yet.")

	local detail = CreateFrame("Frame", nil, right)
	detail:SetPoint("TOPLEFT", right, "TOPLEFT", 8, -8)
	detail:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -8, 8)
	page.detail = detail

	page.socketHit = CreateFrame("Button", nil, detail)
	page.socketHit:SetSize(56, 56)
	page.socketHit:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, 0)
	page.socket = ns.createRows.createSocketIcon(page.socketHit, 56)
	page.socket:SetAllPoints(page.socketHit)
	ns.tooltips.bind(page.socketHit, function(self)
		local record = view.selectedRoll and ns.history.get(view.selectedRoll)
		if not record then
			return
		end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:SetHyperlink(record.link)
		GameTooltip:Show()
	end)

	local nameInset = CreateFrame("Frame", nil, detail, "BackdropTemplate")
	nameInset:SetHeight(56)
	nameInset:SetPoint("TOPLEFT", detail, "TOPLEFT", 68, 0)
	nameInset:SetPoint("TOPRIGHT", detail, "TOPRIGHT", 0, 0)
	UIStyle.Box(nameInset, 0.55)
	page.nameInset = nameInset
	page.itemName = UIStyle.Text(nameInset, "body", "LEFT")
	page.itemName:SetTextColor(UIStyle.Color("text"))
	page.itemName:SetPoint("TOPLEFT", nameInset, "TOPLEFT", 8, -6)
	page.itemName:SetPoint("TOPRIGHT", nameInset, "TOPRIGHT", -8, -6)
	page.itemName:SetWordWrap(true)
	page.itemName:SetMaxLines(2)
	page.itemName:SetHeight(28)
	-- The Master Looter note rides in the header inset under the name (design D6
	-- stores it on the record); single-line, clear of the result line and voters.
	page.noteText = UIStyle.Text(nameInset, "small", "LEFT")
	page.noteText:SetTextColor(UIStyle.Color("dim"))
	page.noteText:SetPoint("TOPLEFT", nameInset, "TOPLEFT", 8, -38)
	page.noteText:SetPoint("TOPRIGHT", nameInset, "TOPRIGHT", -8, -38)
	page.noteText:SetHeight(14)
	if page.noteText.SetWordWrap then
		page.noteText:SetWordWrap(false)
	end
	if page.noteText.SetMaxLines then
		page.noteText:SetMaxLines(1)
	end
	page.noteText:Hide()

	page.voidMark = UIStyle.Text(detail, "small", "RIGHT")
	page.voidMark:SetTextColor(UIStyle.Color("bad"))
	page.voidMark:SetText("Voided")
	page.voidMark:SetPoint("TOPRIGHT", detail, "TOPRIGHT", 0, -62)
	page.voidMark:Hide()

	page.resultLine = UIStyle.Text(detail, "small", "LEFT")
	page.resultLine:SetTextColor(UIStyle.Color("text"))
	page.resultLine:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -64)
	page.resultLine:SetPoint("TOPRIGHT", detail, "TOPRIGHT", 0, -64)
	page.resultLine:SetHeight(28)
	page.resultLine:SetWordWrap(true)
	page.resultLine:SetMaxLines(2)
	if page.resultLine.SetJustifyV then
		page.resultLine:SetJustifyV("TOP")
	end

	local header = CreateFrame("Frame", nil, detail, "BackdropTemplate")
	header:SetHeight(ROW_H)
	header:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -100)
	header:SetPoint("TOPRIGHT", detail, "TOPRIGHT", 0, -100)
	UIStyle.Box(header, 0.45)
	page.tableHeader = header
	local nameHead = UIStyle.Text(header, "small", "LEFT")
	nameHead:SetTextColor(UIStyle.Color("dim"))
	nameHead:SetPoint("LEFT", header, "LEFT", 6, 0)
	nameHead:SetText("Name")
	page.colVote = headLabel(header, "Vote", 48, 234)
	page.colNeed = headLabel(header, "Need", 40, 186)
	page.colSpecs = headLabel(header, "Specs", 90, 88)
	page.colProfs = headLabel(header, "Profs", 80, 0)

	page.voters = UIStyle.CreateScrollList(detail, {
		rowHeight = ROW_H,
		spacing = 4,
		padding = 4,
		barGap = 16,
		combat = true,
		selectable = false,
		buildRow = ns.voterRows.buildHistoryRow,
		bindRow = function(row, voterRow)
			ns.voterRows.bindHistoryRow(row, voterRow)
		end,
	})
	page.voters:SetPoint("TOPLEFT", detail, "TOPLEFT", 0, -126)
	page.voters:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", 0, 0)
	view.layout()
end

function view.layout()
	local page = view.page
	if not (page and page.leftPane) then
		return
	end
	ns.tool.layoutSplit(page.leftPane, page.rightPane, page, 0.45, 300)
end

function view.onResize()
	view.layout()
	if view.page then
		if view.page.list then
			view.page.list:RepaintRows()
		end
		if view.page.voters then
			view.page.voters:RepaintRows()
		end
	end
end

local function resolveSelection(items)
	if #items == 0 then
		view.selectedRoll = nil
		return nil
	end
	for _, item in ipairs(items) do
		if item.rollSeq == view.selectedRoll then
			return item
		end
	end
	view.selectedRoll = items[1].rollSeq
	return items[1]
end

-- Re-ask for missing rolls at most once per allowance window while the tab is open;
-- the engine pull loop paces and defers during draws itself.
local function fetchThrottled()
	local now = ns.now and ns.now()
	if type(now) ~= "number" or now - view.lastFetchAt < 10 then
		return
	end
	view.lastFetchAt = now
	if ns.history and ns.history.fetchMissing then
		ns.history.fetchMissing()
	end
end

function view.refreshDetail()
	local page = view.page
	if not page then
		return
	end
	local record = view.selectedRoll and ns.history.get(view.selectedRoll)
	page.detail:SetShown(record ~= nil)
	if not record then
		return
	end
	page.socket:SetItem(record.link, qualityOf(record.link))
	page.itemName:SetText(ns.createRows.itemTitle(record.link or ""))
	page.itemName:SetTextColor(UIStyle.Quality(qualityOf(record.link)))
	local note = type(record.note) == "string" and record.note or ""
	page.noteText:SetText(note ~= "" and ("Master Looter: " .. note) or "")
	page.noteText:SetShown(note ~= "")
	page.voidMark:SetShown(record.voided == true)
	page.resultLine:SetText(record.resultLine or ns.history.resultLine(record))
	page.voters:SetItems(record.voters or {}, false)
end

function view.select(rollSeq)
	view.selectedRoll = rollSeq
	view.refresh()
end

function view.refresh()
	local page = view.page
	if not page then
		return
	end
	view.layout()
	local items = {}
	for index, record in ipairs(ns.history.records()) do
		items[index] = record
	end
	resolveSelection(items)
	page.list:SetItems(items, true)
	page.empty:SetShown(#items == 0)
	fetchThrottled()
	view.refreshDetail()
	if ns.toolfocus then
		ns.toolfocus.rebuild("history", true)
	end
end

ns.on("HISTORY_CHANGED", function()
	if view.page then
		view.refresh()
	end
end)

ns.tool.register("history", view)
