-- voters.lua -- the frozen voters table shared by the live card, the close record and
-- history (design D5, D7). One row per roster member, frozen at draw start: name,
-- available tiers, Need counter before the draw, active/second spec, professions, and
-- (while live) the member's vote and leaver/unavailable flag. Row cells never change
-- after the freeze; only vote and flag move. Pure tables: no game calls, no timers.
--
-- Codec (design D7): one wire field per row,
--   name~available~need~active~second~professions            (ROSTER)
--   name~available~need~active~second~professions~vote~flags (CLOSE and records)
-- available is a Need/Greed bit mask (Need 1, Greed 2; Roll and Pass are always open).
-- Specs and professions travel as positions in the fixed lists below: 0 is a known
-- none, an empty field is unknown, and a name outside the list travels as escaped
-- text. Professions travel as pos:rank entries joined by commas; "-" is a known
-- empty list and an empty field is unknown. Vote is -, n, g, r, p, or x for a
-- leaver (whose stored vote is void); flags is any of L (leaver) and U (unavailable).
-- The codecs never raise: a malformed row decodes to nil plus a reason.

local ns = _G.Hoardmark

local voters = {}
ns.voters = voters

--- The 24 spec names any Forever client can report (three trees per class, shared
--- names listed once), in class order. Position in this list is the wire form.
voters.SPECS = {
	"Arms",
	"Fury",
	"Protection",
	"Holy",
	"Retribution",
	"Beast Mastery",
	"Marksmanship",
	"Survival",
	"Assassination",
	"Combat",
	"Subtlety",
	"Discipline",
	"Shadow",
	"Elemental",
	"Enhancement",
	"Restoration",
	"Arcane",
	"Fire",
	"Frost",
	"Affliction",
	"Demonology",
	"Destruction",
	"Balance",
	"Feral Combat",
}

local specPosition = {}
for index, name in ipairs(voters.SPECS) do
	specPosition[name] = index
end

--- The 12 professions a row can name by position: the nine primary professions of
--- data/professions.lua, then the three secondary ones (recipes only). A row lists
--- at most the two primary professions plus the secondary one the item names; the
--- builder in drawhost enforces that, this list only names them.
local wireProfessions = {}
local professionPosition = {}
local function addProfession(name)
	if type(name) == "string" and name ~= "" and professionPosition[name] == nil then
		wireProfessions[#wireProfessions + 1] = name
		professionPosition[name] = #wireProfessions
	end
end
-- Lists come from data/professions.lua (loaded before voters.lua): primary order,
-- then the secondary professions in the same order filterdb recipe bits use.
for _, name in ipairs(ns.PROFESSIONS or {}) do
	addProfession(name)
end
for _, name in ipairs(ns.SECONDARY_PROFESSIONS or {}) do
	addProfession(name)
end
voters.PROFESSIONS = wireProfessions

local FLAG_LEAVER = "leaver"
local FLAG_UNAVAILABLE = "unavailable"

local TIER_CHARS = { n = true, g = true, r = true, p = true }
local TIER_NAMES = { n = "Need", g = "Greed", r = "Roll", p = "Pass" }

--- The wire vote character for a tier given as game name ("Need"), wire tier ("N"),
--- or vote character ("n"); nil for anything else (Pass included everywhere).
function voters.tierChar(value)
	if type(value) ~= "string" or value == "" then
		return nil
	end
	if value == "X" then -- the DECLARE wire tier for Pass; vote char is "p"
		return "p"
	end
	local first = value:sub(1, 1):lower()
	if
		TIER_CHARS[first]
		and (value == first or value == first:upper() or TIER_NAMES[first] ~= nil and value == TIER_NAMES[first])
	then
		return first
	end
	return nil
end

--- The human tier name for a vote character, or nil.
function voters.tierName(char)
	return TIER_NAMES[char]
end

--- The available-tiers bit mask (Need 1, Greed 2) for two booleans.
function voters.mask(canNeed, canGreed)
	return (canNeed and 1 or 0) + (canGreed and 2 or 0)
end

-- Masks are 0..3 (Need 1, Greed 2); Lua 5.1 has no bitwise operators.
function voters.canNeed(row)
	return row ~= nil and (row.available == 1 or row.available == 3)
end

function voters.canGreed(row)
	return row ~= nil and row.available >= 2
end

--- Order rank of a row's best available tier: Need 1, Greed 2, Roll 3. Roll and
--- Pass are never gated, so every roster row's best tier is at least Roll; rank 4
--- is only for a missing row.
function voters.bestRank(row)
	if row == nil then
		return 4
	end
	if voters.canNeed(row) then
		return 1
	end
	if voters.canGreed(row) then
		return 2
	end
	return 3
end

--- The best available tier name of a row ("Roll" at minimum), or nil for no row.
function voters.bestTier(row)
	local rank = voters.bestRank(row)
	if rank == 1 then
		return "Need"
	end
	if rank == 2 then
		return "Greed"
	end
	if rank == 3 then
		return "Roll"
	end
	return nil
end

--- Frozen-order comparison: best tier, then lowest Need counter, then name.
--- Returns -1, 0 or 1. Names are unique in a frozen roster, so 0 means the same row.
function voters.compare(a, b)
	local rankA, rankB = voters.bestRank(a), voters.bestRank(b)
	if rankA ~= rankB then
		return rankA < rankB and -1 or 1
	end
	if a.need ~= b.need then
		return a.need < b.need and -1 or 1
	end
	if a.name ~= b.name then
		return a.name < b.name and -1 or 1
	end
	return 0
end

--- A new array of the rows in frozen order. The input array is never touched.
function voters.sortRows(rows)
	local indexed = {}
	for index, row in ipairs(rows or {}) do
		indexed[index] = { row = row, index = index }
	end
	table.sort(indexed, function(a, b)
		local order = voters.compare(a.row, b.row)
		if order ~= 0 then
			return order < 0
		end
		return a.index < b.index
	end)
	local out = {}
	for index, entry in ipairs(indexed) do
		out[index] = entry.row
	end
	return out
end

--- True when the rows already stand in frozen order.
function voters.isFrozenOrder(rows)
	for index = 2, #(rows or {}) do
		if voters.compare(rows[index - 1], rows[index]) > 0 then
			return false
		end
	end
	return true
end

local function isInteger(value)
	return type(value) == "number"
		and value == value
		and value ~= math.huge
		and value ~= -math.huge
		and math.floor(value) == value
end

local function cleanSpecField(value, label)
	if value == nil or value == false then
		return value
	end
	if type(value) ~= "string" or value == "" or #value > 40 or value:find("%c") ~= nil then
		return nil, label .. " must be a spec name, false, or absent"
	end
	return value
end

local function cleanProfessions(value)
	if value == nil then
		return nil
	end
	if type(value) ~= "table" then
		return nil, "professions must be a list or absent"
	end
	local out = {}
	for index, entry in ipairs(value) do
		if
			type(entry) ~= "table"
			or type(entry.name) ~= "string"
			or entry.name == ""
			or #entry.name > 32
			or entry.name:find("%c") ~= nil
		then
			return nil, "profession " .. index .. " needs a name"
		end
		local rank = entry.rank
		if rank == nil then
			rank = 0
		end
		if not isInteger(rank) or rank < 0 or rank > 1000 then
			return nil, "profession " .. index .. " has a bad rank"
		end
		out[index] = { name = entry.name, rank = rank }
	end
	for key in pairs(value) do
		if not isInteger(key) or key < 1 or key > #out then
			return nil, "professions must be a plain list"
		end
	end
	if #out > 8 then
		return nil, "professions lists at most 8 entries"
	end
	return out
end

--- One frozen row from a member descriptor {name, available|tiers, need|counter,
--- active, second, professions, vote, flag}, or nil plus the reason. The
--- descriptor's tables are copied; later edits to them never reach the row.
-- (Roll is not a row field: it is ungated for every roster member.)
function voters.newRow(input)
	if type(input) ~= "table" then
		return nil, "voter is not a table"
	end
	local name = input.name
	if type(name) ~= "string" or name == "" or #name > 96 or name:find("%c") ~= nil then
		return nil, "voter needs a name"
	end
	local need = input.need
	if need == nil then
		need = input.counter
	end
	if need == nil then
		need = 0
	end
	if not isInteger(need) or need < 0 then
		return nil, "voter need counter must be a non-negative integer"
	end
	local available = input.available
	if available == nil and type(input.tiers) == "table" then
		available = voters.mask(input.tiers.need == true, input.tiers.greed == true)
	end
	if available == nil then
		available = 0
	end
	if not isInteger(available) or available < 0 or available > 3 then
		return nil, "voter available mask must be 0 to 3"
	end
	local active, activeWhy = cleanSpecField(input.active, "active spec")
	if activeWhy then
		return nil, activeWhy
	end
	local second, secondWhy = cleanSpecField(input.second, "second spec")
	if secondWhy then
		return nil, secondWhy
	end
	local professions, profWhy = cleanProfessions(input.professions)
	if profWhy then
		return nil, profWhy
	end
	local vote = nil
	if input.vote ~= nil then
		vote = voters.tierChar(input.vote)
		if vote == nil then
			return nil, "voter vote must be a tier"
		end
	end
	local flag = input.flag
	if flag ~= nil and flag ~= FLAG_LEAVER and flag ~= FLAG_UNAVAILABLE then
		return nil, "voter flag must be leaver, unavailable, or absent"
	end
	return {
		name = name,
		available = available,
		need = need,
		active = active,
		second = second,
		professions = professions,
		vote = vote,
		flag = flag,
	}
end

--- Freeze a whole roster: one validated row per member, duplicates refused,
--- in frozen order. Returns the rows or nil plus the reason.
function voters.freeze(members)
	if type(members) ~= "table" then
		return nil, "roster is not a table"
	end
	local rows, seen = {}, {}
	for index, input in ipairs(members) do
		local row, why = voters.newRow(input)
		if not row then
			return nil, "voter " .. index .. ": " .. tostring(why)
		end
		-- Separator/case forms of one name are one voter ("First Surname"
		-- and "First-Surname" alike), so the duplicate key folds them.
		local key = row.name:lower():gsub("[%s%-]+", "-")
		if seen[key] then
			return nil, "duplicate voter " .. row.name
		end
		seen[key] = true
		rows[index] = row
	end
	return voters.sortRows(rows)
end

--- The row for a name, or nil. A later joiner has no row.
function voters.rowFor(rows, name)
	for _, row in ipairs(rows or {}) do
		if row.name == name then
			return row
		end
	end
	return nil
end

function voters.indexOf(rows, name)
	for index, row in ipairs(rows or {}) do
		if row.name == name then
			return index
		end
	end
	return nil
end

function voters.hasRow(rows, name)
	return voters.rowFor(rows, name) ~= nil
end

--- Record one final vote. First vote stands: a second declaration, a vote from a
--- leaver, an unknown tier, or a name with no row all refuse (false) and change
--- nothing. Order never moves.
function voters.setVote(rows, name, tier)
	local char = voters.tierChar(tier)
	local row = voters.rowFor(rows, name)
	if char == nil or row == nil or row.flag == FLAG_LEAVER or row.vote ~= nil then
		return false
	end
	row.vote = char
	return true
end

function voters.voteOf(rows, name)
	local row = voters.rowFor(rows, name)
	return row and row.vote or nil
end

--- The wire vote character of a row: its vote, "-" when none, "x" for a leaver.
function voters.voteChar(row)
	if row == nil then
		return "-"
	end
	if row.flag == FLAG_LEAVER then
		return "x"
	end
	return row.vote or "-"
end

function voters.markLeaver(rows, name)
	local row = voters.rowFor(rows, name)
	if row == nil then
		return false
	end
	row.flag = FLAG_LEAVER
	return true
end

function voters.markUnavailable(rows, name)
	local row = voters.rowFor(rows, name)
	if row == nil or row.flag == FLAG_LEAVER then
		return false
	end
	row.flag = FLAG_UNAVAILABLE
	return true
end

function voters.markAvailable(rows, name)
	local row = voters.rowFor(rows, name)
	if row == nil or row.flag == FLAG_LEAVER then
		return false
	end
	row.flag = nil
	return true
end

--- Display word for a row's flag: "Leaver", "Unavailable", or "".
function voters.flagText(row)
	if row == nil then
		return ""
	end
	if row.flag == FLAG_LEAVER then
		return "Leaver"
	end
	if row.flag == FLAG_UNAVAILABLE then
		return "Unavailable"
	end
	return ""
end

--- Winner candidates for a tier in frozen order: rows holding that vote, leavers
--- excluded (their vote is void). The pick among them is the election's job.
function voters.candidates(rows, tier)
	local char = voters.tierChar(tier)
	local out = {}
	if char == nil then
		return out
	end
	for _, row in ipairs(rows or {}) do
		if row.vote == char and row.flag ~= FLAG_LEAVER then
			out[#out + 1] = row
		end
	end
	return out
end

local function escapePart(text)
	return (tostring(text):gsub("%%", "%%25"):gsub("~", "%%7E"):gsub(",", "%%2C"):gsub(":", "%%3A"))
end

local function unescapePart(text)
	return (text:gsub("%%3A", ":"):gsub("%%2C", ","):gsub("%%7E", "~"):gsub("%%25", "%%"))
end

local function specField(value)
	if value == nil then
		return ""
	end
	if value == false then
		return "0"
	end
	local position = specPosition[value]
	if position then
		return tostring(position)
	end
	return escapePart(value)
end

local function professionsField(professions)
	if professions == nil then
		return ""
	end
	if #professions == 0 then
		return "-"
	end
	local parts = {}
	for index, entry in ipairs(professions) do
		local position = professionPosition[entry.name]
		local namePart = position and tostring(position) or escapePart(entry.name)
		parts[index] = namePart .. ":" .. tostring(entry.rank)
	end
	return table.concat(parts, ",")
end

--- One row as one wire field. withVote adds the vote and flags fields (CLOSE and
--- history records); without it the row is the ROSTER form.
function voters.encodeRow(row, withVote)
	local parts = {
		escapePart(row.name),
		tostring(row.available),
		tostring(row.need),
		specField(row.active),
		specField(row.second),
		professionsField(row.professions),
	}
	if withVote then
		local flags = ""
		if row.flag == FLAG_LEAVER then
			flags = flags .. "L"
		end
		if row.flag == FLAG_UNAVAILABLE then
			flags = flags .. "U"
		end
		parts[#parts + 1] = voters.voteChar(row)
		parts[#parts + 1] = flags
	end
	return table.concat(parts, "~")
end

--- Every row as its own wire field, in the order given (frozen order for a roster).
function voters.encodeRows(rows, withVote)
	local out = {}
	for index, row in ipairs(rows or {}) do
		out[index] = voters.encodeRow(row, withVote)
	end
	return out
end

local function splitParts(text, separator)
	local parts = {}
	for part in (text .. separator):gmatch("(.-)" .. separator) do
		parts[#parts + 1] = part
	end
	return parts
end

local function decodeSpecField(text)
	if text == "" then
		return nil
	end
	if text == "0" then
		return false
	end
	if text:match("^%d+$") then
		return voters.SPECS[tonumber(text)]
	end
	return unescapePart(text)
end

local function decodeProfessionsField(text)
	if text == "" then
		return nil
	end
	if text == "-" then
		return {}
	end
	local out = {}
	for index, entryText in ipairs(splitParts(text, ",")) do
		local namePart, rankText = entryText:match("^([^:]*):(%d+)$")
		if namePart == nil then
			return nil, "bad profession entry"
		end
		local rank = tonumber(rankText)
		if rank == nil or rank < 0 or rank > 1000 then
			return nil, "bad profession rank"
		end
		local name = namePart
		if namePart:match("^%d+$") then
			name = wireProfessions[tonumber(namePart)]
			if name == nil then
				return nil, "bad profession position"
			end
		else
			name = unescapePart(namePart)
		end
		out[index] = { name = name, rank = rank }
	end
	return out
end

--- Parse one wire field back into a row, or nil plus the reason. Never raises.
function voters.decodeRow(text, withVote)
	if type(text) ~= "string" then
		return nil, "row is not text"
	end
	local fields = splitParts(text, "~")
	local expected = withVote and 8 or 6
	if #fields ~= expected then
		return nil, "row has " .. #fields .. " fields, expected " .. expected
	end
	if not fields[2]:match("^%d+$") or tonumber(fields[2]) == nil or tonumber(fields[2]) > 3 then
		return nil, "bad available mask"
	end
	if not fields[3]:match("^%d+$") then
		return nil, "bad need counter"
	end
	local active = decodeSpecField(fields[4])
	local second = decodeSpecField(fields[5])
	if fields[4]:match("^%d+$") and active == nil then
		return nil, "bad active spec position"
	end
	if fields[5]:match("^%d+$") and second == nil then
		return nil, "bad second spec position"
	end
	local professions, profWhy = decodeProfessionsField(fields[6])
	if profWhy then
		return nil, profWhy
	end
	local vote, flag = nil, nil
	if withVote then
		local flagsText = fields[8]
		if flagsText:find("[^LU]") ~= nil then
			return nil, "bad row flags"
		end
		if flagsText:find("L", 1, true) then
			flag = FLAG_LEAVER
		end
		if flagsText:find("U", 1, true) then
			flag = FLAG_UNAVAILABLE
		end
		local voteText = fields[7]
		if voteText == "x" then
			flag = FLAG_LEAVER
		elseif voteText == "-" then
			vote = nil
		elseif TIER_CHARS[voteText] then
			vote = voteText
		else
			return nil, "bad row vote"
		end
	end
	return voters.newRow({
		name = unescapePart(fields[1]),
		available = tonumber(fields[2]),
		need = tonumber(fields[3]),
		active = active,
		second = second,
		professions = professions,
		vote = vote,
		flag = flag,
	})
end

--- Parse a list of wire fields; one bad row fails the lot with its reason.
function voters.decodeRows(list, withVote)
	local out = {}
	for index, text in ipairs(list or {}) do
		local row, why = voters.decodeRow(text, withVote)
		if not row then
			return nil, "row " .. index .. ": " .. tostring(why)
		end
		out[index] = row
	end
	return out
end
