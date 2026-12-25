-- drawseal.lua -- voter fact freezing for the close record, and CLOSE construction.
-- buildVoterRows is the ONE builder shared by the close record now and the frozen
-- roster at draw open later (task 4.2): give it member entries ({voter|name,
-- tier|vote, need?, snapshot?, answers?, active?, second?, professions?});
-- snapshots and answers default to the ns.facts read layer. It returns
-- voters.lua rows carrying the Need counter held before the draw (read from the
-- ledger when the entry does not carry one), the available-tier mask judged from
-- the held facts, specs/professions from those facts, the vote, and the flag.

local ns = _G.Hoardmark

local seal = {}
ns.drawseal = seal

-- Record a voter's latest fact set on draw d: the first set stands as start facts.
function seal.recordFacts(d, voter, set)
	if type(set) ~= "table" then
		return
	end
	local slot = d.facts[voter]
	if not slot then
		d.facts[voter] = { start = set, latest = set }
	else
		slot.latest = set
		if slot.start == nil then
			slot.start = set
		end
	end
end

local function heldSnapshot(d, voter, entry)
	if entry.snapshot then
		return entry.snapshot
	end
	if entry.facts then
		return entry.facts
	end
	if ns.facts and ns.facts.snapshot then
		return ns.facts.snapshot(voter)
	end
	local slot = d and d.facts and d.facts[voter]
	return slot and slot.latest or nil
end

-- Row professions (design D7): the two primary professions held, plus the
-- secondary profession the item's recipe rule names, each with its rank.
-- Unknown (no list held) stays nil; a known-empty list stays known-empty.
-- Names outside both known lists count as primary (defensive: real library
-- snapshots only ever carry listed professions).
local function trimmedProfessions(list, filter)
	if list == nil then
		return nil
	end
	local namedSecondary = {}
	if type(filter) == "table" and filter.recipe ~= nil then
		if
			type(filter.recipe) == "table"
			and ns.SECONDARY_PROFESSION_SET
			and ns.SECONDARY_PROFESSION_SET[filter.recipe.profession]
		then
			namedSecondary[filter.recipe.profession] = true
		end
		for _, name in ipairs(filter.professions or {}) do
			if ns.SECONDARY_PROFESSION_SET and ns.SECONDARY_PROFESSION_SET[name] then
				namedSecondary[name] = true
			end
		end
	end
	local out, primaries = {}, 0
	for _, prof in ipairs(list) do
		local isSecondary = ns.SECONDARY_PROFESSION_SET and ns.SECONDARY_PROFESSION_SET[prof.name] == true
		if not isSecondary and primaries < 2 then
			out[#out + 1] = prof
			primaries = primaries + 1
		end
	end
	for _, prof in ipairs(list) do
		if namedSecondary[prof.name] then
			out[#out + 1] = prof
		end
	end
	return out
end

local function professionsList(d, snap, entry)
	local filter = d and d.filter or nil
	if entry.professions ~= nil then
		return trimmedProfessions(entry.professions, filter)
	end
	if not snap or type(snap.professions) ~= "table" then
		return nil
	end
	-- Library snapshots carry professions as an array of {name, rank}; a recorded
	-- name-to-rank map is converted in name order. A list passes through.
	local list, names = {}, {}
	for key, value in pairs(snap.professions) do
		if type(key) == "number" then
			local prof = type(value) == "table" and value or nil
			if prof and type(prof.name) == "string" then
				list[#list + 1] = { name = prof.name, rank = prof.rank or 0 }
			end
		elseif type(key) == "string" then
			names[#names + 1] = key
		end
	end
	if #list > 0 then
		return trimmedProfessions(list, filter)
	end
	table.sort(names)
	for _, name in ipairs(names) do
		list[#list + 1] = { name = name, rank = snap.professions[name] or 0 }
	end
	return trimmedProfessions(list, filter)
end

local function availableMask(d, voter, snap, answers)
	if not d or not d.filter or not ns.eligibility or not ns.eligibility.hostAllows then
		return 0
	end
	local needOpen = ns.eligibility.hostAllows(d.filter, voter, "N", snap, answers)
	local greedOpen = ns.eligibility.hostAllows(d.filter, voter, "G", snap, answers)
	return ns.voters.mask(needOpen == true, greedOpen == true)
end

-- Build voters.lua rows for the given members, in the order given. Entries that
-- fail row validation are skipped (the codec never raises on the host path).
function seal.buildVoterRows(d, members)
	local rows, builtNames = {}, {}
	for _, entry in ipairs(members or {}) do
		local voter = entry.voter or entry.name
		if type(voter) == "string" and voter ~= "" then
			local snap = heldSnapshot(d, voter, entry)
			local answers = entry.answers
			if answers == nil and ns.facts and ns.facts.answersFor then
				answers = ns.facts.answersFor(voter, d)
			end
			local need = entry.need
			if need == nil then
				need = entry.counter
			end
			if need == nil and ns.session then
				local stored = ns.session.row(voter)
				need = stored and stored.need or 0
			end
			local active = entry.active
			if active == nil and snap then
				active = (type(snap.spec) == "table" and snap.spec.active) or snap.specName
			end
			local second = entry.second
			if second == nil and snap then
				second = (type(snap.spec) == "table" and snap.spec.second) or snap.secondSpec
			end
			local row = ns.voters.newRow({
				name = voter,
				available = entry.available ~= nil and entry.available or availableMask(d, voter, snap, answers),
				need = need or 0,
				active = active,
				second = second,
				professions = professionsList(d, snap, entry),
				vote = entry.vote or entry.tier,
				flag = entry.flag,
			})
			if row then
				-- One row per member, whatever name form a caller hands us
				-- ("First Surname", "First-Surname", bare/completed): a
				-- duplicate can never enter the built roster.
				local duplicate = false
				for _, kept in ipairs(builtNames) do
					if row.name == kept or (ns.sameCharacter and ns.sameCharacter(row.name, kept)) then
						duplicate = true
						break
					end
				end
				if not duplicate then
					rows[#rows + 1] = row
					builtNames[#builtNames + 1] = row.name
				end
			end
		end
	end
	return rows
end

-- Run the election over the frozen roster (every member's row, vote and
-- leaver flag as frozen at draw open), falling back to tally-built rows for a
-- draw record with no roster. Returns (result, record, CLOSE wire fields,
-- voterRows); the CLOSE rows carry counters before the draw, never the charge.
-- The CLOSE record field is rollSeq~gen~time~u~tiedN~need~greed~roll (design
-- D7): history.recordSeal rewrites its first three numbers at lock, before
-- the broadcast, so this builder stays free of history state.
function seal.resolve(d)
	local tallyRows = ns.draw.tallyRows()
	local voterRows = {}
	if type(d.roster) == "table" and #d.roster > 0 then
		local tallyByVoter = {}
		for _, tallyRow in ipairs(tallyRows) do
			tallyByVoter[tallyRow.voter] = tallyRow
		end
		for _, row in ipairs(d.roster) do
			local copy = ns.voters.newRow(row)
			if copy then
				-- accept() records the vote on both the roster row and the tally;
				-- a tally-only vote (manually built records) still counts here.
				local tallyRow = tallyByVoter[copy.name]
				if copy.vote == nil and tallyRow and tallyRow.tier then
					copy.vote = ns.voters.tierChar(tallyRow.tier)
				end
				voterRows[#voterRows + 1] = copy
			end
		end
	end
	if #voterRows == 0 then
		voterRows = seal.buildVoterRows(d, tallyRows)
	end
	local result = ns.election.run(voterRows)
	for _, row in ipairs(tallyRows) do
		local built = ns.voters.rowFor(voterRows, row.voter)
		row.need = built and built.need or 0
		row.owned = nil
	end
	local record = {
		u = result.u,
		tiedN = result.tiedN,
		need = result.counts.N,
		greed = result.counts.G,
		roll = result.counts.R,
	}
	local fields = {
		d.id,
		result.winner or "",
		result.tier or "",
		table.concat({ 0, 0, 0, result.u, result.tiedN, result.counts.N, result.counts.G, result.counts.R }, "~"),
	}
	for _, text in ipairs(ns.voters.encodeRows(voterRows, true)) do
		fields[#fields + 1] = text
	end
	return result, record, fields, voterRows
end
