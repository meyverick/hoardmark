-- drawhost.lua -- the Master Looter's draw lifecycle: start, accept declarations, lock and elect,
-- validate, re-roll, dismiss, and queue advance. Only the host elects; peers display the CLOSE.

local ns = _G.Hoardmark

local host = {}
ns.drawhost = host

local VALID_TIERS = { N = true, G = true, R = true, X = true }
local TIER_NAME = { N = "Need", G = "Greed", R = "Roll", X = "Pass" }
host.TIER_NAME = TIER_NAME

-- Declarations that arrive before the voter's HELLO: held per voter until presence
-- lands or HOLD_WINDOW lapses, so a fast declare is never silently lost.
host.HOLD_WINDOW = 2.5
local heldDeclares = {}

-- Re-run held declarations whose handshake has since landed; drop expired or stale ones.
function host.flushHeld()
	local d = ns.draw.current
	local now = ns.now()
	local due = {}
	for voter, held in pairs(heldDeclares) do
		local live = d ~= nil and d.host and d.phase == "open" and held.drawId == d.id
		-- A roster hold is re-checked until the draw locks; a handshake hold lapses after HOLD_WINDOW.
		local expired = not live or (not held.roster and now - held.at >= host.HOLD_WINDOW)
		if expired then
			heldDeclares[voter] = nil
		elseif held.roster or ns.draw.respondents[voter] then
			due[#due + 1] = voter
		end
	end
	for _, voter in ipairs(due) do
		local held = heldDeclares[voter]
		heldDeclares[voter] = nil
		host.accept(voter, held.tier, held.drawId) -- holds again when the roster still cannot place the voter
	end
end

-- The draw ticker calls this every frame; the roster holds are re-checked about twice a second.
local flushWait = 0
function host.tick(elapsed)
	flushWait = flushWait + elapsed
	if flushWait >= 0.5 then
		flushWait = 0
		host.flushHeld()
	end
end

local function broadcast(kind, fields, lane)
	local messages = ns.chunk(kind, ns.newNonce(), fields)
	if messages then
		ns.tx.enqueueAll(lane or ns.tx.LANE_CONTROL, messages)
	end
end

local function say(text)
	if ns.announcer then
		ns.announcer.say(text)
	end
end

local function refusal()
	if not ns.canHost() then
		return "only the Master Looter can run draws"
	end
	if ns.recovery and ns.recovery.canAuthorize and not ns.recovery.canAuthorize() then
		return "recover the session before starting a draw"
	end
	return nil
end

-- Unit gate: refusal, no open draw, and every member out of combat and connected.
-- Shared by queue starts and direct socketed starts; only the queue path also needs entries.
function host.clearUnits()
	local why = refusal()
	if why then
		return why
	end
	if ns.draw.current then
		return "a draw is already open"
	end
	local inCombat = ns.combat and ns.combat.scan() or {}
	if #inCombat > 0 then
		return "waiting on combat: " .. table.concat(inCombat, ", ")
	end
	local offline = {}
	local me = ns.playerName()
	if me and _G.UnitIsConnected and UnitIsConnected("player") == false then
		offline[#offline + 1] = me
	end
	for _, member in ipairs(ns.roster()) do
		if member.name ~= me and _G.UnitIsConnected and UnitIsConnected(member.token) == false then
			offline[#offline + 1] = member.name
		end
	end
	if #offline > 0 then
		return "waiting on offline: " .. table.concat(offline, ", ")
	end
	return nil
end

-- Full Start gate: the unit gate plus a non-empty queue. Queue steps and the Start
-- button use this; the chain stops (instead of opening) on any failure.
function host.clearToStart()
	local why = refusal()
	if why then
		return why
	end
	if ns.draw.current then
		return "a draw is already open"
	end
	if ns.queue.count() == 0 then
		return "the queue is empty"
	end
	return host.clearUnits()
end

-- Open a draw for a staged item (a queue entry or a socketed item).
function host.start(item)
	local why = host.clearUnits()
	if why then
		return nil, why
	end
	local d = ns.draw.open({
		id = ns.draw.newId(),
		epoch = ns.session.epoch(),
		link = item.link,
		itemId = item.itemId,
		name = item.name,
		quality = item.quality,
		cost = item.cost,
		filter = item.filter,
		note = item.note,
		host = true,
	})
	ns.draw.respondents[ns.playerName()] = true
	broadcast("START", ns.draw.fields())
	say("Roll open for " .. item.link .. " (" .. item.cost .. " IP): Need, Greed or Roll in " .. d.duration .. "s")
	if ns.dispatch then
		ns.dispatch("DRAW_STARTED", d)
	end
	ns.queue.setRunState("RUNNING")
	return d
end

-- Start Queue / Start: the first queue entry leaves the queue as its draw opens.
function host.startQueue()
	local why = host.clearToStart()
	if why then
		return nil, why
	end
	local entry = ns.queue.popFront()
	if not entry then
		return nil, "the queue is empty"
	end
	local d, reason = host.start(entry)
	if not d then
		ns.queue.pushFront(entry)
	end
	return d, reason
end

-- Acceptance path shared by the wire and the host's own declaration.
function host.accept(voter, tier, drawId)
	local d = ns.draw.current
	if not d or not d.host or d.phase ~= "open" then
		return false, "not collecting"
	end
	if drawId ~= d.id then
		return false, "stale draw id"
	end
	if not VALID_TIERS[tier] then
		return false, "unknown tier"
	end
	if not ns.isGroupMember(voter) then
		return false, "not a handshake respondent"
	end
	if not ns.draw.respondents[voter] then
		-- Fast declare before HELLO: hold until presence lands, never silently drop.
		heldDeclares[voter] = { tier = tier, drawId = drawId, at = ns.now() }
		return false, "waiting for handshake"
	end
	if d.tally[voter] then
		return false, "already declared"
	end
	local allowed, why = ns.eligibility.hostAllows(d.filter, voter, tier)
	if not allowed then
		if why == "hold" then
			-- The roster cannot place the voter yet: hold and re-check until the draw locks.
			heldDeclares[voter] = { tier = tier, drawId = drawId, at = ns.now(), roster = true }
			return false, "waiting for roster"
		end
		return false, "ineligible tier"
	end
	local row = { voter = voter, tier = tier, roll = ns.draw.random(1, 100), order = d.order + 1 }
	ns.draw.addRow(row)
	ns.tx.enqueueAll(ns.tx.LANE_TALLY, ns.tallyMessages(d.id, { row }))
	ns.dispatch("DRAW_TALLY")
	return true, row
end

-- DECLARE from a peer (the router has already authenticated group membership).
function host.onDeclare(sender, fields)
	if not ns.canHost() then
		return
	end
	host.accept(ns.canonical(sender), fields[2], fields[1])
end

-- The host declares through the same acceptance path, with no DECLARE message to itself.
function host.declareSelf(tier)
	local d = ns.draw.current
	if not d then
		return false, "no open draw"
	end
	return host.accept(ns.playerName(), tier, d.id)
end

-- Forward: seal calls advance before its definition site.
local advance

-- Seal: prune leavers, elect, publish the tally and winner, charge at seal, announce and
-- advance. The seal is automatic and final: expiry or unanimity seals, an empty draw seals
-- winnerless with a no-award line, and the next entry opens while the gate passes.
function host.lock()
	local d = ns.draw.current
	if not d or d.phase ~= "open" then
		return false
	end
	heldDeclares = {}
	ns.draw.pruneLeavers()
	local result = ns.election.run(d.id, ns.draw.tallyRows())
	d.phase, d.winner, d.winnerTier, d.ranked = "locked", result.winner, result.tier, result.ranked
	d.remaining = math.max(0, d.remaining)
	local fields = { d.id, d.winner or "", d.winnerTier or "" }
	for _, row in ipairs(ns.draw.tallyRows()) do
		fields[#fields + 1] = ns.escapeField(row.voter) .. "~" .. row.tier .. "~" .. row.roll .. "~" .. row.order
	end
	broadcast("CLOSE", fields)
	if d.winner and ns.isGroupMember(d.winner) then
		local awarded = ns.mut.award(d.winner, d.winnerTier, d.cost, d.link)
		if awarded then
			broadcast("VALIDATE", ns.mutwire.validateFields(awarded, d.id, d.link))
			local charge = awarded.charged > 0 and (awarded.charged .. " IP") or "free"
			say(d.winner .. " wins " .. d.link .. " with " .. TIER_NAME[d.winnerTier] .. " (" .. charge .. ")")
			if ns.lootintake then
				ns.lootintake.drop(d.link)
			end
		else
			broadcast("DISMISS", { d.id })
			say("No award for " .. d.link)
		end
	else
		broadcast("DISMISS", { d.id })
		say("No award for " .. d.link)
	end
	if ns.dispatch then
		ns.dispatch("DRAW_LOCKED", d)
	end
	advance()
	return true
end

-- Advance after a seal: clear, then open the next entry while the gate passes. A blocked
-- step or an empty queue stops the chain instead of waiting: STOPPED stays editable and
-- the ML restarts via Start, ENDED closes the session.
function advance()
	ns.draw.clear()
	if ns.dispatch then
		ns.dispatch("DRAW_FINISHED")
	end
	if ns.queue.count() == 0 then
		ns.queue.setRunState("ENDED")
		return
	end
	local why = host.clearToStart()
	if why then
		ns.queue.setRunState("STOPPED")
		say("Queue stopped: " .. why)
		return
	end
	host.startQueue()
end

-- Cancel: abort the open draw unsealed (no charge), re-queue its item at head, and stop the
-- queue. Peers clear on CANCEL and stay stopped; the ML restarts via Start once all clear.
-- Late declares for the cancelled id are fenced by the next Start's fresh draw id.
function host.cancel(cause)
	local d = ns.draw.current
	if not d or not d.host then
		return nil, "no open draw to cancel"
	end
	heldDeclares = {}
	ns.queue.pushFront({
		link = d.link,
		itemId = d.itemId,
		name = d.name,
		quality = d.quality,
		cost = d.cost,
		filter = ns.filter.copy(d.filter),
		note = d.note,
	})
	broadcast("CANCEL", { d.id, cause or "interrupted" })
	say("Draw cancelled (" .. (cause or "interrupted") .. "): " .. d.link .. " re-queued")
	ns.draw.clear()
	ns.queue.setRunState("STOPPED")
	if ns.dispatch then
		ns.dispatch("DRAW_CANCELLED", d)
	end
	return true
end

-- Cancel-on-interrupt probe for the combat poll: combat start with an open host draw
-- cancels it (cause names the flagged members); otherwise nothing happens.
function host.cancelIfOpen()
	local d = ns.draw.current
	if not d or not d.host or d.phase ~= "open" then
		return false
	end
	local flagged = ns.combat and ns.combat.flagged or {}
	local cause = #flagged > 0 and ("combat: " .. table.concat(flagged, ", ")) or "combat"
	host.cancel(cause)
	return true
end

-- Roster probe: a respondent who left or disconnected mid-draw cancels it; the item
-- re-queues at head and the ML restarts once all clear.
function host.checkRoster()
	local d = ns.draw.current
	if not d or not d.host or d.phase ~= "open" then
		return
	end
	local gone = {}
	for name in pairs(ns.draw.respondents) do
		local token = ns.senderToken(name)
		if not ns.isGroupMember(name) then
			gone[#gone + 1] = name .. " left"
		elseif token and _G.UnitIsConnected and UnitIsConnected(token) == false then
			gone[#gone + 1] = name .. " offline"
		end
	end
	if #gone > 0 then
		host.cancel(table.concat(gone, ", "))
	end
end

ns.msgHandlers.DECLARE = host.onDeclare

ns.on("GROUP_ROSTER_UPDATE", function()
	host.flushHeld()
	host.checkRoster()
end)
