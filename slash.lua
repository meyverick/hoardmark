-- slash.lua -- the `/hoardmark` commands mirroring controller actions: open (or bare), start
-- (alias `start queue`), stop (cancel combat auto-resume), show, hide. Seals are automatic
-- and final; cancels re-queue.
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
-- Stop drops WAITING_COMBAT to STOPPED; it is combat-safe (core.lua) because that state
-- only exists while combat interrupted a draw.
function ns.commands.stop()
	local stopped = ns.actions and ns.actions.stop()
	if stopped then
		ns.print("combat auto-resume stopped")
	else
		ns.print("no combat auto-resume waiting")
	end
	return stopped == true
end

-- Handoff overlay toggle (the view is handoff_view.lua, wave 3). The verb is combat-safe
-- in core.lua so the overlay can always hide in combat; showing during combat is refused.
function ns.commands.handoff()
	local view = ns.handoffView
	if not (view and view.toggle) then
		ns.print("handoff overlay is not available")
		return false
	end
	local shown = false
	if view.IsShown then
		shown = view.IsShown() == true
	elseif view.frame and view.frame.IsShown then
		shown = view.frame:IsShown() == true
	elseif view.window and view.window.IsShown then
		shown = view.window:IsShown() == true
	end
	local locked = ns.UIStyle and ns.UIStyle.InCombat and ns.UIStyle.InCombat() == true
	if locked and not shown then
		ns.print("not available in combat")
		return false
	end
	return view.toggle()
end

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
