-- drawhost_hold.lua -- held declarations for the Master Looter's draw host:
-- handshake/roster/owned-level holds plus the bounded one-shot re-inspect
-- hold. Loaded immediately before drawhost.lua in Hoardmark.toc; drawhost.lua
-- adds the draw lifecycle (start/accept/lock/cancel) onto this same
-- ns.drawhost table, so every host.* name resolves exactly as before.

local ns = _G.Hoardmark

local host = ns.drawhost or {}
ns.drawhost = host

-- Declarations that arrive before the voter's HELLO or while roster class is unreadable.
host.HOLD_WINDOW = 2.5
-- Bounded one-shot re-inspect window for a declaration whose claimed spec
-- contradicts a cached host inspect reading. Cleared at lock like every hold.
host.REINSPECT_HOLD = 4.0
local heldDeclares = {}

function host.heldFor(voter)
	return heldDeclares[voter]
end

function host.holdDeclare(voter, held)
	heldDeclares[voter] = held
end

function host.dropHeld(voter)
	heldDeclares[voter] = nil
end

function host.clearHeld()
	for voter in pairs(heldDeclares) do
		heldDeclares[voter] = nil
	end
end

function host.flushHeld()
	local d = ns.draw.current
	local now = ns.now()
	local due = {}
	for voter, held in pairs(heldDeclares) do
		local live = d ~= nil and d.host and d.phase == "open" and held.drawId == d.id
		if not live then
			heldDeclares[voter] = nil
		elseif held.reinspect then
			-- A re-inspect hold resolves on a fresh reading, on the inspect
			-- queue giving the voter up (exhausted/unreachable), or at its own
			-- deadline -- never on the generic HOLD_WINDOW expiry.
			local insp = ns.inspect
			local fresh = false
			if insp and type(insp.freshActiveSpec) == "function" then
				local _, isFresh = insp.freshActiveSpec(voter)
				fresh = isFresh == true
			end
			local queuedOrPending = insp ~= nil
				and type(insp.hasPending) == "function"
				and insp.hasPending(voter) == true
			local deadline = held.deadline or (held.at + host.REINSPECT_HOLD)
			if fresh or now >= deadline or not queuedOrPending then
				due[#due + 1] = voter
			end
		else
			local keepUntilLock = held.roster or held.lockHold
			local expired = not keepUntilLock and now - held.at >= host.HOLD_WINDOW
			if expired then
				heldDeclares[voter] = nil
			elseif keepUntilLock or ns.draw.respondents[voter] then
				due[#due + 1] = voter
			end
		end
	end
	for _, voter in ipairs(due) do
		local held = heldDeclares[voter]
		if held then
			heldDeclares[voter] = nil
			host.accept(voter, held.tier, held.drawId, held.facts)
		end
	end
end

-- True when the filter names at least one concrete spec, so an accepted pass
-- may have depended on the active spec.
function host.dependsOnSpec(filter)
	if type(filter) ~= "table" then
		return false
	end
	for _, key in ipairs(filter.specs or {}) do
		local spec = key:match("^[^:]+:(.+)$")
		if spec ~= nil and spec ~= "All" then
			return true
		end
	end
	return false
end

-- A reported active spec that contradicts a fresh cached inspect reading
-- makes that reading stale: drop it (claim-driven, cooldown-limited) and
-- queue a fresh inspect at once.
function host.invalidateIfContradicts(voter, claimed)
	local insp = ns.inspect
	if not insp or claimed == nil then
		return
	end
	if type(insp.claimInvalidate) ~= "function" or type(insp.enqueue) ~= "function" then
		return
	end
	if type(insp.freshActiveSpec) ~= "function" then
		return
	end
	local inspected, fresh = insp.freshActiveSpec(voter)
	if fresh ~= true then
		return
	end
	local elig = ns.eligibility
	if elig and type(elig.specContradicts) == "function" and elig.specContradicts(claimed, inspected) then
		if insp.claimInvalidate(voter) then
			insp.enqueue(voter)
		end
	end
end

-- One bounded re-inspect hold entry, deadline stamped at creation.
function host.reinspectHoldEntry(tier, drawId, factSet)
	local heldAt = ns.now()
	return {
		tier = tier,
		drawId = drawId,
		facts = factSet,
		at = heldAt,
		reinspect = true,
		deadline = heldAt + host.REINSPECT_HOLD,
	}
end

-- Anti-spoof closure: a re-inspect queued by an invalidation for this voter
-- (never a plain background sweep) with no fresh reading yet must not be
-- bypassed by evaluating the declaration unverified.
function host.shouldHoldReinspect(d, voter, tier, effectiveFacts)
	local insp = ns.inspect
	if tier == "X" or tier == "R" or not insp then
		return false
	end
	if type(d.reinspected) == "table" and d.reinspected[voter] then
		return false
	end
	if not effectiveFacts or effectiveFacts.specName == nil then
		return false
	end
	if not host.dependsOnSpec(d.filter) then
		return false
	end
	if type(insp.hasPending) ~= "function" or type(insp.wasInvalidated) ~= "function" then
		return false
	end
	local freshNow = false
	if type(insp.freshActiveSpec) == "function" then
		local _, isFresh = insp.freshActiveSpec(voter)
		freshNow = isFresh == true
	end
	return not freshNow and insp.wasInvalidated(voter) and insp.hasPending(voter)
end
