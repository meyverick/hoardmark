-- standings_rows.lua -- row building, sorting, and ScrollList/header builders for Standings.

local ns = _G.Hoardmark

local PAD_LEFT = 10
local ROLE_ATLAS = {
	TANK = "groupfinder-icon-role-large-tank",
	HEALER = "groupfinder-icon-role-large-heal",
	DAMAGER = "groupfinder-icon-role-large-dps",
}

local rows = {
	-- Per-column starting direction: Raider ascending, the numbers descending (Tickets first by default).
	START_DIR = { name = "asc", ip = "desc", tickets = "desc", ilvlCur = "desc", ilvlMax = "desc" },
	DEFAULT_SORT = { key = "tickets", dir = "desc" },
	-- One column table for cells and headers (D5 Option B): every column sits 8u
	-- clear of its neighbour -- Tickets 50 wide at 10 from the right, IP 44 at 68,
	-- iLvl 80 at 120, Profs 88 at 208, Specs 100 at 304; the name starts 32 from
	-- the left and the columns together reserve 412, so at the 1100x540 host split
	-- (row width 553) the name room is 109u, ending 8u before the Specs column.
	NAME_LEFT = 32,
	NAME_RESERVE = 412,
	COLUMNS = {
		{ key = "tickets", label = "Tickets", width = 50, offset = 10 },
		{ key = "ip", label = "IP", width = 44, offset = 68 },
		{ key = "ilvl", label = "iLvl", width = 80, offset = 120 },
		{ key = "profs", label = "Profs", width = 88, offset = 208 },
		{ key = "specs", label = "Specs", width = 100, offset = 304 },
	},
}
ns.standingsRows = rows

-- Compact cell abbreviations (D5). Tied trees arrive "/"-joined ("Arms/Fury") and
-- render "+"-joined so " / " stays unambiguous for Active / Dual; professions sort
-- alphabetically by FULL name before abbreviating.
rows.PROF_ABBR = {
	Alchemy = "Alch",
	Blacksmithing = "BS",
	Enchanting = "Ench",
	Engineering = "Eng",
	Herbalism = "Herb",
	Leatherworking = "LW",
	Mining = "Mine",
	Skinning = "Skin",
	Tailoring = "Tailor",
}
rows.SPEC_ABBR = {
	Protection = "Prot",
	Retribution = "Ret",
	["Beast Mastery"] = "BM",
	Marksmanship = "MM",
	Survival = "Surv",
	Assassination = "Assa",
	Combat = "Comb",
	Subtlety = "Sub",
	Discipline = "Disc",
	Shadow = "Shad",
	Elemental = "Ele",
	Enhancement = "Enh",
	Restoration = "Resto",
	Arcane = "Arc",
	Affliction = "Affl",
	Demonology = "Demo",
	Destruction = "Destro",
	Balance = "Bal",
	["Feral Combat"] = "Feral",
}

-- Profession entries sorted by full name: { { name = ..., rank = ... }, ... }.
function rows.sortedProfessions(profs)
	local list = {}
	if type(profs) ~= "table" then
		return list
	end
	local names = {}
	for name in pairs(profs) do
		if type(name) == "string" and name ~= "" then
			names[#names + 1] = name
		end
	end
	table.sort(names)
	for _, name in ipairs(names) do
		list[#list + 1] = { name = name, rank = profs[name] }
	end
	return list
end

local function abbrevProf(name)
	return rows.PROF_ABBR[name] or name:sub(1, 5)
end

local function abbrevSpec(value)
	local parts = {}
	for token in (value .. "/"):gmatch("(.-)/") do
		parts[#parts + 1] = rows.SPEC_ABBR[token] or token
	end
	return table.concat(parts, "+")
end

-- Resolve the session profile entry and cell state for one row item. State mapping:
-- host-inspected addon-less members are "inspected"; no ilvl entry AND no profile
-- entry is "noaddon"; an ilvl entry (or a non-inspect profile entry) with profile
-- fields still nil is "waiting"; any known field makes the entry "ok".
-- The third return is the effective Profs state: an inspected member who never
-- answered (ilvlState "noaddon") will never send professions, so Profs reads as
-- "noaddon" ("-" / "no reply yet", matching iLvl) while Specs keeps "inspected";
-- an inspected member who DID answer (ilvlState "waiting"/"ok") keeps "inspected"
-- so Profs stays pending ("?" / "not reported yet"). Everywhere else it equals
-- the second return. bindRow and the Inspector both pass it to the profs builders.
function rows.profileFor(item)
	local entry = item.profile
	if entry == nil and ns.profile and ns.profile.entries then
		entry = ns.profile.entries[item.name]
	end
	-- No preset state is honoured: entries mutate in place (an inspect-only entry
	-- can gain a real reporter's secondSpec/professions and flip source), so the
	-- state always derives from the entry's CURRENT source and fields.
	if entry and entry.source == "inspect" then
		local profsState = item.ilvlState == "noaddon" and "noaddon" or "inspected"
		return entry, "inspected", profsState
	end
	if entry == nil then
		if item.ilvlState == "noaddon" then
			return nil, "noaddon", "noaddon"
		end
		if item.ilvlState == "ok" or item.ilvlState == "waiting" then
			return nil, "waiting", "waiting"
		end
		if ns.ilvl and ns.ilvl.entries and ns.ilvl.entries[item.name] then
			return nil, "waiting", "waiting"
		end
		return nil, "noaddon", "noaddon"
	end
	if entry.specName ~= nil or entry.secondSpec ~= nil or entry.professions ~= nil then
		return entry, "ok", "ok"
	end
	return entry, "waiting", "waiting"
end

-- Compact Specs cell text: "Prot / Fury", "Arms+Fury / Prot"; a confirmed absent
-- Dual Spec (secondSpec == false) is "Bal / -" / "Arms+Fury / -" while an unknown
-- Dual Spec (secondSpec == nil, inspected or legacy reporting) stays bare;
-- "-" for known none or no-addon, "?" while an addon-present profile is pending.
function rows.specsCell(entry, state)
	local active = entry and type(entry.specName) == "string" and abbrevSpec(entry.specName) or nil
	local dual = entry and type(entry.secondSpec) == "string" and abbrevSpec(entry.secondSpec) or nil
	if active and dual then
		return active .. " / " .. dual
	end
	if active then
		return entry.secondSpec == false and active .. " / -" or active
	end
	if dual then
		if entry and entry.specName == false then
			return "- / " .. dual
		end
		return dual
	end
	if entry and entry.specName == false then
		return "-"
	end
	return state == "noaddon" and "-" or "?"
end

-- Compact Profs cell text: "BS / Eng" sorted by full profession name; "-" for a
-- known-empty profile or no-addon (including inspected addon-less, via the
-- effective Profs state), "?" while pending.
function rows.profsCell(entry, state)
	if entry and type(entry.professions) == "table" then
		local sorted = rows.sortedProfessions(entry.professions)
		if #sorted == 0 then
			return "-"
		end
		local parts = {}
		for _, prof in ipairs(sorted) do
			parts[#parts + 1] = abbrevProf(prof.name)
		end
		return table.concat(parts, " / ")
	end
	return state == "noaddon" and "-" or "?"
end

-- Full un-abbreviated tooltip lines, shared by mouse hover, PadNav focus, and the
-- Inspector Raider Profile block (one builder, one code path).
function rows.specLine(entry, state)
	if entry and type(entry.specName) == "string" then
		local line = "Spec: " .. entry.specName
		if type(entry.secondSpec) == "string" then
			line = line .. " (Dual: " .. entry.secondSpec .. ")"
		elseif entry.secondSpec == false then
			line = line .. " (Dual: None)"
		elseif entry.source == "inspect" then
			line = line .. " (inspected)"
		end
		return line
	end
	if entry and entry.specName == false then
		local line = "Spec: None"
		if type(entry.secondSpec) == "string" then
			line = line .. " (Dual: " .. entry.secondSpec .. ")"
		elseif entry.secondSpec == false then
			line = line .. " (Dual: None)"
		elseif entry.source == "inspect" then
			line = line .. " (inspected)"
		end
		return line
	end
	return state == "noaddon" and "Spec: no reply yet" or "Spec: not reported yet"
end

function rows.profsLine(entry, state)
	if entry and type(entry.professions) == "table" then
		local sorted = rows.sortedProfessions(entry.professions)
		if #sorted == 0 then
			return "Professions: None"
		end
		local parts = {}
		for _, prof in ipairs(sorted) do
			local rank = prof.rank
			local rankText = type(rank) == "number" and string.format("%.0f", rank) or tostring(rank or 0)
			parts[#parts + 1] = prof.name .. " " .. rankText
		end
		return "Professions: " .. table.concat(parts, ", ")
	end
	return state == "noaddon" and "Professions: no reply yet" or "Professions: not reported yet"
end

function rows.ilvlLine(item)
	if item.ilvlState == "ok" then
		return "iLvl "
			.. string.format("%.2f", item.ilvlCur or 0)
			.. " / "
			.. string.format("%.2f", item.ilvlMax or 0)
			.. (item.outdated and " (addon outdated)" or "")
	elseif item.ilvlState == "waiting" then
		return "iLvl: not reported yet"
	end
	return "iLvl: no reply yet"
end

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
-- Item-level state: 'ok' with a level, 'waiting' when the addon is present but silent
-- (a version-only ilvl entry, or a reporting profile with no ilvl entry — the member
-- answered PROFILE, so 'no addon' would be false), and 'noaddon' only when neither an
-- ilvl entry nor a reporting-source profile entry exists. An inspect-only entry
-- (addon-less member the host inspected) stays 'noaddon' for iLvl.
function rows.build(present)
	local list = {}
	local map = ns.ilvl and ns.ilvl.entries
	local profiles = ns.profile and ns.profile.entries
	for _, name in ipairs(present) do
		local row = ns.session.row(name) or { ip = ns.session.DEFAULT_IP }
		local ip = row.ip or 0
		local entry = map and map[name]
		local profEntry = profiles and profiles[name] or nil
		local cur = entry and entry.cur
		local state
		if entry then
			state = cur == nil and "waiting" or "ok"
		elseif profEntry and profEntry.source ~= "inspect" then
			state = "waiting"
		else
			state = "noaddon"
		end
		local item = {
			name = name,
			ip = ip,
			tickets = ns.tickets and ns.tickets.weight(ip) or 100,
			ilvlCur = cur,
			ilvlMax = entry and entry.max,
			ilvlState = state,
			outdated = state == "ok" and ns.ilvl and ns.ilvl.isOutdated(name) or false,
			profile = profEntry,
		}
		local _, profileState = rows.profileFor(item)
		item.profileState = profileState
		list[#list + 1] = item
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
	specs = {
		"Specs",
		"Active / Dual talent specialization, abbreviated. Hover or focus a row for the full spec names.",
	},
	profs = {
		"Professions",
		"Primary professions with skill ranks, abbreviated. Hover or focus a row for the full names and ranks.",
	},
}

-- Explicit name room for a row width (D7): never negative, so a zero room shows "...".
function rows.nameRoom(rowWidth)
	return math.max(0, (rowWidth or 0) - rows.NAME_LEFT - rows.NAME_RESERVE)
end

local function clipName(fs, text, maxW)
	fs:SetText(text)
	if not (fs.GetStringWidth and maxW) then
		return
	end
	if (fs:GetStringWidth() or 0) <= maxW then
		return
	end
	if maxW <= 12 then
		fs:SetText("...")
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
	row.roleIcon = row:CreateTexture(nil, "ARTWORK")
	row.roleIcon:SetSize(18, 18)
	row.roleIcon:SetPoint("LEFT", row, "LEFT", PAD_LEFT, 0)
	row.roleIcon:Hide()
	row.name = UIStyle.Text(row, "body")
	row.name:SetPoint("LEFT", row, "LEFT", rows.NAME_LEFT, 0)
	row.name:SetJustifyH("LEFT")
	row.name:SetWordWrap(false)
	for _, col in ipairs(rows.COLUMNS) do
		local textCol = col.key == "specs" or col.key == "profs"
		local num = UIStyle.Text(row, textCol and "small" or "number", textCol and "CENTER" or "RIGHT")
		num:SetWidth(col.width)
		if num.SetWordWrap then
			num:SetWordWrap(false)
		end
		if num.SetMaxLines then
			num:SetMaxLines(1)
		end
		num:SetTextColor(UIStyle.Color(col.key == "tickets" and "titleYellow" or textCol and "textSoft" or "text"))
		num:SetPoint("RIGHT", row, "RIGHT", -col.offset, 0)
		row[col.key] = num
	end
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
			if self.specLine then
				GameTooltip:AddLine(self.specLine)
			end
			if self.profsLine then
				GameTooltip:AddLine(self.profsLine)
			end
			if self.ilvlLine then
				GameTooltip:AddLine(self.ilvlLine)
			end
			if self.ilvlHint then
				GameTooltip:AddLine(self.ilvlHint, nil, nil, nil, true)
			end
			GameTooltip:Show()
		else
			GameTooltip:Hide()
		end
	end
end

function rows.bindRow(row, item, selectedTarget, rowWidth)
	local UIStyle = ns.UIStyle
	row.target, row.ipValue, row.ticketsValue = item.name, item.ip, item.tickets
	local profEntry, profileState, profsState = rows.profileFor(item)
	row.specLine = rows.specLine(profEntry, profileState)
	row.profsLine = rows.profsLine(profEntry, profsState)
	row.ilvlLine = rows.ilvlLine(item)
	local specsKnown = profEntry ~= nil
		and (
			type(profEntry.specName) == "string"
			or type(profEntry.secondSpec) == "string"
			or profEntry.specName == false
		)
	local profsKnown = profEntry ~= nil and type(profEntry.professions) == "table"
	-- Over the bronze selection band, textSoft measures 4.17:1 and dim 2.10:1 in the
	-- Specs cell (pixel-sampled); the white 'text' token holds >= 5.88:1 there and
	-- stays inside the fixed Bronze/Gold palette, so a selected row binds Specs/Profs
	-- in 'text' regardless of known state. Unselected rows keep textSoft/dim.
	local selected = selectedTarget ~= nil and item.name == selectedTarget
	clipName(row.specs, rows.specsCell(profEntry, profileState), (row.specs.GetWidth and row.specs:GetWidth()) or 100)
	row.specs:SetTextColor(UIStyle.Color(selected and "text" or (specsKnown and "textSoft" or "dim")))
	clipName(row.profs, rows.profsCell(profEntry, profsState), (row.profs.GetWidth and row.profs:GetWidth()) or 88)
	row.profs:SetTextColor(UIStyle.Color(selected and "text" or (profsKnown and "textSoft" or "dim")))
	if item.ilvlState == "ok" then
		row.ilvl:SetText(string.format("%.2f/%.2f", item.ilvlCur, item.ilvlMax))
		row.waitMark:Hide()
		row.noAddonMark:Hide()
		row.ilvlHint = nil
	elseif item.ilvlState == "waiting" then
		row.ilvl:SetText("")
		row.waitMark:Show()
		row.noAddonMark:Hide()
		row.ilvlHint = "Hoardmark is present but has sent no item level."
			.. ((ns.canHost and ns.canHost()) and " Sync asks again." or "")
	else
		row.ilvl:SetText("")
		row.waitMark:Hide()
		row.noAddonMark:Show()
		row.ilvlHint = "Hoardmark has not answered for this member. It may not be installed."
			.. ((ns.canHost and ns.canHost()) and " Sync asks again." or "")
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
	local actualW = row.GetWidth and row:GetWidth()
	local w = (actualW and actualW > 40) and math.min(rowWidth or actualW, actualW) or (rowWidth or 320)
	local room = rows.nameRoom(w)
	row.name:SetWidth(room)
	clipName(row.name, rows.displayName(item.name), room)
	row.name:SetTextColor(UIStyle.Class(class))
	row.ip:SetText(tostring(item.ip))
	row.tickets:SetText(tostring(item.tickets))
end

function rows.buildHeaderLabel(header, col)
	local label = ns.UIStyle.Text(header, "small", "CENTER")
	label:SetTextColor(ns.UIStyle.Color("dim"))
	label:SetWidth(col.width)
	label:SetPoint("RIGHT", header, "RIGHT", -col.offset, 0)
	label:SetText(col.label)
	return label
end
