-- eligibility.lua -- which tiers a player may press. Roll and Pass are always open. Need and Greed
-- share one item filter: a player passes when any present rule passes (class and spec, held
-- profession with the optional recipe narrowing, a collectible not yet owned, or gear the client says
-- the player can use now). An empty filter means usable by everyone: Need open, Greed off.
-- Pure over a facts table; the host rebuilds a facts table from reported wire facts plus live
-- roster class/level and re-runs the exact same evaluator.

local ns = _G.Hoardmark

local elig = { CHECKING = "Checking whether you can use this..." }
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

-- Character level of a unit (> 0), nil when unknown or sealed.
function elig.unitLevel(unit)
	if type(_G.UnitLevel) ~= "function" then
		return nil
	end
	local ok, level = pcall(UnitLevel, unit)
	level = ok and ns.readable(level) or nil
	if type(level) == "number" and level > 0 then
		return math.floor(level)
	end
	return nil
end

-- The tagged classes as one line: "Warrior, Paladin" or "Warrior:Arms".
local function classList(specs)
	local names = {}
	for _, key in ipairs(specs) do
		names[#names + 1] = (key:gsub(":All$", ""))
	end
	return table.concat(names, ", ")
end

-- pass, reason, unanswerable
local function classRule(filter, facts)
	local mine = normalizeClass(facts.classToken)
	local unanswerable = false
	for _, key in ipairs(filter.specs) do
		local class, spec = key:match("^([^:]+):(.+)$")
		if mine and class and normalizeClass(class) == mine then
			if spec == "All" then
				return true
			end
			if facts.specName == nil then
				unanswerable = true
			elseif spec:lower() == facts.specName:lower() then
				return true
			end
		end
	end
	if not mine then
		return false, "Could not check your class", true
	end
	if unanswerable then
		return false, "Could not check your spec", true
	end
	return false, "Needs " .. classList(filter.specs)
end

-- Need on a recipe also needs the character's level to reach the item's required level.
local function levelRule(facts, itemId)
	local level = facts.level
	local required = facts.requiredLevel and facts.requiredLevel(itemId)
	if type(level) ~= "number" or type(required) ~= "number" then
		return false, "Could not check your level", true
	end
	if level < required then
		return false, "Needs level " .. required
	end
	return true
end

-- Need judges a recipe now: the profession skill and the character level must both be reached.
-- Greed judges the expected learner: holding the profession is enough. Both need the recipe unlearned.
local function professionRule(filter, facts, itemId, needNow)
	if facts.professions == nil then
		return false, "Could not check your professions", true
	end
	local recipe, held = filter.recipe, facts.professions
	local holds, learned, answered, open = false, false, true, false
	for _, name in ipairs(filter.professions) do
		local rank = held[name]
		if rank then
			holds = true
			if not recipe then
				return true
			end
			if not needNow or rank >= recipe.skill then
				local known = facts.knowsSpell and facts.knowsSpell(recipe.spell)
				if known == false then
					open = true
				elseif known == nil then
					answered = false
				else
					learned = true
				end
			end
		end
	end
	if not holds then
		return false, "Needs " .. table.concat(filter.professions, ", ")
	end
	if open then
		if needNow then
			return levelRule(facts, itemId)
		end
		return true
	end
	if not answered then
		return false, "Could not check your recipes", true
	end
	if learned then
		return false, "Already learned"
	end
	return false, "Needs " .. filter.professions[1] .. " skill " .. recipe.skill
end

local function wearRule(facts, itemId)
	local usable = facts.canUse and facts.canUse(itemId)
	if usable == nil then
		return false, "Could not check whether you can use this", true
	end
	if usable then
		return true
	end
	return false, "Cannot use this item yet"
end

local function collectRule(filter, facts, itemId)
	if filter.collect == "wear" then
		return wearRule(facts, itemId)
	end
	local owned = facts.owns and facts.owns(filter.collect, itemId)
	if owned == nil then
		return false, "Could not check your collection", true
	end
	if owned then
		return false, "Already collected"
	end
	return true
end

-- { pass, unrestricted, failed = { { rule, why, unanswerable } }, pending }
function elig.evaluate(filter, facts, itemId, tier)
	if ns.filter.isEmpty(filter) then
		return { pass = true, unrestricted = true, failed = {} }
	end
	local result = { pass = false, unrestricted = false, failed = {} }
	local wear = filter.collect == "wear"
	local needNow = tier ~= "G"
	local rules = {
		{ "class", #filter.specs > 0 and not (wear and needNow), classRule },
		{ "profession", #filter.professions > 0, professionRule },
		{ "collect", filter.collect ~= nil and not (wear and not needNow and #filter.specs > 0), collectRule },
	}
	for _, rule in ipairs(rules) do
		if rule[2] then
			local pass, why, unanswerable = rule[3](filter, facts, itemId, needNow)
			if pass then
				result.pass = true
			else
				result.failed[#result.failed + 1] = { rule = rule[1], why = why, unanswerable = unanswerable == true }
			end
		end
	end
	if result.pass then
		result.failed = {}
	end
	for _, entry in ipairs(result.failed) do
		if entry.unanswerable then
			result.pending = true
		end
	end
	return result
end

local function reasonText(failed)
	local lines = {}
	for _, entry in ipairs(failed) do
		lines[#lines + 1] = entry.why
	end
	return table.concat(lines, "; ")
end

-- The tier map, the reasons for a disabled tier, the Need result, and which tiers are still pending.
-- An unreadable owned gear level (`facts.ownedUnknown`) keeps Need pending so it reads "checking".
function elig.tiers(filter, facts, itemId, ended)
	facts = facts or {}
	local need = elig.evaluate(filter, facts, itemId, "N")
	local greed = elig.evaluate(filter, facts, itemId, "G")
	local tiers, reasons, pending = { X = true, R = true }, {}, {}
	if need.unrestricted then
		tiers.N, tiers.G = true, false
		reasons.G = "No restriction on this item: use Roll"
	else
		tiers.N, tiers.G = need.pass, greed.pass
		pending.N, pending.G = need.pending == true, greed.pending == true
		if not need.pass then
			reasons.N = (pending.N and not ended) and elig.CHECKING or reasonText(need.failed)
		end
		if not greed.pass then
			reasons.G = (pending.G and not ended) and elig.CHECKING or reasonText(greed.failed)
		end
	end
	if tiers.N and facts.ownedUnknown then
		tiers.N = false
		pending.N = true
		reasons.N = (not ended) and elig.CHECKING or "Could not check your owned gear"
	end
	return tiers, reasons, need, pending
end

local function rebuildReported(reported, rosterClass, rosterLevel)
	reported = type(reported) == "table" and reported or {}
	return {
		classToken = rosterClass or reported.classToken,
		specName = reported.specName,
		level = rosterLevel or reported.level,
		professions = reported.professions,
		knowsSpell = function()
			return reported.knowsRecipe
		end,
		owns = function()
			return reported.ownsCollectible
		end,
		canUse = function()
			return reported.canUse
		end,
		requiredLevel = function(id)
			return ns.eligibilityFacts and ns.eligibilityFacts.requiredLevel and ns.eligibilityFacts.requiredLevel(id)
		end,
	}
end

local function rosterCheck(voter, reported)
	local token = ns.senderToken(voter)
	local rosterClass = token and elig.classToken(token) or nil
	local rosterLevel = token and elig.unitLevel(token) or nil
	if type(reported) == "table" then
		if
			rosterClass
			and reported.classToken
			and normalizeClass(rosterClass) ~= normalizeClass(reported.classToken)
		then
			return nil, nil, "reported class contradicts roster"
		end
		if rosterLevel and type(reported.level) == "number" and rosterLevel ~= reported.level then
			return nil, nil, "reported level contradicts roster"
		end
	end
	return rosterClass, rosterLevel, nil
end

local function needsRosterClass(filter, tier)
	if ns.filter.isEmpty(filter) then
		return false
	end
	local wear = filter.collect == "wear"
	local needNow = tier ~= "G"
	local classActive = #filter.specs > 0 and not (wear and needNow)
	if not classActive then
		return false
	end
	-- Class-only filter (or Greed on wear+class with no professions) needs the roster class.
	return #filter.professions == 0 and (filter.collect == nil or (wear and not needNow))
end

-- Host re-check of a declaration against reported facts and live roster.
-- Returns: allowed (bool), reasonOrHold (string|nil), unverified (bool).
-- Rejects only on definite failure or roster contradiction; unknown non-roster facts accept
-- and mark unverified; unreadable roster class on a class-requiring filter returns false, "hold".
function elig.hostAllows(filter, voter, tier, reportedFacts, itemId)
	if tier == "X" or tier == "R" then
		return true, nil, false
	end
	if tier ~= "N" and tier ~= "G" then
		return false, "unavailable tier", false
	end
	local rosterClass, rosterLevel, contradiction = rosterCheck(voter, reportedFacts)
	if contradiction then
		return false, contradiction, false
	end
	if ns.filter.isEmpty(filter) then
		if tier == "G" then
			return false, "Greed is not available on an unrestricted item", false
		end
		return true, nil, false
	end
	if needsRosterClass(filter, tier) and not rosterClass then
		return false, "hold", false
	end
	local rebuilt = rebuildReported(reportedFacts, rosterClass, rosterLevel)
	local result = elig.evaluate(filter, rebuilt, itemId, tier)
	if result.pass then
		return true, nil, false
	end
	if result.pending then
		return true, nil, true
	end
	return false, reasonText(result.failed), false
end

-- True when a respondent's latest reported facts definitely leave Need open (unknowns excluded).
function elig.hostEligibleNeed(filter, voter, reportedFacts, itemId)
	if type(reportedFacts) ~= "table" then
		return false
	end
	if reportedFacts.ownedLevel == nil then
		return false
	end
	local rosterClass, rosterLevel, contradiction = rosterCheck(voter, reportedFacts)
	if contradiction then
		return false
	end
	if needsRosterClass(filter, "N") and not rosterClass then
		return false
	end
	local rebuilt = rebuildReported(reportedFacts, rosterClass, rosterLevel)
	local result = elig.evaluate(filter, rebuilt, itemId, "N")
	return result.pass == true
end
