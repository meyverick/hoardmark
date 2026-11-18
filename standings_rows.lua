-- standings_rows.lua -- row building, sorting, and ScrollList/header builders for Standings.

local ns = _G.Hoardmark

local PAD_LEFT, PAD_RIGHT = 10, 10
local ROLE_ATLAS = {
	TANK = "groupfinder-icon-role-large-tank",
	HEALER = "groupfinder-icon-role-large-heal",
	DAMAGER = "groupfinder-icon-role-large-dps",
}

local rows = {
	-- Per-column starting direction: Raider ascending, the numbers descending (PR first by default).
	START_DIR = { name = "asc", ep = "desc", ip = "desc", pr = "desc" },
	DEFAULT_SORT = { key = "pr", dir = "desc" },
}
ns.standingsRows = rows

-- "Meyverick-Stormrage" shows as "Meyverick"; surnamed characters keep their surname.
function rows.displayName(full)
	return ns.bareName(full) or full or ""
end

function rows.priorityText(row)
	return string.format("%.2f", row.ep / (row.ip + ns.session.PR_BASE))
end

-- One entry per present member (the player included); tracked-but-absent members never show.
function rows.build(present)
	local list = {}
	for _, name in ipairs(present) do
		local row = ns.session.row(name) or { ep = ns.session.DEFAULT_EP, ip = ns.session.DEFAULT_IP }
		list[#list + 1] = { name = name, ep = row.ep, ip = row.ip, pr = row.ep / (row.ip + ns.session.PR_BASE) }
	end
	return list
end

function rows.sort(list, key, dir)
	local sign = dir == "asc" and 1 or -1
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
	ep = { "Effort Points", "Earned by showing up and clearing content. Higher EP means higher priority." },
	ip = { "Item Points", "Spent when you win loot with Need, Specs or Profession. Roll wins are free." },
	pr = { "Priority", "PR = EP / (IP + 100). The higher ratio wins within a tier." },
	name = { "Raider", "Present group members only." },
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
	row.name:SetPoint("RIGHT", row, "RIGHT", -190, 0)
	row.name:SetJustifyH("LEFT")
	row.ep = UIStyle.Number(row, 54, "text")
	row.ip = UIStyle.Number(row, 54, "text")
	row.pr = UIStyle.Number(row, 52, "voice")
	row.ep:SetPoint("RIGHT", row, "RIGHT", -128, 0)
	row.ip:SetPoint("RIGHT", row, "RIGHT", -66, 0)
	row.pr:SetPoint("RIGHT", row, "RIGHT", -PAD_RIGHT, 0)
	row.onHot = function(self, hot)
		if hot and self.target then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetText(rows.displayName(self.target))
			GameTooltip:AddLine("EP " .. self.epValue .. "  IP " .. self.ipValue)
			GameTooltip:Show()
		else
			GameTooltip:Hide()
		end
	end
end

function rows.bindRow(row, item, selectedTarget, rowWidth)
	row.target, row.epValue, row.ipValue = item.name, item.ep, item.ip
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
	clipName(row.name, rows.displayName(item.name), math.max(54, (rowWidth or row:GetWidth() or 320) - 226))
	row.name:SetTextColor(UIStyle.Class(class))
	row.ep:SetText(tostring(item.ep))
	row.ip:SetText(tostring(item.ip))
	row.pr:SetText(string.format("%.2f", item.pr))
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
