-- create_view.lua -- Track B split Vote Creation tab: left InsetFrameTemplate pane holding
-- WowScrollBoxList Open Loot + Roll Queue + Clear Queue; right InsetFrameTemplate pane holding
-- rarity item socket, Class:Spec (with class icons) and Profession tagpanel, ForeverDB link, and
-- Queue / Start controls.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

-- The Start button never narrows below its resting width and never grows past the ceiling.
local START_MIN, START_MAX = 124, 220

local view = { socketed = nil, split = true, LOOT_ROWS = 4, QUEUE_ROWS = 4 }
ns.createView = view

local function frozen()
	return ns.mut.drawOpen()
end

-- The label the start control shows, whether it is live, and why not.
-- The all-clear gate names the blocker so the ML knows what to wait for.
function view.startState()
	local count = ns.queue.count()
	if frozen() or not ns.canHost() then
		return count > 0 and ("Start Queue (" .. count .. ")") or "Start", false, nil
	end
	if view.socketed ~= nil then
		local label = count > 0 and ("Start Queue (" .. count .. ")") or "Start"
		return label, false, "Queue or clear the socketed item first"
	end
	if count > 0 then
		local gate = ns.drawhost.clearToStart()
		if gate then
			return "Start Queue (" .. count .. ")", false, gate
		end
		return "Start Queue (" .. count .. ")", true, nil
	end
	return "Start", false, nil
end

local function badgeText()
	if not view.socketed then
		return ""
	end
	return ns.filterDefaults.isCustomized(view.socketed.itemId) and "Customized" or "Default"
end

-- Socket an item: stage it (frozen cost and resolved filter) and show its filter and note.
function view.socketItem(link)
	if frozen() then
		return nil, "a draw is open"
	end
	local item, why = ns.lootintake.stage(link, nil, nil)
	if not item then
		view.page.hint:SetText("Item data is loading... try again in a moment.")
		return nil, why
	end
	view.socketed = item
	view.page.tags:Set(item.filter, item.note, item.itemId)
	view.refresh()
	return item
end

function view.clear()
	view.socketed = nil
	view.page.tags:Set(ns.filter.empty(), "")
	view.refresh()
end

-- Freeze the socket's filter and note on the item and save them as the item's override, but only when
-- they differ from what the item started with; then return the configured item.
local function configured()
	local item = view.socketed
	local page = view.page
	item.filter, item.note = page.tags:GetFilter(), page:GetNoteText()
	if ns.filterDefaults.changed(item.itemId, ns.filterDefaults.factsFor(item), item.filter, item.note) then
		local override = ns.filter.copy(item.filter)
		override.note = item.note
		ns.templates.save(item.itemId, override)
	end
	return item
end

function view.queueRoll()
	if not view.socketed then
		return nil, "socket an item first"
	end
	local entry, why = ns.queue.add(configured())
	if not entry then
		return nil, why
	end
	view.clear()
	return entry
end

function view.startNow()
	if view.socketed ~= nil then
		return nil, "queue or clear the socketed item first"
	end
	if ns.queue.count() > 0 then
		return ns.actions.start()
	end
	return nil, "socket an item first"
end

local function say(why)
	if why then
		ns.print(why)
	end
end

local function layoutCreate(page)
	ns.tool.layoutSplit(page.leftPane, page.rightPane, page, 0.39)
	local leftH = math.max(240, (page.leftPane:GetHeight() or 434))
	page.lootList:SetHeight(math.max(96, math.floor((leftH - 104) * 0.45)))
	local rightW = math.max(260, (page.rightPane:GetWidth() or 465) - 20)
	page.tags:Resize(rightW)
end

function view.build(page)
	view.page = page
	local left, right = ns.tool.createSplitPanes(page, ns.tool.window)
	page.leftPane, page.rightPane = left, right

	page.lootList, page.lootLabel, page.lootEmpty =
		ns.createRows.makeList(left, "Open Loot", "Open loot or pick an item up.", {
			blizzardRow = true,
			buildRow = ns.createRows.buildLoot,
			bindRow = ns.createRows.bindLoot,
			onSelect = function(entry)
				if entry and entry.link then
					say(select(2, view.socketItem(entry.link)))
				end
			end,
		})
	page.lootLabel:SetPoint("TOPLEFT", left, "TOPLEFT", 10, -10)
	page.lootList:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -26)
	page.lootList:SetPoint("TOPRIGHT", left, "TOPRIGHT", -8, -26)
	page.lootList:SetHeight(140)

	page.queueList, page.queueLabel, page.queueEmpty =
		ns.createRows.makeList(left, "Roll queue (0 queued)", "The queue is empty.", {
			blizzardRow = true,
			buildRow = function(row)
				ns.createRows.buildQueue(row, function(idx)
					say(select(2, ns.queue.remove(idx)))
					view.refresh()
				end)
			end,
			bindRow = function(row, entry, index)
				ns.createRows.bindQueue(row, entry, index, frozen())
			end,
			onSelect = function(_, index)
				if frozen() then
					return
				end
				local entry = ns.queue.list()[index]
				if entry then
					view.socketed = {
						link = entry.link,
						itemId = entry.itemId,
						name = entry.name,
						cost = entry.cost,
						quality = entry.quality,
						filter = entry.filter or ns.filter.empty(),
						note = entry.note or "",
					}
					view.page.tags:Set(view.socketed.filter, view.socketed.note, view.socketed.itemId)
					view.refresh()
				end
			end,
		})
	page.queueLabel:SetPoint("TOPLEFT", page.lootList, "BOTTOMLEFT", 2, -8)
	page.queueList:SetPoint("TOPLEFT", page.queueLabel, "BOTTOMLEFT", -2, -4)
	page.queueList:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -8, 42)

	page.clearQueue = UIStyle.CreateButton(left, "Clear Queue", 104, function()
		say(select(2, ns.queue.clear()))
		view.refresh()
	end)
	page.clearQueue:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 10, 8)

	local socketCard, socketPanel = ns.createRows.buildHeader(right, view.clear)
	page.socket, page.clear, page.hint = socketCard, socketCard.clear, socketCard.hint
	ns.createRows.bindSocket(socketCard, socketPanel, right, function(link)
		say(select(2, view.socketItem(link)))
	end, function()
		return view.socketed
	end)

	page.tags = ns.tagpanel.create(right, 445, {
		rows = 3,
		onChange = function()
			view.refresh()
		end,
	})
	page.tags:SetPoint("TOPLEFT", socketPanel, "BOTTOMLEFT", 0, -6)
	function page:GetNoteText()
		return self.tags:GetNote()
	end

	page.lock = UIStyle.Text(right, "small", "bad")
	page.lock:SetPoint("TOPLEFT", page.tags, "BOTTOMLEFT", 0, -6)
	page.lock:SetPoint("TOPRIGHT", right, "TOPRIGHT", -10, -6)
	page.lock:SetJustifyH("RIGHT")
	page.lock:SetWordWrap(false)

	page.start = UIStyle.CreateButton(right, "Start", START_MIN, function()
		say(select(2, view.startNow()))
		view.refresh()
	end, { primary = true })
	page.enqueue = UIStyle.CreateButton(right, "Queue Roll", 94, function()
		say(select(2, view.queueRoll()))
	end)
	page.start:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -10, 8)
	ns.tool.alignActions(page.start, page.enqueue)
	UIStyle.FitButton(page.start, START_MIN, START_MAX)
	layoutCreate(page)

	ns.lootintake.onReady = function(item)
		if view.page and view.page:IsShown() then
			view.socketItem(item.link)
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
	local list = ns.lootintake.list
	page.lootList:SetItems(list, true)
	page.lootEmpty:SetShown(#list == 0)

	local item, locked = view.socketed, frozen()
	page.socket:SetEntry(
		item and (item.link or item.itemId) or nil,
		item and (item.link or item.name) or "",
		item and (item.cost .. " IP") or "",
		badgeText(),
		"Click loot or drop item here to socket.",
		item and item.quality
	)

	local queue = ns.queue.list()
	local grew = #queue > (view.lastQueueCount or 0)
	view.lastQueueCount = #queue
	page.queueList:SetItems(queue, true)
	if grew then
		local newest = page.queueList:RowForIndex(#queue)
		if newest then
			UIStyle.TweenValue(newest, "enter", 0, 1, UIStyle.MOTION.open, function(a)
				newest:SetAlpha(a)
			end)
		end
	end
	page.queueEmpty:SetShown(#queue == 0)
	page.queueLabel:SetText("Roll queue (" .. #queue .. " queued)")

	local label, live, reason = view.startState()
	UIStyle.SetButtonText(page.start, label)
	UIStyle.FitButton(page.start, START_MIN, START_MAX)
	page.start:SetEnabled(live)
	page.enqueue:SetEnabled(item ~= nil and not locked)
	page.clearQueue:SetEnabled(#queue > 0 and not locked)
	page.tags:SetEditable(item ~= nil and not locked)
	page.lock:SetText(locked and "Editing locked: a draw is open" or (reason or ""))
	if ns.toolfocus then
		ns.toolfocus.rebuild("create", true)
	end
end

function view.zones()
	local page, fm = view.page, ns.toolfocus and ns.toolfocus.fm
	local zones = {}
	if #page.lootList.items > 0 then
		zones[#zones + 1] = page.lootList:ZoneSpec(fm, "loot")
	end
	zones[#zones + 1] = { name = "socket", controls = { page.socket, page.clear }, columns = 2 }
	zones[#zones + 1] = { name = "tags", controls = ns.tagpanel.controls(page.tags), columns = 3 }
	if #page.queueList.items > 0 then
		zones[#zones + 1] = page.queueList:ZoneSpec(fm, "queue")
	end
	zones[#zones + 1] = {
		name = "actions",
		controls = { page.clearQueue, page.enqueue, page.start },
		columns = 4,
	}
	return zones
end

function view.default()
	local page = view.page
	return (#page.lootList.items > 0 and page.lootList.focusProxy) or page.socket
end

function view.legend()
	return {}
end

ns.tool.register("create", view)
ns.on("LOOT_OPENED", view.refresh)
ns.on("LOOT_CLOSED", view.refresh)
