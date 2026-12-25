-- create_gate.lua -- Create start-area gate wiring: the Refresh plate state and the
-- GATE_CHANGED payload path. The listener applies the dispatched verdict alone and
-- never calls the gate (verdict/clearToStart) from inside the handler; other refresh
-- triggers (combat, draw state, queue edits) still take create_view's full path.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle
local view = ns.createView

local VALIDATE_MIN, VALIDATE_MAX = view.VALIDATE_MIN, view.VALIDATE_MAX

local function frozen()
	return ns.mut.drawOpen()
end

-- Refresh is disabled in combat, during a draw, and during the gate cooldown
-- (gate.refresh itself guards at REFRESH_GUARD seconds).
local function refreshButtonState()
	local page = view.page
	if not (page and page.refreshBtn) then
		return
	end
	local guard = ns.gate and ns.gate.REFRESH_GUARD or 5
	local cooling = view._refreshAt ~= nil and ns.now() - view._refreshAt < guard
	page.refreshBtn:SetEnabled(ns.canHost() and not frozen() and not UIStyle.InCombat() and not cooling)
end
view.refreshButtonState = refreshButtonState

local function applyGatePayload(verdict)
	view._gateVerdict = verdict
	local page = view.page
	if not page or type(verdict) ~= "table" then
		return
	end
	local count = ns.queue.count()
	local label = count > 0 and ("Validate & Roll (" .. count .. ")") or "Validate & Roll"
	UIStyle.SetButtonText(page.validate, label)
	UIStyle.FitButton(page.validate, VALIDATE_MIN, VALIDATE_MAX)
	local live = ns.canHost() and not frozen() and not UIStyle.InCombat() and count > 0 and verdict.ok == true
	page.validate:SetEnabled(live)
	view._gateReasonFull = verdict.ok and nil or verdict.reason
	page.lock:SetText(frozen() and "Editing locked: a draw is open" or (verdict.ok and "" or (verdict.reason or "")))
	refreshButtonState()
end
view.applyGatePayload = applyGatePayload

ns.on("GATE_CHANGED", applyGatePayload)

-- Refresh re-enables by itself when its cooldown ends: GATE_CHANGED only fires
-- when the verdict signature changes, so a clear unchanged verdict would leave
-- the plate disabled-grey until some unrelated refresh happens to run.
local refreshTicker = CreateFrame("Frame")
refreshTicker:SetScript("OnUpdate", function()
	if view._refreshAt == nil then
		return
	end
	local guard = ns.gate and ns.gate.REFRESH_GUARD or 5
	if ns.now() - view._refreshAt >= guard then
		view._refreshAt = nil
		refreshButtonState()
	end
end)
