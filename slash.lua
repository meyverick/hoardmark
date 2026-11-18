-- slash.lua -- the `/hoardmark` commands mirroring controller actions: open (or bare), start
-- (alias `start queue`), show, hide. Seals are automatic and final; cancels re-queue.
-- Refusals match the buttons: host-only and combat-locked via UIStyle.Locked / UIStyle.Guard.

local ns = _G.Hoardmark

local slash = { hidden = false }
ns.slash = slash

local function report(ok, why, done)
	ns.print(ok and done or tostring(why))
	return ok ~= nil and ok ~= false
end

function ns.commands.start(rest)
	if rest ~= "" and rest ~= "queue" then
		ns.print("usage: /hoardmark start [queue]")
		return false
	end
	local d, why = ns.actions.start()
	return report(d, why, "draw started")
end

-- Show brings the windows back (the tool window, and the card for an open draw); hide tucks all away.
function ns.commands.show()
	slash.hidden = false
	ns.tool.open()
	ns.dispatch("UI_SHOW")
	ns.print("windows shown")
end

function ns.commands.hide()
	slash.hidden = true
	ns.ui.hideAll()
	ns.print("windows hidden")
end

function ns.commands.recover()
	if ns.recovery.accept() then
		ns.print("recovering the session...")
	else
		ns.print("nothing to recover")
	end
end
