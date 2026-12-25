-- voterrows.lua -- shared frozen voter-row builders for the live card voters table
-- and the History detail table (design D10/D11): compact spec/profession cells,
-- vote/available text, full tooltip lines, and the two column layouts. A row is a
-- voters.lua frozen row; cells never reorder, votes rebind in place, and unknown
-- spec/profession cells read "?".

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local voterRows = {}
ns.voterRows = voterRows

local SPEC_ABBR = ns.standingsRows.SPEC_ABBR
local PROF_ABBR = ns.standingsRows.PROF_ABBR

local function abbrevSpec(value)
	local parts = {}
	for token in (value .. "/"):gmatch("(.-)/") do
		parts[#parts + 1] = SPEC_ABBR[token] or token
	end
	return table.concat(parts, "+")
end

local function abbrevProf(name)
	return PROF_ABBR[name] or UIStyle.Utf8Prefix(name, 5)
end

local function specParts(row)
	local active = row and type(row.active) == "string" and abbrevSpec(row.active) or nil
	local second = row and type(row.second) == "string" and abbrevSpec(row.second) or nil
	return active, second
end

--- Compact Specs cell: "Prot / Fury", "Bal / -" for a confirmed absent Dual Spec,
--- "-" for a known none, "?" while the spec is unknown.
function voterRows.specsText(row)
	local active, second = specParts(row)
	if active and second then
		return active .. " / " .. second
	end
	if active then
		return row.second == false and active .. " / -" or active
	end
	if second then
		return row.active == false and "- / " .. second or second
	end
	if row and row.active == false then
		return "-"
	end
	return "?"
end

--- Compact Profs cell: "BS / Eng", "-" for a known-empty list, "?" while unknown.
function voterRows.profsText(row)
	if row and type(row.professions) == "table" then
		if #row.professions == 0 then
			return "-"
		end
		local parts = {}
		for _, prof in ipairs(row.professions) do
			parts[#parts + 1] = abbrevProf(prof.name)
		end
		return table.concat(parts, " / ")
	end
	return "?"
end

--- Vote cell: the tier name, `Leaver` for a leaver row, or "—" before any vote.
function voterRows.voteText(row)
	if row == nil then
		return "—"
	end
	if row.flag == "leaver" then
		return "Leaver"
	end
	return (row.vote and ns.voters.tierName(row.vote)) or "—"
end

--- Available cell: the open gated tiers as initials ("N/G", "N", "G", "-");
--- Roll and Pass are open to every roster row and are never listed.
function voterRows.availableText(row)
	local need = ns.voters.canNeed(row)
	local greed = ns.voters.canGreed(row)
	if need and greed then
		return "N/G"
	end
	if need then
		return "N"
	end
	if greed then
		return "G"
	end
	return "-"
end

--- Full spec line for row tooltips (one builder for mouse hover and PadNav focus).
function voterRows.specLine(row)
	if row and type(row.active) == "string" then
		local line = "Spec: " .. row.active
		if type(row.second) == "string" then
			line = line .. " (Dual: " .. row.second .. ")"
		elseif row.second == false then
			line = line .. " (Dual: None)"
		end
		return line
	end
	if row and row.active == false then
		local line = "Spec: None"
		if type(row.second) == "string" then
			line = line .. " (Dual: " .. row.second .. ")"
		elseif row.second == false then
			line = line .. " (Dual: None)"
		end
		return line
	end
	return "Spec: unknown"
end

--- Full professions line for row tooltips, with exact ranks.
function voterRows.profsLine(row)
	if row and type(row.professions) == "table" then
		if #row.professions == 0 then
			return "Professions: None"
		end
		local parts = {}
		for _, prof in ipairs(row.professions) do
			local rank = prof.rank
			local rankText = type(rank) == "number" and string.format("%.0f", rank) or tostring(rank or 0)
			parts[#parts + 1] = prof.name .. " " .. rankText
		end
		return "Professions: " .. table.concat(parts, ", ")
	end
	return "Professions: unknown"
end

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

local function cell(row, field, role, justify)
	local fs = UIStyle.Text(row, role or "small", justify or "CENTER")
	fs:SetTextColor(UIStyle.Color("text"))
	if fs.SetWordWrap then
		fs:SetWordWrap(false)
	end
	if fs.SetMaxLines then
		fs:SetMaxLines(1)
	end
	row[field] = fs
	return fs
end

local function rightCell(row, field, width, offset, role, justify)
	local fs = cell(row, field, role, justify)
	fs:SetWidth(width)
	fs:SetPoint("RIGHT", row, "RIGHT", -offset, 0)
	return fs
end

local function nameCell(row, rightOffset)
	local fs = cell(row, "nameText", "body", "LEFT")
	fs:SetPoint("LEFT", row, "LEFT", 6, 0)
	fs:SetPoint("RIGHT", row, "RIGHT", -rightOffset, 0)
	return fs
end

local function onHotRow(self, hot)
	if hot and self.voterRow then
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(ns.standingsRows.displayName(self.voterRow.name))
		GameTooltip:AddLine(voterRows.specLine(self.voterRow))
		GameTooltip:AddLine(voterRows.profsLine(self.voterRow))
		GameTooltip:AddLine("Need counter: " .. tostring(self.voterRow.need or 0))
		GameTooltip:Show()
	else
		GameTooltip:Hide()
	end
end

local function bindCommon(row, voterRow)
	row.voterRow = voterRow
	local w = (row.GetWidth and row:GetWidth()) or 0
	local room = math.max(24, w - 372)
	clip(row.nameText, ns.standingsRows.displayName(voterRow.name), room)
	row.nameText:SetTextColor(UIStyle.Color("text"))
	local vote = voterRows.voteText(voterRow)
	clip(row.voteText, vote, 48)
	local voteKey = "text"
	if voterRow.flag == "leaver" then
		voteKey = "bad"
	elseif voterRow.vote == "n" then
		voteKey = "titleYellow"
	elseif voterRow.vote == nil then
		voteKey = "dim"
	end
	row.voteText:SetTextColor(UIStyle.Color(voteKey))
	clip(row.needText, tostring(voterRow.need or 0), 40)
	row.needText:SetTextColor(UIStyle.Color("titleYellow"))
	local specsKnown = voterRow.active ~= nil
	clip(row.specsText, voterRows.specsText(voterRow), 100)
	row.specsText:SetTextColor(UIStyle.Color(specsKnown and "textSoft" or "dim"))
	local profsKnown = type(voterRow.professions) == "table"
	clip(row.profsText, voterRows.profsText(voterRow), 88)
	row.profsText:SetTextColor(UIStyle.Color(profsKnown and "textSoft" or "dim"))
end

--- Live-card columns (design D10): name 140, vote 48, available 56, Need 40,
--- specs 100, professions 88, 8 apart, right-anchored so the name takes the rest.
function voterRows.buildCardRow(row)
	rightCell(row, "profsText", 88, 0)
	rightCell(row, "specsText", 100, 96)
	rightCell(row, "needText", 40, 204, "number")
	rightCell(row, "availText", 56, 252)
	rightCell(row, "voteText", 48, 316)
	nameCell(row, 372)
	row.onHot = onHotRow
end

function voterRows.bindCardRow(row, voterRow)
	bindCommon(row, voterRow)
	clip(row.availText, voterRows.availableText(voterRow), 56)
	row.availText:SetTextColor(
		UIStyle.Color((ns.voters.canNeed(voterRow) or ns.voters.canGreed(voterRow)) and "textSoft" or "dim")
	)
end

--- History-detail columns (design D10): vote 48, Need 40, specs 90, professions 80,
--- name takes the rest. The Available column is omitted in History.
function voterRows.buildHistoryRow(row)
	rightCell(row, "profsText", 80, 0)
	rightCell(row, "specsText", 90, 88)
	rightCell(row, "needText", 40, 186, "number")
	rightCell(row, "voteText", 48, 234)
	nameCell(row, 290)
	row.onHot = onHotRow
end

function voterRows.bindHistoryRow(row, voterRow)
	row.voterRow = voterRow
	local w = (row.GetWidth and row:GetWidth()) or 0
	clip(row.nameText, ns.standingsRows.displayName(voterRow.name), math.max(24, w - 290))
	row.nameText:SetTextColor(UIStyle.Color("text"))
	local voteKey = "text"
	if voterRow.flag == "leaver" then
		voteKey = "bad"
	elseif voterRow.vote == "n" then
		voteKey = "titleYellow"
	elseif voterRow.vote == nil then
		voteKey = "dim"
	end
	clip(row.voteText, voterRows.voteText(voterRow), 48)
	row.voteText:SetTextColor(UIStyle.Color(voteKey))
	clip(row.needText, tostring(voterRow.need or 0), 40)
	row.needText:SetTextColor(UIStyle.Color("titleYellow"))
	clip(row.specsText, voterRows.specsText(voterRow), 90)
	row.specsText:SetTextColor(UIStyle.Color(voterRow.active ~= nil and "textSoft" or "dim"))
	clip(row.profsText, voterRows.profsText(voterRow), 80)
	row.profsText:SetTextColor(UIStyle.Color(type(voterRow.professions) == "table" and "textSoft" or "dim"))
end
