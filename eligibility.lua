-- eligibility.lua -- which tiers a player may press, from one pure evaluation (design D4).
-- `evaluateFacts(filter, snapshot, answers)` is the single rule engine: the snapshot is
-- the LibCharacterFacts:Get shape `{ class, level, spec={active,second}, professions=
-- {{name,rank}} }` (fields nil when unknown; spec.active==false is a known no-spec, an
-- unreadable spec nil). Answers are the library's item questions, true/false/nil
-- (nil = unanswered, never false): canuse true=usable now; recipe true=already
-- learned; mount/toy/heirloom true=already collected; requiredLevel the item's
-- required level or nil. Returns `{ need={state,reason}, greed={...} }`, state
-- open/closed/checking; it serves the client's buttons and the host's re-check
-- through ns.facts snapshots (facts.lua), never wire-reported facts.
-- Rules: any present rule passing opens the tier. Spec keys need active (Need) or
-- either spec (Greed); known no-spec passes on class alone, unreadable stays checking.
-- Usable-now is required for Need on gear/tokens/collectibles/unrestricted, never
-- Greed, combined with the class/active-spec rule on Need. Recipes: profession held +
-- unlearned, plus skill and level for Need. Materials: profession held. Empty filter:
-- Need follows usable-now, Greed closed naming Roll. Roll/Pass ungated; no upgrade
-- check. Legacy collect="wear" reads as usable-now.

local ns = _G.Hoardmark

local elig = { CHECKING = "Checking whether you can use this..." }
ns.eligibility = elig

local function normalizeClass(text)
	return type(text) == "string" and (text:lower():gsub("[%s_]", "")) or nil
end
local function normalizeSpecToken(text)
	if type(text) ~= "string" then
		return nil
	end
	local token = text:lower():gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
	if token == "feral" then
		token = "feral combat"
	end
	return token
end

-- True when every token of a claimed possibly "/"-joined tied spec appears in the
-- inspected tied spec (order-free); host inspect anti-spoof only. specMatches keeps
-- single filter-key semantics for the class rule, where required is never tied.
local function claimWithinInspect(claimed, inspected)
	local inside = {}
	for token in (inspected .. "/"):gmatch("(.-)/") do
		inside[normalizeSpecToken(token)] = true
	end
	local found = false
	for token in (claimed .. "/"):gmatch("(.-)/") do
		if not inside[normalizeSpecToken(token)] then
			return false
		end
		found = true
	end
	return found
end
local function specMatches(required, held)
	if type(held) ~= "string" then
		return false
	end
	local want = normalizeSpecToken(required)
	for token in (held .. "/"):gmatch("(.-)/") do
		if normalizeSpecToken(token) == want then
			return true
		end
	end
	return false
end

-- True when a claimed active spec definitely contradicts an inspected one:
function elig.specContradicts(claimed, inspected)
	if claimed == nil then
		return false
	end
	if claimed == false then
		return type(inspected) == "string"
	end
	if type(inspected) ~= "string" then
		return inspected == false
	end
	return not claimWithinInspect(claimed, inspected)
end
function elig.classToken(unit)
	if not _G.UnitClass then
		return nil
	end
	local _, token = UnitClass(unit)
	return ns.readable(token)
end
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
local function classList(specs)
	local names = {}
	for _, key in ipairs(specs) do
		names[#names + 1] = (key:gsub(":All$", ""))
	end
	return table.concat(names, ", ")
end
local function tri(value)
	if value == true or value == false then
		return value
	end
	return nil
end
local function profRanks(professions)
	if type(professions) ~= "table" then
		return nil
	end
	local ranks = {}
	if professions[1] ~= nil then
		for _, entry in ipairs(professions) do
			if type(entry) == "table" and type(entry.name) == "string" then
				ranks[entry.name] = tonumber(entry.rank) or 0
			end
		end
	else
		for name, rank in pairs(professions) do
			if type(name) == "string" then
				ranks[name] = tonumber(rank) or 0
			end
		end
	end
	return ranks
end
local function internalFromSnapshot(snapshot, answers)
	snapshot = type(snapshot) == "table" and snapshot or {}
	answers = answers or snapshot.answers or {}
	local spec = type(snapshot.spec) == "table" and snapshot.spec or {}
	return {
		classToken = snapshot.classToken or snapshot.class,
		level = type(snapshot.level) == "number" and snapshot.level or nil,
		active = spec.active,
		second = spec.second,
		professions = profRanks(snapshot.professions),
		answers = {
			canuse = tri(answers.canuse),
			recipe = tri(answers.recipe),
			mount = tri(answers.mount),
			toy = tri(answers.toy),
			heirloom = tri(answers.heirloom),
			requiredLevel = type(answers.requiredLevel) == "number" and answers.requiredLevel or nil,
		},
	}
end

local function classOutcome(internal, specs, needNow)
	local mine = normalizeClass(internal.classToken)
	if not mine then
		return "pending", "Could not check your class"
	end
	local pending = false
	for _, key in ipairs(specs) do
		local class, spec = key:match("^([^:]+):(.+)$")
		if class and normalizeClass(class) == mine then
			if spec == "All" or internal.active == false then
				-- A known no-spec passes spec keys on class alone, both tiers.
				return "pass"
			end
			if specMatches(spec, internal.active) then
				return "pass"
			end
			if needNow then
				if internal.active == nil then
					pending = true
				end
			else
				if specMatches(spec, internal.second) then
					return "pass"
				end
				if internal.active == nil or internal.second == nil then
					pending = true
				end
			end
		end
	end
	if pending then
		return "pending", "Could not check your spec"
	end
	return "fail", "Needs " .. classList(specs)
end
local function canUseOutcome(internal)
	local usable = internal.answers.canuse
	if usable == nil then
		return "pending", "Could not check whether you can use this"
	end
	if usable then
		return "pass"
	end
	local required, level = internal.answers.requiredLevel, internal.level
	if type(required) == "number" and type(level) == "number" and level < required then
		return "fail", "Needs level " .. required
	end
	return "fail", "Cannot use this item yet"
end
local function classNeedOutcome(internal, specs)
	local classState, classWhy = classOutcome(internal, specs, true)
	if classState == "pass" then
		return canUseOutcome(internal)
	end
	if classState == "fail" then
		return "fail", classWhy
	end
	local wearState, wearWhy = canUseOutcome(internal)
	if wearState == "fail" then
		return "fail", wearWhy
	end
	return "pending", classWhy
end
local function professionOutcome(internal, filter, needNow)
	local held = internal.professions
	if held == nil then
		return "pending", "Could not check your professions"
	end
	if not filter.recipe then
		for _, name in ipairs(filter.professions) do
			if held[name] ~= nil then
				return "pass"
			end
		end
		return "fail", "Needs " .. table.concat(filter.professions, ", ")
	end
	local recipe = filter.recipe
	local candidates = recipe.profession and { recipe.profession } or filter.professions
	local pendingWhy, failWhy, anyHeld = nil, nil, false
	for _, name in ipairs(candidates) do
		local rank = held[name]
		if rank ~= nil then
			anyHeld = true

			local learned = internal.answers.recipe
			if learned == nil then
				pendingWhy = pendingWhy or "Could not check your recipes"
			elseif learned then
				failWhy = failWhy or "Already learned"
			elseif not needNow then
				return "pass"
			elseif rank < recipe.skill then
				failWhy = failWhy or ("Needs " .. name .. " skill " .. recipe.skill)
			else
				local level, required = internal.level, internal.answers.requiredLevel
				if type(level) ~= "number" or type(required) ~= "number" then
					pendingWhy = pendingWhy or "Could not check your level"
				elseif level < required then
					failWhy = failWhy or ("Needs level " .. required)
				else
					return "pass"
				end
			end
		end
	end
	if not anyHeld then
		return "fail", "Needs " .. table.concat(filter.professions, ", ")
	end
	if pendingWhy then
		return "pending", pendingWhy
	end
	return "fail", failWhy or ("Needs " .. candidates[1] .. " skill " .. recipe.skill)
end
local function collectOutcome(internal, filter, needNow)
	local kind = filter.collect
	if kind == "wear" then
		-- Legacy tolerance: the old usable-now rule on both tiers.
		return canUseOutcome(internal)
	end
	local owned = internal.answers[kind]
	if owned == nil then
		return "pending", "Could not check your collection"
	end
	if owned then
		return "fail", "Already collected"
	end
	if needNow then
		return canUseOutcome(internal)
	end
	return "pass"
end

-- One tier over the internal input: { state, reason, failed = {{rule, why, unanswerable}} }.
local function evaluateTier(filter, internal, needNow)
	if ns.filter.isEmpty(filter) then
		if not needNow then
			local why = "No restriction on this item: use Roll"
			return {
				state = "fail",
				reason = why,
				failed = { { rule = "unrestricted", why = why, unanswerable = false } },
			}
		end
		local state, why = canUseOutcome(internal)
		local failed = {}
		if state ~= "pass" then
			failed[1] = { rule = "usable", why = why, unanswerable = state == "pending" }
		end
		return { state = state, reason = why, failed = failed }
	end
	local failed, pending = {}, false
	local function record(rule, state, why)
		if state == "pass" then
			return true
		end
		failed[#failed + 1] = { rule = rule, why = why, unanswerable = state == "pending" }
		if state == "pending" then
			pending = true
		end
		return false
	end
	local passed = false
	if #(filter.specs or {}) > 0 then
		local state, why
		if needNow then
			state, why = classNeedOutcome(internal, filter.specs)
		else
			state, why = classOutcome(internal, filter.specs, false)
		end
		passed = record("class", state, why) or passed
	end
	if #(filter.professions or {}) > 0 then
		local state, why = professionOutcome(internal, filter, needNow)
		passed = record("profession", state, why) or passed
	end
	-- Legacy wear with class keys folds into the class rule (Need combines usable-now
	-- there, Greed reads class alone), so the collect rule stands only without specs.
	local legacyFold = filter.collect == "wear" and #(filter.specs or {}) > 0
	if filter.collect ~= nil and not legacyFold then
		local state, why = collectOutcome(internal, filter, needNow)
		passed = record("collect", state, why) or passed
	end
	if passed then
		return { state = "pass", failed = {} }
	end
	local reasons = {}
	for _, entry in ipairs(failed) do
		reasons[#reasons + 1] = entry.why
	end
	return { state = pending and "pending" or "fail", reason = table.concat(reasons, "; "), failed = failed }
end

-- The one evaluation: snapshot + answers -> Need/Greed states.
-- Returns { need = { state = "open"|"closed"|"checking", reason = string|nil },
--           greed = { ... } }.
function elig.evaluateFacts(filter, snapshot, answers)
	local internal = internalFromSnapshot(snapshot, answers)
	local need = evaluateTier(filter, internal, true)
	local greed = evaluateTier(filter, internal, false)
	local function view(result)
		if result.state == "pass" then
			return { state = "open" }
		end
		if result.state == "pending" then
			return { state = "checking", reason = result.reason }
		end
		return { state = "closed", reason = result.reason }
	end
	return { need = view(need), greed = view(greed) }
end
local function reasonText(failed)
	local lines = {}
	for _, entry in ipairs(failed) do
		lines[#lines + 1] = entry.why
	end
	return table.concat(lines, "; ")
end
function elig.tiers(filter, snapshot, answers, ended)
	local internal = internalFromSnapshot(snapshot, answers)
	local need = evaluateTier(filter, internal, true)
	local greed = evaluateTier(filter, internal, false)
	local tiers, reasons, pending = { X = true, R = true }, {}, {}
	tiers.N, tiers.G = need.state == "pass", greed.state == "pass"
	pending.N, pending.G = need.state == "pending", greed.state == "pending"
	if tiers.N ~= true then
		reasons.N = (pending.N and not ended) and elig.CHECKING or reasonText(need.failed)
	end
	if tiers.G ~= true then
		reasons.G = (pending.G and not ended) and elig.CHECKING or reasonText(greed.failed)
	end
	local needView = {
		pass = need.state == "pass",
		unrestricted = ns.filter.isEmpty(filter),
		failed = need.failed,
		pending = pending.N or nil,
	}
	return tiers, reasons, needView, pending
end
local function rosterFacts(voter)
	local token = ns.senderToken and ns.senderToken(voter) or nil
	local rosterClass = token and elig.classToken(token) or nil
	local rosterLevel = token and elig.unitLevel(token) or nil
	return rosterClass, rosterLevel
end

local function dependsOnActiveSpec(filter)
	for _, key in ipairs(filter.specs or {}) do
		local spec = key:match("^[^:]+:(.+)$")
		if spec ~= nil and spec ~= "All" then
			return true
		end
	end
	return false
end

local function needsRosterClass(filter)
	if ns.filter.isEmpty(filter) or #filter.specs == 0 then
		return false
	end
	-- The class/spec rule decides both tiers (standalone, or folded into the Need
	-- usable-now combination), so it needs the roster class whenever no other rule
	-- can rescue: no professions, and either no collect rule or the legacy wear rule.
	return #filter.professions == 0 and (filter.collect == nil or filter.collect == "wear")
end

-- True when the tier's only failed rule is the class/spec rule, the snapshot's
-- class matches a filter key's class, and its known specs match none of that
-- class's concrete specs. A wrong class altogether, any second failed rule
-- (profession, collectible), a usable-now failure on a matching spec, or an
-- unknown spec never qualify: the draw host may spend its one bounded
-- re-inspect only on this shape (a spec swap the held facts have not caught up
-- with), never on class/profession failures.
local function specOnlyFailure(filter, tier, snapshot, answers)
	if not dependsOnActiveSpec(filter) then
		return false
	end
	local internal = internalFromSnapshot(snapshot, answers)
	local mine = normalizeClass(internal.classToken)
	if not mine then
		return false
	end
	local result = evaluateTier(filter, internal, tier == "N")
	if result.state ~= "fail" or #result.failed ~= 1 or result.failed[1].rule ~= "class" then
		return false
	end
	local classMatches, specMatchesAny = false, false
	for _, key in ipairs(filter.specs or {}) do
		local class, spec = key:match("^([^:]+):(.+)$")
		if class and normalizeClass(class) == mine then
			classMatches = true
			if
				spec == "All"
				or internal.active == false
				or (tier == "N" and specMatches(spec, internal.active))
				or (tier ~= "N" and (specMatches(spec, internal.active) or specMatches(spec, internal.second)))
			then
				specMatchesAny = true
			end
		end
	end
	return classMatches and not specMatchesAny
end

-- Host re-check of a declaration against the member facts the host holds from
-- the library (ns.facts.snapshot/answersFor) plus live roster and any fresh
-- inspect reading. Returns: allowed (bool), reasonOrHold (string|nil),
-- unverified (bool), specOnly (bool|nil, definite failures only). Only a tier the host's own check leaves OPEN is allowed:
-- a tier whose needed fact is still unknown ("checking") returns false, "hold"
-- (the host holds the declaration until the fact lands, the tier definitely
-- closes, or the draw locks); definite failure or contradiction rejects with
-- the failed test named. Unverified stays for an OPEN tier judged without a
-- fresh inspect reading on a spec-dependent filter.
function elig.hostAllows(filter, voter, tier, snapshot, answers)
	if tier == "X" or tier == "R" then
		return true, nil, false
	end
	if tier ~= "N" and tier ~= "G" then
		return false, "unavailable tier", false
	end
	snapshot = type(snapshot) == "table" and snapshot or {}
	local rosterClass, rosterLevel = rosterFacts(voter)
	if rosterClass and snapshot.class and normalizeClass(rosterClass) ~= normalizeClass(snapshot.class) then
		return false, "reported class contradicts roster", false
	end
	if rosterLevel and type(snapshot.level) == "number" and rosterLevel ~= snapshot.level then
		return false, "reported level contradicts roster", false
	end
	-- Roster readings fill a missing snapshot class/level (mirroring the fresh
	-- inspect fill below): a readable roster fact never leaves the snapshot
	-- pending on the very fact the roster already answered.
	if
		(snapshot.class == nil and snapshot.classToken == nil and rosterClass)
		or (snapshot.level == nil and rosterLevel)
	then
		local filled = {}
		for field, value in pairs(snapshot) do
			filled[field] = value
		end
		if filled.class == nil and filled.classToken == nil then
			filled.class = rosterClass
		end
		if filled.level == nil then
			filled.level = rosterLevel
		end
		snapshot = filled
	end
	-- Fresh host inspect of the active spec: a definite claim (a real spec, or a
	-- known-none `false`) that the inspected tree does not contain contradicts.
	local inspectedSpec, hasInspect = nil, false
	local insp = ns.inspect
	if insp and insp.freshActiveSpec then
		local spec, fresh = insp.freshActiveSpec(voter)
		if fresh then
			inspectedSpec, hasInspect = spec, true
		end
	end
	local claimedActive = type(snapshot.spec) == "table" and snapshot.spec.active or nil
	if hasInspect and claimedActive ~= nil and elig.specContradicts(claimedActive, inspectedSpec) then
		return false, "reported spec contradicts inspect", false
	end
	if hasInspect and claimedActive == nil and inspectedSpec ~= nil then
		-- A fresh inspect reading supplies an unreadable reported spec.
		local filled = {}
		for field, value in pairs(snapshot) do
			filled[field] = value
		end
		local spec = { active = inspectedSpec }
		if type(snapshot.spec) == "table" and snapshot.spec.second ~= nil then
			spec.second = snapshot.spec.second
		end
		filled.spec = spec
		snapshot = filled
	end
	if ns.filter.isEmpty(filter) then
		if tier == "G" then
			return false, "Greed is not available on an unrestricted item", false
		end
	elseif needsRosterClass(filter) and not rosterClass then
		return false, "hold", false
	end
	local view = elig.evaluateFacts(filter, snapshot, answers)[tier == "N" and "need" or "greed"]
	if view.state == "open" then
		return true, nil, (not hasInspect and dependsOnActiveSpec(filter)) or false
	end
	if view.state == "checking" then
		return false, "hold", false
	end
	return false, view.reason, false, specOnlyFailure(filter, tier, snapshot, answers)
end

-- Local re-read duty (moved from filter_retry.lua): while a draw is open and a check
-- is unanswered, re-read locally on item/skill/talent events and a capped interval
-- from the draw ticker, card hidden or not, repainting via onRecheckChange. Reads go
-- through ns.facts (the library snapshot and stored answers for the local player);
-- an unanswered item question is re-asked through the gate. Stops on answer,
-- declaration, or draw end -- never polling indefinitely.

local recheckState = { key = nil, wait = 0, interval = 0.25, signature = "", pending = false }
elig.RECHECK_FIRST, elig.RECHECK_GROWTH, elig.RECHECK_CAP = 0.25, 1.5, 1.0

local function recheckFactText(value)
	if value == false then
		return "-"
	elseif type(value) == "string" then
		return value
	end
	return "?"
end

local function recheckProfessionsText(professions)
	local map = ns.facts and ns.facts.professionsMap(professions) or nil
	if type(map) ~= "table" then
		return "?"
	end
	local names = {}
	for name in pairs(map) do
		if type(name) == "string" then
			names[#names + 1] = name
		end
	end
	table.sort(names)
	local parts = {}
	for _, name in ipairs(names) do
		parts[#parts + 1] = name .. ":" .. tostring(math.floor(tonumber(map[name]) or 0))
	end
	return table.concat(parts, ",")
end

local function ownSnapshot()
	local me = ns.playerName and ns.playerName() or nil
	if not me or not ns.facts then
		return {}
	end
	return ns.facts.snapshot(me) or {}
end

function elig.recheckCoreUnknown(d)
	if not d then
		return false
	end
	local snap = ownSnapshot()
	local spec = type(snap.spec) == "table" and snap.spec or nil
	return snap.class == nil or snap.professions == nil or spec == nil or spec.second == nil
end

local function recheckCompute(d)
	local me = ns.playerName and ns.playerName() or nil
	local snap = ownSnapshot()
	local tiers, pending
	if ns.votecard and ns.votecard.tierState then
		local state = ns.votecard.tierState(d)
		tiers = { N = state.N, G = state.G }
		pending = state.N.pending == true or state.G.pending == true
	else
		local answers = me and ns.facts and ns.facts.answersFor(me, d) or nil
		local t, _, _, p = elig.tiers(d.filter, snap, answers, false)
		tiers = { N = { enabled = t.N, pending = p.N }, G = { enabled = t.G, pending = p.G } }
		pending = p.N == true or p.G == true
	end
	local parts = {}
	for _, key in ipairs({ "N", "G" }) do
		local tier = tiers[key]
		parts[#parts + 1] = (tier.enabled and "1" or "0") .. (tier.pending and "p" or "-")
	end
	local spec = type(snap.spec) == "table" and snap.spec or {}
	parts[#parts + 1] = recheckFactText(snap.class)
	parts[#parts + 1] = recheckFactText(spec.active)
	parts[#parts + 1] = recheckFactText(spec.second)
	parts[#parts + 1] = recheckProfessionsText(snap.professions)
	parts[#parts + 1] = tostring(snap.level or "?")
	local coreUnknown = snap.class == nil or snap.professions == nil or snap.spec == nil or spec.second == nil
	return table.concat(parts, ","), pending or coreUnknown
end

function elig.recheckPending(d)
	if not d or d.phase ~= "open" or d.myTier or d.pendingTier then
		return false
	end
	local _, pending = recheckCompute(d)
	return pending
end

local function recheckReevaluate()
	local d = ns.draw and ns.draw.current or nil
	if not d then
		return false
	end
	if d.myTier ~= nil or d.pendingTier ~= nil then
		return false
	end
	if d.phase == "open" and ns.gate and ns.gate.ensureDrawQuestions then
		ns.gate.ensureDrawQuestions(d)
	end
	local now, pending = recheckCompute(d)
	recheckState.pending = pending
	if now == recheckState.signature then
		return false
	end
	recheckState.signature = now
	if elig.onRecheckChange then
		elig.onRecheckChange()
	end
	return true
end

function elig.recheckBegin(d)
	if not d or recheckState.key == d.id then
		return
	end
	recheckState.key, recheckState.wait, recheckState.interval = d.id, 0, elig.RECHECK_FIRST
	recheckState.signature, recheckState.pending = recheckCompute(d)
	local items = _G.C_Item
	if d.itemId and type(items) == "table" and type(items.RequestLoadItemDataByID) == "function" then
		pcall(items.RequestLoadItemDataByID, d.itemId)
	end
end

function elig.recheckOnItemInfo(itemId)
	local d = ns.draw and ns.draw.current or nil
	if d and d.phase == "open" and d.itemId == itemId then
		recheckReevaluate()
	end
end

function elig.recheckInterval()
	return recheckState.interval
end

function elig.recheckStep(elapsed)
	local d = ns.draw and ns.draw.current or nil
	if d and recheckState.key ~= d.id then
		elig.recheckBegin(d)
	end
	local waiting = recheckState.pending == true
	if not d or d.phase ~= "open" or d.myTier or d.pendingTier or not waiting then
		recheckState.wait, recheckState.interval = 0, elig.RECHECK_FIRST
		return false
	end
	recheckState.wait = recheckState.wait + elapsed
	if recheckState.wait < recheckState.interval then
		return false
	end
	recheckState.wait = 0
	recheckState.interval = math.min(elig.RECHECK_CAP, recheckState.interval * elig.RECHECK_GROWTH)
	return recheckReevaluate()
end

local function onRecheckFactsEvent()
	local d = ns.draw and ns.draw.current or nil
	if not d then
		return
	end
	if d.myTier ~= nil or d.pendingTier ~= nil then
		return
	end
	if recheckState.key == d.id then
		recheckReevaluate()
	end
end

if ns.on then
	ns.on("GET_ITEM_INFO_RECEIVED", elig.recheckOnItemInfo)
	ns.on("SKILL_LINES_CHANGED", onRecheckFactsEvent)
	ns.on("ACTIVE_TALENT_GROUP_CHANGED", onRecheckFactsEvent)
	ns.on("PLAYER_TALENT_UPDATE", onRecheckFactsEvent)
	ns.on("TRAIT_CONFIG_UPDATED", onRecheckFactsEvent)
	ns.on("TRAIT_TREE_CURRENCY_INFO_UPDATED", onRecheckFactsEvent)
	ns.on("DRAW_STARTED", elig.recheckBegin)
	ns.on("DRAW_SYNCED", elig.recheckBegin)
end
