-- config_view.lua -- Track B split Item Config Editor tab: left InsetFrameTemplate pane holding
-- WowScrollBoxList of saved/active/catalog items; right InsetFrameTemplate pane holding rarity
-- item header card, Class:Spec and Profession tagpanel, ForeverDB attribution, Save/Forget.

local ns = _G.Hoardmark
local UIStyle = ns.UIStyle

local view = { selected = nil, split = true, ROWS = 8, toast = 0 }
ns.configView = view

local function itemId(link)
	return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- Pure: merge the sources into one list keyed by item id (catalog, saved, then active), saved
-- items first so the Master Looter's own work leads. `facts(id)` supplies a name, cost and quality.
function view.buildEntries(catalog, saved, active, facts)
	local byId, list = {}, {}
	local function add(id, link)
		if not id or byId[id] then
			if id and link then
				byId[id].link = link
			end
			return
		end
		local info = facts(id, link)
		local entry = {
			itemId = id,
			link = link or ("item:" .. id),
			name = info.name,
			cost = info.cost,
			quality = info.quality,
			saved = saved[id] ~= nil,
		}
		byId[id] = entry
		list[#list + 1] = entry
	end
	for id in pairs(saved) do
		add(id, nil)
	end
	for _, entry in ipairs(active) do
		add(entry.itemId or itemId(entry.link), entry.link)
	end
	for _, entry in ipairs(catalog) do
		add(entry.id, nil)
	end
	table.sort(list, function(a, b)
		if a.saved ~= b.saved then
			return a.saved
		end
		return (a.name or "") < (b.name or "")
	end)
	return list
end

function view.savedCountText(count)
	return count .. " Saved"
end

function view.rowText(entry)
	return (entry.saved and "* " or "  ") .. (entry.name or ("Item " .. entry.itemId))
end

local function facts(id, link)
	local catalog = ns.itemEntry(id)
	local info = ns.lootintake.itemFacts(link or ("item:" .. id))
	local source = info or catalog
	if not source then
		return { name = "Item " .. id, cost = ns.cost.MIN_COST, quality = 1 }
	end
	return { name = source.name, cost = ns.cost.resolve(source), quality = source.quality }
end

function view.entries()
	local active = {}
	for _, entry in ipairs(ns.lootintake.list) do
		active[#active + 1] = entry
	end
	local create = ns.createView.socketed
	if create then
		active[#active + 1] = create
	end
	return view.buildEntries(ns.items, ns.templates.all(), active, facts)
end

local function say(text)
	view.page.toast:SetText(text)
	view.toast = 3
end

local function syncHeaderAndButtons(page)
	local sel, locked = view.selected, ns.mut.drawOpen()
	local isSaved = sel and ns.templates.get(sel.itemId) ~= nil
	page.header:SetEntry(
		sel and (sel.link or sel.itemId) or nil,
		sel and (sel.name or sel.link or ("Item " .. sel.itemId)) or "",
		sel and ((sel.cost or 0) .. " IP") or "",
		sel and (isSaved and "Customized" or "Default") or "",
		"Select an item or drop one here to configure.",
		sel and sel.quality
	)
	page.tags:SetEditable(sel ~= nil and not locked)
	page.save:SetEnabled(sel ~= nil and not locked)
	page.forget:SetEnabled(sel ~= nil and isSaved and not locked)
end

function view.select(entry)
	view.selected = entry
	local filter = ns.filterDefaults.resolve(entry.itemId, ns.filterDefaults.factsFor(entry))
	local template = ns.templates.get(entry.itemId)
	view.page.tags:Set(filter, template and template.note or "", entry.itemId)
	if view.page.itemList then
		view.page.itemList:RepaintRows()
	end
	syncHeaderAndButtons(view.page)
end

-- Saving overwrites the override and syncs a matching socket.
function view.save()
	local entry = view.selected
	if not entry then
		return nil, "select an item first"
	end
	local page = view.page
	local override = page.tags:GetFilter()
	override.note = page.tags:GetNote()
	local saved, why = ns.templates.save(entry.itemId, override)
	if not saved then
		say(why)
		return nil, why
	end
	local socket = ns.createView.socketed
	if socket and socket.itemId == entry.itemId then
		socket.filter, socket.note = ns.filter.copy(saved), saved.note
		ns.createView.page.tags:Set(socket.filter, socket.note, socket.itemId)
	end
	say("Saved")
	ns.sound.play("latch")
	view.refresh()
	return saved
end

-- Forgetting clears the override and resets a matching socket to the shipped default.
function view.forget()
	local entry = view.selected
	if not entry then
		return nil, "select an item first"
	end
	local had = ns.templates.forget(entry.itemId)
	if not had then
		say("nothing to forget")
		return nil, "nothing to forget"
	end
	local default = ns.filterDefaults.resolve(entry.itemId, ns.filterDefaults.factsFor(entry))
	local socket = ns.createView.socketed
	if socket and socket.itemId == entry.itemId then
		socket.filter, socket.note = ns.filter.copy(default), ""
		ns.createView.page.tags:Set(socket.filter, "", socket.itemId)
	end
	view.page.tags:Set(default, "", entry.itemId)
	say("Forgotten")
	view.refresh()
	return true
end

local function layoutConfig(page)
	ns.tool.layoutSplit(page.leftPane, page.rightPane, page, 0.39)
	local rightW = math.max(260, (page.rightPane:GetWidth() or 465) - 20)
	page.tags:Resize(rightW)
end

function view.build(page)
	view.page = page
	local left, right = ns.tool.createSplitPanes(page, ns.tool.window)
	page.leftPane, page.rightPane = left, right

	page.count = UIStyle.Text(left, "small", "dim")
	page.count:SetPoint("TOPLEFT", left, "TOPLEFT", 10, -10)
	page.itemList = UIStyle.CreateScrollList(left, {
		rowHeight = 30,
		spacing = 4,
		padding = 4,
		barGap = 16,
		blizzardRow = true,
		buildRow = ns.createRows.buildConfig,
		bindRow = function(row, entry)
			ns.createRows.bindConfig(row, entry, view.selected and view.selected.itemId, view.rowText(entry))
		end,
		onSelect = function(entry)
			if entry then
				view.select(entry)
			end
		end,
	})
	page.itemList:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -26)
	page.itemList:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -8, 8)
	page.empty = UIStyle.Text(page.itemList, "small", "dim")
	page.empty:SetPoint("CENTER", 0, 0)
	page.empty:SetText("No saved items yet. Pick one from the loot window.")

	local headerCard, headerPanel = ns.createRows.buildHeader(right)
	headerPanel:ClearAllPoints()
	headerPanel:SetPoint("TOPLEFT", right, "TOPLEFT", 10, -10)
	headerPanel:SetPoint("TOPRIGHT", right, "TOPRIGHT", -10, -10)
	page.header = headerCard

	page.tags = ns.tagpanel.create(right, 445, { rows = 3 })
	page.tags:SetPoint("TOPLEFT", headerPanel, "BOTTOMLEFT", 0, -6)

	page.toast = UIStyle.Text(right, "small", "good")
	page.toast:SetPoint("TOPLEFT", page.tags, "BOTTOMLEFT", 0, -6)
	page.toast:SetPoint("TOPRIGHT", right, "TOPRIGHT", -10, -6)
	page.toast:SetJustifyH("RIGHT")
	page.toast:SetWordWrap(false)

	page.save = UIStyle.CreateButton(right, "Save", 90, view.save, { primary = true })
	page.forget = UIStyle.CreateButton(right, "Forget", 80, view.forget)
	page.save:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -10, 8)
	ns.tool.alignActions(page.save, page.forget)
	layoutConfig(page)

	local function receive()
		local link = ns.lootintake.cursorItem()
		local id = itemId(link)
		if id then
			local info = facts(id, link)
			view.select({ itemId = id, link = link, name = info.name, cost = info.cost, quality = info.quality })
			ClearCursor()
		end
	end
	page.header:SetScript("OnReceiveDrag", receive)
	page.header:SetScript("OnClick", receive)
	page:SetScript("OnReceiveDrag", receive)
	page:SetScript("OnUpdate", function(_, elapsed)
		if view.toast > 0 then
			view.toast = view.toast - elapsed
			if view.toast <= 0 then
				page.toast:SetText("")
			end
		end
	end)
end

function view.onResize()
	if view.page then
		layoutConfig(view.page)
	end
end

function view.refresh()
	local page = view.page
	if not page then
		return
	end
	local entries = view.entries()
	page.itemList:SetItems(entries, true)
	page.empty:SetShown(#entries == 0)
	page.count:SetText(view.savedCountText(ns.templates.count()))
	syncHeaderAndButtons(page)
	if ns.toolfocus then
		ns.toolfocus.rebuild("config", true)
	end
end

function view.zones()
	local page, fm = view.page, ns.toolfocus and ns.toolfocus.fm
	local zones = {}
	if #page.itemList.items > 0 then
		zones[#zones + 1] = page.itemList:ZoneSpec(fm, "items")
	end
	zones[#zones + 1] = { name = "tags", controls = ns.tagpanel.controls(page.tags), columns = 3 }
	zones[#zones + 1] = { name = "actions", controls = { page.forget, page.save }, columns = 2 }
	return zones
end

function view.default()
	local page = view.page
	return (#page.itemList.items > 0 and page.itemList.focusProxy) or page.save
end

function view.legend()
	return {}
end

ns.tool.register("config", view)
