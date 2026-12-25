-- create_view.lua -- FlareUI split Vote Creation tab (unified 2-column roll list): left dark
-- bronze pane holding one full-height reorderable Roll List plus an Add/Up/Down/Clear toolbar;
-- right dark bronze pane holding the selected entry's header card, live tagpanel editor, lock
-- line, and the primary Validate & Roll action (with Stop while waiting on combat).

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

-- The Validate & Roll button never narrows below its resting width and never grows past the ceiling.
local VALIDATE_MIN, VALIDATE_MAX = 150, 260
local ROW_H, ROW_SPACING = 26, 4

local view = {
	selectedIndex = nil,
	socketed = nil, -- compatibility alias for the selected queue entry (Config sync reads it)
	split = true,
	_pendingManual = {},
	_drag = nil,
	_syncedEntry = nil,
	_syncedUid = nil,
}
view.VALIDATE_MIN, view.VALIDATE_MAX = VALIDATE_MIN, VALIDATE_MAX
view.ROW_H, view.ROW_SPACING = ROW_H, ROW_SPACING
ns.createView = view

local function frozen()
	return ns.mut.drawOpen()
end

local function say(why)
	if why then
		ns.print(why)
	end
end

function view.selectedEntry()
	local index = view.selectedIndex
	if index == nil then
		return nil
	end
	return ns.queue.list()[index]
end

local function badgeText(entry)
	entry = entry or view.selectedEntry()
	if not entry then
		return ""
	end
	if ns.filterDefaults.isCustomized(entry.itemId) then
		return "Customized"
	end
	local facts = ns.filterDefaults.factsFor(entry)
	if facts and ns.filterDefaults.changed(entry.itemId, facts, entry.filter, entry.note) then
		return "Customized"
	end
	return "Default"
end

view.badgeText = badgeText

local function syncInspector(force)
	local page = view.page
	if not page then
		return
	end
	local entry = view.selectedEntry()
	if not entry then
		if force or view._syncedEntry ~= nil then
			page.tags:Set(ns.filter.empty(), "")
		end
		view._syncedEntry, view._syncedUid = nil, nil
		return
	end
	if force or view._syncedEntry ~= entry or view._syncedUid ~= entry.uid then
		page.tags:Set(entry.filter, entry.note, entry.itemId)
		view._syncedEntry, view._syncedUid = entry, entry.uid
	end
end

-- Live right-pane edits write straight back onto the selected roll-list entry.
local function writeLive()
	local page = view.page
	local entry = view.selectedEntry()
	if not page or not entry then
		return
	end
	entry.filter = page.tags:GetFilter()
	entry.note = page.tags:GetNote()
	-- A filter edit changes which facts the gate needs; mark the verdict dirty so the
	-- pane republishes it instead of keeping the previous filter's blocked state.
	if ns.gate and ns.gate._publish then
		ns.gate._publish()
	end
	if page.header and page.header.badge then
		page.header.badge:SetText(badgeText(entry))
	end
end

view.writeLive = writeLive

-- The validate control's label, whether it is live, and why not. The all-clear gate names the
-- blocker so the Master Looter knows what to wait for.
local function validateState()
	local count = ns.queue.count()
	local label = count > 0 and ("Validate & Roll (" .. count .. ")") or "Validate & Roll"
	if frozen() or not ns.canHost() then
		return label, false, nil
	end
	if count == 0 then
		return label, false, nil
	end
	local gate = ns.drawhost.clearToStart()
	if gate then
		return label, false, gate
	end
	return label, true, nil
end

view.validateState = validateState
view.startState = validateState

function view.select(index)
	local list = ns.queue.list()
	if #list == 0 then
		view.selectedIndex = nil
	else
		view.selectedIndex = math.max(1, math.min(#list, index or 1))
	end
	view.refresh()
	return view.selectedEntry()
end

function view.addStaged(item)
	if frozen() then
		return nil, "a draw is open"
	end
	local entry, why = ns.queue.add(item)
	if not entry then
		return nil, why
	end
	view.selectedIndex = ns.queue.count()
	view._syncedEntry, view._syncedUid = nil, nil
	view.refresh()
	return entry
end

-- Stage a link (open loot or bag) and append it to the roll list, selecting it. A cache miss
-- waits for GET_ITEM_INFO_RECEIVED and then joins through lootintake.onReady.
function view.addItem(link)
	if frozen() then
		return nil, "a draw is open"
	end
	local item, why = ns.lootintake.stage(link, nil, nil)
	if not item then
		view._pendingManual[link] = true
		if view.page and view.page.lock then
			view.page.lock:SetText("Item data is loading... try again in a moment.")
		end
		return nil, why
	end
	return view.addStaged(item)
end

-- Bag drag-drop receive: whatever the cursor holds joins the roll list.
function view.receiveBag()
	if frozen() or UIStyle.InCombat() then
		return nil
	end
	local link = ns.lootintake.cursorItem()
	if not link then
		return nil
	end
	local entry = view.addItem(link)
	if entry and _G.ClearCursor then
		ClearCursor()
	end
	return entry
end

-- Picker sources: every open-loot slot (including below-threshold items the Master Looter adds
-- by hand) plus tradable bag items from bags 0..4, deduplicated by link.
function view.pickerEntries()
	local entries, seenLink = {}, {}
	local function push(link)
		if link and not seenLink[link] then
			seenLink[link] = true
			entries[#entries + 1] = { text = ns.createRows.itemTitle(link), link = link }
		end
	end
	for _, entry in ipairs(ns.lootintake.list or {}) do
		push(entry.link)
	end
	local container = _G.C_Container
	if
		container
		and type(container.GetContainerNumSlots) == "function"
		and type(container.GetContainerItemLink) == "function"
	then
		for bag = 0, 4 do
			local ok, count = pcall(container.GetContainerNumSlots, bag)
			if ok and type(count) == "number" then
				for slot = 1, count do
					local lok, link = pcall(container.GetContainerItemLink, bag, slot)
					if lok then
						push(link)
					end
				end
			end
		end
	end
	return entries
end

function view.openPicker()
	if frozen() then
		return
	end
	local page = view.page
	if not (page and page.add and ns.PadNav and ns.PadNav.OpenList) then
		return
	end
	local entries = {}
	for _, entry in ipairs(view.pickerEntries()) do
		local link = entry.link
		entries[#entries + 1] = {
			text = entry.text,
			pick = function()
				view.addItem(link)
			end,
		}
	end
	if #entries == 0 then
		entries[1] = { text = "No items available" }
	end
	ns.PadNav.OpenList(page.add, entries)
end

function view.moveSelected(delta)
	local index = view.selectedIndex
	local count = ns.queue.count()
	if frozen() or index == nil then
		return nil
	end
	local target = math.max(1, math.min(count, index + (delta or 0)))
	if target == index then
		return nil
	end
	local ok, why = ns.queue.move(index, target)
	if not ok then
		say(why)
		return nil, why
	end
	view.selectedIndex = target
	if ns.sound then
		ns.sound.play("step")
	end
	view.refresh()
	return target
end

function view.removeAt(index)
	if frozen() then
		return nil, "a draw is open"
	end
	local removed, why = ns.queue.remove(index)
	if not removed then
		say(why)
		return nil, why
	end
	local count = ns.queue.count()
	if count == 0 then
		view.selectedIndex = nil
	elseif view.selectedIndex == nil then
		view.selectedIndex = 1
	elseif index < view.selectedIndex then
		view.selectedIndex = view.selectedIndex - 1
	elseif index == view.selectedIndex then
		view.selectedIndex = math.min(index, count)
	end
	view._syncedEntry, view._syncedUid = nil, nil
	view.refresh()
	return removed
end

function view.clearList()
	local ok, why = ns.queue.clear()
	if not ok then
		say(why)
		return nil, why
	end
	view.selectedIndex = nil
	view._syncedEntry, view._syncedUid = nil, nil
	view.refresh()
	return true
end

view.clear = view.clearList

-- Save only the entries edited away from their baseline (saved override else shipped default,
-- exactly the untouched-default invariant), then start the sequential roll chain.
function view.validateAndRoll()
	if frozen() then
		return nil, "a draw is open"
	end
	writeLive()
	local list = ns.queue.list()
	if #list == 0 then
		return nil, "roll list is empty"
	end
	local gate = ns.drawhost.clearToStart()
	if gate then
		return nil, gate
	end
	for _, entry in ipairs(list) do
		local facts = ns.filterDefaults.factsFor(entry)
		if facts and ns.filterDefaults.changed(entry.itemId, facts, entry.filter, entry.note) then
			local override = ns.filter.copy(entry.filter)
			override.note = entry.note or ""
			ns.templates.save(entry.itemId, override)
		end
	end
	return ns.actions.start()
end

view.startNow = view.validateAndRoll

function view.stopWaiting()
	local ok, why = ns.actions.stop()
	if not ok then
		say(why)
	end
	view.refresh()
	return ok, why
end

local function rowCenterY(row)
	if not row then
		return nil
	end
	local cx, cy
	if row.GetCenter then
		cx, cy = row:GetCenter()
	end
	if cy and not (cx == 0 and cy == 0) then
		return cy
	end
	local bottom = row.GetBottom and row:GetBottom()
	if bottom then
		local height = row.GetHeight and row:GetHeight() or ROW_H
		return bottom + height / 2
	end
	return cy
end

local function cursorY()
	if _G.GetCursorPosition then
		local _, y = GetCursorPosition()
		return y
	end
	return nil
end

local function effectiveY(row)
	local drag = view._drag
	local cy = rowCenterY(row)
	local startCenter = drag and drag.startCenterY
	if cy and startCenter and math.abs(cy - startCenter) > 0.5 then
		return cy
	end
	local y = cursorY()
	if y and drag and drag.startCursorY and startCenter then
		return startCenter + (y - drag.startCursorY)
	end
	return cy or startCenter
end

local function insertionFor(y)
	local drag = view._drag
	if not drag then
		return nil
	end
	local list = ns.queue.list()
	local count = #list
	local page = view.page
	local boundary = count + 1
	for index = 1, count do
		if index ~= drag.from and y then
			local row = page and page.queueList and page.queueList:RowForIndex(index)
			local cy = rowCenterY(row)
			if cy and y >= cy then
				boundary = index
				break
			end
		end
	end
	local final
	if boundary > count then
		final = count
	elseif boundary < drag.from then
		final = boundary
	else
		final = boundary - 1
	end
	drag.target, drag.boundary = final, boundary
	return final, boundary
end

local function showDropMark()
	local page, drag = view.page, view._drag
	if not page or not drag or not page.dropMark then
		return
	end
	local mark = page.dropMark
	mark.targetIndex, mark.boundary = drag.target, drag.boundary
	local count = ns.queue.count()
	local boundary = drag.boundary or (count + 1)
	local listFrame = page.queueList
	local row = boundary >= 1 and boundary <= count and listFrame and listFrame:RowForIndex(boundary) or nil
	mark:ClearAllPoints()
	if row then
		if boundary > count then
			mark:SetPoint("TOPLEFT", row, "BOTTOMLEFT", 4, -2)
			mark:SetPoint("TOPRIGHT", row, "BOTTOMRIGHT", -4, -2)
		else
			mark:SetPoint("TOPLEFT", row, "TOPLEFT", 4, 2)
			mark:SetPoint("TOPRIGHT", row, "TOPRIGHT", -4, 2)
		end
	else
		local offset = -(4 + (boundary - 1) * (ROW_H + ROW_SPACING)) + 2
		mark:SetPoint("TOPLEFT", listFrame, "TOPLEFT", 8, offset)
		mark:SetPoint("TOPRIGHT", listFrame, "TOPRIGHT", -8, offset)
	end
	mark:SetShown(true)
end

local function hideDropMark()
	local page = view.page
	if page and page.dropMark then
		page.dropMark:SetShown(false)
		page.dropMark.targetIndex, page.dropMark.boundary = nil, nil
	end
end

function view.dragStart(row)
	if frozen() or UIStyle.InCombat() then
		return
	end
	local from = row and row.index
	if not from then
		return
	end
	view._drag = {
		row = row,
		from = from,
		startCenterY = rowCenterY(row),
		startCursorY = cursorY(),
		target = from,
		boundary = from,
	}
	view.selectedIndex = from
	-- parity-ok: Up/Down buttons and PadNav reach reorder without a mouse drag
	if row.StartMoving then
		row:StartMoving() -- parity-ok: Up/Down buttons and PadNav reach reorder without a mouse drag
	end
	insertionFor(effectiveY(row))
	showDropMark()
end

function view.dragUpdate(row)
	if not view._drag then
		return
	end
	if UIStyle.InCombat() then
		view.dragCancel()
		return
	end
	insertionFor(effectiveY(row))
	showDropMark()
end

function view.dragStop(row)
	local drag = view._drag
	if not drag then
		return
	end
	insertionFor(effectiveY(row))
	local final = drag.target
	view._drag = nil
	if row and row.StopMovingOrSizing then
		row:StopMovingOrSizing()
	end
	hideDropMark()
	if frozen() or UIStyle.InCombat() then
		return
	end
	if final and final ~= drag.from and final >= 1 and final <= ns.queue.count() then
		local ok, why = ns.queue.move(drag.from, final)
		if ok then
			view.selectedIndex = final
			if ns.sound then
				ns.sound.play("step")
			end
		else
			say(why)
		end
	end
	view._syncedEntry, view._syncedUid = nil, nil
	view.refresh()
end

function view.dragCancel()
	local drag = view._drag
	if not drag then
		return
	end
	view._drag = nil
	if drag.row and drag.row.StopMovingOrSizing then
		drag.row:StopMovingOrSizing()
	end
	hideDropMark()
end

function view.bagHot(hot)
	local page = view.page
	if not page or not page.dropOutline then
		return
	end
	page.dropOutline:SetShown(
		hot == true and not frozen() and not UIStyle.InCombat() and ns.lootintake.cursorItem() ~= nil
	)
end

local function layoutCreate(page)
	ns.tool.layoutSplit(page.leftPane, page.rightPane, page, 0.39)
	local rightW = math.max(260, (page.rightPane:GetWidth() or 465) - 20)
	page.tags:Resize(rightW)
end

function view.build(page)
	view.page = page
	local left, right = ns.tool.createSplitPanes(page, ns.tool.window)
	page.leftPane, page.rightPane = left, right

	page.queueList, page.queueLabel, page.queueEmpty =
		ns.createRows.makeList(left, "Roll List (0)", "Drop a bag item here, or press Add to build the roll list.", {
			rowHeight = ROW_H,
			spacing = ROW_SPACING,
			padding = 4,
			barGap = 16,
			isSelected = function(_, index)
				return index == view.selectedIndex
			end,
			buildRow = function(row)
				ns.createRows.buildRollRow(row, {
					onRemove = function(index)
						view.removeAt(index)
					end,
					-- parity-ok: Up/Down buttons and PadNav reach reorder without a mouse drag
					onDragStart = function(dragRow)
						view.dragStart(dragRow)
					end,
					onDragStop = function(dragRow)
						view.dragStop(dragRow)
					end,
					onDragUpdate = function(dragRow)
						view.dragUpdate(dragRow)
					end,
					onBagHot = function(_, hot)
						view.bagHot(hot)
					end,
					onBagDrop = function()
						view.receiveBag()
					end,
				})
			end,
			bindRow = function(row, entry, index)
				ns.createRows.bindRollRow(row, entry, index, frozen())
			end,
			onSelect = function(_, index)
				if frozen() then
					return
				end
				view.select(index)
			end,
		})
	page.queueLabel:SetPoint("TOPLEFT", left, "TOPLEFT", 10, -10)
	page.queueList:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -28)
	page.queueList:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -8, 38)

	page.dropMark = UIStyle.Mark(page.queueList, "OVERLAY", "goldHighlight", 1)
	page.dropMark:SetHeight(3)
	page.dropMark:Hide()
	page.dropOutline = UIStyle.Mark(page.queueList, "BACKGROUND", "goldHighlight", 0.18)
	if page.queueList.scrollBox then
		page.dropOutline:SetPoint("TOPLEFT", page.queueList.scrollBox, "TOPLEFT", 2, -2)
		page.dropOutline:SetPoint("BOTTOMRIGHT", page.queueList.scrollBox, "BOTTOMRIGHT", -2, 2)
	end
	page.dropOutline:Hide()
	-- Bag drops land on the list, its scrollBox, or a populated row, funneling into
	-- receiveBag once. queueEmpty is a FontString (no SetScript on the real client),
	-- so it stays click-through and both list frames EnableMouse(true) before binding.
	local function receiveBagDrag()
		view.receiveBag()
	end
	local function receiveBagClick(_, button)
		if button and button ~= "LeftButton" then
			return
		end
		if ns.lootintake.cursorItem() then
			view.receiveBag()
		end
	end
	page.queueList:EnableMouse(true)
	page.queueList:SetScript("OnReceiveDrag", receiveBagDrag)
	page.queueList:SetScript("OnMouseUp", receiveBagClick)
	if page.queueList.scrollBox then
		page.queueList.scrollBox:EnableMouse(true)
		page.queueList.scrollBox:SetScript("OnReceiveDrag", receiveBagDrag)
		page.queueList.scrollBox:SetScript("OnMouseUp", receiveBagClick)
	end

	page.add = UIStyle.CreateButton(left, "Add", 52, function()
		view.openPicker()
	end)
	page.up = UIStyle.CreateButton(left, "Up", 40, function()
		view.moveSelected(-1)
	end)
	page.down = UIStyle.CreateButton(left, "Down", 56, function()
		view.moveSelected(1)
	end)
	page.clearQueue = UIStyle.CreateButton(left, "Clear", 60, function()
		view.clearList()
	end)
	page.add:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 8, 8)
	page.up:SetPoint("BOTTOMLEFT", page.add, "BOTTOMRIGHT", UIStyle.Size("gap"), 0)
	page.down:SetPoint("BOTTOMLEFT", page.up, "BOTTOMRIGHT", UIStyle.Size("gap"), 0)
	page.clearQueue:SetPoint("BOTTOMLEFT", page.down, "BOTTOMRIGHT", UIStyle.Size("gap"), 0)
	ns.tooltips.bind(page.add, function(self)
		ns.tooltips.text(self, "Add item", "Adds open loot or a bag item to the roll list.")
	end)
	ns.tooltips.bind(page.up, function(self)
		ns.tooltips.text(self, "Move up", "Moves the selected item one place earlier.")
	end)
	ns.tooltips.bind(page.down, function(self)
		ns.tooltips.text(self, "Move down", "Moves the selected item one place later.")
	end)
	ns.tooltips.bind(page.clearQueue, function(self)
		ns.tooltips.text(self, "Clear roll list", "Removes every item from the roll list.")
	end)

	local headerCard, headerPanel = ns.createRows.buildHeader(right)
	headerPanel:ClearAllPoints()
	headerPanel:SetPoint("TOPLEFT", right, "TOPLEFT", 10, -10)
	headerPanel:SetPoint("TOPRIGHT", right, "TOPRIGHT", -10, -10)
	page.header, page.hint = headerCard, headerCard.hint

	page.tags = ns.tagpanel.create(right, 445, {
		rows = 3,
		onChange = function()
			writeLive()
		end,
	})
	page.tags:SetPoint("TOPLEFT", headerPanel, "BOTTOMLEFT", 0, -6)
	function page:GetNoteText()
		return self.tags:GetNote()
	end

	-- Gate reason line: wraps to at most two lines above the action row; a hit frame
	-- carries the full blocking list as its tooltip (FontStrings take no scripts).
	page.lock = UIStyle.Text(right, "small", "RIGHT")
	page.lock:SetTextColor(UIStyle.Color("bad"))
	page.lock:SetPoint("TOPLEFT", page.tags, "BOTTOMLEFT", 0, -6)
	page.lock:SetPoint("TOPRIGHT", page.tags, "BOTTOMRIGHT", 0, -6)
	page.lock:SetWordWrap(true)
	if page.lock.SetMaxLines then
		page.lock:SetMaxLines(2)
	end
	page.lock:SetHeight(28)
	page.gateHit = CreateFrame("Button", nil, right)
	page.gateHit:SetPoint("TOPLEFT", page.tags, "BOTTOMLEFT", 0, -6)
	page.gateHit:SetPoint("TOPRIGHT", page.tags, "BOTTOMRIGHT", 0, -6)
	page.gateHit:SetHeight(28)
	ns.tooltips.bind(page.gateHit, function(self)
		if view._gateReasonFull and view._gateReasonFull ~= "" then
			ns.tooltips.text(self, "Validation blocked", view._gateReasonFull)
		end
	end)

	page.validate = UIStyle.CreateButton(right, "Validate & Roll", VALIDATE_MIN, function()
		say(select(2, view.validateAndRoll()))
		view.refresh()
	end, { primary = true, minWidth = VALIDATE_MIN, maxWidth = VALIDATE_MAX })
	page.stop = UIStyle.CreateButton(right, "Stop", 64, function()
		view.stopWaiting()
	end, { combat = true })
	-- Refresh beside Validate & Roll: re-runs the gate checks without starting a roll.
	page.refreshBtn = UIStyle.CreateButton(right, "Refresh", 84, function()
		if UIStyle.Locked() then
			ns.print("not available in combat")
			return
		end
		if frozen() then
			return
		end
		view._refreshAt = ns.now()
		ns.gate.refresh()
		view.refresh()
	end, { combat = true })
	ns.tooltips.bind(page.refreshBtn, function(self)
		ns.tooltips.text(self, "Refresh", "Re-checks members and item facts for the start gate.")
	end)
	UIStyle.ActionRow(right, page.validate, { page.refreshBtn, page.stop }, {
		gap = UIStyle.Size("gap"),
		right = -10,
		bottom = 8,
		height = UIStyle.Size("target"),
		minWidth = VALIDATE_MIN,
		maxWidth = VALIDATE_MAX,
	})
	page.stop:Hide()
	layoutCreate(page)

	ns.lootintake.onReady = function(item)
		if item and view._pendingManual[item.link] then
			view._pendingManual[item.link] = nil
			view.addStaged(item)
		end
	end
end

function view.onResize()
	if view.page then
		layoutCreate(view.page)
	end
end

function view.refresh()
	local page = view.page
	if not page then
		return
	end
	local queue = ns.queue.list()
	local count = #queue
	if count == 0 then
		view.selectedIndex = nil
	elseif view.selectedIndex == nil then
		view.selectedIndex = 1
	else
		view.selectedIndex = math.max(1, math.min(count, view.selectedIndex))
	end
	local entry = view.selectedEntry()
	view.socketed = entry

	page.queueList:SetItems(queue, true)
	page.queueEmpty:SetShown(count == 0)
	page.queueLabel:SetText("Roll List (" .. count .. ")")

	local locked = frozen()
	page.header:SetEntry(
		entry and (entry.link or entry.itemId) or nil,
		entry and (entry.link or entry.name) or "",
		entry and badgeText(entry) or "",
		"Select an item in the roll list to edit it.",
		entry and entry.quality
	)
	syncInspector(false)

	local label, live, reason = validateState()
	UIStyle.SetButtonText(page.validate, label)
	UIStyle.FitButton(page.validate, VALIDATE_MIN, VALIDATE_MAX)
	page.validate:SetEnabled(live)
	local waiting = ns.queue.runState() == "WAITING_COMBAT"
	page.stop:SetShown(waiting)
	page.stop:SetEnabled(waiting)

	page.add:SetEnabled(not locked)
	page.up:SetEnabled(not locked and view.selectedIndex ~= nil and view.selectedIndex > 1)
	page.down:SetEnabled(not locked and view.selectedIndex ~= nil and view.selectedIndex < count)
	page.clearQueue:SetEnabled(count > 0 and not locked)
	page.tags:SetEditable(entry ~= nil and not locked)
	view._gateReasonFull = locked and nil or reason
	page.lock:SetText(locked and "Editing locked: a draw is open" or (reason or ""))
	if view.refreshButtonState then
		view.refreshButtonState()
	end
	if ns.toolfocus then
		ns.toolfocus.rebuild("create", true)
	end
end

ns.tool.register("create", view)
ns.on("LOOT_OPENED", view.refresh)
ns.on("LOOT_CLOSED", view.refresh)
ns.on("RECOVERY_DONE", view.refresh)
ns.on("DRAW_CANCELLED", view.refresh)
ns.on("PLAYER_REGEN_DISABLED", function()
	view.dragCancel()
	view.refresh()
end)
ns.on("PLAYER_REGEN_ENABLED", view.refresh)
ns.on("COMBAT_UNFREEZE", view.refresh) -- GATE_CHANGED payload path lives in create_gate.lua
