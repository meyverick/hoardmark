-- logs_view.lua -- the EP / IP Logs tab: read-only WowScrollBoxList feed in a marble inset, Live /
-- Archive toggle, clickable + PAD3 category filter cycle, responsive line truncation, and onHot tooltips.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local view = { mode = "live", filterIndex = 1 }
ns.logsView = view

view.FILTERS = {
	{ key = "all", label = "Filter: All" },
	{ key = "award", label = "Filter: Awards" },
	{ key = "adjust", label = "Filter: Adjust" },
	{ key = "bulk", label = "Filter: Bulk" },
	{ key = "reset", label = "Filter: Resets" },
}

-- Palette token names for log entry categories.
local CATEGORY_TOKEN = {
	award = "voice",
	adjust = "text",
	bulk = "good",
	reset = "bad",
	session = "bad",
	import = "dim",
	combat = "dim",
}

function view.categoryToken(category)
	return CATEGORY_TOKEN[category] or "text"
end

-- Display time only; ordering always comes from (epoch, seq).
function view.timeText(stamp)
	if type(stamp) ~= "number" or stamp <= 0 then
		return "--:--"
	end
	return date("%H:%M", stamp)
end

-- Raw pipes from notes and reasons show doubled, like chat.
local function safe(text)
	return (tostring(text or ""):gsub("|", "||"))
end

function view.format(entry)
	local line = view.timeText(entry.time)
		.. "  "
		.. (entry.category or "")
		.. "  "
		.. ns.standingsRows.displayName(entry.target or "")
		.. "  "
		.. (entry.delta or "")
	if entry.reason and entry.reason ~= "" then
		line = line .. "  - " .. (entry.category == "award" and entry.reason or safe(entry.reason))
	end
	return line
end

function view.detail(entry)
	return (entry.actor or "?")
		.. " -> "
		.. (entry.target or "?")
		.. "  EP "
		.. (entry.epAfter or 0)
		.. "  IP "
		.. (entry.ipAfter or 0)
		.. "  ("
		.. entry.epoch
		.. ":"
		.. entry.seq
		.. ")"
end

function view.activeFilter()
	return view.FILTERS[view.filterIndex or 1] or view.FILTERS[1]
end

function view.matchesFilter(entry)
	local key = view.activeFilter().key
	if key == "all" then
		return true
	elseif key == "reset" then
		return entry.category == "reset" or entry.category == "session"
	end
	return entry.category == key
end

function view.cycleFilter()
	view.filterIndex = (view.filterIndex % #view.FILTERS) + 1
	ns.sound.play("tick")
	view.refresh()
	return view.activeFilter().key
end

function view.items()
	local source
	if view.mode == "archive" then
		source = {}
		local history = ns.logs.history()
		for index = #history, 1, -1 do
			source[#source + 1] = history[index]
		end
	else
		source = ns.logs.newestFirst()
	end
	if view.activeFilter().key == "all" then
		return source
	end
	local out = {}
	for _, entry in ipairs(source) do
		if view.matchesFilter(entry) then
			out[#out + 1] = entry
		end
	end
	return out
end

function view.countText(count)
	return count .. (count == 1 and " Entry" or " Entries")
end

local function clipLine(fs, text, maxW)
	fs:SetText(text)
	if not (fs.GetStringWidth and maxW and maxW > 24) then
		return
	end
	if (fs:GetStringWidth() or 0) <= maxW then
		return
	end
	local lo, hi, best = 1, #text, "..."
	while lo <= hi do
		local mid = math.floor((lo + hi) / 2)
		local cand = text:sub(1, mid) .. "..."
		fs:SetText(cand)
		if (fs:GetStringWidth() or 0) <= maxW then
			best, lo = cand, mid + 1
		else
			hi = mid - 1
		end
	end
	fs:SetText(best)
end

local function onHotRow(self, hot)
	if hot and self.entry then
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(view.format(self.entry))
		GameTooltip:AddLine(view.detail(self.entry))
		GameTooltip:Show()
	else
		GameTooltip:Hide()
	end
end

local function buildRow(row)
	row.band = UIStyle.Mark(row, "ARTWORK", "text", 0.85, 2)
	row.band:SetSize(2, 16)
	row.band:SetPoint("LEFT", row, "LEFT", 6, 0)
	row.text = UIStyle.Text(row, "small", "text")
	row.text:SetPoint("LEFT", 14, 0)
	row.text:SetPoint("RIGHT", -8, 0)
	row.text:SetJustifyH("LEFT")
	row.onHot = onHotRow
end

local function bindRow(row, entry)
	row.entry = entry
	local token = view.categoryToken(entry.category)
	row.band:SetVertexColor(UIStyle.Color(token))
	row.band:Show()
	row.text:SetKey(token)
	if row.ResultBG then
		row.ResultBG:Show()
	end
	if row.Highlight then
		row.Highlight:Show()
	end
	local w = (view.page and view.page.list and view.page.list:GetWidth()) or 720
	clipLine(row.text, view.format(entry), math.max(180, w - 46))
end

function view.build(page)
	view.page = page
	local rowH = UIStyle.Size("target")
	page.count = UIStyle.Text(page, "small", "dim")
	page.count:SetPoint("TOPLEFT", page, "TOPLEFT", 2, -6)
	page.archive = UIStyle.CreateRedButton(page, "Archive", 78, function()
		view.mode = "archive"
		view.refresh()
	end)
	page.live = UIStyle.CreateRedButton(page, "Live", 68, function()
		view.mode = "live"
		view.refresh()
	end)
	page.filterBtn = UIStyle.CreateRedButton(page, "Filter: All", 120, view.cycleFilter)
	page.archive:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 0)
	page.live:SetPoint("RIGHT", page.archive, "LEFT", -4, 0)
	page.filterBtn:SetPoint("RIGHT", page.live, "LEFT", -6, 0)
	page.list = UIStyle.CreateScrollList(page, {
		rowHeight = rowH,
		spacing = 4,
		padding = 4,
		barGap = 16,
		combat = true,
		blizzardRow = true,
		buildRow = buildRow,
		bindRow = bindRow,
	})
	page.list:SetPoint("TOPLEFT", page, "TOPLEFT", 0, -34)
	page.list:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
	page.region = page.list
	page.empty = UIStyle.Text(page.list, "body", "dim")
	page.empty:SetPoint("CENTER", 0, 0)
end

function view.onResize()
	if view.page and view.page.list then
		view.page.list:RepaintRows()
	end
end

function view.refresh()
	local page = view.page
	if not page then
		return
	end
	local items = view.items()
	page.list:SetItems(items, false)
	page.count:SetText(view.countText(#items))
	page.filterBtn:SetText(view.activeFilter().label)
	page.empty:SetText(
		view.mode == "archive" and "No archived history. Import an archive string to see it here."
			or "No log entries yet."
	)
	page.empty:SetShown(#items == 0)
	page.live:SetEnabled(view.mode ~= "live")
	page.archive:SetEnabled(view.mode ~= "archive")
	if ns.toolfocus then
		ns.toolfocus.rebuild("logs", true)
	end
end

function view.zones()
	local page, fm = view.page, ns.toolfocus and ns.toolfocus.fm
	local zones = {
		{ name = "mode", controls = { page.filterBtn, page.live, page.archive }, columns = 3 },
	}
	if #page.list.items > 0 then
		zones[#zones + 1] = page.list:ZoneSpec(fm, "rows")
	end
	return zones
end

function view.default()
	local page = view.page
	return (page.list and (page.list:RowForIndex(1) or page.list.focusProxy)) or page.live
end

function view.binds(fm)
	fm:Bind("PAD3", function()
		view.cycleFilter()
	end, "Filter")
end

function view.legend()
	return {}
end

ns.tool.register("logs", view)
