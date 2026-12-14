-- facts_wire.lua -- compact wire codec for one voter's eligibility and pricing fact set.
-- Encodes 10 fields (tri-state 1/0/?, ownedLevel number/-/?, professions Name:skill,
-- tri-state spec names) so FACTS and DECLARE messages always stay under the 255-byte
-- addon message ceiling. Legacy 9-field payloads decode with secondSpec = nil.

local ns = _G.Hoardmark

local wire = {
	FIELD_COUNT = 10,
	MIN_FIELD_COUNT = 9,
	MAX_PROFS = 2,
	MAX_LEVEL = 999,
	MAX_ILVL = 100000,
	-- Worst-case envelope overhead: HDM1|DECLARE|<32B drawId>|N| (48 bytes).
	HEADER_RESERVE = 48,
}
ns.factsWire = wire

local function encodeTri(value)
	if value == true then
		return "1"
	elseif value == false then
		return "0"
	end
	return "?"
end

local function decodeTri(text)
	if text == "1" then
		return true, true
	elseif text == "0" then
		return false, true
	elseif text == "?" then
		return nil, true
	end
	return nil, false
end

local function validSpecText(text)
	if type(text) ~= "string" or text == "" or #text > 40 then
		return false
	end
	if not text:match("^[A-Za-z][A-Za-z /'-]*$") then
		return false
	end
	local tokens = 0
	for token in (text .. "/"):gmatch("(.-)/") do
		tokens = tokens + 1
		if tokens > 3 or token:match("^%s") or token:match("%s$") or token == "" then
			return false
		end
	end
	return true
end

local function encodeSpec(value)
	if value == false then
		return "-"
	elseif validSpecText(value) then
		return value
	end
	return "?"
end

local function decodeSpec(text)
	if text == "?" then
		return nil, true
	elseif text == "-" then
		return false, true
	elseif validSpecText(text) then
		return text, true
	end
	return nil, false
end

local function encodeProfs(profs)
	if profs == nil then
		return "?"
	end
	if type(profs) ~= "table" then
		return "?"
	end
	local names = {}
	for name in pairs(profs) do
		if type(name) == "string" and name ~= "" then
			names[#names + 1] = name
		end
	end
	table.sort(names)
	local parts = {}
	for index = 1, math.min(wire.MAX_PROFS, #names) do
		local name = names[index]
		local skill = math.max(0, math.floor(tonumber(profs[name]) or 0))
		parts[#parts + 1] = name .. ":" .. tostring(skill)
	end
	return table.concat(parts, ",")
end

local function decodeProfs(text)
	if text == "?" then
		return nil, true
	end
	if text == "" then
		return {}, true
	end
	local result, count = {}, 0
	for item in (text .. ","):gmatch("(.-),") do
		count = count + 1
		if count > wire.MAX_PROFS then
			return nil, false
		end
		local name, skillText = item:match("^([^:,]+):(%d+)$")
		if not name then
			return nil, false
		end
		local skill = tonumber(skillText)
		if not skill or skill < 0 or skill > 9999 then
			return nil, false
		end
		result[name] = skill
	end
	return result, true
end

-- PROFILE reuses these tri-state codecs verbatim (D2).
wire.encodeSpec, wire.decodeSpec = encodeSpec, decodeSpec
wire.encodeProfs, wire.decodeProfs = encodeProfs, decodeProfs

local function encodeOwned(value)
	if value == false then
		return "-"
	elseif type(value) == "number" and value >= 0 and value < wire.MAX_ILVL then
		return tostring(math.floor(value))
	end
	return "?"
end

local function decodeOwned(text)
	if text == "?" then
		return nil, true
	elseif text == "-" then
		return false, true
	end
	if not text:match("^%d+$") then
		return nil, false
	end
	local num = tonumber(text)
	if not num or num < 0 or num >= wire.MAX_ILVL then
		return nil, false
	end
	return num, true
end

local function encodeAvgIlvl(value)
	if type(value) == "number" and value > 0 and value < wire.MAX_ILVL then
		return string.format("%.2f", value)
	end
	return "?"
end

local function decodeAvgIlvl(text)
	if text == "?" then
		return nil, true
	end
	if not text:match("^%d+%.?%d*$") then
		return nil, false
	end
	local num = tonumber(text)
	if not num or not (num > 0) or num >= wire.MAX_ILVL then
		return nil, false
	end
	return num, true
end

local function escapedLength(fields)
	local total = math.max(0, #fields - 1) -- pipe delimiters between fields
	local escape = ns.escapeField
	for _, value in ipairs(fields) do
		local text = escape and escape(value) or tostring(value)
		total = total + #text
	end
	return total
end

-- Encode a fact set table into 10 wire fields. Asserts/checks the 255-byte message budget.
function wire.encode(set, headerBytes)
	set = type(set) == "table" and set or {}
	local classField = (type(set.classToken) == "string" and set.classToken:match("^[A-Z]+$")) and set.classToken or "?"
	local specField = encodeSpec(set.specName)
	local levelField = (type(set.level) == "number" and set.level >= 1 and set.level <= wire.MAX_LEVEL)
			and tostring(math.floor(set.level))
		or "?"
	local fields = {
		classField,
		specField,
		levelField,
		encodeProfs(set.professions),
		encodeTri(set.knowsRecipe),
		encodeTri(set.ownsCollectible),
		encodeTri(set.canUse),
		encodeOwned(set.ownedLevel),
		encodeAvgIlvl(set.avgIlvl),
		encodeSpec(set.secondSpec),
	}
	local reserve = type(headerBytes) == "number" and headerBytes or wire.HEADER_RESERVE
	local limit = ns.MAX_MESSAGE_BYTES or 255
	if escapedLength(fields) + reserve > limit then
		return nil, "facts exceed 255-byte budget"
	end
	return fields
end

-- Decode wire fields starting at offset (default 1): 10 fields current, 9 legacy.
-- Returns set table, or nil and reason. A missing field 10 decodes secondSpec = nil.
function wire.decode(fields, offset)
	if type(fields) ~= "table" then
		return nil, "missing fields"
	end
	local start = offset or 1
	if #fields < start + wire.MIN_FIELD_COUNT - 1 then
		return nil, "truncated facts"
	end
	local fClass = fields[start]
	local fSpec = fields[start + 1]
	local fLevel = fields[start + 2]
	local fProfs = fields[start + 3]
	local fRecipe = fields[start + 4]
	local fCollect = fields[start + 5]
	local fCanUse = fields[start + 6]
	local fOwned = fields[start + 7]
	local fAvg = fields[start + 8]
	local fSecond = fields[start + 9]

	local classToken
	if fClass ~= "?" then
		if type(fClass) ~= "string" or not fClass:match("^[A-Z]+$") then
			return nil, "bad class"
		end
		classToken = fClass
	end

	local specName, specOk = decodeSpec(fSpec)
	if not specOk then
		return nil, "bad spec"
	end
	local secondSpec
	if fSecond ~= nil then
		local secondOk
		secondSpec, secondOk = decodeSpec(fSecond)
		if not secondOk then
			return nil, "bad secondSpec"
		end
	end

	local level
	if fLevel ~= "?" then
		if type(fLevel) ~= "string" or not fLevel:match("^%d+$") then
			return nil, "bad level"
		end
		local n = tonumber(fLevel)
		if not n or n < 1 or n > wire.MAX_LEVEL then
			return nil, "bad level"
		end
		level = n
	end

	local profs, profOk = decodeProfs(fProfs)
	if not profOk then
		return nil, "bad professions"
	end
	local knowsRecipe, recipeOk = decodeTri(fRecipe)
	if not recipeOk then
		return nil, "bad recipe flag"
	end
	local ownsCollectible, collectOk = decodeTri(fCollect)
	if not collectOk then
		return nil, "bad collectible flag"
	end
	local canUse, useOk = decodeTri(fCanUse)
	if not useOk then
		return nil, "bad canUse flag"
	end
	local ownedLevel, ownedOk = decodeOwned(fOwned)
	if not ownedOk then
		return nil, "bad ownedLevel"
	end
	local avgIlvl, avgOk = decodeAvgIlvl(fAvg)
	if not avgOk then
		return nil, "bad avgIlvl"
	end

	return {
		classToken = classToken,
		specName = specName,
		secondSpec = secondSpec,
		level = level,
		professions = profs,
		knowsRecipe = knowsRecipe,
		ownsCollectible = ownsCollectible,
		canUse = canUse,
		ownedLevel = ownedLevel,
		avgIlvl = avgIlvl,
	}
end
