-- actions.lua -- every Master Looter button and slash command goes through here: the ledger
-- mutation, its wire broadcast and its chat line, with the refusal text a button or command shows.

local ns = _G.Hoardmark

local actions = {}
ns.actions = actions

local function say(text)
	if ns.announcer then
		ns.announcer.say(text)
	end
end

-- Notes and reasons carry raw pipes; chat shows them doubled.
local function announcerSafe(text)
	return ns.announcer and ns.announcer.escape(text) or tostring(text or "")
end

local function played(voice)
	if ns.sound then
		ns.sound.play(voice)
	end
end

-- Signed single-player Need adjustment (the inline confirm's apply).
function actions.adjust(name, delta, reason)
	local result, why = ns.mut.adjust(name, delta, reason)
	if not result then
		return nil, why
	end
	ns.mutwire.broadcast("ADJUST", ns.mutwire.adjustFields(result))
	say(
		ns.standingsRows.displayName(name)
			.. " "
			.. result.entry.delta
			.. " ("
			.. announcerSafe(result.entry.reason)
			.. ")"
	)
	played("coin")
	ns.dispatch("LEDGER_CHANGED")
	return result
end

local function doReset(reason, startedText)
	local result, why = ns.mut.newSession(reason)
	if not result then
		return nil, why
	end
	ns.mutwire.broadcast("OP", ns.mutwire.opFields(result))
	say(startedText .. " (" .. announcerSafe(result.entry.reason) .. ")")
	played("coin")
	ns.dispatch("LEDGER_CHANGED")
	return result
end

-- Manual reset (task 5.2): zeroes every counter and clears roll history
-- everywhere, replicated as one OP SESSION. The inline confirmation is the
-- caller's (the inspector arms it); the engine requires the reason.
function actions.reset(reason)
	return doReset(reason, "Counters reset")
end

-- Null when reset may proceed now, else the named refusal (task 6.3 reads
-- resetAvailability/restoreAvailability for disabled state and tooltips).
function actions.resetAvailability()
	if ns.mut and ns.mut.bulkRefusal then
		local why = ns.mut.bulkRefusal()
		if why then
			return false, why
		end
		return true, nil
	end
	return false, "only the Master Looter can change standings"
end

function actions.restoreAvailability()
	local ok, why = actions.resetAvailability()
	if not ok then
		return false, why
	end
	if not (ns.backups and ns.backups.newest and ns.backups.newest()) then
		return false, "No backup yet"
	end
	return true, nil
end

-- Restore the newest native backup and replicate the restored counters as
-- authoritative state (OP RESTORE). If the row list exceeds the wire budget,
-- a STATEFULL standings broadcast carries the present rows instead; absent
-- rows then converge on the next snapshot.
function actions.restoreLastBackup()
	local result, why = ns.mut.restoreLastBackup()
	if not result then
		return nil, why
	end
	local messages = ns.mutwire.broadcast("OP", ns.mutwire.opFields(result))
	if not messages and ns.sync and ns.sync.sendStandings then
		ns.sync.sendStandings(nil)
	end
	say("Backup restored (" .. announcerSafe(result.entry.reason) .. ")")
	played("coin")
	ns.dispatch("LEDGER_CHANGED")
	return result
end

local function hostOnly()
	if not ns.canHost() then
		return false, "only the Master Looter can do that"
	end
	if
		(ns.UIStyle and ns.UIStyle.InCombat and ns.UIStyle.InCombat()) or (_G.InCombatLockdown and InCombatLockdown())
	then
		return false, "not available in combat"
	end
	return true
end

-- Slash and button parity: each returns ok, message. The start gate
-- (gate.lua) is read here and by the button's disabled state alike; nothing
-- overrides it, and a refusal prints its named reason.
function actions.start()
	local ok, why = hostOnly()
	if not ok then
		return nil, why
	end
	if ns.gate and ns.queue.count() > 0 then
		local verdict = ns.gate.verdict()
		if not verdict.ok then
			return nil, verdict.reason
		end
	end
	return ns.drawhost.startQueue()
end

-- Stop combat auto-resume (the Create Stop action and `/hoardmark stop`). Deliberately not
-- combat-gated: WAITING_COMBAT only exists while combat interrupted a draw. Returns true
-- only when WAITING_COMBAT actually dropped to STOPPED.
function actions.stop()
	if not ns.canHost() then
		return false, "only the Master Looter can do that"
	end
	return ns.drawhost.stopAutoResume()
end
