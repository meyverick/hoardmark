-- votecard_focus.lua -- controller and keyboard focus on the compact vote strip. Focus steps
-- in on card click and never on spawn. D-pad, arrows, or stick glide across the one tier row
-- (Need, Specs, Profession, Roll, Pass); PAD1 votes the focused tier, PADBACK enters Move mode,
-- and PAD2 / Escape only releases focus, leaving the strip on screen for mouse voting.
-- The tiers form a two-column grid (Need Specs / Profession Roll) with Pass centered below as one
-- merged control reachable by moving down from either column; moving up from Pass returns to the
-- column last visited.

local ns = _G.Hoardmark
local UIStyle, UIFocus = ns.UIStyle, ns.UIFocus

local focus = { held = false }
ns.cardFocus = focus

-- Tier order left to right across the single strip row.

function focus.legendEntries()
	if not focus.held then
		if UIStyle.inputMode == "pad" then
			return { { button = "PADRTRIGGER", key = "Click", verb = "Step in" } }
		end
		return { { button = "PAD1", key = "Click", verb = "Step in" } }
	end
	local backVerb = UIStyle.inputMode == "pad" and "Back" or "Release"
	local base = {
		{ button = "PAD1", key = "Enter", verb = "Vote" },
		{ button = "PAD2", key = "Esc", verb = backVerb },
	}
	if focus.fm then
		return focus.fm:LegendEntries(base)
	end
	return base
end

-- The legend and its plate show only while the controller is the active input or the strip holds focus.
function focus.syncLegend()
	local frame = ns.cardView and ns.cardView.frame
	if frame and frame.legend then
		local show = UIStyle.inputMode == "pad" or focus.held == true
		frame.legend:SetShown(show)
		if frame.legendPlate then
			frame.legendPlate:SetShown(show)
		end
	end
end

function focus.refreshLegend()
	local frame = ns.cardView and ns.cardView.frame
	if frame and frame.legend then
		frame.legend:Set(focus.legendEntries())
		focus.syncLegend()
	end
end

-- Need, Specs, Profession, Roll fill the grid; Pass is one centered control below them, reached by
-- moving down from either column and returning up to the column last visited.
local function tierControls(frame)
	local controls = {}
	for _, key in ipairs({ "N", "S", "P", "R", "X" }) do
		if frame.tiers[key] then
			controls[#controls + 1] = frame.tiers[key]
		end
	end
	return controls
end

-- Merged-last-row move for the 2-column tier zone: rows are N S / P R / X, so down from
-- either second-row column lands on Pass and up from Pass restores the last column.
local function tierMove(zone, fm, dx, dy)
	if dx ~= 0 then
		local target = fm.index + dx
		if target >= 1 and target <= #zone.controls then
			local row = math.floor((fm.index - 1) / 2) + 1
			local trow = math.floor((target - 1) / 2) + 1
			if row == trow and row <= 2 then
				fm:Focus(zone.controls[target])
				zone.lastCol = ((target - 1) % 2) + 1
			end
		end
		return true
	end
	if dy == 1 then
		if fm.index == 5 then
			local target = (zone.lastCol == 2) and 4 or 3
			fm:Focus(zone.controls[target])
			return true
		end
		if fm.index == 3 or fm.index == 4 then
			local target = fm.index - 2
			fm:Focus(zone.controls[target])
			zone.lastCol = ((target - 1) % 2) + 1
			return true
		end
		return true
	end
	if dy == -1 then
		if fm.index == 1 or fm.index == 2 then
			local target = fm.index + 2
			fm:Focus(zone.controls[target])
			zone.lastCol = ((target - 1) % 2) + 1
			return true
		end
		if fm.index == 3 or fm.index == 4 then
			zone.lastCol = ((fm.index - 1) % 2) + 1
			fm:Focus(zone.controls[5])
			return true
		end
		return true
	end
	return false
end

function focus.rebuild()
	local fm, frame = focus.fm, ns.cardView and ns.cardView.frame
	if not fm or not frame then
		return
	end
	local keep = fm:Current()
	fm.zones, fm.zone, fm.index = {}, 1, 1
	fm:AddZone("tiers", tierControls(frame), 2)
	local zone = fm.zones[1]
	zone.move = function(self, dx, dy)
		return tierMove(zone, self, dx, dy)
	end
	local def = frame.pass
	for _, control in ipairs(fm.zones[1].controls) do
		if control:IsEnabled() then
			def = control
			break
		end
	end
	fm:SetDefault(def)
	local found = false
	for zoneIndex, z in ipairs(fm.zones) do
		for controlIndex, control in ipairs(z.controls) do
			if control == keep then
				fm.zone, fm.index, found = zoneIndex, controlIndex, true
			end
		end
	end
	if not found and focus.held then
		fm:Focus(def)
	end
end

function focus.attach(frame)
	local fm = UIFocus.New(frame)
	fm.escapeBack = true
	focus.fm = fm
	-- A disabled tier can be focused to read its tooltip; confirming it says why it is unavailable.
	local activate = fm.Activate
	function fm:Activate()
		local control = self:Current()
		if control and control.tier and not control:IsEnabled() then
			if control.reason then
				ns.print(control.reason)
			end
			return
		end
		return activate(self)
	end
	local open, close = fm.Open, fm.Close
	function fm:Open()
		self.lastFocus = nil
		local ok = open(self)
		focus.held = ok and true or false
		focus.refreshLegend()
		return ok
	end
	function fm:Close()
		close(self)
		focus.held = false
		focus.refreshLegend()
	end
	function fm:Back()
		if self.moving then
			self.moving.cancel()
			self.moving = nil
			return
		end
		local step = table.remove(self.backs)
		if step then
			step()
		end
		-- Back only releases focus; the strip stays on screen for mouse voting.
		fm:Close()
	end
	fm:Bind("PADBACK", function()
		if fm:BeginMove(frame.save, frame.default) then
			focus.refreshLegend()
		end
	end, "Move")
	frame:HookScript("OnGamePadStick", function(_, _, x, y)
		if not focus.held or fm.moving or UIStyle.Locked() then
			return
		end
		local ax, ay = math.abs(x or 0), math.abs(y or 0)
		if math.max(ax, ay) < 0.45 then
			return
		end
		UIStyle.SetInputMode("pad")
		-- Dominant axis nudges across the tier grid like the D-pad.
		if ay >= ax then
			fm:Move(0, y > 0 and 1 or -1)
		else
			fm:Move(x > 0 and 1 or -1, 0)
		end
	end)
	frame:SetScript("OnMouseDown", function()
		if not UIStyle.Locked() then
			focus.rebuild()
			fm:Open()
		end
	end)
	focus.rebuild()
end

ns.on("GAME_PAD_ACTIVE_CHANGED", focus.refreshLegend)
ns.on("GAME_PAD_CONNECTED", focus.refreshLegend)
ns.on("GAME_PAD_DISCONNECTED", focus.refreshLegend)
ns.on("ROLE_CHANGED", focus.refreshLegend)
ns.on("DRAW_LOCKED", function()
	if ns.cardView and ns.cardView.frame then
		focus.rebuild()
	end
	focus.refreshLegend()
end)
