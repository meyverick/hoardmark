-- eligibility.lua -- which tiers a player may press. Roll and Pass are always open. Need and Greed
-- share one item filter: a player passes when any present rule passes (class and spec, held
-- profession with the optional recipe narrowing, a collectible not yet owned, or gear the client says
-- the player can use now). An empty filter
-- means usable by everyone: Need open, Greed off. A check the client cannot answer does not pass.
-- Pure over a facts table (eligibility_facts.lua reads the real one); the host verifies only the
-- class from the roster and trusts every other rule.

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
	local recipe, held = filter.recipe, facts.professions or {}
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

-- { pass, unrestricted, failed = { { rule, why, unanswerable } } } for a filter, the facts of the
-- player, the item the filter belongs to, and the tier asked about ("N" by default). Gear differs
-- by tier: Need reads the `wear` rule (usable now, current level) and skips the class keys that
-- describe the expected wearer; Greed reads the class keys and skips `wear` unless no class key exists.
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
	-- Pending: nothing passes yet and some failed rule could still pass once it is answered.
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

-- The tier map, the reasons for a disabled tier, the Need result, and which tiers are still pending
-- (an unanswered check that may yet pass). Roll and Pass are always open. `ended` is true once the
-- draw is over, when a pending tier reads "could not be checked" instead of "checking".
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
	return tiers, reasons, need, pending
end

-- Host check for an inbound declaration. Only the voter's class is verifiable (from the live
-- roster), so a filter made of class rules alone is checked at class level; every other rule is trusted.
function elig.hostAllows(filter, voter, tier)
	if tier == "X" or tier == "R" then
		return true
	end
	if tier ~= "N" and tier ~= "G" then
		return false, "ineligible"
	end
	if ns.filter.isEmpty(filter) then
		return tier == "N", "ineligible"
	end
	-- Everything but the class is trusted. Greed on a gear filter reads the class keys, so it is
	-- still class-checked there; Need on gear (`wear`) is judged on the player's own client.
	local classGreed = filter.collect == "wear" and tier == "G" and #filter.specs > 0 and #filter.professions == 0
	if #filter.professions > 0 or (filter.collect ~= nil and not classGreed) then
		return true
	end
	local token = ns.senderToken(voter)
	local mine = normalizeClass(token and elig.classToken(token))
	if not mine then
		-- The roster cannot name the voter's class yet: not a refusal, so the host holds and re-checks.
		return false, "hold"
	end
	for _, key in ipairs(filter.specs) do
		if normalizeClass(key:match("^([^:]+)")) == mine then
			return true
		end
	end
	return false, "ineligible"
end
