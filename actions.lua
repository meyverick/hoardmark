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

-- Signed single-player IP adjustment (the inline confirm's apply).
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

function actions.newSession(reason)
	local result, why = ns.mut.newSession(reason)
	if not result then
		return nil, why
	end
	ns.mutwire.broadcast("OP", ns.mutwire.opFields(result))
	say("New session started (" .. announcerSafe(result.entry.reason) .. ")")
	played("coin")
	ns.dispatch("LEDGER_CHANGED")
	return result
end

-- Import a string: swap, then replicate the op and the present-subset follow-up, and prompt an export.
function actions.import(text)
	local present = {}
	for _, name in ipairs(ns.standingsRows.presentNames()) do
		present[name] = true
	end
	local result, why = ns.importexport.import(text, present)
	if not result then
		return nil, why
	end
	ns.mutwire.broadcast("OP", ns.mutwire.opFields(result))
	ns.sync.sendStandings(nil)
	say("Standings imported (" .. ns.session.count() .. " rows)")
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

-- Slash and button parity: each returns ok, message.
function actions.start()
	local ok, why = hostOnly()
	if not ok then
		return nil, why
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
