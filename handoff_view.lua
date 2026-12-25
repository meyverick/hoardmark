-- handoff_view.lua -- compact FlareUI dark chamfered bronze ML Handoff overlay
-- (`UIStyle.CreateOverlay`, 376x220, never a nested Heavy Bronze window): pending
-- post-roll deliveries with one-click corpse Assign or trade Slot on the primary
-- row button, plus Done/Void escape hatches.
-- Auto-shows for the Master Looter while entries are pending, auto-hides when empty
-- or the host role is lost, fades to 0.25 in combat (`UIStyle.Watch`), and obeys the
-- single combat lock for mutating actions while plain Hide stays available.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local view = {
	WIDTH = 376,
	HEIGHT = 220,
	DEFAULT_POS = { point = "TOPRIGHT", x = -16, y = -300 },
	frame = nil,
	window = nil,
	_hiddenByUser = false,
}
-- Published lazily by build(): the slash verb and resetPlacements read ns.handoffView
-- when present, so the module stays inert until the overlay first builds (PLAYER_LOGIN).

local ROW_H = 40

local function inCombat()
	return UIStyle.InCombat() == true
end

function view.IsShown()
	return view.frame ~= nil and view.frame:IsShown() == true
end

function view.tradingWith(entry)
	local active = ns.trade and ns.trade.active
	if not active or not active.partner or not entry then
		return false
	end
	return ns.sameCharacter(entry.winner, active.partner) == true
end

local function isSelf(entry)
	return entry ~= nil
		and ns.playerName ~= nil
		and ns.sameCharacter ~= nil
		and ns.sameCharacter(entry.winner, ns.playerName()) == true
end

local function bareWinner(entry)
	local who = (entry and entry.winner) or ""
	if ns.bareName then
		who = ns.bareName(who)
	end
	return who
end

local TIER_WORDS = { N = "Need", G = "Greed", R = "Roll", X = "Pass" }

function view.rowSubtitle(entry)
	local who = entry.winner or ""
	if ns.standingsRows and ns.standingsRows.displayName then
		who = ns.standingsRows.displayName(who)
	end
	local tier = entry.tier and entry.tier ~= "" and (TIER_WORDS[entry.tier] or entry.tier) or "Award"
	local charged = entry.charged or 0
	local charge = charged == 1 and "1 Need" or (charged > 1 and (charged .. " Need") or "free")
	return who .. " - " .. tier .. " (" .. charge .. ")"
end

local function clipLine(fs, text, width)
	fs:SetText(text or "")
	if width and width > 0 and fs.GetStringWidth and fs:GetStringWidth() > width then
		local s = text or ""
		while #s > 1 do
			s = UIStyle.Utf8Prefix(s, #s - 1)
			fs:SetText(s .. "...")
			if fs:GetStringWidth() <= width then
				break
			end
		end
	end
end

local function buildRow(row)
	row.padChildren = true
	row.icon = ns.createRows.createSocketIcon(row, 20)
	row.icon:SetPoint("LEFT", 6, 0)
	row.title = UIStyle.Text(row, "small", "LEFT")
	row.title:SetWordWrap(false)
	row.sub = UIStyle.Text(row, "small", "LEFT")
	row.sub:SetTextColor(UIStyle.Color("dim"))
	row.sub:SetWordWrap(false)

	row.voidBtn = UIStyle.CreateButton(row, "Void", 52, function()
		local entry = row.entry
		if entry then
			local _, why = ns.handoff.void(entry)
			if why then
				ns.print(why)
			end
		end
	end)
	row.doneBtn = UIStyle.CreateButton(row, "Done", 52, function()
		local entry = row.entry
		if entry then
			local _, why = ns.handoff.done(entry)
			if why then
				ns.print(why)
			end
		end
	end)
	row.slotBtn = UIStyle.CreateButton(row, "Slot", 58, function()
		local entry = row.entry
		if not entry or inCombat() or row._primaryEnabled ~= true then
			return
		end
		if row._primaryMode == "assign" then
			if ns.lootassign and ns.lootassign.assign then
				ns.lootassign.assign(entry)
			end
		elseif row._primaryMode == "slot" then
			ns.trade.slotItem(entry)
		end
	end)
	row.primaryBtn = row.slotBtn
	row.voidBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
	row.doneBtn:SetPoint("RIGHT", row.voidBtn, "LEFT", -6, 0)
	row.slotBtn:SetPoint("RIGHT", row.doneBtn, "LEFT", -6, 0)
	row.title:SetHeight(13)
	row.title:SetPoint("TOPLEFT", row, "TOPLEFT", 32, -6)
	row.title:SetPoint("TOPRIGHT", row, "TOPRIGHT", -192, -6)
	row.sub:SetHeight(13)
	row.sub:SetPoint("TOPLEFT", row, "TOPLEFT", 32, -21)
	row.sub:SetPoint("TOPRIGHT", row, "TOPRIGHT", -192, -21)

	row.onHot = function(self, hot)
		if hot and self.entry then
			ns.tooltips.item(self, self.entry.link)
		else
			GameTooltip:Hide()
		end
	end
	ns.tooltips.bind(row.voidBtn, function(self)
		if ns.mut.drawOpen() then
			ns.tooltips.text(self, "Void unavailable", "Void is unavailable while a draw is open.")
		else
			ns.tooltips.text(self, "Void & refund", "Removes the handoff and refunds its charged Need point.")
		end
	end)
	ns.tooltips.bind(row.slotBtn, function(self)
		local mode = row._primaryMode or "slot"
		local label = mode == "assign" and "Assign" or "Slot"
		if inCombat() then
			ns.tooltips.text(self, label .. " unavailable", "Unavailable in combat.")
		elseif row._primaryEnabled then
			if mode == "assign" then
				ns.tooltips.text(
					self,
					"Assign",
					"Assigns this item from the corpse directly to " .. bareWinner(row.entry) .. "."
				)
			else
				ns.tooltips.text(self, "Slot in trade", "Puts the won item from your bags into the trade window.")
			end
		elseif
			mode == "assign"
			and row._primaryReason ~= nil
			and row._primaryReason ~= "Item not in open loot window"
			and row._primaryReason ~= "no such pending handoff"
		then
			ns.tooltips.text(self, "Assign unavailable", row._primaryReason)
		elseif row._primarySelf then
			ns.tooltips.text(self, "Assign unavailable", "Open corpse loot to assign to yourself")
		else
			ns.tooltips.text(self, "Slot unavailable", "Open corpse loot or trade with " .. bareWinner(row.entry))
		end
	end)
	ns.tooltips.bind(row.doneBtn, function(self)
		if inCombat() then
			ns.tooltips.text(self, "Done unavailable", "Unavailable in combat.")
		else
			ns.tooltips.text(self, "Done", "Marks this delivery handled without trading.")
		end
	end)
end

local function bindRow(row, entry)
	row.entry = entry
	row.icon:SetItem(entry.link or entry.itemId, entry.quality)
	ns.createRows.setQuality(row.title, row.icon.quality)
	local textW = 0
	if row.GetWidth then
		local rowW = row:GetWidth()
		if rowW and rowW > 224 then
			textW = rowW - 224
		end
	end
	clipLine(row.title, ns.createRows.itemTitle(entry.link or entry.name or ""), textW)
	clipLine(row.sub, view.rowSubtitle(entry), textW)
	local locked = inCombat()
	local drawOpen = ns.mut.drawOpen()
	local selfWin = isSelf(entry)
	local hit, reason = nil, nil
	if ns.lootassign and ns.lootassign.findTarget then
		hit, reason = ns.lootassign.findTarget(entry)
	end
	local mode, enabled
	if hit then
		mode, enabled = "assign", not locked
	elseif not selfWin and view.tradingWith(entry) then
		mode, enabled = "slot", not locked
	elseif reason ~= nil and reason ~= "Item not in open loot window" and reason ~= "no such pending handoff" then
		mode, enabled = "assign", false
	else
		mode, enabled = selfWin and "assign" or "slot", false
	end
	row._primaryMode = mode
	row._primaryReason = reason
	row._primaryEnabled = enabled
	row._primarySelf = selfWin
	UIStyle.SetButtonText(row.slotBtn, mode == "assign" and "Assign" or "Slot")
	row.slotBtn:SetEnabled(enabled)
	row.doneBtn:SetEnabled(not locked)
	row.voidBtn:SetEnabled(not locked and not drawOpen)
end

function view.hide()
	view._hiddenByUser = true
	if view.frame then
		view.frame:Hide()
	end
end

function view.show()
	view._hiddenByUser = false
	local frame = view.build()
	frame:Show()
	view.refresh()
	return true
end

function view.toggle()
	local frame = view.build()
	if frame:IsShown() then
		view.hide()
		return false
	end
	return view.show()
end

function view.refresh()
	local frame = view.frame
	if not frame then
		return
	end
	local entries = ns.handoff.pending()
	frame.title:SetText("Pending Handoffs (" .. #entries .. ")")
	frame.list:SetItems(entries, true)
	frame.empty:SetShown(#entries == 0)
	if not ns.canHost() or #entries == 0 then
		frame:Hide()
	elseif not view._hiddenByUser then
		frame:Show()
	end
end

local function attachPadNav(frame)
	if frame.padNav or not (ns.PadNav and ns.PadNav.Attach) then
		return
	end
	-- Attach unconditionally like the tool window: PadNav stays dormant under MKB inputs
	-- and activates on its own when the input mode switches while the overlay is shown.
	frame.padNav = ns.PadNav.Attach(frame, {
		close = function()
			view.hide()
		end,
		start = function()
			return frame.list
		end,
	})
end

function view.build()
	if view.frame then
		return view.frame
	end
	local save = ns.settings.windowSave("handoff")
	local frame = UIStyle.CreateOverlay(UIParent, view.WIDTH, view.HEIGHT, {
		name = "HoardmarkHandoff",
		strata = "DIALOG",
		alpha = 0.95,
	})
	frame:SetToplevel(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame.save = save
	UIStyle.RegisterEscape("HoardmarkHandoff")
	UIStyle.FitToScreen(frame, view.WIDTH, view.HEIGHT, save)
	UIStyle.Watch(frame, false)

	frame.title = UIStyle.Text(frame, "title", "LEFT")
	frame.title:SetTextColor(UIStyle.Color("titleYellow"))
	frame.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -12)
	frame.title:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -42, -12)
	frame.title:SetWordWrap(false)
	frame.title:SetText("Pending Handoffs (0)")

	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButtonNoScripts")
	close:SetSize(28, 28)
	close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -6)
	close:SetScript("OnClick", function()
		view.hide()
	end)
	frame.close = close

	local grip = CreateFrame("Frame", nil, frame)
	grip:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
	grip:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -36, 0)
	grip:SetHeight(38)
	UIStyle.MakeMovable(frame, grip, save, view.DEFAULT_POS)
	frame.grip = grip

	local rule = UIStyle.Line(frame, "ARTWORK", UIStyle.DRAWN.divider)
	rule:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -40)
	rule:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -10, -40)
	frame.rule = rule

	frame.list = UIStyle.CreateScrollList(frame, {
		rowHeight = ROW_H,
		spacing = 4,
		padding = 4,
		barGap = 16,
		selectable = false,
		buildRow = buildRow,
		bindRow = function(row, entry)
			bindRow(row, entry)
		end,
	})
	frame.list:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -48)
	frame.list:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 8)
	frame.empty = UIStyle.Text(frame.list, "small", "CENTER")
	frame.empty:SetTextColor(UIStyle.Color("dim"))
	frame.empty:SetPoint("CENTER", 0, 0)
	frame.empty:SetText("No pending handoffs.")

	attachPadNav(frame)
	frame:HookScript("OnShow", function()
		attachPadNav(frame)
		view.refresh()
	end)
	view.frame = ns.ui.track(frame)
	view.window = frame
	ns.handoffView = view
	frame:Hide()
	return frame
end

ns.on("HANDOFF_CHANGED", function(_, action)
	if action == "add" then
		view._hiddenByUser = false
	end
	if view.frame then
		view.refresh()
	end
end)
ns.on("HANDOFF_TRADE_CHANGED", function()
	if view.frame then
		view.refresh()
	end
end)
ns.on("HANDOFF_LOOT_CHANGED", function(reason)
	if
		reason == "open"
		and ns.canHost()
		and not inCombat()
		and ns.lootassign
		and ns.lootassign.hasMatchingOpenSlot
		and ns.lootassign.hasMatchingOpenSlot()
	then
		view._hiddenByUser = false
		if view.frame then
			view.frame:Show()
		end
	end
	if view.frame then
		view.refresh()
	end
end)
ns.on("ROLE_LOST", function()
	if view.frame then
		view.hide()
	end
end)
ns.on("ROLE_CHANGED", function()
	if view.frame then
		view.refresh()
	end
end)
ns.on("PLAYER_REGEN_DISABLED", function()
	if view.frame then
		view.refresh()
	end
end)
ns.on("PLAYER_REGEN_ENABLED", function()
	if view.frame then
		view.refresh()
	end
end)
ns.on("DRAW_STARTED", function()
	if view.frame then
		view.refresh()
	end
end)
ns.on("DRAW_FINISHED", function()
	if view.frame then
		view.refresh()
	end
end)
ns.on("PLAYER_LOGIN", function()
	view.build()
	view.refresh()
end)
