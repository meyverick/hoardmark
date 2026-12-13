-- combat.lua -- group combat presence freezes the draw countdown while UIStyle.Watch keeps
-- peripheral windows faintly visible at 0.25 muted alpha (releasing controller capture and locking
-- mutations via UIStyle.Locked). Presence is polled from unit state every 0.5s; COMBAT_ENTER /
-- COMBAT_EXIT broadcasts are hints only.

local ns = _G.Hoardmark

local combat = {
	POLL = 0.5,
	STUCK_AFTER = 30,
	NOTICE_EVERY = 15,
	frozen = false,
	muted = false,
	flagged = {},
}
ns.combat = combat

local accum = 0
local frozenSince = nil
local lastNotice = nil

local function inCombat(token)
	if not _G.UnitAffectingCombat then
		return false
	end
	-- A sealed read cannot be acted on: it neither freezes nor errors.
	local value = ns.readable(UnitAffectingCombat(token))
	return value == true
end

local function suppressedSet()
	local set = {}
	local d = ns.draw.current
	if d then
		for _, name in ipairs(d.suppressed or {}) do
			set[name] = true
		end
	end
	return set
end

-- Names currently in combat, in roster order (player first).
function combat.scan()
	local names = {}
	local me = ns.playerName()
	if me and inCombat("player") then
		names[#names + 1] = me
	end
	for _, member in ipairs(ns.roster()) do
		if member.name ~= me and inCombat(member.token) then
			names[#names + 1] = member.name
		end
	end
	return names
end

-- Flagged units that still count: forced-resume suppressions drop out as units leave combat.
function combat.poll()
	local seen = combat.scan()
	local current = {}
	for _, name in ipairs(seen) do
		current[name] = true
	end
	local d = ns.draw.current
	if d and d.suppressed and #d.suppressed > 0 then
		local keep = {}
		for _, name in ipairs(d.suppressed) do
			if current[name] then
				keep[#keep + 1] = name
			end
		end
		d.suppressed = keep
		d.suppressedList = keep
	end
	local suppressed = suppressedSet()
	local live = {}
	for _, name in ipairs(seen) do
		if not suppressed[name] then
			live[#live + 1] = name
		end
	end
	combat.flagged = live
	combat.apply(#live > 0)
	if #live == 0 then
		-- Combat cleared: restart a combat-interrupted draw with a fresh timer, unless
		-- the Master Looter stopped auto-resume. Buffered loot flushes when no restart
		-- is armed (flushBuffer itself refuses while busy, queued, or locked).
		local queue = ns.queue
		if
			ns.canHost()
			and queue
			and queue.runState() == "WAITING_COMBAT"
			and not ns.draw.isOpen()
			and queue.count() > 0
		then
			ns.drawhost.startQueue()
		elseif queue and queue.runState() ~= "WAITING_COMBAT" and ns.lootintake and ns.lootintake.flushBuffer then
			ns.lootintake.flushBuffer()
		end
	end
end

function combat.apply(state)
	if state == combat.frozen then
		return
	end
	-- Combat start with an open host draw cancels it (re-queued, WAITING_COMBAT) instead of
	-- freezing: poll auto-restarts the front item at a fresh 60s once all clear, unless the
	-- ML stopped auto-resume. No frozen host draw ever resumes mid-countdown.
	if state and ns.drawhost and ns.drawhost.cancelIfOpen and ns.drawhost.cancelIfOpen() then
		return
	end
	if state and not ns.draw.current then
		-- No open draw: nothing to freeze or mute. The Start gate (live unit scan)
		-- owns blocking while combat lasts; freezing here would only stale-lock UI.
		return
	end
	combat.frozen = state
	ns.draw.setFrozen(state)
	if state then
		frozenSince, lastNotice = ns.now(), nil
	else
		frozenSince, lastNotice = nil, nil
	end
	combat.muted = state
	ns.dispatch(state and "COMBAT_FREEZE" or "COMBAT_UNFREEZE")
end

function combat.frozenFor()
	return frozenSince and (ns.now() - frozenSince) or 0
end

-- Status text naming who holds the freeze, so a stuck flag is diagnosable.
function combat.status()
	if not combat.frozen then
		return nil
	end
	return "Waiting on combat: " .. (table.concat(combat.flagged, ", "))
end

-- While hidden, the Master Looter's chat names each flagged member every 15s after 30s.
local function notice()
	if not (combat.frozen and ns.canHost() and ns.draw.current) then
		return
	end
	local age = combat.frozenFor()
	if age < combat.STUCK_AFTER then
		return
	end
	local now = ns.now()
	if lastNotice == nil or now - lastNotice >= combat.NOTICE_EVERY then
		lastNotice = now
		ns.print("draw frozen by combat: " .. table.concat(combat.flagged, ", "))
	end
end

-- Retired: combat cancels the open host draw into WAITING_COMBAT instead of freezing it,
-- so there is no frozen draw to resume; poll starts a fresh 60s draw once combat clears.

-- Host-authenticated forced all-clear: apply the logged reason, resume from the published remaining.
function combat.onResume(_, fields)
	local epoch, seq = tonumber(fields[1]), tonumber(fields[2])
	if not epoch or not seq then
		return
	end
	local d = ns.draw.current
	if ns.session.advance(epoch, seq) ~= "stale" then
		ns.logs.append(ns.mut.entry(epoch, seq, "combat", "draw", "resume", fields[5], { ip = 0 }))
	end
	if d and d.id == fields[3] and not d.host then
		d.remaining = tonumber(fields[4]) or d.remaining
		d.suppressed = {}
		for name in (fields[6] or ""):gmatch("[^,]+") do
			d.suppressed[#d.suppressed + 1] = name
		end
		d.suppressedList = d.suppressed
	end
	combat.poll()
end

local function hint(kind)
	local text = ns.encode(kind, {})
	if text and ns.tx then
		ns.tx.enqueue(ns.tx.LANE_CONTROL, text)
	end
end

function combat.onLocal(entering)
	hint(entering and "COMBAT_ENTER" or "COMBAT_EXIT")
	combat.poll()
end

-- Hints from other members only prompt an immediate poll; unit state stays the truth.
function combat.onHint()
	combat.poll()
end

function combat.reset()
	combat.frozen, combat.muted, combat.flagged = false, false, {}
	accum, frozenSince, lastNotice = 0, nil, nil
end

ns.on("PLAYER_REGEN_DISABLED", function()
	combat.onLocal(true)
end)
ns.on("PLAYER_REGEN_ENABLED", function()
	combat.onLocal(false)
end)
ns.msgHandlers.COMBAT_ENTER = combat.onHint
ns.msgHandlers.COMBAT_EXIT = combat.onHint
ns.msgHandlers.COMBAT_RESUME = combat.onResume

local ticker = CreateFrame("Frame")
ticker:SetScript("OnUpdate", function(_, elapsed)
	accum = accum + elapsed
	if accum >= combat.POLL then
		accum = 0
		combat.poll()
		notice()
	end
end)
