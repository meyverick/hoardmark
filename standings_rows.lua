-- standings_rows.lua -- row building, sorting, and ScrollList/header builders for Standings.

local ns = _G.Hoardmark

local PAD_LEFT, PAD_RIGHT = 10, 10
local ROLE_ATLAS = {
	TANK = "groupfinder-icon-role-large-tank",
	HEALER = "groupfinder-icon-role-large-heal",
	DAMAGER = "groupfinder-icon-role-large-dps",
}

local rows = {
	-- Per-column starting direction: Raider ascending, the numbers descending (Tickets first by default).
	START_DIR = { name = "asc", ip = "desc", tickets = "desc", ilvlCur = "desc", ilvlMax = "desc" },
	DEFAULT_SORT = { key = "tickets", dir = "desc" },
}
ns.standingsRows = rows

-- "Meyverick-Stormrage" shows as "Meyverick"; surnamed characters keep their surname.
function rows.displayName(full)
	return ns.bareName(full) or full or ""
end

function rows.sessionStartText(ts)
	if not ts or ts <= 0 then
		return "Session started --:--"
	end
	return "Session started " .. date("%H:%M", ts)
end

-- One entry per present member (the player included); tracked-but-absent members never show.
-- Item-level state derives from the ephemeral presence map: no entry means no
-- answer ever arrived, an entry without a level means the addon is present but
-- silent, otherwise the cell renders session current over session max.
function rows.build(present)
	local list = {}
	local map = ns.ilvl and ns.ilvl.entries
	for _, name in ipairs(present) do
		local row = ns.session.row(name) or { ip = ns.session.DEFAULT_IP }
		local ip = row.ip or 0
		local entry = map and map[name]
		local cur = entry and entry.cur
		local state = entry == nil and "noaddon" or (cur == nil and "waiting" or "ok")
		list[#list + 1] = {
			name = name,
			ip = ip,
			tickets = ns.tickets and ns.tickets.weight(ip) or 100,
			ilvlCur = cur,
			ilvlMax = entry and entry.max,
			ilvlState = state,
			outdated = state == "ok" and ns.ilvl and ns.ilvl.isOutdated(name) or false,
		}
	end
	return list
end

function rows.sort(list, key, dir)
	local sign = dir == "asc" and 1 or -1
	-- Item-level keys compare parsed numbers with members lacking data pinned
	-- below every ranked member in both directions.
	local ilvlKey = key == "ilvlCur" and "ilvlCur" or key == "ilvlMax" and "ilvlMax" or nil
	if ilvlKey then
		table.sort(list, function(a, b)
			local left, right = a[ilvlKey], b[ilvlKey]
			if left == nil and right == nil then
				return a.name < b.name
			end
			if left == nil then
				return false
			end
			if right == nil then
				return true
			end
			if left ~= right then
				if sign == 1 then
					return left < right
				end
				return left > right
			end
			return a.name < b.name
		end)
		return list
	end
	table.sort(list, function(a, b)
		local left, right = a[key], b[key]
		if key == "name" then
			left, right = rows.displayName(left):lower(), rows.displayName(right):lower()
		end
		if left ~= right then
			if sign == 1 then
				return left < right
			end
			return left > right
		end
		return a.name < b.name
	end)
	return list
end

-- Toggle a column: a new column starts in its own direction, the same column flips.
function rows.toggle(sort, key)
	if sort.key == key then
		return { key = key, dir = sort.dir == "asc" and "desc" or "asc" }
	end
	return { key = key, dir = rows.START_DIR[key] }
end

function rows.arrow(sort, key)
	if sort.key ~= key then
		return ""
	end
	return sort.dir == "asc" and " ^" or " v"
end

-- Present names: the player plus the roster, de-duplicated.
function rows.presentNames()
	local names, seen = {}, {}
	local function add(name)
		if name and not seen[name] then
			seen[name] = true
			names[#names + 1] = name
		end
	end
	add(ns.playerName())
	for _, member in ipairs(ns.roster()) do
		add(member.name)
	end
	return names
end

-- Header explanations shown on hover and exposed on controller focus.
rows.HEADER_TIPS = {
	ip = { "Item Points", "Spent when you win loot with Need against competition. Greed and Roll wins are free." },
	tickets = {
		"Need Tickets",
		"Each 50 IP halves the chance of winning Need (100 tickets at 0 IP, 50 at 50 IP).",
	},
	name = { "Raider", "Present group members only." },
	ilvl = {
		"Item Level",
		"Session current over session max average item level, two decimals. The badge marks an outdated addon; version strings are never shown.",
	},
}

local function clipName(fs, text, maxW)
	fs:SetText(text)
	if not (fs.GetStringWidth and maxW and maxW > 12) then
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

function rows.buildRow(row)
	local UIStyle = ns.UIStyle
	row.mark = UIStyle.Mark(row, "ARTWORK", "accent", 1, 2)
	row.mark:SetSize(3, 18)
	row.mark:SetPoint("LEFT", row, "LEFT", 3, 0)
	row.mark:Hide()
	row.roleIcon = row:CreateTexture(nil, "ARTWORK")
	row.roleIcon:SetSize(18, 18)
	row.roleIcon:SetPoint("LEFT", row, "LEFT", PAD_LEFT, 0)
	row.roleIcon:Hide()
	row.name = UIStyle.Text(row, "body")
	row.name:SetPoint("LEFT", row, "LEFT", PAD_LEFT + 22, 0)
	row.name:SetPoint("RIGHT", row, "RIGHT", -234, 0)
	row.name:SetJustifyH("LEFT")
	row.ip = UIStyle.Number(row, 54, "text")
	row.tickets = UIStyle.Number(row, 60, "voice")
	row.ilvl = UIStyle.Number(row, 86, "text")
	row.tickets:SetPoint("RIGHT", row, "RIGHT", -PAD_RIGHT, 0)
	row.ip:SetPoint("RIGHT", row, "RIGHT", -78, 0)
	row.ilvl:SetPoint("RIGHT", row, "RIGHT", -140, 0)
	row.waitMark = row:CreateTexture(nil, "OVERLAY")
	row.waitMark:SetSize(16, 16)
	row.waitMark:SetPoint("CENTER", row.ilvl, "CENTER", 0, 0)
	row.waitMark:SetAtlas("worldquest-questmarker-questionmark", false)
	row.waitMark:Hide()
	row.noAddonMark = row:CreateTexture(nil, "OVERLAY")
	row.noAddonMark:SetSize(16, 16)
	row.noAddonMark:SetPoint("CENTER", row.ilvl, "CENTER", 0, 0)
	row.noAddonMark:SetAtlas("adventureguide-redx", false)
	row.noAddonMark:Hide()
	row.outBadge = row:CreateTexture(nil, "OVERLAY")
	row.outBadge:SetSize(12, 12)
	row.outBadge:SetPoint("BOTTOMRIGHT", row.roleIcon, "BOTTOMRIGHT", 4, -4)
	row.outBadge:SetAtlas("uitools-icon-warning", false)
	row.outBadge:Hide()
	row.onHot = function(self, hot)
		if hot and self.target then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(rows.displayName(self.target))
			GameTooltip:AddLine("IP " .. self.ipValue .. "  Tickets " .. self.ticketsValue)
			if self.ilvlLine then
				GameTooltip:AddLine(self.ilvlLine)
			end
			GameTooltip:Show()
		else
			GameTooltip:Hide()
		end
	end
end

function rows.bindRow(row, item, selectedTarget, rowWidth)
	row.target, row.ipValue, row.ticketsValue = item.name, item.ip, item.tickets
	if item.ilvlState == "ok" then
		row.ilvl:SetText(string.format("%.2f/%.2f", item.ilvlCur, item.ilvlMax))
		row.waitMark:Hide()
		row.noAddonMark:Hide()
		row.ilvlLine = "iLvl "
			.. string.format("%.2f", item.ilvlCur)
			.. " / "
			.. string.format("%.2f", item.ilvlMax)
			.. (item.outdated and " (addon outdated)" or "")
	elseif item.ilvlState == "waiting" then
		row.ilvl:SetText("")
		row.waitMark:Show()
		row.noAddonMark:Hide()
		row.ilvlLine = "iLvl: waiting for data"
	else
		row.ilvl:SetText("")
		row.waitMark:Hide()
		row.noAddonMark:Show()
		row.ilvlLine = "iLvl: no addon reply"
	end
	row.outBadge:SetShown(item.ilvlState == "ok" and item.outdated == true)
	local token = ns.senderToken(item.name)
	local class = token and ns.eligibility.classToken(token)
	local role = ns.groupRole and ns.groupRole(item.name)
	local atlas = role and ROLE_ATLAS[role]
	if atlas then
		row.roleIcon:SetAtlas(atlas, false)
		row.roleIcon:Show()
	else
		row.roleIcon:Hide()
	end
	local UIStyle = ns.UIStyle
	clipName(row.name, rows.displayName(item.name), math.max(54, (rowWidth or row:GetWidth() or 320) - 266))
	row.name:SetTextColor(UIStyle.Class(class))
	row.ip:SetText(tostring(item.ip))
	row.tickets:SetText(tostring(item.tickets))
	local picked = selectedTarget == item.name
	row.mark:SetShown(picked)
	if row.ResultBG then
		row.ResultBG:Show()
	end
	if row.Highlight then
		row.Highlight:Show()
	end
end

function rows.buildHeaderLabel(header, title, width, rightDist, rightInset)
	local label = ns.UIStyle.Text(header, "small", "dim")
	label:SetWidth(width)
	label:SetPoint("RIGHT", header, "RIGHT", -(rightDist + (rightInset or PAD_RIGHT)), 0)
	label:SetJustifyH("CENTER")
	label:SetText(title)
	return label
end
