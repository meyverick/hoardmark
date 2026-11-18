-- eligibility.lua -- tag-only tier gating. Need and Roll are always enabled; an untagged item
-- enables Specs for every class; a Profession tier needs a held primary profession (self-attested,
-- never verifiable by the host). Unit reads that are sealed fail closed.

local ns = _G.Hoardmark

local elig = {}
ns.eligibility = elig

local function normalizeClass(text)
	return type(text) == "string" and (text:lower():gsub("[%s_]", "")) or nil
end

-- Class token of a unit ("WARRIOR"), nil when unknown or sealed.
function elig.classToken(unit)
	if not _G.UnitClass then
		return nil
	end
	local _, token = UnitClass(unit)
	return ns.readable(token)
end

-- Primary professions held by the player: GetProfessions() lists only the real professions, so a
-- collapsed skill header can never appear; each name must be in the shipped primary list.
function elig.heldProfessions()
	local held = {}
	if not (_G.GetProfessions and _G.GetProfessionInfo) then
		return held
	end
	local list = { GetProfessions() }
	for slot = 1, 2 do
		local index = list[slot]
		if index then
			local name = GetProfessionInfo(index)
			if ns.PROFESSION_SET[name] then
				held[name] = true
			end
		end
	end
	return held
end

-- Icon (FileDataID) of the first held primary profession the item's tags name, nil when none matches.
function elig.professionIcon(tags)
	local wanted, any = {}, false
	for _, name in ipairs((tags or {}).professions or {}) do
		wanted[name], any = true, true
	end
	if not (any and _G.GetProfessions and _G.GetProfessionInfo) then
		return nil
	end
	local list = { GetProfessions() }
	for slot = 1, 2 do
		local index = list[slot]
		if index then
			local name, icon = GetProfessionInfo(index)
			if wanted[name] and ns.PROFESSION_SET[name] then
				return icon
			end
		end
	end
	return nil
end

-- tags: { specs = {"Warrior:Arms"}, professions = {"Mining"} }. Returns tiers and reasons.
-- professions is the set the declarer holds; the host passes nil and trusts the tags.
function elig.tiers(tags, classToken, professions)
	tags = tags or {}
	local specs, profTags = tags.specs or {}, tags.professions or {}
	local tiers = { N = true, R = true, S = true, P = false }
	local reasons = {}
	if #specs > 0 then
		tiers.S = false
		local mine = normalizeClass(classToken)
		for _, key in ipairs(specs) do
			if mine and normalizeClass(key:match("^([^:]+)")) == mine then
				tiers.S = true
			end
		end
		if not tiers.S then
			reasons.S = "Specs is limited to: " .. table.concat(specs, ", ")
		end
	end
	if #profTags == 0 then
		reasons.P = "This item has no profession tag"
	elseif professions == nil then
		tiers.P = true
	else
		for _, name in ipairs(profTags) do
			if professions[name] then
				tiers.P = true
			end
		end
		if not tiers.P then
			reasons.P = "Profession needs: " .. table.concat(profTags, ", ")
		end
	end
	return tiers, reasons
end

-- Host check for an inbound declaration: the voter's class is read from the live roster.
function elig.hostAllows(tags, voter, tier)
	if tier == "N" or tier == "R" or tier == "X" then
		return true
	end
	if tier == "S" and #((tags or {}).specs or {}) == 0 then
		return true
	end
	local token = ns.senderToken(voter)
	local class = token and elig.classToken(token)
	if tier == "S" and not class then
		return false
	end
	local tiers = elig.tiers(tags, class, nil)
	return tiers[tier] == true
end
